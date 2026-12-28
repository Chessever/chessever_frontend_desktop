import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart'
    show showVisitorSheet;
import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/auth/visitor_gate_card.dart';
import 'package:chessever/desktop/events/phone_games.dart' show isPhoneLiveGame;
import 'package:chessever/desktop/services/auth/desktop_guest_upgrade.dart'
    show desktopCurrentUserIsPermanent;
import 'package:chessever/desktop/setup/visitor_page.dart';
import 'package:chessever/desktop/setup/web_setup.dart';
import 'package:chessever/desktop/setup/web_setup_dialog.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/repository/gamebase/memorial_player_local_search.dart'
    show foldNameAccents;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/web/web_analytics.dart';

/// A player of the round, and how their game stands.
typedef RoundPlayer = ({WebSetupPlayer player, String? note, bool live});

/// The players of [games] a visitor can follow: those of [country] (ISO2)
/// first, then by rating. Only FIDE's own players can be followed.
List<RoundPlayer> roundPlayers(List<GamesTourModel> games, String country) {
  final players = <String, (RoundPlayer, bool)>{};
  for (final game in games) {
    final live = isPhoneLiveGame(game);
    for (final white in [true, false]) {
      final card = white ? game.whitePlayer : game.blackPlayer;
      final id = card.fideId ?? 0;
      if (id <= 0) continue;
      final note = switch (game.gameStatus) {
        _ when live => 'Playing now',
        GameStatus.draw => 'Drew this round',
        GameStatus.whiteWins => white ? 'Won this round' : 'Lost this round',
        GameStatus.blackWins => white ? 'Lost this round' : 'Won this round',
        _ => null,
      };
      final home =
          country.isNotEmpty &&
          card.countryCode.toUpperCase() == country.toUpperCase();
      players.putIfAbsent(
        '$id',
        () => (
          (
            player: WebSetupPlayer(
              fideId: '$id',
              name: card.displayName,
              title: card.title,
              federation:
                  card.countryCode.isNotEmpty
                      ? card.countryCode
                      : card.federation,
              rating: card.rating > 0 ? card.rating : null,
            ),
            note: note,
            live: live,
          ),
          home,
        ),
      );
    }
  }
  final sorted =
      players.values.toList()..sort((a, b) {
        if (a.$2 != b.$2) return a.$2 ? -1 : 1;
        return (b.$1.player.rating ?? 0).compareTo(a.$1.player.rating ?? 0);
      });
  return [for (final (player, _) in sorted) player];
}

/// The heart above a round for a visitor: pick players of this round, and the
/// free account keeps them.
///
/// [onKeep] gets the picks as signing in starts. The picks wait in the
/// browser and `WebSetupHost` saves them to the account, so a sign-in that
/// leaves the page keeps them too. Resolves `true` once signed in.
Future<bool> showVisitorPlayerPicks(
  BuildContext context,
  List<RoundPlayer> players, {
  required ValueChanged<List<WebSetupPlayer>> onKeep,
}) async {
  if (desktopCurrentUserIsPermanent()) return true;
  final container = ProviderScope.containerOf(context, listen: false);
  final before = container.read(webVisitorPicksProvider);
  const placement = WebPlacement.event;
  WebEvent.visitorGateView.track(placement);
  final signedIn = await showVisitorSheet<bool>(
    context,
    label: 'Pick your favorites',
    builder: (_) => VisitorPlayerPicks(players, onKeep: onKeep),
  );
  if (signedIn == true) return true;
  WebEvent.visitorGateDismiss.track(placement);
  // Not now takes back what was picked here, also for a later sign-in.
  container.read(webVisitorPicksProvider.notifier).state = before;
  final store = container.read(webSetupStoreProvider.notifier);
  before.isEmpty
      ? store.dropPicks()
      : store.keepPicks(WebSetupPicks(players: before));
  return false;
}

class VisitorPlayerPicks extends ConsumerStatefulWidget {
  const VisitorPlayerPicks(this.players, {super.key, required this.onKeep});

  final List<RoundPlayer> players;
  final ValueChanged<List<WebSetupPlayer>> onKeep;

  @override
  ConsumerState<VisitorPlayerPicks> createState() => _VisitorPlayerPicksState();
}

class _VisitorPlayerPicksState extends ConsumerState<VisitorPlayerPicks>
    with VisitorSignIn {
  final _search = TextEditingController();
  final _focus = FocusNode();
  final _scroll = DesktopScrollController();
  bool _closed = false;

  @override
  VisitorGateAction get gate => VisitorGateAction.favoritePlayer;

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void keepPicks() {
    final players = ref.read(webVisitorPicksProvider);
    final store = ref.read(webSetupStoreProvider.notifier);
    players.isEmpty
        ? store.dropPicks()
        : store.keepPicks(WebSetupPicks(players: players));
    widget.onKeep(players);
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
  }

  void _close(bool signedIn) {
    if (_closed) return;
    _closed = true;
    Navigator.of(context).pop(signedIn);
  }

  List<RoundPlayer> get _found {
    final words = foldNameAccents(
      _search.text,
    ).split(RegExp(r'[^a-z0-9]+')).where((word) => word.isNotEmpty);
    if (words.isEmpty) return widget.players;
    return [
      for (final row in widget.players)
        if (foldNameAccents(row.player.name).split(RegExp(r'[^a-z0-9]+'))
            case final names
            when words.every((word) => names.any((n) => n.startsWith(word))))
          row,
    ];
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<DesktopAccountIdentity>(desktopAccountIdentityProvider, (
      _,
      next,
    ) {
      if (!next.isPermanent) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _close(true);
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    });
    final picked = ref.watch(webVisitorPicksProvider);
    final window = MediaQuery.sizeOf(context).height;
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 700;
        final room = math.min(
          box.maxHeight.isFinite ? box.maxHeight : window,
          wide ? 620.0 : 760.0,
        );
        // A lower window scrolls instead of squeezing the players away.
        final height = math.max(
          room,
          MediaQuery.textScalerOf(context).scale(wide ? 480 : 500),
        );
        final list = _list(context, picked, wide);
        final sheet = SizedBox(
          height: height,
          child: Stack(
            children: [
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _scene(picked, null)),
                    SizedBox(width: 384, child: list),
                  ],
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _scene(picked, (height * .2).clamp(92.0, 150.0)),
                    Expanded(child: list),
                  ],
                ),
              Positioned(
                top: wide ? 12 : 10,
                right: wide ? 12 : 10,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: visitorSheetColor(
                      context,
                    ).withValues(alpha: wide ? 0 : .86),
                    shape: BoxShape.circle,
                  ),
                  child: DesktopDialogIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    onPress: () => _close(false),
                  ),
                ),
              ),
            ],
          ),
        );
        return height <= room
            ? sheet
            : DesktopScrollHost(child: SingleChildScrollView(child: sheet));
      },
    );
  }

  /// The picks so far. [picture] is its height above the list, and null
  /// beside it.
  Widget _scene(List<WebSetupPlayer> picked, double? picture) {
    final wide = picture == null;
    final (first, second) =
        picked.length >= kWebSetupPlayers
            ? ('Your lineup', 'is ready.')
            : ('Pick your', 'favorites.');
    return PaywallSceneLayout(
      least: picture ?? 0,
      most: picture ?? double.infinity,
      backdrop: const PaywallBackdrop(
        PaywallScene(PaywallArt.dusk, PaywallSubject.lineup),
      ),
      picture: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 270),
          child: WebSetupLineup(
            picked,
            open: true,
            onRemove: signingIn ? null : _toggle,
            onOpenPlace: _focus.requestFocus,
          ),
        ),
      ),
      words: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, wide ? 40 : 13),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PremiumHeadline(
              wide ? first : '$first $second',
              second: wide ? second : null,
              size: wide ? 46 : 31,
              color: PremiumTone.scene.ink,
              emphasis: PremiumTone.scene.emphasis,
              align: TextAlign.center,
            ),
            if (wide) ...[
              const SizedBox(height: 10),
              const Text(
                'See their games first, in every event.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFFE3EEF4),
                  fontSize: 15,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _list(BuildContext context, List<WebSetupPlayer> picked, bool wide) {
    final found = _found;
    final none = picked.isEmpty;
    final full = picked.length >= kWebSetupPlayers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: wide ? 14 : 12),
        Padding(
          // Leaves the close button its corner.
          padding: EdgeInsets.only(right: wide ? 44 : 0),
          child: WebSetupSearch(
            controller: _search,
            hint: 'Search ${widget.players.length} players',
            focusNode: _focus,
            inset: 16,
            onChanged: (_) => setState(() {}),
          ),
        ),
        Expanded(
          child:
              found.isEmpty
                  ? WebSetupNothing(
                    'No player called “${_search.text.trim()}” here',
                  )
                  : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    itemCount: found.length,
                    itemBuilder: (context, i) {
                      final (:player, :note, :live) = found[i];
                      final on = picked.any((p) => p.fideId == player.fideId);
                      return WebSetupPlayerLine(
                        key: ValueKey(player.fideId),
                        player,
                        note: note,
                        live: live,
                        picked: on,
                        onTap:
                            signingIn || (full && !on)
                                ? null
                                : () => _toggle(player),
                      );
                    },
                  ),
        ),
        Divider(height: 1, color: PremiumTone.of(context).track),
        Padding(
          padding: EdgeInsets.fromLTRB(18, 12, 18, wide ? 6 : 12),
          child: VisitorKeep(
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
        ),
        if (wide)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
            child: DesktopDialogButton(
              label: 'Not now',
              tone: DesktopDialogButtonTone.ghost,
              fillWidth: true,
              onPress: () => _close(false),
            ),
          ),
      ],
    );
  }
}

/// The country a visitor's list starts with.
String visitorCountry(WidgetRef ref) =>
    ref.read(countryDropdownProvider).valueOrNull?.countryCode ?? '';
