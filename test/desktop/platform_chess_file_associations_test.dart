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

  test('Windows destroys the Flutter host before uninitializing COM', () {
    final main = File('windows/runner/main.cpp').readAsStringSync();
    final hostStart = main.indexOf('int RunFlutterApplication(');
    final entrypointStart = main.indexOf('int APIENTRY wWinMain(');

    expect(hostStart, isNonNegative);
    expect(entrypointStart, greaterThan(hostStart));

    final host = main.substring(hostStart, entrypointStart);
    final entrypoint = main.substring(entrypointStart);
    expect(host, contains('flutter::DartProject project(L"data");'));
    expect(host, contains('FlutterWindow window(project);'));
    expect(host, isNot(contains('::CoUninitialize();')));
    expect(entrypoint, isNot(contains('FlutterWindow window(project);')));
    final runIndex = entrypoint.indexOf('RunFlutterApplication(');
    final uninitializeIndex = entrypoint.indexOf('::CoUninitialize();');
    expect(runIndex, isNonNegative);
    expect(uninitializeIndex, isNonNegative);
    expect(runIndex, lessThan(uninitializeIndex));
    expect(entrypoint, contains('if (SUCCEEDED(com_result))'));
  });
}
