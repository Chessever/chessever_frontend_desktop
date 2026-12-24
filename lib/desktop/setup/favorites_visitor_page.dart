import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/setup/visitor_page.dart';
import 'package:chessever/desktop/setup/web_setup.dart';
import 'package:chessever/desktop/setup/web_setup_dialog.dart';
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';

/// Favorites for a visitor: the setup's players step as a whole page.
///
/// The picks are kept in the browser as they are made, so any way of signing
/// in brings them along: `WebSetupHost` saves them to the account.
class FavoritesVisitorPage extends ConsumerStatefulWidget {
  const FavoritesVisitorPage({super.key});

  @override
  ConsumerState<FavoritesVisitorPage> createState() =>
      _FavoritesVisitorPageState();
}

class _FavoritesVisitorPageState extends ConsumerState<FavoritesVisitorPage>
    with VisitorSignIn {
  final _search = FocusNode();

  @override
  VisitorGateAction get gate => VisitorGateAction.viewFavorites;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggle(WebSetupPlayer player) {
    final picked = ref.read(webVisitorPicksProvider);
    final has = picked.any((p) => p.fideId == player.fideId);
    if (!has && picked.length >= kWebSetupPlayers) return;
    ref.read(webVisitorPicksProvider.notifier).state =
        has
            ? [
              for (final p in picked)
                if (p.fideId != player.fideId) p,
            ]
            : [...picked, player];
    keepPicks();
  }

  /// No country: nobody was asked for one here.
  @override
  void keepPicks() {
    final players = ref.read(webVisitorPicksProvider);
    final store = ref.read(webSetupStoreProvider.notifier);
    players.isEmpty
        ? store.dropPicks()
        : store.keepPicks(WebSetupPicks(players: players));
  }

  @override
  Widget build(BuildContext context) {
    final picked = ref.watch(webVisitorPicksProvider);
    final country =
        ref.watch(countryDropdownProvider).valueOrNull?.countryCode ?? 'US';
    final none = picked.isEmpty;
    final full = picked.length >= kWebSetupPlayers;
    return VisitorPicksPage(
      art: PaywallArt.dusk,
      picture:
          (_) => WebSetupLineup(
            picked,
            open: true,
            onRemove: signingIn ? null : _toggle,
            onOpenPlace: _search.requestFocus,
          ),
      words:
          full
              ? (
                'Your lineup',
                'is ready.',
                'All their games, live and finished, in one place.',
              )
              : (
                'Pick your',
                'favorites.',
                'See every game they play, live and finished.',
              ),
      list: WebSetupPlayerList(
        country: country,
        picked: picked,
        inset: 18,
        worldAfter: 3,
        counts: false,
        searchFocus: _search,
        onToggle: signingIn ? null : _toggle,
      ),
      keep:
          (wide) => VisitorKeep(
            picked: picked.length,
            of: kWebSetupPlayers,
            count:
                full
                    ? 'All $kWebSetupPlayers free picks used. '
                        'Premium has no limit.'
                    : '${picked.length} of $kWebSetupPlayers free picks',
            title:
                none
                    ? 'Been here before?'
                    : picked.length == 1
                    ? 'Keep ${playerSurname(picked.single.name)}, free'
                    : 'Keep them, free',
            line:
                none
                    ? 'Sign in and your favorites are back.'
                    : 'A free account keeps your players on every device.',
            busy: signingIn,
            problem: signInProblem,
            bars: wide,
            onSignIn: signIn,
          ),
    );
  }
}
