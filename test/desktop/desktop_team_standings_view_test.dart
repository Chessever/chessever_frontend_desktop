import 'package:chessever/repository/supabase/tour/published_tiebreak.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/phone_event_swipe.dart';
import 'package:chessever/desktop/state/active_team.dart';
import 'package:chessever/desktop/widgets/desktop_team_standings_view.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/standings/team_standing_model.dart';
import 'package:chessever/screens/tour_detail/team_tour/team_tour_screen_provider.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';

void main() {
  TeamStandingModel row(
    String name,
    int rank, {
    int? officialRound,
    num matchPoints = 6,
    List<PlayerStandingModel> players = const [],
  }) => TeamStandingModel(
    teamName: name,
    rank: rank,
    officialRound: officialRound,
    matchPoints: matchPoints,
    gamePoints: 10.5,
    matchesWon: 3,
    matchesDrawn: 0,
    matchesLost: 1,
    boardsPlayed: 0,
    players: players,
  );

  Future<void> pumpTable(WidgetTester tester, List<TeamStandingModel> rows) {
    return tester.pumpWidget(
      ProviderScope(
        overrides: [
          teamStandingsProvider.overrideWith((ref) => AsyncValue.data(rows)),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 900,
              height: 500,
              child: DesktopTeamStandingsTable(),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> pumpPhone(
    WidgetTester tester,
    List<TeamStandingModel> teams, {
    String tabId = 'team-event',
    String query = '',
    List<String>? opened,
  }) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          teamStandingsProvider.overrideWith((ref) => AsyncValue.data(teams)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: PhoneEventSwipe(
              tabs: [
                for (final label in ['Games', 'Standings', 'Players'])
                  PhoneEventTab(
                    label: label,
                    selected: label == 'Standings',
                    open: () => opened?.add(label),
                    preview: (_) => Text('Preview $label'),
                  ),
              ],
              child: PhoneEventBody(
                child: DesktopTeamStandingsSection(
                  tabId: tabId,
                  playersView: const Text('Individual standings'),
                  phoneQuery: query,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('phone shows official ranks, team names, and points at 320 px', (
    tester,
  ) async {
    const club = 'International Chess Club Grandmasters of the East';
    await pumpPhone(tester, [
      row('India', 1, officialRound: 5),
      row(club, 1, officialRound: 5),
      row('Club B', 3, officialRound: 5, matchPoints: 4.5),
    ]);
    expect(find.text('Official standings · after round 5'), findsOneWidget);
    expect(find.byType(FederationFlag), findsOneWidget);
    expect(find.byType(PlayerInitialsAvatar), findsNWidgets(2));
    expect(find.text('1'), findsNWidgets(2));
    expect(find.text('3'), findsOneWidget);
    expect(find.text('6 MP').hitTestable(), findsNWidgets(2));
    expect(find.text('4.5 MP').hitTestable(), findsOneWidget);
    expect(
      find.text('10.5 pts · 3 · 0 · 1', findRichText: true),
      findsNWidgets(3),
    );
    expect(
      tester.getRect(find.text(club)).right,
      lessThan(tester.getRect(find.text('6 MP').last).left),
    );
    expect(
      tester.getRect(find.text('6 MP').last).right,
      lessThanOrEqualTo(320),
    );
    expect(find.byType(EditableText), findsNothing);
    await tester.tap(find.text('Players'));
    await tester.pumpAndSettle();
    expect(find.text('Individual standings'), findsOneWidget);
    await tester.tap(find.text('Teams'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(club));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    final scope = ProviderScope.containerOf(tester.element(find.text(club)));
    expect(
      scope.read(teamScoreCardByTabIdProvider).values.single.teamName,
      club,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone search matches teams and members without reranking', (
    tester,
  ) async {
    final teams = [
      row('India', 1),
      row(
        'Bakı Club',
        12,
        players: [
          const PlayerStandingModel(
            countryCode: 'AZE',
            name: 'Məmmədyarov, Şəhriyar',
            score: 2700,
            scoreChange: 0,
            matchScore: '3/5',
          ),
        ],
      ),
    ];
    for (final query in ['club baki', 'şəhriyar']) {
      await pumpPhone(tester, teams, query: query);
      expect(find.text('Bakı Club'), findsOneWidget);
      expect(find.text('India'), findsNothing);
      expect(find.text('12'), findsOneWidget);
    }
    await pumpPhone(tester, teams, query: 'unknown');
    expect(find.text('No matching teams.'), findsOneWidget);
  });

  testWidgets('phone team rows yield horizontal drags to the event pager', (
    tester,
  ) async {
    final opened = <String>[];
    await pumpPhone(tester, [
      for (int n = 1; n <= 32; n++) row('Team $n', n),
    ], opened: opened);
    await tester.drag(find.text('Team 2'), const Offset(-130, 0));
    await tester.pumpAndSettle();
    expect(opened, ['Players']);
    await tester.drag(find.text('Team 2'), const Offset(130, 0));
    await tester.pumpAndSettle();
    expect(opened, ['Players', 'Games']);
    await tester.drag(find.text('Team 6'), const Offset(0, -270));
    await tester.pumpAndSettle();
    expect(find.text('Team 1').hitTestable(), findsNothing);
    expect(opened, ['Players', 'Games']);
  });

  testWidgets('phone team search starts at the top and restores the list', (
    tester,
  ) async {
    final teams = [for (int n = 1; n <= 32; n++) row('Team $n', n)];
    await pumpPhone(tester, teams);
    await tester.drag(find.text('Team 6'), const Offset(0, -270));
    await tester.pumpAndSettle();
    final y = tester.getTopLeft(find.text('Team 6')).dy;
    expect(find.text('Team 1').hitTestable(), findsNothing);
    await pumpPhone(tester, teams, query: 'tea');
    expect(find.text('Team 1').hitTestable(), findsOneWidget);
    await pumpPhone(tester, teams);
    expect(tester.getTopLeft(find.text('Team 6')).dy, closeTo(y, 1));
    await pumpPhone(tester, teams, tabId: 'other-event');
    expect(find.text('Team 1').hitTestable(), findsOneWidget);
  });

  testWidgets(
    'published team columns align and scroll without fabricated values',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(600, 500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const values = [
        PublishedTiebreak(
          points: 42.75,
          description: 'Sonneborn-Berger',
          extendedCode: 'TB1',
        ),
        PublishedTiebreak(
          points: 0,
          description: 'Direct encounter',
          extendedCode: 'TB2',
        ),
      ];
      await pumpTable(tester, [
        const TeamStandingModel(
          teamName: 'Published team',
          rank: 1,
          officialRound: 4,
          matchPoints: 6,
          gamePoints: 10.5,
          matchesWon: 3,
          matchesDrawn: 0,
          matchesLost: 1,
          boardsPlayed: 0,
          players: [],
          tiebreaks: values,
        ),
        row('Unpublished values', 2, officialRound: 4),
      ]);
      await tester.pumpAndSettle();
      final scroll = find.byWidgetPredicate(
        (w) =>
            w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      );
      await tester.drag(scroll, const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('TB1'), findsOneWidget);
      expect(find.text('42.75'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(
        tester.getCenter(find.text('TB1')).dx,
        closeTo(tester.getCenter(find.text('42.75')).dx, 0.1),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('drops published MP and GP columns that repeat the table', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    TeamStandingModel published(String name, int rank, num bh) =>
        TeamStandingModel(
          teamName: name,
          rank: rank,
          officialRound: 4,
          matchPoints: 6,
          gamePoints: 10.5,
          matchesWon: 3,
          matchesDrawn: 0,
          matchesLost: 1,
          boardsPlayed: 0,
          players: const [],
          tiebreaks: [
            const PublishedTiebreak(
              points: 6,
              description:
                  'Matchpoints (2 for wins, 1 for Draws, 0 for Losses)',
              extendedCode: 'TB1',
            ),
            const PublishedTiebreak(
              points: 10.5,
              description: 'points (game-points)',
              extendedCode: 'TB2',
            ),
            PublishedTiebreak(
              points: bh,
              description: 'Buchholz Tie-Breaks (variable with parameter)',
              extendedCode: 'TB3',
            ),
          ],
        );
    await pumpTable(tester, [
      published('India', 1, 31.5),
      published('Norway', 2, 29),
    ]);
    await tester.pumpAndSettle();

    expect(find.text('TB1'), findsNothing);
    expect(find.text('TB2'), findsNothing);
    expect(find.text('TB3'), findsOneWidget);
    expect(find.text('31.5'), findsOneWidget);
    expect(find.text('29'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('official table names its round and keeps stored shared ranks', (
    tester,
  ) async {
    await pumpTable(tester, [
      row('India', 1, officialRound: 4),
      row('Norway', 1, officialRound: 4),
      row('Brazil', 3, officialRound: 4),
    ]);
    await tester.pumpAndSettle();

    expect(find.text('Official standings · after round 4'), findsOneWidget);
    expect(find.text('Played'), findsOneWidget);
    // Two teams share first place; the third row is 3, not its list position.
    expect(find.text('1'), findsNWidgets(2));
    expect(find.text('2'), findsNothing);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('4'), findsNWidgets(3));
    expect(find.text('3 · 0 · 1'), findsNWidgets(3));
  });

  testWidgets('computed table carries no official line', (tester) async {
    await pumpTable(tester, [row('India', 1), row('Norway', 2)]);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('team-standings-official-line')), findsNothing);
    expect(find.text('India'), findsOneWidget);
    expect(find.text('Norway'), findsOneWidget);
  });
}
