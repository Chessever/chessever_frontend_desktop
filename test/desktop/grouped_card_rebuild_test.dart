import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final layout in DesktopCardLayout.values) {
    testWidgets(
      '$layout: scrolling retains cells; model and width still update',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final builds = <int>{};
        int? columns;
        Widget host(String version, int count) => Directionality(
          textDirection: TextDirection.ltr,
          child: CustomScrollView(
            controller: controller,
            slivers: [
              DesktopGameCardsSliverFlow(
                layout: layout,
                itemCount: count,
                padding: const EdgeInsets.symmetric(horizontal: 24),
                onColumnsResolved: (n) => columns = n,
                itemBuilder: (context, i) {
                  builds.add(i);
                  return Text('$version:$i');
                },
              ),
            ],
          ),
        );
        await tester.binding.setSurfaceSize(const Size(1200, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(host('a', 400));
        expect(columns, DesktopGameCardsFlow.columnCountForWidth(layout, 1152));
        expect(find.text('a:0'), findsOneWidget);
        final mounted = builds.toSet();
        builds.clear();
        for (final delta in [4.0, 8.0, 12.0]) {
          controller.jumpTo(delta);
          await tester.pump();
        }
        expect(
          builds.intersection(mounted),
          isEmpty,
          reason:
              'offset-only relayout must not call the builder of a mounted card',
        );
        await tester.binding.setSurfaceSize(const Size(600, 700));
        await tester.pump();
        expect(columns, DesktopGameCardsFlow.columnCountForWidth(layout, 552));
        expect(find.text('a:0'), findsOneWidget);
        await tester.pumpWidget(host('b', 400));
        expect(find.text('b:0'), findsOneWidget);
        expect(find.text('a:0'), findsNothing);
        // The narrow grid has one tall tile per row. Compare with the
        // actual cached range instead of assuming a fixed index at 5000 px.
        final initialIndices = builds.toSet();
        builds.clear();
        controller.jumpTo(5000);
        await tester.pump();
        expect(find.text('b:0', skipOffstage: false), findsNothing);
        expect(builds, isNotEmpty);
        expect(builds.intersection(initialIndices), isEmpty);
        await tester.pumpWidget(host('c', 1));
        await tester.pumpAndSettle();
        expect(find.text('c:0'), findsOneWidget);
        expect(controller.offset, 0);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
