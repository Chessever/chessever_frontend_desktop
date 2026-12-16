import 'dart:io';

import 'package:chessever/web/shims/screen_retriever_web.dart' as screens;
import 'package:chessever/web/shims/window_manager_web.dart' as windows;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// window_manager and screen_retriever import nativeapi and `dart:ffi`, which
/// the Wasm build cannot compile, so lib/web/shims gives the browser build
/// stand-ins. The analyzer only checks the native branch of a conditional
/// export, so this keeps the stand-ins in step with what the shell calls:
/// every `windowManager.x` / `screenRetriever.x` used under lib/ must exist on
/// the web stand-in too, or the web build breaks.
void main() {
  final sources =
      Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'))
          .where((file) => !file.path.startsWith('lib/web/shims/'))
          .map((file) => file.readAsStringSync())
          .toList();

  Set<String> used(String receiver) => {
    for (final source in sources)
      for (final match in RegExp(
        '\\b$receiver\\s*\\.\\s*([a-zA-Z]+)',
      ).allMatches(source))
        match.group(1)!,
  };

  test('the code never imports the window packages around the shims', () {
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      if (file.path.startsWith('lib/web/shims/')) continue;
      expect(
        file.readAsStringSync(),
        isNot(
          matches(
            RegExp(r"import 'package:(window_manager|screen_retriever)/"),
          ),
        ),
        reason: '${file.path} must import lib/web/shims/ instead',
      );
    }
  });

  test('the web window_manager stand-in has every member the shell calls', () {
    final stub =
        File('lib/web/shims/window_manager_web.dart').readAsStringSync();
    for (final member in used('windowManager')) {
      expect(
        stub,
        matches(RegExp('\\b$member\\(')),
        reason: 'windowManager.$member is missing on the web stand-in',
      );
    }
  });

  test(
    'the web screen_retriever stand-in has every member the shell calls',
    () {
      final stub =
          File('lib/web/shims/screen_retriever_web.dart').readAsStringSync();
      for (final member in used('screenRetriever')) {
        expect(
          stub,
          matches(RegExp('\\b$member\\(')),
          reason: 'screenRetriever.$member is missing on the web stand-in',
        );
      }
    },
  );

  testWidgets('the stand-ins answer for a plain browser window', (
    tester,
  ) async {
    final manager = windows.windowManager;
    expect(await manager.isMaximized(), isFalse);
    expect(await manager.isFullScreen(), isFalse);
    expect(await manager.isFocused(), isTrue);
    var ready = false;
    await manager.waitUntilReadyToShow(null, () => ready = true);
    expect(ready, isTrue);
    final display = await screens.screenRetriever.getPrimaryDisplay();
    expect(display.size.width, greaterThan(0));
    expect(await screens.screenRetriever.getAllDisplays(), hasLength(1));
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: windows.DragToMoveArea(child: Text('child')),
      ),
    );
    expect(find.text('child'), findsOneWidget);
  });
}
