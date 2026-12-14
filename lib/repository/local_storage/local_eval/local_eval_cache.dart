import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hooks_riverpod/hooks_riverpod.dart';

final localEvalCacheProvider = AutoDisposeProvider<LocalEvalCache>(
  (ref) => LocalEvalCache(ref),
);

class LocalEvalCache {
  LocalEvalCache(this.ref);

  final Ref ref;

  static const _cacheKeyPrefix = 'cloud_eval_';
  static const _versionKey = 'cloud_eval_version';
  static const _currentVersion = 13; // v13: Depth-aware cache keys
  /// Prevents concurrent version check/clear operations
  static Completer<void>? _versionCheckCompleter;
  static bool _versionVerified = false;

  /// Bounded in-memory LRU cache keyed by FEN. Eliminates repeated SQLite /
  /// IndexedDB round-trips when scrolling game cards back and forth and lets
  /// scroll-gated cards render cached evals synchronously with zero DB I/O.
  static final LinkedHashMap<String, List<CloudEval>> _memoryCache =
      LinkedHashMap<String, List<CloudEval>>();
  static const int _maxMemoryEntries = 1024;

  @visibleForTesting
  static void clearMemoryCache() => _memoryCache.clear();

  static void _putMemory(String fen, CloudEval eval) {
    if (fen.isEmpty || eval.pvs.isEmpty) return;
    final normalized =
        eval.requestedMultiPv == null
            ? CloudEval(
              fen: eval.fen,
              knodes: eval.knodes,
              depth: eval.depth,
              pvs: eval.pvs,
              requestedMultiPv: eval.pvs.length,
            )
            : eval;
    final existing = _memoryCache.remove(fen);
    final list = existing != null ? List<CloudEval>.of(existing) : <CloudEval>[];
    final pvKey = normalized.requestedMultiPv ?? normalized.pvs.length;
    final idx = list.indexWhere(
      (e) => (e.requestedMultiPv ?? e.pvs.length) == pvKey,
    );
    if (idx >= 0) {
      if (normalized.depth >= list[idx].depth) {
        list[idx] = normalized;
      }
    } else {
      list.add(normalized);
    }
    _memoryCache[fen] = list;
    while (_memoryCache.length > _maxMemoryEntries) {
      _memoryCache.remove(_memoryCache.keys.first);
    }
  }

  /// Synchronous in-memory lookup. Returns null on miss without touching SQLite.
  CloudEval? peekMemory(String fen, {int? multiPV, int minDepth = 0}) {
    if (fen.isEmpty) return null;
    final list = _memoryCache.remove(fen);
    if (list == null) return null;
    _memoryCache[fen] = list;
    final desired = multiPV ?? 0;
    CloudEval? bestEval;
    for (final eval in list) {
      if (eval.pvs.isEmpty || eval.depth < minDepth) continue;
      if (desired > 0 && _effectiveMultiPv(eval) < desired) continue;
      if (bestEval == null || _isCandidateBetter(eval, bestEval)) {
        bestEval = eval;
      }
    }
    if (bestEval == null) return null;
    return _adaptForDesiredMultiPv(bestEval, desired);
  }

  CloudEval _adaptForDesiredMultiPv(CloudEval bestEval, int desired) {
    if (desired > 0) {
      if (bestEval.pvs.length > desired) {
        return CloudEval(
          fen: bestEval.fen,
          knodes: bestEval.knodes,
          depth: bestEval.depth,
          pvs: bestEval.pvs.take(desired).toList(growable: false),
          requestedMultiPv: desired,
        );
      }
      if (bestEval.requestedMultiPv != desired) {
        return CloudEval(
          fen: bestEval.fen,
          knodes: bestEval.knodes,
          depth: bestEval.depth,
          pvs: bestEval.pvs,
          requestedMultiPv: desired,
        );
      }
    }
    return bestEval.requestedMultiPv == null
        ? CloudEval(
          fen: bestEval.fen,
          knodes: bestEval.knodes,
          depth: bestEval.depth,
          pvs: bestEval.pvs,
          requestedMultiPv: bestEval.pvs.length,
        )
        : bestEval;
  }

  /// Ensures version is checked and cache cleared if needed (only once per session)
  Future<void> _ensureVersionChecked() async {
    // Fast path: already verified this session
    if (_versionVerified) return;

    // If another operation is already checking version, wait for it
    if (_versionCheckCompleter != null) {
      await _versionCheckCompleter!.future;
      return;
    }

    // We're the first - create completer and do the check
    _versionCheckCompleter = Completer<void>();
    try {
      final db = ref.read(appDatabaseProvider);
      final storedVersion = await db.getInt(_versionKey) ?? 1;
      if (storedVersion < _currentVersion) {
        // Clear old cache and set new version in a single transaction
        _memoryCache.clear();
        await db.clearCacheByPrefix(_cacheKeyPrefix);
        await db.setInt(_versionKey, _currentVersion);
      }
      _versionVerified = true;
      _versionCheckCompleter!.complete();
    } catch (e) {
      _versionCheckCompleter!.completeError(e);
      rethrow;
    } finally {
      _versionCheckCompleter = null;
    }
  }

  Future<void> save(String fen, CloudEval eval, {int? multiPV}) async {
    try {
      if (fen.isEmpty || eval.depth <= 0 || eval.pvs.isEmpty) return;

      // Single synchronized version check
      await _ensureVersionChecked();

      final db = ref.read(appDatabaseProvider);

      final effectiveMultiPv =
          (multiPV ?? eval.requestedMultiPv ?? eval.pvs.length).clamp(0, 5);
      _putMemory(
        fen,
        eval.requestedMultiPv == effectiveMultiPv
            ? eval
            : CloudEval(
              fen: eval.fen,
              knodes: eval.knodes,
              depth: eval.depth,
              pvs: eval.pvs,
              requestedMultiPv: effectiveMultiPv,
            ),
      );
      final cacheKey = _buildKey(fen, effectiveMultiPv, eval.depth);
      await db.setCacheBatch({cacheKey: jsonEncode(eval.toJson())});
    } catch (e) {
      // Cache failure is not critical
    }
  }

  Future<CloudEval?> fetch(String fen, {int? multiPV, int minDepth = 0}) async {
    try {
      final memoryHit = peekMemory(fen, multiPV: multiPV, minDepth: minDepth);
      if (memoryHit != null) return memoryHit;

      // Single synchronized version check
      await _ensureVersionChecked();

      final db = ref.read(appDatabaseProvider);

      final desired = multiPV ?? 0;
      final entries = await db.getCacheByPrefixes(
        prefixes: [_buildPrefix(fen)],
      );

      CloudEval? bestEval;
      for (final entry in entries.values) {
        try {
          final eval = CloudEval.fromJson(jsonDecode(entry.value));
          if (eval.pvs.isEmpty) continue;
          _putMemory(fen, eval);
          if (eval.depth < minDepth) continue;

          final effectiveMultiPv = _effectiveMultiPv(eval);
          if (desired > 0 && effectiveMultiPv < desired) {
            continue;
          }

          if (bestEval == null || _isCandidateBetter(eval, bestEval)) {
            bestEval = eval;
          }
        } catch (_) {
          // corrupted entry - skip it
        }
      }

      if (bestEval == null) return null;

      return _adaptForDesiredMultiPv(bestEval, desired);
    } catch (e) {
      return null;
    }
  }

  /// Batch fetch multiple evals at once — single SQL query instead of N reads
  Future<Map<String, CloudEval>> batchFetch(List<String> fens) async {
    final result = <String, CloudEval>{};
    if (fens.isEmpty) return result;

    try {
      // Single synchronized version check
      await _ensureVersionChecked();

      final db = ref.read(appDatabaseProvider);
      final requested = fens.toSet();
      final entries = await db.getCacheByPrefixes(
        prefixes: fens.map(_buildPrefix).toList(),
      );

      for (final entry in entries.values) {
        try {
          final eval = CloudEval.fromJson(jsonDecode(entry.value));
          if (!requested.contains(eval.fen) || eval.pvs.isEmpty) {
            continue;
          }
          _putMemory(eval.fen, eval);

          final existing = result[eval.fen];
          if (existing == null || _isCandidateBetter(eval, existing)) {
            result[eval.fen] = eval;
          }
        } catch (_) {
          // corrupted entry - skip it
        }
      }
    } catch (e) {
      // Cache failure is not critical
    }

    return result;
  }

  Future<void> clear() async {
    await _clearAll();
    _versionVerified = false; // Reset so next access re-checks version
    try {
      final db = ref.read(appDatabaseProvider);
      await db.setInt(_versionKey, _currentVersion);
    } catch (e) {
      // Cache failure is not critical
    }
  }

  Future<void> _clearAll() async {
    _memoryCache.clear();
    try {
      final db = ref.read(appDatabaseProvider);
      await db.clearCacheByPrefix(_cacheKeyPrefix);
    } catch (e) {
      // Cache failure is not critical
    }
  }

  String _buildKey(String fen, int multiPV, int depth) {
    return '$_cacheKeyPrefix${fen}_pv${multiPV}_d$depth';
  }

  String _buildPrefix(String fen) {
    return '$_cacheKeyPrefix${fen}_pv';
  }

  int _effectiveMultiPv(CloudEval eval) {
    return eval.requestedMultiPv ?? eval.pvs.length;
  }

  bool _isCandidateBetter(CloudEval candidate, CloudEval existing) {
    if (candidate.depth != existing.depth) {
      return candidate.depth > existing.depth;
    }
    return _effectiveMultiPv(candidate) >= _effectiveMultiPv(existing);
  }
}
