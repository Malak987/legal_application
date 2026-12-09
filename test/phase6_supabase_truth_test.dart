import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:legalserviceapp/app_bootstrap.dart';
import 'package:legalserviceapp/config/supabase_client_config.dart';
import 'package:legalserviceapp/main.dart';
import 'package:legalserviceapp/services/auth_service.dart';
import 'package:legalserviceapp/services/user_cache_service.dart';
import 'package:legalserviceapp/state/session_controller.dart';
import 'package:legalserviceapp/state/session_scope.dart';
import 'package:legalserviceapp/views/home/details.dart';
import 'package:legalserviceapp/views/home/homescreen.dart';
import 'package:legalserviceapp/views/onboarding/onboarding.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';
import 'support/samaha_fixtures.dart';

const _baseUrl = 'https://test.supabase.co';
const _anonKey = 'sb_publishable_phase6_test_key';
const _uid = '00000000-0000-4000-8000-0000000000ee';

SupabaseClientConfig _config() =>
    SupabaseClientConfig.resolve(url: _baseUrl, anonKey: _anonKey);

http.Response _tokenResponse() => supabaseOk(<String, dynamic>{
  'access_token': 'live-access-token',
  'refresh_token': 'rotated-refresh-token',
  'token_type': 'bearer',
  'expires_in': 3600,
  'user': <String, dynamic>{'id': _uid, 'email': 'sara@example.com'},
});

Future<void> _flush([int ms = 2]) async {
  for (var i = 0; i < 80; i++) {
    await Future<void>.delayed(Duration(milliseconds: ms));
  }
}

Future<void> _drain(WidgetTester tester, {int frames = 4}) async {
  for (var f = 0; f < frames; f++) {
    await tester.runAsync(() => _flush(2));
    await tester.pump(const Duration(milliseconds: 16));
  }
}

http.Response _lawyerRow({double? rating = 4.9}) => supabaseOk(<dynamic>[
  <String, dynamic>{
    'id': 'lawyer-1',
    'name': 'Mona Fahmy',
    'specialty': 'Family Law',
    'location': 'Cairo',
    'price': r'$200/hr',
    'rating': rating,
    'experience': '12 years',
    'bio': 'Senior family law counsel.',
  },
]);

http.Response _homeDirectory(http.Request request) {
  final samaha = maybeSamahaRpcResponse(request);
  if (samaha != null) return samaha;
  if (request.url.path.endsWith('/legal_categories')) {
    return supabaseOk(<dynamic>[]);
  }
  if (request.url.path.endsWith('/lawyers')) {
    return http.Response(
      '[]',
      200,
      headers: const <String, String>{
        'content-type': 'application/json; charset=utf-8',
        'content-range': '*/0',
      },
    );
  }
  return supabaseOk(<dynamic>[]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    UserCacheService.nowUtc = () => DateTime.now().toUtc();
  });

  tearDown(() {
    UserCacheService.nowUtc = () => DateTime.now().toUtc();
  });

  group('Scope 1: UserCacheService is display-only and non-authoritative', () {
    test(
      'persists only uid/name/email/cachedAt, stripping role & secrets',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final cache = UserCacheService(preferences: prefs);
        final fixed = DateTime.utc(2026, 12, 6, 10, 30);
        UserCacheService.nowUtc = () => fixed;

        await cache.set(_uid, <String, dynamic>{
          'uid': _uid,
          'name': 'Sara Ali',
          'email': 'sara@example.com',
          'role': 'admin',
          'onboardingStatus': 'active',
          'phone': '+971500000000',
          'address': 'Dubai',
          'avatar': 'https://example.com/a.png',
        });

        final raw =
            jsonDecode(prefs.getString('user_cache_$_uid')!)
                as Map<String, dynamic>;
        expect(raw.keys.toSet(), <String>{'uid', 'name', 'email', 'cachedAt'});
        expect(raw['cachedAt'], '2026-12-06T10:30:00.000Z');

        final preview = cache.preview(_uid)!;
        expect(preview.displayName, 'Sara Ali');
        expect(preview.cachedAt, fixed);
      },
    );

    test(
      'evicts legacy untimestamped entries that carried role data',
      () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'user_cache_$_uid',
          jsonEncode(<String, dynamic>{
            'uid': _uid,
            'name': 'Legacy Admin',
            'role': 'admin',
          }),
        );
        final cache = UserCacheService(preferences: prefs);
        expect(cache.get(_uid), isNull);
        expect(cache.preview(_uid), isNull);
        expect(cache.contains(_uid), isFalse);
      },
    );

    test(
      'evicts display previews older than displayMaxAge and forged roles',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final cache = UserCacheService(preferences: prefs);
        final t0 = DateTime.utc(2026, 10, 1);
        UserCacheService.nowUtc = () => t0;
        await cache.set(_uid, <String, dynamic>{
          'uid': _uid,
          'name': 'Sara Ali',
          'email': 'sara@example.com',
        });
        UserCacheService.nowUtc = () => t0.add(const Duration(days: 31));
        expect(cache.preview(_uid), isNull);
        expect(cache.contains(_uid), isFalse);

        // Even a hand-forged new-format JSON cannot inject a role into preview.
        UserCacheService.nowUtc = () => t0;
        await prefs.setString(
          'user_cache_$_uid',
          jsonEncode(<String, dynamic>{
            'uid': _uid,
            'name': '',
            'email': 'sara@example.com',
            'cachedAt': t0.toIso8601String(),
            'role': 'owner',
          }),
        );
        final sanitized = cache.get(_uid)!;
        expect(sanitized.containsKey('role'), isFalse);
        expect(cache.preview(_uid)!.displayName, 'sara');
      },
    );

    test('works in memory when SharedPreferences is unavailable', () async {
      final cache = UserCacheService();
      await cache.set(_uid, <String, dynamic>{
        'uid': _uid,
        'name': 'Sara Ali',
        'role': 'lawyer',
      });
      expect(cache.preview(_uid)?.displayName, 'Sara Ali');
      await cache.clear(_uid);
      expect(cache.preview(_uid), isNull);
    });
  });

  group('Scope 1: cached profiles never authorize sessions (real REST wiring)', () {
    test(
      'cold restart with valid cache + offline profile read stays profileUnavailable, never signedIn, then recovers on retry',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final store = MemoryAuthSessionStore()..refreshToken = 'saved-refresh';
        var online = true;

        MockClient buildClient() => MockClient((request) async {
          if (request.url.path == '/auth/v1/token' &&
              request.url.queryParameters['grant_type'] == 'refresh_token') {
            return _tokenResponse();
          }
          if (request.url.path == '/rest/v1/users') {
            if (!online) {
              return http.Response('{"message":"profile db offline"}', 503);
            }
            return supabaseOk(<dynamic>[
              profileJson(uid: _uid, name: 'Sara Ali', role: 'client'),
            ]);
          }
          if (request.url.path == '/auth/v1/logout') {
            return http.Response('', 204);
          }
          return supabaseOk(<String, dynamic>{});
        });

        // Boot 1 (online): populates display cache through loadProfile().
        final first = createSupabaseSession(
          _config(),
          httpClient: buildClient(),
          sessionStore: store,
          userCache: UserCacheService(preferences: prefs),
        );
        first.start();
        await _flush();
        expect(first.isSignedIn, isTrue);
        first.dispose();

        // Boot 2 (app restart, Supabase profile read failing).
        online = false;
        final cache2 = UserCacheService(preferences: prefs);
        expect(cache2.preview(_uid)?.displayName, 'Sara Ali');
        final restarted = createSupabaseSession(
          _config(),
          httpClient: buildClient(),
          sessionStore: store,
          userCache: cache2,
        );
        addTearDown(restarted.dispose);
        restarted.start();
        await _flush();

        expect(restarted.status, SessionStatus.profileUnavailable);
        expect(restarted.isSignedIn, isFalse);
        expect(restarted.profile, isNull);
        expect(restarted.user?.uid, _uid);
        expect(restarted.unverifiedProfilePreview?.displayName, 'Sara Ali');
        expect(
          restarted.error,
          'Could not reach the server. Check your connection and retry.',
        );

        // Retry still fails -> still NOT signed in.
        await restarted.refreshProfile();
        expect(restarted.isSignedIn, isFalse);
        expect(restarted.profile, isNull);
        expect(restarted.status, SessionStatus.profileUnavailable);

        // Server recovers -> ONLY live verification establishes signedIn.
        online = true;
        await restarted.refreshProfile();
        expect(restarted.status, SessionStatus.signedIn);
        expect(restarted.isSignedIn, isTrue);
        expect(restarted.profile?.role, 'client');
        expect(restarted.unverifiedProfilePreview, isNull);
      },
    );

    test(
      'server role demotion/revocation overrides any cached client preview and closes session',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final cache = UserCacheService(preferences: prefs);
        await cache.set(_uid, <String, dynamic>{
          'uid': _uid,
          'name': 'Sara Ali',
          'email': 'sara@example.com',
          'role': 'client',
        });
        final store = MemoryAuthSessionStore()..refreshToken = 'saved-refresh';
        final client = MockClient((request) async {
          if (request.url.path == '/auth/v1/token') {
            return _tokenResponse();
          }
          if (request.url.path == '/rest/v1/users') {
            // Server now says lawyer with non-active onboarding -> denied.
            return supabaseOk(<dynamic>[
              profileJson(uid: _uid, role: 'lawyer')
                ..['onboarding_status'] = 'pending',
            ]);
          }
          if (request.url.path == '/auth/v1/logout') {
            return http.Response('', 204);
          }
          return supabaseOk(<String, dynamic>{});
        });
        final session = createSupabaseSession(
          _config(),
          httpClient: client,
          sessionStore: store,
          userCache: cache,
        );
        addTearDown(session.dispose);
        session.start();
        await _flush();

        expect(session.isSignedIn, isFalse);
        expect(session.profile, isNull);
        expect(session.status, SessionStatus.signedOut);
        expect(session.unverifiedProfilePreview, isNull);
        expect(store.refreshToken, isNull);
      },
    );

    test(
      'signIn with network profile failure never falls back to cached AppProfile',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final cache = UserCacheService(preferences: prefs);
        // FakeAuthGateway derives uid from email hash; pre-seed via one
        // successful sign-in first, then fail the next profile read.
        final gateway = FakeAuthGateway();
        var failProfile = false;
        final session = SessionController(
          auth: AuthService(
            gateway: gateway,
            userCache: cache,
            api: testApiClient(
              userProfile: null,
              currentUidProvider: () => gateway.currentUser?.uid,
              handler: (request, _) async {
                if (request.url.path.contains('/rest/v1/users')) {
                  if (failProfile) {
                    return http.Response('{"message":"down"}', 503);
                  }
                  return supabaseOk(<dynamic>[
                    profileJson(
                      uid: gateway.currentUser!.uid,
                      name: 'Sara Ali',
                    ),
                  ]);
                }
                return supabaseOk(<String, dynamic>{});
              },
            ),
          ),
        );
        addTearDown(session.dispose);
        addTearDown(gateway.dispose);

        expect(
          await session.signIn(
            email: 'sara@example.com',
            password: 'password-123',
          ),
          isTrue,
        );
        final uid = session.user!.uid;
        expect(cache.preview(uid), isNotNull);
        await session.signOut();
        // Re-seed display cache to simulate another device boot with cache.
        await cache.set(uid, <String, dynamic>{
          'uid': uid,
          'name': 'Sara Ali',
          'email': 'sara@example.com',
        });

        failProfile = true;
        final ok = await session.signIn(
          email: 'sara@example.com',
          password: 'password-123',
        );
        expect(ok, isFalse);
        expect(session.isSignedIn, isFalse);
        expect(session.status, SessionStatus.profileUnavailable);
        expect(session.profile, isNull);
        expect(session.unverifiedProfilePreview?.displayName, 'Sara Ali');

        await session.signOut();
        expect(session.unverifiedProfilePreview, isNull);
        expect(cache.preview(uid), isNull);
      },
    );

    testWidgets(
      'Splash shows explicitly unverified preview with Retry and never opens Home until server verifies',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final prefs = await SharedPreferences.getInstance();
        final cache = UserCacheService(preferences: prefs);
        await cache.set(_uid, <String, dynamic>{
          'uid': _uid,
          'name': 'Sara Ali',
          'email': 'sara@example.com',
          'role': 'admin',
        });
        var online = false;
        final client = MockClient((request) async {
          if (request.url.path == '/auth/v1/token') {
            return _tokenResponse();
          }
          if (request.url.path == '/rest/v1/users') {
            if (!online) {
              return http.Response('{"message":"offline"}', 503);
            }
            return supabaseOk(<dynamic>[
              profileJson(uid: _uid, name: 'Sara Ali', role: 'client'),
            ]);
          }
          return _homeDirectory(request);
        });
        final session = createSupabaseSession(
          _config(),
          httpClient: client,
          sessionStore: MemoryAuthSessionStore()..refreshToken = 'saved',
          userCache: cache,
        );
        addTearDown(session.dispose);
        session.start();

        await tester.pumpWidget(MyApp(session: session));
        await _drain(tester, frames: 6);
        await tester.pump(const Duration(seconds: 13));
        await tester.pump();

        expect(
          find.byKey(const ValueKey('unverified-profile-preview')),
          findsOneWidget,
        );
        expect(
          find.textContaining('Unverified on-device info: Sara Ali'),
          findsOneWidget,
        );
        expect(find.byType(HomePage), findsNothing);
        expect(find.byType(OnboardingScreen), findsNothing);

        online = true;
        await tester.tap(find.text('Retry'));
        await _drain(tester, frames: 8);
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.byType(HomePage), findsOneWidget);
        expect(
          find.byKey(const ValueKey('unverified-profile-preview')),
          findsNothing,
        );
      },
    );
  });

  group('Scope 3: LegalServiceDetailsScreen error vs empty & localized retry', () {
    Future<SessionController> pumpDetails(
      WidgetTester tester, {
      required Future<http.Response> Function(http.Request request, int attempt)
      handler,
      bool signedIn = true,
      Locale locale = const Locale('en'),
    }) async {
      tester.view.physicalSize = const Size(430, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final gateway = FakeAuthGateway();
      final session = SessionController(
        auth: AuthService(
          gateway: gateway,
          api: testApiClient(
            userProfile: signedIn ? profileJson() : null,
            currentUidProvider:
                signedIn ? () => gateway.currentUser?.uid : () => null,
            handler: handler,
          ),
        ),
      );
      addTearDown(session.dispose);
      addTearDown(gateway.dispose);
      session.start();
      if (signedIn) {
        gateway.emit(const AuthUser(uid: 'uid-1', email: 'sara@example.com'));
      }
      await _drain(tester);
      await tester.pumpWidget(
        SessionScope(
          controller: session,
          child: MaterialApp(
            locale: locale,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
            home: const LegalServiceDetailsScreen(lawyerId: 'lawyer-1'),
          ),
        ),
      );
      await _drain(tester);
      return session;
    }

    testWidgets(
      'failed reviews and availability show distinct errors (never fake empty) and retry independently',
      (tester) async {
        var reviewsFail = true;
        var availabilityFail = true;
        await pumpDetails(
          tester,
          handler: (req, _) async {
            if (req.url.path.endsWith('/lawyers')) return _lawyerRow();
            if (req.url.path.endsWith('/public_reviews')) {
              if (reviewsFail) {
                return http.Response('{"message":"reviews db down"}', 503);
              }
              return supabaseOk(<dynamic>[
                <String, dynamic>{
                  'id': 'rev-1',
                  'user_name': 'Layla',
                  'lawyer_id': 'lawyer-1',
                  'rating': 5,
                  'comment': 'Very helpful consultation.',
                },
              ]);
            }
            if (req.url.path.endsWith('/rpc/rpc_refresh_lawyer_availability')) {
              if (availabilityFail) {
                return http.Response('{"message":"slots db down"}', 503);
              }
              return supabaseOk(<String, dynamic>{
                'items': <dynamic>[
                  <String, dynamic>{
                    'id': 'av-1',
                    'lawyer_id': 'lawyer-1',
                    'date': '2026-12-15',
                    'slots': <String>['09:00'],
                  },
                ],
              });
            }
            if (req.url.path.endsWith('/favorites')) {
              return supabaseOk(
                <dynamic>[],
                headers: const <String, String>{'content-range': '*/0'},
              );
            }
            return supabaseOk(<String, dynamic>{});
          },
        );

        // Neither section may masquerade as a confirmed empty response.
        expect(find.text('No reviews yet for this lawyer.'), findsNothing);
        expect(find.textContaining('(0 reviews)'), findsNothing);
        expect(
          find.textContaining('4.9 (reviews unavailable)'),
          findsOneWidget,
        );
        expect(find.text('Could not load reviews'), findsOneWidget);
        expect(find.text('Could not load availability'), findsOneWidget);
        expect(find.text('Availability: could not be loaded'), findsOneWidget);
        expect(
          find.text('Availability: Check calendar for open dates'),
          findsNothing,
        );

        // Retry reviews only: availability error must remain untouched.
        reviewsFail = false;
        await tester.ensureVisible(find.text('Retry reviews'));
        await tester.tap(find.text('Retry reviews'));
        await _drain(tester);

        expect(
          find.byKey(const ValueKey('reviews-section-error')),
          findsNothing,
        );
        expect(find.text('Very helpful consultation.'), findsOneWidget);
        expect(find.textContaining('4.9 (1 review)'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('availability-section-error')),
          findsOneWidget,
        );

        availabilityFail = false;
        await tester.tap(find.text('Retry availability'));
        await _drain(tester);

        expect(
          find.byKey(const ValueKey('availability-section-error')),
          findsNothing,
        );
        expect(
          find.text('Availability: 1 published date(s) open for booking'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'confirmed empty lists keep genuine empty states without error cards',
      (tester) async {
        await pumpDetails(
          tester,
          handler: (req, _) async {
            if (req.url.path.endsWith('/lawyers')) {
              return _lawyerRow(rating: null);
            }
            if (req.url.path.endsWith('/public_reviews')) {
              return supabaseOk(<dynamic>[]);
            }
            if (req.url.path.endsWith('/rpc/rpc_refresh_lawyer_availability')) {
              return supabaseOk(<String, dynamic>{'items': <dynamic>[]});
            }
            if (req.url.path.endsWith('/favorites')) {
              return supabaseOk(
                <dynamic>[],
                headers: const <String, String>{'content-range': '*/0'},
              );
            }
            return supabaseOk(<String, dynamic>{});
          },
        );

        expect(find.text('No reviews yet for this lawyer.'), findsOneWidget);
        expect(find.textContaining('New (0 reviews)'), findsOneWidget);
        expect(
          find.text('Availability: Check calendar for open dates'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('reviews-section-error')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('availability-section-error')),
          findsNothing,
        );
      },
    );

    testWidgets('Arabic locale renders localized section errors and retry', (
      tester,
    ) async {
      await pumpDetails(
        tester,
        locale: const Locale('ar'),
        handler: (req, _) async {
          if (req.url.path.endsWith('/lawyers')) return _lawyerRow();
          if (req.url.path.endsWith('/public_reviews') ||
              req.url.path.endsWith('/rpc/rpc_refresh_lawyer_availability')) {
            return http.Response('{"message":"down"}', 503);
          }
          if (req.url.path.endsWith('/favorites')) {
            return supabaseOk(
              <dynamic>[],
              headers: const <String, String>{'content-range': '*/0'},
            );
          }
          return supabaseOk(<String, dynamic>{});
        },
      );

      expect(find.text('تعذّر تحميل المراجعات'), findsOneWidget);
      expect(find.text('تعذّر تحميل المواعيد المتاحة'), findsOneWidget);
      expect(find.text('إعادة تحميل المراجعات'), findsOneWidget);
      expect(find.text('إعادة تحميل المواعيد'), findsOneWidget);
      expect(
        find.text('تعذّر الوصول إلى الخادم. تحقق من الاتصال وأعد المحاولة.'),
        findsNWidgets(2),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'signed-out public availability GET failure is surfaced with retry, not empty',
      (tester) async {
        await pumpDetails(
          tester,
          signedIn: false,
          handler: (req, _) async {
            if (req.url.path.endsWith('/lawyers')) return _lawyerRow();
            if (req.url.path.endsWith('/public_reviews')) {
              return supabaseOk(<dynamic>[]);
            }
            if (req.url.path.endsWith('/availability')) {
              return http.Response('{"message":"public slots down"}', 503);
            }
            return supabaseOk(<String, dynamic>{});
          },
        );

        expect(find.text('No reviews yet for this lawyer.'), findsOneWidget);
        expect(find.text('Could not load availability'), findsOneWidget);
        expect(find.text('Retry availability'), findsOneWidget);
      },
    );

    testWidgets(
      'failed favorites read re-verifies with Supabase before toggling (never blind add)',
      (tester) async {
        var favoritesReads = 0;
        var addFavoriteCalls = 0;
        final deletedFavoriteQueries = <String>[];
        await pumpDetails(
          tester,
          handler: (req, _) async {
            if (req.url.path.endsWith('/lawyers')) return _lawyerRow();
            if (req.url.path.endsWith('/public_reviews')) {
              return supabaseOk(<dynamic>[]);
            }
            if (req.url.path.endsWith('/rpc/rpc_refresh_lawyer_availability')) {
              return supabaseOk(<String, dynamic>{'items': <dynamic>[]});
            }
            if (req.url.path.endsWith('/favorites') && req.method == 'GET') {
              favoritesReads++;
              if (favoritesReads == 1) {
                return http.Response('{"message":"fav read down"}', 503);
              }
              return supabaseOk(
                <dynamic>[
                  <String, dynamic>{
                    'id': 'fav-9',
                    'user_id': 'uid-1',
                    'lawyer_id': 'lawyer-1',
                    'created_at': '2026-12-01T00:00:00Z',
                  },
                ],
                headers: const <String, String>{'content-range': '0-0/1'},
              );
            }
            if (req.url.path.endsWith('/favorites') && req.method == 'DELETE') {
              deletedFavoriteQueries.add(req.url.query);
              return supabaseOk(<dynamic>[
                <String, dynamic>{'id': 'fav-9'},
              ]);
            }
            if (req.url.path.endsWith('/rpc/rpc_favorite_add')) {
              addFavoriteCalls++;
              return supabaseOk(<String, dynamic>{'id': 'fav-new'});
            }
            return supabaseOk(<String, dynamic>{});
          },
        );

        await tester.tap(find.byIcon(Icons.favorite_border));
        await _drain(tester);

        expect(favoritesReads, greaterThanOrEqualTo(2));
        expect(addFavoriteCalls, 0);
        expect(deletedFavoriteQueries, <String>['id=eq.fav-9']);
        expect(find.text('Removed from favorites.'), findsOneWidget);
      },
    );
  });
}
