import 'package:chessever/desktop/state/appearance.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/cbh_conversion_service.dart';
import 'package:chessever/desktop/widgets/cbh_convert_dialog.dart';
import 'package:chessever/desktop/auth/desktop_auth_gate.dart';
import 'package:chessever/desktop/auth/desktop_guest_gate.dart';
import 'package:chessever/desktop/services/desktop_build_identity.dart';
import 'package:chessever/desktop/services/engine/macos_chip_guard.dart';
import 'package:chessever/desktop/setup/web_setup_host.dart';
import 'package:chessever/desktop/shell/desktop_scroll_behavior.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/state/desktop_page_title.dart';
import 'package:chessever/desktop/utils/text_line_metrics.dart';
import 'package:chessever/desktop/widgets/desktop_native_update_menu_bridge.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_window_frame.dart';
import 'package:chessever/services/analytics/analytics_service.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/responsive_helper.dart';

final _desktopNavigatorKey = GlobalKey<NavigatorState>();

/// Desktop text falls back to the OS UI font (SF on macOS, Segoe on Windows).
/// A browser has no such font to draw with, so the web build uses Inter, the
/// SF-like face forui already bundles for the desktop chrome.
final _dark = _withFonts(AppTheme.darkTheme);
final _light = _withFonts(AppTheme.lightTheme);
ThemeData _withFonts(ThemeData base) =>
    kIsWeb
        ? base.copyWith(
          textTheme: base.textTheme.apply(
            fontFamily: _webFontFamily,
            fontFamilyFallback: _webFontFallback,
          ),
          primaryTextTheme: base.primaryTextTheme.apply(
            fontFamily: _webFontFamily,
            fontFamilyFallback: _webFontFallback,
          ),
        )
        : base;

const String _webFontFamily = 'packages/forui/Inter';
const List<String> _webFontFallback = ['Noto Sans Math', 'Noto Sans Symbols 2'];

/// Root navigator of the desktop app. Services without a widget context
/// (the deep link router) use it to present dialogs and toasts.
GlobalKey<NavigatorState> get desktopRootNavigatorKey => _desktopNavigatorKey;

/// Top-level widget for the desktop build of ChessEver.
///
/// Mirrors `MyApp` from the mobile path but ships only the desktop-relevant
/// pieces: no native splash, no upgrader dialog, no Material
/// orientation lock. The shell handles navigation; we do not push routes for
/// primary navigation on desktop.
class DesktopApp extends ConsumerStatefulWidget {
  const DesktopApp({super.key});

  @override
  ConsumerState<DesktopApp> createState() => _DesktopAppState();
}

class _DesktopAppState extends ConsumerState<DesktopApp> {
  @override
  void initState() {
    super.initState();
    CbhConversionGateway.handler = _convertCbh;
    // Silicon package on Intel (or the reverse) gets a recovery dialog with
    // the correct download link — silent dead Stockfish is not acceptable.
    scheduleMacOsWrongChipCheck(navigatorKey: _desktopNavigatorKey);
  }

  Future<String?> _convertCbh(String source) async {
    final dialogContext = _desktopNavigatorKey.currentContext;
    if (!mounted || dialogContext == null) {
      throw const CbhConversionException(
        'ChessEver is starting. Try opening the ChessBase database again shortly.',
      );
    }
    return showCbhConvertDialog(dialogContext, source);
  }

  @override
  void dispose() {
    if (CbhConversionGateway.handler == _convertCbh) {
      CbhConversionGateway.handler = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appName = DesktopBuildIdentity.current.displayName;
    final pageTitle = ref.watch(desktopPageTitleProvider);
    return MaterialApp(
      onGenerateTitle:
          (_) =>
              pageTitle == null
                  ? appName
                  : kIsWeb && pageTitle == SitePage.live.label
                  ? pageTitle
                  : '$pageTitle | $appName',
      debugShowCheckedModeBanner: false,
      theme: _light,
      darkTheme: _dark,
      themeMode: ref.watch(themeModeProvider),
      themeAnimationDuration: Duration.zero,
      navigatorKey: _desktopNavigatorKey,
      scrollBehavior: const DesktopScrollBehavior(),
      navigatorObservers: [
        AnalyticsService.instance.routeObserver,
        // Lets the guest reminder see open dialogs so it never stacks on one.
        DesktopGuestGateObserver.instance,
      ],
      builder: (context, child) {
        // Init ResponsiveHelper so widgets that share with the mobile app
        // (EventCard's tablet grid layout, tablet-style tournament cards,
        // .sp / .br number extensions) pick up the desktop window's size.
        // A desktop window's diagonal > 1100 is treated as DeviceType.tablet,
        // which is exactly the layout we want on a 1440×900 desktop window.
        //
        // The init (and its MediaQuery dependency) lives in a small leaf
        // widget so a window resize re-runs only that leaf, not this builder
        // and every chrome wrapper below it.
        final app = _ResponsiveHelperInit(
          // The browser page reaches under a phone's notch and home
          // indicator (viewport-fit=cover in web/index.html). Everything
          // the app draws, dialogs, sheets and toasts above the shell
          // included, stays inside the safe area. Native windows and
          // desktop browsers report no insets, so nothing moves there.
          child: SafeArea(
            child: FTheme(
              data: context.chessColors.forui,
              child: FToaster(
                child: DesktopNativeUpdateMenuBridge(
                  navigatorKey: _desktopNavigatorKey,
                  child: DesktopPaywallHost(
                    navigatorKey: _desktopNavigatorKey,
                    child: WebSetupHost(
                      navigatorKey: _desktopNavigatorKey,
                      child: DesktopWindowFrame(
                        child: child ?? const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        if (!kIsWeb) return app;
        // The browser's font size setting scales all text. It is honoured up
        // to [kWebMaxTextScale]; browser zoom enlarges the whole page beyond.
        return MediaQuery.withClampedTextScaling(
          maxScaleFactor: kWebMaxTextScale,
          child: app,
        );
      },
      home: const DesktopAuthGate(),
    );
  }
}

/// Re-runs [ResponsiveHelper.init] whenever the window's MediaQuery changes,
/// before anything below it builds, and hands back the same [child] so the
/// subtree is not rebuilt.
class _ResponsiveHelperInit extends StatelessWidget {
  const _ResponsiveHelperInit({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    ResponsiveHelper.init(context);
    return child;
  }
}
