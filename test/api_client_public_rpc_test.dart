import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:legalserviceapp/config/supabase_client_config.dart';
import 'package:legalserviceapp/services/api_client.dart';

void main() {
  const url = 'https://public-rpc.supabase.co';
  const anonKey = 'sb_publishable_public_rpc_test';

  test(
    'sends anon POST without Authorization and returns decoded JSON map',
    () async {
      http.Request? seen;
      String? tokenCalls = 'not-called';
      final api = ApiClient(
        supabaseUrl: url,
        supabaseAnonKey: anonKey,
        idTokenProvider: () async {
          tokenCalls = 'called';
          return 'user-jwt-must-not-be-used';
        },
        client: MockClient((request) async {
          seen = request;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'dataset_id': 'd-123',
              'counts': <String, int>{},
            }),
            200,
            headers: const {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(api.dispose);

      final result = await api.invokeSupabasePublicRpc(
        'rpc_samaha_directory_manifest',
        <String, dynamic>{'p_dataset_id': null},
      );
      expect((result as Map)['dataset_id'], 'd-123');
      expect(tokenCalls, 'not-called');
      expect(seen!.method, 'POST');
      expect(
        seen!.url.toString(),
        '$url/rest/v1/rpc/rpc_samaha_directory_manifest',
      );
      expect(seen!.headers['apikey'], anonKey);
      expect(seen!.headers['Content-Type'], 'application/json');
      expect(seen!.headers.containsKey('Authorization'), isFalse);
      expect(jsonDecode(seen!.body), <String, dynamic>{'p_dataset_id': null});
    },
  );

  test('rejects invalid RPC identifiers before any HTTP call', () async {
    var calls = 0;
    final api = ApiClient(
      supabaseUrl: url,
      supabaseAnonKey: anonKey,
      client: MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
    );
    addTearDown(api.dispose);
    for (final bad in <String>['../admin', 'rpc-bad', 'rpc;drop', '']) {
      await expectLater(
        api.invokeSupabasePublicRpc(bad, const <String, dynamic>{}),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 400)),
      );
    }
    expect(calls, 0);
  });

  test('fails with 503 when Supabase configuration is invalid', () async {
    final api = ApiClient(
      config: SupabaseClientConfig.resolve(url: '', anonKey: ''),
    );
    addTearDown(api.dispose);
    await expectLater(
      api.invokeSupabasePublicRpc(
        'rpc_samaha_directory_snapshot',
        const <String, dynamic>{'p_dataset_id': null},
      ),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 503)),
    );
  });

  test('preserves PostgREST error code/message on non-2xx responses', () async {
    final api = ApiClient(
      supabaseUrl: url,
      supabaseAnonKey: anonKey,
      client: MockClient(
        (_) async => http.Response(
          '{"code":"PT404","message":"SAMAHA_DIRECTORY_UNPUBLISHED","details":null}',
          404,
          headers: const {'content-type': 'application/json'},
        ),
      ),
    );
    addTearDown(api.dispose);
    await expectLater(
      api.invokeSupabasePublicRpc(
        'rpc_samaha_directory_snapshot',
        const <String, dynamic>{'p_dataset_id': null},
      ),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'status', 404)
            .having((e) => e.isNotFound, 'isNotFound', isTrue)
            .having((e) => e.code, 'code', 'PT404')
            .having(
              (e) => e.message,
              'message',
              'SAMAHA_DIRECTORY_UNPUBLISHED',
            ),
      ),
    );
  });

  test(
    'maps timeout and transport failure to transient ApiException kinds',
    () async {
      final timeout = ApiClient(
        supabaseUrl: url,
        supabaseAnonKey: anonKey,
        requestTimeout: const Duration(milliseconds: 5),
        client: MockClient(
          (_) => Future<http.Response>.delayed(
            const Duration(milliseconds: 50),
            () => http.Response('{}', 200),
          ),
        ),
      );
      addTearDown(timeout.dispose);
      await expectLater(
        timeout.invokeSupabasePublicRpc(
          'rpc_samaha_directory_manifest',
          const <String, dynamic>{},
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.kind, 'kind', ApiErrorKind.timeout)
              .having((e) => e.isTransient, 'isTransient', isTrue),
        ),
      );

      final offline = ApiClient(
        supabaseUrl: url,
        supabaseAnonKey: anonKey,
        client: MockClient((_) async => throw http.ClientException('dns')),
      );
      addTearDown(offline.dispose);
      await expectLater(
        offline.invokeSupabasePublicRpc(
          'rpc_samaha_directory_manifest',
          const <String, dynamic>{},
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.kind, 'kind', ApiErrorKind.network)
              .having((e) => e.isTransient, 'isTransient', isTrue),
        ),
      );
    },
  );
}
