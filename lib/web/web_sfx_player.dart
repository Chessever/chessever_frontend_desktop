import 'dart:async';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:web/web.dart' as web;

/// Board sounds for the browser build.
///
/// Decoded sounds play through Web Audio, which starts them on the audio
/// thread the moment a piece lands: about 15 ms from drop to sound. An
/// `<audio>` element rewinds and restarts on the main thread, right when the
/// board is busy with the move, and took 50 to 70 ms. The elements still play
/// every sound that Web Audio cannot start right now: one that is not decoded
/// yet, or while the context is asleep, interrupted or stuck. A late sound is
/// better than none.
///
/// flutter_soloud's web build busy-waits on the main thread unless the page is
/// cross-origin isolated; every move sound froze the board for up to a second.
class WebSfxPlayer {
  /// A context without sound for this long is suspended, so an open tab does
  /// not keep the audio device busy. The next press wakes it again.
  static const Duration _idleBeforeSuspend = Duration(minutes: 1);

  /// A context that has not come back this long after a wake-up is replaced.
  static const Duration _stuckAfter = Duration(seconds: 1);

  /// How long a context may show the same clock before it counts as stuck:
  /// longer than the pause between two of its updates, shorter than a drag.
  static const Duration _clockGrace = Duration(milliseconds: 40);

  final Map<String, web.HTMLAudioElement> _elements = {};
  final Map<String, web.AudioBuffer> _buffers = {};
  final Set<String> _loading = {};
  web.AudioContext? _context;
  Timer? _idle;
  Timer? _rescue;

  /// The context's clock when it was last looked at, and when that was.
  double _clock = -1;
  DateTime _clockSeen = DateTime.fromMillisecondsSinceEpoch(0);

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
        _clock = -1;
      }
      if (context.state != 'running') {
        unawaited(context.resume().toDart.then((_) {}, onError: (Object _) {}));
        _replaceIfStuck(context);
      } else {
        // Note the clock at the press: by the drop it must have moved.
        _isLive(context);
      }
      _suspendWhenIdle();
      return context;
    } catch (_) {
      return null;
    }
  }

  /// Whether [context] is really producing sound. One whose output device went
  /// away can say `running` while its clock stands still.
  bool _isLive(web.AudioContext context) {
    if (context.state != 'running') return false;
    final now = DateTime.now();
    final clock = context.currentTime;
    if (clock != _clock) {
      _clock = clock;
      _clockSeen = now;
      return true;
    }
    return now.difference(_clockSeen) < _clockGrace;
  }

  void _replaceIfStuck(web.AudioContext context) {
    if (_rescue?.isActive ?? false) return;
    _rescue = Timer(_stuckAfter, () {
      if (!identical(context, _context) || _isLive(context)) return;
      // The next press starts a new one. Decoded sounds work in any context.
      _context = null;
      if (context.state == 'closed') return;
      unawaited(context.close().toDart.then((_) {}, onError: (Object _) {}));
    });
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
    final context = _context;
    if (buffer != null && context != null && _isLive(context)) {
      try {
        _start(context, buffer, level);
        _suspendWhenIdle();
        return;
      } catch (_) {
        // The element plays it.
      }
    }
    _playElement(assetPath, level);
    if (_gestured && context != null) {
      _wake();
      _replaceIfStuck(context);
    }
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
