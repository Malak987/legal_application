import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:legalserviceapp/app_bootstrap.dart';
import 'package:legalserviceapp/config/supabase_client_config.dart';
import 'package:legalserviceapp/state/session_controller.dart';

import 'support/fakes.dart';

const _baseUrl = 'https://test.supabase.co';
const _anonKey = 'sb_publishable_phase4_test_key';
const _iosRedirect = 'com.samaha.legal://auth/callback';
const _androidRedirect = 'legalserviceapp://auth-callback';
const _uid = '00000000-0000-4000-8000-0000000000aa';

SupabaseClientConfig _config() =>
    SupabaseClientConfig.resolve(url: _baseUrl, anonKey: _anonKey);

Map<String, dynamic> _tokenPayload({String refresh = 'refresh-token-1'}) =>
    <String, dynamic>{
      'access_token': 'opaque-access-token',
      'refresh_token': refresh,
      'token_type': 'bearer',
      'expires_in': 3600,
      'user': <String, dynamic>{'id': _uid, 'email': 'sara@example.com'},
    };

Future<void> _flush() async {
  for (var i = 0; i < 16; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  group('R1: explicit auth callback classification (real REST wiring)', () {
    test(
      'fragment type=signup establishes a signed-in profile, never recovery',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final requests = <http.Request>[];
        final store = MemoryAuthSessionStore();
        final client = MockClient((request) async {
          requests.add(request);
          if (request.url.path == '/auth/v1/user') {
            return supabaseOk(<String, dynamic>{
              'id': _uid,
              'email': 'sara@example.com',
            });
          }
          if (request.url.path == '/rest/v1/users') {
            return supabaseOk(<dynamic>[
              profileJson(id: _uid, uid: _uid, role: 'user'),
            ]);
          }
          return supabaseOk(<String, dynamic>{});
        });
        final session = createSupabaseSession(
          _config(),
          httpClient: client,
          sessionStore: store,
        );
        addTearDown(session.dispose);

        session.start(
          initialCallbackUri: Uri.parse(
            '$_iosRedirect#access_token=signup-access'
            '&refresh_token=signup-refresh&type=signup&expires_in=3600',
          ),
        );
        await _flush();

        expect(session.status, SessionStatus.signedIn);
        expect(session.isPasswordRecovery, isFalse);
        expect(session.isAuthCallbackFlow, isFalse);
        expect(session.profile?.role, 'user');
        expect(store.refreshToken, 'signup-refresh');
        expect(
          requests.map((r) => '${r.method} ${r.url.path}'),
          <String>['GET /auth/v1/user', 'GET /rest/v1/users'],
        );
      },
    );

    test(
      'fragment type=recovery enters passwordRecovery without profile read',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final paths = <String>[];
        final client = MockClient((request) async {
          paths.add('${request.method} ${request.url.path}');
          if (request.url.path == '/auth/v1/user') {
            return supabaseOk(<String, dynamic>{
              'id': _uid,
              'email': 'sara@example.com',
            });
          }
          return supabaseOk(<dynamic>[]);
        });
        final session = createSupabaseSession(
          _config(),
          httpClient: client,
          sessionStore: MemoryAuthSessionStore(),
        );
        addTearDown(session.dispose);

        session.start(
          initialCallbackUri: Uri.parse(
            '$_iosRedirect#access_token=recovery-access'
            '&refresh_token=recovery-refresh&type=recovery&expires_in=3600',
          ),
        );
        await _flush();

        expect(session.status, SessionStatus.passwordRecovery);
        expect(session.isPasswordRecovery, isTrue);
        expect(paths, <String>['GET /auth/v1/user']);
        expect(paths.any((p) => p.contains('/rest/v1/users')), isFalse);
      },
    );

    for (final entry in const <(String, SessionStatus, bool)>[
      ('signup', SessionStatus.signedIn, false),
      ('recovery', SessionStatus.passwordRecovery, true),
    ]) {
      test(
        'token_hash type=${entry.$1} sends exact type to /verify and never mixes flows',
        () async {
          debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
          final verifyBodies = <Map<String, dynamic>>[];
          final paths = <String>[];
          final client = MockClient((request) async {
            paths.add('${request.method} ${request.url.path}');
            if (request.url.path == '/auth/v1/verify') {
              verifyBodies.add(
                Map<String, dynamic>.from(
                  jsonDecode(request.body) as Map<dynamic, dynamic>,
                ),
              );
              return supabaseOk(
                _tokenPayload(refresh: 'exchanged-${entry.$1}'),
              );
            }
            if (request.url.path == '/rest/v1/users') {
              return supabaseOk(<dynamic>[
                profileJson(id: _uid, uid: _uid, role: 'user'),
              ]);
            }
            return supabaseOk(<String, dynamic>{});
          });
          final store = MemoryAuthSessionStore();
          final session = createSupabaseSession(
            _config(),
            httpClient: client,
            sessionStore: store,
          );
          addTearDown(session.dispose);

          session.start(
            initialCallbackUri: Uri.parse(
              '$_iosRedirect?token_hash=one-time-hash-123&type=${entry.$1}',
            ),
          );
          await _flush();

          expect(verifyBodies, <Map<String, dynamic>>[
            <String, dynamic>{
              'token_hash': 'one-time-hash-123',
              'type': entry.$1,
            },
          ]);
          expect(session.status, entry.$2);
          expect(session.isPasswordRecovery, entry.$3);
          expect(store.refreshToken, 'exchanged-${entry.$1}');
          expect(
            paths.contains('GET /rest/v1/users'),
            !entry.$3,
            reason: 'Only non-recovery callbacks load the app profile',
          );
        },
      );
    }

    test(
      'token_hash without type never guesses recovery and sends zero requests',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final requests = <http.Request>[];
        final client = MockClient((request) async {
          requests.add(request);
          return supabaseOk(_tokenPayload());
        });
        final session = createSupabaseSession(
          _config(),
          httpClient: client,
          sessionStore: MemoryAuthSessionStore(),
        );
        addTearDown(session.dispose);

        session.start(
          initialCallbackUri: Uri.parse(
            '$_iosRedirect?token_hash=untyped-hash',
          ),
        );
        await _flush();

        expect(requests, isEmpty);
        expect(session.status, SessionStatus.signedOut);
        expect(session.status, isNot(SessionStatus.recoveryLinkInvalid));
        expect(session.isPasswordRecovery, isFalse);
        expect(session.error, contains('missing a valid action type'));
      },
    );

    test(
      'PKCE ?code= without stored verifier sends zero /token requests and never assumes recovery',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        for (final entry in const <(String, SessionStatus)>[
          ('', SessionStatus.signedOut),
          ('&type=signup', SessionStatus.signedOut),
          ('&type=recovery', SessionStatus.recoveryLinkInvalid),
        ]) {
          final requests = <http.Request>[];
          final client = MockClient((request) async {
            requests.add(request);
            return supabaseOk(_tokenPayload());
          });
          final session = createSupabaseSession(
            _config(),
            httpClient: client,
            sessionStore: MemoryAuthSessionStore(),
          );
          addTearDown(session.dispose);

          final uri = Uri.parse(
            '$_iosRedirect?code=orphan-auth-code${entry.$1}',
          );
          session.start(initialCallbackUri: uri);
          await _flush();

          // No verifier-less grant_type=pkce request may ever leave the device.
          expect(requests, isEmpty);
          expect(session.status, entry.$2);
          expect(session.lastErrorCode, isNull);
          if (entry.$2 == SessionStatus.recoveryLinkInvalid) {
            expect(session.isPasswordRecoveryFlow, isTrue);
          } else {
            expect(session.isAuthCallbackFlow, isFalse);
            expect(session.status, SessionStatus.signedOut);
            expect(session.error, isNotEmpty);
          }
        }
      },
    );

    test(
      'cold and warm rejected/failed signup callbacks never route to Reset Password',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final links = StreamController<Uri>.broadcast();
        addTearDown(links.close);
        final client = MockClient((request) async {
          if (request.url.path == '/auth/v1/verify') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'error_code': 'otp_expired',
                'msg': 'Token has expired or is invalid',
              }),
              401,
            );
          }
          if (request.url.path == '/auth/v1/user') {
            return http.Response('{"msg":"invalid jwt"}', 401);
          }
          return supabaseOk(<String, dynamic>{});
        });
        final session = createSupabaseSession(
          _config(),
          httpClient: client,
          sessionStore: MemoryAuthSessionStore(),
          recoveryLinkStream: links.stream,
        );
        addTearDown(session.dispose);

        session.start(
          initialCallbackUri: Uri.parse(
            '$_iosRedirect?token_hash=expired-signup&type=signup',
          ),
        );
        await _flush();
        expect(session.status, SessionStatus.signedOut);
        expect(session.isAuthCallbackFlow, isFalse);

        links.add(
          Uri.parse(
            '$_iosRedirect#access_token=bad&refresh_token=bad'
            '&type=signup&expires_in=3600',
          ),
        );
        await _flush();
        expect(session.status, SessionStatus.signedOut);
        expect(session.status, isNot(SessionStatus.recoveryLinkInvalid));

        // Transient 500 on /verify must also never masquerade as an expired
        // password-recovery link.
        links.add(
          Uri.parse('$_iosRedirect?token_hash=untyped-hash-at-all'),
        );
        await _flush();
        expect(session.status, SessionStatus.signedOut);
        expect(session.isAuthCallbackFlow, isFalse);
      },
    );

    test(
      'unrelated link and invite link do not clobber an active recovery flow',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final links = StreamController<Uri>.broadcast();
        addTearDown(links.close);
        final client = MockClient((request) async {
          if (request.url.path == '/auth/v1/user') {
            return supabaseOk(<String, dynamic>{
              'id': _uid,
              'email': 'sara@example.com',
            });
          }
          return supabaseOk(<String, dynamic>{});
        });
        final session = createSupabaseSession(
          _config(),
          httpClient: client,
          sessionStore: MemoryAuthSessionStore(),
          recoveryLinkStream: links.stream,
        );
        addTearDown(session.dispose);

        session.start(
          initialCallbackUri: Uri.parse(
            '$_iosRedirect#access_token=rec-access&refresh_token=rec-refresh'
            '&type=recovery&expires_in=3600',
          ),
        );
        await _flush();
        expect(session.status, SessionStatus.passwordRecovery);

        links.add(Uri.parse('https://samaha-group.com/some-other-page'));
        await _flush();
        expect(session.status, SessionStatus.passwordRecovery);

        links.add(Uri.parse('$_iosRedirect#type=invite&access_token=x'));
        await _flush();
        expect(session.status, SessionStatus.passwordRecovery);
      },
    );

    test(
      'warm failing non-recovery link preserves an existing signed-in session',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        final links = StreamController<Uri>.broadcast();
        addTearDown(links.close);
        final client = MockClient((request) async {
          if (request.url.path == '/auth/v1/token' &&
              request.url.queryParameters['grant_type'] == 'password') {
            return supabaseOk(_tokenPayload(refresh: 'live-refresh'));
          }
          if (request.url.path == '/rest/v1/users') {
            return supabaseOk(<dynamic>[
              profileJson(id: _uid, uid: _uid, role: 'user'),
            ]);
          }
          return supabaseOk(_tokenPayload());
        });
        final store = MemoryAuthSessionStore();
        final session = createSupabaseSession(
          _config(),
          httpClient: client,
          sessionStore: store,
          recoveryLinkStream: links.stream,
        );
        addTearDown(session.dispose);
        session.start();
        await _flush();
        expect(
          await session.signIn(
            email: 'sara@example.com',
            password: 'password-123',
          ),
          isTrue,
        );
        expect(session.status, SessionStatus.signedIn);

        links.add(Uri.parse('$_iosRedirect?token_hash=untyped-warm'));
        await _flush();

        expect(session.status, SessionStatus.signedIn);
        expect(session.user?.uid, _uid);
        expect(session.profile, isNotNull);
        expect(store.refreshToken, 'live-refresh');
        expect(session.error, contains('missing a valid action type'));
        expect(session.isAuthCallbackFlow, isFalse);
      },
    );

    test(
      'normal password sign-in uses platform redirect only for email links and stays non-recovery',
      () async {
        for (final entry in const <(TargetPlatform, String)>[
          (TargetPlatform.iOS, _iosRedirect),
          (TargetPlatform.android, _androidRedirect),
        ]) {
          debugDefaultTargetPlatformOverride = entry.$1;
          final redirectQueries = <String?>[];
          final client = MockClient((request) async {
            if (request.url.path == '/auth/v1/recover') {
              redirectQueries.add(request.url.queryParameters['redirect_to']);
              return supabaseOk(<String, dynamic>{});
            }
            if (request.url.path == '/auth/v1/token' &&
                request.url.queryParameters['grant_type'] == 'password') {
              return supabaseOk(_tokenPayload(refresh: 'pwd-${entry.$1.name}'));
            }
            if (request.url.path == '/rest/v1/users') {
              return supabaseOk(<dynamic>[
                profileJson(id: _uid, uid: _uid, role: 'user'),
              ]);
            }
            return supabaseOk(<String, dynamic>{});
          });
          final session = createSupabaseSession(
            _config(),
            httpClient: client,
            sessionStore: MemoryAuthSessionStore(),
          );
          addTearDown(session.dispose);
          session.start();
          await _flush();
          expect(session.status, SessionStatus.signedOut);

          await session.requestPasswordReset('sara@example.com');
          expect(redirectQueries, <String?>[entry.$2]);

          final ok = await session.signIn(
            email: 'sara@example.com',
            password: 'password-123',
          );
          expect(ok, isTrue);
          expect(session.status, SessionStatus.signedIn);
          expect(session.isPasswordRecovery, isFalse);
          await _flush();
        }
      },
    );
  });
}
