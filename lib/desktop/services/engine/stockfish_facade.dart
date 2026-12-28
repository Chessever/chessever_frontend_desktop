import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:chessever/web/shims/stockfish_upstream.dart' as upstream;

import 'package:chessever/desktop/services/engine/uci_engine.dart';
import 'package:chessever/utils/host_platform.dart';

// Re-export the upstream enum so call-sites can use `StockfishState.ready`
// regardless of which backend is active. The values match across mobile/desktop.
export 'package:chessever/web/shims/stockfish_upstream.dart'
    show StockfishState;

/// Readiness ceiling for a desktop cold start.
///
/// This covers first-run extraction and Windows antivirus inspection before
/// the UCI handshake begins. It does not delay a healthy start: callers return
/// as soon as the state changes to [upstream.StockfishState.ready].
const desktopStockfishColdStartTimeout = Duration(seconds: 30);

/// Drop-in replacement for `package:stockfish`'s `Stockfish` class.
///
/// On Android/iOS this delegates to the upstream FFI-based engine. On macOS,
/// Windows, and Linux the upstream package has no native libs, so we spawn a
/// Stockfish binary as a subprocess and drive it over UCI/stdio. The public
/// surface (`state`, `stdout`, `stdin`, `dispose`) matches the upstream
/// class exactly, which lets `StockfishSingleton` stay shared between
/// platforms unchanged.
class Stockfish {
  Stockfish._desktop();
  Stockfish._mobile(upstream.Stockfish backend) : _upstream = backend {
    backend.state.addListener(_forwardUpstreamState);
    _upstreamSub = backend.stdout.listen(
      _stdoutController.add,
      onError: _stdoutController.addError,
    );
  }

  static Stockfish? _instance;
  static bool _desktopEngineUnavailable = false;

  static bool get desktopEngineUnavailable => _desktopEngineUnavailable;

  static void resetDesktopEngineAvailabilityForRetry() {
    _desktopEngineUnavailable = false;
  }

  // --- desktop backend ---
  final _state = ValueNotifier<upstream.StockfishState>(
    upstream.StockfishState.starting,
  );
  final _stdoutController = StreamController<String>.broadcast();
  UciEngine? _engine;
  StreamSubscription<String>? _engineSub;

  // --- mobile backend ---
  upstream.Stockfish? _upstream;
  StreamSubscription<String>? _upstreamSub;

  bool _disposed = false;
  bool _isDesktop = false;

  /// Mirrors the upstream factory: only one live instance at a time.
  factory Stockfish() {
    if (_instance != null) {
      throw StateError('Multiple instances are not supported, yet.');
    }

    final useDesktopBackend = hostIsMacOS || hostIsWindows || hostIsLinux;

    if (useDesktopBackend) {
      final s = Stockfish._desktop();
      s._isDesktop = true;
      _instance = s;
      // Fire-and-forget: state transitions to ready/error via the notifier.
      unawaited(s._initDesktop());
      return s;
    }

    final s = Stockfish._mobile(upstream.Stockfish());
    _instance = s;
    return s;
  }

  @visibleForTesting
  static Future<UciEngine?> Function() openEngine = _openBundledEngine;

  static Future<UciEngine?> _openBundledEngine() async {
    final binaryPath = await findStockfishBinary();
    return binaryPath == null ? null : UciEngine.spawn(binaryPath);
  }

  Future<void> _initDesktop() async {
    try {
      final engine = await openEngine();
      if (engine == null) {
        _desktopEngineUnavailable = true;
        if (kDebugMode) {
          debugPrint(
            '⚠️ Stockfish facade: no engine binary found. '
            'Bundle one under assets/engine/ or install via brew/PATH.',
          );
        }
        if (!_disposed) _state.value = upstream.StockfishState.error;
        return;
      }

      if (_disposed) {
        await engine.dispose();
        return;
      }

      // Forward stdout to subscribers BEFORE the UCI handshake so the singleton
      // can attach a `readyok` listener at any time.
      _engineSub = engine.lines.listen(
        _stdoutController.add,
        onError: _stdoutController.addError,
      );
      _engine = engine;

      // Threads and MultiPV follow from the singleton once the engine is ready.
      final ok = await engine.initialize(multiPv: 1);

      if (_disposed) {
        await engine.dispose();
        return;
      }

      _state.value =
          ok ? upstream.StockfishState.ready : upstream.StockfishState.error;
    } catch (e, st) {
      if (kDebugMode) {
        debugPrint('⚠️ Stockfish facade init failed: $e');
        debugPrint('$st');
      }
      if (!_disposed) _state.value = upstream.StockfishState.error;
    }
  }

  void _forwardUpstreamState() {
    if (_upstream != null) {
      _state.value = _upstream!.state.value;
    }
  }

  /// Same shape as upstream: a `ValueListenable` that flips through
  /// starting → ready → disposed/error.
  ValueListenable<upstream.StockfishState> get state => _state;

  /// Same shape as upstream: every line of engine stdout, broadcast.
  Stream<String> get stdout => _stdoutController.stream;

  /// Same shape as upstream: throws if the engine isn't ready.
  set stdin(String line) {
    final stateValue = _state.value;
    if (stateValue != upstream.StockfishState.ready) {
      throw StateError('Stockfish is not ready ($stateValue)');
    }
    if (_isDesktop) {
      _engine?.send(line);
    } else {
      _upstream!.stdin = line;
    }
  }

  /// Same shape as upstream: signals the engine to quit.
  void dispose() {
    if (_disposed) return;
    _disposed = true;

    if (_isDesktop) {
      final engine = _engine;
      _engine = null;
      if (engine != null) {
        try {
          engine.send('stop');
        } catch (_) {}
        try {
          engine.send('quit');
        } catch (_) {}
        unawaited(engine.dispose());
      }
      unawaited(_engineSub?.cancel());
      _engineSub = null;
      if (!_stdoutController.isClosed) {
        unawaited(_stdoutController.close());
      }
      _state.value = upstream.StockfishState.disposed;
    } else {
      try {
        _upstream!.state.removeListener(_forwardUpstreamState);
      } catch (_) {}
      unawaited(_upstreamSub?.cancel());
      _upstreamSub = null;
      try {
        _upstream!.dispose();
      } catch (_) {}
      _state.value = upstream.StockfishState.disposed;
    }

    _instance = null;
  }
}
