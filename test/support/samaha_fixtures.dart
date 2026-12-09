// TEST-ONLY fixture builder: reads the reviewed source JSONs via `dart:io` and
// projects the exact public Supabase RPC contract (Storage object paths, no
// `asset_path`). Never imported by `lib/`; production runtime is RPC-only.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:legalserviceapp/services/api_client.dart';
import 'package:legalserviceapp/services/samaha_repository.dart';

const String samahaReviewedDatasetId = 'samaha-local-2026-11-02-visual';

/// Real deterministic digest produced by
/// `python3 supabase/tooling/samaha_directory_import.py` for the reviewed pack.
const String samahaReviewedContentSha256 =
    '5b8c148ac0abf0d0f4e6bf78954b558057318f5be4cda5dc89b5031924be3263';
const String samahaTestSupabaseUrl = 'https://samaha-fixture.supabase.co';
const String samahaTestAnonKey = 'sb_publishable_samaha_test_key';
const String samahaTestPublishedAt = '2026-11-02T11:22:13.642301+00:00';

const String samahaAssetRoot = 'assets/data/samaha/';
const Map<String, String> samahaSourceFiles = <String, String>{
  'companies.json': 'companies',
  'services.json': 'services',
  'team.json': 'people',
  'locations.json': 'locations',
  'faqs.json': 'faqs',
  'contacts.json': 'contacts',
  'relationships.json': 'relationships',
  'media.json': 'media',
};
const Map<String, String> _entryCollections = <String, String>{
  'services': 'service',
  'people': 'person',
  'locations': 'branch',
  'faqs': 'faq',
  'contacts': 'contact',
};

Map<String, String> samahaAssetTexts() => <String, String>{
  for (final file in <String>['manifest.json', ...samahaSourceFiles.keys])
    '$samahaAssetRoot$file':
        File('$samahaAssetRoot$file').readAsStringSync(),
};

Map<String, dynamic> _deepCopy(Map<String, dynamic> value) =>
    jsonDecode(jsonEncode(value)) as Map<String, dynamic>;

Map<String, dynamic>? _cachedTemplate;

Map<String, dynamic> _template() {
  final cached = _cachedTemplate;
  if (cached != null) return cached;
  final docs = samahaAssetTexts().map(
    (path, text) => MapEntry(
      path.substring(samahaAssetRoot.length),
      jsonDecode(text) as Map<String, dynamic>,
    ),
  );
  final manifest = docs['manifest.json']!;
  final datasetId = manifest['dataset_id'] as String;
  final companies =
      (docs['companies.json']!['companies'] as List)
          .cast<Map<String, dynamic>>()
          .toList()
        ..sort(
          (a, b) => _compareOrder(
            (a['sort_order'] as int?) ?? 0,
            a['id'] as String,
            (b['sort_order'] as int?) ?? 0,
            b['id'] as String,
          ),
        );
  final entries =
      <Map<String, dynamic>>[
        for (final entry in samahaSourceFiles.entries)
          if (_entryCollections.containsKey(entry.value))
            ...(docs[entry.key]![entry.value] as List)
                .cast<Map<String, dynamic>>(),
      ]..sort(
        (a, b) => _compareOrder(
          (a['sort_order'] as int?) ?? 0,
          a['id'] as String,
          (b['sort_order'] as int?) ?? 0,
          b['id'] as String,
        ),
      );
  final links =
      (docs['relationships.json']!['relationships'] as List)
          .cast<Map<String, dynamic>>()
          .toList()
        ..sort(
          (a, b) => (a['id'] as String).compareTo(b['id'] as String),
        );
  final media =
      (docs['media.json']!['media'] as List)
          .cast<Map<String, dynamic>>()
          .map((row) => _storageMediaRow(row, datasetId))
          .toList()
        ..sort(
          (a, b) => (a['id'] as String).compareTo(b['id'] as String),
        );
  final divisions =
      companies.where((row) => row['kind'] == 'division').length;
  final built = <String, dynamic>{
    'schema_version': 1,
    'dataset_id': datasetId,
    'release_version': 1,
    'content_sha256': samahaReviewedContentSha256,
    'snapshot_sha256': samahaReviewedContentSha256,
    'is_active': true,
    'published_at': samahaTestPublishedAt,
    'counts': <String, int>{
      'companies': companies.length,
      'divisions': divisions,
      'entries': entries.length,
      'links': links.length,
      'media': media.length,
    },
    'companies': companies,
    'entries': entries,
    'links': links,
    'media': media,
    'reviewed_at': manifest['original_content_reviewed_at'],
  };
  _cachedTemplate = built;
  return built;
}

int _compareOrder(int aOrder, String aId, int bOrder, String bId) =>
    aOrder == bOrder ? aId.compareTo(bId) : aOrder.compareTo(bOrder);

Map<String, dynamic> _storageMediaRow(
  Map<String, dynamic> raw,
  String datasetId,
) {
  final assetPath = raw['asset_path'] as String;
  final bytes = File(assetPath).readAsBytesSync();
  final header = _imageHeader(bytes);
  final sha = raw['original_sha256'] as String;
  final id = raw['id'] as String;
  return <String, dynamic>{
    'id': id,
    'company_id': raw['company_id'],
    'entry_id': raw['entry_id'],
    'storage_bucket': SamahaRepository.mediaBucket,
    'storage_path':
        'published/$datasetId/${id}_${sha.substring(0, 16)}.${header.ext}',
    'mime_type': header.mimeType,
    'byte_size': bytes.length,
    'width': header.width,
    'height': header.height,
    'alt_text': raw['alt_text'],
    'media_role': raw['media_role'],
    'source_rights_status': raw['rights_status'],
    'rights_status': raw['rights_status'],
    'publication_basis': 'company_supplied',
    'display_policy': raw['display_policy'],
    'association_status': raw['association_status'],
    'permission_evidence': raw['permission_evidence'],
    'association_evidence': raw['association_evidence'],
    'source_page_url': raw['source_page_url'],
    'original_image_url': raw['original_image_url'],
    'original_sha256': sha,
    'source_card_sha256': raw['source_card_sha256'],
    'publication_status': raw['publication_status'],
    'reviewed_at': raw['reviewed_at'],
    'review_basis': raw['review_basis'],
    'source_refs': raw['source_refs'],
  };
}

({String mimeType, String ext, int width, int height}) _imageHeader(
  Uint8List bytes,
) {
  final data = ByteData.sublistView(bytes);
  if (bytes.length >= 24 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return (
      mimeType: 'image/png',
      ext: 'png',
      width: data.getUint32(16),
      height: data.getUint32(20),
    );
  }
  if (bytes.length > 4 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
    var offset = 2;
    const sof = <int>{
      0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7,
      0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF,
    };
    while (offset + 9 <= bytes.length) {
      if (bytes[offset] != 0xFF) {
        offset++;
        continue;
      }
      final marker = bytes[offset + 1];
      if (marker == 0xD8 || (marker >= 0xD0 && marker <= 0xD9)) {
        offset += 2;
        continue;
      }
      final length = data.getUint16(offset + 2);
      if (sof.contains(marker)) {
        return (
          mimeType: 'image/jpeg',
          ext: 'jpg',
          width: data.getUint16(offset + 7),
          height: data.getUint16(offset + 5),
        );
      }
      offset += 2 + length;
    }
  }
  throw StateError('Unsupported test image header');
}

/// Fresh deep copy of the reviewed public RPC snapshot on every call so test
/// mutations never leak between cases.
Map<String, dynamic> samahaRpcSnapshot({
  String datasetId = samahaReviewedDatasetId,
  String? contentSha256,
  bool isActive = true,
  int releaseVersion = 1,
  String publishedAt = samahaTestPublishedAt,
}) {
  final snapshot = _deepCopy(_template());
  snapshot['dataset_id'] = datasetId;
  snapshot['release_version'] = releaseVersion;
  snapshot['is_active'] = isActive;
  snapshot['published_at'] = publishedAt;
  final sha = contentSha256 ?? samahaReviewedContentSha256;
  snapshot['content_sha256'] = sha;
  snapshot['snapshot_sha256'] = sha;
  if (datasetId != samahaReviewedDatasetId) {
    for (final row in (snapshot['media'] as List).cast<Map<String, dynamic>>()) {
      row['storage_path'] = (row['storage_path'] as String).replaceFirst(
        'published/$samahaReviewedDatasetId/',
        'published/$datasetId/',
      );
    }
  }
  return snapshot;
}

Map<String, dynamic> samahaEmptyRpcSnapshot({
  String datasetId = 'samaha-test-empty-release',
  String contentSha256 =
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
}) => <String, dynamic>{
  'schema_version': 1,
  'dataset_id': datasetId,
  'release_version': 1,
  'content_sha256': contentSha256,
  'snapshot_sha256': contentSha256,
  'is_active': true,
  'published_at': samahaTestPublishedAt,
  'counts': <String, int>{
    'companies': 0,
    'divisions': 0,
    'entries': 0,
    'links': 0,
    'media': 0,
  },
  'companies': <dynamic>[],
  'entries': <dynamic>[],
  'links': <dynamic>[],
  'media': <dynamic>[],
};

/// Model-test fixture carrying the same Storage-based rows as the RPC snapshot.
Map<String, dynamic> samahaFixture() => samahaRpcSnapshot();

Map<String, dynamic> samahaRpcManifest(Map<String, dynamic> snapshot) =>
    Map<String, dynamic>.from(snapshot)
      ..remove('companies')
      ..remove('entries')
      ..remove('links')
      ..remove('media')
      ..remove('reviewed_at');

Map<String, dynamic>? samahaRpcEntry(
  Map<String, dynamic> snapshot,
  String requestedId,
) {
  final release = samahaRpcManifest(snapshot);
  final companies =
      (snapshot['companies'] as List).cast<Map<String, dynamic>>();
  final entries = (snapshot['entries'] as List).cast<Map<String, dynamic>>();
  final links = (snapshot['links'] as List).cast<Map<String, dynamic>>();
  final media = (snapshot['media'] as List).cast<Map<String, dynamic>>();

  for (final company in companies) {
    if (company['id'] != requestedId) continue;
    final scope = <String>{
      requestedId,
      for (final item in companies)
        if (item['parent_id'] == requestedId || item['id'] == requestedId)
          item['id'] as String,
    };
    final scopedEntries =
        entries.where((row) => scope.contains(row['company_id'])).toList();
    return <String, dynamic>{
      'release': release,
      'kind': 'company',
      'company': company,
      'companies':
          companies
              .where(
                (row) =>
                    row['id'] == requestedId ||
                    row['parent_id'] == requestedId,
              )
              .toList(),
      'entry': null,
      'entries': scopedEntries,
      'related': <dynamic>[],
      'contacts':
          scopedEntries.where((row) => row['kind'] == 'contact').toList(),
      'links':
          links.where((row) => row['company_id'] == requestedId).toList(),
      'media':
          media.where((row) => row['company_id'] == requestedId).toList(),
    };
  }

  Map<String, dynamic>? target;
  for (final entry in entries) {
    if (entry['id'] == requestedId) {
      target = entry;
      break;
    }
  }
  if (target == null) return null;
  final companyId = target['company_id'];
  final relatedLinks =
      links
          .where(
            (row) =>
                row['from_id'] == requestedId || row['to_id'] == requestedId,
          )
          .toList();
  final relatedIds = <String>{
    for (final link in relatedLinks)
      if (link['from_id'] == requestedId)
        link['to_id'] as String
      else
        link['from_id'] as String,
  };
  final isBranch = target['kind'] == 'branch';
  return <String, dynamic>{
    'release': release,
    'kind': 'entry',
    'company': companies.singleWhere((row) => row['id'] == companyId),
    'entry': target,
    'related':
        entries
            .where(
              (row) =>
                  row['id'] != requestedId && relatedIds.contains(row['id']),
            )
            .toList(),
    'contacts':
        entries
            .where(
              (row) =>
                  row['kind'] == 'contact' &&
                  row['company_id'] == companyId &&
                  (isBranch
                      ? row['parent_entry_id'] == requestedId
                      : row['parent_entry_id'] == null),
            )
            .toList(),
    'links': relatedLinks,
    'media': media.where((row) => row['entry_id'] == requestedId).toList(),
  };
}

http.Response _rpcJson(Object body, {int status = 200}) => http.Response(
  jsonEncode(body),
  status,
  headers: const <String, String>{
    'content-type': 'application/json; charset=utf-8',
  },
);

http.Response _rpcError(int status, String code, String message) =>
    _rpcJson(<String, String>{'code': code, 'message': message}, status: status);

/// Handles `POST /rest/v1/rpc/rpc_samaha_directory_*` in test harnesses.
/// Returns `null` for non-Samaha requests so operational mocks compose cleanly.
http.Response? maybeSamahaRpcResponse(
  http.Request request, {
  Map<String, dynamic>? snapshot,
  bool unpublished = false,
}) {
  const prefix = '/rest/v1/rpc/rpc_samaha_directory_';
  final path = request.url.path;
  if (!path.startsWith(prefix)) return null;
  if (request.method != 'POST') {
    return _rpcError(405, 'PGRST105', 'Method not allowed');
  }
  if (request.headers.containsKey('Authorization')) {
    return _rpcError(
      400,
      'TEST_AUTH_LEAK',
      'Public directory RPC must not send Authorization',
    );
  }
  final rpc = path.substring(prefix.length);
  if (rpc != 'manifest' && rpc != 'snapshot' && rpc != 'entry') {
    return _rpcError(404, 'PGRST202', 'Unknown test RPC');
  }
  final Map<String, dynamic> body =
      request.body.isEmpty
          ? <String, dynamic>{}
          : (jsonDecode(request.body) as Map).cast<String, dynamic>();
  final datasetId = body['p_dataset_id'] as String?;
  final active = snapshot ?? samahaRpcSnapshot();
  if (datasetId != null &&
      !RegExp(r'^[a-z0-9][a-z0-9._-]{2,120}$').hasMatch(datasetId)) {
    return _rpcError(400, '22023', 'SAMAHA_INVALID_DATASET_ID');
  }
  if (datasetId == null && unpublished) {
    return _rpcError(404, 'PT404', 'SAMAHA_DIRECTORY_UNPUBLISHED');
  }
  if (datasetId != null && datasetId != active['dataset_id']) {
    return _rpcError(404, 'PT404', 'SAMAHA_DIRECTORY_NOT_FOUND');
  }
  if (rpc == 'manifest') return _rpcJson(samahaRpcManifest(active));
  if (rpc == 'snapshot') return _rpcJson(active);

  final entryId = body['p_entry_id'] as String?;
  if (entryId == null ||
      !RegExp(r'^[A-Za-z0-9_-]{1,200}$').hasMatch(entryId)) {
    return _rpcError(400, '22023', 'SAMAHA_INVALID_ENTRY_ID');
  }
  final detail = samahaRpcEntry(active, entryId);
  if (detail == null) {
    return _rpcError(404, 'PT404', 'SAMAHA_ENTRY_NOT_FOUND');
  }
  return _rpcJson(detail);
}

/// Builds an RPC-only [SamahaRepository] backed by [MockClient]. Callers own
/// the repository and should register `addTearDown(repository.dispose)`.
SamahaRepository samahaTestRepository({
  Map<String, dynamic>? snapshot,
  bool unpublished = false,
  List<http.Request>? requests,
  Future<http.Response> Function(http.Request request, int attempt)? handler,
  String supabaseUrl = samahaTestSupabaseUrl,
}) {
  final counts = <String, int>{};
  final client = MockClient((request) async {
    requests?.add(request);
    final key = '${request.method} ${request.url.path}';
    final attempt = (counts[key] ?? 0) + 1;
    counts[key] = attempt;
    if (handler != null) return handler(request, attempt);
    return maybeSamahaRpcResponse(
          request,
          snapshot: snapshot,
          unpublished: unpublished,
        ) ??
        _rpcError(404, 'PGRST202', 'Unhandled test request: $key');
  });
  return SamahaRepository(
    apiClient: ApiClient(
      supabaseUrl: supabaseUrl,
      supabaseAnonKey: samahaTestAnonKey,
      client: client,
    ),
  );
}

Map<String, dynamic> samahaMediaFixture(Map<String, dynamic> fixture) {
  final person =
      (fixture['entries'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((row) => row['kind'] == 'person');
  final datasetId =
      (fixture['dataset_id'] as String?) ?? samahaReviewedDatasetId;
  final sha = List<String>.filled(64, 'a').join();
  return <String, dynamic>{
    'id': 'test_media',
    'company_id': person['company_id'],
    'entry_id': person['id'],
    'storage_bucket': SamahaRepository.mediaBucket,
    'storage_path':
        'published/$datasetId/test_media_${sha.substring(0, 16)}.png',
    'mime_type': 'image/png',
    'byte_size': 2048,
    'width': 250,
    'height': 350,
    'alt_text': <String, String>{
      'en': person['title']['en'] as String,
      'ar': 'صورة اختبار',
    },
    'media_role': 'portrait',
    'publication_basis': 'documented_license',
    'display_policy': 'licensed',
    'source_rights_status': 'permitted',
    'rights_status': 'permitted',
    'association_status': 'company_confirmed',
    'permission_evidence': 'Synthetic unit-test evidence, not a real license',
    'association_evidence': 'Synthetic unit-test subject association',
    'original_sha256': sha,
    'publication_status': 'approved',
    'source_refs': person['source_refs'],
    'review_basis': 'Synthetic model test only; not in shipped content',
    'reviewed_at': fixture['reviewed_at'],
  };
}
