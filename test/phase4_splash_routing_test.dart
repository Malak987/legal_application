import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:legalserviceapp/app_bootstrap.dart';
import 'package:legalserviceapp/config/supabase_client_config.dart';
import 'package:legalserviceapp/main.dart';
import 'package:legalserviceapp/state/session_controller.dart';
import 'package:legalserviceapp/views/authentication/reset_password.dart';
import 'package:legalserviceapp/views/home/homescreen.dart';
import 'package:legalserviceapp/views/onboarding/onboarding.dart';
import 'package:legalserviceapp/views/splash/splashscreen.dart';

import 'support/fakes.dart';
import 'support/samaha_fixtures.dart';

const _baseUrl = 'https://test.supabase.co';
const _anonKey = 'sb_publishable_phase4_test_key';
const _uid = '00000000-0000-4000-8000-0000000000bb';

SupabaseClientConfig _config() =>
    SupabaseClientConfig.resolve(url: _baseUrl, anonKey: _anonKey);

Future<void> _realDelay([int ms = 10]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

Future<void> _pumpApp(WidgetTester tester, SessionController session) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MyApp(session: session));
  await tester.pump();
}

/// Advances real async futures inside [runAsync] and renders frames until
/// [done] holds. Bounded so a regression fails an assertion instead of hanging.
Future<void> _until(
  WidgetTester tester,
  bool Function() done, {
  String reason = 'condition not reached',
}) async {
  for (var i = 0; i < 120 && !done(); i++) {
    await tester.runAsync(() => _realDelay(5));
    await tester.pump(const Duration(milliseconds: 50));
  }
  if (!done()) {
    // Finish any in-flight route transition so the failure message shows the
    // actual destination widget tree.
    await tester.pump(const Duration(milliseconds: 400));
  }
  expect(done(), isTrue, reason: reason);
}

/// Completes pushReplacement / pushAndRemoveUntil disposal with a bounded wait
/// so the outgoing route (e.g. SplashScreen) is unmounted before assertions.
Future<void> _finishTransition(WidgetTester tester) {
  return tester.pumpAndSettle(
    const Duration(milliseconds: 50),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

http.Response _homeDirectory(http.Request request) {
  final samaha = maybeSamahaRpcResponse(request);
  if (samaha != null) return samaha;
  if (request.url.path.endsWith('/legal_categories')) {
    return supabaseOk(<dynamic>[
      <String, dynamic>{'id': 'family-law', 'name': 'Family law'},
    ]);
  }
  if (request.url.path.endsWith('/lawyers')) {
    return http.Response(
      jsonEncode(<dynamic>[]),
      200,
      headers: <String, String>{
        'content-type': 'application/json; charset=utf-8',
        'content-range': '*/0',
      },
    );
  }
  return supabaseOk(<dynamic>[]);
}

http.Response _profileOk() => supabaseOk(<dynamic>[
  profileJson(id: _uid, uid: _uid, role: 'user', email: 'sara@example.com'),
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('R2: Splash session-race routing through MyApp', () {
    testWidgets('no persisted session routes to Onboarding, never Home', (
      tester,
    ) async {
      final requests = <String>[];
      final client = MockClient((request) async {
        requests.add('${request.method} ${request.url.path}');
        return _homeDirectory(request);
      });
      final store = MemoryAuthSessionStore();
      final session = createSupabaseSession(
        _config(),
        httpClient: client,
        sessionStore: store,
      );
      addTearDown(session.dispose);
      session.start();

      await _pumpApp(tester, session);
      await _until(
        tester,
        () => find.byType(OnboardingScreen).evaluate().isNotEmpty,
        reason: 'signed-out startup must reach Onboarding',
      );
      await _finishTransition(tester);

      expect(find.byType(SplashScreen), findsNothing);
      expect(find.byType(HomePage), findsNothing);
      expect(find.text('Retry'), findsNothing);
      expect(requests.any((p) => p.contains('/rest/v1/users')), isFalse);
    });

    testWidgets(
      'profile load taking >6s and >8s stays on Splash and auto-routes to Home when late work finishes',
      (tester) async {
        final profileGate = Completer<http.Response>();
        var usersReads = 0;
        final client = MockClient((request) async {
          if (request.url.path == '/auth/v1/token' &&
              request.url.queryParameters['grant_type'] == 'refresh_token') {
            return supabaseOk(<String, dynamic>{
              'access_token': 'restored-access',
              'refresh_token': 'restored-refresh',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': <String, dynamic>{
                'id': _uid,
                'email': 'sara@example.com',
              },
            });
          }
          if (request.url.path == '/rest/v1/users') {
            usersReads++;
            return profileGate.future;
          }
          return _homeDirectory(request);
        });
        final store = MemoryAuthSessionStore()..refreshToken = 'saved-refresh';
        final session = createSupabaseSession(
          _config(),
          httpClient: client,
          sessionStore: store,
        );
        addTearDown(session.dispose);
        session.start();

        await _pumpApp(tester, session);
        // Let refresh_token finish and leave /rest/v1/users pending on gate.
        await _until(
          tester,
          () => usersReads == 1,
          reason: 'profile request must start',
        );

        // Advance fake widget clock past BOTH the old 6s timeout and the old
        // 8s poll window while the real HTTP future is still unresolved.
        await tester.pump(const Duration(seconds: 7));
        expect(find.byType(SplashScreen), findsOneWidget);
        expect(find.byType(OnboardingScreen), findsNothing);
        expect(find.byType(HomePage), findsNothing);
        expect(session.isResolving, isTrue);

        await tester.pump(const Duration(seconds: 3));
        expect(find.byType(OnboardingScreen), findsNothing);
        expect(find.byType(HomePage), findsNothing);

        // Splash itself does not issue duplicate profile reads while waiting.
        expect(usersReads, 1);
        // Late completion (>10s of fake elapsed time) must still win the route.
        await tester.runAsync(() async {
          profileGate.complete(_profileOk());
        });
        await _until(
          tester,
          () => find.byType(HomePage).evaluate().isNotEmpty,
          reason: 'late signedIn resolution must navigate to Home',
        );
        await _finishTransition(tester);

        expect(session.status, SessionStatus.signedIn);
        expect(find.byType(OnboardingScreen), findsNothing);
        expect(find.byType(SplashScreen), findsNothing);
        // Home verifies the authenticated profile again when loading favorites.
        expect(usersReads, 2);
      },
    );

    testWidgets(
      'failed initial profile + failed auto-retry never routes to Onboarding; bounded wait exposes working Retry',
      (tester) async {
        var usersAttempts = 0;
        final client = MockClient((request) async {
          if (request.url.path == '/auth/v1/token' &&
              request.url.queryParameters['grant_type'] == 'refresh_token') {
            return supabaseOk(<String, dynamic>{
              'access_token': 'restored-access',
              'refresh_token': 'restored-refresh',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': <String, dynamic>{
                'id': _uid,
                'email': 'sara@example.com',
              },
            });
          }
          if (request.url.path == '/rest/v1/users') {
            usersAttempts++;
            if (usersAttempts <= 2) {
              return http.Response('{"message":"temporary outage"}', 503);
            }
            return _profileOk();
          }
          return _homeDirectory(request);
        });
        final store = MemoryAuthSessionStore()..refreshToken = 'saved-refresh';
        final session = createSupabaseSession(
          _config(),
          httpClient: client,
          sessionStore: store,
        );
        addTearDown(session.dispose);
        session.start();

        await _pumpApp(tester, session);
        // Initial read (1) fails -> profileUnavailable -> Splash triggers ONE
        // bounded auto-retry (2) which also fails. Must remain authenticated.
        await _until(
          tester,
          () =>
              usersAttempts == 2 &&
              session.status == SessionStatus.profileUnavailable,
          reason: 'initial read and single auto-retry must both run',
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(OnboardingScreen), findsNothing);
        expect(find.byType(HomePage), findsNothing);
        expect(find.byType(SplashScreen), findsOneWidget);
        expect(session.profile, isNull);
        expect(session.user?.uid, _uid);
        expect(session.currentAuthUser?.uid, _uid);

        // Advance past maxInitialWait (12s default) -> recovery actions appear.
        await tester.pump(const Duration(seconds: 13));
        expect(find.byType(OnboardingScreen), findsNothing);
        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('Sign out'), findsOneWidget);
        // Auto-retry ran only once before the manual tap.
        expect(usersAttempts, 2);

        await tester.tap(find.text('Retry'));
        await _until(
          tester,
          () => find.byType(HomePage).evaluate().isNotEmpty,
          reason: 'manual Retry must load the profile and open Home',
        );
        await tester.pump(const Duration(milliseconds: 400));

        // Third read is the manual retry; Home then verifies the profile once
        // more when it loads the authenticated favorites list.
        expect(usersAttempts, 4);
        expect(session.status, SessionStatus.signedIn);
        expect(find.byType(OnboardingScreen), findsNothing);
      },
    );

    testWidgets(
      'persistent profile failure keeps session out of Onboarding until explicit Sign out',
      (tester) async {
        var logoutCalls = 0;
        final client = MockClient((request) async {
          if (request.url.path == '/auth/v1/token' &&
              request.url.queryParameters['grant_type'] == 'refresh_token') {
            return supabaseOk(<String, dynamic>{
              'access_token': 'restored-access',
              'refresh_token': 'restored-refresh',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': <String, dynamic>{
                'id': _uid,
                'email': 'sara@example.com',
              },
            });
          }
          if (request.url.path == '/rest/v1/users') {
            return http.Response('{"message":"still offline"}', 503);
          }
          if (request.url.path == '/auth/v1/logout') {
            logoutCalls++;
            return http.Response('', 204);
          }
          return _homeDirectory(request);
        });
        final store = MemoryAuthSessionStore()..refreshToken = 'saved-refresh';
        final session = createSupabaseSession(
          _config(),
          httpClient: client,
          sessionStore: store,
        );
        addTearDown(session.dispose);
        session.start();

        await _pumpApp(tester, session);
        await _until(
          tester,
          () =>
              session.status == SessionStatus.profileUnavailable &&
              !session.isBusy,
        );
        await tester.pump(const Duration(seconds: 13));
        expect(find.byType(OnboardingScreen), findsNothing);

        await tester.tap(find.text('Sign out'));
        await _until(
          tester,
          () => find.byType(OnboardingScreen).evaluate().isNotEmpty,
          reason:
              'explicit Sign out must clear the session and route to Onboarding',
        );
        await tester.pump(const Duration(milliseconds: 400));

        expect(logoutCalls, 1);
        expect(store.refreshToken, isNull);
        expect(session.status, SessionStatus.signedOut);
      },
    );

    testWidgets(
      'recovery callback owns routing to ResetPasswordScreen while Splash stays inert',
      (tester) async {
        // testWidgets defaults to Android, whose allow-listed redirect is
        // legalserviceapp://auth-callback; this callback targets the iOS URL.
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        try {
          final client = MockClient((request) async {
            if (request.url.path == '/auth/v1/user') {
              return supabaseOk(<String, dynamic>{
                'id': _uid,
                'email': 'sara@example.com',
              });
            }
            return _homeDirectory(request);
          });
          final session = createSupabaseSession(
            _config(),
            httpClient: client,
            sessionStore: MemoryAuthSessionStore(),
          );
          addTearDown(session.dispose);
          session.start(
            initialCallbackUri: Uri.parse(
              'com.samaha.legal://auth/callback#access_token=rec-access'
              '&refresh_token=rec-refresh&type=recovery&expires_in=3600',
            ),
          );

          await _pumpApp(tester, session);
          await _until(
            tester,
            () => find.byType(ResetPasswordScreen).evaluate().isNotEmpty,
            reason: 'MyApp must route passwordRecovery to ResetPasswordScreen',
          );
          await _finishTransition(tester);

          expect(find.byType(OnboardingScreen), findsNothing);
          expect(find.byType(HomePage), findsNothing);
          expect(find.byType(SplashScreen), findsNothing);
          expect(session.isPasswordRecoveryFlow, isTrue);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  });
}
