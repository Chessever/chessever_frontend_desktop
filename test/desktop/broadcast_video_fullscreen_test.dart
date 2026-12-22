import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Upstream `webview_all` 1.5.5 ships `setFullscreenDelegate` natively on both
/// macOS (enabling `WKPreferences.isElementFullscreenEnabled`) and Windows
/// (bridging WebView2 `ContainsFullScreenElementChanged`). These pins keep the
/// upstream dependency clean (no stale `third_party/` overrides) and verify the
/// broadcast panel keeps both fullscreen hooks plus the Windows GlobalKey move.
void main() {
  String read(String path) => File(path).readAsStringSync();

  group('upstream webview_all 1.5.5 fullscreen support', () {
    test('pubspec uses upstream webview_all without third_party overrides', () {
      final pubspec = read('pubspec.yaml');
      expect(pubspec, contains('webview_all: ^1.5.5'));
      expect(pubspec, contains('webview_all_wkwebview: ^1.5.5'));
      expect(pubspec, contains('webview_all_windows: ^1.5.5'));
      final overrides = pubspec.substring(
        pubspec.indexOf('dependency_overrides:'),
      );
      expect(overrides, isNot(contains('webview_all_wkwebview')));
      expect(overrides, isNot(contains('webview_all_windows')));
      expect(
        Directory('third_party/webview_all_wkwebview').existsSync(),
        isFalse,
      );
      expect(
        Directory('third_party/webview_all_windows').existsSync(),
        isFalse,
      );
    });

    test(
      'the broadcast panel wires setFullscreenDelegate for macOS and Windows',
      () {
        final panel = read('lib/desktop/widgets/broadcast_video_panel.dart');
        expect(panel, contains('controller.setFullscreenDelegate('));
        expect(panel, contains('WebViewFullscreenDelegate('));
        expect(panel, contains('if (hostIsMacOS)'));
        expect(panel, contains('else if (hostIsWindows)'));
        expect(panel, contains('_onWindowsFullscreenChanged(true)'));
        expect(panel, contains('_onWindowsFullscreenChanged(false)'));
      },
    );

    test('the panel moves the Windows player only by its GlobalKey', () {
      final panel = read('lib/desktop/widgets/broadcast_video_panel.dart');
      expect(panel, contains('rootOverlay: true'));
      expect(panel, contains('KeyedSubtree(key: _playerKey, child: view)'));
      // Both mounts build the player through the keyed helper, never a
      // bare WebViewWidget that would remount it.
      expect(
        RegExp(r'WebViewWidget\(').allMatches(panel).length,
        1,
        reason: 'only _playerView may build the WebViewWidget',
      );
      expect(panel, contains('child: _playerView(controller),'));
      expect(panel, contains('_playerView(_ensureController()),'));
    });
  });
}
