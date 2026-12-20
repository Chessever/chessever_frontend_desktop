import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/events/event_copy_action.dart';

void main() {
  testWidgets(
    'copy handles a denied request, retries the same URL and resets in place',
    (tester) async {
      final link = Uri.parse(
        'https://chessever.com/events/league/games?round=round-1',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      final values = <String>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          values.add(call.arguments['text'] as String);
          if (values.length == 1) throw PlatformException(code: 'denied');
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(),
            child: Align(
              alignment: Alignment.topRight,
              child: EventCopyAction(link: link),
            ),
          ),
        ),
      );
      final action = find.bySemanticsLabel('Copy event link');
      final rect = tester.getRect(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.text('Couldn’t copy link. Try again.'), findsOneWidget);
      final retry = find.bySemanticsLabel('Try copying again');
      expect(tester.getRect(retry), rect);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.text('Event link copied'), findsOneWidget);
      expect(values, [link.toString(), link.toString()]);
      expect(tester.getRect(action), rect);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Event link copied'), findsNothing);
      expect(tester.getRect(action), rect);
    },
  );
}
