import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Keep widget tests deterministic and offline.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await testMain();
}
