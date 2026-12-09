import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legalserviceapp/config/d05_lawyer_portrait_map.dart';
import 'package:legalserviceapp/services/public_image_url_resolver.dart';
import 'package:legalserviceapp/widgets/user_initials_avatar.dart';

const String _prodOrigin = 'https://qqfzbecwhewswkyxgebu.supabase.co';
const String _jennaObject =
    'published/samaha-local-2026-11-02-visual/'
    'media_team_live_6869347_d7887a89735a914d.png';
const String _jennaAsset =
    'assets/images/samaha/portrait_team_live_6869347.png';
const String _jennaUrl =
    '$_prodOrigin/storage/v1/object/public/$d05MediaBucket/$_jennaObject';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    '16 D-05 pairs match reviewed media.json metadata and bundled 250x350 twins',
    () async {
      expect(d05VerifiedPortraitAssets.length, 16);
      final rawMedia =
          (jsonDecode(
                File(
                  'assets/data/samaha/media.json',
                ).readAsStringSync(),
              )['media']
              as List)
              .cast<Map<String, dynamic>>();
      final byId = <String, Map<String, dynamic>>{
        for (final row in rawMedia) row['id'] as String: row,
      };
      final pattern = RegExp(
        r'^published/samaha-local-2026-11-02-visual/'
        r'media_(team_[a-z0-9_]+)_([0-9a-f]{16})[.](png|jpg)$',
      );
      final seenEntries = <String>{};
      for (final entry in d05VerifiedPortraitAssets.entries) {
        final match = pattern.firstMatch(entry.key);
        expect(match, isNotNull, reason: entry.key);
        final entryId = match!.group(1)!;
        final sha16 = match.group(2)!;
        final ext = match.group(3)!;
        seenEntries.add(entryId);
        final media = byId['media_$entryId']!;
        expect(media['entry_id'], entryId);
        expect(media['association_status'], 'verified_source_card');
        expect(media['publication_status'], 'approved');
        expect(media['asset_path'], entry.value);
        expect(entry.value, 'assets/images/samaha/portrait_$entryId.$ext');
        expect(
          (media['original_sha256'] as String).startsWith(sha16),
          isTrue,
          reason: entry.key,
        );
        expect(seenEntries.contains('team_live_e97bf38'), isFalse);
        expect(seenEntries.contains('team_live_a1af742'), isFalse);

        final bytes = File(entry.value).readAsBytesSync();
        expect(bytes.length, greaterThan(0), reason: entry.value);
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        expect(frame.image.width, 250, reason: entry.value);
        expect(frame.image.height, 350, reason: entry.value);
        frame.image.dispose();
        codec.dispose();

        final httpsUrl =
            '$_prodOrigin/storage/v1/object/public/$d05MediaBucket/${entry.key}';
        expect(d05VerifiedLawyerPortraitAsset(httpsUrl), entry.value);
        expect(
          d05VerifiedLawyerPortraitAsset('$d05MediaBucket/${entry.key}'),
          entry.value,
        );
      }
      expect(seenEntries.length, 16);
    },
  );

  test(
    'rejects unverified, foreign-host, tampered, withheld and raw asset values',
    () {
      final bad = <String?>[
        null,
        '',
        '   ',
        _jennaAsset,
        'images/other_person.png',
        'http://$d05ProdSupabaseHost/storage/v1/object/public/'
            '$d05MediaBucket/$_jennaObject',
        'https://evil.example/storage/v1/object/public/'
            '$d05MediaBucket/$_jennaObject',
        '$_jennaUrl?token=x',
        '$_jennaUrl#frag',
        'https://$d05ProdSupabaseHost/storage/v1/object/public/'
            'legal-documents/$_jennaObject',
        '$d05MediaBucket/published/samaha-local-2026-11-02-visual/'
            'media_team_live_6869347_0000000000000000.png',
        '$d05MediaBucket/published/samaha-local-2026-11-02-visual/'
            'media_team_live_e97bf38_0000000000000000.jpg',
        '$d05MediaBucket/published/samaha-local-2026-11-02-visual/'
            'media_team_live_a1af742_0000000000000000.png',
        '$d05MediaBucket/published/3. samaha-local-2026-11-02-visual/'
            'media_team_live_6869347_d7887a89735a914d.png',
        '$d05MediaBucket/../$_jennaObject',
        'lawyer-avatars/uid-1/sara.png',
        // The 4 excluded live lawyers' original hotlinks never map to a twin.
        'https://samaha-group.com/wp-content/uploads/elementor/thumbs/'
            '4-reqfjanv52ymn5lsws369mi08g5ezg8cts1jna7fho.jpeg',
        'https://samaha-group.com/wp-content/uploads/elementor/thumbs/'
            'WhatsApp-Image-2025-10-13-at-3.04.02-PM-'
            'rd5bf66h8qzp6jysg69pzcfwbzx7pfgvc6eqxckze4.jpeg',
        'https://samaha-group.com/wp-content/uploads/elementor/thumbs/'
            'WhatsApp-Image-2026-07-28-at-4.25.55-PM-'
            'rr49whkngnntidpep7lxzz8cnyh2c5jv3jr8i6tru4.jpeg',
        'https://samaha-group.com/wp-content/uploads/elementor/thumbs/'
            '%D8%AA%D8%B5%D9%85%D9%8A%D9%85-%D8%A8%D8%AF%D9%88%D9%86-'
            '%D8%B9%D9%86%D9%88%D8%A7%D9%86-2-'
            'rk7d14zx7ef9cdn0ltqapa5hi469ep97wm4b5e8i7g.png',
      ];
      for (final value in bad) {
        expect(
          d05VerifiedLawyerPortraitAsset(value),
          isNull,
          reason: value,
        );
      }
      // Shared URL resolver is untouched: raw asset strings stay rejected.
      expect(
        resolvePublicImageUrl(
          supabaseUrl: _prodOrigin,
          rawValue: _jennaAsset,
        ),
        isNull,
      );
    },
  );

  testWidgets(
    'PublicInitialsPortrait keeps URL primary and uses exact D-05 twin on load failure or offline key',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 100,
                height: 140,
                child: PublicInitialsPortrait(
                  name: 'Jenna Kadhum',
                  rawImage: _jennaUrl,
                  supabaseUrl: _prodOrigin,
                  width: 100,
                  height: 140,
                ),
              ),
            ),
          ),
        ),
      );
      final network = tester.widget<Image>(
        find.byKey(const ValueKey('public-portrait-network-image')),
      );
      expect((network.image as NetworkImage).url, _jennaUrl);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final local = tester.widget<Image>(
        find.byKey(const ValueKey('d05-verified-portrait-asset')),
      );
      expect((local.image as AssetImage).assetName, _jennaAsset);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);

      // Canonical relative key still paints its verified twin even when no
      // project base URL is supplied (offline/isolated preview).
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 100,
                height: 140,
                child: PublicInitialsPortrait(
                  name: 'Jenna Kadhum',
                  rawImage: '$d05MediaBucket/$_jennaObject',
                  supabaseUrl: '',
                  width: 100,
                  height: 140,
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('public-portrait-network-image')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('d05-verified-portrait-asset')),
        findsOneWidget,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);

      // Non-D-05 keys keep the original initials-on-error behavior.
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 100,
                height: 140,
                child: PublicInitialsPortrait(
                  name: 'Mona Hassan',
                  rawImage: 'lawyer-avatars/lawyer-1/mona.png',
                  supabaseUrl: _prodOrigin,
                  width: 100,
                  height: 140,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.byKey(const ValueKey('d05-verified-portrait-asset')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('public-portrait-initials')),
        findsOneWidget,
      );
      expect(find.text('MH'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'UserInitialsAvatar uses bundled twin for exact D-05 URL and strict rules otherwise',
    (tester) async {
      Future<void> pump(String? value) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: UserInitialsAvatar(
                name: 'Jenna Kadhum',
                imageUrl: value,
                supabaseUrl: _prodOrigin,
              ),
            ),
          ),
        ),
      );

      await pump(_jennaUrl);
      var avatar = tester.widget<CircleAvatar>(
        find.byKey(const ValueKey('user-initials-avatar')),
      );
      expect(
        (avatar.foregroundImage as AssetImage?)?.assetName,
        _jennaAsset,
      );
      expect(avatar.onForegroundImageError, isNotNull);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);

      await pump('lawyer-avatars/uid-1/sara.png');
      avatar = tester.widget<CircleAvatar>(
        find.byKey(const ValueKey('user-initials-avatar')),
      );
      expect(
        (avatar.foregroundImage as NetworkImage?)?.url,
        '$_prodOrigin/storage/v1/object/public/lawyer-avatars/uid-1/sara.png',
      );
      expect(avatar.onForegroundImageError, isNotNull);

      await pump(_jennaAsset);
      avatar = tester.widget<CircleAvatar>(
        find.byKey(const ValueKey('user-initials-avatar')),
      );
      expect(avatar.foregroundImage, isNull);
      expect(avatar.onForegroundImageError, isNull);
      expect(tester.takeException(), isNull);
    },
  );
}
