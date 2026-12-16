import 'dart:async';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:web/web.dart' as web;

/// Board sounds for the browser build, played through `<audio>` elements.
///
/// flutter_soloud's web build busy-waits on the main thread unless the page is
/// cross-origin isolated; every move sound froze the board for up to a second.
/// An audio element plays off the main thread and costs nothing between moves.
class WebSfxPlayer {
  final Map<String, web.HTMLAudioElement> _elements = {};

  /// Downloads [assetPaths] at the visitor's first press or key, so the first
  /// move plays without a delay. A browser plays no sound before that
  /// gesture anyway, and fetching them at startup (about 650 KB) only slowed
  /// the first load of every page, most of which show no board.
  void preload(Iterable<String> assetPaths) {
    final paths = assetPaths.toList(growable: false);
    if (_gestured) {
      paths.forEach(_element);
      return;
    }
    // The latest set only: a theme changed before the first press replaces
    // the previous theme's sounds.
    _pending
      ..clear()
      ..addAll(paths);
    if (_onGesture != null) return;
    final listener =
        ((web.Event _) {
          _gestured = true;
          _stopListening();
          _pending.forEach(_element);
          _pending.clear();
        }).toJS;
    _onGesture = listener;
    final options = web.AddEventListenerOptions(capture: true, passive: true);
    web.window.addEventListener('pointerdown', listener, options);
    web.window.addEventListener('keydown', listener, options);
  }

  static bool _gestured = false;
  final List<String> _pending = [];
  JSFunction? _onGesture;

  void _stopListening() {
    final listener = _onGesture;
    if (listener == null) return;
    final options = web.EventListenerOptions(capture: true);
    web.window.removeEventListener('pointerdown', listener, options);
    web.window.removeEventListener('keydown', listener, options);
    _onGesture = null;
  }

  void play(String assetPath, double volume) {
    final element =
        _element(assetPath)
          ..volume = volume.clamp(0.0, 1.0).toDouble()
          ..currentTime = 0;
    // Browsers refuse audio until the visitor has interacted with the page;
    // a refused sound is skipped rather than reported.
    unawaited(element.play().toDart.then((_) {}, onError: (Object _) {}));
  }

  web.HTMLAudioElement _element(String assetPath) => _elements.putIfAbsent(
    assetPath,
    () =>
        web.HTMLAudioElement()
          ..preload = 'auto'
          ..src = ui_web.assetManager.getAssetUrl(assetPath),
  );
}
