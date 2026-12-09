import 'dart:async' show FutureOr;

import 'package:http/http.dart' as http;

import '../config/supabase_client_config.dart';
import '../models/samaha_catalog.dart';
import 'api_client.dart';

/// Stable failure categories for the Supabase-only public directory.
///
/// A published release with zero approved rows is NOT an error: it resolves to
/// a ready, empty [SamahaCatalog]. [unpublished] means no active published
/// release exists; [notFound] means the requested dataset or entry is unknown
/// or not publicly published; [unavailable] covers transport/5xx failures.
enum SamahaDirectoryErrorKind {
  configuration,
  unpublished,
  notFound,
  invalidInput,
  invalidData,
  unavailable,
}

class SamahaDirectoryException implements Exception {
  const SamahaDirectoryException(this.kind, {this.code});

  final SamahaDirectoryErrorKind kind;
  final String? code;

  bool get isUnpublished => kind == SamahaDirectoryErrorKind.unpublished;
  bool get isNotFound => kind == SamahaDirectoryErrorKind.notFound;
  bool get isRetryable => kind == SamahaDirectoryErrorKind.unavailable;

  /// Safe diagnostic identity: never includes URLs, keys, tokens or payloads.
  @override
  String toString() =>
      'SamahaDirectoryException(${kind.name}${code == null ? '' : ', $code'})';
}

/// Strictly parsed result of `public.rpc_samaha_directory_entry`.
/// Exactly one of [company] (with `kind == 'company'`) or [entry] (with
/// `kind == 'entry'`) is non-null, matching [requestedId].
class SamahaEntryResult {
  const SamahaEntryResult._({
    required this.requestedId,
    required this.release,
    required this.kind,
    required this.company,
    required this.companies,
    required this.entry,
    required this.entries,
    required this.related,
    required this.contacts,
    required this.links,
    required this.media,
  });

  final String requestedId;
  final SamahaReleaseInfo release;
  final String kind;
  final SamahaCompany? company;
  final List<SamahaCompany> companies;
  final SamahaEntry? entry;
  final List<SamahaEntry> entries;
  final List<SamahaEntry> related;
  final List<SamahaEntry> contacts;
  final List<SamahaLink> links;
  final List<SamahaMedia> media;

  bool get isCompany => kind == 'company';
}

/// Supabase-only public Samaha Group directory repository.
///
/// Reads exclusively through `anon`-granted public RPCs on [ApiClient]. There
/// is intentionally no Flutter asset-bundle JSON read, offline pack, config-error
/// fallback, or secondary data source. Successful immutable snapshots are
/// cached per dataset key for this repository's lifetime; failed loads are
/// evicted immediately so retry always performs a fresh RPC call.
class SamahaRepository {
  SamahaRepository({
    ApiClient? apiClient,
    SupabaseClientConfig? config,
    http.Client? httpClient,
    Duration requestTimeout = ApiClient.defaultRequestTimeout,
  }) : _api =
           apiClient ??
           ApiClient(
             config: config,
             client: httpClient,
             requestTimeout: requestTimeout,
           ),
       _ownsClient = apiClient == null;

  static const String manifestRpc = 'rpc_samaha_directory_manifest';
  static const String snapshotRpc = 'rpc_samaha_directory_snapshot';
  static const String entryRpc = 'rpc_samaha_directory_entry';
  static const String mediaBucket = 'samaha-directory-media';
  static const String _activeKey = '<active>';

  static final RegExp _datasetIdPattern = RegExp(
    r'^[a-z0-9][a-z0-9._-]{2,120}$',
  );
  static final RegExp _entryIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,200}$');

  final ApiClient _api;
  final bool _ownsClient;
  final Map<String, Future<SamahaCatalog>> _snapshots =
      <String, Future<SamahaCatalog>>{};

  /// Validated configured project base URL used to resolve public Storage
  /// object paths (never a hardcoded project ref).
  String get supabaseUrl => _api.config.url;
  bool get isConfigured => _api.usesSupabase;

  Future<SamahaReleaseInfo> fetchManifest({String? datasetId}) async {
    final normalized = _normalizeDatasetId(datasetId);
    final payload = await _guard(
      () => _invokeMap(manifestRpc, <String, dynamic>{
        'p_dataset_id': normalized,
      }),
    );
    return _guardSync(() {
      final release = SamahaReleaseInfo.fromJson(payload);
      _checkRequestedDataset(release, requested: normalized);
      return release;
    });
  }

  /// Compatibility entry point used by [SamahaController] loaders.
  Future<SamahaCatalog> fetchCatalog({
    String? datasetId,
    bool forceRefresh = false,
  }) => fetchSnapshot(datasetId: datasetId, forceRefresh: forceRefresh);

  Future<SamahaCatalog> fetchSnapshot({
    String? datasetId,
    bool forceRefresh = false,
  }) {
    final String? normalized;
    try {
      normalized = _normalizeDatasetId(datasetId);
    } catch (error, stack) {
      // Match fetchManifest/fetchEntry: invalid input rejects the Future
      // rather than throwing synchronously before a caller can await it.
      return Future<SamahaCatalog>.error(error, stack);
    }
    final key = normalized ?? _activeKey;
    if (!forceRefresh) {
      final cached = _snapshots[key];
      if (cached != null) return cached;
    }
    final future = _loadSnapshot(normalized);
    _snapshots[key] = future;
    return future.onError((Object error, StackTrace stack) {
      // Never cache an incomplete, unpublished, or failed release.
      if (identical(_snapshots[key], future)) _snapshots.remove(key);
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<SamahaEntryResult> fetchEntry(
    String entryId, {
    String? datasetId,
  }) async {
    final id = entryId.trim();
    if (!_entryIdPattern.hasMatch(id)) {
      throw const SamahaDirectoryException(
        SamahaDirectoryErrorKind.invalidInput,
        code: 'SAMAHA_INVALID_ENTRY_ID',
      );
    }
    final normalized = _normalizeDatasetId(datasetId);
    final payload = await _guard(
      () => _invokeMap(entryRpc, <String, dynamic>{
        'p_entry_id': id,
        'p_dataset_id': normalized,
      }),
    );
    return _guardSync(() async {
      final releaseJson = _map(payload['release']);
      final release = SamahaReleaseInfo.fromJson(releaseJson);
      _checkRequestedDataset(release, requested: normalized);
      await _checkCachedReleaseConsistency(release);

      final kind = payload['kind'];
      if (kind != 'company' && kind != 'entry') {
        throw const FormatException('Unknown directory detail kind');
      }
      final companyRow = payload['company'];
      final company =
          companyRow == null ? null : SamahaCompany.fromJson(_map(companyRow));
      final companies = _rowList(
        payload['companies'],
      ).map(SamahaCompany.fromJson).toList(growable: false);
      final entryRow = payload['entry'];
      final entry =
          entryRow == null ? null : SamahaEntry.fromJson(_map(entryRow));
      final entries = _parseEntries(payload['entries']);
      final related = _parseEntries(payload['related']);
      final contacts = _parseEntries(payload['contacts']);
      final links = _rowList(
        payload['links'],
      ).map(SamahaLink.fromJson).toList(growable: false);
      final media = _rowList(
        payload['media'],
      ).map(SamahaMedia.fromJson).toList(growable: false);

      if (kind == 'company') {
        if (company == null || company.id != id || entry != null) {
          throw const FormatException('Mismatched company detail target');
        }
      } else {
        if (entry == null || entry.id != id) {
          throw const FormatException('Mismatched entry detail target');
        }
        if (company == null || company.id != entry.companyId) {
          throw const FormatException('Entry detail company mismatch');
        }
      }
      if (company.website != null &&
          samahaWebUri(company.website.toString()) == null) {
        throw const FormatException('Unsafe company website');
      }
      final visibleCompanyIds = <String>{
        company.id,
        for (final item in companies) item.id,
      };
      for (final item in companies) {
        if (item.parentId != null &&
            item.parentId != company.id &&
            !visibleCompanyIds.contains(item.parentId)) {
          throw const FormatException('Detail division parent mismatch');
        }
      }
      final allEntries = <SamahaEntry>[
        if (entry != null) entry,
        ...entries,
        ...related,
        ...contacts,
      ];
      final entryById = <String, SamahaEntry>{};
      for (final item in allEntries) {
        if (!visibleCompanyIds.contains(item.companyId)) {
          throw const FormatException('Detail entry outside visible company');
        }
        final existing = entryById[item.id];
        if (existing != null && !_sameEntry(existing, item)) {
          throw const FormatException('Conflicting duplicate entry in detail');
        }
        entryById[item.id] = item;
      }
      for (final item in contacts) {
        if (item.kind != SamahaEntryKind.contact || item.contact == null) {
          throw const FormatException('Non-contact row in detail contacts');
        }
      }
      for (final link in links) {
        if (!visibleCompanyIds.contains(link.companyId) ||
            !link.connects(entryById[link.fromId], entryById[link.toId])) {
          throw const FormatException('Detail link endpoint mismatch');
        }
      }
      for (final item in media) {
        if (!item.isDisplayable ||
            !visibleCompanyIds.contains(item.companyId) ||
            item.imageUrl(supabaseUrl, expectedDatasetId: release.datasetId) ==
                null ||
            (item.entryId != null &&
                entryById[item.entryId]?.companyId != item.companyId) ||
            (item.role == 'portrait' &&
                (entryById[item.entryId]?.kind != SamahaEntryKind.person ||
                    ((item.publicationBasis == 'company_supplied' ||
                            item.isSourceReference) &&
                        entryById[item.entryId]?.title.en !=
                            item.altText.en)))) {
          throw const FormatException(
            'Unpublishable or mismatched detail media',
          );
        }
      }

      return SamahaEntryResult._(
        requestedId: id,
        release: release,
        kind: kind,
        company: company,
        companies: List.unmodifiable(companies),
        entry: entry,
        entries: List.unmodifiable(entries),
        related: List.unmodifiable(related),
        contacts: List.unmodifiable(contacts),
        links: List.unmodifiable(links),
        media: List.unmodifiable(media),
      );
    });
  }

  /// Closes the underlying HTTP client only when this repository created it.
  void dispose() {
    if (_ownsClient) _api.dispose();
  }

  Future<SamahaCatalog> _loadSnapshot(String? datasetId) async {
    final payload = await _guard(
      () =>
          _invokeMap(snapshotRpc, <String, dynamic>{'p_dataset_id': datasetId}),
    );
    return _guardSync(() {
      final release = SamahaReleaseInfo.fromJson(payload);
      _checkRequestedDataset(release, requested: datasetId);
      final companies = _rowList(payload['companies']);
      final entries = _rowList(payload['entries']);
      final links = _rowList(payload['links']);
      final media = _rowList(payload['media']);
      final all = <Map<String, dynamic>>[
        ...companies,
        ...entries,
        ...links,
        ...media,
      ];
      final ids = all.map((row) => row['id']).toSet();
      if (ids.length != all.length ||
          companies.any(
            (row) =>
                row['website_url'] != null &&
                (row['website_url'] is! String ||
                    samahaWebUri(row['website_url'] as String) == null),
          )) {
        throw const FormatException('Duplicate ID or unsafe company website');
      }
      final catalog = SamahaCatalog.fromJson(payload, release: release);
      // Published SQL releases must already be complete; if client-side
      // defensive filtering would drop any row, fail closed instead of
      // silently presenting a partial release under the same digest.
      final counts = release.counts;
      if (catalog.companies.length != companies.length ||
          catalog.entries.length != entries.length ||
          catalog.links.length != links.length ||
          catalog.media.length != media.length ||
          catalog.companies.length != counts['companies'] ||
          catalog.divisions.length != counts['divisions'] ||
          catalog.entries.length != counts['entries'] ||
          catalog.links.length != counts['links'] ||
          catalog.media.length != counts['media']) {
        throw const FormatException('Incomplete published directory graph');
      }
      final contactCount =
          catalog.entries
              .where((entry) => entry.kind == SamahaEntryKind.contact)
              .length;
      if (catalog.entries.any(
            (entry) =>
                entry.kind == SamahaEntryKind.contact &&
                (entry.contact == null ||
                    (entry.parentId != null &&
                        catalog.entry(entry.parentId!)?.kind !=
                            SamahaEntryKind.branch)),
          ) ||
          contactCount !=
              catalog.entries.where((entry) => entry.contact != null).length) {
        throw const FormatException('Incomplete contact subtype');
      }
      for (final withheldId in SamahaMedia.withheldPortraits.keys) {
        final person = catalog.entry(withheldId);
        if (person != null &&
            person.title.en != SamahaMedia.withheldPortraits[withheldId]) {
          throw const FormatException('Withheld identity title mismatch');
        }
      }
      for (final item in catalog.media) {
        if (item.imageUrl(supabaseUrl, expectedDatasetId: release.datasetId) ==
            null) {
          throw const FormatException('Unresolvable published media object');
        }
      }
      return catalog;
    });
  }

  Future<Map<String, dynamic>> _invokeMap(
    String function,
    Map<String, dynamic> body,
  ) async {
    if (!_api.usesSupabase) {
      throw const SamahaDirectoryException(
        SamahaDirectoryErrorKind.configuration,
        code: 'SAMAHA_CONFIG_INVALID',
      );
    }
    final decoded = await _api.invokeSupabasePublicRpc(function, body);
    if (decoded is! Map<String, dynamic>) {
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      throw ApiException.invalidResponse(
        'Supabase returned an unexpected directory response.',
      );
    }
    return decoded;
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (error) {
      throw _mapError(error);
    }
  }

  Future<T> _guardSync<T>(FutureOr<T> Function() action) async {
    try {
      return await Future<T>.value(action());
    } catch (error) {
      throw _mapError(error);
    }
  }

  Future<void> _checkCachedReleaseConsistency(SamahaReleaseInfo release) async {
    final key = release.isActive ? _activeKey : release.datasetId;
    final pending = _snapshots[key];
    if (pending == null) return;
    try {
      final cached = await pending;
      final cachedRelease = cached.release;
      if (cachedRelease != null &&
          cachedRelease.datasetId == release.datasetId &&
          (cachedRelease.contentSha256 != release.contentSha256 ||
              cachedRelease.releaseVersion != release.releaseVersion)) {
        throw const FormatException('Directory release digest changed');
      }
    } on SamahaDirectoryException {
      // A failed/absent cache entry cannot vouch for or contradict this read.
    }
  }

  void _checkRequestedDataset(
    SamahaReleaseInfo release, {
    required String? requested,
  }) {
    if (requested != null && release.datasetId != requested) {
      throw const FormatException('Release dataset ID mismatch');
    }
    if (requested == null && !release.isActive) {
      // The active pointer moved to a newer release while this statement ran.
      throw const SamahaDirectoryException(
        SamahaDirectoryErrorKind.unavailable,
        code: 'SAMAHA_ACTIVE_RELEASE_CHANGED',
      );
    }
  }

  String? _normalizeDatasetId(String? datasetId) {
    if (datasetId == null) return null;
    final value = datasetId.trim();
    if (!_datasetIdPattern.hasMatch(value)) {
      throw const SamahaDirectoryException(
        SamahaDirectoryErrorKind.invalidInput,
        code: 'SAMAHA_INVALID_DATASET_ID',
      );
    }
    return value;
  }

  Object _mapError(Object error) {
    if (error is SamahaDirectoryException) return error;
    if (error is FormatException || error is TypeError) {
      return const SamahaDirectoryException(
        SamahaDirectoryErrorKind.invalidData,
        code: 'SAMAHA_INVALID_SNAPSHOT',
      );
    }
    if (error is ApiException) {
      if (error.statusCode == 503 && !_api.usesSupabase) {
        return SamahaDirectoryException(
          SamahaDirectoryErrorKind.configuration,
          code: error.code ?? 'SAMAHA_CONFIG_INVALID',
        );
      }
      final message = error.message;
      final code = error.code;
      if (message.contains('SAMAHA_DIRECTORY_UNPUBLISHED')) {
        return SamahaDirectoryException(
          SamahaDirectoryErrorKind.unpublished,
          code: code ?? 'PT404',
        );
      }
      if (code == 'PT404' ||
          error.isNotFound ||
          message.contains('SAMAHA_DIRECTORY_NOT_FOUND') ||
          message.contains('SAMAHA_ENTRY_NOT_FOUND')) {
        return SamahaDirectoryException(
          SamahaDirectoryErrorKind.notFound,
          code: code ?? 'PT404',
        );
      }
      if (code == '22023' || message.contains('SAMAHA_INVALID_')) {
        return SamahaDirectoryException(
          SamahaDirectoryErrorKind.invalidInput,
          code: code ?? '22023',
        );
      }
      if (error.kind == ApiErrorKind.invalidResponse) {
        return SamahaDirectoryException(
          SamahaDirectoryErrorKind.invalidData,
          code: code,
        );
      }
      return SamahaDirectoryException(
        SamahaDirectoryErrorKind.unavailable,
        code: code ?? error.kind.name,
      );
    }
    return const SamahaDirectoryException(SamahaDirectoryErrorKind.unavailable);
  }

  static Map<String, dynamic> _map(Object? value) {
    if (value is! Map || value.keys.any((key) => key is! String)) {
      throw const FormatException('Expected directory object');
    }
    return Map<String, dynamic>.from(value);
  }

  static List<Map<String, dynamic>> _rowList(Object? value) {
    if (value == null) return const <Map<String, dynamic>>[];
    if (value is! List) throw const FormatException('Expected directory array');
    return value.map(_map).toList(growable: false);
  }

  static List<SamahaEntry> _parseEntries(Object? value) =>
      _rowList(value).map(SamahaEntry.fromJson).toList(growable: false);

  static bool _sameEntry(SamahaEntry a, SamahaEntry b) =>
      a.id == b.id &&
      a.companyId == b.companyId &&
      a.kind == b.kind &&
      a.parentId == b.parentId &&
      a.sortOrder == b.sortOrder &&
      a.title.en == b.title.en &&
      a.title.ar == b.title.ar;
}
