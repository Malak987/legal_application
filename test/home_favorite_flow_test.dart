import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legalserviceapp/commonwidgets/product_card.dart';
import 'package:legalserviceapp/services/auth_service.dart';
import 'package:legalserviceapp/state/session_controller.dart';
import 'package:legalserviceapp/state/session_scope.dart';
import 'package:legalserviceapp/views/home/homescreen.dart';

import 'support/fakes.dart';
import 'support/samaha_fixtures.dart';
import 'samaha_screens_test.dart' show lawyer, lawyerPage;

void main() {
  testWidgets(
    'home heart saves and removes via Supabase and reloads confirmed state',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var favorite = false;
      var adds = 0;
      var removes = 0;
      var refuseAdd = false;
      final gateway = FakeAuthGateway(
        initialUser: const AuthUser(uid: 'uid-1', email: 'sara@example.com'),
      );
      final api = testApiClient(
        currentUidProvider: () => gateway.currentUser?.uid,
        userProfile: profileJson(),
        handler: (request, _) async {
          final samaha = maybeSamahaRpcResponse(request);
          if (samaha != null) return samaha;
          if (request.url.path.endsWith('/lawyers')) {
            return lawyerPage([lawyer(0)], total: 1);
          }
          if (request.url.path.endsWith('/legal_categories')) {
            return supabaseOk([]);
          }
          if (request.url.path.endsWith('/favorites') &&
              request.method == 'GET') {
            return supabaseOk(
              favorite
                  ? [
                    {
                      'id': 'fav-1',
                      'lawyer_id': 'lawyer-0',
                      'user_id': 'uid-1',
                    },
                  ]
                  : [],
              headers: {'content-range': favorite ? '0-0/1' : '*/0'},
            );
          }
          if (request.url.path.endsWith('/rpc/rpc_favorite_add')) {
            adds++;
            if (refuseAdd) return supabaseError(503, 'Could not save favorite');
            favorite = true;
            return supabaseOk({'id': 'fav-1', 'lawyer_id': 'lawyer-0'});
          }
          if (request.url.path.endsWith('/favorites') &&
              request.method == 'DELETE') {
            removes++;
            favorite = false;
            return supabaseOk([
              {'id': 'fav-1'},
            ]);
          }
          return supabaseOk([]);
        },
      );
      final session = SessionController(
        auth: AuthService(gateway: gateway, api: api),
      );
      session.start();
      await tester.runAsync(() async {
        for (var i = 0; i < 5; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 2));
        }
      });
      expect(session.isSignedIn, isTrue);
      await tester.pumpWidget(
        SessionScope(
          controller: session,
          child: const MaterialApp(home: HomePage()),
        ),
      );
      await tester.pumpAndSettle();
      final scroll =
          find
              .descendant(
                of: find.byKey(const PageStorageKey('legal-home-scroll')),
                matching: find.byType(Scrollable),
              )
              .first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('home-lawyer-lawyer-0')),
        300,
        scrollable: scroll,
      );
      await tester.pumpAndSettle();
      final card = find.byType(ProductCard);
      expect(tester.widget<ProductCard>(card).isFavorited, isFalse);
      await tester.tap(
        find.descendant(of: card, matching: find.byIcon(Icons.favorite_border)),
      );
      await tester.pumpAndSettle();
      expect(adds, 1);
      expect(tester.widget<ProductCard>(card).isFavorited, isTrue);
      await tester.tap(
        find.descendant(of: card, matching: find.byIcon(Icons.favorite)),
      );
      await tester.pumpAndSettle();
      expect(removes, 1);
      expect(tester.widget<ProductCard>(card).isFavorited, isFalse);
      refuseAdd = true;
      await tester.tap(
        find.descendant(of: card, matching: find.byIcon(Icons.favorite_border)),
      );
      await tester.pumpAndSettle();
      expect(adds, 2);
      expect(tester.widget<ProductCard>(card).isFavorited, isFalse);
      expect(find.byType(SnackBar), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      session.dispose();
      gateway.dispose();
      api.dispose();
    },
  );
}
