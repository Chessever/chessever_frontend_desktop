import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/desktop/services/player_opening_tree_builder.dart';
import 'package:chessever/desktop/services/player_opening_tree_filter_adapter.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/memorial_tree_scope.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/screens/gamebase/models/models.dart';
import 'package:chessever/screens/library/utils/gamebase_pgn_builder.dart';
import 'package:chessever/utils/audio_player_service.dart';
import 'package:dartchess/dartchess.dart';
import 'package:dio/dio.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'dart:async';
import 'dart:collection';

import 'explorer_games_cache.dart';
import 'gamebase_explorer_state.dart';

/// Normalize a FEN string for Gamebase lookups.
///
/// Ensure the FEN is well-formed and whitespace-normalized for API lookups.
///
/// Some callers/libraries may emit 4-field FENs (without halfmove/fullmove).
/// The Gamebase API expects a standard 6-field FEN, so we append counters when
/// missing while preserving existing counters for progressed positions.
String normalizeFenForGamebase(String fen) {
  final parts = fen.trim().split(RegExp(r'\s+'));
  if (parts.length < 4) return fen.trim();
  if (parts.length == 4) return '${parts.join(' ')} 0 1';
  if (parts.length == 5) return '${parts.join(' ')} 1';
  return parts.take(6).join(' ');
}

String _positionKeyForComparison(String fen) =>
    normalizeFenForGamebase(fen).split(RegExp(r'\s+')).take(4).join(' ');

/// Backend exact indexed coverage ends at positions after 60 played plies
/// (30 full moves). The next position after this enters the replay-backed
/// cold path, so broad prefetch should stop before crossing that boundary.
const int _kExactIndexedExplorerMaxPly = 60;

/// Convert a 6-field FEN into number of played plies.
int _pliesFromFen(String fen) {
  final parts = fen.trim().split(RegExp(r'\s+'));
  if (parts.length < 6) return 0;
  final turn = parts[1];
  final fullMove = int.tryParse(parts[5]) ?? 1;
  final base = (fullMove - 1) * 2;
  return base + (turn == 'b' ? 1 : 0);
}

/// StateNotifier for managing Gamebase explorer state.
class GamebaseExplorerNotifier extends StateNotifier<GamebaseExplorerState> {
  static const String _kInitialFen =
      'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

  GamebaseExplorerNotifier(this.ref, {this.accessCheck, this.remoteAllowed})
    : super(
        GamebaseExplorerState(
          currentFen: _kInitialFen,
          game: ChessGame(
            gameId: 'explorer_initial',
            startingFen: _kInitialFen,
            metadata: {
              'Event': 'Opening Explorer',
              'Site': 'ChessEver',
              'Date': DateTime.now().toIso8601String().split('T')[0],
              'White': 'White',
              'Black': 'Black',
              'Result': '*',
            },
            mainline: const [],
          ),
          movePointer: const [],
        ),
      );

  final Ref ref;

  /// Optional host admission for statistics fetches. `advance` is how many
  /// plies ahead of [state] the fetch looks (prefetch asks about +1). Null on
  /// mobile, which keeps its existing contract.
  final bool Function(GamebaseExplorerState state, int advance)? accessCheck;

  /// Remote statistics may need an account even when local trees do not.
  final bool Function()? remoteAllowed;

  bool _fetchDenied(int advance) =>
      accessCheck?.call(state, advance) == false ||
      (remoteAllowed?.call() == false &&
          (_enabledLocalPlayerTreeId == null ||
              _enabledLocalPlayerTreeId != _localTreePlayerId(state.filters)));

  /// Denied: drop statistics for the new position (never leave the previous
  /// position's numbers on screen) and start no request.
  void _clearDeniedStatistics() {
    state = state.copyWith(
      moveAggregates: const [],
      isLoading: false,
      error: null,
    );
  }

  /// Internal position tracking using dartchess (consistent with ChessGame)
  Position get currentPosition =>
      Position.setupPosition(Rule.chess, Setup.parseFen(state.currentFen));

  /// Debounce timer for network fetches
  Timer? _debounceTimer;

  /// Monotonic token to ignore stale responses
  int _fetchToken = 0;
  static final RegExp _uciRegex = RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$');
  static const Duration _memoryCacheTtl = Duration(minutes: 10);
  static const int _memoryCacheMaxEntries = 300;
  final LinkedHashMap<String, _PositionAggregateCacheEntry> _positionCache =
      LinkedHashMap<String, _PositionAggregateCacheEntry>();
  final Map<String, Future<List<MoveAggregate>>> _inFlightAggregateRequests =
      {};
  String? _enabledLocalPlayerTreeId;
  bool _localDatabaseTreeMode = false;

  /// Local sources support extra speeds; the API accepts three categories.
  List<TimeControl> get availableTimeControls =>
      _localDatabaseTreeMode ||
              (_enabledLocalPlayerTreeId != null &&
                  _enabledLocalPlayerTreeId ==
                      _localTreePlayerId(state.filters))
          ? TimeControl.values
          : gamebaseExplorerApiTimeControls;

  /// Play SFX for a SAN move string if sound is enabled.
  void _playSfx(String san) {
    final boardSettings = ref.read(boardSettingsProviderNew).valueOrNull;
    if (boardSettings?.soundEnabled != true) return;
    AudioPlayerService.instance.playSfxForSan(san);
  }

  /// Get the SAN for a UCI move at the current position.
  String? _getSanForUci(String uci) {
    try {
      final playedMove = NormalMove.fromUci(uci);
      if (!currentPosition.isLegal(playedMove)) return null;
      final (_, san) = currentPosition.makeSan(playedMove);
      return san;
    } catch (_) {
      return null;
    }
  }

  void _scheduleFetch([Duration delay = const Duration(milliseconds: 200)]) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(delay, _fetchMoveAggregates);
  }

  bool _isPlayerScopedOnlyFilter(GamebaseFilters f) {
    // Safe aggressive prefetch mode: player-scoped explorer with no extra
    // filters (color is fine — same player, same index). Keeps load bounded
    // while making per-move navigation feel instant.
    return f.playerIds.length == 1 &&
        f.timeControls.isEmpty &&
        f.minRating == null &&
        f.maxRating == null &&
        f.yearFrom == null &&
        f.yearTo == null &&
        f.isOnline == null;
  }

  bool _hasActiveFilters(GamebaseFilters f) {
    return f.playerIds.isNotEmpty ||
        f.timeControls.isNotEmpty ||
        f.minRating != null ||
        f.maxRating != null ||
        f.yearFrom != null ||
        f.yearTo != null ||
        f.playerColor != null ||
        f.gameResult != null ||
        f.isOnline != null;
  }

  Future<List<MoveAggregate>> _getOrStartAggregatesRequest({
    required String cacheKey,
    required GamebaseRepository repository,
    required String fen,
    required List<String> exploredMoves,
    required GamebaseFilters filters,
  }) {
    final existing = _inFlightAggregateRequests[cacheKey];
    if (existing != null) return existing;

    final future = () async {
      final response = await repository.getMoveAggregates(
        fen: fen,
        moves: exploredMoves,
        timeControl: filters.requestTimeControl,
        minRating: filters.minRating,
        maxRating: filters.maxRating,
        playerId: filters.requestPlayerId,
        color: filters.requestColor,
        result: filters.requestResult,
        yearFrom: filters.yearFrom,
        yearTo: filters.yearTo,
        isOnline: filters.isOnline,
      );

      final aggregates = response.data.moves
          .where((m) => _isLegalUciForFen(m.uci, fen))
          .toList(growable: false);
      aggregates.sort((a, b) => b.total.compareTo(a.total));
      return aggregates;
    }();

    _inFlightAggregateRequests[cacheKey] = future;
    unawaited(
      future
          .whenComplete(() {
            if (identical(_inFlightAggregateRequests[cacheKey], future)) {
              _inFlightAggregateRequests.remove(cacheKey);
            }
          })
          .catchError((_) {
            // The request owner handles the failure. This cleanup future must
            // not rethrow into the desktop zone.
            return const <MoveAggregate>[];
          }),
    );

    return future;
  }

  bool _isInitialFen(String fen) {
    final normalized = normalizeFenForGamebase(fen);
    final initialNormalized = normalizeFenForGamebase(_kInitialFen);
    // Ignore halfmove/fullmove for comparison
    final parts1 = normalized.split(' ');
    final parts2 = initialNormalized.split(' ');
    if (parts1.length < 4 || parts2.length < 4) return false;
    for (var i = 0; i < 4; i++) {
      if (parts1[i] != parts2[i]) return false;
    }
    return true;
  }

  /// Fetch move aggregates for current position
  Future<void> _fetchMoveAggregates() async {
    if (!mounted) return;
    if (_fetchDenied(0)) {
      ++_fetchToken;
      _clearDeniedStatistics();
      return;
    }
    final fetchId = ++_fetchToken;
    final requestedFen = state.currentFen;
    final filtersSnapshot = state.filters;

    final localPlayerId = _localTreePlayerId(filtersSnapshot);
    if (localPlayerId != null && isLocalPlayerTreeEnabledFor(localPlayerId)) {
      final localState = ref.read(playerOpeningTreeProvider(localPlayerId));
      ref.read(playerOpeningTreeProvider(localPlayerId).notifier).start();
      final localMoves = localState.index.movesForFen(
        requestedFen,
        filters: _localTreeCriteria(filtersSnapshot, localPlayerId),
      );
      state = state.copyWith(
        moveAggregates: localMoves,
        isLoading: localState.progress.isRunning,
        error:
            localState.progress.status == PlayerOpeningTreeStatus.error
                ? localState.progress.error
                : null,
      );
      _prioritizeLocalTreeGames(
        playerId: localPlayerId,
        fen: requestedFen,
        moves: state.exploredMoves,
        moveAggregates: localMoves,
        filters: filtersSnapshot,
      );
      return;
    }

    final startsFromInitial =
        state.game != null && _isInitialFen(state.game!.startingFen);
    final exploredMoves =
        startsFromInitial ? state.exploredMoves : const <String>[];

    final cacheKey = _buildCacheKey(
      fen: requestedFen,
      exploredMoves: exploredMoves,
      filters: filtersSnapshot,
    );
    final cached = _getFreshCacheEntry(cacheKey);
    if (cached != null) {
      state = state.copyWith(
        moveAggregates: cached,
        isLoading: false,
        error: null,
      );
      return;
    }

    // Clear stale aggregates while loading to prevent accidental clicks on
    // moves that are illegal in the NEW position.
    state = state.copyWith(
      isLoading: true,
      error: null,
      moveAggregates: const [],
    );

    try {
      final repository = ref.read(gamebaseRepositoryProvider);
      final aggregates = await _getOrStartAggregatesRequest(
        cacheKey: cacheKey,
        repository: repository,
        fen: requestedFen,
        exploredMoves: exploredMoves,
        filters: filtersSnapshot,
      );

      // Ignore if a newer request started or FEN changed while awaiting.
      if (!mounted ||
          fetchId != _fetchToken ||
          requestedFen != state.currentFen) {
        return;
      }
      // Membership moved while the request was in flight.
      if (_fetchDenied(0)) {
        _clearDeniedStatistics();
        return;
      }

      _putCacheEntry(cacheKey, aggregates);
      state = state.copyWith(moveAggregates: aggregates, isLoading: false);

      // Opportunistically prefetch a few likely next positions to make the
      // explorer feel instantaneous even when backend caches are cold.
      // Skip prefetch when filters are active because those paths can be slow.
      if (!_fetchDenied(1) &&
          (!_hasActiveFilters(filtersSnapshot) ||
              _isPlayerScopedOnlyFilter(filtersSnapshot))) {
        _prefetchNextPositions(
          repository: repository,
          baseFen: requestedFen,
          exploredMoves: exploredMoves,
          aggregates: aggregates,
          filters: filtersSnapshot,
        );
      }
    } catch (e) {
      if (!mounted || fetchId != _fetchToken) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  void _prefetchNextPositions({
    required GamebaseRepository repository,
    required String baseFen,
    required List<String> exploredMoves,
    required List<MoveAggregate> aggregates,
    required GamebaseFilters filters,
  }) {
    // Keep this conservative: it's a perf win, but we don't want to DDOS our own API.
    // The backend now serves exact indexed explorer data through 30 full moves
    // (60 played plies). Keep normal fanout inside that fast indexed window,
    // then throttle once prefetching the next position would use replay.
    final playerScoped = _isPlayerScopedOnlyFilter(filters);
    final currentPly = _pliesFromFen(baseFen);
    final nextPositionRequiresReplay =
        currentPly >= _kExactIndexedExplorerMaxPly;
    final maxPrefetch =
        nextPositionRequiresReplay
            ? (playerScoped ? 1 : 0)
            : (playerScoped ? 4 : 3);
    if (maxPrefetch <= 0) return;
    final candidates =
        aggregates.length <= maxPrefetch
            ? aggregates
            : aggregates.sublist(0, maxPrefetch);

    for (var i = 0; i < candidates.length; i++) {
      final a = candidates[i];
      try {
        final position = Position.setupPosition(
          Rule.chess,
          Setup.parseFen(baseFen),
        );
        final move = NormalMove.fromUci(a.uci);
        if (!position.isLegal(move)) continue;

        final nextPosition = position.play(move);
        final nextFen = normalizeFenForGamebase(nextPosition.fen);
        final nextMoves = <String>[...exploredMoves, a.uci];
        final nextCacheKey = _buildCacheKey(
          fen: nextFen,
          exploredMoves: nextMoves,
          filters: filters,
        );

        if (_getFreshCacheEntry(nextCacheKey) != null ||
            _inFlightAggregateRequests.containsKey(nextCacheKey)) {
          continue;
        }

        // Fire-and-forget; cache fill only.
        unawaited(() async {
          try {
            final prefetched = await _getOrStartAggregatesRequest(
              cacheKey: nextCacheKey,
              repository: repository,
              fen: nextFen,
              exploredMoves: nextMoves,
              filters: filters,
            );
            _putCacheEntry(nextCacheKey, prefetched);

            // Prefetch one extra ply from top branches in player mode only.
            // Skip this in the replay zone to avoid overloading backend.
            if (!nextPositionRequiresReplay &&
                playerScoped &&
                i < 2 &&
                prefetched.isNotEmpty) {
              final reply = prefetched.first;
              final replyPosition = nextPosition;
              final replyMove = NormalMove.fromUci(reply.uci);
              if (replyPosition.isLegal(replyMove)) {
                final nextReplyPosition = replyPosition.play(replyMove);
                final replyFen = normalizeFenForGamebase(nextReplyPosition.fen);
                final replyMoves = <String>[...nextMoves, reply.uci];
                final replyCacheKey = _buildCacheKey(
                  fen: replyFen,
                  exploredMoves: replyMoves,
                  filters: filters,
                );
                if (_getFreshCacheEntry(replyCacheKey) == null &&
                    !_inFlightAggregateRequests.containsKey(replyCacheKey)) {
                  unawaited(
                    _getOrStartAggregatesRequest(
                      cacheKey: replyCacheKey,
                      repository: repository,
                      fen: replyFen,
                      exploredMoves: replyMoves,
                      filters: filters,
                    ).catchError((_) {
                      // Ignore second-level prefetch failures.
                      return const <MoveAggregate>[];
                    }),
                  );
                }
              }
            }
          } catch (_) {
            // Ignore prefetch failures.
          }
        }());
      } catch (_) {
        // Ignore prefetch failures.
      }
    }
  }

  bool _isLegalUciForFen(String uci, String fen) {
    if (!_uciRegex.hasMatch(uci)) return false;
    try {
      final position = Position.setupPosition(Rule.chess, Setup.parseFen(fen));
      final move = NormalMove.fromUci(uci);
      return position.isLegal(move);
    } catch (_) {
      return false;
    }
  }

  /// Make a move on the board (UCI format)
  void makeMove(String uci) {
    final normalizedUci = uci.trim().toLowerCase();
    if (!_uciRegex.hasMatch(normalizedUci)) return;

    if (!_isLegalUciForFen(normalizedUci, state.currentFen)) {
      debugPrint(
        '[GamebaseExplorer] Ignoring stale/illegal move: $normalizedUci',
      );
      return;
    }

    try {
      final san = _getSanForUci(normalizedUci);
      if (san != null) _playSfx(san);

      // Replicate Navigator logic
      final playedMove = NormalMove.fromUci(normalizedUci);
      final currentLine = _lineForPointerInGame(state.game!, state.movePointer);
      final currentMove = _moveForPointerInGame(state.game!, state.movePointer);
      final currentIndex =
          state.movePointer.isEmpty ? -1 : state.movePointer.last;

      // 1. Check if the move is the next move in the current mainline
      if (currentLine != null && currentIndex < currentLine.length - 1) {
        final nextMove = currentLine[currentIndex + 1];
        if (nextMove.uci == normalizedUci) {
          final pointer = List<int>.of(state.movePointer);
          if (pointer.isEmpty) {
            pointer.add(0);
          } else {
            pointer.last = currentIndex + 1;
          }
          state = state.copyWith(
            currentFen: normalizeFenForGamebase(nextMove.fen),
            movePointer: pointer,
          );
          _scheduleFetch();
          return;
        }
      }

      // 2. Check if the move is an existing variation of the current position
      // For root variations, we check firstMove.variations.
      // For others, we check currentMove.variations.
      final variationsToSearch =
          currentIndex == -1
              ? (state.game!.mainline.isNotEmpty
                  ? state.game!.mainline.first.variations
                  : null)
              : currentMove?.variations;

      if (variationsToSearch != null) {
        for (var i = 0; i < variationsToSearch.length; i++) {
          final variation = variationsToSearch[i];
          if (variation.isNotEmpty && variation[0].uci == normalizedUci) {
            final newPointer =
                state.movePointer.isEmpty
                    ? [0, i, 0]
                    : [...state.movePointer, i, 0];
            state = state.copyWith(
              currentFen: normalizeFenForGamebase(variation[0].fen),
              movePointer: newPointer,
            );
            _scheduleFetch();
            return;
          }
        }
      }

      // Create new move/variation
      final position = currentPosition;
      final (newPosition, sanActual) = position.makeSan(playedMove);
      final movingColor =
          position.turn == Side.white ? ChessColor.white : ChessColor.black;
      final nextToMove =
          newPosition.turn == Side.white ? ChessColor.white : ChessColor.black;

      final moveNumber =
          currentMove != null
              ? (currentMove.turn == ChessColor.black
                  ? currentMove.num + 1
                  : currentMove.num)
              : (movingColor == ChessColor.white ? 1 : 1);

      final newChessMove = ChessMove(
        num: moveNumber,
        fen: newPosition.fen,
        san: sanActual,
        uci: normalizedUci,
        turn: nextToMove,
      );

      if (currentIndex == -1) {
        if (state.game!.mainline.isEmpty) {
          state = state.copyWith(
            game: state.game!.copyWith(mainline: [newChessMove]),
            movePointer: [0],
            currentFen: normalizeFenForGamebase(newPosition.fen),
          );
        } else {
          final firstMove = state.game!.mainline.first;
          final updatedVariations = List<ChessLine>.of(
            firstMove.variations ?? <ChessLine>[],
          );
          updatedVariations.add([newChessMove]);

          state = state.copyWith(
            game: state.game!.copyWith(
              mainline: [
                firstMove.copyWith(
                  variations: updatedVariations,
                  overrideVariations: true,
                ),
                ...state.game!.mainline.sublist(1),
              ],
            ),
            movePointer: [0, updatedVariations.length - 1, 0],
            currentFen: normalizeFenForGamebase(newPosition.fen),
          );
        }
      } else if (currentIndex == currentLine!.length - 1) {
        final updatedMainline = _appendMoveAfterPointer(
          state.game!.mainline,
          state.movePointer,
          0,
          newChessMove,
        );
        final newPointer = List<int>.of(state.movePointer);
        newPointer.last = currentIndex + 1;
        state = state.copyWith(
          game: state.game!.copyWith(mainline: updatedMainline),
          movePointer: newPointer,
          currentFen: normalizeFenForGamebase(newPosition.fen),
        );
      } else {
        int? newVariationIndex;
        final updatedMainline = _addVariationToPointer(
          state.game!.mainline,
          state.movePointer,
          0,
          newChessMove,
          (index) => newVariationIndex = index,
        );
        if (newVariationIndex != null) {
          final newPointer = <int>[...state.movePointer, newVariationIndex!, 0];
          state = state.copyWith(
            game: state.game!.copyWith(mainline: updatedMainline),
            movePointer: newPointer,
            currentFen: normalizeFenForGamebase(newPosition.fen),
          );
        }
      }

      _scheduleFetch(); // Use default debounce
    } catch (e) {
      debugPrint('[GamebaseExplorer] makeMove error for $normalizedUci: $e');
    }
  }

  ChessLine? _lineForPointerInGame(ChessGame game, ChessMovePointer pointer) {
    ChessLine? line = game.mainline;
    ChessMove? move;
    for (var i = 0; i < pointer.length; i++) {
      final index = pointer[i];
      if (i.isEven) {
        if (line == null || index >= line.length) return null;
        move = line[index];
      } else {
        final variations = move?.variations;
        if (variations == null || index >= variations.length) return null;
        line = variations[index];
      }
    }
    return line;
  }

  ChessMove? _moveForPointerInGame(ChessGame game, ChessMovePointer pointer) {
    if (pointer.isEmpty) return null;
    ChessLine? line = game.mainline;
    ChessMove? move;
    for (var i = 0; i < pointer.length; i++) {
      final index = pointer[i];
      if (i.isEven) {
        if (line == null || index >= line.length) return null;
        move = line[index];
      } else {
        final variations = move?.variations;
        if (variations == null || index >= variations.length) return null;
        line = variations[index];
      }
    }
    return move;
  }

  ChessLine _appendMoveAfterPointer(
    ChessLine source,
    ChessMovePointer pointer,
    int pointerIndex,
    ChessMove newMove,
  ) {
    if (pointer.isEmpty) return [...source, newMove];
    final moveIndex = pointer[pointerIndex];
    if (pointerIndex == pointer.length - 1) {
      final newLine = List<ChessMove>.of(source);
      if (moveIndex + 1 >= newLine.length) {
        newLine.add(newMove);
      } else {
        newLine.insert(moveIndex + 1, newMove);
      }
      return newLine;
    }
    final variationIndex = pointer[pointerIndex + 1];
    final move = source[moveIndex];
    final variations = List<ChessLine>.of(move.variations!);
    variations[variationIndex] = _appendMoveAfterPointer(
      variations[variationIndex],
      pointer,
      pointerIndex + 2,
      newMove,
    );
    final newLine = List<ChessMove>.of(source);
    newLine[moveIndex] = move.copyWith(
      variations: variations,
      overrideVariations: true,
    );
    return newLine;
  }

  ChessLine _addVariationToPointer(
    ChessLine source,
    ChessMovePointer pointer,
    int pointerIndex,
    ChessMove newMove,
    void Function(int index) onAdded,
  ) {
    if (pointer.isEmpty) return source;
    final moveIndex = pointer[pointerIndex];
    if (pointerIndex == pointer.length - 1) {
      final move = source[moveIndex];
      final variations = List<ChessLine>.of(move.variations ?? <ChessLine>[]);
      variations.add([newMove]);
      onAdded(variations.length - 1);
      final newLine = List<ChessMove>.of(source);
      newLine[moveIndex] = move.copyWith(
        variations: variations,
        overrideVariations: true,
      );
      return newLine;
    }
    final variationIndex = pointer[pointerIndex + 1];
    final move = source[moveIndex];
    final variations = List<ChessLine>.of(move.variations!);
    variations[variationIndex] = _addVariationToPointer(
      variations[variationIndex],
      pointer,
      pointerIndex + 2,
      newMove,
      onAdded,
    );
    final newLine = List<ChessMove>.of(source);
    newLine[moveIndex] = move.copyWith(
      variations: variations,
      overrideVariations: true,
    );
    return newLine;
  }

  /// Go to previous move
  void goBack() {
    if (!state.canGoBack) return;

    final newPointer = _previousPointer(state.movePointer);
    if (newPointer == null) return;

    final move = _moveForPointerInGame(state.game!, newPointer);
    final fen = move?.fen ?? state.game!.startingFen;

    // Play SFX for the move being undone
    final currentMove = _moveForPointerInGame(state.game!, state.movePointer);
    if (currentMove != null) _playSfx(currentMove.san);

    state = state.copyWith(
      movePointer: newPointer,
      currentFen: normalizeFenForGamebase(fen),
    );

    _scheduleFetch();
  }

  ChessMovePointer? _previousPointer(ChessMovePointer pointer) {
    if (pointer.isEmpty) return null;
    final previous = List<int>.of(pointer);
    if (previous.last > 0) {
      previous.last--;
      return previous;
    }
    if (previous.length >= 3) {
      previous.removeLast(); // move index
      previous.removeLast(); // variation index
      return previous;
    }
    return const [];
  }

  /// Go to next move.
  void goForward() {
    if (!state.canGoForward) return;

    final nextPointer =
        state.game != null
            ? _nextPointerInGame(state.game!, state.movePointer)
            : null;

    if (nextPointer != null) {
      final move = _moveForPointerInGame(state.game!, nextPointer);
      if (move != null) {
        _playSfx(move.san);
        state = state.copyWith(
          movePointer: nextPointer,
          currentFen: normalizeFenForGamebase(move.fen),
        );
        _scheduleFetch();
      }
    } else if (!state.isLoading && state.moveAggregates.isNotEmpty) {
      makeMove(state.moveAggregates.first.uci);
    }
  }

  ChessMovePointer? _nextPointerInGame(
    ChessGame game,
    ChessMovePointer pointer,
  ) {
    if (game.mainline.isEmpty) return null;
    if (pointer.isEmpty) return [0];
    final currentLine = _lineForPointerInGame(game, pointer);
    if (currentLine == null) return null;
    final lastIndex = pointer.last;
    if (lastIndex + 1 < currentLine.length) {
      final next = List<int>.of(pointer);
      next.last = lastIndex + 1;
      return next;
    }
    return null;
  }

  /// Go to first position
  void goToStart() {
    state = state.copyWith(
      movePointer: const [],
      currentFen: state.game!.startingFen,
    );
    _playSfx('');
    _scheduleFetch();
  }

  /// Go to last position.
  void goToEnd() {
    final currentLine = _lineForPointerInGame(state.game!, state.movePointer);
    if (currentLine == null || currentLine.isEmpty) return;

    final newPointer = List<int>.of(state.movePointer);
    if (newPointer.isEmpty) {
      newPointer.add(currentLine.length - 1);
    } else {
      newPointer.last = currentLine.length - 1;
    }

    final move = _moveForPointerInGame(state.game!, newPointer);
    if (move != null) {
      state = state.copyWith(
        movePointer: newPointer,
        currentFen: normalizeFenForGamebase(move.fen),
      );
      _playSfx('');
      _scheduleFetch();
    }
  }

  /// Go to specific move index (mainline only for now from original code)
  void goToMove(int index) {
    if (index < -1 || index >= state.game!.mainline.length) return;

    if (index == -1) {
      goToStart();
      return;
    }

    final newPointer = [index];
    final move = state.game!.mainline[index];
    state = state.copyWith(
      movePointer: newPointer,
      currentFen: normalizeFenForGamebase(move.fen),
    );
    _playSfx('');
    _scheduleFetch();
  }

  /// Go to specific move pointer
  void goToMovePointer(ChessMovePointer pointer) {
    final move = _moveForPointerInGame(state.game!, pointer);
    if (move == null && pointer.isNotEmpty) return;

    final fen = move?.fen ?? state.game!.startingFen;

    state = state.copyWith(
      movePointer: pointer,
      currentFen: normalizeFenForGamebase(fen),
    );
    _playSfx('');
    _scheduleFetch();
  }

  /// Initialize the explorer pre-filtered to a specific player.
  ///
  /// Sets the player filter and starting position atomically, then fires a
  /// single fetch. Avoids the double-fetch that would occur if [goToStart]
  /// and [addPlayerFilter] were called separately.
  void initializeWithPlayer(GamebasePlayer player) {
    state = GamebaseExplorerState(
      currentFen: _kInitialFen,
      game: ChessGame(
        gameId: 'explorer_player_${player.id}',
        startingFen: _kInitialFen,
        metadata: {
          'Event': 'Opening Explorer',
          'Site': 'ChessEver',
          'Date': DateTime.now().toIso8601String().split('T')[0],
          'White': 'White',
          'Black': 'Black',
          'Result': '*',
        },
        mainline: const [],
      ),
      movePointer: const [],
      filters: GamebaseFilters(
        playerIds: [player.id],
        selectedPlayers: [player],
      ),
    );
    _scheduleFetch();
  }

  /// Initialize the explorer pre-filtered to a specific player with additional
  /// filters (e.g. time control, rating range) merged in.
  void initializeWithPlayerAndFilters(
    GamebasePlayer player,
    GamebaseFilters filters,
  ) {
    state = GamebaseExplorerState(
      currentFen: _kInitialFen,
      game: ChessGame(
        gameId: 'explorer_player_${player.id}',
        startingFen: _kInitialFen,
        metadata: {
          'Event': 'Opening Explorer',
          'Site': 'ChessEver',
          'Date': DateTime.now().toIso8601String().split('T')[0],
          'White': 'White',
          'Black': 'Black',
          'Result': '*',
        },
        mainline: const [],
      ),
      movePointer: const [],
      filters: GamebaseFilters(
        playerIds: [player.id],
        selectedPlayers: [player],
        timeControls: filters.timeControls,
        minRating: filters.minRating,
        maxRating: filters.maxRating,
        playerColor: filters.playerColor,
        gameResult: filters.gameResult,
        isOnline: filters.isOnline,
        yearFrom: filters.yearFrom,
        yearTo: filters.yearTo,
      ),
    );
    _scheduleFetch();
  }

  /// Reset to initial position.
  ///
  /// When [fetch] is false, this is used for exit/teardown paths where we
  /// want local state cleared without firing a new network request.
  void reset({bool fetch = true}) {
    _debounceTimer?.cancel();
    // Invalidate any in-flight response from a previous position.
    _fetchToken++;
    state = GamebaseExplorerState(
      currentFen: _kInitialFen,
      game: ChessGame(
        gameId: 'explorer_reset',
        startingFen: _kInitialFen,
        metadata: {
          'Event': 'Opening Explorer',
          'Site': 'ChessEver',
          'Date': DateTime.now().toIso8601String().split('T')[0],
          'White': 'White',
          'Black': 'Black',
          'Result': '*',
        },
        mainline: const [],
      ),
      movePointer: const [],
    );
    if (fetch) {
      _scheduleFetch();
    }
  }

  /// Set position from FEN (for loading a specific position)
  void setPosition(String fen, {String? startingFen}) {
    setPositionWithMoves(fen, const <String>[], startingFen: startingFen);
  }

  /// Set position from board FEN and full explored move line (UCI).
  ///
  /// This keeps the explorer aligned with the board and enables backend deep
  /// line aggregation beyond the indexed opening window.
  void setPositionWithMoves(
    String fen,
    List<String> moves, {
    String? startingFen,
    bool fetchAggregates = true,
  }) {
    try {
      final normalized = normalizeFenForGamebase(fen);
      if (!fetchAggregates) {
        _debounceTimer?.cancel();
      }
      final targetPositionKey = _positionKeyForComparison(normalized);
      final sanitizedMoves = moves
          .map((m) => m.trim().toLowerCase())
          .where((m) => _kGamebaseUciPattern.hasMatch(m))
          .toList(growable: false);

      final actualStartingFen =
          startingFen ??
          'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

      // Fetch if we've never loaded aggregates for this position — otherwise a
      // freshly-constructed notifier that happens to already hold the target
      // position (e.g. initial chess position) would sit with an empty list
      // forever, and the embedded board explorer panel would render a bogus
      // "No games found" at the opening position.
      final needsInitialFetch =
          state.moveAggregates.isEmpty && !state.isLoading;

      if (state.game != null && state.game!.startingFen == actualStartingFen) {
        final existingPointer = _findPointerForPath(
          state.game!.mainline,
          sanitizedMoves,
        );
        if (existingPointer != null) {
          if (_positionKeyForComparison(state.currentFen) ==
                  targetPositionKey &&
              listEquals(state.movePointer, existingPointer)) {
            if (needsInitialFetch && fetchAggregates) _scheduleFetch();
            return;
          }
          _applyPositionState(
            state.copyWith(
              currentFen: normalized,
              movePointer: existingPointer,
              isLoading: fetchAggregates,
              error: null,
              moveAggregates: const [],
            ),
            fetchAggregates: fetchAggregates,
          );
          return;
        }
      }

      // Build a simple ChessGame from these moves if current game is empty or different starting position
      final currentExploredMoves = state.exploredMoves;
      if (listEquals(currentExploredMoves, sanitizedMoves) &&
          _positionKeyForComparison(state.currentFen) == targetPositionKey &&
          state.game?.startingFen == actualStartingFen) {
        if (needsInitialFetch && fetchAggregates) _scheduleFetch();
        return;
      }

      debugPrint(
        '[GamebaseExplorer] setPosition: ${normalized.split(' ').take(2).join(' ')}...',
      );

      // Build a new ChessGame with these moves as mainline
      final mainline = <ChessMove>[];
      var currentPosition = Position.setupPosition(
        Rule.chess,
        Setup.parseFen(actualStartingFen),
      );

      for (final uci in sanitizedMoves) {
        final move = NormalMove.fromUci(uci);
        if (!currentPosition.isLegal(move)) {
          debugPrint(
            '[GamebaseExplorer] setPosition found illegal move $uci in path. Truncating.',
          );
          break;
        }
        final (nextPos, san) = currentPosition.makeSan(move);
        final nextToMove =
            nextPos.turn == Side.white ? ChessColor.white : ChessColor.black;

        mainline.add(
          ChessMove(
            num: currentPosition.fullmoves,
            fen: nextPos.fen,
            san: san,
            uci: uci,
            turn: nextToMove,
          ),
        );
        currentPosition = nextPos;
      }

      final replayedFen = normalizeFenForGamebase(currentPosition.fen);
      final pathMatchesTarget =
          _positionKeyForComparison(replayedFen) == targetPositionKey;

      if (!pathMatchesTarget) {
        debugPrint(
          '[GamebaseExplorer] setPosition dropping mismatched move path. Target: $normalized, Replayed: $replayedFen',
        );
      }

      final next = state.copyWith(
        currentFen: normalized,
        game: ChessGame(
          gameId: 'explorer_sync_${DateTime.now().millisecondsSinceEpoch}',
          startingFen: pathMatchesTarget ? actualStartingFen : normalized,
          metadata: {
            'Event': 'Opening Explorer',
            'Site': 'ChessEver',
            'Date': DateTime.now().toIso8601String().split('T')[0],
          },
          mainline: pathMatchesTarget ? mainline : const [],
        ),
        movePointer:
            pathMatchesTarget && mainline.isNotEmpty
                ? [mainline.length - 1]
                : const [],
        isLoading: fetchAggregates,
        error: null,
        moveAggregates: const [],
      );
      _applyPositionState(next, fetchAggregates: fetchAggregates);
    } catch (e) {
      debugPrint('[GamebaseExplorer] setPosition error: $e');
      state = state.copyWith(error: 'Invalid FEN: $fen');
    }
  }

  /// Installs [next] (a position with its aggregates blanked) and gets its
  /// aggregates.
  ///
  /// A position this notifier answered minutes ago is answered again from
  /// memory in this same assignment, exactly as the debounced fetch would do
  /// a moment later, so the moves table (and the games warm-ups behind it)
  /// never blanks to a spinner on a revisit or a back-step.
  void _applyPositionState(
    GamebaseExplorerState next, {
    required bool fetchAggregates,
  }) {
    final cached = fetchAggregates ? _freshCachedAggregatesFor(next) : null;
    if (cached == null) {
      state = next;
      if (fetchAggregates) _scheduleFetch();
      return;
    }
    state = next.copyWith(moveAggregates: cached, isLoading: false);
    // Nothing left to fetch: drop a pending debounce and let any request
    // still in flight for an earlier position land as stale.
    _debounceTimer?.cancel();
    _fetchToken++;
  }

  /// The aggregates [_fetchMoveAggregates] would install for [next] straight
  /// from its memory cache, or null when it would have to ask the server,
  /// read a local player tree, or refuse the fetch.
  List<MoveAggregate>? _freshCachedAggregatesFor(GamebaseExplorerState next) {
    if (remoteAllowed?.call() == false || accessCheck?.call(next, 0) == false) {
      return null;
    }
    final localPlayerId = _localTreePlayerId(next.filters);
    if (localPlayerId != null && isLocalPlayerTreeEnabledFor(localPlayerId)) {
      return null;
    }
    final startsFromInitial =
        next.game != null && _isInitialFen(next.game!.startingFen);
    return _getFreshCacheEntry(
      _buildCacheKey(
        fen: next.currentFen,
        exploredMoves:
            startsFromInitial ? next.exploredMoves : const <String>[],
        filters: next.filters,
      ),
    );
  }

  /// Recursively find a pointer for a UCI path in a game tree.
  ChessMovePointer? _findPointerForPath(ChessLine line, List<String> path) {
    if (path.isEmpty) return const [];

    // 1. Try to find in the current line
    for (var i = 0; i < line.length; i++) {
      if (line[i].uci == path[0]) {
        // Found first move. Check if the rest of the path matches this line.
        bool matchesLine = true;
        for (var j = 1; j < path.length; j++) {
          if (i + j >= line.length || line[i + j].uci != path[j]) {
            matchesLine = false;
            break;
          }
        }
        if (matchesLine) {
          return [i + path.length - 1];
        }

        // Rest of the path didn't match the mainline. Check variations of the
        // moves we DID match.
        // We matched line[i...i+matchedCount-1].
        // Try to branch off from each of those.
        for (
          var matchedCount = 1;
          matchedCount <= path.length;
          matchedCount++
        ) {
          if (i + matchedCount - 1 >= line.length) break;
          final moveAtBranch = line[i + matchedCount - 1];
          if (moveAtBranch.uci != path[matchedCount - 1]) break;

          if (moveAtBranch.variations != null) {
            final remainingPath = path.sublist(matchedCount);
            if (remainingPath.isEmpty) {
              // Path ended exactly at this move
              return [i + matchedCount - 1];
            }

            for (var v = 0; v < moveAtBranch.variations!.length; v++) {
              final variation = moveAtBranch.variations![v];
              final subPointer = _findPointerForPath(variation, remainingPath);
              if (subPointer != null) {
                return [i + matchedCount - 1, v, ...subPointer];
              }
            }
          }
        }
      }
    }

    // Also check variations of the branching position if it matched the START
    // of our path but with a DIFFERENT first move.
    // (This is rare for ChessLine because it usually represents a continuation)

    return null;
  }

  /// Update filters and refetch data
  void updateFilters(GamebaseFilters filters) {
    _fetchToken++;
    state = state.copyWith(
      filters: filters,
      isLoading: !_localDatabaseTreeMode,
      error: null,
      moveAggregates: const [],
    );
    if (_localDatabaseTreeMode) {
      _debounceTimer?.cancel();
      return;
    }
    _scheduleFetch();
  }

  void setLocalDatabaseTreeMode(bool enabled) {
    if (_localDatabaseTreeMode == enabled) return;
    _localDatabaseTreeMode = enabled;
    if (enabled) {
      _debounceTimer?.cancel();
      state = state.copyWith(isLoading: false, error: null);
    } else {
      _clearUnavailableTimeControls();
    }
  }

  void syncLocalPlayerTree(String playerId) {
    if (!isLocalPlayerTreeEnabledFor(playerId)) return;
    final localState = ref.read(playerOpeningTreeProvider(playerId));
    final localMoves = localState.index.movesForFen(
      state.currentFen,
      filters: _localTreeCriteria(state.filters, playerId),
    );
    state = state.copyWith(
      moveAggregates: localMoves,
      isLoading: localState.progress.isRunning,
      error:
          localState.progress.status == PlayerOpeningTreeStatus.error
              ? localState.progress.error
              : null,
    );
    _prioritizeLocalTreeGames(
      playerId: playerId,
      fen: state.currentFen,
      moves: state.exploredMoves,
      moveAggregates: localMoves,
      filters: state.filters,
    );
  }

  void _prioritizeLocalTreeGames({
    required String playerId,
    required String fen,
    required List<String> moves,
    required List<MoveAggregate> moveAggregates,
    required GamebaseFilters filters,
  }) {
    ref
        .read(playerOpeningTreeProvider(playerId).notifier)
        .prioritizePositionGames(
          fen: fen,
          moves: moves,
          moveAggregates: moveAggregates,
          filters: _localTreeCriteria(filters, playerId),
        );
  }

  void enableLocalPlayerTree(String playerId) {
    final trimmed = playerId.trim();
    if (trimmed.isEmpty) return;
    _enabledLocalPlayerTreeId = trimmed;
  }

  void disableLocalPlayerTree() {
    if (_enabledLocalPlayerTreeId == null) return;
    _enabledLocalPlayerTreeId = null;
    _clearUnavailableTimeControls();
  }

  /// A speed selected on a local source cannot carry into the API explorer.
  void _clearUnavailableTimeControls() {
    final controls = state.filters.timeControls;
    final available = availableTimeControls;
    if (controls.every(available.contains)) return;
    state = state.copyWith(
      filters: state.filters.copyWith(
        timeControls: controls.where(available.contains).toList(),
      ),
    );
  }

  bool isLocalPlayerTreeEnabledFor(String playerId) {
    final trimmed = playerId.trim();
    return trimmed.isNotEmpty &&
        _enabledLocalPlayerTreeId == trimmed &&
        _localTreePlayerId(state.filters) == trimmed;
  }

  /// Toggle a time control filter
  void toggleTimeControl(TimeControl timeControl) {
    final current = state.filters.timeControls;
    if (current.contains(timeControl)) {
      updateFilters(state.filters.copyWith(timeControls: const []));
    } else {
      updateFilters(state.filters.copyWith(timeControls: [timeControl]));
    }
  }

  /// Toggle a mobile-compatible title quick-filter tier.
  ///
  /// These chips are convenience Elo presets (GM = 2500+, IM = 2400+,
  /// FM = 2300+, CM = 2200+), not literal `whiteTitle`/`blackTitle` filters.
  void toggleTitle(GamebasePlayerTitle title) {
    final currentTier = gamebasePlayerTitleForMinRating(
      state.filters.minRating,
    );
    updateFilters(
      state.filters.copyWith(
        titles: const [],
        minRating: currentTier == title ? null : title.minRating,
        maxRating: null,
      ),
    );
  }

  /// Set rating range filter
  void setRatingRange(int? minRating, int? maxRating) {
    updateFilters(
      state.filters.copyWith(minRating: minRating, maxRating: maxRating),
    );
  }

  /// Set game year range filter.
  void setYearRange(int? yearFrom, int? yearTo) {
    updateFilters(state.filters.copyWith(yearFrom: yearFrom, yearTo: yearTo));
  }

  /// Set the default server-side sort used by position-games queries.
  void setPositionGamesSort(
    GamebaseSortField sortBy,
    GamebaseSortDirection sortDirection,
  ) {
    updateFilters(
      state.filters.copyWith(sortBy: sortBy, sortDirection: sortDirection),
    );
  }

  /// Add a player filter
  void addPlayerFilter(GamebasePlayer player) {
    updateFilters(
      state.filters.copyWith(playerIds: [player.id], selectedPlayers: [player]),
    );
  }

  /// Toggle player color filter (white/black). Toggles off if already set.
  void togglePlayerColor(GamebasePlayerColor color) {
    final current = state.filters.playerColor;
    updateFilters(
      state.filters.copyWith(playerColor: current == color ? null : color),
    );
  }

  /// Toggle game result filter (1-0/0-1/½-½). Toggles off if already set.
  void toggleGameResult(GamebaseGameResult result) {
    final current = state.filters.gameResult;
    updateFilters(
      state.filters.copyWith(gameResult: current == result ? null : result),
    );
  }

  /// Toggle format filter. [isOnline] = true means Online only, false means OTB
  /// only. Passing the currently-selected value toggles back to "all".
  void toggleFormat(bool isOnline) {
    final current = state.filters.isOnline;
    updateFilters(
      state.filters.copyWith(isOnline: current == isOnline ? null : isOnline),
    );
  }

  /// Remove a player filter
  void removePlayerFilter(String playerId) {
    final currentIds = List<String>.from(state.filters.playerIds);
    final currentPlayers = List<GamebasePlayer>.from(
      state.filters.selectedPlayers,
    );

    currentIds.remove(playerId);
    currentPlayers.removeWhere((p) => p.id == playerId);
    updateFilters(
      state.filters.copyWith(
        playerIds: currentIds,
        selectedPlayers: currentPlayers,
        playerColor: null,
      ),
    );
  }

  /// Clear all filters
  void clearFilters() {
    updateFilters(const GamebaseFilters());
  }

  /// Select a game to view
  void selectGame(GamebaseGame game) {
    state = state.copyWith(selectedGame: game);
  }

  /// Clear selected game
  void clearSelectedGame() {
    state = state.copyWith(selectedGame: null);
  }

  /// Refresh current position data
  Future<void> refresh() async {
    await _fetchMoveAggregates();
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    super.dispose();
  }

  String _buildCacheKey({
    required String fen,
    required List<String> exploredMoves,
    required GamebaseFilters filters,
  }) {
    final timeControl =
        filters.timeControls.isNotEmpty
            ? filters.timeControls.first.name
            : 'any';
    final playerId =
        filters.playerIds.isNotEmpty ? filters.playerIds.first : 'any';
    final minRating = filters.minRating?.toString() ?? 'any';
    final maxRating = filters.maxRating?.toString() ?? 'any';

    final color = filters.playerColor?.name ?? 'any';
    final result = filters.gameResult?.apiValue ?? 'any';
    final yearFrom = filters.yearFrom?.toString() ?? 'any';
    final yearTo = filters.yearTo?.toString() ?? 'any';
    final isOnline = filters.isOnline?.toString() ?? 'any';

    return [
      fen,
      exploredMoves.join(','),
      timeControl,
      playerId,
      minRating,
      maxRating,
      color,
      result,
      yearFrom,
      yearTo,
      isOnline,
    ].join('|');
  }

  List<MoveAggregate>? _getFreshCacheEntry(String key) {
    final entry = _positionCache[key];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.cachedAt) > _memoryCacheTtl) {
      _positionCache.remove(key);
      return null;
    }
    return entry.moves;
  }

  void _putCacheEntry(String key, List<MoveAggregate> moves) {
    _positionCache.remove(key);
    _positionCache[key] = _PositionAggregateCacheEntry(
      moves: List<MoveAggregate>.unmodifiable(moves),
      cachedAt: DateTime.now(),
    );
    while (_positionCache.length > _memoryCacheMaxEntries) {
      _positionCache.remove(_positionCache.keys.first);
    }
  }
}

class _PositionAggregateCacheEntry {
  const _PositionAggregateCacheEntry({
    required this.moves,
    required this.cachedAt,
  });

  final List<MoveAggregate> moves;
  final DateTime cachedAt;
}

/// Main provider for Gamebase explorer state.
final gamebaseExplorerProvider = StateNotifierProvider.autoDispose<
  GamebaseExplorerNotifier,
  GamebaseExplorerState
>((ref) => GamebaseExplorerNotifier(ref));

String? _localTreePlayerId(GamebaseFilters filters) {
  final playerId = filters.requestPlayerId?.trim();
  if (playerId == null) return null;
  return playerId.isEmpty ? null : playerId;
}

PlayerOpeningTreeFilterCriteria _localTreeCriteria(
  GamebaseFilters filters,
  String playerId,
) {
  return playerOpeningTreeCriteriaFromFilters(
    filters,
    subjectPlayerId: playerId,
  );
}

final playerOpeningTreeProvider = StateNotifierProvider.family<
  PlayerOpeningTreeBuildController,
  PlayerOpeningTreeState,
  String
>((ref, playerId) => PlayerOpeningTreeBuildController(ref, playerId));

final playerOpeningTreePlayerByTabIdProvider =
    StateProvider<Map<String, String>>((ref) => const <String, String>{});

class PlayerOpeningTreeBuildController
    extends StateNotifier<PlayerOpeningTreeState> {
  PlayerOpeningTreeBuildController(this._ref, this._playerId)
    : super(PlayerOpeningTreeState(playerId: _playerId));

  static const int _maxPly = 24;
  static const int _pageSize = 1000;
  static const int _hydrateConcurrency = 4;
  static const int _gamesPublishPageInterval = 4;
  static const int _priorityGamesPageSize = 50;
  static const int _priorityMoveFanoutThreshold = 2;
  static const Duration _pollInterval = Duration(seconds: 1);

  final Ref _ref;
  final String _playerId;
  String? get _memorialSourceIdentity =>
      memorialSourceIdentityFromTreeScope(_playerId);
  int _generation = 0;
  int? _gamesDownloadGeneration;
  bool _gamesDownloadRequested = false;
  final Set<String> _priorityGameKeys = <String>{};

  void start({bool force = false}) {
    if (!force &&
        (state.progress.status == PlayerOpeningTreeStatus.building ||
            state.progress.status == PlayerOpeningTreeStatus.complete)) {
      _log(
        'start skipped player=$_playerId force=$force '
        'status=${state.progress.status.name} treeId=${state.treeId}',
      );
      return;
    }
    final generation = ++_generation;
    _gamesDownloadGeneration = null;
    _gamesDownloadRequested = false;
    _priorityGameKeys.clear();
    _log(
      'start player=$_playerId generation=$generation force=$force '
      'requestForceRebuild=false maxPly=$_maxPly',
    );
    state = PlayerOpeningTreeState(
      playerId: _playerId,
      progress: const PlayerOpeningTreeProgress(
        status: PlayerOpeningTreeStatus.building,
      ),
    );
    unawaited(_run(generation));
  }

  void retry() => start(force: true);

  void requestGamesDownload() {
    if (state.progress.status == PlayerOpeningTreeStatus.idle ||
        state.progress.status == PlayerOpeningTreeStatus.canceled ||
        state.progress.status == PlayerOpeningTreeStatus.error) {
      start();
    }
    _gamesDownloadRequested = true;
    _startGamesDownloadIfReady(_generation);
  }

  void retryGamesDownload() {
    if (!state.progress.gamesDownloadFailed) return;
    _gamesDownloadGeneration = null;
    state = state.copyWith(
      progress: state.progress.copyWith(gamesDownloadFailed: false),
    );
    requestGamesDownload();
  }

  void cancel() {
    _generation++;
    state = state.copyWith(
      progress: state.progress.copyWith(
        status: PlayerOpeningTreeStatus.canceled,
        error: null,
      ),
    );
  }

  void clear() {
    _generation++;
    _gamesDownloadGeneration = null;
    _gamesDownloadRequested = false;
    _priorityGameKeys.clear();
    state = PlayerOpeningTreeState(playerId: _playerId);
  }

  void prioritizePositionGames({
    required String fen,
    required List<String> moves,
    required List<MoveAggregate> moveAggregates,
    required PlayerOpeningTreeFilterCriteria filters,
  }) {
    if (_memorialSourceIdentity != null) {
      requestGamesDownload();
      return;
    }
    if (!mounted ||
        state.progress.status != PlayerOpeningTreeStatus.complete ||
        state.progress.gamesDownloadComplete ||
        moveAggregates.isEmpty ||
        moveAggregates.length > _priorityMoveFanoutThreshold) {
      return;
    }
    if (state.index.gamesCountForFen(fen, filters: filters) > 0) return;

    final ucis = <String>[
      '',
      for (final aggregate in moveAggregates)
        if (aggregate.uci.trim().isNotEmpty) aggregate.uci.trim().toLowerCase(),
    ];
    final key = [
      state.treeId ?? '',
      _positionKeyForComparison(fen),
      moves.join(','),
      ucis.join(','),
      filters.timeControl?.name ?? '',
      filters.color ?? '',
      filters.result ?? '',
      filters.minRating?.toString() ?? '',
      filters.maxRating?.toString() ?? '',
      filters.yearFrom?.toString() ?? '',
      filters.yearTo?.toString() ?? '',
      filters.isOnline?.toString() ?? '',
      filters.playerIds.join(','),
      filters.playerFideIds.join(','),
      filters.playerNames.join(','),
    ].join('|');
    if (!_priorityGameKeys.add(key)) return;

    _log(
      'priority games request player=$_playerId '
      'fen=${_positionKeyForComparison(fen)} moves=${moves.length} '
      'fanout=${moveAggregates.length}',
    );
    unawaited(_runPriorityPositionGames(key, fen, moves, ucis, filters));
  }

  Future<void> _run(int generation) async {
    try {
      final repository = _ref.read(gamebaseRepositoryProvider);
      _log('build request player=$_playerId generation=$generation');
      final memorialSourceIdentity = _memorialSourceIdentity;
      final buildResponse =
          memorialSourceIdentity == null
              ? await repository.startPlayerOpeningTreeBuild(
                playerId: _playerId,
                maxPly: _maxPly,
                forceRebuild: false,
              )
              : await repository.startMemorialOpeningTreeBuild(
                sourceIdentity: memorialSourceIdentity,
                maxPly: _maxPly,
                forceRebuild: false,
              );
      if (!mounted || generation != _generation) return;

      final buildData = _responseData(buildResponse);
      final treeId = buildData['treeId']?.toString().trim() ?? '';
      _log(
        'build response player=$_playerId generation=$generation '
        'treeId=$treeId status=${buildData['status']} maxPly=${buildData['maxPly']}',
      );
      if (treeId.isEmpty) {
        throw Exception('Backend did not return a player tree id.');
      }

      state = state.copyWith(treeId: treeId);

      var pollCount = 0;
      while (mounted && generation == _generation) {
        pollCount += 1;
        final statusResponse =
            memorialSourceIdentity == null
                ? await repository.getPlayerOpeningTreeStatus(
                  playerId: _playerId,
                  treeId: treeId,
                )
                : await repository.getMemorialOpeningTreeStatus(
                  sourceIdentity: memorialSourceIdentity,
                  treeId: treeId,
                );
        if (!mounted || generation != _generation) return;

        final statusData = _responseData(statusResponse);
        final status =
            statusData['status']?.toString().trim().toLowerCase() ?? '';
        _log(
          'poll #$pollCount player=$_playerId generation=$generation '
          'treeId=$treeId status=$status',
        );
        if (status == 'error') {
          throw Exception(
            statusData['error']?.toString().trim().isNotEmpty == true
                ? statusData['error'].toString()
                : 'Backend tree build failed.',
          );
        }

        final treeResponse =
            memorialSourceIdentity == null
                ? await repository.getPlayerOpeningTree(
                  playerId: _playerId,
                  treeId: treeId,
                )
                : await repository.getMemorialOpeningTree(
                  sourceIdentity: memorialSourceIdentity,
                  treeId: treeId,
                );
        if (!mounted || generation != _generation) return;
        if (treeResponse != null) {
          _log(
            'download ready player=$_playerId generation=$generation '
            'treeId=$treeId poll=$pollCount',
          );
          _completeFromTreeResponse(treeId, treeResponse);
          _startGamesDownloadIfReady(generation);
          return;
        }
        _log(
          'download not ready player=$_playerId generation=$generation '
          'treeId=$treeId poll=$pollCount nextPollIn=${_pollInterval.inMilliseconds}ms',
        );

        state = state.copyWith(
          treeId: treeId,
          progress: const PlayerOpeningTreeProgress(
            status: PlayerOpeningTreeStatus.building,
          ),
        );
        await Future<void>.delayed(_pollInterval);
      }
      _log(
        'poll loop exited player=$_playerId generation=$generation '
        'currentGeneration=$_generation mounted=$mounted',
      );
    } catch (e) {
      if (!mounted || generation != _generation) return;
      final message = _playerTreeErrorMessage(e);
      _log(
        'error player=$_playerId generation=$generation '
        'treeId=${state.treeId} error=$message',
      );
      state = state.copyWith(
        progress: state.progress.copyWith(
          status: PlayerOpeningTreeStatus.error,
          error: message,
        ),
      );
    }
  }

  void _startGamesDownloadIfReady(int generation) {
    if (!_gamesDownloadRequested ||
        !mounted ||
        generation != _generation ||
        _gamesDownloadGeneration == generation ||
        state.progress.status != PlayerOpeningTreeStatus.complete ||
        state.progress.gamesDownloadComplete ||
        state.progress.gamesDownloadFailed) {
      return;
    }
    _gamesDownloadGeneration = generation;
    unawaited(_downloadGamesInBackground(generation));
  }

  Future<void> _downloadGamesInBackground(int generation) async {
    var fetched = 0;
    var processed = 0;
    var skipped = 0;
    var pageNumber = 0;
    var gamesIndex = const PlayerOpeningTreeGamesIndex.empty();
    final seenGameIds = <String>{};

    try {
      while (mounted && generation == _generation) {
        final repository = _ref.read(gamebaseRepositoryProvider);
        final memorialSourceIdentity = _memorialSourceIdentity;
        final response =
            memorialSourceIdentity == null
                ? await repository.getPlayerGames(
                  playerId: _playerId,
                  color: 'all',
                  pageNumber: pageNumber,
                  pageSize: _pageSize,
                  includeData: true,
                )
                : await repository.getMemorialPlayerGames(
                  sourceIdentity: memorialSourceIdentity,
                  color: 'all',
                  pageNumber: pageNumber,
                  pageSize: 100,
                  includeData: true,
                );
        if (!mounted || generation != _generation) return;

        final pageRows = _rowsFromPlayerGamesResponse(response);
        final rows = <Map<String, dynamic>>[];
        for (final row in pageRows) {
          final id = row['id']?.toString().trim();
          if (id == null || id.isEmpty || !seenGameIds.add(id)) continue;
          rows.add(row);
        }

        final hydrated = await _hydrateRows(rows, generation);
        if (!mounted || generation != _generation) return;

        final batch = await buildPlayerOpeningGamesIndexBatchAsync(hydrated);
        if (!mounted || generation != _generation) return;

        gamesIndex = mergePlayerOpeningGamesIndexes(gamesIndex, batch);
        fetched += rows.length;
        processed += hydrated.length;
        skipped += rows.length - hydrated.length;

        final metadata = response['metadata'];
        final hasMore =
            metadata is Map
                ? _readPlayerOpeningTreeHasMore(metadata) ??
                    pageRows.length >= _pageSize
                : _readPlayerOpeningTreeHasMore(response) ??
                    pageRows.length >= _pageSize;
        final shouldPublish =
            pageNumber == 0 ||
            !hasMore ||
            (pageNumber + 1) % _gamesPublishPageInterval == 0;
        if (shouldPublish) {
          final combinedGames = mergePlayerOpeningGamesIndexes(
            state.index.toGamesIndex(),
            gamesIndex,
          );
          final nextIndex = state.index.copyWithGames(combinedGames);
          state = state.copyWith(
            index: nextIndex,
            progress: state.progress.copyWith(
              status: PlayerOpeningTreeStatus.complete,
              currentPage: pageNumber,
              fetchedGames: fetched,
              processedGames: processed,
              skippedGames: skipped,
              indexedPositions: nextIndex.positionCount,
            ),
          );
        }
        _log(
          'games batch player=$_playerId page=$pageNumber '
          'rows=${rows.length} hydrated=${hydrated.length} '
          'downloadedGames=${gamesIndex.gameCount} '
          'gamePositions=${gamesIndex.positionCount} publish=$shouldPublish',
        );
        if (!hasMore) break;
        pageNumber += 1;
      }
      if (!mounted || generation != _generation) return;
      final combinedGames = mergePlayerOpeningGamesIndexes(
        state.index.toGamesIndex(),
        gamesIndex,
      );
      final nextIndex = state.index.copyWithGames(combinedGames);
      state = state.copyWith(
        index: nextIndex,
        progress: state.progress.copyWith(
          status: PlayerOpeningTreeStatus.complete,
          currentPage: pageNumber,
          fetchedGames: fetched,
          processedGames: processed,
          skippedGames: skipped,
          indexedPositions: nextIndex.positionCount,
          gamesDownloadComplete: true,
        ),
      );
      _log(
        'games complete player=$_playerId fetched=$fetched '
        'processed=$processed skipped=$skipped',
      );
    } catch (e) {
      if (!mounted || generation != _generation) return;
      _log('games background error player=$_playerId error=$e');
      state = state.copyWith(
        progress: state.progress.copyWith(
          status: PlayerOpeningTreeStatus.complete,
          gamesDownloadFailed: true,
        ),
      );
    }
  }

  Future<List<Map<String, dynamic>>> _hydrateRows(
    List<Map<String, dynamic>> rows,
    int generation,
  ) async {
    final output = <Map<String, dynamic>>[];
    for (var i = 0; i < rows.length; i += _hydrateConcurrency) {
      if (generation != _generation) return output;
      final chunk = rows.sublist(
        i,
        (i + _hydrateConcurrency).clamp(0, rows.length).toInt(),
      );
      final hydrated = await Future.wait(
        chunk.map(_hydrateRow),
        eagerError: false,
      );
      output.addAll(hydrated.whereType<Map<String, dynamic>>());
    }
    return output;
  }

  Future<void> _runPriorityPositionGames(
    String key,
    String fen,
    List<String> moves,
    List<String> ucis,
    PlayerOpeningTreeFilterCriteria filters,
  ) async {
    try {
      final repository = _ref.read(gamebaseRepositoryProvider);
      final allRows = <Map<String, dynamic>>[];
      final seen = <String>{};

      state = state.copyWith(
        progress: state.progress.copyWith(
          priorityColor: filters.color,
          priorityFetchedGames: 0,
          priorityTotalGames: null,
        ),
      );

      for (final uci in ucis) {
        if (!mounted || state.progress.gamesDownloadComplete) return;
        final response = await repository.getPositionGames(
          fen: fen,
          moves: moves,
          uci: uci.isEmpty ? null : uci,
          playerId: _playerId,
          timeControl: filters.timeControl,
          color: filters.color,
          result: filters.result,
          minRating: filters.minRating,
          maxRating: filters.maxRating,
          yearFrom: filters.yearFrom,
          yearTo: filters.yearTo,
          isOnline: filters.isOnline,
          sortBy: GamebaseSortField.date,
          sortDirection: GamebaseSortDirection.desc,
          pageNumber: 0,
          pageSize: _priorityGamesPageSize,
          notationPlies: 40,
        );
        for (final row in response.data) {
          final id = row['id']?.toString().trim();
          if (id == null || id.isEmpty || !seen.add(id)) continue;
          allRows.add(Map<String, dynamic>.from(row));
        }
        state = state.copyWith(
          progress: state.progress.copyWith(
            priorityFetchedGames: allRows.length,
            priorityTotalGames: response.metadata.totalCount,
          ),
        );
      }

      final hydrated = await _hydrateRows(allRows, _generation);
      if (!mounted || hydrated.isEmpty) return;
      final batch = await buildPlayerOpeningGamesIndexBatchAsync(hydrated);
      if (!mounted || batch.gameCount == 0) return;

      final nextGames = mergePlayerOpeningGamesIndexes(
        state.index.toGamesIndex(),
        batch,
      );
      final nextIndex = state.index.copyWithGames(nextGames);
      state = state.copyWith(
        index: nextIndex,
        progress: state.progress.copyWith(
          indexedPositions: nextIndex.positionCount,
          priorityFetchedGames: hydrated.length,
        ),
      );
      _log(
        'priority games merged player=$_playerId rows=${allRows.length} '
        'hydrated=${hydrated.length} downloadedGames=${nextGames.gameCount}',
      );
    } catch (e) {
      _priorityGameKeys.remove(key);
      _log('priority games error player=$_playerId error=$e');
    }
  }

  Future<Map<String, dynamic>?> _hydrateRow(Map<String, dynamic> row) async {
    final directPgn = row['pgn']?.toString();
    final data = row['data'];
    if (pgnHasMoves(directPgn) ||
        (data is Map &&
            pgnHasMoves(
              buildPgnFromGamebaseData(Map<String, dynamic>.from(data)),
            ))) {
      return row;
    }

    final id = row['id']?.toString().trim();
    if (id == null || id.isEmpty) return null;
    final full = await _ref.read(gamebaseRepositoryProvider).getGameWithPgn(id);
    if (full == null) return null;

    final pgn =
        pgnHasMoves(full.pgn) ? full.pgn : buildPgnFromGamebaseData(full.data);
    if (!pgnHasMoves(pgn)) return null;

    return <String, dynamic>{
      ...row,
      'id': full.id,
      'date': full.date.toIso8601String(),
      'result': full.resultDisplay,
      'timeControl': full.timeControl.name.toUpperCase(),
      'whitePlayerId': full.whitePlayerId ?? row['whitePlayerId'],
      'blackPlayerId': full.blackPlayerId ?? row['blackPlayerId'],
      'white': full.whiteName ?? row['white'] ?? row['whiteName'],
      'black': full.blackName ?? row['black'] ?? row['blackName'],
      'whiteElo': full.whiteElo ?? row['whiteElo'],
      'blackElo': full.blackElo ?? row['blackElo'],
      'eco': full.eco ?? row['eco'],
      'opening': full.opening ?? row['opening'],
      'variation': full.variation ?? row['variation'],
      'event': full.event ?? row['event'],
      'site': full.site ?? row['site'],
      'data': full.data ?? row['data'],
      'pgn': pgn,
    };
  }

  void _completeFromTreeResponse(
    String treeId,
    Map<String, dynamic> treeResponse,
  ) {
    final snapshot = PlayerOpeningTreeSnapshot.fromJson(
      _responseData(treeResponse),
    );
    final index = PlayerOpeningTreeIndex.fromSnapshot(snapshot);
    _log(
      'complete player=$_playerId treeId=$treeId '
      'nodes=${snapshot.nodes.length} positions=${index.positionCount} '
      'rootNodeId=${snapshot.rootNodeId} maxPly=${snapshot.maxPly}',
    );
    state = PlayerOpeningTreeState(
      playerId: _playerId,
      treeId: treeId,
      index: index,
      progress: PlayerOpeningTreeProgress(
        status: PlayerOpeningTreeStatus.complete,
        indexedPositions: index.positionCount,
        processedGames: index.positionCount,
        gamesDownloadComplete: false,
        error: null,
      ),
    );
  }

  void _log(String message) {
    if (kDebugMode) debugPrint('[PlayerOpeningTree] $message');
  }
}

String _playerTreeErrorMessage(Object error) {
  if (error is DioException) {
    final statusCode = error.response?.statusCode;
    final body = error.response?.data?.toString().trim();
    final bodyText = body == null || body.isEmpty ? '' : ' body=$body';
    return 'HTTP ${statusCode ?? 'unknown'} ${error.type.name}$bodyText';
  }
  return error.toString().replaceFirst('Exception: ', '');
}

Map<String, dynamic> _responseData(Map<String, dynamic> response) {
  final data = response['data'];
  if (data is Map) return Map<String, dynamic>.from(data);
  return response;
}

List<Map<String, dynamic>> _rowsFromPlayerGamesResponse(
  Map<String, dynamic> response,
) {
  final data = response['data'];
  if (data is! List) return const <Map<String, dynamic>>[];
  return data
      .whereType<Map>()
      .map((row) => Map<String, dynamic>.from(row))
      .where((row) => (row['id']?.toString().trim() ?? '').isNotEmpty)
      .toList(growable: false);
}

bool? _readPlayerOpeningTreeHasMore(Map<dynamic, dynamic> values) {
  for (final key in const <String>['hasMore', 'has_more', 'hasNextPage']) {
    final parsed = _readNullableBool(values[key]);
    if (parsed != null) return parsed;
  }
  return null;
}

bool? _readNullableBool(Object? value) {
  if (value is bool) return value;
  final raw = value?.toString().trim().toLowerCase();
  if (raw == null || raw.isEmpty) return null;
  if (raw == 'true' || raw == '1' || raw == 'yes') return true;
  if (raw == 'false' || raw == '0' || raw == 'no') return false;
  return null;
}

/// Provider for managing the current page index of the opening explorer panels (0: Moves, 1: Notation).
final explorerPageIndexProvider = StateProvider.autoDispose<int>((ref) => 0);

/// Provider for searching players.
final playerSearchProvider = FutureProvider.autoDispose
    .family<List<GamebasePlayer>, String>((ref, query) async {
      if (query.isEmpty || query.length < 2) return [];

      final repository = ref.read(gamebaseRepositoryProvider);
      return repository.getPlayers(name: query, pageSize: 20);
    });

/// Provider for fetching a single player by ID.
final playerByIdProvider = FutureProvider.autoDispose
    .family<GamebasePlayer?, String>((ref, playerId) async {
      final repository = ref.read(gamebaseRepositoryProvider);
      return repository.getPlayerById(playerId);
    });

/// Provider for fetching a single game by ID.
final gameByIdProvider = FutureProvider.autoDispose
    .family<GamebaseGame?, String>((ref, gameId) async {
      final repository = ref.read(gamebaseRepositoryProvider);
      return repository.getGameById(gameId);
    });

/// Fetches a lightweight game "preview" by game UUID via global search.
///
/// Gamebase `/api/game/{id}` can fail in production; global search can still
/// return stable metadata (date/players/opening) for a specific UUID.
final gamePreviewByIdProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>?, String>((ref, gameId) async {
      if (gameId.trim().isEmpty) return null;

      final repository = ref.read(gamebaseRepositoryProvider);
      final response = await repository.globalSearch(
        query: gameId.trim(),
        pageNumber: 1,
        pageSize: 5,
      );

      for (final r in response.results) {
        if (r.resource != 'game') continue;
        final preview = r.preview ?? const <String, dynamic>{};
        final id = preview['id']?.toString() ?? r.id;
        if (id == gameId) {
          return <String, dynamic>{'id': id, ...preview};
        }
      }

      return null;
    });

/// Fetches a full game with PGN by game UUID.
/// Returns null if the game cannot be fetched (e.g., API error).
final gameWithPgnByIdProvider = FutureProvider.autoDispose
    .family<GamebaseGameWithPgn?, String>((ref, gameId) async {
      if (gameId.trim().isEmpty) return null;

      final repository = ref.read(gamebaseRepositoryProvider);
      return repository.getGameWithPgn(gameId.trim());
    });

/// Rows per page in a desktop position-games table
/// (`DesktopPositionGamesTable`).
const int kDesktopPositionGamesPageSize = 25;

/// Plies of UCI continuation asked for per row on first paint of a desktop
/// position-games table. The full PGN continuation is still lazy-loaded when
/// a row is previewed.
const int kDesktopPositionGamesNotationPlies = 16;

class GamebasePositionGamesQuery {
  final String fen;
  final List<String> moves;
  final String? uci;
  final TimeControl? timeControl;
  final String? playerId;
  final String? color;
  final String? result;
  final bool? isOnline;
  final int? minRating;
  final int? maxRating;
  final int? yearFrom;
  final int? yearTo;
  final GamebaseSortField sortBy;
  final GamebaseSortDirection sortDirection;
  final int pageNumber; // 0-indexed
  final int pageSize;

  /// Plies of continuation to ask the server to include per row, in UCI
  /// notation, starting from the queried position. `0` (default) keeps the
  /// payload byte-for-byte identical to pre-1.1.0; the desktop position-
  /// games rail passes a short first-paint slice and lazy-loads the full PGN
  /// continuation only when the user previews a row.
  final int notationPlies;
  final bool useFenEndpoint;

  const GamebasePositionGamesQuery({
    required this.fen,
    this.moves = const <String>[],
    this.uci,
    this.timeControl,
    this.playerId,
    this.color,
    this.result,
    this.isOnline,
    this.minRating,
    this.maxRating,
    this.yearFrom,
    this.yearTo,
    this.sortBy = GamebaseSortField.date,
    this.sortDirection = GamebaseSortDirection.desc,
    this.pageNumber = 0,
    this.pageSize = 20,
    this.notationPlies = 0,
    this.useFenEndpoint = false,
  });

  /// The page a desktop position-games table (`DesktopPositionGamesTable`)
  /// asks the global database for. The table and every warm-up of it build
  /// their query here, so a warmed page is the page the table reads.
  ///
  /// [sortBy] / [sortDirection] default to the explorer filters' sort (a
  /// column-header override passes its own).
  factory GamebasePositionGamesQuery.desktopTablePage({
    required String fen,
    required GamebaseFilters filters,
    List<String> moves = const <String>[],
    String? uci,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    int pageNumber = 0,
  }) {
    return GamebasePositionGamesQuery(
      fen: fen,
      moves: moves,
      uci: uci,
      pageNumber: pageNumber,
      pageSize: kDesktopPositionGamesPageSize,
      timeControl:
          filters.timeControls.isNotEmpty ? filters.timeControls.first : null,
      playerId: filters.playerIds.isNotEmpty ? filters.playerIds.first : null,
      color: switch (filters.playerColor) {
        GamebasePlayerColor.white => 'white',
        GamebasePlayerColor.black => 'black',
        null => null,
      },
      result: filters.gameResult?.apiValue,
      minRating: filters.minRating,
      maxRating: filters.maxRating,
      yearFrom: filters.yearFrom,
      yearTo: filters.yearTo,
      isOnline: filters.isOnline,
      sortBy: sortBy ?? filters.sortBy,
      sortDirection: sortDirection ?? filters.sortDirection,
      notationPlies: kDesktopPositionGamesNotationPlies,
    );
  }

  /// This query at [page] (0-indexed), every other field unchanged.
  GamebasePositionGamesQuery withPage(int page) => GamebasePositionGamesQuery(
    fen: fen,
    moves: List<String>.unmodifiable(moves),
    uci: uci,
    timeControl: timeControl,
    playerId: playerId,
    color: color,
    result: result,
    isOnline: isOnline,
    minRating: minRating,
    maxRating: maxRating,
    yearFrom: yearFrom,
    yearTo: yearTo,
    sortBy: sortBy,
    sortDirection: sortDirection,
    pageNumber: page,
    pageSize: pageSize,
    notationPlies: notationPlies,
    useFenEndpoint: useFenEndpoint,
  );

  @override
  bool operator ==(Object other) {
    return other is GamebasePositionGamesQuery &&
        other.fen == fen &&
        listEquals(other.moves, moves) &&
        other.uci == uci &&
        other.timeControl == timeControl &&
        other.playerId == playerId &&
        other.color == color &&
        other.result == result &&
        other.isOnline == isOnline &&
        other.minRating == minRating &&
        other.maxRating == maxRating &&
        other.yearFrom == yearFrom &&
        other.yearTo == yearTo &&
        other.sortBy == sortBy &&
        other.sortDirection == sortDirection &&
        other.pageNumber == pageNumber &&
        other.pageSize == pageSize &&
        other.notationPlies == notationPlies &&
        other.useFenEndpoint == useFenEndpoint;
  }

  @override
  int get hashCode => Object.hash(
    fen,
    Object.hashAll(moves),
    uci,
    timeControl,
    playerId,
    color,
    result,
    isOnline,
    minRating,
    maxRating,
    yearFrom,
    yearTo,
    sortBy,
    sortDirection,
    pageNumber,
    pageSize,
    notationPlies,
    useFenEndpoint,
  );
}

/// One page of games for a position, straight from the server.
///
/// Requests go through [ExplorerGamesCache.fetch], so an identical request
/// already in flight (a warm-up, another games table) is shared, and first
/// pages are remembered for an instant paint next time. The value here is
/// always a server answer, never a saved copy: callers that want to paint a
/// saved first page first ask [ExplorerGamesCache.peek] themselves.
///
/// A settled page stays alive for [kExplorerGamesRetainFor] with nothing
/// watching it, as it always did, so stepping back through a line answers
/// from memory with no request, and is released after that.
final positionGamesProvider = FutureProvider.autoDispose
    .family<GamebaseSearchQueryResponse, GamebasePositionGamesQuery>((
      ref,
      query,
    ) async {
      final cache = ref.read(explorerGamesCacheProvider);
      final keepAliveLink = ref.keepAlive();
      try {
        final response = await cache.fetch(query);
        cache.retain(keepAliveLink);
        return response;
      } catch (_) {
        keepAliveLink.close();
        rethrow;
      }
    });

/// A UCI move, checked for every ply of the line on every step.
final _kGamebaseUciPattern = RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$');
