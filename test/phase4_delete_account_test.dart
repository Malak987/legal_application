import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:legalserviceapp/app_bootstrap.dart';
import 'package:legalserviceapp/config/app_brand_config.dart';
import 'package:legalserviceapp/config/supabase_client_config.dart';
import 'package:legalserviceapp/services/api_client.dart';
import 'package:legalserviceapp/services/user_cache_service.dart';
import 'package:legalserviceapp/state/session_controller.dart';
import 'package:legalserviceapp/state/session_scope.dart';
import 'package:legalserviceapp/views/authentication/login_screen.dart';
import 'package:legalserviceapp/views/profile/delete_account_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

const _baseUrl = 'https://test.supabase.co';
const _anonKey = 'sb_publishable_phase4_test_key';
const _uid = '00000000-0000-4000-8000-0000000000dd';
const _email = 'sara@example.com';
const _password = 'current-password-1';

const _fullPurge = <String, dynamic>{
  'deleted': true,
  'authRevoked': true,
  'profilePurged': true,
  'profileRetained': false,
};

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

class _DeleteBackend {
  _DeleteBackend({
    this.deleteStatus = 200,
    Map<String, dynamic>? deleteBody,
    this.throwTransportOnDelete = false,
    this.logoutStatus = 204,
  }) : deleteBody = deleteBody ?? _fullPurge;

  final int deleteStatus;
  final Map<String, dynamic> deleteBody;
  final bool throwTransportOnDelete;
  final int logoutStatus;

  final store = MemoryAuthSessionStore()..refreshToken = 'persisted-refresh';
  final List<String> calls = <String>[];
  Map<String, dynamic>? passwordGrantBody;
  Map<String, dynamic>? deleteRequestBody;
  String? deleteAuthorization;

  late final MockClient client = MockClient((request) async {
    final label =
        request.url.query.isEmpty
            ? '${request.method} ${request.url.path}'
            : '${request.method} ${request.url.path}?${request.url.query}';
    calls.add(label);

    if (request.url.path == '/auth/v1/token' &&
        request.url.queryParameters['grant_type'] == 'refresh_token') {
      return _tokenResponse('restored-access', 'rotated-refresh');
    }
    if (request.url.path == '/rest/v1/users' && request.method == 'GET') {
      return supabaseOk(<dynamic>[
        profileJson(uid: _uid, email: _email, role: 'client'),
      ]);
    }
    if (request.url.path == '/auth/v1/token' &&
        request.url.queryParameters['grant_type'] == 'password') {
      passwordGrantBody = Map<String, dynamic>.from(
        jsonDecode(request.body) as Map<dynamic, dynamic>,
      );
      return _tokenResponse('fresh-delete-access', 'fresh-delete-refresh');
    }
    if (request.url.path == '/functions/v1/delete-my-account') {
      deleteAuthorization = request.headers['Authorization'];
      deleteRequestBody = Map<String, dynamic>.from(
        jsonDecode(request.body) as Map<dynamic, dynamic>,
      );
      if (throwTransportOnDelete) {
        throw http.ClientException('socket unreachable');
      }
      return http.Response(
        jsonEncode(deleteBody),
        deleteStatus,
        headers: const <String, String>{
          'content-type': 'application/json; charset=utf-8',
        },
      );
    }
    if (request.url.path == '/auth/v1/logout') {
      return http.Response('', logoutStatus);
    }
    return supabaseOk(<String, dynamic>{});
  });

  static http.Response _tokenResponse(String access, String refresh) =>
      supabaseOk(<String, dynamic>{
        'access_token': access,
        'refresh_token': refresh,
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': <String, dynamic>{'id': _uid, 'email': _email},
      });

  Future<({SessionController session, UserCacheService cache})>
  startSignedIn() async {
    final prefs = await SharedPreferences.getInstance();
    final cache = UserCacheService(preferences: prefs);
    final session = createSupabaseSession(
      SupabaseClientConfig.resolve(url: _baseUrl, anonKey: _anonKey),
      httpClient: client,
      sessionStore: store,
      userCache: cache,
    );
    addTearDown(session.dispose);
    session.start();
    for (var i = 0; i < 100 && !session.isSignedIn; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    expect(session.isSignedIn, isTrue, reason: 'restore must sign in');
    expect(cache.contains(_uid), isTrue, reason: 'profile must be cached');
    return (session: session, cache: cache);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('B3 repository: strict 4-field Full Purge & error preservation', () {
    test(
      'accepts exact 4-field Full Purge and posts {"confirm": true}',
      () async {
        final backend = _DeleteBackend();
        final (:session, :cache) = await backend.startSignedIn();
        expect(cache.contains(_uid), isTrue);

        await session.deleteAccount(password: _password);

        expect(backend.deleteRequestBody, <String, dynamic>{'confirm': true});
        expect(backend.deleteAuthorization, 'Bearer fresh-delete-access');
        expect(backend.passwordGrantBody, <String, dynamic>{
          'email': _email,
          'password': _password,
        });
        expect(backend.store.refreshToken, isNull);
        expect(cache.contains(_uid), isFalse);
        expect(session.status, SessionStatus.signedOut);
        expect(session.profile, isNull);
        expect(session.currentAuthUser, isNull);
      },
    );

    test(
      'incomplete HTTP 200 with authRevoked=true preserves code, authRevoked, and server message',
      () async {
        final backend = _DeleteBackend(
          // Even when the user has already been deleted in Auth, /logout may
          // legitimately answer 401; local wipe must still succeed.
          logoutStatus: 401,
          deleteBody: const <String, dynamic>{
            'deleted': true,
            'authRevoked': true,
            'profilePurged': false,
            'profileRetained': true,
            'code': 'PROFILE_PURGE_UNVERIFIED',
            'message': 'Sign-in revoked; profile purge verification timed out.',
          },
        );
        final (:session, :cache) = await backend.startSignedIn();

        await expectLater(
          session.deleteAccount(password: _password),
          throwsA(
            isA<ApiException>()
                .having((e) => e.authRevoked, 'authRevoked', isTrue)
                .having((e) => e.code, 'code', 'PROFILE_PURGE_UNVERIFIED')
                .having(
                  (e) => e.message,
                  'message',
                  'Sign-in revoked; profile purge verification timed out.',
                )
                .having((e) => e.statusCode, 'statusCode', 502)
                .having((e) => e.isTransient, 'isTransient', isTrue)
                .having(
                  (e) => e.hasActionableServerMessage,
                  'hasActionableServerMessage',
                  isTrue,
                ),
          ),
        );

        // authRevoked=true forces local wipe even though purge is unverified.
        expect(session.status, SessionStatus.signedOut);
        expect(session.isSignedIn, isFalse);
        expect(session.profile, isNull);
        expect(session.currentAuthUser, isNull);
        expect(backend.store.refreshToken, isNull);
        expect(cache.contains(_uid), isFalse);
        expect(
          session.error,
          'Sign-in revoked; profile purge verification timed out.',
        );
        expect(session.error, isNot(contains('Could not reach the server')));
        expect(session.lastErrorCode, 'PROFILE_PURGE_UNVERIFIED');
      },
    );

    test(
      'incomplete HTTP 200 without code/message synthesizes non-empty code so 502 is never masked as network',
      () async {
        final backend = _DeleteBackend(
          deleteBody: const <String, dynamic>{
            'deleted': true,
            'authRevoked': true,
            'profilePurged': false,
          },
        );
        final (:session, cache: _) = await backend.startSignedIn();

        late final ApiException caught;
        try {
          await session.deleteAccount(password: _password);
          fail('must reject incomplete 200');
        } on ApiException catch (e) {
          caught = e;
        }
        expect(caught.authRevoked, isTrue);
        expect(caught.code, 'PROFILE_PURGE_UNVERIFIED');
        expect(caught.hasActionableServerMessage, isTrue);
        expect(
          session.error,
          'Your sign-in access was revoked, but complete profile '
          'deletion could not be confirmed.',
        );
        expect(backend.store.refreshToken, isNull);
        expect(session.status, SessionStatus.signedOut);
      },
    );

    test(
      'incomplete HTTP 200 with authRevoked=false keeps session signed in and surfaces server message (not network copy)',
      () async {
        final backend = _DeleteBackend(
          deleteBody: const <String, dynamic>{
            'deleted': false,
            'authRevoked': false,
            'profilePurged': false,
            'profileRetained': true,
            'code': 'LAWYER_REASSIGNMENT_REQUIRED',
            'message': 'Reassign linked public lawyer records before deletion.',
          },
        );
        final (:session, cache: _) = await backend.startSignedIn();

        await expectLater(
          session.deleteAccount(password: _password),
          throwsA(
            isA<ApiException>()
                .having((e) => e.authRevoked == true, 'authRevoked', isFalse)
                .having((e) => e.code, 'code', 'LAWYER_REASSIGNMENT_REQUIRED'),
          ),
        );
        expect(session.isSignedIn, isTrue);
        expect(backend.store.refreshToken, isNotNull);
        expect(
          session.error,
          'Reassign linked public lawyer records before deletion.',
        );
        expect(session.error, isNot(contains('Could not reach the server')));
      },
    );

    test(
      'profileRetained=true is rejected even when the other three flags pass',
      () async {
        final backend = _DeleteBackend(
          deleteBody: const <String, dynamic>{
            'deleted': true,
            'authRevoked': true,
            'profilePurged': true,
            'profileRetained': true,
          },
        );
        final (:session, cache: _) = await backend.startSignedIn();
        await expectLater(
          session.deleteAccount(password: _password),
          throwsA(
            isA<ApiException>()
                .having((e) => e.authRevoked, 'authRevoked', isTrue)
                .having((e) => e.code, 'code', 'PROFILE_PURGE_UNVERIFIED'),
          ),
        );
        expect(backend.store.refreshToken, isNull);
        expect(session.status, SessionStatus.signedOut);
      },
    );

    test(
      'HTTP 502 from Edge Function with authRevoked=true wipes session and preserves server message',
      () async {
        final backend = _DeleteBackend(
          deleteStatus: 502,
          deleteBody: const <String, dynamic>{
            'deleted': false,
            'authRevoked': true,
            'profilePurged': false,
            'code': 'PROFILE_PURGE_FAILED',
            'message': 'Auth user removed; profile row deletion failed.',
          },
        );
        final (:session, cache: _) = await backend.startSignedIn();
        await expectLater(
          session.deleteAccount(password: _password),
          throwsA(
            isA<ApiException>()
                .having((e) => e.authRevoked, 'authRevoked', isTrue)
                .having((e) => e.code, 'code', 'PROFILE_PURGE_FAILED'),
          ),
        );
        expect(backend.store.refreshToken, isNull);
        expect(session.status, SessionStatus.signedOut);
        expect(
          session.error,
          'Auth user removed; profile row deletion failed.',
        );
      },
    );

    test(
      'actual transport exception still maps to network guidance and keeps session signed in',
      () async {
        final backend = _DeleteBackend(throwTransportOnDelete: true);
        final (:session, cache: _) = await backend.startSignedIn();
        await expectLater(
          session.deleteAccount(password: _password),
          throwsA(isA<ApiException>()),
        );
        expect(session.isSignedIn, isTrue);
        expect(backend.store.refreshToken, isNotNull);
        expect(
          session.error,
          'Could not reach Supabase. Check your connection and try again.',
        );
      },
    );
  });

  group('B3 DeleteAccountScreen UI (real SupabaseAuthGateway)', () {
    Future<SessionController> pumpScreen(
      WidgetTester tester,
      _DeleteBackend backend,
    ) async {
      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      // SharedPreferences + the real-delay restore loop must run outside the
      // widget FakeAsync zone, exactly as in the repository tests above.
      final started = await tester.runAsync(backend.startSignedIn);
      expect(started, isNotNull);
      final (:session, :cache) = started!;
      expect(cache.contains(_uid), isTrue);
      await tester.pumpWidget(
        SessionScope(
          controller: session,
          child: const MaterialApp(home: DeleteAccountScreen()),
        ),
      );
      await _drain(tester);
      expect(find.text('Account: $_email'), findsOneWidget);
      return session;
    }

    Future<void> confirmDeletion(WidgetTester tester) async {
      await tester.enterText(find.byType(TextField), _password);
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
    }

    testWidgets(
      'incomplete 200 with authRevoked=true wipes credentials, shows persistent support dialog with auth email + ref, never full-success snackbar',
      (tester) async {
        final backend = _DeleteBackend(
          deleteBody: const <String, dynamic>{
            'deleted': true,
            'authRevoked': true,
            'profilePurged': false,
            'profileRetained': true,
            'code': 'PROFILE_PURGE_UNVERIFIED',
            'message': 'Sign-in revoked; verification incomplete.',
          },
        );
        final session = await pumpScreen(tester, backend);
        await confirmDeletion(tester);

        expect(session.isSignedIn, isFalse);
        expect(backend.store.refreshToken, isNull);
        expect(find.text('Sign-in access revoked'), findsOneWidget);
        expect(
          find.textContaining(
            'Please contact ${AppBrandConfig.supportEmail} from $_email',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('Reference: PROFILE_PURGE_UNVERIFIED'),
          findsOneWidget,
        );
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

    testWidgets(
      'non-revoked incomplete 200 keeps user on form with server message and support action, never network copy',
      (tester) async {
        final backend = _DeleteBackend(
          deleteBody: const <String, dynamic>{
            'deleted': false,
            'authRevoked': false,
            'profilePurged': false,
            'profileRetained': true,
            'code': 'ACCOUNT_DELETION_UNCONFIRMED',
            'message':
                'Server could not confirm deletion; office review needed.',
          },
        );
        final session = await pumpScreen(tester, backend);
        await confirmDeletion(tester);

        expect(find.byType(DeleteAccountScreen), findsOneWidget);
        expect(find.byType(LoginScreen), findsNothing);
        expect(session.isSignedIn, isTrue);
        expect(backend.store.refreshToken, isNotNull);
        expect(
          find.text('Server could not confirm deletion; office review needed.'),
          findsOneWidget,
        );
        expect(find.textContaining('Could not reach the server'), findsNothing);
        expect(find.text('Contact Samaha Support'), findsOneWidget);
      },
    );

    testWidgets('deployed delete response signs out and returns to login', (
      tester,
    ) async {
      final backend = _DeleteBackend(
        deleteBody: {
          'deleted': true,
          'alreadyDeleted': false,
          'profileDeleted': true,
          'historyDeleted': true,
        },
      );
      final session = await pumpScreen(tester, backend);
      await confirmDeletion(tester);
      await tester.pumpAndSettle();
      expect(session.status, SessionStatus.signedOut);
      expect(backend.store.refreshToken, isNull);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(
        find.text(
          'Your account has been deleted and you have been signed out.',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'full 4-field purge navigates to Login and shows full-deletion confirmation',
      (tester) async {
        final backend = _DeleteBackend();
        final session = await pumpScreen(tester, backend);
        await confirmDeletion(tester);
        await tester.pumpAndSettle();

        expect(session.status, SessionStatus.signedOut);
        expect(backend.store.refreshToken, isNull);
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(
          find.text(
            'Your account has been deleted and you have been signed out.',
          ),
          findsOneWidget,
        );
      },
    );
  });
}
