import 'package:chessever/desktop/state/appearance.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/shell/desktop_shell.dart';
import 'package:chessever/desktop/services/desktop_board_window_payload.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/raw_pgn_mode_sync.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_window_frame.dart';
import 'package:chessever/services/analytics/analytics_service.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/responsive_helper.dart';

/// One board window per engine, so one navigator key per engine.
final _boardWindowNavigatorKey = GlobalKey<NavigatorState>();

class DesktopBoardWindowApp extends ConsumerWidget {
  const DesktopBoardWindowApp({
    super.key,
    required this.payload,
    required this.tabId,
    this.browserWindow = false,
    this.navigatorKey,
  });

  final DesktopBoardWindowPayload payload;
  final String tabId;

  /// Drawn as a second Flutter view of the web page (the browser's
  /// picture-in-picture window) instead of in its own native engine. The
  /// browser owns that window's frame, title bar, moving and resizing, and
  /// the page's engine is shared: the page keeps its document title and the
  /// app-wide [ResponsiveHelper] sizes.
  final bool browserWindow;

  /// Defaults to this engine's single board-window navigator.
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final navigatorKey = this.navigatorKey ?? _boardWindowNavigatorKey;
    return MaterialApp(
      // A title on the web would rename the page's tab; the browser window
      // gets its own document title instead.
      title: browserWindow ? null : payload.title,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ref.watch(themeModeProvider),
      themeAnimationDuration: Duration.zero,
      navigatorKey: navigatorKey,
      // One observer serves one navigator, and on the web the page's
      // navigator already has the shared analytics observer.
      navigatorObservers:
          browserWindow
              ? const <NavigatorObserver>[]
              : [AnalyticsService.instance.routeObserver],
      builder: (context, child) {
        if (!browserWindow) ResponsiveHelper.init(context);
        final content = child ?? const SizedBox.shrink();
        return FTheme(
          data: context.chessColors.forui,
          child: FToaster(
            child: DesktopPaywallHost(
              navigatorKey: navigatorKey,
              child:
                  browserWindow
                      ? content
                      : DesktopWindowFrame(
                        allowMaximize: !payload.pictureInPicture,
                        framelessContent: payload.pictureInPicture,
                        child: content,
                      ),
            ),
          ),
        );
      },
      home: _BoardWindowHome(
        payload: payload,
        tabId: tabId,
        browserWindow: browserWindow,
      ),
    );
  }
}

class _BoardWindowHome extends StatelessWidget {
  const _BoardWindowHome({
    required this.payload,
    required this.tabId,
    required this.browserWindow,
  });

  final DesktopBoardWindowPayload payload;
  final String tabId;
  final bool browserWindow;

  @override
  Widget build(BuildContext context) {
    final content = SafeArea(
      top: false,
      child: _BoardWindowAccountWatcher(
        child: resolveDesktopTabContent(
          DesktopTab(
            id: tabId,
            kind: payload.kind,
            title: payload.title,
            subtitle: payload.subtitle,
          ),
        ),
      ),
    );
    return Scaffold(
      backgroundColor: context.chessColors.background,
      body:
          browserWindow
              ? content
              : DesktopStandaloneWindowChrome(
                framelessContent: payload.pictureInPicture,
                child: content,
              ),
    );
  }
}

/// Keeps this engine's account identity alive (it polls what the main window
/// published) and tells the user when the main window switched accounts. The
/// board and its unsaved analysis are left untouched. Also keeps Raw PGN mode
/// in step with that account, so a flip made in this window reaches it; a
/// superseded session writes nothing.
class _BoardWindowAccountWatcher extends ConsumerWidget {
  const _BoardWindowAccountWatcher({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(rawPgnModeSyncProvider);
    ref.listen<DesktopAccountIdentity>(desktopAccountIdentityProvider, (
      previous,
      next,
    ) {
      if (next.staleSession && previous?.staleSession != true) {
        showDesktopToast(
          context,
          'Your account changed in the main window. This board is kept. '
          'Reopen it from the main window to sync.',
          duration: const Duration(seconds: 6),
        );
      }
    });
    return child;
  }
}
