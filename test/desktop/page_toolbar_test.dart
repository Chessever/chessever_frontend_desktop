import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _box(String key, double width) =>
    SizedBox(key: ValueKey(key), width: width);

Future<void> _pump(WidgetTester tester, double width, Widget toolbar) =>
    tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, child: toolbar),
        ),
      ),
    );

Rect _rect(WidgetTester tester, String key) =>
    tester.getRect(find.byKey(ValueKey(key)));

/// One toolbar row for every page with filters: controls in order, one
/// height and gap, search taking the rest; wrapping as a whole on narrow
/// panes and scrolling sideways on phones.
void main() {
  testWidgets('controls share one line; search keeps its width at the end', (
    tester,
  ) async {
    await _pump(
      tester,
      800,
      PageToolbar(
        inset: 24,
        controls: [_box('a', 100), _box('b', 120)],
        search: _box('search', 0),
      ),
    );
    final a = _rect(tester, 'a');
    final b = _rect(tester, 'b');
    final search = _rect(tester, 'search');
    expect(a.left, 24);
    expect(b.left, a.right + PageGrid.space2);
    expect(search.width, PageGrid.searchFieldWidth);
    expect(search.right, 800 - 24);
    expect(search.left, greaterThan(b.right + PageGrid.space2));
    for (final rect in [a, b, search]) {
      expect(rect.height, PageGrid.controlHeight);
      expect(rect.top, a.top);
    }
  });

  testWidgets('a narrow row wraps in order; search keeps a usable width', (
    tester,
  ) async {
    await _pump(
      tester,
      300,
      PageToolbar(
        controls: [_box('a', 150), _box('b', 120), _box('c', 100)],
        search: _box('search', 0),
      ),
    );
    final a = _rect(tester, 'a');
    final b = _rect(tester, 'b');
    final c = _rect(tester, 'c');
    final search = _rect(tester, 'search');
    expect(b.top, a.top);
    expect(c.top, a.bottom + PageGrid.space2);
    expect(c.left, 0);
    // 300 - 100 - 8 leaves 192, under the minimum: search takes a line,
    // no wider than the row.
    expect(search.top, c.bottom + PageGrid.space2);
    expect(search.width, 300);
    expect(search.right, 300);
  });

  testWidgets('a control with nothing to show takes no gap', (tester) async {
    await _pump(
      tester,
      800,
      PageToolbar(controls: [_box('a', 100), _box('none', 0), _box('b', 80)]),
    );
    expect(_rect(tester, 'b').left, _rect(tester, 'a').right + PageGrid.space2);
  });

  testWidgets('a phone line rests on the grid and scrolls edge to edge', (
    tester,
  ) async {
    await _pump(
      tester,
      360,
      PageToolbar(
        scroll: true,
        inset: 16,
        controls: [_box('a', 80)],
        search: _box('search', 0),
      ),
    );
    final a = _rect(tester, 'a');
    final search = _rect(tester, 'search');
    expect(a.left, 16);
    expect(search.left, 16);
    expect(search.right, 360 - 16);
    expect(search.top, a.bottom + PageGrid.space2);
    // The scrolling line spans the pane, gutters included.
    expect(
      tester.getRect(find.byType(SingleChildScrollView)),
      const Rect.fromLTWH(0, 0, 360, PageGrid.controlHeight),
    );
  });

  testWidgets('controls read the row width', (tester) async {
    double? seen;
    await _pump(
      tester,
      700,
      PageToolbar(
        inset: 24,
        controls: [
          Builder(
            builder: (context) {
              seen = PageToolbar.widthOf(context);
              return const SizedBox(width: 10);
            },
          ),
        ],
      ),
    );
    expect(seen, 700 - 48);
  });

  testWidgets('with a little less room, search shrinks before it wraps', (
    tester,
  ) async {
    await _pump(
      tester,
      500,
      PageToolbar(controls: [_box('a', 200)], search: _box('search', 0)),
    );
    final search = _rect(tester, 'search');
    // 500 - 200 - 8 = 292: under the full width, above the minimum.
    expect(search.width, 292);
    expect(search.top, _rect(tester, 'a').top);
    expect(search.right, 500);
  });
}
