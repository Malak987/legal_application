import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legalserviceapp/models/samaha_catalog.dart';
import 'package:legalserviceapp/views/samaha/samaha_widgets.dart';

import 'support/samaha_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    '26 company-supplied Storage media records keep unverified source rights separate and match the reviewed 250x350 files',
    () async {
      final repository = samahaTestRepository();
      addTearDown(repository.dispose);
      final catalog = await repository.fetchCatalog();
      final rawMedia =
          (jsonDecode(
                File(
                  'assets/data/samaha/media.json',
                ).readAsStringSync(),
              )['media']
              as List)
              .cast<Map<String, dynamic>>();
      final rawById = <String, Map<String, dynamic>>{
        for (final row in rawMedia) row['id'] as String: row,
      };

      expect(catalog.media.length, 26);
      expect(catalog.release?.datasetId, samahaReviewedDatasetId);
      for (final media in catalog.media) {
        final person = catalog.entry(media.entryId!)!;
        expect(person.kind, SamahaEntryKind.person);
        expect(media.altText.en, person.title.en);
        expect(media.sourcePageUrl, 'https://samaha-group.com/');
        expect(Uri.parse(media.originalImageUrl).host, 'samaha-group.com');
        expect(media.isSourceReference, isTrue);
        expect(
          media.isPermitted,
          isFalse,
          reason: 'Company-supplied does not mean open/documented licence.',
        );
        expect(media.publicationBasis, 'company_supplied');
        expect(media.rights, 'unverified');
        expect(media.storageBucket, 'samaha-directory-media');
        expect(media.permissionEvidence, contains('2026-11-02'));
        expect(media.permissionEvidence, contains('user declaration'));
        expect(media.permissionEvidence, contains('no permission document'));
        expect(media.displayPolicy, 'user_declared_permission');
        expect(
          media.imageUrl(samahaTestSupabaseUrl),
          '$samahaTestSupabaseUrl/storage/v1/object/public/'
          'samaha-directory-media/${media.storagePath}',
        );
        // Insecure project base never produces an image URL.
        expect(
          media.imageUrl('http://samaha-fixture.supabase.co'),
          isNull,
        );

        final raw = rawById[media.id]!;
        final bytes = File(raw['asset_path'] as String).readAsBytesSync();
        expect(media.byteSize, bytes.length);
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        expect(frame.image.width, 250);
        expect(frame.image.height, 350);
        expect(media.width, 250);
        expect(media.height, 350);
        frame.image.dispose();
        codec.dispose();
      }
    },
  );

  test(
    'live duplicates do not become extra profiles and ambiguous images remain withheld',
    () {
      final catalog = SamahaCatalog.fromJson(samahaFixture());
      final people = catalog.find(SamahaEntryKind.person);
      expect(people.length, 28);
      for (final name in ['Rushel virina', 'JENNA KADHUM', 'Amani Emara']) {
        expect(people.where((p) => p.title.en == name).length, 1);
      }
      for (final entry in SamahaMedia.withheldPortraits.entries) {
        final person = people.singleWhere((p) => p.id == entry.key);
        expect(person.title.en, entry.value);
        expect(catalog.image(person.companyId, entryId: person.id), isNull);
        expect(person.sourceNote.isEmpty, isFalse);
      }
      expect(
        people.where(
          (p) =>
              p.title.en == 'Hussein bayoumi' || p.title.en == 'Osheen Hamdy',
        ),
        isEmpty,
      );
      final amani = people.singleWhere((p) => p.title.en == 'Amani Emara');
      expect(amani.role.isEmpty, isTrue);
      expect(amani.roleVariants.length, 2);
      expect(
        people.every((p) => p.body.isEmpty && p.specialties.isEmpty),
        isTrue,
      );
    },
  );

  test(
    'reference display requires exact provenance, subject binding, hash-pinned Storage key and separate publication basis',
    () {
      for (final change
          in <String, Object?>{
            'source_rights_status': 'restricted',
            'publication_basis': 'unverified',
            'display_policy': 'source_attributed_reference',
            'permission_evidence': '',
            'association_status': 'needs_review',
            'source_card_sha256': '',
            'original_image_url': 'https://example.invalid/unrelated.jpg',
            'source_page_url': 'http://samaha-group.com/',
            'media_role': 'logo',
            'storage_path':
                'published/$samahaReviewedDatasetId/../unrelated.jpg',
            'storage_bucket': 'legal-documents',
            'entry_id': 'team_3fdf7ddc2692ca',
          }.entries) {
        final data = samahaFixture();
        final original = Map<String, dynamic>.from(
          (data['media'] as List).firstWhere(
            (m) => m['entry_id'] == 'team_ac6ff7a2d5ac93',
          ),
        );
        original[change.key] = change.value;
        if (change.key == 'source_rights_status') {
          original['rights_status'] = change.value;
        }
        data['media'] = [original];
        expect(SamahaCatalog.fromJson(data).media, isEmpty, reason: change.key);
      }
    },
  );

  test(
    'withheld Hassan Ali and Sherif El-Sebaie reject source-card portraits even if a server row were injected',
    () {
      for (final withheld in SamahaMedia.withheldPortraits.entries) {
        final data = samahaFixture();
        final person =
            (data['entries'] as List).firstWhere(
                  (row) => row['id'] == withheld.key,
                )
                as Map<String, dynamic>;
        final donor = Map<String, dynamic>.from(
          (data['media'] as List).first as Map,
        );
        donor['entry_id'] = withheld.key;
        donor['alt_text'] = <String, String>{'en': withheld.value};
        data['media'] = <Map<String, dynamic>>[donor];
        expect(
          SamahaCatalog.fromJson(data).media,
          isEmpty,
          reason: '${withheld.value} must remain portraitless',
        );
        expect(person['details']['portrait_status'], 'association_under_review');
      }
    },
  );

  test(
    'original URLs survive in every team content record, including withheld photographs',
    () {
      final doc = jsonDecode(
        File('assets/data/samaha/team.json').readAsStringSync(),
      );
      for (final person in doc['people'] as List) {
        expect(
          person['details']['source_page_url'],
          'https://samaha-group.com/',
        );
        expect(
          (person['details']['original_image_url'] as String).startsWith(
            'https://samaha-group.com/wp-content/uploads/',
          ),
          isTrue,
        );
        expect(person['details']['image_rights_status'], 'unverified');
        expect(person.containsKey('auth_user_id'), isFalse);
        expect(person.containsKey('lawyer_id'), isFalse);
      }
    },
  );

  testWidgets(
    'missing or invalid media shows a neutral fallback; valid media resolves HTTPS NetworkImage and falls back on load error',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SamahaImage(
              media: null,
              language: 'en',
              fallback: Icons.person_outline,
              size: 120,
              height: 144,
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.person_outline), findsOneWidget);
      expect(find.byType(Image), findsNothing);

      final fixture = samahaFixture();
      final licensed = SamahaMedia.fromJson(samahaMediaFixture(fixture));
      // Without valid configured HTTPS base URL, fail closed to initials/icon.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SamahaImage(
              media: licensed,
              language: 'ar',
              fallback: Icons.person_outline,
              size: 120,
              height: 144,
              supabaseUrl: '',
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.person_outline), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(tester.takeException(), isNull);

      final reviewed = SamahaMedia.fromJson(
        ((fixture['media'] as List).first as Map).cast<String, dynamic>(),
      );
      final expectedUrl = reviewed.imageUrl(samahaTestSupabaseUrl)!;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SamahaImage(
              media: reviewed,
              language: 'en',
              fallback: Icons.person_outline,
              size: 120,
              height: 144,
              supabaseUrl: samahaTestSupabaseUrl,
              expectedDatasetId: samahaReviewedDatasetId,
            ),
          ),
        ),
      );
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.image, isA<NetworkImage>());
      expect((image.image as NetworkImage).url, expectedUrl);
      // The widget-test HTTP client returns 400 for network images; the error
      // builder must turn that into the neutral icon without an uncaught error.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.byKey(const ValueKey('samaha-image-fallback')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.person_outline), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
