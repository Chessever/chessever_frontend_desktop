import 'dart:ui' show PointerDeviceKind;

import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/live_cards_scroll_pause.dart';
import 'package:chessever/desktop/widgets/motion_card.dart';
import 'package:chessever/desktop/widgets/scroll_settled_entrance.dart';
import 'package:chessever/screens/chessboard/provider/current_eval_provider.dart'
    show gameCardEvalScrollGate, rerunWhenGameCardEvalScrollGateOpens;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

bool _motionCardShadowed(WidgetTester tester, Key key) {
  final boxes = tester.widgetList<DecoratedBox>(
    find.descendant(of: find.byKey(key), matching: find.byType(DecoratedBox)),
  );
  return boxes.any((box) {
    final decoration = box.decoration;
    return decoration is BoxDecoration &&
        (decoration.boxShadow?.isNotEmpty ?? false);
  });
}

void main() {
  tearDown(debugResetScrollHoverSuppression);

  group('scroll hover suppression', () {
    testWidgets('a card sliding under a resting cursor stays quiet, then '
        'lights up on the next pointer move', (tester) async {
      final cardKey = UniqueKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: MotionCard(
              key: cardKey,
              child: const SizedBox(width: 120, height: 80),
            ),
          ),
        ),
      );

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer(location: const Offset(1, 1));
      await tester.pump();

      // Content arrives under the cursor right after a wheel event.
      debugRecordScrollInputForHover();
      expect(scrollHoverSuppressed, isTrue);
      await gesture.moveTo(tester.getCenter(find.byKey(cardKey)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(_motionCardShadowed(tester, cardKey), isFalse);

      // Scrolling settled; the user nudges the mouse.
      debugResetScrollHoverSuppression();
      await gesture.moveBy(const Offset(2, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(_motionCardShadowed(tester, cardKey), isTrue);
    });

    testWidgets('hover still works normally with no recent scroll', (
      tester,
    ) async {
      final cardKey = UniqueKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: MotionCard(
              key: cardKey,
              child: const SizedBox(width: 120, height: 80),
            ),
          ),
        ),
      );
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer(location: const Offset(1, 1));
      await gesture.moveTo(tester.getCenter(find.byKey(cardKey)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(_motionCardShadowed(tester, cardKey), isTrue);
    });
  });

  test('eval scroll gate stays closed until every scrolling surface idles', () {
    final a = Object();
    final b = Object();
    holdGameCardEvalScrollGate(a);
    holdGameCardEvalScrollGate(b);
    expect(gameCardEvalScrollGate, isTrue);
    releaseGameCardEvalScrollGate(a);
    expect(gameCardEvalScrollGate, isTrue);
    releaseGameCardEvalScrollGate(b);
    expect(gameCardEvalScrollGate, isFalse);
    // Releasing an owner that holds nothing is harmless.
    releaseGameCardEvalScrollGate(a);
    expect(gameCardEvalScrollGate, isFalse);
    expect(debugGameCardEvalGateHolderCount, 0);
  });

  test('a read the gate turned away re-runs once the gate reopens', () async {
    var runs = 0;
    final provider = FutureProvider<int>((ref) async {
      runs++;
      if (gameCardEvalScrollGate) {
        rerunWhenGameCardEvalScrollGateOpens(ref);
      }
      return runs;
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final owner = Object();
    addTearDown(() => releaseGameCardEvalScrollGate(owner));

    holdGameCardEvalScrollGate(owner);
    final sub = container.listen(provider, (_, __) {});
    addTearDown(sub.close);
    expect(await container.read(provider.future), 1);
    await Future<void>.delayed(Duration.zero);
    expect(runs, 1, reason: 'no re-run while the list still scrolls');

    releaseGameCardEvalScrollGate(owner);
    await Future<void>.delayed(Duration.zero);
    expect(await container.read(provider.future), 2);

    // Further gate changes do not keep re-running a settled read.
    holdGameCardEvalScrollGate(owner);
    releaseGameCardEvalScrollGate(owner);
    await Future<void>.delayed(Duration.zero);
    expect(runs, 2);
  });

  group('DesktopGameCardsSliverFlow', () {
    for (final layout in DesktopCardLayout.values) {
      testWidgets('$layout builds only the cards near the viewport and keeps '
          'the embedded flow cell size', (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final built = <int>{};
        Widget cell(int i) => ColoredBox(
          key: ValueKey<String>('cell-$i'),
          color: const Color(0xFF000000),
        );

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: CustomScrollView(
              slivers: [
                DesktopGameCardsSliverFlow(
                  layout: layout,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  itemCount: 2000,
                  itemBuilder: (context, i) {
                    built.add(i);
                    return cell(i);
                  },
                ),
              ],
            ),
          ),
        );
        expect(built.length, lessThan(400));
        final lazySize = tester.getSize(find.byKey(const ValueKey('cell-0')));

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: SingleChildScrollView(
              child: DesktopGameCardsFlow(
                layout: layout,
                embedded: true,
                padding: const EdgeInsets.symmetric(horizontal: 24),
                itemCount: 4,
                itemBuilder: (context, i) => cell(i),
              ),
            ),
          ),
        );
        final eagerSize = tester.getSize(find.byKey(const ValueKey('cell-0')));
        expect(lazySize.width, moreOrLessEquals(eagerSize.width));
        expect(lazySize.height, moreOrLessEquals(eagerSize.height));
      });
    }
  });

  group('ScrollSettledEntrance', () {
    Widget item(int i) => SizedBox(
      height: 100,
      child: ScrollSettledEntrance(
        entrance:
            (child) => KeyedSubtree(
              key: ValueKey<String>('entrance-$i'),
              child: child,
            ),
        child: SizedBox(key: ValueKey<String>('item-$i')),
      ),
    );

    Widget harness(ScrollController controller, int count) => Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        height: 300,
        child: ListView.builder(
          controller: controller,
          cacheExtent: 0,
          itemCount: count,
          itemBuilder: (context, i) => item(i),
        ),
      ),
    );

    testWidgets('plays on the opening screen and is skipped for items a jump '
        'reveals', (tester) async {
      final controller = DesktopScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(harness(controller, 100));
      expect(find.byKey(const ValueKey('entrance-0')), findsOneWidget);

      controller.jumpTo(5000);
      await tester.pump();
      expect(find.byKey(const ValueKey('item-50')), findsOneWidget);
      expect(find.byKey(const ValueKey('entrance-50')), findsNothing);
    });

    testWidgets('still plays for items added while the list rests scrolled '
        'down (a group expanded, new data)', (tester) async {
      final controller = DesktopScrollController();
      addTearDown(controller.dispose);
      Widget byIds(List<int> ids) => Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          height: 300,
          child: ListView.builder(
            controller: controller,
            cacheExtent: 0,
            itemCount: ids.length,
            itemBuilder:
                (context, i) => KeyedSubtree(
                  key: ValueKey<int>(ids[i]),
                  child: item(ids[i]),
                ),
          ),
        ),
      );
      final ids = List<int>.generate(60, (i) => i);
      await tester.pumpWidget(byIds(ids));
      controller.jumpTo(1000);
      await tester.pump();
      expect(find.byKey(const ValueKey('entrance-11')), findsNothing);

      // The list settles at 1000; a group under row 10 then expands in place.
      debugResetScrollHoverSuppression();
      await tester.pumpWidget(
        byIds([...ids.take(11), 100, 101, ...ids.skip(11)]),
      );
      expect(controller.position.pixels, 1000);
      expect(find.byKey(const ValueKey('entrance-100')), findsOneWidget);
    });
  });
}
