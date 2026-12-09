import 'dart:async';

/// Reads the PGNs of finished games whose card rows came without one, a few
/// dozen games per request, so their cards can show the eval the PGN records
/// instead of running the engine.
///
/// The newest request leaves first: the cards built last are the ones on
/// screen when a scroll stops. Nothing leaves while [isHeld] (the list is
/// scrolling), and a request every caller [release]d before its batch left
/// is dropped, so a card that only flew past costs nothing.
class CardPgnBatcher {
  CardPgnBatcher({
    required this.fetch,
    required this.isHeld,
    this.batchSize = 24,
    this.maxConcurrentRequests = 2,
    this.delay = const Duration(milliseconds: 120),
  });

  /// The PGN of each id it finds. An id it leaves out has no PGN.
  final Future<Map<String, String?>> Function(List<String> gameIds) fetch;
  final bool Function() isHeld;
  final int batchSize;
  final int maxConcurrentRequests;
  final Duration delay;

  // Insertion order is request order; a repeated request moves to the end.
  final Map<String, _CardPgnRequest> _queued = {};
  final Map<String, _CardPgnRequest> _inFlight = {};
  Timer? _timer;
  int _running = 0;
  bool _disposed = false;

  /// The PGN of [gameId], or null when it has none. Pair every call with
  /// [release] once the caller no longer needs the answer.
  Future<String?> request(String gameId) {
    final flying = _inFlight[gameId];
    if (flying != null) return flying.completer.future;
    final entry = _queued.remove(gameId) ?? _CardPgnRequest();
    entry.holders++;
    _queued[gameId] = entry;
    _schedule();
    return entry.completer.future;
  }

  /// Drops [gameId] from the queue once no caller still waits for it. A batch
  /// already sent is left to land.
  void release(String gameId) {
    final entry = _queued[gameId];
    if (entry == null) return;
    entry.holders--;
    if (entry.holders <= 0) _queued.remove(gameId);
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    for (final entry in _queued.values) {
      if (!entry.completer.isCompleted) entry.completer.complete(null);
    }
    _queued.clear();
  }

  void _schedule() {
    if (_disposed || _timer != null || _queued.isEmpty) return;
    _timer = Timer(delay, _flush);
  }

  void _flush() {
    _timer = null;
    if (_disposed) return;
    if (isHeld()) {
      _schedule();
      return;
    }
    while (_running < maxConcurrentRequests && _queued.isNotEmpty) {
      final ids = _queued.keys.toList().reversed.take(batchSize).toList();
      final batch = {for (final id in ids) id: _queued.remove(id)!};
      _inFlight.addAll(batch);
      _running++;
      unawaited(_send(batch));
    }
  }

  Future<void> _send(Map<String, _CardPgnRequest> batch) async {
    try {
      final pgns = await fetch(batch.keys.toList(growable: false));
      for (final MapEntry(:key, :value) in batch.entries) {
        value.completer.complete(pgns[key]);
      }
    } catch (error, stack) {
      for (final entry in batch.values) {
        entry.completer.completeError(error, stack);
      }
    } finally {
      _running--;
      for (final MapEntry(:key, :value) in batch.entries) {
        if (identical(_inFlight[key], value)) _inFlight.remove(key);
      }
      _schedule();
    }
  }
}

class _CardPgnRequest {
  _CardPgnRequest() {
    // Its caller may be gone by the time a failed batch lands.
    completer.future.ignore();
  }

  final Completer<String?> completer = Completer<String?>();
  int holders = 0;
}
