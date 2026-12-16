import 'package:chessever/desktop/widgets/notation_opening_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

Widget _harness(double width) => ProviderScope(
  child: MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        key: const ValueKey('footer'),
        width: width,
        child: boardToolbarForTesting(
          canGoBack: true,
          canGoForward: true,
          onFirst: () {},
          onPrevious: () {},
          onNext: () {},
          onLast: () {},
          onPlayPause: () {},
          onPreviousGame: () {},
          onNextGame: () {},
          leadingActions: const SizedBox.square(
            dimension: 40,
            child: Icon(Icons.favorite_border_rounded),
          ),
          secondaryActions: const [
            SizedBox.square(
              dimension: 40,
              child: Icon(Icons.flip_camera_android_rounded),
            ),
            SizedBox(
              width: 58,
              height: 36,
              child: Icon(Icons.view_in_ar_outlined),
            ),
            SizedBox.square(dimension: 40, child: Icon(Icons.share_rounded)),
          ],
          trailingActions: const [
            SizedBox.square(dimension: 40, child: Icon(Icons.bookmark_outline)),
            SizedBox.square(
              dimension: 40,
              child: Icon(Icons.sports_esports_outlined),
            ),
            SizedBox.square(
              dimension: 40,
              child: Icon(Icons.info_outline_rounded),
            ),
          ],
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'footer pins Explorer and Like to replay and keeps both game arrows visible',
    (tester) async {
      for (final width in [700.0, 480.0, 400.0, 320.0, 240.0, 220.0, 700.0]) {
        await tester.pumpWidget(_harness(width));
        final controls = [
          Icons.favorite_border_rounded,
          Icons.menu_book_outlined,
          Icons.first_page_rounded,
          Icons.chevron_left_rounded,
          Icons.play_arrow_rounded,
          Icons.chevron_right_rounded,
          Icons.last_page_rounded,
        ];
        final utilities = [
          Icons.flip_camera_android_rounded,
          Icons.view_in_ar_outlined,
          Icons.share_rounded,
          Icons.bookmark_outline,
          Icons.sports_esports_outlined,
          Icons.info_outline_rounded,
          Icons.keyboard_double_arrow_left_rounded,
          Icons.keyboard_double_arrow_right_rounded,
        ];
        expect(find.byKey(const ValueKey('board-report')), findsNothing);
        final footer = tester.getRect(find.byKey(const ValueKey('footer')));
        final firstRow = tester.getCenter(find.byIcon(controls.first)).dy;
        final secondRow = tester.getCenter(find.byIcon(utilities.first)).dy;
        expect(secondRow, greaterThan(firstRow));
        for (final row in [controls, utilities]) {
          double previous = 0;
          for (final icon in row) {
            final button = find.byIcon(icon);
            expect(button.hitTestable(), findsOneWidget);
            final center = tester.getCenter(button);
            expect(footer.contains(center), isTrue);
            expect(center.dx, greaterThan(previous));
            expect(
              center.dy,
              closeTo(row == controls ? firstRow : secondRow, .01),
            );
            previous = center.dx;
          }
        }
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
