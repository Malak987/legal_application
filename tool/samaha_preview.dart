// LOCAL REVIEW ONLY. Production lib/main.dart never imports this entrypoint.
// Uses the ORIGINAL HomePage, SessionScope, repositories and Samaha components.
// Reviewed directory data is projected into the public RPC response shape;
// operational home reads are mocked. No production lib/ fallback is used.
// No live Supabase connection or Auth account; never used by production bootstrap.
import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:legalserviceapp/constants/colors.dart';
import 'package:legalserviceapp/services/api_client.dart';
import 'package:legalserviceapp/services/auth_service.dart';
import 'package:legalserviceapp/services/samaha_repository.dart';
import 'package:legalserviceapp/state/session_controller.dart';
import 'package:legalserviceapp/state/session_scope.dart';
import 'package:legalserviceapp/views/home/homescreen.dart';

Future<void> main() async {
  if (!const bool.fromEnvironment('SAMAHA_LOCAL_PREVIEW')) {
    throw StateError(
      'Local review requires --dart-define=SAMAHA_LOCAL_PREVIEW=true. Use lib/main.dart for the real application.',
    );
  }
  WidgetsFlutterBinding.ensureInitialized();
  const homeFixtures = bool.fromEnvironment('HOME_LAYOUT_FIXTURES');
  final previewScale =
      (double.tryParse(Uri.base.queryParameters['textScale'] ?? '1') ?? 1)
          .clamp(1.0, 2.0)
          .toDouble();
  final fixtureImage = homeFixtures ? await _drawGenericPreviewAvatar() : null;
  // Enable accessible browser navigation for the lifetime of this local review.
  SemanticsBinding.instance.ensureSemantics();
  final directorySnapshot = await _loadPreviewDirectoryRpcSnapshot();
  final api = ApiClient(
    supabaseUrl: 'https://local-preview.invalid',
    supabaseAnonKey: 'local-fixture-not-a-real-key',
    client: MockClient((request) async {
      if (request.method == 'POST' &&
          request.url.path.startsWith('/rest/v1/rpc/rpc_samaha_directory_')) {
        return _previewDirectoryRpc(request, directorySnapshot);
      }
      if (request.method != 'GET') {
        return http.Response('{"message":"Read-only local review"}', 403);
      }
      final table = request.url.pathSegments.last;
      // Operational home sections and the public directory RPC are both
      // isolated in this local MockClient; no live Supabase project is called.
      if (table != 'lawyers' && table != 'legal_categories') {
        return http.Response(
          '{"message":"Operational accounts are unavailable in local review"}',
          403,
        );
      }
      // Explicitly synthetic, opt-in layout records. They exist only in this
      // MockClient; there are no inserts, accounts, Samaha identities or portraits.
      List<Map<String, Object>> rows =
          !homeFixtures
              ? []
              : table == 'legal_categories'
              ? [
                {
                  'id': 'layout-family',
                  'name': 'Family law',
                  'slug': 'family-law',
                },
                {
                  'id': 'layout-business',
                  'name': 'Business law',
                  'slug': 'business-law',
                },
              ]
              : List.generate(22, (index) {
                final n = (index + 1).toString().padLeft(2, '0');
                return {
                  'id': 'layout-demo-$n',
                  'name': 'Layout demo $n · نموذج تجريبي',
                  'category_id':
                      index.isEven ? 'layout-family' : 'layout-business',
                  'specialty':
                      index.isEven
                          ? 'Family law · بيانات تجريبية'
                          : 'Business law · بيانات تجريبية',
                  'price': 'EGP 50',
                  'price_value': 50.0,
                  'rating': 4.5,
                  'image': _fixtureAsset,
                  'bio':
                      'Synthetic layout fixture. Not a real lawyer, identity, account or Samaha profile.',
                };
              });
      for (final field in ['id', 'category_id']) {
        final filter = request.url.queryParameters[field];
        if (filter != null && filter.startsWith('eq.')) {
          rows =
              rows.where((row) => row[field] == filter.substring(3)).toList();
        }
      }
      final offset =
          int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
      final limit =
          int.tryParse(request.url.queryParameters['limit'] ?? '100') ?? 100;
      final page = rows.skip(offset).take(limit).toList();
      return http.Response(
        jsonEncode(page),
        200,
        headers: {
          'content-type': 'application/json; charset=utf-8',
          'content-range':
              page.isEmpty
                  ? '*/${rows.length}'
                  : '$offset-${offset + page.length - 1}/${rows.length}',
        },
      );
    }),
  );
  final session = SessionController(
    auth: AuthService(gateway: _LocalReadOnlyAuth(), api: api),
  );
  runApp(
    DefaultAssetBundle(
      bundle: _PreviewBundle(fixtureImage),
      child: SessionScope(
        controller: session,
        child: MaterialApp(
          title: 'Legal · Samaha local review',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            scaffoldBackgroundColor: AppColors.bgColor,
            colorScheme: ColorScheme.fromSeed(seedColor: AppColors.buttonColor),
          ),
          builder:
              (context, child) => Column(
                children: [
                  Container(
                    width: double.infinity,
                    color: AppColors.buttonColor,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: const Text(
                      homeFixtures
                          ? 'LOCAL UI TEST · Synthetic lawyer cards, not real people · بطاقات اختبار فقط، ليست بيانات أشخاص'
                          : 'LOCAL UI REVIEW · Reviewed dataset via test RPC · Portraits require published Storage (neutral fallback offline)',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.4,
                        color: Colors.white,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                  Expanded(
                    child: MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: TextScaler.linear(previewScale)),
                      child: child!,
                    ),
                  ),
                ],
              ),
          home: const HomePage(),
        ),
      ),
    ),
  );
}

/// Preview-only projection of the reviewed pack into the public RPC envelope.
/// Uses rootBundle so the preview still runs on Flutter Web as well as desktop.
/// `lib/` never reads these assets; production resolves published Storage URLs.
Future<Map<String, dynamic>> _loadPreviewDirectoryRpcSnapshot() async {
  const root = 'assets/data/samaha/';
  const files = <String, String>{
    'companies.json': 'companies',
    'services.json': 'services',
    'team.json': 'people',
    'locations.json': 'locations',
    'faqs.json': 'faqs',
    'contacts.json': 'contacts',
    'relationships.json': 'relationships',
    'media.json': 'media',
  };
  Future<Map<String, dynamic>> read(String file) async =>
      (jsonDecode(await rootBundle.loadString('$root$file')) as Map)
          .cast<String, dynamic>();
  final manifest = await read('manifest.json');
  final datasetId = manifest['dataset_id'] as String;
  final docs = <String, Map<String, dynamic>>{
    for (final file in files.keys) file: await read(file),
  };
  final companies =
      (docs['companies.json']!['companies'] as List)
          .cast<Map<String, dynamic>>();
  final entries = <Map<String, dynamic>>[
    for (final file in const [
      'services.json',
      'team.json',
      'locations.json',
      'faqs.json',
      'contacts.json',
    ])
      ...(docs[file]![files[file]] as List).cast<Map<String, dynamic>>(),
  ];
  final links =
      (docs['relationships.json']!['relationships'] as List)
          .cast<Map<String, dynamic>>();
  final media = <Map<String, dynamic>>[];
  for (final raw
      in (docs['media.json']!['media'] as List).cast<Map<String, dynamic>>()) {
    final assetPath = raw['asset_path'] as String;
    final bytes = await rootBundle.load(assetPath);
    final ext = assetPath.split('.').last;
    final sha = raw['original_sha256'] as String;
    final id = raw['id'] as String;
    media.add(<String, dynamic>{
      'id': id,
      'company_id': raw['company_id'],
      'entry_id': raw['entry_id'],
      'storage_bucket': SamahaRepository.mediaBucket,
      'storage_path':
          'published/$datasetId/${id}_${sha.substring(0, 16)}.$ext',
      'mime_type': ext == 'png' ? 'image/png' : 'image/jpeg',
      'byte_size': bytes.lengthInBytes,
      'width': 250,
      'height': 350,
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
    });
  }
  const sha =
      '5b8c148ac0abf0d0f4e6bf78954b558057318f5be4cda5dc89b5031924be3263';
  return <String, dynamic>{
    'schema_version': 1,
    'dataset_id': datasetId,
    'release_version': 1,
    'content_sha256': sha,
    'snapshot_sha256': sha,
    'is_active': true,
    'published_at': '2026-11-02T11:22:13.642301+00:00',
    'counts': <String, int>{
      'companies': companies.length,
      'divisions': companies.where((row) => row['kind'] == 'division').length,
      'entries': entries.length,
      'links': links.length,
      'media': media.length,
    },
    'companies': companies,
    'entries': entries,
    'links': links,
    'media': media,
  };
}

http.Response _previewDirectoryRpc(
  http.Request request,
  Map<String, dynamic> snapshot,
) {
  http.Response json(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: const {'content-type': 'application/json'},
  );
  final rpc = request.url.pathSegments.last;
  final release = Map<String, dynamic>.from(snapshot)
    ..remove('companies')
    ..remove('entries')
    ..remove('links')
    ..remove('media');
  if (rpc == SamahaRepository.manifestRpc) return json(release);
  if (rpc == SamahaRepository.snapshotRpc) return json(snapshot);
  if (rpc == SamahaRepository.entryRpc) {
    final body =
        (jsonDecode(request.body) as Map).cast<String, dynamic>();
    final id = body['p_entry_id'] as String? ?? '';
    final companies =
        (snapshot['companies'] as List).cast<Map<String, dynamic>>();
    final entries =
        (snapshot['entries'] as List).cast<Map<String, dynamic>>();
    final media = (snapshot['media'] as List).cast<Map<String, dynamic>>();
    final links = (snapshot['links'] as List).cast<Map<String, dynamic>>();
    for (final company in companies) {
      if (company['id'] == id) {
        final scope = <String>{
          id,
          for (final c in companies)
            if (c['parent_id'] == id) c['id'] as String,
        };
        return json(<String, dynamic>{
          'release': release,
          'kind': 'company',
          'company': company,
          'companies':
              companies
                  .where((c) => c['id'] == id || c['parent_id'] == id)
                  .toList(),
          'entry': null,
          'entries':
              entries.where((e) => scope.contains(e['company_id'])).toList(),
          'related': <dynamic>[],
          'contacts':
              entries
                  .where(
                    (e) =>
                        scope.contains(e['company_id']) &&
                        e['kind'] == 'contact',
                  )
                  .toList(),
          'links': links.where((l) => l['company_id'] == id).toList(),
          'media': media.where((m) => m['company_id'] == id).toList(),
        });
      }
    }
    for (final entry in entries) {
      if (entry['id'] != id) continue;
      final relatedLinks =
          links
              .where((l) => l['from_id'] == id || l['to_id'] == id)
              .toList();
      final relatedIds = <String>{
        for (final l in relatedLinks)
          (l['from_id'] == id ? l['to_id'] : l['from_id']) as String,
      };
      return json(<String, dynamic>{
        'release': release,
        'kind': 'entry',
        'company': companies.singleWhere(
          (c) => c['id'] == entry['company_id'],
        ),
        'entry': entry,
        'related':
            entries
                .where((e) => e['id'] != id && relatedIds.contains(e['id']))
                .toList(),
        'contacts':
            entries
                .where(
                  (e) =>
                      e['kind'] == 'contact' &&
                      e['company_id'] == entry['company_id'],
                )
                .toList(),
        'links': relatedLinks,
        'media': media.where((m) => m['entry_id'] == id).toList(),
      });
    }
    return json(<String, String>{
      'code': 'PT404',
      'message': 'SAMAHA_ENTRY_NOT_FOUND',
    }, 404);
  }
  return json(<String, String>{
    'code': 'PGRST202',
    'message': 'Unknown preview RPC',
  }, 404);
}

class _LocalReadOnlyAuth implements AuthGateway {
  @override
  AuthUser? get currentUser => null;
  @override
  Stream<AuthUser?> get authStateChanges => const Stream.empty();
  @override
  Stream<AuthUser?> get sessionChanges => const Stream.empty();
  @override
  Future<AuthUser?> restoreSession({Uri? callbackUri}) async => null;
  @override
  Future<void> signOut() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError(
        'Account actions are unavailable in the local review. Production authentication is unchanged.',
      );
}

// An in-memory geometric avatar, NOT a portrait or an invented identity.
// No production asset, data file, image mapping or asset manifest is changed.
const _fixtureAsset = 'local-preview-only/generic-layout-avatar.png';

Future<ByteData> _drawGenericPreviewAvatar() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 640, 480),
    Paint()..color = const Color(0xFFE9EFF8),
  );
  canvas.drawCircle(const Offset(320, 240), 178, Paint()..color = Colors.white);
  final ink = Paint()..color = const Color(0xFF5079A7);
  canvas.drawCircle(const Offset(320, 170), 54, ink);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(222, 250, 196, 136),
      const Radius.circular(80),
    ),
    ink,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(640, 480);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  if (bytes == null) throw StateError('Could not create local layout fixture');
  return bytes;
}

class _PreviewBundle extends CachingAssetBundle {
  _PreviewBundle(this.fixture);
  final ByteData? fixture;
  @override
  Future<ByteData> load(String key) async {
    if (key == _fixtureAsset && fixture != null) return fixture!;
    return rootBundle.load(key);
  }
}
