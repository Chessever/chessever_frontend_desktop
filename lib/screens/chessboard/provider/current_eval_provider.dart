import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/repository/local_storage/local_eval/local_eval_cache.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';

import 'package:chessever/repository/supabase/evals/persist_cloud_eval.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart' show FutureProvider, Ref;
import 'stockfish_singleton.dart';

/// Parameters for cascade eval with configurable multiPV and priority
class CascadeEvalParams {
  final String fen;
  final int multiPV;
  final bool
  isCurrentPosition; // Priority flag for user's currently viewed position

  const CascadeEvalParams({
    required this.fen,
    this.multiPV = 3,
    this.isCurrentPosition = false,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CascadeEvalParams &&
          other.fen == fen &&
          other.multiPV == multiPV &&
          other.isCurrentPosition == isCurrentPosition;

  @override
  int get hashCode => Object.hash(fen, multiPV, isCurrentPosition);
}

const int _editorEngineDepth = 12;
const int boardEvalSufficientDepth = 20;
const Duration _localEvalLookupTimeout = Duration(milliseconds: 120);
const Duration _gameCardEvalKeepAliveDuration = Duration(seconds: 4);

/// Per-position eval tracing is opt-in: a scrolling card grid produced >1,300
/// synchronous console writes per minute, and `debugPrint` also writes in
/// release builds (including the web console). Enable with
/// --dart-define=CHESSEVER_EVAL_TRACE=true.
const bool _evalTraceEnabled = bool.fromEnvironment('CHESSEVER_EVAL_TRACE');

void _keepGameCardEvalAliveBriefly(Ref ref) {
  final link = ref.keepAlive();
  final timer = Timer(_gameCardEvalKeepAliveDuration, link.close);
  ref.onDispose(timer.cancel);
}

bool _shouldPersistEditorEval(CloudEval eval) {
  return eval.depth >= _editorEngineDepth && eval.pvs.isNotEmpty;
}

Future<CloudEval?> _readLocalEvalFast({
  required LocalEvalCache local,
  required String fen,
  required int multiPV,
  required String sourceTag,
  int minDepth = 0,
  bool acceptCpOnly = false,
}) async {
  try {
    final cached = await local
        .fetch(fen, multiPV: multiPV, minDepth: minDepth)
        .timeout(_localEvalLookupTimeout, onTimeout: () => null);
    if (cached != null &&
        _isValidEvaluation(cached, acceptCpOnly: acceptCpOnly)) {
      if (_evalTraceEnabled) {
        final cp = cached.pvs.isNotEmpty ? cached.pvs.first.cp : 0;
        debugPrint('EVAL SOURCE ($sourceTag): LOCAL CACHE fen=$fen cp=$cp');
      }
      return cached;
    }
  } catch (e) {
    if (kDebugMode) debugPrint('$sourceTag: local eval cache error: $e');
  }
  return null;
}

CloudEval _emptyCloudEval(String fen, {required int multiPV}) {
  return CloudEval(
    fen: fen,
    knodes: 0,
    depth: 0,
    pvs: const [],
    requestedMultiPv: multiPV,
  );
}

bool _isMatePv(Pv pv) {
  return pv.isMate || pv.mate != null || pv.cp.abs() >= 100000;
}

bool cloudEvalSkipsBoardStockfish(CloudEval eval) {
  if (eval.pvs.isEmpty) return false;
  // We must have actual moves to show in the UI; evaluation alone is not enough.
  if (eval.pvs.first.moves.trim().isEmpty) return false;
  return _isMatePv(eval.pvs.first) || eval.depth >= boardEvalSufficientDepth;
}

void _saveLocally(LocalEvalCache local, String fen, CloudEval eval) {
  unawaited(
    local
        .save(fen, eval, multiPV: eval.requestedMultiPv ?? eval.pvs.length)
        .catchError((Object e) {
          if (kDebugMode) debugPrint('local eval save failed for $fen: $e');
        }),
  );
}

/// Server lookup for interactive boards. It races the board's own engine,
/// so it gives up after 600 ms; a board that misses runs Stockfish.
Future<CloudEval?> _readGamebaseEvalFast({
  required GamebaseRepository gamebase,
  required LocalEvalCache local,
  required PersistCloudEval persist,
  required String fen,
  required String sourceTag,
  bool acceptCpOnly = false,
}) async {
  try {
    final gamebaseEval = await gamebase
        .getEvalByFen(fen)
        .timeout(const Duration(milliseconds: 600), onTimeout: () => null);

    if (gamebaseEval != null &&
        _isValidEvaluation(gamebaseEval, acceptCpOnly: acceptCpOnly)) {
      if (_evalTraceEnabled) {
        final cp = gamebaseEval.pvs.isNotEmpty ? gamebaseEval.pvs.first.cp : 0;
        debugPrint(
          'EVAL SOURCE ($sourceTag): GAMEBASE fen=$fen cp=$cp '
          'depth=${gamebaseEval.depth}',
        );
      }
      _saveLocally(local, fen, gamebaseEval);
      return gamebaseEval;
    }
  } catch (e) {
    if (kDebugMode) debugPrint('$sourceTag: Gamebase eval error: $e');
  }
  if (_evalTraceEnabled) {
    debugPrint('EVAL SOURCE ($sourceTag): GAMEBASE MISS fen=$fen');
  }
  return null;
}

/// Helper function to validate if an evaluation makes sense.
///
/// Board PV surfaces need principal-variation moves. Game-card eval bars only
/// need the numeric cp/mate score, so they can use cp-only Gamebase rows.
bool _isValidEvaluation(CloudEval cloud, {bool acceptCpOnly = false}) {
  if (cloud.pvs.isEmpty) return false;

  final firstPv = cloud.pvs.first;

  // Accept mate scores (high cp values >= 100000 are mate scores)
  if (firstPv.cp.abs() >= 100000) {
    return true;
  }

  // Accept any evaluation with moves (including 0.0 - balanced positions are valid)
  if (firstPv.moves.isNotEmpty) return true;

  if (acceptCpOnly && (cloud.depth > 0 || cloud.knodes > 0)) {
    return true;
  }

  return false;
}

/// SEQUENTIAL cache-only cascade: local → Gamebase.
/// Used for board evaluation - Stockfish is managed by the board notifier.
/// Uses autoDispose to cancel evaluations when switching games
final cascadeEvalProviderForBoard = FutureProvider.family.autoDispose<
  CloudEval,
  CascadeEvalParams
>((ref, params) async {
  final fen = params.fen;
  final multiPV = params.multiPV;
  final local = ref.watch(localEvalCacheProvider);
  final persist = ref.watch(persistCloudEvalProvider);
  final gamebase = ref.read(gamebaseRepositoryProvider);

  if (fen.isEmpty) {
    return _emptyCloudEval(fen, multiPV: multiPV);
  }

  final cachedLocal = await _readLocalEvalFast(
    local: local,
    fen: fen,
    multiPV: multiPV,
    sourceTag: 'board',
  );
  if (cachedLocal != null) {
    return cachedLocal;
  }
  final gamebaseEval = await _readGamebaseEvalFast(
    gamebase: gamebase,
    local: local,
    persist: persist,
    fen: fen,
    sourceTag: 'board',
  );
  if (gamebaseEval != null) {
    return gamebaseEval;
  }

  // Empty on a miss: the board notifier runs Stockfish itself, so this
  // provider never starts a second engine job for the same position.
  return _emptyCloudEval(fen, multiPV: multiPV);
});

// ---------------------------------------------------------------------------
// Game cards: the local cache and the server, never Stockfish.
//
// Local Stockfish runs only inside interactive boards (the analysis board,
// the board editor, the explorer, Play). A card that scrolls past must not
// queue an engine search: on the web that search shares the CPU with
// scrolling, and on desktop it competes with the board the user is studying.
// Cards read the local eval cache and Gamebase's GET /api/eval (positions the
// server has analysed), and show no score when neither has one.
// ---------------------------------------------------------------------------

/// How long a card waits for the server before showing no score. The request
/// keeps running after that; its answer is kept and the card picks it up.
const Duration _cardServerWait = Duration(seconds: 5);

/// A position the server has no eval for is not asked about again for this
/// long, so cards scrolling back and forth do not re-request every remount.
/// Failures (offline, timeouts) are remembered the same way: a card retries
/// after the window instead of hammering a server that is not answering.
const Duration _cardServerMissTtl = Duration(seconds: 90);
const int _cardMemoryLimit = 2048;

/// The clock the miss window reads. Tests replace it to move time forward.
@visibleForTesting
DateTime Function() gameCardEvalClock = DateTime.now;

/// The server and cache key for a position: board, side to move, castling and
/// en passant. Move clocks do not change an evaluation.
String _cardEvalKey(String fen) {
  final parts = fen.trim().split(RegExp(r'\s+'));
  return parts.length < 4 ? fen.trim() : parts.take(4).join(' ');
}

/// Shared by every game-card eval read: one server request per position at a
/// time, recent answers kept in memory (no SQLite query on remount), recent
/// misses not re-requested.
final class _CardServerEvals {
  final LinkedHashMap<String, CloudEval> _hits = LinkedHashMap();
  final LinkedHashMap<String, DateTime> _missUntil = LinkedHashMap();
  final Map<String, Future<CloudEval?>> _inFlight = {};

  CloudEval? remembered(String key) {
    final hit = _hits.remove(key);
    if (hit != null) _hits[key] = hit; // most recently used last
    return hit;
  }

  void remember(String key, CloudEval eval) {
    _hits.remove(key);
    _hits[key] = eval;
    _missUntil.remove(key);
    if (_hits.length > _cardMemoryLimit) _hits.remove(_hits.keys.first);
  }

  /// How long until [key] may be asked about again, or null if it may now.
  Duration? missWindowLeft(String key) {
    final until = _missUntil[key];
    if (until == null) return null;
    final left = until.difference(gameCardEvalClock());
    if (left > Duration.zero) return left;
    _missUntil.remove(key);
    return null;
  }

  /// Joins the request already running for [key], or starts one.
  Future<CloudEval?> fetch({
    required String key,
    required String fen,
    required GamebaseRepository gamebase,
    required LocalEvalCache local,
  }) {
    final running = _inFlight[key];
    if (running != null) return running;
    final request = _request(key, fen, gamebase, local);
    _inFlight[key] = request;
    return request.whenComplete(() => _inFlight.remove(key));
  }

  Future<CloudEval?> _request(
    String key,
    String fen,
    GamebaseRepository gamebase,
    LocalEvalCache local,
  ) async {
    CloudEval? eval;
    try {
      // The repository's Dio client bounds the request (connect and receive
      // timeouts), so a dead connection cannot hold this slot forever.
      eval = await gamebase.getEvalByFen(fen);
    } catch (e) {
      if (kDebugMode) debugPrint('gameCard: Gamebase eval error: $e');
    }
    if (eval != null && _isValidEvaluation(eval, acceptCpOnly: true)) {
      if (_evalTraceEnabled) {
        debugPrint('EVAL SOURCE (gameCard): GAMEBASE fen=$fen');
      }
      remember(key, eval);
      _saveLocally(local, fen, eval);
      return eval;
    }
    _missUntil.remove(key);
    _missUntil[key] = gameCardEvalClock().add(_cardServerMissTtl);
    if (_missUntil.length > _cardMemoryLimit) {
      _missUntil.remove(_missUntil.keys.first);
    }
    return null;
  }

  void clear() {
    _hits.clear();
    _missUntil.clear();
    _inFlight.clear();
  }
}

final _CardServerEvals _cardServerEvals = _CardServerEvals();

/// Forgets remembered card evals and misses. Tests only.
@visibleForTesting
void resetGameCardEvalMemory() => _cardServerEvals.clear();

Future<CloudEval?> _readCardLocally(
  LocalEvalCache local,
  String fen,
  String key,
) async {
  final remembered = _cardServerEvals.remembered(key);
  if (remembered != null) return remembered;
  final cached = await _readLocalEvalFast(
    local: local,
    fen: fen,
    multiPV: 1,
    sourceTag: 'gameCard',
    acceptCpOnly: true,
  );
  if (cached != null) _cardServerEvals.remember(key, cached);
  return cached;
}

/// Asks again once [after] has passed, for as long as the card is mounted. The
/// server may analyse a live position a little after it is played; without
/// this a card that stays on screen would never show that eval. The timer
/// belongs to the card and is cancelled when it goes away.
void _recheckLater(Ref ref, Duration after) {
  final timer = Timer(after, ref.invalidateSelf);
  ref.onDispose(timer.cancel);
}

/// Evaluation for a settled, visible game card or preview: memory, then the
/// local eval cache, then the server. Never starts Stockfish.
///
/// Stays alive for a few seconds after its card scrolls away, so scrolling
/// back does not ask again. A position with no eval is asked about again
/// every [_cardServerMissTtl] while its card stays on screen.
final gameCardEvalProvider = FutureProvider.family
    .autoDispose<CloudEval, String>((ref, fen) async {
      _keepGameCardEvalAliveBriefly(ref);
      if (fen.isEmpty) return _emptyCloudEval(fen, multiPV: 1);

      final local = ref.watch(localEvalCacheProvider);
      final gamebase = ref.read(gamebaseRepositoryProvider);
      var disposed = false;
      ref.onDispose(() => disposed = true);

      final key = _cardEvalKey(fen);
      final known = await _readCardLocally(local, fen, key);
      if (known != null) return known;
      // Gone while reading the cache: schedule nothing on a dead provider.
      if (disposed) return _emptyCloudEval(fen, multiPV: 1);
      final missLeft = _cardServerEvals.missWindowLeft(key);
      if (missLeft != null) {
        _recheckLater(ref, missLeft);
        return _emptyCloudEval(fen, multiPV: 1);
      }

      final request = _cardServerEvals.fetch(
        key: key,
        fen: fen,
        gamebase: gamebase,
        local: local,
      );
      // Wait a while for the server, then show no score. The wait is a timer
      // owned by this card, cancelled when the card goes away, so a card that
      // scrolled off leaves nothing scheduled behind it.
      final answer = Completer<CloudEval?>();
      final wait = Timer(_cardServerWait, () {
        if (!answer.isCompleted) answer.complete(null);
      });
      ref.onDispose(wait.cancel);
      unawaited(
        request.then((value) {
          if (!answer.isCompleted) {
            wait.cancel();
            answer.complete(value);
          } else if (value != null && !disposed) {
            // A slow answer is still worth showing: rebuild once it lands
            // (the next run finds it in memory).
            ref.invalidateSelf();
          }
        }),
      );
      final server = await answer.future;
      if (server != null) return server;
      if (!disposed) _recheckLater(ref, _cardServerMissTtl);
      return _emptyCloudEval(fen, multiPV: 1);
    });

/// Evaluation for a card that may not touch the network right now: a feed
/// that is scrolling, or a tab that is hidden. Memory and the local eval cache
/// only. The card switches to [gameCardEvalProvider] once it settles, which is
/// what fetches a position this one could not find.
final gameCardEvalLocalOnlyProvider = FutureProvider.family
    .autoDispose<CloudEval, String>((ref, fen) async {
      _keepGameCardEvalAliveBriefly(ref);
      if (fen.isEmpty) return _emptyCloudEval(fen, multiPV: 1);
      final local = ref.watch(localEvalCacheProvider);
      final key = _cardEvalKey(fen);
      return await _readCardLocally(local, fen, key) ??
          _emptyCloudEval(fen, multiPV: 1);
    });

// ---------------------------------------------------------------------------
// Board editor: an interactive board, so it may run the engine.
// ---------------------------------------------------------------------------

/// Evaluation for the position being set up in the board editor: local cache,
/// then the server, then a short local Stockfish search at the user's current
/// position priority. Interactive boards only; cards use [gameCardEvalProvider].
final boardEditorEvalProvider = FutureProvider.family
    .autoDispose<CloudEval, String>((ref, fen) async {
      final local = ref.watch(localEvalCacheProvider);
      final persist = ref.watch(persistCloudEvalProvider);
      final gamebase = ref.read(gamebaseRepositoryProvider);

      if (fen.isEmpty) {
        return _emptyCloudEval(fen, multiPV: 1);
      }

      const multiPV = 1;
      final cachedLocal = await _readLocalEvalFast(
        local: local,
        fen: fen,
        multiPV: multiPV,
        sourceTag: 'boardEditor',
        acceptCpOnly: true,
      );
      if (cachedLocal != null) {
        return cachedLocal;
      }
      final gamebaseEval = await _readGamebaseEvalFast(
        gamebase: gamebase,
        local: local,
        persist: persist,
        fen: fen,
        sourceTag: 'boardEditor',
        acceptCpOnly: true,
      );
      if (gamebaseEval != null) {
        return gamebaseEval;
      }

      try {
        final sfEval = await StockfishSingleton().evaluatePosition(
          fen,
          depth: _editorEngineDepth,
          multiPV: multiPV,
          isCurrentPosition: true,
          allowCache: true,
        );

        if (sfEval.pvs.isEmpty || sfEval.pvs.first.moves.isEmpty) {
          return _emptyCloudEval(fen, multiPV: multiPV);
        }

        final cloudFromSf = CloudEval(
          fen: fen,
          knodes: sfEval.knodes,
          depth: sfEval.depth,
          pvs: sfEval.pvs,
          requestedMultiPv: multiPV,
        );
        if (_evalTraceEnabled) {
          debugPrint(
            'EVAL SOURCE (boardEditor): STOCKFISH fen=$fen '
            'depth=${cloudFromSf.depth}',
          );
        }
        if (_shouldPersistEditorEval(cloudFromSf)) {
          _saveLocally(local, fen, cloudFromSf);
        }
        return cloudFromSf;
      } catch (e) {
        if (kDebugMode) debugPrint('boardEditor: Stockfish error for $fen: $e');
        return _emptyCloudEval(fen, multiPV: multiPV);
      }
    });
