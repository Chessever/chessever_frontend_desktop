import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/events/phone_games.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';

void main() {
  test(
    'a linked leg opens its stage ahead of live without dropping siblings',
    () {
      const first = GamesAppBarModel(
        id: 'stage',
        name: 'Semifinal',
        startsAt: null,
        sourceRoundIds: ['leg1', 'leg2'],
        roundStatus: RoundStatus.completed,
      );
      const live = GamesAppBarModel(
        id: 'live',
        name: 'Final',
        startsAt: null,
        roundStatus: RoundStatus.live,
      );
      expect(phoneRoundOrder([first, live], const {}, null), [live, first]);
      expect(phoneRoundOrder([live, first], const {}, 'leg2'), [first, live]);
      expect(phoneRoundOrder([first, live], const {}, 'unknown'), [
        live,
        first,
      ]);
    },
  );

  test('only the current top round expands on first paint', () {
    expect(
      shouldInitiallyExpandTournamentRound(
        roundId: 'current',
        topRoundId: 'current',
      ),
      isTrue,
    );
    expect(
      shouldInitiallyExpandTournamentRound(
        roundId: 'historical',
        topRoundId: 'current',
      ),
      isFalse,
    );
  });

  test('hidden retained tournament panes suspend only their safety poll', () {
    expect(
      shouldRunTournamentSafetyRefresh(
        globallyEnabled: true,
        desktopManaged: false,
        desktopConsumerActivity: const <bool>[],
      ),
      isTrue,
      reason: 'Mobile/unmanaged consumers retain their existing behavior.',
    );
    expect(
      shouldRunTournamentSafetyRefresh(
        globallyEnabled: true,
        desktopManaged: true,
        desktopConsumerActivity: const <bool>[false, false],
      ),
      isFalse,
    );
    expect(
      shouldRunTournamentSafetyRefresh(
        globallyEnabled: true,
        desktopManaged: true,
        desktopConsumerActivity: const <bool>[false, true],
      ),
      isTrue,
    );
  });
}
