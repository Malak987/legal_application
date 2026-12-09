import 'package:flutter_test/flutter_test.dart';
import 'package:legalserviceapp/config/supabase_config.dart';
import 'package:legalserviceapp/models/app_profile.dart';
import 'package:legalserviceapp/services/api_client.dart';
import 'package:legalserviceapp/services/app_repository.dart';
import 'package:legalserviceapp/services/auth_service.dart';
import 'package:legalserviceapp/services/user_cache_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

class _FailingSignOutGateway extends FakeAuthGateway {
  _FailingSignOutGateway({this.onSignOut})
    : super(
        initialUser: const AuthUser(uid: 'uid-1', email: 'sara@example.com'),
      );

  final void Function()? onSignOut;

  @override
  Future<void> signOut() async {
    signOutCalls++;
    onSignOut?.call();
    throw AuthException('offline', code: 'network');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Public user role normalization', () {
    test("treats both live 'user' and legacy 'client' as client role", () {
      for (final role in const ['user', 'client']) {
        final profile = AppProfile.fromJson({
          'id': 'p-1',
          'auth_user_id': 'auth-1',
          'email': 'sara@example.com',
          'name': 'Sara',
          'role': role,
          'onboarding_status': 'active',
        });
        expect(profile.hasValidRole, isTrue, reason: role);
        expect(profile.isClient, isTrue, reason: role);
        expect(profile.isLawyer, isFalse, reason: role);
        expect(profile.isAdmin, isFalse, reason: role);
      }
    });

    test('recognizes admin/owner/lawyer without granting them client role', () {
      for (final role in const ['admin', 'owner', 'lawyer']) {
        final profile = AppProfile.fromJson({
          'id': 'p-2',
          'email': 'staff@example.com',
          'name': 'Staff',
          'role': role,
        });
        expect(profile.hasValidRole, isTrue, reason: role);
        expect(profile.isClient, isFalse, reason: role);
        expect(profile.isLawyer, role == 'lawyer', reason: role);
        expect(
          profile.isAdmin,
          role == 'admin' || role == 'owner',
          reason: role,
        );
      }
    });

    test('AuthService admits live user-role profiles at sign-in', () async {
      final gateway = FakeAuthGateway();
      gateway.emitAuthEvents = false;
      final auth = AuthService(
        gateway: gateway,
        api: testApiClient(
          userProfile: profileJson(role: 'user'),
          handler: (_, _) async => jsonError(404, 'unused'),
        ),
      );
      final profile = await auth.signIn(
        email: 'sara@example.com',
        password: 'secret123',
      );
      expect(profile.role, 'user');
      expect(profile.isClient, isTrue);
      auth.dispose();
    });
  });

  group('Platform auth redirect resolution', () {
    test('falls back to per-platform default when no explicit override', () {
      expect(
        SupabaseConfig.resolveAuthRedirectUrl(isAndroid: true),
        'legalserviceapp://auth-callback',
      );
      expect(
        SupabaseConfig.resolveAuthRedirectUrl(isAndroid: false),
        'com.samaha.legal://auth/callback',
      );
    });
  });

  group('AppRepository.deleteMyAccount', () {
    test('accepts confirmed Full Purge response', () async {
      final repo = AppRepository(
        testApiClient(
          userProfile: profileJson(),
          handler: (request, _) async {
            expect(
              request.url.path,
              endsWith('/functions/v1/delete-my-account'),
            );
            return jsonOk({
              'deleted': true,
              'authRevoked': true,
              'profilePurged': true,
              'profileRetained': false,
            });
          },
        ),
      );
      await repo.deleteMyAccount();
    });

    test('accepts the deployed self-delete success contract', () async {
      final repo = AppRepository(
        testApiClient(
          userProfile: profileJson(),
          handler:
              (_, _) async => jsonOk({
                'deleted': true,
                'alreadyDeleted': false,
                'profileDeleted': true,
                'historyDeleted': true,
              }),
        ),
      );
      await repo.deleteMyAccount();
    });

    test('never accepts contradictory legacy success flags', () async {
      final repo = AppRepository(
        testApiClient(
          userProfile: profileJson(),
          handler:
              (_, _) async => jsonOk({
                'deleted': true,
                'profileDeleted': true,
                'historyDeleted': true,
                'authRevoked': false,
              }),
        ),
      );
      await expectLater(repo.deleteMyAccount(), throwsA(isA<ApiException>()));
    });

    test(
      'rejects unconfirmed, unrevoked, or retained-profile responses',
      () async {
        for (final body in <Map<String, dynamic>>[
          {'deleted': false, 'authRevoked': true, 'profileRetained': false},
          {'deleted': true, 'authRevoked': false, 'profileRetained': false},
          {'deleted': true, 'authRevoked': true, 'profileRetained': true},
          {'deleted': true},
          {'deleted': true, 'authRevoked': true, 'profileRetained': false},
          {
            'deleted': true,
            'authRevoked': true,
            'profilePurged': null,
            'profileRetained': false,
          },
          {
            'deleted': true,
            'authRevoked': true,
            'profilePurged': false,
            'profileRetained': false,
          },
          {
            'deleted': true,
            'authRevoked': true,
            'profilePurged': true,
            'profileRetained': null,
          },
        ]) {
          final repo = AppRepository(
            testApiClient(
              userProfile: profileJson(),
              handler: (_, _) async => jsonOk(body),
            ),
          );
          await expectLater(
            repo.deleteMyAccount(),
            throwsA(isA<ApiException>()),
            reason: body.toString(),
          );
        }
      },
    );

    test('preserves structured 502 code and revoked-auth context', () async {
      final repo = AppRepository(
        testApiClient(
          userProfile: profileJson(),
          handler:
              (_, _) async => jsonOk({
                'error': 'PROFILE_PURGE_UNVERIFIED',
                'code': 'PROFILE_PURGE_UNVERIFIED',
                'message':
                    'Your sign-in access was permanently revoked, but profile removal could not be verified.',
                'deleted': false,
                'authRevoked': true,
                'retrySafe': false,
              }, status: 502),
        ),
      );
      await expectLater(
        repo.deleteMyAccount(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 502)
              .having((e) => e.code, 'code', 'PROFILE_PURGE_UNVERIFIED')
              .having((e) => e.authRevoked, 'authRevoked', isTrue)
              .having(
                (e) => e.hasActionableServerMessage,
                'hasActionableServerMessage',
                isTrue,
              )
              .having(
                (e) => e.message,
                'message',
                contains('sign-in access was permanently revoked'),
              ),
        ),
      );
    });
  });

  group('AuthService.signOut cache and UID hygiene', () {
    test(
      'clears application UID before signOut and evicts prior UID cache on error',
      () async {
        String? uidInsideGatewaySignOut;
        late final _FailingSignOutGateway gateway;
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final cache = UserCacheService(preferences: prefs);
        await cache.set('uid-1', {
          'uid': 'uid-1',
          'role': 'user',
          'name': 'Sara',
        });
        final api = testApiClient(
          userProfile: profileJson(uid: 'profile-1'),
          currentUidProvider: () => gateway.currentUser?.uid,
          handler: (_, _) async => jsonError(404, 'unused'),
        );
        gateway = _FailingSignOutGateway(
          onSignOut: () => uidInsideGatewaySignOut = api.currentUid,
        );
        await api.getMyProfile();
        expect(api.currentUid, 'profile-1');

        final auth = AuthService(gateway: gateway, api: api, userCache: cache);
        await expectLater(auth.signOut(), throwsA(isA<AuthException>()));

        expect(
          uidInsideGatewaySignOut,
          'uid-1',
          reason: 'application profile UID must be cleared before signOut runs',
        );
        expect(api.currentUid, 'uid-1');
        expect(auth.getCachedProfile('uid-1'), isNull);
        expect(gateway.signOutCalls, 1);
        auth.dispose();
      },
    );
  });
}
