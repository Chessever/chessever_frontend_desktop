import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/event_directory_card.dart';
import 'package:chessever/desktop/widgets/live_indicator.dart';
import 'package:chessever/widgets/raster_country_flag.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

void main() {
  final now = DateTime.utc(2026, 12, 14, 18);
  test('only a fresh Current timeline can nominate an opening tour', () {
    final card = <String, dynamic>{
      'slug': 'winter-open',
      'title': 'Winter Open',
      'state': 'live',
      'groupIds': ['group'],
      'openingTourId': 'open',
    };
    EventCardData parse({
      EventPeriod period = EventPeriod.current,
      String view = 'timeline',
      Map<String, dynamic> overrides = const {},
    }) =>
        EventDirectoryPage.forPeriod(
          {
            'view': view,
            'renderedAt': now.millisecondsSinceEpoch,
            'groups': [
              {
                'title': 'Live now',
                'cards': [
                  {...card, ...overrides},
                ],
              },
            ],
          },
          period,
          now: now,
        ).groups.values.single.single;

    final original = parse();
    expect(original.openingGroupSize, 1);
    expect(parse(overrides: {'openingGroupSize': 2}).openingGroupSize, 2);
    expect(original.openingTourAt(now), 'open');
    expect(original.openingTourAt(now.add(const Duration(minutes: 1))), 'open');
    expect(
      original.openingTourAt(now.add(const Duration(milliseconds: 60001))),
      isNull,
    );
    expect(
      original.openingTourAt(now.subtract(const Duration(milliseconds: 1))),
      isNull,
    );
    for (final other in [
      EventCardData(card),
      parse(period: EventPeriod.past),
      parse(period: EventPeriod.upcoming),
      parse(view: 'legacy'),
      parse(overrides: {'slug': 'tour~winter-open~open'}),
      parse(
        overrides: {
          'groupIds': ['group', null],
        },
      ),
      parse(overrides: {'openingTourId': '../open'}),
      parse(overrides: {'openingTourId': ''}),
      for (final malformed in [null, -1, 0, 1.2, '2'])
        parse(overrides: {'openingGroupSize': malformed}),
    ]) {
      expect(other.openingTourAt(now), isNull);
    }
  });

  String clock(int minutes) => now
      .add(Duration(minutes: minutes))
      .toLocal()
      .toIso8601String()
      .substring(11, 16);
  Future<void> showCard(
    WidgetTester tester,
    Map<String, Object?> fields, {
    double width = 390,
    double scaling = 1,
    VoidCallback? open,
    bool? live,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        builder:
            (context, _) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scaling)),
              child: FTheme(
                data: FThemes.zinc.dark,
                child: FocusScope(
                  autofocus: true,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: EventDirectoryCard(
                        card: EventCardData({
                          'title': 'Winter Open',
                          'slug': 'winter-open',
                          'state': 'current',
                          ...fields,
                        }),
                        live: live,
                        compact: width < 700,
                        now: now,
                        onOpen: open ?? () {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
      ),
    );
  }

  for (final entry
      in {'Kuwait City, KUW': 'KW', 'Monte-Carlo, MNC': 'MC'}.entries) {
    testWidgets('shows the flag for ${entry.key}', (tester) async {
      await showCard(tester, {'location': entry.key});
      final flag = tester.widget<RasterCountryFlag>(
        find.byType(RasterCountryFlag),
      );
      expect(flag.countryCode, entry.value);
    });
  }

  testWidgets('live beats a future start and opens with one tap', (
    tester,
  ) async {
    var opened = 0;
    await showCard(tester, {
      'state': 'live',
      'start': '2026-12-14T00:00:00Z',
      'end': '2026-12-18',
      'location': 'Oslo, Norway',
      'round': 'Round 3',
      'nextRoundAt': '2026-12-15T10:00:00Z',
    }, open: () => opened++);
    expect(find.text('Dec 14–18, 2026 · Oslo, Norway'), findsOneWidget);
    expect(find.text('Live · Round 3'), findsOneWidget);
    expect(find.byType(LiveIndicator), findsOneWidget);
    expect(find.byType(RasterCountryFlag), findsOneWidget);
    await tester.tap(find.text('Winter Open'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(opened, 1);
  });

  // Speed Chess Championship: the server's ledger had it as `current`
  // between two games; the shared Live rule (a live group id) says Live.
  testWidgets('the shared Live rule overrides a stale server state', (
    tester,
  ) async {
    await showCard(tester, {
      'title': 'Speed Chess Championship XI (2026–27)',
      'groupIds': ['gb_fqCjSUpE'],
      'round': 'Quarterfinals',
      'nextRoundAt': '2026-12-14T20:35:00Z',
    }, live: true);
    expect(find.byType(LiveIndicator), findsOneWidget);
    expect(find.text('Live · Quarterfinals'), findsOneWidget);
    expect(find.textContaining(' in '), findsNothing);
  });

  testWidgets('uses the shared clock, without guessing a live round', (
    tester,
  ) async {
    await showCard(tester, {
      'nextRoundAt': '2026-12-14T20:35:00Z',
      'round': 'Final',
    });
    expect(find.text('Final · ${clock(155)} · in 2h 35m'), findsOneWidget);
    await showCard(tester, {
      'state': 'upcoming',
      'location': 'https://www.chess.com/events/weekly/04',
      'startsAt': '2026-12-14T18:25:00Z',
    });
    expect(find.text('Starts ${clock(25)} · in 25m'), findsOneWidget);
    expect(find.text('Chess.com'), findsOneWidget);
    expect(find.byType(RasterCountryFlag), findsNothing);
    for (final state in ['current', 'past']) {
      await showCard(tester, {
        'state': state,
        'nextRoundAt': '2026-12-14T17:30:00Z',
      });
      expect(find.byType(LiveIndicator), findsNothing);
      expect(find.textContaining('in '), findsNothing);
    }
  });

  testWidgets('narrow large text and missing artwork keep a usable row', (
    tester,
  ) async {
    await showCard(
      tester,
      {
        'title': '2026 Winter Open International Championship Finals',
        'image': 'http://example.com/unavailable.png',
        'location': 'Online',
        'start': '2026-12-31',
        'end': '2027-01-01',
        'nextRoundAt': '2026-12-14T18:00:35Z',
      },
      width: 320,
      scaling: 2,
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(Image), findsNothing);
    expect(find.text('WO'), findsOneWidget);
    expect(find.text('Dec 31, 2026–Jan 1, 2027 · Online'), findsOneWidget);
    expect(find.text('Next round · ${clock(0)} · in <1m'), findsOneWidget);
  });

  testWidgets('wide card is keyboard accessible and dates stay on one day', (
    tester,
  ) async {
    var opened = 0;
    await showCard(
      tester,
      {
        'state': 'past',
        'start': '2026-01-11T09:00:00Z',
        'end': '2026-01-11T22:00:00Z',
      },
      width: 1024,
      open: () => opened++,
    );
    expect(find.text('Jan 11, 2026'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(opened, 1);
  });
}
