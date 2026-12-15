import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _headerHeight = 220.0;
const _barHeight = 48.0;

class _BuildCounter extends StatelessWidget {
  const _BuildCounter({required this.counts, required this.name, this.child});
  final Map<String, int> counts;
  final String name;
  final Widget? child;
  @override
  Widget build(BuildContext context) {
    counts.update(name, (value) => value + 1, ifAbsent: () => 1);
    return child ?? const SizedBox.shrink();
  }
}

Widget _app({
  int items = 80,
  CollapsingHeaderController? controller,
  Widget? headerChild,
  Map<String, int>? counts,
  bool reduceMotion = false,
  bool withBar = true,
  ScrollController? scroll,
}) {
  final builds = counts ?? <String, int>{};
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(800, 600),
        disableAnimations: reduceMotion,
      ),
      child: Scaffold(
        body: CollapsingHeaderLayout(
          controller: controller,
          header: _BuildCounter(
            counts: builds,
            name: 'header',
            child: SizedBox(
              key: const Key('header'),
              height: _headerHeight,
              child: Column(
                children: [
                  const Text('Full header'),
                  if (headerChild != null) headerChild,
                ],
              ),
            ),
          ),
          collapsedBar:
              withBar
                  ? Builder(
                    builder:
                        (context) => SizedBox(
                          key: const Key('bar'),
                          height: _barHeight,
                          child: TextButton(
                            onPressed:
                                () =>
                                    CollapsingHeaderController.maybeOf(
                                      context,
                                    )!.reveal(),
                            child: const Text('Show header'),
                          ),
                        ),
                  )
                  : null,
          body: _BuildCounter(
            counts: builds,
            name: 'body',
            child: ListView.builder(
              controller: scroll,
              itemCount: items,
              itemExtent: 50,
              itemBuilder: (_, index) => Text('Row $index'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('CollapsingHeaderPolicy', () {
    bool fold(bool collapsed, double pixels, {double max = 2000}) =>
        CollapsingHeaderPolicy.nextCollapsed(
          collapsed: collapsed,
          pixels: pixels,
          minScrollExtent: 0,
          maxScrollExtent: max,
          foldRoom: 300,
        );

    test('folds past 24 px and unfolds only at the top (Home v3)', () {
      expect(fold(false, 0), isFalse);
      expect(fold(false, 24), isFalse);
      expect(fold(false, 25), isTrue);
      expect(fold(true, 25), isTrue);
      expect(fold(true, 1), isTrue);
      expect(fold(true, 0), isFalse);
      expect(fold(true, -12), isFalse, reason: 'overscroll at the top');
    });

    test('a list that would fit after folding never folds', () {
      expect(fold(false, 200, max: 324), isFalse);
      expect(fold(false, 200, max: 325), isTrue);
    });

    CollapsingHeaderPhase next(
      CollapsingHeaderPhase phase,
      double pixels, {
      bool focus = false,
      bool scrolled = true,
    }) => CollapsingHeaderPolicy.next(
      phase: phase,
      pixels: pixels,
      minScrollExtent: 0,
      maxScrollExtent: 2000,
      foldRoom: 300,
      headerHasFocus: focus,
      scrolled: scrolled,
    );

    test('a focused header never folds', () {
      expect(
        next(CollapsingHeaderPhase.expanded, 400, focus: true),
        CollapsingHeaderPhase.expanded,
      );
      expect(
        next(CollapsingHeaderPhase.peeking, 400, focus: true),
        CollapsingHeaderPhase.peeking,
      );
    });

    test('a peek closes on the next scroll, not on a metrics change', () {
      expect(
        next(CollapsingHeaderPhase.peeking, 400),
        CollapsingHeaderPhase.collapsed,
      );
      expect(
        next(CollapsingHeaderPhase.peeking, 0),
        CollapsingHeaderPhase.expanded,
      );
      expect(
        next(CollapsingHeaderPhase.peeking, 400, scrolled: false),
        CollapsingHeaderPhase.peeking,
      );
    });

    test('collapsed unfolds back at the top', () {
      expect(
        next(CollapsingHeaderPhase.collapsed, 400),
        CollapsingHeaderPhase.collapsed,
      );
      expect(
        next(CollapsingHeaderPhase.collapsed, 0),
        CollapsingHeaderPhase.expanded,
      );
    });
  });

  group('CollapsingHeaderLayout', () {
    testWidgets('folds after a scroll, gives the body the room, unfolds at '
        'the top', (tester) async {
      final controller = CollapsingHeaderController();
      final scroll = ScrollController();
      await tester.pumpWidget(_app(controller: controller, scroll: scroll));
      expect(tester.getTopLeft(find.text('Row 0')).dy, _headerHeight);
      expect(find.text('Show header').hitTestable(), findsNothing);

      scroll.jumpTo(200);
      await tester.pump();
      expect(controller.phase, CollapsingHeaderPhase.collapsed);
      await tester.pumpAndSettle();
      expect(find.text('Full header').hitTestable(), findsNothing);
      expect(find.text('Show header').hitTestable(), findsOneWidget);
      // The body now starts under the bar: row 4 (y 200) sits at the top.
      expect(tester.getTopLeft(find.text('Row 4')).dy, _barHeight);

      scroll.jumpTo(0);
      await tester.pump();
      expect(controller.phase, CollapsingHeaderPhase.expanded);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Row 0')).dy, _headerHeight);
      expect(find.text('Full header').hitTestable(), findsOneWidget);
    });

    testWidgets('fold frames rebuild neither the header nor the body', (
      tester,
    ) async {
      final counts = <String, int>{};
      final scroll = ScrollController();
      await tester.pumpWidget(_app(counts: counts, scroll: scroll));
      final before = Map.of(counts);
      scroll.jumpTo(300);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(counts['header'], before['header']);
      expect(counts['body'], before['body']);
    });

    testWidgets('the body does not move while the fold animates', (
      tester,
    ) async {
      final scroll = ScrollController();
      await tester.pumpWidget(_app(scroll: scroll));
      scroll.jumpTo(100);
      await tester.pump();
      // Mid-fold, row 2 moves up smoothly from 220 + 100 - 100 = 220.
      final positions = <double>[];
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        positions.add(tester.getTopLeft(find.text('Row 2')).dy);
      }
      for (var i = 1; i < positions.length; i++) {
        expect(positions[i], lessThanOrEqualTo(positions[i - 1]));
      }
      expect(positions.last, _barHeight);
    });

    testWidgets('a short list never folds', (tester) async {
      final controller = CollapsingHeaderController();
      final scroll = ScrollController();
      // 10 rows x 50 = 500 in a 380 viewport: max 120, fold room 172.
      await tester.pumpWidget(
        _app(controller: controller, items: 10, scroll: scroll),
      );
      scroll.jumpTo(100);
      await tester.pump();
      expect(controller.phase, CollapsingHeaderPhase.expanded);
    });

    testWidgets('a header holding focus stays open while the list scrolls', (
      tester,
    ) async {
      final controller = CollapsingHeaderController();
      final scroll = ScrollController();
      await tester.pumpWidget(
        _app(
          controller: controller,
          scroll: scroll,
          headerChild: const SizedBox(width: 200, child: TextField()),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
      scroll.jumpTo(400);
      await tester.pump();
      expect(controller.phase, CollapsingHeaderPhase.expanded);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
    });

    testWidgets('the bar peeks the header over a still body; the next scroll '
        'folds it', (tester) async {
      final controller = CollapsingHeaderController();
      final scroll = ScrollController();
      await tester.pumpWidget(_app(controller: controller, scroll: scroll));
      scroll.jumpTo(600);
      await tester.pumpAndSettle();
      final row = tester.getTopLeft(find.text('Row 14')).dy;

      await tester.tap(find.text('Show header'));
      await tester.pumpAndSettle();
      expect(controller.phase, CollapsingHeaderPhase.peeking);
      expect(find.text('Full header').hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(find.text('Row 14')).dy, row);

      scroll.jumpTo(650);
      await tester.pump();
      expect(controller.phase, CollapsingHeaderPhase.collapsed);
      await tester.pumpAndSettle();
      expect(find.text('Full header').hitTestable(), findsNothing);
    });

    testWidgets('a peek closed at the top settles open, docked', (
      tester,
    ) async {
      final controller = CollapsingHeaderController();
      final scroll = ScrollController();
      await tester.pumpWidget(_app(controller: controller, scroll: scroll));
      scroll.jumpTo(600);
      await tester.pumpAndSettle();
      controller.reveal();
      await tester.pumpAndSettle();
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      expect(controller.phase, CollapsingHeaderPhase.expanded);
      expect(tester.getTopLeft(find.text('Row 0')).dy, _headerHeight);
    });

    testWidgets('the mouse wheel over the header scrolls the list', (
      tester,
    ) async {
      final scroll = ScrollController();
      await tester.pumpWidget(_app(scroll: scroll));
      // Let the list report itself once.
      scroll.jumpTo(1);
      await tester.pump();
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        pointer.hover(tester.getCenter(find.byKey(const Key('header')))),
      );
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
    });

    testWidgets('reduced motion folds without animating', (tester) async {
      final controller = CollapsingHeaderController();
      final scroll = ScrollController();
      await tester.pumpWidget(
        _app(controller: controller, scroll: scroll, reduceMotion: true),
      );
      scroll.jumpTo(300);
      await tester.pump();
      await tester.pump();
      expect(find.text('Full header').hitTestable(), findsNothing);
      expect(tester.getTopLeft(find.text('Row 6')).dy, _barHeight);
    });

    testWidgets('content that shrinks to fit unfolds the header', (
      tester,
    ) async {
      final controller = CollapsingHeaderController();
      final scroll = ScrollController();
      await tester.pumpWidget(_app(controller: controller, scroll: scroll));
      scroll.jumpTo(300);
      await tester.pumpAndSettle();
      expect(controller.phase, CollapsingHeaderPhase.collapsed);
      await tester.pumpWidget(
        _app(controller: controller, scroll: scroll, items: 3),
      );
      await tester.pumpAndSettle();
      expect(controller.phase, CollapsingHeaderPhase.expanded);
    });

    Widget layout({
      required CollapsingHeaderController controller,
      required Widget body,
      Widget? bar,
      bool keepHeaderMounted = true,
    }) => MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(800, 600)),
        child: Scaffold(
          body: CollapsingHeaderLayout(
            controller: controller,
            keepHeaderMounted: keepHeaderMounted,
            header: const SizedBox(
              key: Key('header'),
              height: _headerHeight,
              child: Text('Full header'),
            ),
            collapsedBar:
                bar ?? const SizedBox(height: _barHeight, child: Text('Bar')),
            body: body,
          ),
        ),
      ),
    );

    Widget rows(ScrollController scroll, int count) => ListView.builder(
      controller: scroll,
      itemCount: count,
      itemExtent: 50,
      itemBuilder: (_, index) => Text('Row $index'),
    );

    testWidgets('a list inside the bar (a menu) never drives the fold', (
      tester,
    ) async {
      final controller = CollapsingHeaderController();
      final scroll = ScrollController();
      final menu = ScrollController();
      await tester.pumpWidget(
        layout(
          controller: controller,
          body: rows(scroll, 80),
          bar: SizedBox(
            height: _barHeight,
            child: ListView.builder(
              controller: menu,
              itemCount: 20,
              itemExtent: 20,
              itemBuilder: (_, i) => Text('Item $i'),
            ),
          ),
        ),
      );
      scroll.jumpTo(400);
      await tester.pumpAndSettle();
      expect(controller.phase, CollapsingHeaderPhase.collapsed);
      menu.jumpTo(40);
      await tester.pump();
      menu.jumpTo(0);
      await tester.pumpAndSettle();
      expect(controller.phase, CollapsingHeaderPhase.collapsed);
    });

    testWidgets('the wheel over the header ignores a list that is gone', (
      tester,
    ) async {
      final controller = CollapsingHeaderController();
      final scroll = ScrollController();
      await tester.pumpWidget(
        layout(controller: controller, body: rows(scroll, 80)),
      );
      scroll.jumpTo(10);
      await tester.pump();
      // A loading state replaces the list.
      await tester.pumpWidget(
        layout(controller: controller, body: const Text('Loading')),
      );
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(const Offset(400, 100)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a header not kept mounted leaves the tree once folded', (
      tester,
    ) async {
      final controller = CollapsingHeaderController();
      final scroll = ScrollController();
      await tester.pumpWidget(
        layout(
          controller: controller,
          keepHeaderMounted: false,
          body: rows(scroll, 80),
        ),
      );
      scroll.jumpTo(400);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('header')), findsNothing);
    });

    testWidgets('a peek over content that shrinks to fit settles open', (
      tester,
    ) async {
      final controller = CollapsingHeaderController();
      final scroll = ScrollController();
      await tester.pumpWidget(
        layout(controller: controller, body: rows(scroll, 80)),
      );
      scroll.jumpTo(400);
      await tester.pumpAndSettle();
      controller.reveal();
      await tester.pumpAndSettle();
      expect(controller.phase, CollapsingHeaderPhase.peeking);
      // A filter in the header leaves three rows.
      await tester.pumpWidget(
        layout(controller: controller, body: rows(scroll, 3)),
      );
      await tester.pumpAndSettle();
      expect(controller.phase, CollapsingHeaderPhase.expanded);
      expect(tester.getTopLeft(find.text('Row 0')).dy, _headerHeight);
    });

    testWidgets('a click in the content closes a peek', (tester) async {
      final controller = CollapsingHeaderController();
      final scroll = ScrollController();
      await tester.pumpWidget(
        layout(controller: controller, body: rows(scroll, 80)),
      );
      scroll.jumpTo(400);
      await tester.pumpAndSettle();
      controller.reveal();
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(400, 500));
      await tester.pumpAndSettle();
      expect(controller.phase, CollapsingHeaderPhase.collapsed);
    });

    testWidgets('wrap keeps a plain header in a Column', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CollapsingHeaderLayout.wrap(
            header: const SizedBox(height: 40, child: Text('plain')),
            body: const SizedBox.expand(),
          ),
        ),
      );
      expect(find.byType(CollapsingHeaderLayout), findsNothing);
      expect(find.text('plain'), findsOneWidget);
    });
  });
}
