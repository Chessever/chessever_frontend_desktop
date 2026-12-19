import 'package:chessever/desktop/models/player_stats.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/state/player_stats_provider.dart';
import 'package:chessever/desktop/widgets/desktop_selector_segment.dart';
import 'package:chessever/desktop/widgets/player_stats_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  testWidgets(
    'Overview defaults to all six and makes explicit filters visible',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final requests = <PlayerStatsRequest>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerStatsProvider.overrideWith((ref, request) async {
              requests.add(request);
              return _snapshot(request.timeControlCategory == null);
            }),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: PlayerStatsDashboard(
                sources: [
                  PlayerStatsSource(
                    label: 'ChessEver',
                    accent: Colors.cyan,
                    path: '/six-source.pgn',
                    gameCount: 6,
                    kind: PlayerWorkspaceSource.chessever,
                  ),
                ],
                aliases: ['Elise Moreau'],
                playerFideId: '99999901',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(requests.last.timeControlCategory, isNull);
      expect(requests.last.preferredRatingTimeControl, 'classical');
      expect(find.text('All 6 games'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('player-overview-tempo-classical')),
      );
      await tester.pumpAndSettle();
      expect(requests.last.timeControlCategory, 'classical');
      expect(find.text('2 of 6 games'), findsOneWidget);
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(requests.last.timeControlCategory, isNull);
      expect(find.text('All 6 games'), findsOneWidget);
    },
  );

  testWidgets('source, date range and time control share one segment style', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerStatsProvider.overrideWith(
            (ref, request) async => _snapshot(true),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: PlayerStatsDashboard(
              sources: [
                PlayerStatsSource(
                  label: 'ChessEver',
                  accent: Colors.cyan,
                  path: '/six-source.pgn',
                  gameCount: 6,
                  kind: PlayerWorkspaceSource.chessever,
                ),
              ],
              aliases: ['Elise Moreau'],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final toolbar = find.byKey(const ValueKey('player-overview-filters'));
    expect(
      find.descendant(of: toolbar, matching: find.text('Date range')),
      findsOneWidget,
    );
    // One source, five date windows, All plus four time controls.
    expect(
      find.descendant(
        of: toolbar,
        matching: find.byType(DesktopSelectorSegment),
      ),
      findsNWidgets(11),
    );
    // No full-round pill is left in the toolbar.
    final pills = tester
        .widgetList<Container>(
          find.descendant(of: toolbar, matching: find.byType(Container)),
        )
        .map((container) => container.decoration)
        .whereType<BoxDecoration>()
        .where(
          (decoration) => decoration.borderRadius == BorderRadius.circular(999),
        );
    expect(pills, isEmpty);
    // The abbreviated windows are spelled out on hover and focus.
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is DesktopSelectorSegment &&
            widget.label == '90D' &&
            widget.tooltip == 'Last 90 days',
      ),
      findsOneWidget,
    );
    // A segment's selected state changes colour only, never its size.
    final before = tester.getSize(find.text('1Y'));
    await tester.tap(find.text('1Y'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.text('1Y')), before);
  });
}

PlayerStatsSnapshot _snapshot(bool all) => PlayerStatsSnapshot(
  overall:
      all
          ? const PlayerResultTally(wins: 1, draws: 3, losses: 2)
          : const PlayerResultTally(losses: 2),
  asWhite:
      all
          ? const PlayerResultTally(draws: 3, losses: 2)
          : const PlayerResultTally(losses: 2),
  asBlack: all ? const PlayerResultTally(wins: 1) : PlayerResultTally.empty,
  ratingSeries: const [],
  openings: const [],
  opponents: const [],
  years: const [],
  lengthBuckets: const [],
  timeControls: const [
    PlayerTimeControlStat(category: 'classical', count: 2),
    PlayerTimeControlStat(category: 'rapid', count: 4),
  ],
);
