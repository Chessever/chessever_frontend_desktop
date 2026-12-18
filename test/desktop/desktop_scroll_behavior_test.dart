import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/desktop_scroll_behavior.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpList(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const DesktopScrollBehavior(),
        home: CompactWebLayout(
          enabled: true,
          child: ListView(
            children: [
              for (var i = 0; i < 60; i++)
                SizedBox(height: 40, child: Text('$i')),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('the touch layout draws no automatic scrollbar', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      await pumpList(tester, const Size(390, 844));
      expect(find.byType(Scrollbar), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a wide desktop window keeps its scrollbar', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      await pumpList(tester, const Size(1440, 900));
      expect(find.byType(Scrollbar), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
