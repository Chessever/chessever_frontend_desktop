import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_guest_gate.dart'
    show DesktopGuestGateObserver;
import 'package:chessever/desktop/setup/web_setup.dart';
import 'package:chessever/desktop/setup/web_setup_dialog.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/providers/favorite_players_provider.dart';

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
  TabKind.userProfile,
};

/// Opens the setup once for an account that was just made, and saves the
/// picks of a visitor whose sign-in left the page.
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
    // The setup itself is open: it saves what was picked in it.
    if (!account.isPermanent || webSetupIsOpen) return;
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

  void _whenCalm(VoidCallback act, {bool Function()? still}) {
    _timer = Timer.periodic(WebSetupHost.every, (timer) {
      if (!mounted || !(still?.call() ?? true)) return timer.cancel();
      if (webSetupIsOpen || DesktopGuestGateObserver.instance.isModalOpen) {
        return;
      }
      if (!_calm.contains(ref.read(desktopTabsProvider).active?.kind)) return;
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
