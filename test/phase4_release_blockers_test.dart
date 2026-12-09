import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:legalserviceapp/config/app_brand_config.dart';
import 'package:legalserviceapp/services/auth_service.dart';
import 'package:legalserviceapp/state/session_controller.dart';
import 'package:legalserviceapp/state/session_scope.dart';
import 'package:legalserviceapp/views/authentication/forgot_password.dart';
import 'package:legalserviceapp/views/profile/change_password.dart';
import 'package:legalserviceapp/views/subscription/subscription.dart';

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

SessionController _fakeSignedInSession({
  required Future<http.Response> Function(http.Request request, int attempt)
  handler,
}) {
  final gateway = FakeAuthGateway(
    initialUser: const AuthUser(uid: 'uid-1', email: 'sara@example.com'),
  );
  final session = SessionController(
    auth: AuthService(
      gateway: gateway,
      api: testApiClient(userProfile: profileJson(), handler: handler),
    ),
  );
  addTearDown(session.dispose);
  session.start();
  return session;
}

Iterable<String> _allTextData(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  group('B1: ChangePassword obscuring & per-field visibility toggle', () {
    testWidgets(
      'all three password fields start obscured and toggle independently',
      (tester) async {
        final session = _fakeSignedInSession(
          handler: (_, __) async => supabaseOk(<String, dynamic>{}),
        );
        await tester.pumpWidget(
          SessionScope(
            controller: session,
            child: const MaterialApp(home: ChangePassword()),
          ),
        );
        await _drain(tester, frames: 2);

        List<bool> obscuredStates() =>
            tester
                .widgetList<EditableText>(
                  find.descendant(
                    of: find.byType(ChangePassword),
                    matching: find.byType(EditableText),
                  ),
                )
                .map((e) => e.obscureText)
                .toList();

        expect(obscuredStates(), <bool>[true, true, true]);
        expect(find.byTooltip('Show password'), findsNWidgets(3));
        expect(find.byTooltip('Hide password'), findsNothing);

        // Reveal ONLY the New Password field (second toggle).
        await tester.tap(find.byTooltip('Show password').at(1));
        await tester.pump();
        expect(obscuredStates(), <bool>[true, false, true]);
        expect(find.byTooltip('Show password'), findsNWidgets(2));
        expect(find.byTooltip('Hide password'), findsOneWidget);

        // Reveal Current Password too; Confirm remains obscured.
        await tester.tap(find.byTooltip('Show password').first);
        await tester.pump();
        expect(obscuredStates(), <bool>[false, false, true]);

        // Hide New Password again without disturbing Current Password.
        // Visible hide toggles are [Current, New] in field order.
        await tester.tap(find.byTooltip('Hide password').at(1));
        await tester.pump();
        expect(obscuredStates(), <bool>[false, true, true]);
      },
    );

    testWidgets(
      'revealed fields still submit real current/new passwords through SessionController',
      (tester) async {
        final session = _fakeSignedInSession(
          handler: (_, __) async => supabaseOk(<String, dynamic>{}),
        );
        final gateway = session.authService.gateway as FakeAuthGateway;
        await _drain(tester);
        expect(session.isSignedIn, isTrue);
        await tester.pumpWidget(
          SessionScope(
            controller: session,
            child: MaterialApp(
              home: Builder(
                builder:
                    (context) => Scaffold(
                      body: FilledButton(
                        onPressed:
                            () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const ChangePassword(),
                              ),
                            ),
                        child: const Text('Open'),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Show password').first);
        await tester.pump();
        await tester.enterText(
          find.byType(TextFormField).at(0),
          'old-password-1',
        );
        await tester.enterText(
          find.byType(TextFormField).at(1),
          'new-password-9',
        );
        await tester.enterText(
          find.byType(TextFormField).at(2),
          'new-password-9',
        );
        await tester.tap(find.text('Change Password').last);
        await _drain(tester);
        // Complete the route pop + SnackBar entrance after the async submit.
        await tester.pumpAndSettle(
          const Duration(milliseconds: 50),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 5),
        );

        expect(gateway.changePasswordCalls, 1);
        expect(gateway.lastCurrentPassword, 'old-password-1');
        expect(gateway.lastNewPassword, 'new-password-9');
        expect(find.byType(ChangePassword), findsNothing);
        expect(find.text('Your password has been changed.'), findsOneWidget);
      },
    );
  });

  group('B2: AppBrandConfig.openExternal launch fallback', () {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final launchedUrls = <String>[];
    final outcomes = <bool>[];

    setUp(() {
      launchedUrls.clear();
      outcomes.clear();
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    Future<bool?> Function(MethodCall) launcherReturning(Object? result) {
      return (call) async {
        expect(call.method, 'launch');
        launchedUrls.add((call.arguments as Map)['url'] as String);
        if (result is Exception) throw result;
        return result as bool?;
      };
    }

    Widget harness({
      Locale locale = const Locale('en'),
      required Future<bool> Function(BuildContext context) action,
    }) {
      return MaterialApp(
        locale: locale,
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: Builder(
            builder:
                (context) => Center(
                  child: FilledButton(
                    onPressed: () async {
                      outcomes.add(await action(context));
                    },
                    child: const Text('Trigger'),
                  ),
                ),
          ),
        ),
      );
    }

    testWidgets(
      'successful launch returns true and shows no fallback snackbar',
      (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, launcherReturning(true));
        await tester.pumpWidget(
          harness(
            action:
                (ctx) => AppBrandConfig.openExternal(
                  ctx,
                  Uri.parse('https://samaha-group.com/privacy'),
                ),
          ),
        );
        await tester.tap(find.text('Trigger'));
        await tester.pumpAndSettle();

        expect(launchedUrls, <String>['https://samaha-group.com/privacy']);
        expect(outcomes, <bool>[true]);
        expect(find.byType(SnackBar), findsNothing);
      },
    );

    testWidgets(
      'launchUrl == false on tel: shows phone AND email fallback (EN & AR)',
      (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, launcherReturning(false));
        await tester.pumpWidget(harness(action: AppBrandConfig.callSupport));
        await tester.tap(find.text('Trigger'));
        await tester.pumpAndSettle();

        expect(launchedUrls, hasLength(1));
        expect(Uri.parse(launchedUrls.single).scheme, 'tel');
        expect(
          Uri.parse(launchedUrls.single).path,
          AppBrandConfig.supportPhoneE164,
        );
        expect(outcomes, <bool>[false]);
        expect(find.byType(SnackBar), findsOneWidget);
        final enText =
            tester
                .widget<Text>(
                  find.descendant(
                    of: find.byType(SnackBar),
                    matching: find.byType(Text),
                  ),
                )
                .data!;
        expect(enText, startsWith('Could not start the call.'));
        expect(enText, contains(AppBrandConfig.supportPhoneDisplay));
        expect(enText, contains(AppBrandConfig.supportEmail));
        expect(enText, isNot(contains('network')));

        // Arabic phone fallback.
        await tester.pumpWidget(
          harness(
            locale: const Locale('ar'),
            action: AppBrandConfig.callSupport,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Trigger'));
        await tester.pumpAndSettle();
        expect(outcomes, <bool>[false, false]);
        final arText =
            tester
                .widget<Text>(
                  find.descendant(
                    of: find.byType(SnackBar),
                    matching: find.byType(Text),
                  ),
                )
                .data!;
        expect(arText, contains('تعذّر بدء الاتصال'));
        expect(arText, contains(AppBrandConfig.supportPhoneDisplay));
        expect(arText, contains(AppBrandConfig.supportEmail));
      },
    );

    testWidgets(
      'PlatformException on mailto: shows actionable email support fallback (EN & AR)',
      (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              channel,
              launcherReturning(
                PlatformException(
                  code: 'NO_MAIL_CLIENT',
                  message: 'No mail account configured',
                ),
              ),
            );
        await tester.pumpWidget(harness(action: AppBrandConfig.emailSupport));
        await tester.tap(find.text('Trigger'));
        await tester.pumpAndSettle();

        final mailto = Uri.parse(launchedUrls.single);
        expect(mailto.scheme, 'mailto');
        expect(mailto.path, AppBrandConfig.supportEmail);
        expect(outcomes, <bool>[false]);
        final snackText =
            tester
                .widget<Text>(
                  find.descendant(
                    of: find.byType(SnackBar),
                    matching: find.byType(Text),
                  ),
                )
                .data!;
        expect(snackText, startsWith('Could not open the link or mail app.'));
        expect(snackText, contains(AppBrandConfig.supportEmail));
        expect(snackText, contains(AppBrandConfig.supportPhoneDisplay));
        expect(snackText, isNot(contains('NO_MAIL_CLIENT')));

        await tester.pumpWidget(
          harness(
            locale: const Locale('ar'),
            action: AppBrandConfig.emailSupport,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Trigger'));
        await tester.pumpAndSettle();
        expect(outcomes, <bool>[false, false]);
        final arText =
            tester
                .widget<Text>(
                  find.descendant(
                    of: find.byType(SnackBar),
                    matching: find.byType(Text),
                  ),
                )
                .data!;
        expect(arText, contains('تعذّر فتح الرابط أو تطبيق البريد'));
        expect(arText, contains(AppBrandConfig.supportEmail));
      },
    );
  });

  group('B4: ForgotPasswordScreen platform-neutral copy', () {
    for (final platform in const <TargetPlatform>[
      TargetPlatform.android,
      TargetPlatform.iOS,
    ]) {
      testWidgets(
        '${platform.name} never displays hardcoded iPhone copy before or after reset send',
        (tester) async {
          debugDefaultTargetPlatformOverride = platform;
          try {
            final session = _fakeSignedInSession(
              handler: (_, __) async => supabaseOk(<String, dynamic>{}),
            );
            await tester.pumpWidget(
              SessionScope(
                controller: session,
                child: const MaterialApp(home: ForgotPasswordScreen()),
              ),
            );
            await tester.pumpAndSettle();

            void expectNoIphone() {
              final texts = _allTextData(tester).join('\n');
              expect(texts.toLowerCase(), isNot(contains('iphone')));
              expect(texts.toLowerCase(), isNot(contains('ipad')));
              expect(texts, contains('on this device'));
            }

            expectNoIphone();
            await tester.enterText(find.byType(TextField), 'sara@example.com');
            await tester.tap(find.text('Send reset link'));
            await _drain(tester);
            expect(find.textContaining('a reset link has been sent'), findsOne);
            expectNoIphone();
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        },
      );
    }
  });

  group('SubscriptionScreen iOS zero-RPC gate & Android unchanged', () {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    http.Response plansResponse() => supabaseOk(<dynamic>[
      <String, dynamic>{
        'id': 'plan-pro',
        'title': 'Professional Counsel',
        'price': r'$49/mo',
        'features': <String>['Unlimited Case Tracking'],
        'is_popular': true,
      },
    ]);

    testWidgets(
      'iOS without existing subscription shows Contact only and calls zero RPCs',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        try {
          final mailtoUrls = <String>[];
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, (call) async {
                mailtoUrls.add((call.arguments as Map)['url'] as String);
                return true;
              });
          final rpcCalls = <String>[];
          final session = _fakeSignedInSession(
            handler: (req, _) async {
              if (req.url.path.contains('/rpc/')) rpcCalls.add(req.url.path);
              if (req.url.path.endsWith('/plans')) return plansResponse();
              if (req.url.path.endsWith('/subscriptions')) {
                return supabaseOk(
                  <dynamic>[],
                  headers: const <String, String>{'content-range': '*/0'},
                );
              }
              return supabaseOk(<String, dynamic>{});
            },
          );
          await _drain(tester);
          await tester.pumpWidget(
            SessionScope(
              controller: session,
              child: const MaterialApp(home: SubscriptionScreen()),
            ),
          );
          await _drain(tester);

          expect(find.text('Professional Counsel'), findsOneWidget);
          expect(find.textContaining('Subscribe to'), findsNothing);
          final contact = find.text(
            'Contact Samaha about Professional Counsel',
          );
          expect(contact, findsOneWidget);
          await tester.tap(contact);
          await _drain(tester);

          expect(mailtoUrls, hasLength(1));
          expect(mailtoUrls.single, startsWith('mailto:'));
          expect(rpcCalls, isEmpty);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'iOS with an existing Pending subscription exposes no Cancel RPC either',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        try {
          final allPosts = <String>[];
          final session = _fakeSignedInSession(
            handler: (req, _) async {
              if (req.method == 'POST') allPosts.add(req.url.path);
              if (req.url.path.endsWith('/plans')) return plansResponse();
              if (req.url.path.endsWith('/subscriptions')) {
                return supabaseOk(
                  <dynamic>[
                    <String, dynamic>{
                      'id': 'sub-pending-1',
                      'plan_title': 'Professional Counsel',
                      'status': 'Pending',
                    },
                  ],
                  headers: const <String, String>{'content-range': '0-0/1'},
                );
              }
              return supabaseOk(<String, dynamic>{});
            },
          );
          await _drain(tester);
          await tester.pumpWidget(
            SessionScope(
              controller: session,
              child: const MaterialApp(home: SubscriptionScreen()),
            ),
          );
          await _drain(tester);

          expect(
            find.text('My Subscription: Professional Counsel'),
            findsOneWidget,
          );
          expect(find.text('Cancel'), findsNothing);
          expect(find.textContaining('Subscribe to'), findsNothing);
          expect(allPosts, isEmpty);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'Android still creates and cancels subscriptions through the RPCs',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          var hasPendingSub = false;
          final createBodies = <Map<String, dynamic>>[];
          final cancelBodies = <Map<String, dynamic>>[];
          final session = _fakeSignedInSession(
            handler: (req, _) async {
              if (req.url.path.endsWith('/plans')) return plansResponse();
              if (req.url.path.endsWith('/subscriptions')) {
                return supabaseOk(
                  hasPendingSub
                      ? <dynamic>[
                        <String, dynamic>{
                          'id': 'sub-android-1',
                          'plan_title': 'Professional Counsel',
                          'status': 'Pending',
                        },
                      ]
                      : <dynamic>[],
                  headers: <String, String>{
                    'content-range': hasPendingSub ? '0-0/1' : '*/0',
                  },
                );
              }
              if (req.url.path.endsWith('/rpc/rpc_subscription_create')) {
                final body = Map<String, dynamic>.from(
                  jsonDecode(req.body) as Map<dynamic, dynamic>,
                );
                createBodies.add(body);
                hasPendingSub = true;
                return supabaseOk(<String, dynamic>{
                  'id': 'sub-android-1',
                  'plan_id': body['p_plan_id'],
                  'status': 'Pending',
                });
              }
              if (req.url.path.endsWith('/rpc/rpc_subscription_cancel')) {
                cancelBodies.add(
                  Map<String, dynamic>.from(
                    jsonDecode(req.body) as Map<dynamic, dynamic>,
                  ),
                );
                hasPendingSub = false;
                return supabaseOk(<String, dynamic>{
                  'id': 'sub-android-1',
                  'status': 'Cancelled',
                });
              }
              return supabaseOk(<String, dynamic>{});
            },
          );
          await _drain(tester);
          await tester.pumpWidget(
            SessionScope(
              controller: session,
              child: const MaterialApp(home: SubscriptionScreen()),
            ),
          );
          await _drain(tester);

          await tester.tap(find.text('Subscribe to Professional Counsel'));
          await _drain(tester);
          expect(createBodies, <Map<String, dynamic>>[
            <String, dynamic>{'p_plan_id': 'plan-pro', 'p_user_id': null},
          ]);
          expect(find.text('Cancel'), findsOneWidget);

          await tester.ensureVisible(find.text('Cancel'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Cancel'));
          await _drain(tester);
          expect(cancelBodies, <Map<String, dynamic>>[
            <String, dynamic>{'p_subscription_id': 'sub-android-1'},
          ]);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  });
}
