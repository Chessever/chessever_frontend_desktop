import 'dart:async';
import 'dart:js_interop';
import 'dart:ui' as ui;

import 'package:web/web.dart' as web;

import 'package:chessever/web/browser_picture_in_picture_window.dart';
import 'package:chessever/web/web_appearance.dart';

export 'package:chessever/web/browser_picture_in_picture_window.dart';

// The browser half of the web build's picture in picture.
//
// Chrome and Edge (116+) can open an always-on-top window for a page through
// the Document Picture-in-Picture API. The window gets a bare host element and
// this page's Flutter engine draws a second view into it (`app.addView`), so
// the board inside is the same widgets, code and memory as the page. The
// page's own view stays the implicit one: nothing about the main app's boot
// changes. Browsers without the API keep the PiP control hidden.
//
// Three things the engine does not do for a view in another document are done
// here:
// - The engine reads keys from the page's window only. Keys pressed in the
//   PiP window are replayed on the page so its shortcuts work there.
// - A hidden page reports AppLifecycleState.hidden, which stops frames and
//   tears down live-game streams. The PiP window is the visible surface while
//   the page's tab is in the background, so the page's "hidden" is withheld
//   from Flutter while a PiP window is open and replayed when it closes.
// - The window resizes freely; the host element follows it.

@JS('documentPictureInPicture')
external _DocumentPictureInPicture? get _documentPictureInPicture;

extension type _DocumentPictureInPicture._(JSObject _) implements JSObject {
  external JSPromise<web.Window> requestWindow([_PipOptions options]);
}

extension type _PipOptions._(JSObject _) implements JSObject {
  external factory _PipOptions({int width, int height});
}

/// The engine's app object, left on the page by `web/flutter_bootstrap.js`.
/// Only it can add a view; `dart:ui_web` exposes views read-only.
@JS('__chesseverFlutterApp')
external _FlutterApp? get _flutterApp;

extension type _FlutterApp._(JSObject _) implements JSObject {
  external JSNumber addView(_AddViewOptions options);
  external JSAny? removeView(JSNumber viewId);
}

extension type _AddViewOptions._(JSObject _) implements JSObject {
  external factory _AddViewOptions({web.Element hostElement});
}

bool get browserPictureInPictureSupported =>
    _documentPictureInPicture != null && _flutterApp != null;

/// Opens the window and adds a Flutter view inside it.
///
/// Call it straight from the click (or key press) that asked for picture in
/// picture: the browser refuses without that user activation. [onClosed] runs
/// synchronously when the window goes away, before its view is removed, so
/// the caller can drop the widgets drawn into it.
Future<BrowserPictureInPictureWindow> openBrowserPictureInPictureWindow({
  required double width,
  required double height,
  required String title,
  void Function()? onClosed,
}) async {
  final api = _documentPictureInPicture;
  final app = _flutterApp;
  if (api == null || app == null) {
    throw UnsupportedError('This browser has no picture-in-picture window');
  }

  final web.Window pip =
      await api
          .requestWindow(
            _PipOptions(width: width.round(), height: height.round()),
          )
          .toDart;

  // From here the window is on screen; any failure must take it down too.
  try {
    final doc = pip.document;
    doc.title = title;
    applyPictureInPictureAppearance(
      doc,
      web.document.documentElement?.getAttribute('data-theme') == 'light',
    );
    final body = doc.body;
    if (body == null) throw StateError('The PiP window has no body');
    body.setAttribute(
      'style',
      'margin:0;padding:0;height:100%;overflow:hidden;'
          'background:inherit',
    );
    final host = doc.createElement('div') as web.HTMLDivElement;
    // Pixel sizes, set before the host joins the tree: Flutter measures it
    // with a ResizeObserver, and a host whose size is still resolving makes
    // that observer re-fire inside its own callback.
    host.setAttribute(
      'style',
      'display:block;position:absolute;left:0;top:0;'
          'width:${pip.innerWidth}px;height:${pip.innerHeight}px',
    );
    body.appendChild(host);

    final int viewId;
    try {
      viewId = app.addView(_AddViewOptions(hostElement: host)).toDartInt;
    } catch (e) {
      // Debug builds keep the engine's assert that addView needs multi-view
      // mode; release and profile builds (chessever.com) do not.
      throw StateError(
        'Flutter could not add the picture-in-picture view: $e. '
        'Debug web builds cannot; use a profile or release build.',
      );
    }
    return _WebPictureInPictureWindow._(
      viewId: viewId,
      window: pip,
      app: app,
      host: host,
      onClosed: onClosed,
    );
  } catch (_) {
    try {
      pip.close();
    } catch (_) {}
    rethrow;
  }
}

class _WebPictureInPictureWindow implements BrowserPictureInPictureWindow {
  _WebPictureInPictureWindow._({
    required this.viewId,
    required web.Window window,
    required _FlutterApp app,
    required web.HTMLElement host,
    required void Function()? onClosed,
  }) : _window = window,
       _app = app,
       _host = host,
       _onClosed = onClosed {
    _openWindows++;
    _PageVisibilityGuard.install();
    // Each listener is one kept JS function: a second `.toJS` of the same
    // tear-off is a different function and would never be removed.
    _window.addEventListener('pagehide', _onPageHideRef);
    _window.addEventListener('resize', _onResizeRef);
    _window.addEventListener('keydown', _onKeyRef, true.toJS);
    _window.addEventListener('keyup', _onKeyRef, true.toJS);
    _window.addEventListener('focus', _onFocusRef);
    _window.addEventListener('blur', _onBlurRef);
  }

  @override
  final int viewId;

  final web.Window _window;
  final _FlutterApp _app;
  final web.HTMLElement _host;
  final void Function()? _onClosed;
  final Completer<void> _closed = Completer<void>();
  bool _open = true;

  /// Keys replayed down and not yet up, code -> key. Released when the window
  /// loses focus or closes, or Flutter keeps them held and asserts on the
  /// next real press.
  final Map<String, String> _pressed = <String, String>{};

  late final JSFunction _onPageHideRef = _onPageHide.toJS;
  late final JSFunction _onResizeRef = _onResize.toJS;
  late final JSFunction _onKeyRef = _onKey.toJS;
  late final JSFunction _onFocusRef = _onFocus.toJS;
  late final JSFunction _onBlurRef = _onBlur.toJS;

  @override
  bool get isOpen => _open;

  @override
  Future<void> get closed => _closed.future;

  @override
  void setTitle(String title) {
    if (!_open) return;
    try {
      _window.document.title = title;
    } catch (_) {}
  }

  @override
  void setLightMode(bool light) {
    if (!_open) return;
    try {
      applyPictureInPictureAppearance(_window.document, light);
    } catch (_) {
      // The browser can close the document before delivering pagehide.
    }
  }

  @override
  void focusOpener() {
    try {
      web.window.focus();
    } catch (_) {}
  }

  @override
  Future<void> close() async {
    if (!_open) return;
    _teardown();
    try {
      _window.close();
    } catch (_) {}
  }

  void _onPageHide(web.Event _) => _teardown();

  void _onResize(web.Event _) {
    if (!_open) return;
    _host.style.width = '${_window.innerWidth}px';
    _host.style.height = '${_window.innerHeight}px';
  }

  void _onKey(web.Event event) {
    if (!_open) return;
    final key = event as web.KeyboardEvent;
    final body = web.document.body;
    if (body == null) return;
    if (key.type == 'keydown') {
      _pressed[key.code] = key.key;
    } else {
      _pressed.remove(key.code);
    }
    final notPrevented = body.dispatchEvent(
      web.KeyboardEvent(
        key.type,
        web.KeyboardEventInit(
          key: key.key,
          code: key.code,
          location: key.location,
          repeat: key.repeat,
          isComposing: key.isComposing,
          keyCode: key.keyCode,
          charCode: key.charCode,
          ctrlKey: key.ctrlKey,
          shiftKey: key.shiftKey,
          altKey: key.altKey,
          metaKey: key.metaKey,
          modifierAltGraph: key.getModifierState('AltGraph'),
          modifierCapsLock: key.getModifierState('CapsLock'),
          modifierNumLock: key.getModifierState('NumLock'),
          modifierScrollLock: key.getModifierState('ScrollLock'),
          bubbles: true,
          cancelable: true,
          composed: true,
        ),
      ),
    );
    // The engine prevents the default of a key the app handled; carry that
    // back so the PiP window does not also act on it.
    if (!notPrevented) event.preventDefault();
  }

  void _onFocus(web.Event _) {
    if (!_open) return;
    // Without this, replayed keys land on whatever the page focused last.
    ui.PlatformDispatcher.instance.requestViewFocusChange(
      viewId: viewId,
      state: ui.ViewFocusState.focused,
      direction: ui.ViewFocusDirection.forward,
    );
  }

  void _onBlur(web.Event _) {
    if (_open) _releasePressedKeys();
  }

  void _releasePressedKeys() {
    if (_pressed.isEmpty) return;
    // Copied first: a release can close this window and re-enter here.
    final held = Map<String, String>.of(_pressed);
    _pressed.clear();
    final body = web.document.body;
    if (body == null) return;
    held.forEach((code, key) {
      body.dispatchEvent(
        web.KeyboardEvent(
          'keyup',
          web.KeyboardEventInit(
            key: key,
            code: code,
            bubbles: true,
            cancelable: true,
            composed: true,
          ),
        ),
      );
    });
  }

  void _teardown() {
    if (!_open) return;
    _open = false;
    _releasePressedKeys();
    try {
      _window.removeEventListener('pagehide', _onPageHideRef);
      _window.removeEventListener('resize', _onResizeRef);
      _window.removeEventListener('keydown', _onKeyRef, true.toJS);
      _window.removeEventListener('keyup', _onKeyRef, true.toJS);
      _window.removeEventListener('focus', _onFocusRef);
      _window.removeEventListener('blur', _onBlurRef);
    } catch (_) {
      // The window can already be gone.
    }
    // The widgets drawn into the view go first, then the view.
    try {
      _onClosed?.call();
    } catch (_) {}
    try {
      _app.removeView(viewId.toJS);
    } catch (_) {
      // Already removed, or never finished being added.
    }
    _openWindows--;
    _PageVisibilityGuard.replayIfHidden();
    if (!_closed.isCompleted) _closed.complete();
  }
}

int _openWindows = 0;

/// Withholds the page's "hidden" from Flutter while a PiP window is open.
///
/// The engine turns `visibilitychange` to hidden into
/// AppLifecycleState.hidden: frames stop and live-game streams close
/// (`liveGameStreamingLifecycleProvider`). With a PiP window open the tab is
/// hidden exactly when the PiP board is the one the reader is watching, and
/// Chromium keeps running the page's animation frames for it, so the page is
/// treated as still visible until the window closes.
///
/// The listener is a capture listener on `window`, installed on the first
/// PiP open (after the engine and the app's own listeners), and stops the
/// event before it reaches `document`, where the engine listens. Listeners
/// registered earlier on `window` in the capture phase still run (the web
/// file system's flush-on-hide does).
abstract final class _PageVisibilityGuard {
  static bool _installed = false;
  static bool _withheld = false;

  static void install() {
    if (_installed) return;
    _installed = true;
    web.window.addEventListener(
      'visibilitychange',
      _onVisibilityChange.toJS,
      web.AddEventListenerOptions(capture: true),
    );
  }

  static void _onVisibilityChange(web.Event event) {
    if (_openWindows <= 0) return;
    if (web.document.visibilityState != 'hidden') {
      _withheld = false;
      return;
    }
    _withheld = true;
    event.stopImmediatePropagation();
  }

  /// After the last window closes, tells Flutter the page is hidden if it
  /// still is.
  static void replayIfHidden() {
    if (_openWindows > 0 || !_withheld) return;
    _withheld = false;
    if (web.document.visibilityState != 'hidden') return;
    web.document.dispatchEvent(web.Event('visibilitychange'));
  }
}
