import 'package:chessever/desktop/events/event_before_start.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../support/world_rapid_blitz_2026.dart';

const _eventId = 'fide_world_rapid_blitz_championships_2026';

class _Stars extends FavoriteEventsNotifier {
  _Stars(this.starred);

  final bool starred;

  @override
  Future<List<FavoriteEvent>> build() async => [
    if (starred)
      FavoriteEvent(
        id: 'star',
        userId: 'user',
        eventId: _eventId,
        eventName: kWorldRapidBlitzName,
        metadata: const {},
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
  ];
}

Future<void> _pump(
  WidgetTester tester, {
  Duration left = const Duration(days: 4, hours: 7, minutes: 30, seconds: 30),
  String selected = 'rapid-open-1-30',
  bool starred = false,
  bool compact = false,
  bool light = false,
  bool strip = false,
}) async {
  tester.view.physicalSize =
      (compact ? const Size(390, 844) : const Size(1280, 800)) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final shift = DateTime.now()
      .toUtc()
      .add(left)
      .difference(DateTime.utc(2026, 12, 26, 11, 5));
  final event =
      resolveEventBeforeStart(
        tours: worldRapidBlitzCategories(shift: shift),
        selectedTourId: selected,
        now: DateTime.now(),
      )!;
  final broadcast = GroupBroadcast(
    id: _eventId,
    createdAt: DateTime(2026),
    name: kWorldRapidBlitzName,
    search: const [],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        eventPlannedRoundsProvider.overrideWith(
          (ref, ids) async => worldRapidBlitzRounds(shift: shift),
        ),
        favoriteEventsProvider.overrideWith(() => _Stars(starred)),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
        home: CompactWebLayout(
          enabled: compact,
          child: Builder(
            builder:
                (context) => Scaffold(
                  backgroundColor: context.chessColors.background,
                  body:
                      strip
                          ? Padding(
                            padding: const EdgeInsets.all(24),
                            child: EventStartStrip(
                              event: event,
                              broadcast: broadcast,
                            ),
                          )
                          : EventBeforeStartView(
                            event: event,
                            broadcast: broadcast,
                          ),
                ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  expect(tester.takeException(), isNull);
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 2));
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('counts down and lists the days of play', (tester) async {
    await _pump(tester);
    expect(find.text('Round 1 starts'), findsOneWidget);
    expect(find.bySemanticsLabel('Starts in 4d 07h 30m'), findsOneWidget);
    expect(find.text('Star event'), findsOneWidget);
    expect(find.text('Rapid'), findsNWidgets(3));
    expect(find.text('Blitz'), findsNWidgets(2));
    expect(find.text('Rounds 14–19, finals'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('switches group and opens a day', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Women'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Rounds 1–4'), findsOneWidget);
    expect(find.text('Round 4'), findsNothing);
    await tester.tap(find.text('Rounds 1–4'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Round 4'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('starts on the group of the selected category', (tester) async {
    await _pump(tester, selected: 'rapid-women');
    expect(find.text('Rounds 1–4'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('fits a phone-size browser', (tester) async {
    await _pump(tester, compact: true);
    expect(find.text('Rounds 1–5'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('shows the star it already has', (tester) async {
    await _pump(tester, starred: true, light: true);
    expect(find.text('Starred'), findsOneWidget);
    expect(find.text('Star event'), findsNothing);
    await _unmount(tester);
  });

  testWidgets('waits once play was due', (tester) async {
    await _pump(tester, left: const Duration(minutes: -5));
    expect(find.text('Starting now'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('the strip stands alone on About', (tester) async {
    await _pump(tester, strip: true, left: const Duration(hours: 3));
    expect(find.text('Schedule'), findsNothing);
    expect(find.text('Round 1 starts'), findsOneWidget);
    await _unmount(tester);
  });

  test('the countdown reads in its two or three largest units', () {
    String read(Duration left) =>
        eventCountdownParts(left).map((part) => '${part.$1}${part.$2}').join();
    expect(read(const Duration(days: 4, hours: 7, minutes: 5)), '4d07h05m');
    expect(read(const Duration(hours: 1, seconds: 9)), '1h00m09s');
    expect(read(const Duration(seconds: 42)), '0m42s');
    expect(read(Duration.zero), isEmpty);
  });
}
