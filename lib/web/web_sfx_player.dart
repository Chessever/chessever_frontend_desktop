import 'dart:async';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:web/web.dart' as web;

/// Board sounds for the browser build.
///
/// Decoded sounds play through Web Audio, which starts them on the audio
/// thread the moment a piece lands: about 15 ms from drop to sound. An
/// `<audio>` element rewinds and restarts on the main thread, right when the
/// board is busy with the move, and took 50 to 70 ms. The elements stay as the
/// fallback for a sound that is not decoded yet.
///
/// flutter_soloud's web build busy-waits on the main thread unless the page is
/// cross-origin isolated; every move sound froze the board for up to a second.
class WebSfxPlayer {
  /// A context without sound for this long is suspended, so an open tab does
  /// not keep the audio device busy. The next press wakes it again.
  static const Duration _idleBeforeSuspend = Duration(minutes: 1);

  /// A sound that could not start within this time is dropped: a late one
  /// belongs to a move long gone.
  static const Duration _maxWake = Duration(milliseconds: 250);

  final Map<String, web.HTMLAudioElement> _elements = {};
  final Map<String, web.AudioBuffer> _buffers = {};
  final Set<String> _loading = {};
  web.AudioContext? _context;
  Timer? _idle;

  /// Downloads and decodes [assetPaths] at the visitor's first press or key, so
  /// the first move plays without a delay. A browser plays no sound before
  /// that gesture anyway, and fetching them at startup (about 650 KB) only
  /// slowed the first load of every page, most of which show no board.
  void preload(Iterable<String> assetPaths) {
    // The latest set only: a theme changed before the first press replaces
    // the previous theme's sounds.
    _paths
      ..clear()
      ..addAll(assetPaths);
    if (_gestured) _loadAll();
    if (_listening) return;
    _listening = true;
    final listener =
        ((web.Event _) {
          final first = !_gestured;
          _gestured = true;
          // Only a gesture may start or wake a context, and by the time the
          // piece is dropped it is ready.
          _wake();
          if (first) _loadAll();
        }).toJS;
    final options = web.AddEventListenerOptions(capture: true, passive: true);
    web.window.addEventListener('pointerdown', listener, options);
    web.window.addEventListener('keydown', listener, options);
  }

  static bool _gestured = false;
  bool _listening = false;
  final List<String> _paths = [];

  void _loadAll() => _paths.toList(growable: false).forEach(_load);

  /// The running context, or one that is waking up. Null when the browser has
  /// no Web Audio.
  web.AudioContext? _wake() {
    try {
      var context = _context;
      if (context == null || context.state == 'closed') {
        context = _context = web.AudioContext(
          web.AudioContextOptions(latencyHint: 'interactive'.toJS),
        );
      }
      if (context.state != 'running') {
        unawaited(context.resume().toDart.then((_) {}, onError: (Object _) {}));
      }
      _suspendWhenIdle();
      return context;
    } catch (_) {
      return null;
    }
  }

  void _suspendWhenIdle() {
    _idle?.cancel();
    _idle = Timer(_idleBeforeSuspend, () {
      final context = _context;
      if (context == null || context.state != 'running') return;
      unawaited(context.suspend().toDart.then((_) {}, onError: (Object _) {}));
    });
  }

  Future<void> _load(String assetPath) async {
    if (_buffers.containsKey(assetPath) || !_loading.add(assetPath)) return;
    // The fallback loads from the same cached file.
    _element(assetPath);
    try {
      final context = _wake();
      if (context == null) return;
      final response =
          await web.window
              .fetch(ui_web.assetManager.getAssetUrl(assetPath).toJS)
              .toDart;
      if (!response.ok) return;
      final bytes = await response.arrayBuffer().toDart;
      _buffers[assetPath] = await context.decodeAudioData(bytes).toDart;
    } catch (_) {
      // The element plays this sound instead.
    } finally {
      _loading.remove(assetPath);
    }
  }

  void play(String assetPath, double volume) {
    final level = volume.clamp(0.0, 1.0).toDouble();
    final buffer = _buffers[assetPath];
    final context = buffer == null || !_gestured ? null : _wake();
    if (buffer == null || context == null) {
      _playElement(assetPath, level);
      return;
    }
    if (context.state == 'running') {
      _start(context, buffer, level);
      return;
    }
    // Asleep: a move that arrived on its own after a quiet while.
    final asked = DateTime.now();
    unawaited(
      context.resume().toDart.then((_) {
        if (DateTime.now().difference(asked) < _maxWake) {
          _start(context, buffer, level);
        }
      }, onError: (Object _) {}),
    );
  }

  void _start(web.AudioContext context, web.AudioBuffer buffer, double level) {
    final gain = context.createGain()..gain.value = level;
    gain.connect(context.destination);
    context.createBufferSource()
      ..buffer = buffer
      ..connect(gain)
      ..start();
  }

  void _playElement(String assetPath, double level) {
    final element =
        _element(assetPath)
          ..volume = level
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
