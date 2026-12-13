import 'package:chessever/desktop/panes/settings_pane.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  testWidgets(
    'Important links fits four rows and scrolls to the footer links',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: WidgetsApp(
            color: const Color(0xFF141416),
            builder:
                (_, _) => const SingleChildScrollView(
                  child: SettingsImportantLinks(),
                ),
          ),
        ),
      );
      final list = find.byType(ListView);
      final scrollbar = tester.widget<RawScrollbar>(find.byType(RawScrollbar));
      final controller = scrollbar.controller!;
      expect(scrollbar.thumbVisibility, isTrue);
      expect(
        tester.getSize(list).height,
        4 * tester.widget<ListView>(list).itemExtent!,
      );
      for (final label in [
        'Followchess alternative',
        'ChessEver on every platform',
        'ChessBase alternative',
        'About',
      ]) {
        expect(find.text(label).hitTestable(), findsOneWidget);
      }
      expect(find.text('FAQ').hitTestable(), findsNothing);

      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(mouse.hover(tester.getCenter(list)));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 180)));
      await tester.pumpAndSettle();
      expect(controller.offset, greaterThan(0));
      expect(find.text('Privacy policy').hitTestable(), findsOneWidget);

      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      for (final label in ['Linux', 'Chrome', 'ChatGPT', 'ChessEver website']) {
        expect(find.text(label).hitTestable(), findsOneWidget);
      }
    },
  );
}
