import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_guest_gate.dart'
    show DesktopGuestGateObserver;
import 'package:chessever/desktop/panes/library_pane.dart'
    show DatabaseWorkspaceArgs, openDatabaseWorkspaceTab;
import 'package:chessever/desktop/services/desktop_game_library_saver.dart';
import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/services/likes/community_likes_repository.dart';
import 'package:chessever/desktop/setup/visitor_picks.dart';
import 'package:chessever/desktop/setup/web_setup.dart';
import 'package:chessever/desktop/setup/web_setup_dialog.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/library/library_repository.dart';
import 'package:chessever/screens/library/providers/library_folders_provider.dart';

/// Pages a reader is only looking around on. The setup never comes up over a
/// board, a game being played, a checkout or an article.
const _calm = {
  TabKind.tournaments,
  TabKind.events,
  TabKind.favorites,
  TabKind.countrymen,
  TabKind.players,
  TabKind.rankings,
  TabKind.calendar,
  TabKind.likes,
  TabKind.reports,
  TabKind.news,
  TabKind.library,
  TabKind.repertoire,
  TabKind.headToHead,
  TabKind.userProfile,
};

/// Opens the setup once for an account that was just made, and saves what a
/// visitor picked before they signed in.
class WebSetupHost extends ConsumerStatefulWidget {
  const WebSetupHost({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  /// How often it looks for a calm moment.
  static const every = Duration(seconds: 2);

  @override
  ConsumerState<WebSetupHost> createState() => _WebSetupHostState();
}

class _WebSetupHostState extends ConsumerState<WebSetupHost> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (!ref.read(webSetupEnabledProvider)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_arrive(ref.read(desktopAccountIdentityProvider)));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _arrive(DesktopAccountIdentity account) async {
    _timer?.cancel();
    if (!account.isPermanent) return;
    unawaited(_bringGames());
    if (account.userId case final id?) unawaited(_bringOpenings(id));
    // The setup itself is open: it saves what was picked in it.
    if (webSetupIsOpen) return;
    final store = ref.read(webSetupStoreProvider.notifier);
    final picks = store.takePicks();
    ref.read(webVisitorPicksProvider.notifier).state = const [];
    if (picks != null) {
      final saved = await saveWebSetup(ref.read, picks, fresh: true);
      if (!mounted) return;
      if (saved != WebSetupSaved.failed) store.markDone();
      return _whenCalm(
        () => _show(step: WebSetupStep.finish, picks: picks, saved: saved),
      );
    }
    if (ref.read(webSetupStoreProvider).opened) return;
    bool isNew() {
      final made = ref.read(webAccountCreatedProvider)();
      return made != null &&
          DateTime.now().difference(made) < kWebSetupNewAccount;
    }

    if (!isNew()) return;
    _whenCalm(() async {
      final favorites = await ref.read(favoritePlayersProviderNew.future);
      if (!mounted || favorites.isNotEmpty) return;
      store.markOpened();
      _show();
    }, still: isNew);
  }

  /// Saves the games picked on the Library page.
  Future<void> _bringGames() async {
    final store = ref.read(webSetupStoreProvider.notifier);
    final ids = store.takeGames();
    ref.read(webVisitorGamesProvider.notifier).state = const [];
    if (ids.isEmpty) return;
    try {
      final found = await ref
          .read(communityLikesRepositoryProvider)
          .resolveGames(ids);
      final (:saved, :full, :folder) = await saveVisitorGames(
        ref.read(libraryRepositoryProvider),
        [
          for (final id in ids)
            if (found[id] case final game?) game,
        ],
        (game) => resolveDesktopChessGameForLibrary(ref, game),
      );
      if (!mounted) return;
      ref.invalidate(libraryFoldersStreamProvider);
      final all = saved == ids.length;
      _say(
        saved == 0
            ? 'Your account has no room for more saved games.'
            : all
            ? '${saved == 1 ? 'Your game is' : 'Your $saved games are'} '
                'in ${folder.displayName}.'
            : '$saved of ${ids.length} games saved to ${folder.displayName}.'
                '${full ? ' Your free account is full.' : ''}',
        error: saved == 0,
        action: 'Open',
        onAction:
            () => openDatabaseWorkspaceTab(
              ref,
              DatabaseWorkspaceArgs.folder(
                folderId: folder.id,
                title: folder.displayName,
                isSubscribed: false,
              ),
            ),
      );
    } catch (error, stack) {
      ErrorReporter.report(error, stackTrace: stack, tag: 'visitor_games.save');
      if (!mounted) return;
      store.keepGames(ids);
      _say(
        'Your games could not be saved.',
        error: true,
        action: 'Try again',
        onAction: () => unawaited(_bringGames()),
      );
    }
  }

  /// Moves the openings picked on the Repertoire page into the account.
  Future<void> _bringOpenings(String account) async {
    try {
      final left = await keepVisitorOpenings(ref.read, account);
      if (!mounted || left == 0) return;
      _say(
        'Your Repertoire is full, so $left '
        '${left == 1 ? 'line was' : 'lines were'} not added. '
        'Premium has no limit.',
      );
    } catch (error, stack) {
      ErrorReporter.report(
        error,
        stackTrace: stack,
        tag: 'visitor_openings.save',
      );
    }
  }

  void _say(
    String message, {
    bool error = false,
    String? action,
    VoidCallback? onAction,
  }) {
    final context = widget.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    showDesktopToast(
      context,
      message,
      error: error,
      duration: const Duration(seconds: 10),
      actionLabel: action,
      onAction: onAction,
    );
  }

  void _whenCalm(VoidCallback act, {bool Function()? still}) {
    _timer = Timer.periodic(WebSetupHost.every, (timer) {
      if (!mounted || !(still?.call() ?? true)) return timer.cancel();
      if (webSetupIsOpen || DesktopGuestGateObserver.instance.isModalOpen) {
        return;
      }
      final tab = ref.read(desktopTabsProvider).active;
      if (tab == null || !_calm.contains(tab.kind)) return;
      if (tab.kind == TabKind.rankings &&
          ref.read(rankingsLocationByTabProvider)[tab.id]?.page.isHistory ==
              true) {
        return;
      }
      timer.cancel();
      act();
    });
  }

  void _show({
    WebSetupStep step = WebSetupStep.country,
    WebSetupPicks picks = const WebSetupPicks(),
    WebSetupSaved? saved,
  }) {
    final context = widget.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    unawaited(showWebSetup(context, step: step, picks: picks, saved: saved));
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(webSetupEnabledProvider)) {
      ref.listen(
        desktopAccountIdentityProvider,
        (_, next) => unawaited(_arrive(next)),
      );
    }
    return widget.child;
  }
}
