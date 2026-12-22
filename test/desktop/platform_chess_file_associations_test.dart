import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('macOS desktop builds are unsandboxed for local file access', () {
    for (final path in <String>[
      'macos/Runner/DebugProfile.entitlements',
      'macos/Runner/Release.entitlements',
    ]) {
      final entitlements = File(path).readAsStringSync();

      expect(entitlements, contains('com.apple.security.app-sandbox'));
      expect(entitlements, contains('<false/>'));
    }
  });
}
