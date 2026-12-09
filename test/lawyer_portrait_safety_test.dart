import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legalserviceapp/commonwidgets/product_card.dart';
import 'package:legalserviceapp/config/supabase_client_config.dart';
import 'package:legalserviceapp/services/auth_service.dart';
import 'package:legalserviceapp/state/session_controller.dart';
import 'package:legalserviceapp/state/session_scope.dart';
import 'package:legalserviceapp/views/favorites/favorite_screen.dart';
import 'package:legalserviceapp/widgets/user_initials_avatar.dart';

import 'support/fakes.dart';
import 'support/samaha_fixtures.dart';

void main() {
  test(
    'initialsFor handles multi-word, single-word, Arabic and empty names safely',
    () {
      expect(UserInitialsAvatar.initialsFor('Sara Ali'), 'SA');
      expect(UserInitialsAvatar.initialsFor('  Yazan   Al bakheet  '), 'YA');
      expect(UserInitialsAvatar.initialsFor('Mona'), 'MO');
      expect(UserInitialsAvatar.initialsFor('L'), 'L');
      expect(UserInitialsAvatar.initialsFor('أحمد'), 'أح');
      expect(UserInitialsAvatar.initialsFor('أحمد سماحة'), 'أس');
      expect(UserInitialsAvatar.initialsFor(''), 'SL');
      expect(UserInitialsAvatar.initialsFor('   '), 'SL');
    },
  );

  testWidgets(
    'UserInitialsAvatar rejects HTTP, stock, private and traversal values and uses HTTPS/Storage only',
    (tester) async {
      Future<void> pumpAvatar(String? image) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: UserInitialsAvatar(
                name: 'Sara Ali',
                imageUrl: image,
                radius: 24,
                supabaseUrl: samahaTestSupabaseUrl,
              ),
            ),
          ),
        ),
      );

      for (final bad in <String?>[
        null,
        '',
        'images/lawyer2.png',
        'lawyer2.png',
        'http://cdn.example.com/sara.png',
        'httpx://evil.example/sara.png',
        'legal-documents/private/sara.png',
        'lawyer-avatars/../secret.png',
      ]) {
        await pumpAvatar(bad);
        final avatar = tester.widget<CircleAvatar>(
          find.byKey(const ValueKey('user-initials-avatar')),
        );
        expect(avatar.foregroundImage, isNull, reason: bad);
        expect(avatar.onForegroundImageError, isNull);
        expect(find.text('SA'), findsOneWidget);
      }

      await pumpAvatar('lawyer-avatars/uid-1/sara.png');
      var avatar = tester.widget<CircleAvatar>(
        find.byKey(const ValueKey('user-initials-avatar')),
      );
      expect(
        (avatar.foregroundImage as NetworkImage?)?.url,
        '$samahaTestSupabaseUrl/storage/v1/object/public/'
        'lawyer-avatars/uid-1/sara.png',
      );
      expect(avatar.onForegroundImageError, isNotNull);
      expect(find.text('SA'), findsOneWidget);

      await pumpAvatar('https://cdn.example.com/sara.png');
      avatar = tester.widget<CircleAvatar>(
        find.byKey(const ValueKey('user-initials-avatar')),
      );
      expect(
        (avatar.foregroundImage as NetworkImage?)?.url,
        'https://cdn.example.com/sara.png',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ProductCard loads allowlisted portraits and rejects unsafe image paths',
    (tester) async {
      Future<void> pumpCard(String imagePath) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 220,
                height: 320,
                child: ProductCard(
                  imagePath: imagePath,
                  name: 'Mona Hassan',
                  price: 'EGP 500',
                ),
              ),
            ),
          ),
        ),
      );

      for (final bad in <String>[
        '',
        'images/other_person.png',
        'assets/images/samaha/team_live_7a6664b.png',
        'http://insecure.example/mona.png',
        'httpx://not-a-url.example/mona.png',
        'legal-documents/case/mona.png',
      ]) {
        await pumpCard(bad);
        expect(find.byType(Image), findsNothing, reason: bad);
        expect(
          find.byKey(const ValueKey('public-portrait-initials')),
          findsOneWidget,
          reason: bad,
        );
        expect(find.text('MH'), findsOneWidget, reason: bad);
        expect(tester.takeException(), isNull);
      }

      for (final asset in [
        'images/lawyer2.png',
        'images/lawyer3.png',
        'images/lawyer4.jpg',
        'images/lawyer10.jpg',
      ]) {
        await pumpCard(asset);
        final image = tester.widget<Image>(
          find.byKey(const ValueKey('public-portrait-bundled-image')),
        );
        expect((image.image as AssetImage).assetName, asset);
        expect(tester.takeException(), isNull);
      }

      // Compiled config carries the default project URL even without a
      // SessionScope: a well-formed public key resolves canonically, then a
      // failed image load swaps in the lawyer's own initials.
      await pumpCard('lawyer-avatars/lawyer-1/mona.png');
      final networkImage = tester.widget<Image>(
        find.byKey(const ValueKey('public-portrait-network-image')),
      );
      final baseUrl = SupabaseClientConfig.environment.url;
      expect(baseUrl, isNotEmpty);
      expect(
        (networkImage.image as NetworkImage).url,
        '$baseUrl/storage/v1/object/public/lawyer-avatars/lawyer-1/mona.png',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.byKey(const ValueKey('public-portrait-initials')),
        findsOneWidget,
      );
      expect(find.text('MH'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // An explicitly empty project origin still fails closed on the same key.
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 110,
                height: 80,
                child: PublicInitialsPortrait(
                  name: 'Mona Hassan',
                  rawImage: 'lawyer-avatars/lawyer-1/mona.png',
                  supabaseUrl: '',
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(Image), findsNothing);
      expect(
        find.byKey(const ValueKey('public-portrait-initials')),
        findsOneWidget,
      );
      expect(find.text('MH'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'FavoriteScreen renders joined favorite lawyers through PublicInitialsPortrait without stock images',
    (tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final gateway = FakeAuthGateway();
      addTearDown(gateway.dispose);
      final api = testApiClient(
        userProfile: profileJson(),
        handler: (request, _) async {
          if (request.url.path.endsWith('/favorites')) {
            return supabaseOk(
              <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'fav-1',
                  'user_id': 'uid-1',
                  'lawyer_id': 'lawyer-1',
                  'created_at': '2026-12-01T00:00:00Z',
                },
              ],
              headers: const <String, String>{'content-range': '0-0/1'},
            );
          }
          if (request.url.path.endsWith('/lawyers')) {
            return supabaseOk(<Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'lawyer-1',
                'name': 'Mona Hassan',
                'image': 'images/lawyer2.png',
                'specialty': 'Family law',
                'price': 'EGP 500',
              },
            ]);
          }
          return supabaseOk(<dynamic>[]);
        },
      );
      addTearDown(api.dispose);
      final session = SessionController(
        auth: AuthService(gateway: gateway, api: api),
      );
      addTearDown(session.dispose);
      session.start();
      gateway.emit(const AuthUser(uid: 'uid-1', email: 'sara@example.com'));
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpWidget(
        SessionScope(
          controller: session,
          child: const MaterialApp(home: FavoriteScreen()),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Mona Hassan'), findsOneWidget);
      expect(find.byType(PublicInitialsPortrait), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(
        find.byKey(const ValueKey('public-portrait-initials')),
        findsOneWidget,
      );
      expect(find.text('MH'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PublicInitialsPortrait resolves configured Storage key to NetworkImage and recovers to initials on error',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 110,
                height: 80,
                child: PublicInitialsPortrait(
                  name: 'Mona Hassan',
                  rawImage: 'lawyer-avatars/lawyer-1/mona.png',
                  supabaseUrl: samahaTestSupabaseUrl,
                ),
              ),
            ),
          ),
        ),
      );
      final image = tester.widget<Image>(
        find.byKey(const ValueKey('public-portrait-network-image')),
      );
      expect(
        (image.image as NetworkImage).url,
        '$samahaTestSupabaseUrl/storage/v1/object/public/'
        'lawyer-avatars/lawyer-1/mona.png',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.byKey(const ValueKey('public-portrait-initials')),
        findsOneWidget,
      );
      expect(find.text('MH'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'all lawyer/user surfaces share the safe portrait widget',
    () {
      const files = <String>[
        'lib/widgets/user_initials_avatar.dart',
        'lib/commonwidgets/product_card.dart',
        'lib/views/home/details.dart',
        'lib/views/favorites/favorite_screen.dart',
        'lib/views/popularlawyers/popularlawyers.dart',
        'lib/views/profile/past_orders.dart',
        'lib/views/order/OrdersHistory/cancelled_orders.dart',
        'lib/views/order/OrdersHistory/completed_orders.dart',
      ];
      for (final path in files.skip(1)) {
        final text = File(path).readAsStringSync();
        expect(text, contains('PublicInitialsPortrait('), reason: path);
        expect(text, contains('user_initials_avatar.dart'), reason: path);
        expect(text.contains('startsWith(\'http\')'), isFalse, reason: path);
      }
      for (final file
          in Directory('lib').listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart')) continue;
        final text = file.readAsStringSync();
        if (file.path.endsWith('public_image_url_resolver.dart') ||
            file.path.endsWith('user_initials_avatar.dart')) {
          continue;
        }
        final code = text.replaceAll(RegExp(r'//[^\n]*'), '');
        expect(code.contains('lawyer2.png'), isFalse, reason: file.path);
      }
    },
  );
}
