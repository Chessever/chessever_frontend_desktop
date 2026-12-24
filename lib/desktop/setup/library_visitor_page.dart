import 'package:dartchess/dartchess.dart' show Move;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/setup/visitor_page.dart';
import 'package:chessever/desktop/setup/visitor_picks.dart';
import 'package:chessever/desktop/setup/web_setup.dart';
import 'package:chessever/desktop/setup/web_setup_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/theme/app_theme.dart';

String _names(GamesTourModel game) =>
    '${playerSurname(game.whitePlayer.name)} – '
    '${playerSurname(game.blackPlayer.name)}';

/// Library for a visitor: up to three games to start one with.
///
/// The picks are kept in the browser as they are made, so any way of signing
/// in brings them along: `WebSetupHost` saves them to the account.
class LibraryVisitorPage extends ConsumerStatefulWidget {
  const LibraryVisitorPage({super.key});

  @override
  ConsumerState<LibraryVisitorPage> createState() => _LibraryVisitorPageState();
}

class _LibraryVisitorPageState extends ConsumerState<LibraryVisitorPage>
    with VisitorSignIn {
  final _scroll = DesktopScrollController();

  @override
  VisitorGateAction get gate => VisitorGateAction.openLibrary;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _toggle(GamesTourModel game) {
    final picked = ref.read(webVisitorGamesProvider);
    final has = picked.any((p) => p.gameId == game.gameId);
    if (!has && picked.length >= kVisitorGames) return;
    ref.read(webVisitorGamesProvider.notifier).state =
        has
            ? [
              for (final p in picked)
                if (p.gameId != game.gameId) p,
            ]
            : [...picked, game];
    keepPicks();
  }

  @override
  void keepPicks() => ref.read(webSetupStoreProvider.notifier).keepGames([
    for (final game in ref.read(webVisitorGamesProvider)) game.gameId,
  ]);

  @override
  Widget build(BuildContext context) {
    final picked = ref.watch(webVisitorGamesProvider);
    final none = picked.isEmpty;
    final full = picked.length >= kVisitorGames;
    return VisitorPicksPage(
      art: PaywallArt.dawn,
      picture:
          // On a phone the buttons are too small to hit; the list is close.
          (wide) =>
              _Shelf(picked, onRemove: wide && !signingIn ? _toggle : null),
      pictureMost: 310,
      words:
          full
              ? (
                'Your Library',
                'has begun.',
                'Your notes stay with every game.',
              )
              : (
                'Keep every game',
                'you love.',
                'Saved, liked or imported, on every device.',
              ),
      list: _list(context, picked, full),
      keep:
          (wide) => VisitorKeep(
            picked: picked.length,
            of: kVisitorGames,
            count:
                full
                    ? 'A free account keeps 10 games.'
                    : '${picked.length} of $kVisitorGames to start with',
            title:
                none
                    ? 'Been here before?'
                    : picked.length == 1
                    ? 'Keep this game, free'
                    : 'Keep them, free',
            line:
                none
                    ? 'Sign in and your Library is back.'
                    : 'A free account keeps your games on every device.',
            busy: signingIn,
            problem: signInProblem,
            bars: wide,
            onSignIn: signIn,
          ),
    );
  }

  Widget _list(
    BuildContext context,
    List<GamesTourModel> picked,
    bool full,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        child: Text(
          'Start with a recent top game',
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 16,
            height: 1.3,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      Expanded(
        child: ref
            .watch(visitorTopGamesProvider)
            .when(
              loading:
                  () => const Center(
                    child: SizedBox.square(
                      dimension: 20,
                      child: DesktopSpinner(strokeWidth: 2),
                    ),
                  ),
              error:
                  (_, _) => Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const WebSetupNothing('The games could not be loaded.'),
                        DesktopDialogButton(
                          label: 'Retry',
                          onPress:
                              () => ref.invalidate(visitorTopGamesProvider),
                        ),
                      ],
                    ),
                  ),
              data:
                  (games) =>
                      games.isEmpty
                          ? const WebSetupNothing(
                            'No finished games right now. '
                            'Games you save later are kept here.',
                          )
                          : ListView.builder(
                            controller: _scroll,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            itemCount: games.length,
                            itemBuilder: (context, i) {
                              final game = games[i];
                              final on = picked.any(
                                (p) => p.gameId == game.gameId,
                              );
                              return _GameLine(
                                game,
                                picked: on,
                                onTap:
                                    signingIn || full && !on
                                        ? null
                                        : () => _toggle(game),
                              );
                            },
                          ),
            ),
      ),
    ],
  );
}

class _GameLine extends StatelessWidget {
  const _GameLine(this.game, {required this.picked, required this.onTap});

  final GamesTourModel game;
  final bool picked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => VisitorBoardLine(
    label: '${picked ? 'Remove' : 'Save'} ${_names(game)}',
    title: _names(game),
    line: [
      game.gameStatus.displayText.replaceAll('-', '–'),
      game.openingName ?? '',
      game.eventName ?? '',
    ].where((part) => part.isNotEmpty).join(' · '),
    board: _board(game, 50, 4),
    icon: picked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
    picked: picked,
    onTap: onTap,
  );
}

Widget _board(GamesTourModel game, double size, double radius) =>
    RepertoireBoard(
      fen: game.fen,
      lastMove: Move.parse(game.lastMove ?? ''),
      size: size,
      radius: radius,
    );

/// The picked games as boards, fanned like a hand of cards, and an open place
/// for each one still to pick. The first pick stands in the middle.
class _Shelf extends StatelessWidget {
  const _Shelf(this.games, {required this.onRemove});

  final List<GamesTourModel> games;
  final ValueChanged<GamesTourModel>? onRemove;

  static const _side = 236.0;

  @override
  Widget build(BuildContext context) {
    GamesTourModel? at(int i) => i < games.length ? games[i] : null;
    return Semantics(
      container: true,
      child: MediaQuery.withNoTextScaling(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: FittedBox(
            child: SizedBox(
              width: 540,
              height: 296,
              child: Stack(
                children: [
                  for (final (i, left, top, turn) in const [
                    (1, 24.0, 34.0, -.12),
                    (2, 280.0, 34.0, .12),
                    (0, 152.0, 14.0, .0),
                  ])
                    Positioned(
                      left: left,
                      top: top,
                      child: Transform.rotate(
                        angle: turn,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 240),
                          transitionBuilder:
                              (child, animation) => FadeTransition(
                                opacity: animation,
                                child: ScaleTransition(
                                  scale: Tween(begin: .93, end: 1.0).animate(
                                    CurvedAnimation(
                                      parent: animation,
                                      curve: Curves.easeOutCubic,
                                    ),
                                  ),
                                  child: child,
                                ),
                              ),
                          child: switch (at(i)) {
                            null => _Place(key: ValueKey('open-$i'), place: i),
                            final game => _card(game, i),
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(GamesTourModel game, int place) => SizedBox.square(
    key: ValueKey(game.gameId),
    dimension: _side,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        // The list beside it already says which games are picked.
        ExcludeSemantics(
          child: PaywallCard(
            padding: const EdgeInsets.all(9),
            child: _board(game, _side - 18, 5),
          ),
        ),
        if (onRemove case final remove?)
          Positioned(
            top: 0,
            left: place == 1 ? 0 : null,
            right: place == 1 ? null : 0,
            child: DesktopTappable(
              semanticsLabel: 'Remove ${_names(game)}',
              onPress: () => remove(game),
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: const Color(0xE60C0C0E),
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0x40FFFFFF)),
                  ),
                  child: const Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _Place extends StatelessWidget {
  const _Place({super.key, required this.place});

  final int place;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: _Shelf._side,
      height: _Shelf._side,
      // The two at the back show their mark beside the front one.
      alignment: switch (place) {
        1 => const Alignment(-.68, 0),
        2 => const Alignment(.68, 0),
        _ => Alignment.center,
      },
      decoration: BoxDecoration(
        color: place == 0 ? const Color(0xE62A3340) : const Color(0x300C0C0E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x66FFFFFF), width: 1.5),
      ),
      child: const Icon(
        Icons.bookmark_border_rounded,
        size: 46,
        color: Color(0xC9FFFFFF),
      ),
    ),
  );
}
