import 'package:chessever/desktop/widgets/desktop_for_you_strip_layout.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget feed(
    List<int> builds, {
    int count = 5,
    int? priority,
    String label = 'game',
  }) {
    final scrolling = ValueNotifier(true);
    addTearDown(scrolling.dispose);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: DesktopForYouGamesPreview(
        layout: DesktopCardLayout.grid,
        itemCount: count,
        priorityIndex: priority,
        deferBuildWhile: scrolling,
        placeholderBuilder: (_, i) => Text('pending $i'),
        itemBuilder: (_, i) {
          builds.add(i);
          return Text('$label $i');
        },
      ),
    );
  }

  testWidgets('a completed preview skips the redundant batch but can widen', (
    tester,
  ) async {
    final builds = <int>[];
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(762, 292));
    await tester.pumpWidget(feed(builds));
    expect(builds, [0, 1, 2]);
    builds.clear();
    await tester.pump();
    expect(
      builds,
      isEmpty,
      reason: 'All three visible slots are already filled',
    );

    await tester.binding.setSurfaceSize(const Size(1200, 292));
    await tester.pump();
    expect(find.text('game 4'), findsOneWidget);
    expect(find.textContaining('pending'), findsNothing);

    await tester.pumpWidget(feed(builds, label: 'updated'));
    expect(find.text('updated 0'), findsOneWidget);
    expect(find.text('updated 4'), findsOneWidget);
  });

  testWidgets(
    'wider rows still replace placeholders and keep the selected card',
    (tester) async {
      final builds = <int>[];
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(1200, 292));
      await tester.pumpWidget(feed(builds, priority: 4));
      expect(builds, [0, 1, 2, 4]);
      expect(find.text('pending 3'), findsOneWidget);
      final selected = tester.element(find.text('game 4'));
      await tester.pump();
      expect(find.text('game 3'), findsOneWidget);
      expect(tester.element(find.text('game 4')), same(selected));
      expect(find.textContaining('pending'), findsNothing);
    },
  );

  testWidgets(
    'a second batch can finish the visible strip before the data ends',
    (tester) async {
      final builds = <int>[];
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(1200, 292));
      await tester.pumpWidget(feed(builds, count: 8));
      expect(find.text('pending 4'), findsOneWidget);
      await tester.pump();
      expect(find.text('game 4'), findsOneWidget);
      builds.clear();
      await tester.pump();
      expect(builds, isEmpty);
      await tester.binding.setSurfaceSize(const Size(1900, 292));
      await tester.pump();
      expect(find.text('game 7'), findsOneWidget);
    },
  );

  testWidgets('a full event advances the batch without redoing a narrow row', (
    tester,
  ) async {
    final builds = <int>[];
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(762, 292));
    await tester.pumpWidget(feed(builds, count: 12));
    builds.clear();
    await tester.pump();
    expect(builds, isEmpty);

    // The first two callbacks unlocked indices 3–5 and 6–8. A resize
    // before the third must still defer the last three.
    await tester.binding.setSurfaceSize(const Size(2800, 292));
    await tester.pump();
    expect(find.text('game 8'), findsOneWidget);
    expect(find.text('pending 9'), findsOneWidget);
    await tester.pump();
    expect(find.text('game 11'), findsOneWidget);
    expect(find.textContaining('pending'), findsNothing);
  });
}
