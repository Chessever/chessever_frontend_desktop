import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A desktop search field never stretches across a wide pane: in a wider
/// slot it keeps [DesktopButtonMetrics.searchFieldWidth] on the start edge
/// and the rest stays empty. (A phone's takes its whole line; compact web
/// layout only exists in the browser build.)
void main() {
  Future<Rect> pump(
    WidgetTester tester, {
    bool compact = false,
    double? maxWidth,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 200);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CompactWebLayout(
            enabled: compact,
            child: Row(
              children: [
                Expanded(
                  child: DesktopSearchField(
                    controller: TextEditingController(),
                    onChanged: (_) {},
                    maxWidth: maxWidth,
                  ),
                ),
                const SizedBox(width: 100, height: 38),
              ],
            ),
          ),
        ),
      ),
    );
    return tester.getRect(find.byType(TextField).first);
  }

  testWidgets('a wide slot keeps the field at its width, on the start edge', (
    tester,
  ) async {
    await pump(tester);
    final box = tester.getRect(find.byType(DesktopSearchField));
    final field = tester.getRect(
      find
          .descendant(
            of: find.byType(DesktopSearchField),
            matching: find.byType(ConstrainedBox),
          )
          .first,
    );
    expect(box.width, 1100);
    expect(field.width, DesktopButtonMetrics.searchFieldWidth);
    expect(field.left, 0);
  });

  testWidgets('a field asked to fill its slot does', (tester) async {
    await pump(tester, maxWidth: double.infinity);
    final field = tester.getRect(
      find
          .descendant(
            of: find.byType(DesktopSearchField),
            matching: find.byType(ConstrainedBox),
          )
          .first,
    );
    expect(field.width, 1100);
  });
}
