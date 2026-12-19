import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, Widget child) =>
    tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));

void main() {
  testWidgets('scheduled rounds without boards say the pairings are not out', (
    tester,
  ) async {
    await _pump(
      tester,
      const TournamentGamesEmptyState(liveOnly: false, roundsScheduled: true),
    );
    expect(find.text('Pairings not published yet'), findsOneWidget);
    expect(
      find.text(
        'Games will appear here once the organizer publishes the pairings.',
      ),
      findsOneWidget,
    );
    expect(find.text('No rounds yet'), findsNothing);
  });

  testWidgets('an event with no rounds keeps the original copy', (
    tester,
  ) async {
    await _pump(tester, const TournamentGamesEmptyState(liveOnly: false));
    expect(find.text('No rounds yet'), findsOneWidget);
    expect(
      find.text("Tournament rounds will appear here once they're scheduled."),
      findsOneWidget,
    );
  });

  testWidgets('the Live filter keeps its own copy', (tester) async {
    await _pump(
      tester,
      const TournamentGamesEmptyState(liveOnly: true, roundsScheduled: true),
    );
    expect(find.text('No live games right now'), findsOneWidget);
  });

  testWidgets('a search takes precedence over live status and can be reset', (
    tester,
  ) async {
    var cleared = false;
    await _pump(
      tester,
      TournamentGamesEmptyState(
        query: 'Yangx',
        liveOnly: true,
        roundsScheduled: true,
        onClearSearch: () => cleared = true,
      ),
    );
    expect(
      find.text('Check the spelling or try part of a name.'),
      findsOneWidget,
    );
    expect(find.text('No live games match "Yangx"'), findsOneWidget);
    expect(find.text('No live games right now'), findsNothing);
    await tester.tap(find.text('Clear search'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(cleared, isTrue);
  });

  testWidgets('live-only recovery resets the filter', (tester) async {
    var reset = false;
    await _pump(
      tester,
      TournamentGamesEmptyState(liveOnly: true, onShowAll: () => reset = true),
    );
    await tester.tap(find.text('Show all games'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(reset, isTrue);
  });
}
