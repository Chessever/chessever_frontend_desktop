import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:chessever/desktop/state/pgn_intake.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/shell/desktop_nav_icons.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/desktop_pane_navigation.dart';
import 'package:chessever/desktop/widgets/desktop_friendly_state.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/web/game_view_storage.dart';

final gameViewAllowanceProvider = Provider((_) => GameViewAllowance());

/// Mounted inside Premium admission, never for grids or previews.
class WebGameView extends ConsumerWidget {
  const WebGameView({super.key, required this.tabId, required this.child});
  final String tabId;
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final args = ref.watch(
      boardTabGameArgsByTabIdProvider.select((m) => m[tabId]),
    );
    final imported = args == null ? ref.watch(pgnIntakeProvider) : null;
    final id =
        args != null
            ? (args.librarySaveOrigin == null &&
                    !(args.accessContext?.isCollectionContent ?? false)
                ? args.gameId
                : null)
            : imported != null
            ? imported.gameId
            : ref.watch(tournamentGamesProvider.select((s) => s?.activeGameId));
    final visitor = ref.watch(webVisitorProvider);
    final preview =
        args != null &&
        ref.watch(directGamePreviewProvider) ==
            (tabId: tabId, key: boardAdmissionKey(args));
    return FocusedGameView(
      gameId: visitor && !preview ? id : null,
      focused: ref.watch(
        desktopTabsProvider.select((s) => s.activeId == tabId),
      ),
      allowance: ref.watch(gameViewAllowanceProvider),
      child: child,
    );
  }
}

class FocusedGameView extends StatefulWidget {
  const FocusedGameView({
    super.key,
    required this.gameId,
    required this.focused,
    required this.allowance,
    required this.child,
  });
  final String? gameId;
  final bool focused;
  final GameViewAllowance allowance;
  final Widget child;
  @override
  State<FocusedGameView> createState() => _FocusedGameViewState();
}

class _FocusedGameViewState extends State<FocusedGameView>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool? _admitted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _update();
  }

  @override
  void didUpdateWidget(FocusedGameView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.gameId != widget.gameId ||
        oldWidget.allowance != widget.allowance) {
      _admitted = null;
    } else if (oldWidget.focused == widget.focused) {
      return;
    }
    _update();
  }

  // A hidden browser can suspend frames. Cancel synchronously on blur,
  // without waiting for a widget rebuild or a frame in the background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _update();

  void _update() {
    _timer?.cancel();
    final id = widget.gameId;
    if (id == null || id.isEmpty || !widget.focused) return;
    // Admission belongs to this opening. Recording game 100 must never
    // interrupt it, even after a window loses and regains focus.
    _admitted ??= widget.allowance.canOpen();
    if (_admitted != true ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _timer = Timer(GameViewAllowance.dwell, () => widget.allowance.record(id));
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _admitted == false ? const WatchMoreGamesWall() : widget.child;
}

/// Shown in place of the board once a visitor has used the guest game
/// allowance: what a free account unlocks, a sign-in button that opens the
/// visitor sheet for [VisitorGateAction.watchMoreGames], and Not now back to
/// Events, so the board is never a dead end.
class WatchMoreGamesWall extends StatelessWidget {
  const WatchMoreGamesWall({super.key});

  static const String message =
      "You've watched plenty as a guest. A free account unlocks unlimited "
      'live and finished games, with engine analysis on every board.';

  @override
  Widget build(BuildContext context) {
    const gate = VisitorGateAction.watchMoreGames;
    return DesktopFriendlyState(
      icon: gate.icon,
      title: gate.title,
      message: message,
      primaryAction: DesktopFriendlyAction(
        label: 'Sign in free',
        icon: DesktopNavIcons.myProfile,
        onPress: () => unawaited(requestVisitorGate(context, gate)),
      ),
      secondaryAction: DesktopFriendlyAction(
        label: 'Not now',
        icon: DesktopNavIcons.events,
        onPress:
            () => openDesktopPaneFromContainer(
              ProviderScope.containerOf(context, listen: false),
              DesktopPane.events,
            ),
      ),
    );
  }
}
