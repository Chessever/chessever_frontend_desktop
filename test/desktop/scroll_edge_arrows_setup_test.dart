import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/widgets/play_setup_layout.dart';

Widget _cards(int count, {double height = 100}) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  mainAxisSize: MainAxisSize.min,
  children: [
    for (var i = 0; i < count; i++)
      SizedBox(height: height, child: Text('card $i')),
  ],
);

/// The right setup column: a loose scroll above a docked bar.
Widget _rightColumn(Widget cards) => MaterialApp(
  home: Center(
    child: SizedBox(
      width: 400,
      height: 500,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: PlaySetupColumnScroll(child: cards)),
          const SizedBox(key: ValueKey('bar'), height: 60),
        ],
      ),
    ),
  ),
);

Finder get _down => find.byIcon(Icons.keyboard_arrow_down_rounded);
Finder get _up => find.byIcon(Icons.keyboard_arrow_up_rounded);

ScrollPosition _position(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).first).position;

void main() {
  testWidgets('a short setup column keeps the bar under its last card', (
    tester,
  ) async {
    await tester.pumpWidget(_rightColumn(_cards(2)));
    await tester.pump();
    expect(tester.getSize(find.byType(PlaySetupColumnScroll)).height, 200);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('bar'))).dy -
          tester.getTopLeft(find.byType(PlaySetupColumnScroll)).dy,
      200,
    );
    expect(find.byType(RawScrollbar), findsNothing);
    expect(_down, findsNothing);
    expect(_up, findsNothing);
  });

  testWidgets('a tall setup column scrolls by its arrow, not a scrollbar', (
    tester,
  ) async {
    await tester.pumpWidget(_rightColumn(_cards(8)));
    await tester.pump();
    expect(tester.getSize(find.byType(PlaySetupColumnScroll)).height, 440);
    expect(find.byType(RawScrollbar), findsNothing);
    expect(_up, findsNothing);
    expect(_down, findsOneWidget);

    await tester.tap(_down);
    await tester.pumpAndSettle();
    expect(_position(tester).pixels, closeTo(440 * 0.8, 0.5));
    expect(_up, findsOneWidget);
  });
}
