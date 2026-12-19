import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/desktop_board_window_payload.dart';
import 'package:chessever/desktop/services/desktop_window.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/appearance.dart';
import 'package:chessever/desktop/state/board_picture_in_picture_mode.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/web/browser_picture_in_picture.dart';

typedef BrowserPictureInPictureOpener =
    Future<BrowserPictureInPictureWindow> Function({
      required double width,
      required double height,
      required String title,
      void Function()? onClosed,
    });

/// One open browser PiP window and the board drawn in it.
class WebPictureInPictureSession {
  WebPictureInPictureSession._({
    required this.window,
    required this.container,
    required this.tabId,
  });

  final BrowserPictureInPictureWindow window;

  /// The PiP board's own providers, as the desktop PiP window has its own
  /// engine: PiP mode there never collapses the page's board.
  final ProviderContainer container;

  final String tabId;

  /// One navigator per window, as on desktop; a fresh key per session so a
  /// closing window and a new one never share it.
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
}

/// The web build's picture in picture: the browser counterpart of the desktop
/// PiP child window (`DesktopBoardWindowService`, `desktop_board_window_app`).
///
/// The desktop app floats a second native window with its own engine and
/// talks to it over a channel. In the browser the window is a Document
/// Picture-in-Picture window holding a second Flutter view of this page
/// (`lib/web/browser_picture_in_picture_web.dart`); [WebPictureInPictureHost]
/// draws the session's board into it. Everything runs in one isolate, so the
/// desktop channel's calls become direct calls on this object.
class WebPictureInPicture {
  WebPictureInPicture({
    BrowserPictureInPictureOpener? openWindow,
    bool Function()? isSupported,
  }) : _openWindow = openWindow ?? openBrowserPictureInPictureWindow,
       _isSupported = isSupported ?? (() => browserPictureInPictureSupported);

  static final WebPictureInPicture instance = WebPictureInPicture();

  final BrowserPictureInPictureOpener _openWindow;
  final bool Function() _isSupported;

  ProviderSubscription<ThemeMode>? _appearance;
  ProviderContainer? _mainContainer;
  ProviderContainer Function()? _createContainer;
  void Function()? _onHidden;
  void Function(String gameId)? _onGameChanged;

  /// The open window, or null. [WebPictureInPictureHost] follows it.
  final ValueNotifier<WebPictureInPictureSession?> session =
      ValueNotifier<WebPictureInPictureSession?>(null);

  /// Called once by the web boot with the page's container and a factory for
  /// a PiP board's container (the page's overrides, as a detached window).
  void configure({
    required ProviderContainer mainContainer,
    required ProviderContainer Function() createContainer,
    void Function()? onHidden,
    void Function(String gameId)? onGameChanged,
  }) {
    _appearance?.close();
    _appearance = mainContainer.listen(themeModeProvider, (_, mode) {
      session.value?.container.read(themeModeProvider.notifier).mirror(mode);
    });
    _mainContainer = mainContainer;
    _createContainer = createContainer;
    _onHidden = onHidden;
    _onGameChanged = onGameChanged;
  }

  /// Whether the PiP control should be offered: a browser with Document
  /// Picture-in-Picture (Chrome, Edge) and a booted web shell.
  bool get isAvailable => _createContainer != null && _isSupported();

  bool get isOpen => session.value?.window.isOpen ?? false;

  /// Shows [payload]'s board in the PiP window, opening the window when none
  /// is open and replacing its game when one is.
  ///
  /// Opening needs the user's click: call it from the PiP control without
  /// awaiting anything slow first.
  Future<void> showOrReplace(DesktopBoardWindowPayload payload) async {
    final createContainer = _createContainer;
    if (createContainer == null) {
      throw StateError('Picture in picture is not set up in this build');
    }
    // Through JSON, exactly as the desktop PiP window receives it, so the
    // PiP board never shares mutable state with the page's board.
    final copy = DesktopBoardWindowPayload.decode(payload.encode());
    final args = copy.args;
    if (!copy.pictureInPicture || copy.kind != TabKind.board || args == null) {
      throw const FormatException('PiP needs a PiP board payload');
    }

    final current = session.value;
    if (current != null && current.window.isOpen) {
      openBoardGameTabFromContainer(
        current.container,
        args,
        reuseExisting: false,
        focus: true,
        replaceActive: true,
        admission: DesktopBoardAdmission.deferred,
      );
      current.window.setTitle(copy.title);
      return;
    }

    WebPictureInPictureSession? opened;
    var closedEarly = false;
    final window = await _openWindow(
      width: DesktopWindow.pictureInPictureDefaultSize.width,
      height: DesktopWindow.pictureInPictureDefaultSize.height,
      title: copy.title,
      onClosed: () {
        final closing = opened;
        if (closing == null) {
          closedEarly = true;
        } else {
          _handleClosed(closing);
        }
      },
    );
    if (closedEarly || !window.isOpen) {
      _onHidden?.call();
      return;
    }

    final ProviderContainer container;
    final String tabId;
    try {
      container = createContainer();
      container
          .read(themeModeProvider.notifier)
          .mirror(_mainContainer!.read(themeModeProvider));
      // The second document also paints while the Flutter view loads or resizes.
      container.listen(
        lightModeProvider,
        (_, light) => window.setLightMode(light),
        fireImmediately: true,
      );
      container.read(boardPictureInPictureModeProvider.notifier).state = true;
      tabId = openBoardGameTabFromContainer(
        container,
        args,
        reuseExisting: false,
        focus: true,
        // A hand-off from the page: the PiP board admits the game (or shows
        // its locked surface) itself, with no paywall in the small window.
        admission: DesktopBoardAdmission.deferred,
      );
      copy.restoreBoardSession(container, tabId);
    } catch (_) {
      await window.close();
      rethrow;
    }
    opened = WebPictureInPictureSession._(
      window: window,
      container: container,
      tabId: tabId,
    );
    session.value = opened;
  }

  /// Closes the window. The page learns through the window's own close.
  Future<void> close() async {
    final current = session.value;
    if (current == null) return;
    await current.window.close();
  }

  /// The PiP board moved to another game (next / previous live game).
  void reportGameChanged(String gameId) {
    final normalized = gameId.trim();
    if (normalized.isEmpty || !isOpen) return;
    _onGameChanged?.call(normalized);
  }

  /// "Return to main window": opens the PiP board's game in the page and
  /// brings the page forward. The caller closes the PiP window.
  bool restoreToMainWindow(String encodedBoardPayload) {
    final main = _mainContainer;
    if (main == null) return false;
    final payload = DesktopBoardWindowPayload.decode(encodedBoardPayload);
    final args = payload.args;
    if (payload.kind == TabKind.board && args != null) {
      openBoardGameTabFromContainer(
        main,
        args,
        reuseExisting: true,
        focus: true,
        admission: DesktopBoardAdmission.deferred,
      );
    }
    session.value?.window.focusOpener();
    return true;
  }

  void _handleClosed(WebPictureInPictureSession closing) {
    if (!identical(session.value, closing)) return;
    session.value = null;
    _disposeAfterUnmount(closing.container);
    _onHidden?.call();
  }

  /// The PiP widgets still read [container] until the next frame unmounts
  /// them, so it is disposed after that frame.
  static void _disposeAfterUnmount(ProviderContainer container) {
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) => container.dispose());
    binding.scheduleFrame();
  }
}
