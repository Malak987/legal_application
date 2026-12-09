import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:legalserviceapp/config/app_brand_config.dart';
import 'package:legalserviceapp/config/legal_content.dart';
import 'package:legalserviceapp/config/supabase_config.dart';
import 'package:legalserviceapp/services/auth_service.dart';
import 'package:legalserviceapp/state/session_controller.dart';
import 'package:legalserviceapp/state/session_scope.dart';
import 'package:legalserviceapp/views/authentication/login_screen.dart';
import 'package:legalserviceapp/views/authentication/signup_sreeen.dart';
import 'package:legalserviceapp/views/profile/delete_account_screen.dart';
import 'package:legalserviceapp/views/settings/settings.dart';
import 'package:legalserviceapp/views/settings/views/legal_document_screen.dart';
import 'package:legalserviceapp/widgets/custombtn.dart';

import 'support/fakes.dart';

Future<void> _drain(WidgetTester tester, {int frames = 4}) async {
  for (var f = 0; f < frames; f++) {
    await tester.runAsync(() async {
      for (var i = 0; i < 25; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
    });
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<({SessionController session, FakeAuthGateway gateway})> _pumpSignedIn(
  WidgetTester tester,
  Widget child, {
  required Future<http.Response> Function(http.Request request, int attempt)
  handler,
}) async {
  tester.view.physicalSize = const Size(430, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final gateway = FakeAuthGateway();
  final session = SessionController(
    auth: AuthService(
      gateway: gateway,
      api: testApiClient(
        userProfile: profileJson(role: 'client'),
        handler: handler,
      ),
    ),
  );
  addTearDown(session.dispose);
  session.start();
  gateway.emit(const AuthUser(uid: 'uid-1', email: 'sara@example.com'));
  await _drain(tester);
  await tester.pumpWidget(
    SessionScope(controller: session, child: MaterialApp(home: child)),
  );
  await _drain(tester);
  return (session: session, gateway: gateway);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Samaha brand, native callback and governing law are fixed', () {
    expect(AppBrandConfig.appNameEn, 'Samaha Legal');
    expect(AppBrandConfig.bundleId, 'com.samaha.legal');
    expect(AppBrandConfig.supportEmail, 'info@samaha-legal.com');
    expect(
      SupabaseConfig.iosAuthRedirectUrl,
      'com.samaha.legal://auth/callback',
    );
    expect(
      SupabaseConfig.androidAuthRedirectUrl,
      'legalserviceapp://auth-callback',
    );
    expect(
      SupabaseConfig.resolveAuthRedirectUrl(),
      'com.samaha.legal://auth/callback',
    );
    expect(
      SupabaseConfig.resolveAuthRedirectUrl(isAndroid: true),
      'legalserviceapp://auth-callback',
    );
    expect(SupabaseConfig.enableClientSignup, isTrue);
    expect(AppBrandConfig.governingLawEn, contains('Dubai'));
    expect(AppBrandConfig.governingLawEn, contains('United Arab Emirates'));

    final terms = [
      LegalContent.termsIntroEn,
      LegalContent.termsIntroAr,
      for (final s in LegalContent.termsSections) ...[s.bodyEn, s.bodyAr],
    ].join('\n');
    expect(terms, contains('Samaha'));
    expect(terms, contains('Dubai'));
    expect(terms, contains('info@samaha-legal.com'));

    final privacy = [
      LegalContent.privacyIntroEn,
      LegalContent.privacyIntroAr,
      for (final s in LegalContent.privacySections) ...[s.bodyEn, s.bodyAr],
    ].join('\n');
    expect(privacy.toLowerCase(), contains('delete'));
    expect(privacy, contains('info@samaha-legal.com'));
  });

  testWidgets(
    'Login and Sign Up have email/password only and no social buttons',
    (tester) async {
      final gateway = FakeAuthGateway();
      final session = SessionController(
        auth: AuthService(
          gateway: gateway,
          api: testApiClient(
            handler: (_, __) async => http.Response('{}', 200),
          ),
        ),
      );
      addTearDown(session.dispose);

      for (final screen in [const LoginScreen(), const SignUpScreen()]) {
        await tester.pumpWidget(
          SessionScope(controller: session, child: MaterialApp(home: screen)),
        );
        await tester.pump();
        for (final banned in [
          'Facebook',
          'Google',
          'Sign in with Apple',
          'Continue with Apple',
          'Apple',
        ]) {
          expect(find.textContaining(banned), findsNothing);
        }
      }

      // Sign-up cannot submit before accepting Terms & Privacy Policy.
      await tester.enterText(find.byType(TextFormField).at(0), 'Sara Ali');
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'sara@example.com',
      );
      await tester.enterText(find.byType(TextFormField).at(2), 'StrongPass1!');
      await tester.enterText(find.byType(TextFormField).at(3), 'StrongPass1!');
      await tester.pump();
      final signUpButton = tester.widget<CustomButton>(
        find.widgetWithText(CustomButton, 'Create Account'),
      );
      expect(signUpButton.onTap, isNull);

      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      final enabledButton = tester.widget<CustomButton>(
        find.widgetWithText(CustomButton, 'Create Account'),
      );
      expect(enabledButton.onTap, isNotNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Settings exposes Privacy, Terms and Delete Account', (
    tester,
  ) async {
    await _pumpSignedIn(
      tester,
      const Settings(),
      handler: (_, __) async => jsonOk({'deleted': true}),
    );
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.text('Terms of Service'), findsOneWidget);
    expect(find.text('Delete Account'), findsOneWidget);

    await tester.tap(find.text('Privacy Policy'));
    await tester.pumpAndSettle();
    expect(find.byType(LegalDocumentScreen), findsOneWidget);
    expect(find.textContaining(RegExp('Samaha|سماحة')), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete Account'));
    await tester.pumpAndSettle();
    expect(find.byType(DeleteAccountScreen), findsOneWidget);
    expect(find.text('Delete My Account'), findsOneWidget);
  });

  testWidgets(
    'Guideline 5.1.1(v): in-app deletion re-authenticates, invokes delete-my-account, signs out',
    (tester) async {
      final calls = <String>[];
      Map<String, dynamic>? deletionBody;
      final (:session, :gateway) = await _pumpSignedIn(
        tester,
        const DeleteAccountScreen(),
        handler: (request, _) async {
          calls.add('${request.method} ${request.url.path}');
          if (request.url.path.endsWith('/functions/v1/delete-my-account')) {
            deletionBody = jsonDecode(request.body) as Map<String, dynamic>;
            return jsonOk({
              'deleted': true,
              'authRevoked': true,
              'profilePurged': true,
              'profileRetained': false,
            });
          }
          return jsonOk({});
        },
      );

      final deleteButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Delete My Account'),
      );
      expect(deleteButton.onPressed, isNull);

      await tester.enterText(find.byType(TextField), 'current-password-1');
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Delete My Account'),
        180,
        scrollable:
            find
                .descendant(
                  of: find.byType(ListView),
                  matching: find.byType(Scrollable),
                )
                .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete My Account'));
      await tester.pumpAndSettle();

      // Final irreversible confirmation dialog must appear first.
      expect(find.text('Permanently delete account?'), findsOneWidget);
      expect(calls.where((c) => c.contains('delete-my-account')), isEmpty);

      await tester.tap(find.text('Delete permanently'));
      await _drain(tester, frames: 8);

      expect(gateway.signInCalls, greaterThanOrEqualTo(1));
      expect(
        calls.any((c) => c == 'POST /functions/v1/delete-my-account'),
        isTrue,
      );
      expect(deletionBody, {'confirm': true});
      expect(gateway.signOutCalls, 1);
      expect(session.isSignedIn, isFalse);
      expect(find.byType(LoginScreen), findsOneWidget);
    },
  );

  testWidgets(
    'If delete-my-account is not deployed (404) or needs office action (409), account stays signed in with support contact',
    (tester) async {
      final (:session, :gateway) = await _pumpSignedIn(
        tester,
        const DeleteAccountScreen(),
        handler: (request, _) async {
          if (request.url.path.endsWith('/functions/v1/delete-my-account')) {
            return http.Response(
              jsonEncode({
                'code': 'LAWYER_ACCOUNT_REQUIRES_REASSIGNMENT',
                'message':
                    'Contact info@samaha-legal.com so our office can reassign active matters.',
              }),
              409,
            );
          }
          return jsonOk({});
        },
      );

      await tester.enterText(find.byType(TextField), 'current-password-1');
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Delete My Account'),
        180,
        scrollable:
            find
                .descendant(
                  of: find.byType(ListView),
                  matching: find.byType(Scrollable),
                )
                .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete My Account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete permanently'));
      await _drain(tester, frames: 8);

      expect(gateway.signOutCalls, 0);
      expect(session.isSignedIn, isTrue);
      expect(find.text('Contact Samaha Support'), findsOneWidget);
      expect(find.textContaining('info@samaha-legal.com'), findsWidgets);
    },
  );

  for (final code in const [
    'PROFILE_PURGE_UNVERIFIED',
    'PROFILE_LINK_INCONSISTENT',
  ]) {
    testWidgets(
      'authRevoked + deleted:false ($code) wipes local session, blocks retry form, never claims full purge',
      (tester) async {
        final (:session, :gateway) = await _pumpSignedIn(
          tester,
          DeleteAccountScreen(key: ValueKey(code)),
          handler: (request, _) async {
            if (request.url.path.endsWith('/functions/v1/delete-my-account')) {
              return http.Response(
                jsonEncode({
                  'error': code,
                  'code': code,
                  'message':
                      'Your sign-in access was permanently revoked, but profile removal could not be verified.',
                  'deleted': false,
                  'authRevoked': true,
                  'retrySafe': false,
                }),
                502,
              );
            }
            return jsonOk({});
          },
        );

        await tester.enterText(find.byType(TextField), 'current-password-1');
        await tester.tap(find.byType(CheckboxListTile));
        await tester.pump();
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Delete My Account'),
          180,
          scrollable:
              find
                  .descendant(
                    of: find.byType(ListView),
                    matching: find.byType(Scrollable),
                  )
                  .first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete My Account'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete permanently'));
        await _drain(tester, frames: 8);

        // Local credentials/profile must be wiped immediately because Auth is gone.
        expect(gateway.signOutCalls, 1);
        expect(session.isSignedIn, isFalse);
        expect(session.lastErrorCode, code);

        // Persistent dialog states sign-in is gone and purge is NOT confirmed.
        expect(find.text('Sign-in access revoked'), findsOneWidget);
        expect(
          find.textContaining('can no longer be used to sign in'),
          findsOneWidget,
        );
        expect(find.textContaining('Reference: $code'), findsOneWidget);
        expect(find.text('Contact Samaha Support'), findsOneWidget);
        expect(
          find.text(
            'Your account and associated app records have been permanently deleted.',
            skipOffstage: false,
          ),
          findsNothing,
        );

        await tester.tap(find.text('Return to sign-in'));
        await _drain(tester, frames: 4);
        await tester.pumpAndSettle();
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.byType(DeleteAccountScreen), findsNothing);
        expect(
          find.text(
            'Your account and associated app records have been permanently deleted.',
            skipOffstage: false,
          ),
          findsNothing,
        );
      },
    );
  }
}
