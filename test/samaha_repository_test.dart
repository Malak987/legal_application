import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:legalserviceapp/config/supabase_client_config.dart';
import 'package:legalserviceapp/models/samaha_catalog.dart';
import 'package:legalserviceapp/services/samaha_repository.dart';

import 'support/samaha_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Matcher directoryError(SamahaDirectoryErrorKind kind) => throwsA(
    isA<SamahaDirectoryException>().having(
      (error) => error.kind,
      'kind',
      kind,
    ),
  );

  test(
    'loads the reviewed release over anon public RPC with release identity, counts and Storage URLs',
    () async {
      final requests = <http.Request>[];
      final repository = samahaTestRepository(requests: requests);
      addTearDown(repository.dispose);

      final catalog = await repository.fetchCatalog();
      expect(catalog.companies.length, 6);
      expect(catalog.divisions.length, 5);
      expect(catalog.find(SamahaEntryKind.service).length, 22);
      expect(catalog.find(SamahaEntryKind.person).length, 28);
      expect(catalog.find(SamahaEntryKind.branch).length, 1);
      expect(catalog.find(SamahaEntryKind.faq).length, 3);
      expect(catalog.find(SamahaEntryKind.contact).length, 12);
      expect(catalog.entries.length, 66);
      expect(catalog.links.length, 10);
      expect(catalog.media.length, 26);
      expect(catalog.isEmpty, isFalse);

      final release = catalog.release!;
      expect(release.datasetId, samahaReviewedDatasetId);
      expect(release.releaseVersion, 1);
      expect(release.contentSha256, samahaReviewedContentSha256);
      expect(release.isActive, isTrue);
      expect(release.counts['entries'], 66);

      expect(requests, hasLength(1));
      final request = requests.single;
      expect(request.method, 'POST');
      expect(
        request.url.toString(),
        '$samahaTestSupabaseUrl/rest/v1/rpc/rpc_samaha_directory_snapshot',
      );
      expect(request.headers['apikey'], samahaTestAnonKey);
      expect(request.headers.containsKey('Authorization'), isFalse);
      expect(
        jsonDecode(request.body),
        <String, dynamic>{'p_dataset_id': null},
      );
    },
  );

  test('successful snapshots are cached per key; forceRefresh re-queries; failed loads are never cached', () async {
    var failNext = true;
    final requests = <http.Request>[];
    final repository = samahaTestRepository(
      requests: requests,
      handler: (request, attempt) async {
        if (failNext) {
          failNext = false;
          return http.Response(
            '{"code":"PGRST000","message":"temporary outage"}',
            503,
            headers: const {'content-type': 'application/json'},
          );
        }
        return maybeSamahaRpcResponse(request)!;
      },
    );
    addTearDown(repository.dispose);

    await expectLater(
      repository.fetchCatalog(),
      directoryError(SamahaDirectoryErrorKind.unavailable),
    );
    final recovered = await repository.fetchCatalog();
    expect(recovered.entries.length, 66);
    await repository.fetchCatalog();
    expect(requests, hasLength(2), reason: 'failure evicted; success cached');

    await repository.fetchCatalog(forceRefresh: true);
    expect(requests, hasLength(3), reason: 'forceRefresh bypasses cache');

    await repository.fetchCatalog(datasetId: samahaReviewedDatasetId);
    expect(requests, hasLength(4), reason: 'pinned key cached separately');
    await repository.fetchCatalog(datasetId: samahaReviewedDatasetId);
    expect(requests, hasLength(4));
  });

  test('manifest, pinned snapshot, company detail and entry detail share one release contract', () async {
    final repository = samahaTestRepository();
    addTearDown(repository.dispose);

    final manifest = await repository.fetchManifest();
    expect(manifest.datasetId, samahaReviewedDatasetId);
    expect(manifest.contentSha256, samahaReviewedContentSha256);
    expect(manifest.counts['media'], 26);

    final snapshot = await repository.fetchCatalog();
    final person = await repository.fetchEntry('team_ac6ff7a2d5ac93');
    expect(person.kind, 'entry');
    expect(person.entry?.title.en, 'Yazan Al bakheet');
    expect(person.company?.id, 'company_legal');
    expect(person.media.single.role, 'portrait');
    expect(person.release.contentSha256, snapshot.release?.contentSha256);
    expect(person.contacts, isNotEmpty);

    final withheld = await repository.fetchEntry('team_live_e97bf38');
    expect(withheld.entry?.title.en, 'Hassan Ali');
    expect(withheld.media, isEmpty);

    final company = await repository.fetchEntry('company_group');
    expect(company.kind, 'company');
    expect(company.company?.id, 'company_group');
    expect(company.entry, isNull);
    expect(company.companies.length, 6);
    expect(company.entries.length, 66);

    await expectLater(
      repository.fetchEntry('entry_missing'),
      directoryError(SamahaDirectoryErrorKind.notFound),
    );
  });

  test('entry detail contradicting a cached release digest or version fails closed as invalidData', () async {
    for (final mutate in <void Function(Map<String, dynamic>)>[
      (release) {
        // Self-consistent envelope: ONLY the cached-release guard can catch it.
        final sha = List<String>.filled(64, 'b').join();
        release['content_sha256'] = sha;
        release['snapshot_sha256'] = sha;
      },
      (release) => release['release_version'] = 2,
    ]) {
      final snapshot = samahaRpcSnapshot();
      final repository = samahaTestRepository(
        handler: (request, _) async {
          if (request.url.path.endsWith('_entry')) {
            final detail = samahaRpcEntry(snapshot, 'team_ac6ff7a2d5ac93')!;
            mutate(detail['release'] as Map<String, dynamic>);
            return http.Response(
              jsonEncode(detail),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }
          return maybeSamahaRpcResponse(request, snapshot: snapshot)!;
        },
      );
      addTearDown(repository.dispose);
      final cached = await repository.fetchCatalog();
      expect(cached.release?.releaseVersion, 1);
      await expectLater(
        repository.fetchEntry('team_ac6ff7a2d5ac93'),
        directoryError(SamahaDirectoryErrorKind.invalidData),
      );
    }
  });

  test('missing required snapshot release fields fail closed as invalidData', () async {
    for (final field in <String>[
      'content_sha256',
      'release_version',
      'published_at',
      'counts',
      'dataset_id',
    ]) {
      final broken = samahaRpcSnapshot()..remove(field);
      final repository = samahaTestRepository(snapshot: broken);
      addTearDown(repository.dispose);
      await expectLater(
        repository.fetchCatalog(),
        directoryError(SamahaDirectoryErrorKind.invalidData),
        reason: 'missing $field',
      );
    }
  });

  test('unpublished, not-found, invalid-input, config and transport errors stay distinct', () async {
    final unpublished = samahaTestRepository(unpublished: true);
    addTearDown(unpublished.dispose);
    await expectLater(
      unpublished.fetchCatalog(),
      directoryError(SamahaDirectoryErrorKind.unpublished),
    );
    await expectLater(
      unpublished.fetchManifest(),
      directoryError(SamahaDirectoryErrorKind.unpublished),
    );

    final requests = <http.Request>[];
    final repository = samahaTestRepository(requests: requests);
    addTearDown(repository.dispose);
    await expectLater(
      repository.fetchCatalog(datasetId: 'samaha-unknown-release'),
      directoryError(SamahaDirectoryErrorKind.notFound),
    );
    await expectLater(
      repository.fetchCatalog(datasetId: '../escape'),
      directoryError(SamahaDirectoryErrorKind.invalidInput),
    );
    await expectLater(
      repository.fetchEntry('../escape'),
      directoryError(SamahaDirectoryErrorKind.invalidInput),
    );
    expect(
      requests,
      hasLength(1),
      reason: 'malformed IDs fail locally without an RPC call',
    );

    final unconfigured = SamahaRepository(
      config: SupabaseClientConfig.resolve(url: '', anonKey: ''),
    );
    addTearDown(unconfigured.dispose);
    await expectLater(
      unconfigured.fetchCatalog(),
      directoryError(SamahaDirectoryErrorKind.configuration),
    );
  });

  test('timeout, network failure and PostgREST PT404/22023 map to stable categories', () async {
    final timeoutRepo = samahaTestRepository(
      handler: (_, _) async => throw TimeoutException('slow'),
    );
    addTearDown(timeoutRepo.dispose);
    await expectLater(
      timeoutRepo.fetchCatalog(),
      directoryError(SamahaDirectoryErrorKind.unavailable),
    );

    final networkRepo = samahaTestRepository(
      handler: (_, _) async => throw http.ClientException('offline'),
    );
    addTearDown(networkRepo.dispose);
    await expectLater(
      networkRepo.fetchCatalog(),
      directoryError(SamahaDirectoryErrorKind.unavailable),
    );

    for (final (status, body, expected) in <(int, String, SamahaDirectoryErrorKind)>[
      (
        404,
        '{"code":"PT404","message":"SAMAHA_DIRECTORY_UNPUBLISHED"}',
        SamahaDirectoryErrorKind.unpublished,
      ),
      (
        404,
        '{"code":"PT404","message":"SAMAHA_DIRECTORY_NOT_FOUND"}',
        SamahaDirectoryErrorKind.notFound,
      ),
      (
        400,
        '{"code":"22023","message":"SAMAHA_INVALID_DATASET_ID"}',
        SamahaDirectoryErrorKind.invalidInput,
      ),
      (
        502,
        '{"code":"invalidResponse"}',
        SamahaDirectoryErrorKind.unavailable,
      ),
    ]) {
      final repo = samahaTestRepository(
        handler:
            (_, _) async => http.Response(
              body,
              status,
              headers: const {'content-type': 'application/json'},
            ),
      );
      addTearDown(repo.dispose);
      await expectLater(
        repo.fetchCatalog(forceRefresh: true),
        directoryError(expected),
      );
    }
  });

  test('valid empty published release is ready and empty, never an error', () async {
    final empty = samahaEmptyRpcSnapshot();
    final repository = samahaTestRepository(snapshot: empty);
    addTearDown(repository.dispose);
    final catalog = await repository.fetchCatalog();
    expect(catalog.isEmpty, isTrue);
    expect(catalog.companies, isEmpty);
    expect(catalog.entries, isEmpty);
    expect(catalog.links, isEmpty);
    expect(catalog.media, isEmpty);
    expect(catalog.release?.counts.values.every((count) => count == 0), isTrue);
  });

  test('non-object RPC JSON is invalidData', () async {
    final repository = samahaTestRepository(
      handler:
          (_, _) async => http.Response(
            '[]',
            200,
            headers: const {'content-type': 'application/json'},
          ),
    );
    addTearDown(repository.dispose);
    await expectLater(
      repository.fetchCatalog(),
      directoryError(SamahaDirectoryErrorKind.invalidData),
    );
  });

  test('incomplete, mixed, unsafe or unverifiable published graphs fail closed as invalidData', () async {
    Future<void> expectInvalid(
      String label,
      Map<String, dynamic> Function(Map<String, dynamic>) mutate,
    ) async {
      final snapshot = mutate(samahaRpcSnapshot());
      final repository = samahaTestRepository(snapshot: snapshot);
      addTearDown(repository.dispose);
      await expectLater(
        repository.fetchCatalog(),
        directoryError(SamahaDirectoryErrorKind.invalidData),
        reason: label,
      );
    }

    await expectInvalid('count mismatch', (s) {
      (s['counts'] as Map<String, dynamic>)['entries'] = 65;
      return s;
    });
    await expectInvalid('model filtered an unapproved row', (s) {
      ((s['companies'] as List).first as Map)['publication_status'] =
          'needs_review';
      return s;
    });
    await expectInvalid('duplicate ID', (s) {
      ((s['links'] as List).first as Map)['id'] =
          ((s['entries'] as List).first as Map)['id'];
      return s;
    });
    await expectInvalid('insecure company website', (s) {
      ((s['companies'] as List).first as Map)['website_url'] =
          'http://samaha-group.com/';
      return s;
    });
    await expectInvalid('snapshot digest disagreement', (s) {
      s['snapshot_sha256'] = List<String>.filled(64, 'c').join();
      return s;
    });
    await expectInvalid('missing provenance', (s) {
      ((s['entries'] as List).first as Map)['source_refs'] = <dynamic>[];
      return s;
    });
    await expectInvalid('contact without subtype fields', (s) {
      final contact =
          (s['entries'] as List).firstWhere((row) => row['kind'] == 'contact')
              as Map;
      (contact['details'] as Map).remove('action_uri');
      return s;
    });
    await expectInvalid('media object hash mismatch', (s) {
      final media = (s['media'] as List).first as Map;
      media['storage_path'] = (media['storage_path'] as String).replaceFirst(
        RegExp(r'_[0-9a-f]{16}\.'),
        '_0000000000000000.',
      );
      return s;
    });
    await expectInvalid('injected Hassan Ali portrait', (s) {
      final donor = Map<String, dynamic>.from(
        (s['media'] as List).first as Map,
      );
      donor['entry_id'] = 'team_live_e97bf38';
      donor['alt_text'] = <String, String>{'en': 'Hassan Ali'};
      (s['media'] as List)[0] = donor;
      return s;
    });

    // Active pointer moved mid-flight: active read must not cache a stale
    // release as active; it surfaces retryable unavailability instead.
    final moved = samahaRpcSnapshot(isActive: false);
    final movedRepo = samahaTestRepository(snapshot: moved);
    addTearDown(movedRepo.dispose);
    await expectLater(
      movedRepo.fetchCatalog(),
      directoryError(SamahaDirectoryErrorKind.unavailable),
    );
  });

  test('bundled Arabic font and its redistribution license remain packaged', () async {
    final font = await rootBundle.load(
      'assets/fonts/samaha/DirectoryArabic-Regular.ttf',
    );
    final license = await rootBundle.loadString(
      'assets/fonts/samaha/OFL.txt',
    );
    expect(font.lengthInBytes, greaterThan(100000));
    expect(license, contains('SIL OPEN FONT LICENSE Version 1.1'));
    expect(license, contains('Copyright 2022 The Noto Project Authors'));
  });

  test('production Samaha code is RPC-only with no bundled JSON fallback or account coupling', () {
    final forbidden = RegExp(
      r'AssetBundle|rootBundle|loadString|DefaultAssetBundle|'
      r'assets/data/samaha|asset_path|SamahaAssetException|'
      r'SamahaOfflineDirectory|/samaha/offline|'
      r'auth_service|product_model|app_repository|session_controller|'
      r'cached_network_image',
    );
    final featureFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where(
          (file) => file.path.contains('samaha') && file.path.endsWith('.dart'),
        );
    expect(featureFiles, isNotEmpty);
    for (final file in featureFiles) {
      final raw = file.readAsStringSync();
      final code = raw.replaceAll(RegExp(r'//[^\n]*'), '');
      expect(forbidden.hasMatch(raw), isFalse, reason: file.path);
      expect(forbidden.hasMatch(code), isFalse, reason: file.path);
      expect(raw.contains('support/samaha_fixtures'), isFalse);
      expect(code.contains('dart:io'), isFalse, reason: file.path);
    }
    final repoSource = File(
      'lib/services/samaha_repository.dart',
    ).readAsStringSync();
    expect(repoSource, contains('invokeSupabasePublicRpc'));
    expect(repoSource, contains(SamahaRepository.snapshotRpc));
    expect(repoSource, contains(SamahaRepository.entryRpc));

    final configScreen = File(
      'lib/views/configuration/supabase_config_error_screen.dart',
    ).readAsStringSync();
    expect(configScreen.contains('SamahaDirectoryEntryButton'), isFalse);

    final operational = File(
      'lib/services/app_repository.dart',
    ).readAsStringSync();
    expect(operational.toLowerCase(), isNot(contains('samaha')));
    final home = File('lib/views/home/homescreen.dart').readAsStringSync();
    expect(home, contains('repository.fetchLawyerPage('));
    expect(home, contains('repository.fetchCategories()'));
    expect(
      home,
      contains('apiClient: SessionScope.read(context).repository.apiClient'),
    );
  });

  test('reviewed source records contain no account, booking or private fields', () {
    final documents = samahaAssetTexts().map(
      (key, value) => MapEntry(key, jsonDecode(value)),
    );
    const forbiddenKeys = {
      'uid',
      'user_id',
      'lawyer_id',
      'auth_user_id',
      'password',
      'access_token',
      'record_decisions',
      'raw_observation',
    };
    void check(dynamic value) {
      if (value is Map) {
        expect(value.keys.toSet().intersection(forbiddenKeys), isEmpty);
        if (value.containsKey('publication_status')) {
          expect(value['publication_status'], 'approved');
        }
        for (final child in value.values) {
          check(child);
        }
      } else if (value is List) {
        for (final child in value) {
          check(child);
        }
      }
    }

    for (final document in documents.values) {
      check(document);
    }
  });
}
