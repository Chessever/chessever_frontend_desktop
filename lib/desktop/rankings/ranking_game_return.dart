import 'dart:async';

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/tab_stream_sound.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/countrymen/provider/countrymen_combined_games_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/utils/event_title.dart';
import 'package:chessever/web/premium_return_memory.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

typedef TakeRankingGame =
    ({RankingGameTarget game, String? account})? Function(
      String federation, {
      Uri? activePage,
    });

/// In-place sign-ins continue in openTournamentGameTab. A same-tab OAuth
/// redirect or Stripe checkout destroys that future. Only resume on this
/// exact Games page, once, after the account has verified access. Never ask
/// for payment on return, even if the checkout was cancelled.
void useRankingGameReturn(
  WidgetRef ref, {
  required String federation,
  required String routeTitle,
  TakeRankingGame takeReturn = takeRankingGameReturn,
}) {
  // The workspace keeps rankings mounted while a guest signs in on Plans.
  // Observe activation, not just mounting. The address bar can still say
  // /premium until WebUrlSync catches up with the active tab.
  final tab = DesktopTabScope.maybeOf(ref.context);
  final active = ref.watch(
    desktopTabsProvider.select(
      (tabs) => tabs.active?.kind == TabKind.rankings && tabs.activeId == tab,
    ),
  );
  useEffect(() {
    if (!active || tab == null) return null;
    final page = ref.read(rankingsLocationByTabProvider)[tab];
    if (page == null || page.page != RankingsPage.countryGames) return null;
    final saved = takeReturn(federation, activePage: rankingsUri(page));
    if (saved == null) return null;
    final container = ProviderScope.containerOf(ref.context, listen: false);
    final access = DesktopAccessContext(
      feature: DesktopFeature.countrymen,
      action: DesktopAction.openContent,
      origin: DesktopDiscoveryOrigin.countrymen,
      rankingGame: saved.game,
    );
    var disposed = false;
    var started = false;
    bool authorized() {
      if (disposed ||
          !ref.context.mounted ||
          container.read(desktopTabsProvider).activeId != tab ||
          container.read(activeTabKindProvider) != TabKind.rankings ||
          container.read(rankingsLocationByTabProvider)[tab] != page) {
        return false;
      }
      final who = container.read(desktopEntitlementProvider);
      return who.hasPermanentAccount &&
          (saved.account == null || who.accountId == saved.account) &&
          readDesktopAccess(container.read, access).isAllowed;
    }

    Future<void> resume() async {
      if (started || !authorized()) return;
      started = true;
      final account = container.read(desktopEntitlementProvider).accountId;
      bool stillHere() =>
          authorized() &&
          account == container.read(desktopEntitlementProvider).accountId;
      // The selection may be from a search or an older day outside the
      // first feed page. Fetch only its summary before the usual PGN gate.
      final GamesTourModel game;
      try {
        final row = await container
            .read(gameRepositoryProvider)
            .getEventRailGameById(saved.game.gameId);
        if (!stillHere() ||
            !countrymenGameIncludesFederation(row, federation)) {
          return;
        }
        game = GamesTourModel.fromGame(row);
      } catch (_) {
        // A removed or unavailable game leaves the regular list usable.
        return;
      }
      if (!stillHere() || game.gameId != saved.game.gameId) return;
      final games =
          container.read(rankingCountryGamesProvider(federation)).filteredGames;
      await openTournamentGameTab(
        ref,
        game,
        gameEventTitle(game) ?? 'Countrymen',
        routeTitle: routeTitle,
        routeGames:
            games.any((row) => row.gameId == game.gameId)
                ? games
                : [game, ...games],
        routeGamesContinuation: BoardTabGamesContinuation.countrymen(
          federation,
        ),
        viewSource: ChessboardView.countryman,
        canCommitOpen: (_) => stillHere(),
        resumingRankingGame: true,
      );
    }

    final subscription = container.listen(
      desktopAccessDecisionProvider(access),
      (_, next) {
        if (next.isAllowed) scheduleMicrotask(resume);
      },
    );
    final timeout = Timer(const Duration(seconds: 20), subscription.close);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(resume()));
    return () {
      disposed = true;
      timeout.cancel();
      subscription.close();
    };
  }, [federation, tab, active]);
}
