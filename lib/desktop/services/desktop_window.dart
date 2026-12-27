import 'package:flutter/widgets.dart';
// Runs on screen_retriever/window_manager's nativeapi-backed legacy bridges.
// ignore_for_file: deprecated_member_use
import 'package:chessever/web/shims/screen_retriever.dart';
import 'package:chessever/web/shims/window_manager.dart';

import 'package:chessever/desktop/services/desktop_build_identity.dart';
import 'package:chessever/desktop/services/desktop_window_geometry.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/state/appearance.dart';
import 'package:chessever/utils/host_platform.dart';

/// Window-manager bootstrap for desktop platforms.
///
/// Sets a sensible minimum size and hides the window until the first frame
/// renders to avoid the white flash that database users would never tolerate.
class DesktopWindow {
  DesktopWindow._();

  static const Size minSize = Size(1024, 720);
  static const Size defaultSize = Size(1440, 900);
  static const double _pictureInPictureMinBoardEdge = 300;
  static const double _pictureInPictureHorizontalChrome = 56;
  static const double _pictureInPictureGameVerticalChrome = 124;
  static const double pictureInPictureControllerHeight = 40;
  static const double _pictureInPictureVerticalChrome =
      _pictureInPictureGameVerticalChrome + pictureInPictureControllerHeight;
  // PiP is a responsive game card rather than a square crop. The width
  // reserves the board, evaluation gauge, and compact horizontal padding;
  // the height reserves both player rows, their spacing, and the dedicated
  // Flutter controller row. Native title bars remain intentionally absent.
  // Users can freely resize either dimension and the board layout fits the
  // largest complete square into the remaining space.
  static const Size pictureInPictureMinSize = Size(
    _pictureInPictureMinBoardEdge + _pictureInPictureHorizontalChrome,
    _pictureInPictureMinBoardEdge + _pictureInPictureVerticalChrome,
  );
  // Start at the same compact size users can reach by resizing to the
  // minimum. The window remains freely resizable above this on every desktop
  // platform.
  static const Size pictureInPictureDefaultSize = pictureInPictureMinSize;
  static String get windowTitle => DesktopBuildIdentity.current.displayName;

  /// The displays [initialize] read, for the window-state restore that
  /// follows it at launch. Null when they could not be read.
  static List<DesktopDisplayArea>? startupDisplays;

  static Future<void> initialize({bool pictureInPicture = false}) async {
    if (!(hostIsMacOS || hostIsWindows || hostIsLinux)) {
      return;
    }
    WidgetsFlutterBinding.ensureInitialized();
    await windowManager.ensureInitialized();

    final displayGeometry = await _initialGeometryForCurrentDisplay(
      pictureInPicture: pictureInPicture,
    );
    final initialSize = displayGeometry.size;
    final desiredMinSize = pictureInPicture ? pictureInPictureMinSize : minSize;
    final effectiveMinSize = effectiveMinimumWindowSize(
      desiredMinimumSize: desiredMinSize,
      fittedSize: initialSize,
    );

    // The main window is centred on the chosen display in the ready callback;
    // window_manager's own centring picks the display by comparing the cursor
    // with per-monitor logical rects, which disagree on mixed-DPI Windows.
    final centeredBounds = displayGeometry.centeredBounds;
    final options = WindowOptions(
      size: initialSize,
      minimumSize: effectiveMinSize,
      center: !pictureInPicture && centeredBounds == null,
      alwaysOnTop: pictureInPicture ? true : null,
      fullScreen: pictureInPicture ? false : null,
      title: windowTitle,
      backgroundColor:
          ((await readThemeMode()).resolvesToLight
                  ? ChessColors.light
                  : ChessColors.dark)
              .background,
      skipTaskbar: pictureInPicture,
      // PiP becomes truly frameless in the ready callback. Passing a title
      // style here would restore native framing after setAsFrameless().
      titleBarStyle: pictureInPicture ? null : TitleBarStyle.hidden,
      windowButtonVisibility: pictureInPicture ? false : hostIsMacOS,
    );

    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.setTitle(windowTitle);
      if (pictureInPicture) {
        await windowManager.setAsFrameless();
        // Native close accelerators (Cmd/Ctrl+W, task switcher close) must
        // never enter the primary application's shutdown path. The PiP frame
        // intercepts that event and hides its own multi-window controller.
        await windowManager.setPreventClose(true);
        final visibleBounds = displayGeometry.visibleBounds;
        if (visibleBounds != null) {
          await windowManager.setBounds(
            pictureInPictureRectForVisibleBounds(
              size: initialSize,
              visibleBounds: visibleBounds,
            ),
          );
        } else {
          await windowManager.setAlignment(Alignment.topRight);
        }
        if (hostIsMacOS || hostIsWindows) {
          await windowManager.setMaximizable(false);
        }
      } else if (centeredBounds != null) {
        await windowManager.setBounds(centeredBounds);
      }
      await windowManager.show();
      await windowManager.focus();
    });
  }

  static Future<({Size size, Rect? visibleBounds, Rect? centeredBounds})>
  _initialGeometryForCurrentDisplay({required bool pictureInPicture}) async {
    final preferredSize =
        pictureInPicture ? pictureInPictureDefaultSize : defaultSize;
    final desiredMinSize = pictureInPicture ? pictureInPictureMinSize : minSize;
    try {
      final primaryDisplay = DesktopDisplayArea.fromDisplay(
        await screenRetriever.getPrimaryDisplay(),
      );
      final displays = [
        for (final display in await screenRetriever.getAllDisplays())
          DesktopDisplayArea.fromDisplay(display),
      ];
      if (displays.isNotEmpty) startupDisplays = displays;
      final cursorPosition = await screenRetriever.getCursorScreenPoint();
      final perMonitorScaling = desktopUsesPerMonitorScaling;
      final windowScale = windowManager.getDevicePixelRatio();
      final index = displayIndexForPoint(
        point: cursorPosition,
        windowScale: windowScale,
        displays: displays,
        perMonitorScaling: perMonitorScaling,
      );
      final currentDisplay = index < 0 ? primaryDisplay : displays[index];
      final visibleBounds = currentDisplay.visibleBounds;
      final size = fitWindowSizeToVisibleBounds(
        preferredSize: preferredSize,
        minimumSize: desiredMinSize,
        visibleBounds: visibleBounds,
      );
      return (
        size: size,
        // PiP placement keeps its existing top-right logic.
        visibleBounds: visibleBounds,
        centeredBounds:
            pictureInPicture
                ? null
                : windowBoundsForDisplayRect(
                  rect: Rect.fromCenter(
                    center: visibleBounds.center,
                    width: size.width,
                    height: size.height,
                  ),
                  display: currentDisplay,
                  windowScale: windowScale,
                  perMonitorScaling: perMonitorScaling,
                ),
      );
    } catch (_) {
      return (size: preferredSize, visibleBounds: null, centeredBounds: null);
    }
  }
}
