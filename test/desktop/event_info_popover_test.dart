import 'package:chessever/desktop/widgets/event_info_popover.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Info is borderless while retaining its full click target and popover',
    (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox.square(
                  dimension: 40,
                  child: EventInfoPopover(
                    headers: {'Event': 'Toolbar verification'},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final info = find.byType(EventInfoPopover);
      expect(
        find.descendant(of: info, matching: find.byType(DecoratedBox)),
        findsNothing,
      );
      final rect = tester.getRect(info);
      expect(rect.size, const Size(40, 40));
      await tester.tapAt(rect.topLeft + const Offset(2, 2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Toolbar verification'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Toolbar verification'), findsNothing);
      Focus.of(
        tester.element(find.byIcon(Icons.info_outline_rounded)),
      ).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Toolbar verification'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('a long card fits a phone screen, scrolls and takes its taps', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 659);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var underneathTaps = 0;
    final headers = <String, String>{
      'Event': 'Freestyle Friday',
      'White': 'Duda, Jan-Krzysztof',
      'Black': 'Terry, Renato',
      for (var i = 0; i < 40; i++) 'Extra$i': 'Value $i',
    };
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => underneathTaps++,
                  ),
                ),
                Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 40, right: 8),
                    child: SizedBox.square(
                      dimension: 40,
                      child: EventInfoPopover(headers: headers),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(EventInfoPopover));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final frame = tester.getRect(find.byType(EventInfoPopoverFrame));
    expect(frame.top, greaterThanOrEqualTo(0));
    expect(frame.bottom, lessThanOrEqualTo(659));
    expect(frame.left, greaterThanOrEqualTo(0));
    expect(frame.right, lessThanOrEqualTo(393));
    final scroll = find.byKey(const ValueKey('event-info-scroll'));
    final position =
        tester
            .state<ScrollableState>(
              find
                  .descendant(of: scroll, matching: find.byType(Scrollable))
                  .first,
            )
            .position;
    expect(position.maxScrollExtent, greaterThan(0));

    // A tap on the card's padding stays on the card.
    await tester.tapAt(frame.topLeft + const Offset(4, 40));
    await tester.pump();
    expect(underneathTaps, 0);
    expect(find.text('Freestyle Friday'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  group('eventInfoDisplayEvent', () {
    test('returns broadcast name when available', () {
      expect(
        eventInfoDisplayEvent({
          'Event': '2026 Titled Tuesday Blitz June 02',
          'BroadcastName': 'Titled Tuesday June 2 2026 - Boards 1-100',
        }),
        'Titled Tuesday June 2 2026 - Boards 1-100',
      );
    });

    test('falls back to event when broadcast name is absent', () {
      expect(
        eventInfoDisplayEvent({'Event': '2026 Titled Tuesday Blitz June 02'}),
        '2026 Titled Tuesday Blitz June 02',
      );
    });

    test('a pairing label gives way to ChessEver tags (Trello #1540)', () {
      expect(
        eventInfoDisplayEvent({
          'Event': 'Тур 2: Иванов, Иван - Петров, Пётр',
          'White': 'Иванов, Иван',
          'Black': 'Петров, Пётр',
          'ChessEverTourName': 'Moscow Open 2026',
        }),
        'Moscow Open 2026',
      );
    });
  });

  group('eventInfoDisplayBroadcastName', () {
    test('returns broadcast name when available', () {
      expect(
        eventInfoDisplayBroadcastName({
          'Event': '2026 Titled Tuesday Blitz June 02',
          'BroadcastName': 'Titled Tuesday June 2 2026 - Boards 1-100',
        }),
        'Titled Tuesday June 2 2026 - Boards 1-100',
      );
    });

    test('returns null when broadcast name is absent', () {
      expect(
        eventInfoDisplayBroadcastName({
          'Event': '2026 Titled Tuesday Blitz June 02',
        }),
        isNull,
      );
    });
  });

  group('eventInfoExtraHeaderEntries', () {
    test('surfaces tags without a curated row, alphabetized', () {
      final extras = eventInfoExtraHeaderEntries({
        'Event': 'FIDE World Championship 2024',
        'White': 'Ding, Liren',
        'WhiteTeam': 'China',
        'PlyCount': '6',
        'EventDate': '2024.11.25',
        'WhiteFideId': '8603677',
      });

      expect(extras.map((e) => e.key).toList(), [
        'EventDate',
        'PlyCount',
        'WhiteFideId',
        'WhiteTeam',
      ]);
      expect(extras.first.value, '2024.11.25');
    });

    test('drops app-internal keys and placeholder values', () {
      final extras = eventInfoExtraHeaderEntries({
        'isLiveGame': 'false',
        'allowMainlineExtension': 'true',
        'gameEndingPlyIndex': '12',
        'ChessEverEngineKind': 'stockfish',
        'SourceTitle': '?',
        'Variation': '',
        'EventType': 'match',
      });

      expect(extras, hasLength(1));
      expect(extras.single.key, 'EventType');
      expect(extras.single.value, 'match');
    });

    test('keeps canonical ChessEver links out of the generic rows', () {
      final extras = eventInfoExtraHeaderEntries({
        'ChessEverEventUrl': 'https://chessever.com/broadcast/example/event',
        'ChessEverGameUrl': 'https://chessever.com/games/example',
        'BroadcastURL': 'https://lichess.org/broadcast/example',
        'GameURL': 'https://lichess.org/example',
        'PlyCount': '6',
      });

      expect(extras.map((entry) => entry.key), ['PlyCount']);
    });
  });

  group('eventInfoTagLabel', () {
    test('splits camel case and uppercases known acronyms', () {
      expect(eventInfoTagLabel('WhiteFideId'), 'White FIDE ID');
      expect(eventInfoTagLabel('EventDate'), 'Event Date');
      expect(eventInfoTagLabel('PlyCount'), 'Ply Count');
      expect(eventInfoTagLabel('UTCTime'), 'UTC Time');
      expect(eventInfoTagLabel('SourceTitle'), 'Source Title');
      expect(eventInfoTagLabel('FEN'), 'FEN');
    });
  });

  group('private ChessEver headers stay hidden', () {
    test('the classification carrier is never shown as a header', () {
      final entries = eventInfoExtraHeaderEntries(const {
        'White': 'Rewitz, Poul',
        'BroadcastName': 'Test Open',
        // What a copied game carries: the classes, addressed by ply. It is
        // machine data, and it must never be rendered as a header row.
        'ChessEverClassification': '1=244 2=247 3=242',
        'ChessEverSourceUrl': 'https://chessever.com/games/abc',
        ChessGame.metadataIsLiveKey: 'true',
      });

      expect(entries, isEmpty);
    });
  });
}
