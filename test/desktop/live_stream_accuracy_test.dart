import 'dart:async';
import 'dart:convert';

import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/services/direct_broadcast_stream.dart';
import 'package:chessever/desktop/services/direct_broadcast_transport.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart'
    show exportGameToPgn;
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';

void main() {
  group('broadcast result metadata', () {
    final finished = <String, dynamic>{
      'Result': '1-0',
      ChessGame.metadataIsLiveKey: false,
      ChessGame.metadataAllowMainlineExtensionKey: true,
    };

    test('unknown and missing statuses preserve a terminal result', () {
      for (final status in <String?>[null, '', 'future-server-value']) {
        expect(
          mergeRecognizedLiveStatusMetadata(
            currentMetadata: finished,
            rawStatus: status,
          ),
          isNull,
          reason: 'status=$status',
        );
      }
    });

    test('normalizes every recognized broadcast result to PGN metadata', () {
      final expected = <String, String>{
        'live': '*',
        'W': '1-0',
        'B': '0-1',
        'D': '1/2-1/2',
      };

      for (final entry in expected.entries) {
        final merged = mergeRecognizedLiveStatusMetadata(
          currentMetadata: const <String, dynamic>{},
          rawStatus: entry.key,
        );
        expect(merged, isNotNull, reason: 'status=${entry.key}');
        expect(merged!['Result'], entry.value);
        expect(merged[ChessGame.metadataIsLiveKey], entry.key == 'live');
      }
    });

    test('accepted terminal row wins over a lagging PGN result', () {
      final finalized = finalizeBroadcastPgnMetadata(
        parsedMetadata: <String, dynamic>{
          'Result': '*',
          ChessGame.metadataIsLiveKey: true,
          ChessGame.metadataAllowMainlineExtensionKey: false,
        },
        acceptedLiveStatus: '1-0',
      );

      expect(finalized['Result'], '1-0');
      expect(finalized[ChessGame.metadataIsLiveKey], isFalse);
      expect(finalized[ChessGame.metadataAllowMainlineExtensionKey], isTrue);
    });

    test(
      'unconfirmed database snapshots with an undecided result remain editable',
      () {
        final parsed = ChessGame.fromPgn(
          'database-snapshot',
          '[Result "*"]\n\n1. e4 *',
        );
        final metadata = finalizeBroadcastPgnMetadata(
          parsedMetadata: parsed.metadata,
          acceptedLiveStatus: null,
        );
        final navigator = ChessGameNavigator(
          parsed.copyWith(metadata: metadata),
        )..goToTail();

        navigator.makeOrGoToMove('e7e5');

        expect(metadata[ChessGame.metadataIsLiveKey], isFalse);
        expect(metadata[ChessGame.metadataAllowMainlineExtensionKey], isTrue);
        expect(navigator.state.game.mainline.map((move) => move.san), [
          'e4',
          'e5',
        ]);
        expect(navigator.state.game.mainline.first.variations, isNull);
        expect(navigator.state.movePointer, [1]);
      },
    );

    test('accepted live snapshots keep the broadcast mainline protected', () {
      final parsed = ChessGame.fromPgn(
        'live-snapshot',
        '[Result "*"]\n\n1. e4 *',
      );
      final metadata = finalizeBroadcastPgnMetadata(
        parsedMetadata: parsed.metadata,
        acceptedLiveStatus: 'live',
      );
      final navigator = ChessGameNavigator(parsed.copyWith(metadata: metadata))
        ..goToTail();

      navigator.makeOrGoToMove('e7e5');

      expect(metadata[ChessGame.metadataIsLiveKey], isTrue);
      expect(metadata[ChessGame.metadataAllowMainlineExtensionKey], isFalse);
      expect(navigator.state.game.mainline.map((move) => move.san), ['e4']);
      expect(
        navigator.state.game.mainline.first.variations!.single.single.san,
        'e5',
      );
      expect(navigator.state.movePointer, [0, 0, 0]);
    });

    test('database context never inherits an ongoing source status', () {
      expect(
        resolveInitialBoardPgnLiveStatus(
          acceptedLiveStatus: null,
          isDatabaseSnapshot: true,
          gameId: 'bound-game',
          sourceGameStatus: GameStatus.ongoing,
          parsedResult: '*',
        ),
        isNull,
      );
      expect(
        isDatabaseBoardSnapshot(
          const BoardTabGameArgs(
            pgn: '',
            label: 'database',
            whiteName: '',
            blackName: '',
            databaseGamesContinuation: BoardTabGamesContinuation.twicDatabase(),
          ),
        ),
        isTrue,
      );
    });

    test('bound broadcasts stay protected before their first realtime row', () {
      expect(
        resolveInitialBoardPgnLiveStatus(
          acceptedLiveStatus: null,
          isDatabaseSnapshot: false,
          gameId: 'bound-live-game',
          sourceGameStatus: GameStatus.ongoing,
          parsedResult: '*',
        ),
        '*',
      );
      expect(
        resolveInitialBoardPgnLiveStatus(
          acceptedLiveStatus: null,
          isDatabaseSnapshot: false,
          gameId: 'bound-live-game-without-row',
          sourceGameStatus: null,
          parsedResult: '*',
        ),
        '*',
      );
    });

    // Gamebase kept `result: W` for Robson-So (US Ch 2026 R7) after a
    // re-import corrected its PGN to 0-1, and the Board showed 1-0.
    test('a decided PGN result beats a stale finished source status', () {
      expect(
        resolveInitialBoardPgnLiveStatus(
          acceptedLiveStatus: null,
          isDatabaseSnapshot: false,
          gameId: 'gamebase-game',
          sourceGameStatus: GameStatus.whiteWins,
          parsedResult: '0-1',
        ),
        '0-1',
      );
      expect(
        resolveSourceStatusAgainstPgnResult(
          sourceGameStatus: GameStatus.whiteWins,
          parsedResult: '0-1',
        ),
        GameStatus.blackWins,
      );
    });

    test('a finished source status still fills an undecided PGN', () {
      expect(
        resolveInitialBoardPgnLiveStatus(
          acceptedLiveStatus: null,
          isDatabaseSnapshot: false,
          gameId: 'finished-game',
          sourceGameStatus: GameStatus.blackWins,
          parsedResult: '*',
        ),
        '0-1',
      );
    });

    test('an ongoing source status keeps protecting a decided PGN', () {
      expect(
        resolveSourceStatusAgainstPgnResult(
          sourceGameStatus: GameStatus.ongoing,
          parsedResult: '1-0',
        ),
        GameStatus.ongoing,
      );
      expect(
        resolveInitialBoardPgnLiveStatus(
          acceptedLiveStatus: '0-1',
          isDatabaseSnapshot: false,
          gameId: 'live-game',
          sourceGameStatus: GameStatus.whiteWins,
          parsedResult: '1-0',
        ),
        '0-1',
      );
    });
  });

  test('missing clocks cannot fabricate a terminal live-game result', () {
    final missingClocks = _liveGame(
      pgn: '1. e4 *',
      fen: _afterE4,
      lastMove: 'e2e4',
      lastMoveTime: DateTime.utc(2026, 7, 18, 12),
      whiteClockSeconds: 300,
      blackClockSeconds: 300,
    ).copyWith(clearWhiteClockSeconds: true, clearBlackClockSeconds: true);

    expect(missingClocks.gameStatus, GameStatus.ongoing);
    expect(missingClocks.effectiveGameStatus, GameStatus.ongoing);

    final knownZeroClocks = missingClocks.copyWith(
      whiteClockSeconds: 0,
      blackClockSeconds: 0,
    );
    expect(
      knownZeroClocks.effectiveGameStatus,
      GameStatus.ongoing,
      reason: 'Clock zero plus material balance cannot prove a chess result.',
    );
    expect(
      TournamentGameSummary.fromGamesTourModel(knownZeroClocks).status,
      GameStatus.ongoing,
      reason: 'Navigation state must use the authoritative server status.',
    );
    expect(
      GameCardData.fromGamesTourModel(knownZeroClocks).status,
      GameStatus.ongoing,
      reason: 'A card must stay live until an authoritative terminal status.',
    );
  });

  test('focused packet is arbitrated against the freshest Board seed', () {
    final retainedCardBase = _liveGame(
      pgn: '1. e4 *',
      fen: _afterE4,
      lastMove: 'e2e4',
      lastMoveTime: DateTime.utc(2026, 1, 1, 12, 0, 5),
      whiteClockSeconds: 296,
      blackClockSeconds: 300,
    );
    final hydratedBoardArgs = _liveGame(
      pgn: '1. e4 e5 2. Nf3 *',
      fen: _afterNf3,
      lastMove: 'g1f3',
      lastMoveTime: DateTime.utc(2026, 1, 1, 12, 0, 10),
      whiteClockSeconds: 292,
      blackClockSeconds: 294,
    );
    const intermediateFirstRow = LiveGameUpdate(
      gameId: 'game-1',
      pgn: '1. e4 e5 *',
      fen: _afterE4E5,
      lastMove: 'e7e5',
      lastMoveTime: '2026-01-01T12:00:06.000Z',
      lastClockWhite: 296,
      lastClockBlack: 294,
      status: 'live',
    );

    final selectedBase = selectFreshestBoardLiveBase(
      currentBase: retainedCardBase,
      argsSeed: hydratedBoardArgs,
    );
    expect(selectedBase, same(hydratedBoardArgs));
    expect(shouldReplaceBaseGame(retainedCardBase, selectedBase!), isTrue);

    final intermediateCandidate = mergeLiveGameUpdateWithBase(
      baseGame: selectedBase,
      update: intermediateFirstRow,
    );
    expect(
      shouldReplaceBaseGame(selectedBase, intermediateCandidate),
      isFalse,
      reason:
          'An intermediate focused row must be compared with the fresher '
          'Board args, not only the retained card base.',
    );
    expect(
      shouldAcceptFocusedLiveCandidate(
        current: selectedBase,
        incoming: intermediateCandidate,
        serverConfirmedRegression: false,
      ),
      isFalse,
    );
    expect(
      shouldAcceptFocusedLiveCandidate(
        current: selectedBase,
        incoming: intermediateCandidate,
        serverConfirmedRegression: true,
      ),
      isTrue,
      reason:
          'An exact current-row read can authorize an intentional takeback '
          'even when ply/time move backwards.',
    );
  });

  test(
    'confirmed takeback truncates live mainline without retaining feed history',
    () {
      final oldGame = ChessGame.fromPgn(
        'game-1',
        '[Result "*"]\n\n1. e4 e5 2. Nf3 Nc6 *',
      );
      final freshGame = ChessGame.fromPgn(
        'game-1',
        '[Result "*"]\n\n1. e4 e5 *',
      );

      final merged = mergeBroadcastUpdateForTesting(oldGame, freshGame);

      expect(merged.mainline.map((move) => move.uci), ['e2e4', 'e7e5']);
      expect(merged.mainline.last.variations, isNull);
    },
  );

  test(
    'root takeback and session round trip retain only the canonical reset',
    () {
      final oldGame = ChessGame.fromPgn(
        'game-1',
        '[Result "*"]\n\n'
            '1. e4 \$1 {root note [%eval 0.25]} '
            'e5 \$2 {reply note [%eval 0.10]} '
            '(1... c5 \$5 {sicilian note [%eval 0.15]}) '
            '2. Nf3 \$3 {knight note [%eval 0.30]} *',
      );
      final emptyLiveGame = ChessGame.fromPgn('game-1', '[Result "*"]\n\n*');

      final rootReset = mergeBroadcastUpdateForTesting(oldGame, emptyLiveGame);
      expect(rootReset.mainline, isEmpty);
      expect(rootReset.detachedRootAnalysis, isNull);
      expect(
        shouldMergeBroadcastTree(gameId: 'game-1', currentGame: rootReset),
        isFalse,
      );

      final serialized = jsonEncode(rootReset.toJson());
      final restoredFromJson = ChessGame.fromJson(
        (jsonDecode(serialized) as Map).cast<String, dynamic>(),
      );
      final repeatedEmpty = mergeBroadcastUpdateForTesting(
        restoredFromJson,
        emptyLiveGame,
      );
      expect(repeatedEmpty.mainline, isEmpty);
      expect(repeatedEmpty.detachedRootAnalysis, isNull);

      final resumedLiveGame = ChessGame.fromPgn(
        'game-1',
        '[Result "*"]\n\n1. e4 *',
      );
      final resumed = mergeBroadcastUpdateForTesting(
        repeatedEmpty,
        resumedLiveGame,
      );

      expect(resumed.mainline.map((move) => move.uci), ['e2e4']);
      expect(resumed.mainline.first.fen, resumedLiveGame.mainline.first.fen);
      expect(resumed.detachedRootAnalysis, isNull);
      expect(resumed.mainline.first.eval, isNull);
      expect(resumed.mainline.first.nags, isNull);
      expect(resumed.mainline.first.comments, isNull);
      expect(resumed.mainline.first.variations, isNull);
    },
  );

  test('a different resumed first move stays the canonical live position', () {
    final oldGame = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 {saved line} e5 *',
    );
    final emptyLiveGame = ChessGame.fromPgn('game-1', '[Result "*"]\n\n*');
    final rootReset = mergeBroadcastUpdateForTesting(oldGame, emptyLiveGame);
    final resumedLiveGame = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. d4 *',
    );

    final resumed = mergeBroadcastUpdateForTesting(rootReset, resumedLiveGame);

    expect(resumed.mainline.map((move) => move.uci), ['d2d4']);
    expect(resumed.mainline.first.fen, resumedLiveGame.mainline.first.fen);
    expect(resumed.mainline.first.variations, isNull);
  });

  test('accepted correction replaces a divergent earlier feed snapshot', () {
    final oldGame = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 e5 2. Nf3 *',
    );
    final correctedGame = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 c5 2. Nf3 *',
    );

    final merged = mergeBroadcastUpdateForTesting(oldGame, correctedGame);

    expect(merged.mainline.map((move) => move.uci), ['e2e4', 'c7c5', 'g1f3']);
    expect(
      merged.mainline.expand((move) => move.variations ?? const []),
      isEmpty,
    );
  });

  test('stale intermediate snapshot cannot survive a canonical correction', () {
    final first = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 e5 2. Nf3 *',
    );
    final staleIntermediate = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 e5 2. Bc4 *',
    );
    final canonical = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 c5 2. Nf3 *',
    );

    final afterIntermediate = mergeBroadcastUpdateForTesting(
      first,
      staleIntermediate,
    );
    final merged = mergeBroadcastUpdateForTesting(afterIntermediate, canonical);

    expect(merged.mainline.map((move) => move.uci), ['e2e4', 'c7c5', 'g1f3']);
    expect(
      merged.mainline.expand((move) => move.variations ?? const []),
      isEmpty,
    );
  });

  test('restored live Board session re-applies the canonical tab PGN', () {
    const canonicalPgn = '[Result "*"]\n\n1. e4 c5 2. Nf3 *';
    final restoredWithLocalBranch = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 c5 (1... e5 2. Nf3) 2. Nf3 *',
    );
    final restored = restoredWithLocalBranch.copyWith(
      metadata: <String, dynamic>{
        ...restoredWithLocalBranch.metadata,
        ChessGame.metadataIsLiveKey: true,
      },
    );
    final roundTripped = ChessGame.fromJson(
      (jsonDecode(jsonEncode(restored.toJson())) as Map)
          .cast<String, dynamic>(),
    );
    final canonical = ChessGame.fromPgn('game-1', canonicalPgn);

    expect(
      shouldCanonicalizeBoardArgsPgn(
        isDatabaseSnapshot: false,
        restoredGameIsLive:
            roundTripped.metadata[ChessGame.metadataIsLiveKey] == true,
        sourceGameStatus: GameStatus.ongoing,
      ),
      isTrue,
    );
    expect(
      doesGameTreeMatchBroadcastPgn(
        game: roundTripped,
        broadcastPgn: canonicalPgn,
      ),
      isFalse,
      reason:
          'An identical saved PGN must not short-circuit a polluted live '
          'session tree.',
    );

    final stayedOnGame = mergeBroadcastUpdateForTesting(
      roundTripped,
      canonical,
    );

    expect(stayedOnGame.mainline.map((move) => move.uci), [
      'e2e4',
      'c7c5',
      'g1f3',
    ]);
    expect(
      stayedOnGame.mainline.expand(
        (move) => move.variations ?? const <ChessLine>[],
      ),
      isEmpty,
    );
  });

  test('finished and database Board args are not canonicalized as live', () {
    expect(
      shouldCanonicalizeBoardArgsPgn(
        isDatabaseSnapshot: false,
        restoredGameIsLive: false,
        sourceGameStatus: GameStatus.whiteWins,
      ),
      isFalse,
    );
    expect(
      shouldCanonicalizeBoardArgsPgn(
        isDatabaseSnapshot: true,
        restoredGameIsLive: true,
        sourceGameStatus: GameStatus.ongoing,
      ),
      isFalse,
    );
  });

  test('source-supplied variation remains part of the accepted PGN', () {
    final oldGame = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 e5 2. Nf3 *',
    );
    final freshGame = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 e5 (1... c5 2. Nf3) 2. Nf3 *',
    );

    final merged = mergeBroadcastUpdateForTesting(oldGame, freshGame);

    expect(merged.mainline.map((move) => move.uci), ['e2e4', 'e7e5', 'g1f3']);
    expect(merged.mainline.first.variations, isNotNull);
    expect(merged.mainline.first.variations!.single.map((move) => move.uci), [
      'c7c5',
      'g1f3',
    ]);
  });

  test('non-live same-game reload retains explicit analysis variations', () {
    final analyzedGame = ChessGame.fromPgn(
      'game-1',
      '[Result "1-0"]\n\n1. e4 e5 (1... c5 2. Nf3) 2. Nf3 1-0',
    );
    final reloadedGame = ChessGame.fromPgn(
      'game-1',
      '[Result "1-0"]\n\n1. e4 e5 2. Nf3 1-0',
    );

    final merged = mergeBroadcastUpdateForTesting(
      analyzedGame,
      reloadedGame,
      preserveExistingAnalysis: true,
    );

    expect(merged.mainline.first.variations, isNotNull);
    expect(merged.mainline.first.variations!.single.map((move) => move.uci), [
      'c7c5',
      'g1f3',
    ]);
  });

  test('matching broadcast moves take only fresh canonical annotations', () {
    final oldGame = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 {local note [%clk 0:05:00]} e5 *',
    );
    final freshGame = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 {broadcast correction [%clk 0:04:58]} e5 *',
    );

    final merged = mergeBroadcastUpdateForTesting(oldGame, freshGame);

    expect(merged.mainline.first.clockTime, freshGame.mainline.first.clockTime);
    expect(
      merged.mainline.first.clockTime,
      isNot(oldGame.mainline.first.clockTime),
    );
    expect(
      (merged.mainline.first.comments ?? const <String>[]).any(
        (comment) => comment.contains('broadcast correction'),
      ),
      isTrue,
    );
    expect(
      (merged.mainline.first.comments ?? const <String>[]).any(
        (comment) => comment.contains('local note'),
      ),
      isFalse,
    );
  });

  test(
    'canonical event refresh preserves proven user edits on unchanged moves',
    () {
      const previousPgn = '[Result "*"]\n\n1. e4 e5 *';
      final previous = ChessGame.fromPgn('game-1', previousPgn);
      final privateLine = ChessGame.fromPgn(
        'private-line',
        '[Result "*"]\n\n1. e4 e5 2. d4 d5 *',
      ).mainline.sublist(2);
      final current = previous.copyWith(
        mainline: <ChessMove>[
          previous.mainline.first.copyWith(
            comments: const <String>['Private event-game note'],
          ),
          previous.mainline[1].copyWith(
            variations: <ChessLine>[privateLine],
            overrideVariations: true,
          ),
        ],
      );
      final fresh = ChessGame.fromPgn(
        'game-1',
        '[Result "*"]\n\n1. e4 e5 2. Nf3 *',
      );

      final reconciled = reconcileCanonicalBroadcastLocalAnnotationsForTesting(
        previousBroadcastPgn: previousPgn,
        currentGame: current,
        freshGame: fresh,
        userNags: const <int, List<int>>{
          0: <int>[16],
        },
      );

      expect(reconciled.game.mainline.map((move) => move.uci), <String>[
        'e2e4',
        'e7e5',
        'g1f3',
      ]);
      expect(
        reconciled.game.mainline.first.comments,
        contains('Private event-game note'),
      );
      expect(
        reconciled.game.mainline[1].variations!.single.map((move) => move.uci),
        <String>['d2d4', 'd7d5'],
      );
      expect(reconciled.userNags, <int, List<int>>{
        0: <int>[16],
      });
      expect(reconciled.hasLocalEdits, isTrue);
    },
  );

  test(
    'finished Event echo retains a private continuation after the canonical tip',
    () {
      const previousPgn = '[Result "1-0"]\n\n1. e4 e5 2. Nf3 Nc6 1-0';
      final current = ChessGame.fromPgn(
        'game-1',
        '[Result "1-0"]\n\n'
            '1. e4 e5 2. Nf3 Nc6 3. Bb5 \$16 {Private continuation} 1-0',
      );
      final fresh = ChessGame.fromPgn('game-1', previousPgn);

      final reconciled = reconcileCanonicalBroadcastLocalAnnotationsForTesting(
        previousBroadcastPgn: previousPgn,
        currentGame: current,
        freshGame: fresh,
        userNags: const <int, List<int>>{
          4: <int>[16],
        },
      );

      expect(reconciled.game.mainline.map((move) => move.uci), <String>[
        'e2e4',
        'e7e5',
        'g1f3',
        'b8c6',
        'f1b5',
      ]);
      expect(
        reconciled.game.mainline.last.comments,
        contains('Private continuation'),
      );
      expect(reconciled.userNags, <int, List<int>>{
        4: <int>[16],
      });
      expect(reconciled.hasLocalEdits, isTrue);
    },
  );

  test(
    'canonical correction drops commentary after move identity diverges',
    () {
      const previousPgn = '[Result "*"]\n\n1. e4 e5 2. Nf3 *';
      final previous = ChessGame.fromPgn('game-1', previousPgn);
      final retainedPrivateLine = ChessGame.fromPgn(
        'retained-private-line',
        '[Result "*"]\n\n1. e4 d6 *',
      ).mainline.sublist(1);
      final droppedPrivateLine = ChessGame.fromPgn(
        'dropped-private-line',
        '[Result "*"]\n\n1. e4 e5 2. Nf3 Nc6 *',
      ).mainline.sublist(3);
      final current = previous.copyWith(
        mainline: <ChessMove>[
          previous.mainline.first.copyWith(
            comments: const <String>['Keep this note'],
            variations: <ChessLine>[retainedPrivateLine],
            overrideVariations: true,
          ),
          previous.mainline[1],
          previous.mainline[2].copyWith(
            comments: const <String>['Drop this stale note'],
            variations: <ChessLine>[droppedPrivateLine],
            overrideVariations: true,
          ),
        ],
      );
      final corrected = ChessGame.fromPgn(
        'game-1',
        '[Result "*"]\n\n1. e4 c5 2. Nf3 *',
      );

      final reconciled = reconcileCanonicalBroadcastLocalAnnotationsForTesting(
        previousBroadcastPgn: previousPgn,
        currentGame: current,
        freshGame: corrected,
        userNags: const <int, List<int>>{
          0: <int>[16],
          2: <int>[18],
        },
      );

      expect(
        reconciled.game.mainline.first.comments,
        contains('Keep this note'),
      );
      expect(
        reconciled.game.mainline.first.variations!.single.single.uci,
        'd7d6',
      );
      expect(reconciled.game.mainline[2].comments, isNull);
      expect(reconciled.game.mainline[2].variations, isNull);
      expect(reconciled.userNags, <int, List<int>>{
        0: <int>[16],
      });
    },
  );

  test(
    'canonical refresh preserves a private extension of a source variation',
    () {
      final previousBase = ChessGame.fromPgn(
        'game-1',
        '[Result "*"]\n\n1. e4 e5 2. Nf3 *',
      );
      final sourceVariation = <ChessMove>[
        ChessGame.fromPgn(
          'source-variation',
          '[Result "*"]\n\n1. e4 e5 2. d4 *',
        ).mainline[2],
      ];
      final previous = previousBase.copyWith(
        mainline: <ChessMove>[
          previousBase.mainline.first,
          previousBase.mainline[1].copyWith(
            variations: <ChessLine>[sourceVariation],
            overrideVariations: true,
          ),
          previousBase.mainline[2],
        ],
      );
      final previousPgn = exportGameToPgn(previous);
      final reparsedPrevious = ChessGame.fromPgn('game-1', previousPgn);
      expect(
        <int>[
          for (var index = 0; index < reparsedPrevious.mainline.length; index++)
            if (reparsedPrevious.mainline[index].variations?.isNotEmpty == true)
              index,
        ],
        <int>[1],
        reason: previousPgn,
      );
      final navigator = ChessGameNavigator(previous)
        ..goToMovePointerUnchecked(<int>[1, 0, 0]);

      navigator.makeOrGoToMove('d7d5');

      expect(navigator.state.movePointer, <int>[1, 0, 1]);
      final currentVariation = List<ChessMove>.of(
        navigator.state.game.mainline[1].variations!.single,
      );
      currentVariation[0] = currentVariation[0].copyWith(nags: const <int>[16]);
      final currentMainline = List<ChessMove>.of(navigator.state.game.mainline);
      currentMainline[1] = currentMainline[1].copyWith(
        variations: <ChessLine>[currentVariation],
        overrideVariations: true,
      );
      final currentGame = navigator.state.game.copyWith(
        mainline: currentMainline,
      );
      expect(
        currentGame.mainline[1].variations!.single.map((move) => move.uci),
        <String>['d2d4', 'd7d5'],
      );

      final freshBase = ChessGame.fromPgn(
        'game-1',
        '[Result "*"]\n\n1. e4 e5 2. Nf3 Nc6 *',
      );
      final fresh = freshBase.copyWith(
        mainline: <ChessMove>[
          freshBase.mainline.first,
          freshBase.mainline[1].copyWith(
            variations: <ChessLine>[sourceVariation],
            overrideVariations: true,
          ),
          freshBase.mainline[2],
          freshBase.mainline[3],
        ],
      );
      final reconciled = reconcileCanonicalBroadcastLocalAnnotationsForTesting(
        previousBroadcastPgn: previousPgn,
        currentGame: currentGame,
        freshGame: fresh,
        userNags: const <int, List<int>>{},
      );

      expect(reconciled.game.mainline.map((move) => move.uci), <String>[
        'e2e4',
        'e7e5',
        'g1f3',
        'b8c6',
      ]);
      expect(
        reconciled.game.mainline[1].variations!.single.map((move) => move.uci),
        <String>['d2d4', 'd7d5'],
      );
      expect(reconciled.game.mainline[1].variations!.single.first.nags, <int>[
        16,
      ]);
      expect(reconciled.hasLocalEdits, isTrue);

      final corrected = reconcileCanonicalBroadcastLocalAnnotationsForTesting(
        previousBroadcastPgn: previousPgn,
        currentGame: currentGame,
        freshGame: freshBase,
        userNags: const <int, List<int>>{},
      );
      expect(
        corrected.game.mainline[1].variations,
        isNull,
        reason:
            'A corrected-away source branch must not survive merely because '
            'the user extended it locally.',
      );
    },
  );

  test('canonical confirmation folds a private prediction into mainline', () {
    const previousPgn = '[Result "*"]\n\n1. e4 e5 *';
    final previous = ChessGame.fromPgn('game-1', previousPgn);
    final localPrediction = ChessGame.fromPgn(
      'local-prediction',
      '[Result "*"]\n\n1. e4 e5 2. Nf3 d5 *',
    ).mainline.sublist(2);
    final current = previous.copyWith(
      mainline: <ChessMove>[
        previous.mainline.first,
        previous.mainline[1].copyWith(
          variations: <ChessLine>[localPrediction],
          overrideVariations: true,
        ),
      ],
    );
    final fresh = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 e5 2. Nf3 Nc6 *',
    );

    final reconciled = reconcileCanonicalBroadcastLocalAnnotationsForTesting(
      previousBroadcastPgn: previousPgn,
      currentGame: current,
      freshGame: fresh,
      userNags: const <int, List<int>>{},
    );

    expect(reconciled.game.mainline.map((move) => move.uci), <String>[
      'e2e4',
      'e7e5',
      'g1f3',
      'b8c6',
    ]);
    expect(
      reconciled.game.mainline[1].variations,
      isNull,
      reason: 'The newly canonical Nf3 must not remain as a duplicate branch.',
    );
    expect(
      reconciled.game.mainline[3].variations!.single.single.uci,
      'd7d5',
      reason: 'Private analysis beyond the confirmed move must survive.',
    );
  });

  test('canonical promotion keeps private work on a source variation', () {
    final previousBase = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 e5 2. Nf3 *',
    );
    final sourceVariation = ChessGame.fromPgn(
      'source-variation',
      '[Result "*"]\n\n1. e4 e5 2. d4 *',
    ).mainline.sublist(2);
    final previous = previousBase.copyWith(
      mainline: <ChessMove>[
        previousBase.mainline.first,
        previousBase.mainline[1].copyWith(
          variations: <ChessLine>[sourceVariation],
          overrideVariations: true,
        ),
        previousBase.mainline[2],
      ],
    );
    final currentVariation = <ChessMove>[
      ...sourceVariation,
      ChessGame.fromPgn(
        'private-suffix',
        '[Result "*"]\n\n1. e4 e5 2. d4 d5 *',
      ).mainline[3],
    ];
    final current = previous.copyWith(
      mainline: <ChessMove>[
        previous.mainline.first,
        previous.mainline[1].copyWith(
          variations: <ChessLine>[currentVariation],
          overrideVariations: true,
        ),
        previous.mainline[2],
      ],
    );
    final fresh = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 e5 2. d4 Nf6 *',
    );

    final reconciled = reconcileCanonicalBroadcastLocalAnnotationsForTesting(
      previousBroadcastPgn: exportGameToPgn(previous),
      currentGame: current,
      freshGame: fresh,
      userNags: const <int, List<int>>{},
    );

    expect(reconciled.game.mainline.map((move) => move.uci), <String>[
      'e2e4',
      'e7e5',
      'd2d4',
      'g8f6',
    ]);
    expect(reconciled.game.mainline[2].variations!.single.single.uci, 'd7d5');
    expect(reconciled.hasLocalEdits, isTrue);
  });

  test('pointer remaps by move identity when variation indices shift', () {
    final base = ChessGame.fromPgn('game-1', '[Result "*"]\n\n1. e4 e5 *');
    ChessMove moveAfter(String san) =>
        ChessGame.fromPgn(
          san,
          '[Result "*"]\n\n1. e4 e5 2. $san *',
        ).mainline[2];
    final reshaped = base.copyWith(
      mainline: <ChessMove>[
        base.mainline.first,
        base.mainline[1].copyWith(
          variations: <ChessLine>[
            <ChessMove>[moveAfter('c3')],
            <ChessMove>[moveAfter('d4')],
          ],
          overrideVariations: true,
        ),
      ],
    );

    expect(
      pointerForUciPathForTesting(reshaped, const <String>[
        'e2e4',
        'e7e5',
        'd2d4',
      ]),
      <int>[1, 1, 0],
    );

    final withoutPrivateMove = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 e5 2. c3 *',
    );
    expect(
      pointerForLongestSurvivingUciPrefixForTesting(
        withoutPrivateMove,
        const <String>['e2e4', 'e7e5', 'd2d4'],
      ),
      <int>[1],
      reason: 'A removed branch should return to its last surviving position.',
    );
    expect(
      pointerForLongestSurvivingUciPrefixForTesting(
        ChessGame.fromPgn('game-1', '[Result "*"]\n\n1. d4 *'),
        const <String>['e2e4', 'e7e5', 'd2d4'],
      ),
      isEmpty,
      reason: 'If no move survives, selection should return to neutral root.',
    );
  });

  test('incremental Board path accepts only a byte-prefix PGN append', () {
    const previous = '[Event "Live"]\n[Result "*"]\n\n1. e4 {[%clk 0:05:00]} *';
    const appended =
        '[Event "Live"]\n[Result "*"]\n\n1. e4 {[%clk 0:05:00]} e5 {[%clk 0:04:59]} *';
    const correctedEarlierClock =
        '[Event "Live"]\n[Result "*"]\n\n1. e4 {[%clk 0:04:58]} e5 {[%clk 0:04:59]} *';
    const correctedHeader =
        '[Event "Corrected"]\n[Result "*"]\n\n1. e4 {[%clk 0:05:00]} e5 *';
    const appendedSourceVariation =
        '[Event "Live"]\n[Result "*"]\n\n'
        '1. e4 {[%clk 0:05:00]} e5 (1... c5) *';

    expect(
      isStrictAppendOnlyBroadcastPgn(
        previousPgn: previous,
        incomingPgn: appended,
      ),
      isTrue,
    );
    expect(
      isStrictAppendOnlyBroadcastPgn(
        previousPgn: previous,
        incomingPgn: correctedEarlierClock,
      ),
      isFalse,
    );
    expect(
      isStrictAppendOnlyBroadcastPgn(
        previousPgn: previous,
        incomingPgn: correctedHeader,
      ),
      isFalse,
    );
    expect(
      isStrictAppendOnlyBroadcastPgn(
        previousPgn: previous,
        incomingPgn: appendedSourceVariation,
      ),
      isFalse,
      reason: 'Source variations must use the full canonical PGN parser.',
    );
  });

  test('incremental Board path rejects unexplained in-memory variations', () {
    const canonicalPgn = '[Result "*"]\n\n1. e4 e5 *';
    final canonical = ChessGame.fromPgn('game-1', canonicalPgn);
    final withLocalBranch = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 e5 (1... c5) *',
    );

    expect(
      doesGameTreeMatchBroadcastPgn(
        game: canonical,
        broadcastPgn: canonicalPgn,
      ),
      isTrue,
    );
    expect(
      doesGameTreeMatchBroadcastPgn(
        game: withLocalBranch,
        broadcastPgn: canonicalPgn,
      ),
      isFalse,
      reason: 'The full parser must remove an unproven local live branch.',
    );
    expect(
      doesGameTreeMatchBroadcastPgn(
        game: withLocalBranch,
        broadcastPgn: '[Result "*"]\n\n1. e4 e5 (1... c5) *',
      ),
      isTrue,
      reason: 'A source-supplied branch remains eligible for safe appends.',
    );
  });

  test('incremental Board path rejects unexplained local annotations', () {
    const canonicalPgn = '[Result "*"]\n\n1. e4 e5 *';
    final canonical = ChessGame.fromPgn('game-1', canonicalPgn);
    final firstMove = canonical.mainline.first;
    final withLocalComment = canonical.copyWith(
      mainline: <ChessMove>[
        firstMove.copyWith(comments: const <String>['local analysis']),
        ...canonical.mainline.skip(1),
      ],
    );

    expect(
      doesGameTreeMatchBroadcastPgn(
        game: withLocalComment,
        broadcastPgn: canonicalPgn,
      ),
      isFalse,
      reason: 'Unproven live annotations must route through canonical replace.',
    );
  });

  test('canonical live updates invalidate stale notation undo state', () {
    final staleGame = ChessGame.fromPgn(
      'game-1',
      '[Result "*"]\n\n1. e4 e5 (1... c5) *',
    );
    final staleUndo = BoardUndoSnapshot(
      game: staleGame,
      pointer: const <int>[0, 0, 0],
      dirtySinceLoad: true,
      userNags: const <int, List<int>>{
        1: <int>[2],
      },
    );

    expect(
      hasUnprovenLiveNotationState(
        userNags: const <int, List<int>>{},
        undoStack: const <BoardUndoSnapshot>[],
      ),
      isFalse,
    );
    expect(
      hasUnprovenLiveNotationState(
        userNags: const <int, List<int>>{
          1: <int>[2],
        },
        undoStack: const <BoardUndoSnapshot>[],
      ),
      isTrue,
      reason: 'A corrected ply must not inherit a user NAG by index.',
    );
    expect(
      hasUnprovenLiveNotationState(
        userNags: const <int, List<int>>{},
        undoStack: <BoardUndoSnapshot>[staleUndo],
      ),
      isTrue,
      reason: 'Undo must not restore a displaced pre-correction feed tree.',
    );
  });

  test('accepted live player correction wins over lagging PGN headers', () {
    final corrected = PlayerCard(
      name: 'Corrected Player',
      federation: 'TUR',
      title: 'GM',
      rating: 2712,
      countryCode: 'TUR',
      fideId: 123456,
      team: null,
    );

    final resolved = resolveBoardPlayerHeaderMetadata(
      sourcePlayer: corrected,
      sourceIsAuthoritative: true,
      pgnName: 'Old Name',
      pgnFederation: 'USA',
      pgnTitle: 'IM',
      pgnRating: 2500,
      pgnFideId: 999,
      fallbackName: 'Fallback Name',
      fallbackFederation: 'GER',
      fallbackTitle: 'FM',
      fallbackRating: 2400,
      fallbackFideId: 111,
    );

    expect(resolved.name, 'Corrected Player');
    expect(resolved.federation, 'TUR');
    expect(resolved.title, 'GM');
    expect(resolved.rating, 2712);
    expect(resolved.fideId, 123456);
  });

  test("an archive game's title tag beats the list row's current title", () {
    // An IM in 2014 who is a GM today: the list row carries today's title.
    final today = PlayerCard(
      name: 'Player',
      federation: 'TUR',
      title: 'GM',
      rating: 2600,
      countryCode: 'TUR',
      fideId: 123456,
      team: null,
    );
    BoardPlayerHeaderMetadata resolve(String own, String opponent) =>
        resolveBoardPlayerHeaderMetadata(
          sourcePlayer: today,
          sourceIsAuthoritative: false,
          pgnName: 'Player',
          pgnFederation: 'TUR',
          pgnTitle: own,
          pgnOpponentTitle: opponent,
          pgnRating: 2450,
          pgnFideId: 123456,
          fallbackName: '',
          fallbackFederation: '',
          fallbackTitle: '',
          fallbackRating: 0,
          fallbackFideId: null,
        );

    expect(resolve('IM', 'GM').title, 'IM');
    // A tag only for the opponent: untitled when the game was played.
    expect(resolve('', 'GM').title, '');
    // No titles in the PGN at all, or relay placeholders: today's title.
    expect(resolve('', '').title, 'GM');
    expect(resolve('-', '-').title, 'GM');
  });

  test('regression confirmation guard includes result and player metadata', () {
    final current = _liveGame(
      pgn: '1. e4 e5 *',
      fen: _afterE4E5,
      lastMove: 'e7e5',
      lastMoveTime: DateTime.utc(2026, 1, 1, 12, 0, 6),
      whiteClockSeconds: 296,
      blackClockSeconds: 294,
    );
    const rejected = LiveGameUpdate(
      gameId: 'game-1',
      pgn: '1. e4 *',
      fen: _afterE4,
      lastMove: 'e2e4',
      lastMoveTime: '2026-01-01T12:00:05.000Z',
    );
    final key = LiveGameRegressionConfirmationKey.from(
      current: current,
      rejectedUpdate: rejected,
    );

    expect(key.matchesCurrentPosition(current), isTrue);
    expect(
      key.matchesCurrentPosition(current.copyWith(gameStatus: GameStatus.draw)),
      isFalse,
    );
    expect(
      key.matchesCurrentPosition(
        current.copyWith(
          whitePlayer: current.whitePlayer.copyWith(name: 'Corrected White'),
        ),
      ),
      isFalse,
    );
  });

  test(
    'rejected focused position retains all fields until exact confirmation',
    () {
      final current = _liveGame(
        pgn: '1. e4 e5 2. Nf3 *',
        fen: _afterNf3,
        lastMove: 'g1f3',
        lastMoveTime: DateTime.utc(2026, 1, 1, 12, 0, 10),
        whiteClockSeconds: 292,
        blackClockSeconds: 294,
      );
      final stalePositionWithCorrections = current.copyWith(
        whitePlayer: current.whitePlayer.copyWith(
          name: 'Corrected White',
          rating: 2512,
        ),
        blackPlayer: current.blackPlayer.copyWith(name: 'Corrected Black'),
        pgn: '1. e4 *',
        fen: _afterE4,
        lastMove: 'e2e4',
        lastMoveTime: DateTime.utc(2026, 1, 1, 12, 0, 5),
        whiteClockSeconds: 300,
        blackClockSeconds: 300,
        gameStatus: GameStatus.draw,
      );

      final merged = mergeIndependentLiveGameMetadata(
        current,
        stalePositionWithCorrections,
      );

      expect(merged.pgn, current.pgn);
      expect(merged.fen, current.fen);
      expect(merged.lastMove, current.lastMove);
      expect(merged.lastMoveTime, current.lastMoveTime);
      expect(merged.whiteClockSeconds, current.whiteClockSeconds);
      expect(merged.blackClockSeconds, current.blackClockSeconds);
      expect(merged.whitePlayer, current.whitePlayer);
      expect(merged.blackPlayer, current.blackPlayer);
      expect(merged.gameStatus, current.gameStatus);

      final terminal = current.copyWith(gameStatus: GameStatus.whiteWins);
      expect(
        mergeIndependentLiveGameMetadata(
          terminal,
          stalePositionWithCorrections,
        ).gameStatus,
        GameStatus.whiteWins,
        reason: 'A rejected initial snapshot cannot swap a known result.',
      );
    },
  );

  test('player-only corrections participate in live update equality', () {
    const first = LiveGameUpdate(
      gameId: 'game-1',
      status: 'live',
      players: <Object>[
        <String, Object>{'name': 'White', 'rating': 2500},
        <String, Object>{'name': 'Black', 'rating': 2490},
      ],
    );
    const same = LiveGameUpdate(
      gameId: 'game-1',
      status: 'live',
      players: <Object>[
        <String, Object>{'name': 'White', 'rating': 2500},
        <String, Object>{'name': 'Black', 'rating': 2490},
      ],
    );
    const corrected = LiveGameUpdate(
      gameId: 'game-1',
      status: 'live',
      players: <Object>[
        <String, Object>{'name': 'White', 'rating': 2512},
        <String, Object>{'name': 'Black', 'rating': 2490},
      ],
    );

    expect(first, same);
    expect(first.hashCode, same.hashCode);
    expect(first, isNot(corrected));
  });

  test(
    'focused live stream auto-disposes before a stalled first row',
    () async {
      var listens = 0;
      var cancels = 0;
      final source = StreamController<LiveGameUpdate?>.broadcast(
        onListen: () => listens++,
        onCancel: () => cancels++,
      );
      final container = ProviderContainer(
        overrides: [
          gameStreamRepositoryProvider.overrideWithValue(
            _StalledLiveStreamRepository(source.stream),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await source.close();
      });

      final provider = liveGameUpdateStreamProvider('game-1');
      final subscription = container.listen<AsyncValue<LiveGameUpdate?>>(
        provider,
        (_, __) {},
        fireImmediately: true,
      );
      await container.pump();

      expect(listens, 1);
      expect(container.read(provider), isA<AsyncData<LiveGameUpdate?>>());

      subscription.close();
      await container.pump();
      await Future<void>.delayed(Duration.zero);

      expect(cancels, 1);
    },
  );

  test('app pause cancels remote work without clearing the last row', () async {
    var listens = 0;
    var cancels = 0;
    final source = StreamController<LiveGameUpdate?>.broadcast(
      onListen: () => listens++,
      onCancel: () => cancels++,
    );
    final container = ProviderContainer(
      overrides: [
        gameStreamRepositoryProvider.overrideWithValue(
          _StalledLiveStreamRepository(source.stream),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await source.close();
    });

    final provider = liveGameUpdateStreamProvider('game-1');
    final subscription = container.listen<AsyncValue<LiveGameUpdate?>>(
      provider,
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    await container.pump();

    const latest = LiveGameUpdate(
      gameId: 'game-1',
      fen: 'latest-fen',
      lastMove: 'e7e5',
      status: 'live',
    );
    source.add(latest);
    for (var attempt = 0; attempt < 5; attempt++) {
      await container.pump();
      await Future<void>.delayed(Duration.zero);
      if (container.read(provider).valueOrNull == latest) break;
    }
    expect(container.read(provider).valueOrNull, latest);

    container
        .read(liveGameStreamingLifecycleProvider.notifier)
        .didChangeAppLifecycleState(AppLifecycleState.paused);
    await container.pump();
    await Future<void>.delayed(Duration.zero);

    expect(cancels, 1);
    expect(container.read(provider).valueOrNull, latest);

    container
        .read(liveGameStreamingLifecycleProvider.notifier)
        .didChangeAppLifecycleState(AppLifecycleState.resumed);
    await container.pump();

    expect(listens, 2);
    expect(container.read(provider).valueOrNull, latest);
  });

  test(
    'arrival sequence resets when lifecycle recreates the channel',
    () async {
      final source = StreamController<LiveGameUpdate?>.broadcast();
      final container = ProviderContainer(
        overrides: [
          gameStreamRepositoryProvider.overrideWithValue(
            _StalledLiveStreamRepository(source.stream),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await source.close();
      });

      final provider = liveGameUpdateArrivalStreamProvider('game-1');
      final arrivals = <LiveStreamArrival<LiveGameUpdate?>>[];
      final subscription = container
          .listen<AsyncValue<LiveStreamArrival<LiveGameUpdate?>>>(provider, (
            _,
            next,
          ) {
            final value = next.valueOrNull;
            if (value != null) arrivals.add(value);
          }, fireImmediately: true);
      addTearDown(subscription.close);
      await container.pump();

      const first = LiveGameUpdate(gameId: 'game-1', pgn: '1. e4 *');
      const takeback = LiveGameUpdate(gameId: 'game-1', pgn: '*');
      source
        ..add(first)
        ..add(takeback);
      for (var attempt = 0; attempt < 10 && arrivals.length < 3; attempt++) {
        await container.pump();
        await Future<void>.delayed(Duration.zero);
      }

      expect(arrivals.first.isFallback, isTrue);
      expect(arrivals[arrivals.length - 2].sequence, 1);
      expect(arrivals.last.sequence, 2);
      expect(arrivals.last.isFallback, isFalse);

      container
          .read(liveGameStreamingLifecycleProvider.notifier)
          .didChangeAppLifecycleState(AppLifecycleState.paused);
      await container.pump();
      container
          .read(liveGameStreamingLifecycleProvider.notifier)
          .didChangeAppLifecycleState(AppLifecycleState.resumed);
      await container.pump();

      source.add(first);
      for (var attempt = 0; attempt < 10; attempt++) {
        await container.pump();
        await Future<void>.delayed(Duration.zero);
        if (arrivals.last.sessionEpoch > 0 && arrivals.last.sequence == 1) {
          break;
        }
      }
      expect(arrivals.last.sequence, 1);
      expect(arrivals.last.sessionEpoch, greaterThan(0));
    },
  );

  test('legacy focused stream forwards upstream errors', () async {
    final container = ProviderContainer(
      overrides: [
        gameStreamRepositoryProvider.overrideWithValue(
          _StalledLiveStreamRepository(
            Stream<LiveGameUpdate?>.error(StateError('stream failed')),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final errors = <Object>[];
    final provider = gameUpdatesStreamProvider('game-1');
    final subscription = container.listen<AsyncValue<Map<String, dynamic>?>>(
      provider,
      (_, next) {
        if (next.hasError) errors.add(next.error!);
      },
      fireImmediately: true,
    );
    addTearDown(subscription.close);

    for (var attempt = 0; attempt < 10 && errors.isEmpty; attempt++) {
      await container.pump();
      await Future<void>.delayed(Duration.zero);
    }

    expect(errors, hasLength(1));
    expect(errors.single, isA<StateError>());
  });

  test(
    'completed realtime source reconnects and retains the last row',
    () async {
      final first = StreamController<LiveGameUpdate?>();
      final second = StreamController<LiveGameUpdate?>();
      final repository = _SequencedLiveStreamRepository([
        first.stream,
        second.stream,
      ]);
      final container = ProviderContainer(
        overrides: [gameStreamRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(() async {
        container.dispose();
        if (!first.isClosed) await first.close();
        if (!second.isClosed) await second.close();
      });

      final provider = liveGameUpdateStreamProvider('game-1');
      final subscription = container.listen<AsyncValue<LiveGameUpdate?>>(
        provider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      await container.pump();

      const firstRow = LiveGameUpdate(gameId: 'game-1', pgn: '1. e4 *');
      first.add(firstRow);
      for (var attempt = 0; attempt < 10; attempt++) {
        await container.pump();
        await Future<void>.delayed(Duration.zero);
        if (container.read(provider).valueOrNull == firstRow) break;
      }
      expect(container.read(provider).valueOrNull, firstRow);

      await first.close();
      await Future<void>.delayed(const Duration(milliseconds: 325));
      await container.pump();
      expect(repository.subscriptionCount, 2);
      expect(
        container.read(provider).valueOrNull,
        firstRow,
        reason: 'A reconnect must never clear the last accurate row.',
      );

      const reconnectedRow = LiveGameUpdate(
        gameId: 'game-1',
        pgn: '1. e4 e5 *',
      );
      second.add(reconnectedRow);
      for (var attempt = 0; attempt < 10; attempt++) {
        await container.pump();
        await Future<void>.delayed(Duration.zero);
        if (container.read(provider).valueOrNull == reconnectedRow) break;
      }
      expect(container.read(provider).valueOrNull, reconnectedRow);
    },
  );

  test('pause cancels a queued reconnect until lifecycle resumes', () async {
    final first = StreamController<LiveGameUpdate?>();
    final second = StreamController<LiveGameUpdate?>();
    final repository = _SequencedLiveStreamRepository([
      first.stream,
      second.stream,
    ]);
    final container = ProviderContainer(
      overrides: [gameStreamRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(() async {
      container.dispose();
      if (!first.isClosed) await first.close();
      if (!second.isClosed) await second.close();
    });

    final subscription = container.listen(
      liveGameUpdateStreamProvider('game-1'),
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    await container.pump();
    await first.close();
    container
        .read(liveGameStreamingLifecycleProvider.notifier)
        .didChangeAppLifecycleState(AppLifecycleState.paused);
    await container.pump();
    await Future<void>.delayed(const Duration(milliseconds: 325));
    await container.pump();
    expect(repository.subscriptionCount, 1);

    container
        .read(liveGameStreamingLifecycleProvider.notifier)
        .didChangeAppLifecycleState(AppLifecycleState.resumed);
    await container.pump();
    expect(repository.subscriptionCount, 2);
  });

  test('initial-row channel flapping escalates reconnect backoff', () async {
    final first = StreamController<LiveGameUpdate?>();
    final second = StreamController<LiveGameUpdate?>();
    final third = StreamController<LiveGameUpdate?>();
    final repository = _SequencedLiveStreamRepository([
      first.stream,
      second.stream,
      third.stream,
    ]);
    final container = ProviderContainer(
      overrides: [gameStreamRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(() async {
      container.dispose();
      if (!first.isClosed) await first.close();
      if (!second.isClosed) await second.close();
      if (!third.isClosed) await third.close();
    });

    final subscription = container.listen(
      liveGameUpdateStreamProvider('game-1'),
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    await container.pump();

    first.add(const LiveGameUpdate(gameId: 'game-1', pgn: '1. e4 *'));
    await first.close();
    await Future<void>.delayed(const Duration(milliseconds: 325));
    await container.pump();
    expect(repository.subscriptionCount, 2);

    second.add(const LiveGameUpdate(gameId: 'game-1', pgn: '1. e4 *'));
    await second.close();
    await Future<void>.delayed(const Duration(milliseconds: 325));
    await container.pump();
    expect(
      repository.subscriptionCount,
      2,
      reason: 'An initial select must not reset the failure backoff to 250ms.',
    );

    await Future<void>.delayed(const Duration(milliseconds: 750));
    await container.pump();
    expect(repository.subscriptionCount, 3);
  });

  test('disposing a live provider cancels a queued reconnect', () async {
    final first = StreamController<LiveGameUpdate?>();
    // This controller should never gain a listener. A broadcast controller's
    // close future completes without one, so teardown can prove that outcome
    // without waiting forever on single-subscription stream semantics.
    final second = StreamController<LiveGameUpdate?>.broadcast();
    final repository = _SequencedLiveStreamRepository([
      first.stream,
      second.stream,
    ]);
    final container = ProviderContainer(
      overrides: [gameStreamRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(() async {
      container.dispose();
      if (!first.isClosed) await first.close();
      if (!second.isClosed) await second.close();
    });

    final subscription = container.listen(
      liveGameUpdateStreamProvider('game-1'),
      (_, __) {},
      fireImmediately: true,
    );
    await container.pump();
    await first.close();
    subscription.close();
    await container.pump();
    await Future<void>.delayed(const Duration(milliseconds: 325));
    expect(repository.subscriptionCount, 1);
  });

  group('direct stream millisecond timestamp and late DB guards', () {
    test('treats equal millisecond timestamps as identical across microsecond DB rows', () {
      final base = _liveGame(
        pgn: '1. e4 e5 *',
        fen: _afterE4E5,
        lastMove: 'e7e5',
        lastMoveTime: DateTime.utc(2026, 12, 29, 12, 0, 0, 500),
        whiteClockSeconds: 180,
        blackClockSeconds: 180,
      );
      const state = LiveGameState(
        status: '*',
        lastMove: 'e7e5',
        lastMoveTime: '2026-12-29T12:00:00.500123Z',
        lastClockWhite: 180,
        lastClockBlack: 180,
      );
      const update = LiveGameUpdate(
        gameId: 'game-1',
        pgn: '1. e4 e5 *',
        fen: _afterE4E5,
        lastMove: 'e7e5',
        lastMoveTime: '2026-12-29T12:00:00.500123Z',
        lastClockWhite: 180,
        lastClockBlack: 180,
        status: '*',
        isFullRow: true,
      );

      expect(liveGameStateIsNews(base, state), isFalse);
      expect(liveUpdateCarriesNewGameData(base, update), isFalse);
      expect(state.differsFrom(update.copyWithForTest()), isFalse);
    });

    test('isLateDbUpdateComparedToBase drops behind rows and allows caught-up or direct rows', () {
      final base = _liveGame(
        pgn: '1. e4 e5 *',
        fen: _afterE4E5,
        lastMove: 'e7e5',
        lastMoveTime: DateTime.utc(2026, 12, 29, 12, 0, 0, 500),
        whiteClockSeconds: 180,
        blackClockSeconds: 180,
      );
      expect(
        isLateDbUpdateComparedToBase(
          base,
          const LiveGameUpdate(
            gameId: 'game-1',
            pgn: '1. e4 *',
            fen: _afterE4,
            lastMove: 'e2e4',
            status: '*',
            isFullRow: true,
          ),
        ),
        isTrue,
      );
      expect(
        isLateDbUpdateComparedToBase(
          base,
          const LiveGameUpdate(
            gameId: 'game-1',
            pgn: '1. e4 e5 *',
            fen: _afterE4E5,
            lastMove: 'e7e5',
            lastMoveTime: '2026-12-29T12:00:00.499000Z',
            status: '*',
            isFullRow: true,
          ),
        ),
        isTrue,
      );
      expect(
        isLateDbUpdateComparedToBase(
          base.copyWith(gameStatus: GameStatus.whiteWins),
          const LiveGameUpdate(
            gameId: 'game-1',
            pgn: '1. e4 e5 *',
            fen: _afterE4E5,
            lastMove: 'e7e5',
            lastMoveTime: '2026-12-29T12:00:00.500000Z',
            status: '*',
            isFullRow: true,
          ),
        ),
        isTrue,
      );
      expect(
        isLateDbUpdateComparedToBase(
          base,
          const LiveGameUpdate(
            gameId: 'game-1',
            pgn: '1. e4 e5 2. Nf3 *',
            fen: _afterNf3,
            lastMove: 'g1f3',
            lastMoveTime: '2026-12-29T12:00:00.500123Z',
            status: '*',
            isFullRow: true,
          ),
        ),
        isFalse,
      );
      expect(
        isLateDbUpdateComparedToBase(
          base,
          const LiveGameUpdate(
            gameId: 'game-1',
            fen: _afterE4,
            lastMove: 'e2e4',
            status: '*',
            isDirectStream: true,
            directPly: 1,
          ),
        ),
        isFalse,
      );
    });

    test('1a: classifies DB rows against board applied ply, never shared baseGameProvider', () {
      final t0 = DateTime.utc(2026, 12, 29, 12, 0, 0);
      final baseAhead = _liveGame(
        pgn: '1. e4 e5 2. Nf3 *',
        fen: _afterNf3,
        lastMove: 'g1f3',
        lastMoveTime: t0.add(const Duration(seconds: 10)),
        whiteClockSeconds: 170,
        blackClockSeconds: 170,
      );
      // Board sits at ply 1 (e4), cards/stream put baseGameProvider at ply 3 (Nf3),
      // DB delivers ply 2 (e5): board MUST advance to ply 2 without regressing base.
      expect(
        classifyBoardLiveUpdate(
          update: const LiveGameUpdate(
            gameId: 'game-1',
            pgn: '1. e4 e5 *',
            fen: _afterE4E5,
            lastMove: 'e7e5',
            status: '*',
            isFullRow: true,
          ),
          boardAppliedPly: 1,
          boardAppliedTime: t0,
          lastAppliedPgn: '1. e4 *',
          sharedBase: baseAhead,
          streamProtected: true,
        ),
        BoardLiveUpdateDecision.applyToBoardOnly,
      );
      // DB row strictly behind board's own applied ply while stream is protected -> drop.
      expect(
        classifyBoardLiveUpdate(
          update: const LiveGameUpdate(
            gameId: 'game-1',
            pgn: '1. e4 *',
            fen: _afterE4,
            lastMove: 'e2e4',
            status: '*',
            isFullRow: true,
          ),
          boardAppliedPly: 2,
          boardAppliedTime: t0,
          lastAppliedPgn: '1. e4 e5 *',
          sharedBase: baseAhead,
          streamProtected: true,
        ),
        BoardLiveUpdateDecision.dropLateForBoard,
      );
      // Item 11: terminal result with null last_move_time at board's ply is NEVER dropped.
      expect(
        classifyBoardLiveUpdate(
          update: const LiveGameUpdate(
            gameId: 'game-1',
            pgn: '1. e4 e5 *',
            fen: _afterE4E5,
            lastMove: 'e7e5',
            lastMoveTime: null,
            status: '1/2-1/2',
            isFullRow: true,
          ),
          boardAppliedPly: 2,
          boardAppliedTime: t0,
          lastAppliedPgn: '1. e4 e5 *',
          sharedBase: _liveGame(
            pgn: '1. e4 e5 *',
            fen: _afterE4E5,
            lastMove: 'e7e5',
            lastMoveTime: t0,
            whiteClockSeconds: 180,
            blackClockSeconds: 180,
          ),
          streamProtected: true,
        ),
        isNot(BoardLiveUpdateDecision.dropLateForBoard),
      );
    });

    test('a reader who guessed the move keeps the rest as their own variation', () {
    final before = 'e4 e5 Nf3'.split(' ');
    String fenAfter(Iterable<String> moves) {
      Position position = Chess.initial;
      for (final move in moves) {
        position = position.playUnchecked(position.parseSan(move)!);
      }
      return position.fen;
    }

    final own =
        ChessGame.fromPgn('own', '1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 *').mainline;
    final game = ChessGame.fromPgn('g', '1. e4 e5 2. Nf3 *');
    final withOwn = game.copyWith(
      mainline: [
        ...game.mainline.sublist(0, 2),
        game.mainline[2].copyWith(
          variations: [own.sublist(3)],
          overrideVariations: true,
        ),
      ],
    );
    // The second case is the same line at the end of the main line itself.
    for (final (current, pointer) in [
      (withOwn, const [2, 0, 2]),
      (game.copyWith(mainline: own), const [5]),
    ]) {
      final played =
          tryAppendDirectMoveToBroadcastGame(
            currentGame: current,
            currentCanonicalPly: before.length,
            currentPointer: pointer,
            delta: LiveGameUpdate(
              gameId: 'g',
              fen: fenAfter([...before, 'Nc6']),
              lastMove: 'b8c6',
              status: '*',
              isDirectStream: true,
              directPly: 4,
            ),
          )!;
      expect(played.game.mainline.map((move) => move.san), [...before, 'Nc6']);
      expect(
        played.game.mainline.last.variations!.single.map((move) => move.san),
        ['Bb5', 'a6'],
      );
      expect(played.pointer, [3, 0, 1]);
      expect(played.landedOnTip, isFalse);
    }
  });

  test('1a: direct +1 append preserves variations, cursor, and reconciles with full clock PGN', () {
      const startPgn = '[Result "*"]\n\n1. e4 (1. d4 d5) e5 *';
      final initial = ChessGame.fromPgn('game-1', startPgn);
      // User is exploring the 1. d4 variation (pointer [0, 0, 0]).
      final appended = tryAppendDirectMoveToBroadcastGame(
        currentGame: initial,
        currentCanonicalPly: 2,
        currentPointer: const <int>[0, 0, 0],
        delta: const LiveGameUpdate(
          gameId: 'game-1',
          fen: _afterNf3,
          lastMove: 'g1f3',
          lastClockWhite: 165,
          lastClockBlack: 170,
          status: '*',
          isDirectStream: true,
          directPly: 3,
        ),
      );
      expect(appended, isNotNull);
      expect(appended!.game.mainline.map((m) => m.san), ['e4', 'e5', 'Nf3']);
      expect(appended.game.mainline.last.clockTime, '02:45');
      expect(appended.game.mainline.first.variations, hasLength(1));
      expect(appended.pointer, [0, 0, 0]);
      expect(appended.landedOnTip, isFalse);

      // Re-reading a tip pointer advances to the new move.
      final tipAppend = tryAppendDirectMoveToBroadcastGame(
        currentGame: initial,
        currentCanonicalPly: 2,
        currentPointer: const <int>[1],
        delta: const LiveGameUpdate(
          gameId: 'game-1',
          fen: _afterNf3,
          lastMove: 'g1f3',
          status: '*',
          isDirectStream: true,
          directPly: 3,
        ),
      );
      expect(tipAppend!.pointer, [2]);
      expect(tipAppend.landedOnTip, isTrue);

      // Canonical exported PGN matches subsequent full server PGN move order.
      final canonical = ChessGame.fromPgn(
        'game-1',
        appended.canonicalBroadcastPgn,
      );
      expect(canonical.mainline.map((m) => m.uci), ['e2e4', 'e7e5', 'g1f3']);

      // Gap, illegal move, FEN mismatch, and correction return null.
      expect(
        tryAppendDirectMoveToBroadcastGame(
          currentGame: initial,
          currentCanonicalPly: 2,
          currentPointer: const <int>[1],
          delta: const LiveGameUpdate(
            gameId: 'game-1',
            fen: _afterNf3,
            lastMove: 'g1f3',
            isDirectStream: true,
            directPly: 5,
          ),
        ),
        isNull,
      );
      expect(
        tryAppendDirectMoveToBroadcastGame(
          currentGame: initial,
          currentCanonicalPly: 2,
          currentPointer: const <int>[1],
          delta: const LiveGameUpdate(
            gameId: 'game-1',
            fen: _afterNf3,
            lastMove: 'e4e5',
            isDirectStream: true,
            directPly: 3,
          ),
        ),
        isNull,
      );
      expect(
        tryAppendDirectMoveToBroadcastGame(
          currentGame: initial,
          currentCanonicalPly: 2,
          currentPointer: const <int>[1],
          delta: const LiveGameUpdate(
            gameId: 'game-1',
            fen: _afterE4,
            lastMove: 'g1f3',
            isDirectStream: true,
            directPly: 3,
          ),
        ),
        isNull,
      );
      expect(
        tryAppendDirectMoveToBroadcastGame(
          currentGame: initial,
          currentCanonicalPly: 2,
          currentPointer: const <int>[1],
          delta: const LiveGameUpdate(
            gameId: 'game-1',
            fen: _afterNf3,
            lastMove: 'g1f3',
            isDirectStream: true,
            isDirectCorrection: true,
            directPly: 3,
          ),
        ),
        isNull,
      );

      // shouldApplyBoardGapRead refuses DB behind boardAppliedPly or stale
      // pre-takeback DB, and accepts DB at or ahead of boardAppliedPly up to
      // latestStreamPly so kept direct moves can complete it.
      expect(
        shouldApplyBoardGapRead(
          fetchedRow: const LiveGameUpdate(
            gameId: 'game-1',
            pgn: '1. e4 *',
            fen: _afterE4,
            isFullRow: true,
          ),
          latestStreamPly: 3,
          streamAlive: true,
          isCorrection: false,
          expectedCorrectionFen: null,
          boardAppliedPly: 2,
        ),
        isFalse,
      );
      expect(
        shouldApplyBoardGapRead(
          fetchedRow: const LiveGameUpdate(
            gameId: 'game-1',
            pgn: '1. e4 e5 *',
            fen: _afterE4E5,
            isFullRow: true,
          ),
          latestStreamPly: 3,
          streamAlive: true,
          isCorrection: false,
          expectedCorrectionFen: null,
          boardAppliedPly: 2,
        ),
        isTrue,
      );
      expect(
        shouldApplyBoardGapRead(
          fetchedRow: const LiveGameUpdate(
            gameId: 'game-1',
            pgn: '1. e4 e5 2. Nf3 *',
            fen: _afterNf3,
            isFullRow: true,
          ),
          latestStreamPly: 2,
          streamAlive: true,
          isCorrection: true,
          expectedCorrectionFen: _afterE4E5,
          boardAppliedPly: 3,
        ),
        isFalse,
      );
      expect(
        shouldApplyBoardGapRead(
          fetchedRow: const LiveGameUpdate(
            gameId: 'game-1',
            pgn: '1. e4 e5 2. Nf3 *',
            fen: _afterNf3,
            isFullRow: true,
          ),
          latestStreamPly: 3,
          streamAlive: true,
          isCorrection: false,
          expectedCorrectionFen: null,
          boardAppliedPly: 2,
        ),
        isTrue,
      );
    });

    test('1b: safety poller rests ONLY while board has applied the stream ply', () {
      expect(
        shouldRestBoardSafetyPoll(
          streamAlive: true,
          streamPly: 40,
          boardAppliedPly: 39,
          hasAppliedPgn: true,
        ),
        isFalse,
      );
      expect(
        shouldRestBoardSafetyPoll(
          streamAlive: true,
          streamPly: null,
          boardAppliedPly: 40,
          hasAppliedPgn: true,
        ),
        isFalse,
      );
      expect(
        shouldRestBoardSafetyPoll(
          streamAlive: true,
          streamPly: 40,
          boardAppliedPly: 40,
          hasAppliedPgn: false,
        ),
        isFalse,
      );
      expect(
        shouldRestBoardSafetyPoll(
          streamAlive: true,
          streamPly: 40,
          boardAppliedPly: 40,
          hasAppliedPgn: true,
        ),
        isTrue,
      );
      expect(
        shouldRestBoardSafetyPoll(
          streamAlive: false,
          streamPly: 40,
          boardAppliedPly: 40,
          hasAppliedPgn: true,
        ),
        isFalse,
      );
    });

    test('direct append keeps reader on own moves after canonical tip', () {
      // Canonical tip is ply 2 (1. e4 e5). Reader has two own moves (2. Bc4 Nc6)
      // on the mainline and stands on their second move (pointer [3] = Nc6).
      final withOwnMoves = ChessGame.fromPgn(
        'game-1',
        '[Result "*"]\n\n1. e4 e5 2. Bc4 Nc6 *',
      );
      final deltaNf3 = const LiveGameUpdate(
        gameId: 'game-1',
        fen: _afterNf3,
        lastMove: 'g1f3',
        status: '*',
        isDirectStream: true,
        directPly: 3,
      );
      final onSecondOwn = tryAppendDirectMoveToBroadcastGame(
        currentGame: withOwnMoves,
        currentCanonicalPly: 2,
        currentPointer: const <int>[3],
        delta: deltaNf3,
      );
      expect(onSecondOwn, isNotNull);
      expect(onSecondOwn!.game.mainline.map((m) => m.san), ['e4', 'e5', 'Nf3']);
      expect(
        onSecondOwn.game.mainline[1].variations!.single.map((m) => m.san),
        ['Bc4', 'Nc6'],
      );
      expect(onSecondOwn.pointer, [1, 0, 1]);
      expect(onSecondOwn.landedOnTip, isFalse);
      final expectedSecondFen =
          ChessGame.fromPgn(
            'game-1',
            '[Result "*"]\n\n1. e4 e5 2. Bc4 Nc6 *',
          ).mainline.last.fen;
      expect(
        boardPlyReplayForTesting(onSecondOwn.game, onSecondOwn.pointer).last.$1,
        expectedSecondFen,
      );

      // Standing on own first move [2] (Bc4) remaps to [1, 0, 0], not [2] (Nf3).
      final onFirstOwn = tryAppendDirectMoveToBroadcastGame(
        currentGame: withOwnMoves,
        currentCanonicalPly: 2,
        currentPointer: const <int>[2],
        delta: deltaNf3,
      );
      expect(onFirstOwn, isNotNull);
      expect(onFirstOwn!.pointer, [1, 0, 0]);
      expect(onFirstOwn.landedOnTip, isFalse);

      // Live variation path (allowMainlineExtension: false): reader on [1, 0, 1].
      final baseE4E5 = ChessGame.fromPgn(
        'game-1',
        '[Result "*"]\n\n1. e4 e5 *',
      );
      final withVariation = baseE4E5.copyWith(
        mainline: <ChessMove>[
          baseE4E5.mainline[0],
          baseE4E5.mainline[1].copyWith(
            variations: <ChessLine>[withOwnMoves.mainline.sublist(2)],
            overrideVariations: true,
          ),
        ],
      );
      final diffLive = tryAppendDirectMoveToBroadcastGame(
        currentGame: withVariation,
        currentCanonicalPly: 2,
        currentPointer: const <int>[1, 0, 1],
        delta: deltaNf3,
      );
      expect(diffLive, isNotNull);
      expect(diffLive!.pointer, [1, 0, 1]);
      expect(diffLive.landedOnTip, isFalse);

      final bc4Fen =
          ChessGame.fromPgn(
            'game-1',
            '[Result "*"]\n\n1. e4 e5 2. Bc4 *',
          ).mainline.last.fen;
      final matchLive = tryAppendDirectMoveToBroadcastGame(
        currentGame: withVariation,
        currentCanonicalPly: 2,
        currentPointer: const <int>[1, 0, 1],
        delta: LiveGameUpdate(
          gameId: 'game-1',
          fen: bc4Fen,
          lastMove: 'f1c4',
          status: '*',
          isDirectStream: true,
          directPly: 3,
        ),
      );
      expect(matchLive, isNotNull);
      expect(matchLive!.game.mainline.map((m) => m.san), ['e4', 'e5', 'Bc4']);
      expect(matchLive.game.mainline[1].variations, isNull);
      expect(
        matchLive.game.mainline.last.variations!.single.map((m) => m.san),
        ['Nc6'],
      );
      expect(matchLive.pointer, [2, 0, 0]);
      expect(matchLive.landedOnTip, isFalse);

      // Ply 0 with two own moves [e4, e5] at [1] when live 1. d4 arrives.
      final ply0Own = ChessGame.fromPgn(
        'game-1',
        '[Result "*"]\n\n1. e4 e5 *',
      );
      final d4Fen =
          ChessGame.fromPgn(
            'game-1',
            '[Result "*"]\n\n1. d4 *',
          ).mainline.last.fen;
      final ply0Appended = tryAppendDirectMoveToBroadcastGame(
        currentGame: ply0Own,
        currentCanonicalPly: 0,
        currentPointer: const <int>[1],
        delta: LiveGameUpdate(
          gameId: 'game-1',
          fen: d4Fen,
          lastMove: 'd2d4',
          status: '*',
          isDirectStream: true,
          directPly: 1,
        ),
      );
      expect(ply0Appended, isNotNull);
      expect(ply0Appended!.game.mainline.map((m) => m.san), ['d4']);
      expect(
        ply0Appended.game.mainline.first.variations!.single.map((m) => m.san),
        ['e4', 'e5'],
      );
      expect(ply0Appended.pointer, [0, 0, 1]);
      expect(ply0Appended.landedOnTip, isFalse);
    });

    test('gap catch-up replays kept moves after DB row, limits to one read, and handles take-backs', () async {
      final lineA = _buildLegalLine(44);
      // Branch at ply 41 (index 40 is move 41) for take-back tests.
      final pos41 = lineA.positions[41];
      final alt42Move = _pickAlternativeMove(pos41, avoidUci: lineA.ucis[41]);
      final pos42Alt = pos41.play(alt42Move);
      final alt43Move = _pickAlternativeMove(pos42Alt);
      final pos43Alt = pos42Alt.play(alt43Move);

      String pgnAt(int ply, {List<String>? overrideUcis}) {
        final ucis = overrideUcis ?? lineA.ucis.sublist(0, ply);
        Position pos = Chess.initial;
        final buf = StringBuffer('[Result "*"]\n\n');
        for (var i = 0; i < ply; i++) {
          final move = Move.parse(ucis[i])!;
          final made = pos.makeSan(move);
          if (i.isEven) buf.write('${(i ~/ 2) + 1}. ');
          buf.write('${made.$2} ');
          pos = made.$1;
        }
        buf.write('*');
        return buf.toString();
      }

      Future<({DirectBroadcastStreamHub hub, _FakeBoardDirectConnection conn})>
      openHub() async {
        final transport = _FakeBoardDirectTransport();
        final hub = DirectBroadcastStreamHub(
          transport: transport,
          eligibility: DirectBroadcastEligibility(resolver: (_, __) async => true),
        );
        addTearDown(hub.dispose);
        final sub = hub.subscribeRound(
          roundId: 'r-gap',
          boardNrs: {1},
          gameIds: {'g-gap'},
          onDelta: (_) {},
        );
        addTearDown(sub.cancel);
        await Future<void>.delayed(Duration.zero);
        final conn = transport.connections.single;
        conn.emitHello(roundId: 'r-gap', epoch: 1, version: 1);
        await Future<void>.delayed(Duration.zero);
        return (hub: hub, conn: conn);
      }

      // 0) Ring buffer caps retained moves at maxRetainedMovesPerGame (32).
      {
        final (:hub, :conn) = await openHub();
        for (var ply = 1; ply <= 44; ply++) {
          conn.emitDelta(
            version: ply,
            boards: [
              {
                'id': 'g-gap',
                'n': 1,
                'ply': ply,
                'fen': lineA.positions[ply].fen,
                'lm': lineA.ucis[ply - 1],
                'st': '*',
              },
            ],
          );
        }
        await Future<void>.delayed(Duration.zero);
        final kept = hub.recentMovesForGame('g-gap');
        expect(kept, hasLength(DirectBroadcastStreamHub.maxRetainedMovesPerGame));
        expect(kept.first.ply, 44 - DirectBroadcastStreamHub.maxRetainedMovesPerGame + 1);
        expect(kept.last.ply, 44);
      }

      // 1) Board at ply 40, stream at 43:
      //    - When kept moves cover 41..43, zero gap reads are needed.
      //    - When 41 is missing from hub, row at 41 arrives -> board completes to 43 with 1 read.
      {
        final (:hub, :conn) = await openHub();
        conn.emitSnapshot(
          version: 1,
          boards: [
            {
              'id': 'g-gap',
              'n': 1,
              'ply': 41,
              'fen': lineA.positions[41].fen,
              'lm': lineA.ucis[40],
              'st': '*',
            },
          ],
        );
        conn.emitDelta(
          version: 2,
          boards: [
            {
              'id': 'g-gap',
              'n': 1,
              'ply': 42,
              'fen': lineA.positions[42].fen,
              'lm': lineA.ucis[41],
              'st': '*',
            },
          ],
        );
        conn.emitDelta(
          version: 3,
          boards: [
            {
              'id': 'g-gap',
              'n': 1,
              'ply': 43,
              'fen': lineA.positions[43].fen,
              'lm': lineA.ucis[42],
              'st': '*',
            },
          ],
        );
        await Future<void>.delayed(Duration.zero);
        final board40 = ChessGame.fromPgn('g-gap', pgnAt(40));
        final directCatchUp = replayDirectMovesOntoBroadcastGame(
          currentGame: board40,
          currentCanonicalPly: 40,
          currentPointer: const <int>[39],
          recentMoves: hub.recentMovesForGame('g-gap', afterPly: 40),
        );
        expect(directCatchUp, isNotNull);
        expect(directCatchUp!.appliedPly, 43);
        expect(directCatchUp.game.mainline.last.fen, lineA.positions[43].fen);
      }
      {
        final (:hub, :conn) = await openHub();
        conn.emitSnapshot(
          version: 10,
          boards: [
            {
              'id': 'g-gap',
              'n': 1,
              'ply': 42,
              'fen': lineA.positions[42].fen,
              'lm': lineA.ucis[41],
              'st': '*',
            },
          ],
        );
        conn.emitDelta(
          version: 11,
          boards: [
            {
              'id': 'g-gap',
              'n': 1,
              'ply': 43,
              'fen': lineA.positions[43].fen,
              'lm': lineA.ucis[42],
              'st': '*',
            },
          ],
        );
        await Future<void>.delayed(Duration.zero);

        final coordinator = BoardDirectGapReadCoordinator();
        var game = ChessGame.fromPgn('g-gap', pgnAt(40));
        var pointer = <int>[39];
        var appliedPly = 40;
        var askCount = 0;
        final pending = Completer<LiveGameUpdate>();

        bool askIfNeeded(int ply) => coordinator.request(
          gameId: 'g-gap',
          trigger: LiveGameUpdate(
            gameId: 'g-gap',
            fen: lineA.positions[ply].fen,
            lastMove: lineA.ucis[ply - 1],
            isDirectStream: true,
            directPly: ply,
          ),
          ask: (_, __) {
            askCount++;
            return (answer: pending.future, cancel: () {});
          },
          isStillActive: () => true,
          latestStreamPly: () => hub.latestPlyForGame('g-gap'),
          latestStreamFen: () => hub.streamStateForGame('g-gap')?.fen,
          isStreamAlive: () => hub.isGameStreamAlive('g-gap'),
          recentStreamMoves: () => hub.recentMovesForGame('g-gap'),
          boardAppliedPly: () => appliedPly,
          onAccepted: (fetched, {required isCorrection}) {
            game = ChessGame.fromPgn('g-gap', fetched.pgn!);
            appliedPly = game.mainline.length;
            pointer = <int>[appliedPly - 1];
            final replayed = replayDirectMovesOntoBroadcastGame(
              currentGame: game,
              currentCanonicalPly: appliedPly,
              currentPointer: pointer,
              recentMoves: hub.recentMovesForGame('g-gap', afterPly: appliedPly),
            );
            if (replayed != null) {
              game = replayed.game;
              pointer = replayed.pointer;
              appliedPly = replayed.appliedPly;
            }
          },
        );

        expect(askIfNeeded(42), isTrue);
        expect(askIfNeeded(43), isFalse);
        expect(askCount, 1);

        pending.complete(
          LiveGameUpdate(
            gameId: 'g-gap',
            pgn: pgnAt(41),
            fen: lineA.positions[41].fen,
            lastMove: lineA.ucis[40],
            isFullRow: true,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(askCount, 1);
        expect(appliedPly, 43);
        expect(game.mainline.last.fen, lineA.positions[43].fen);
        expect(pointer, [42]);
      }

      // 2) Moves 43 and 44 arrive while the gap read (triggered at 42) is pending.
      {
        final (:hub, :conn) = await openHub();
        conn.emitSnapshot(
          version: 1,
          boards: [
            {
              'id': 'g-gap',
              'n': 1,
              'ply': 42,
              'fen': lineA.positions[42].fen,
              'lm': lineA.ucis[41],
              'st': '*',
            },
          ],
        );
        await Future<void>.delayed(Duration.zero);

        final coordinator = BoardDirectGapReadCoordinator();
        var game = ChessGame.fromPgn('g-gap', pgnAt(40));
        var pointer = <int>[39];
        var appliedPly = 40;
        var askCount = 0;
        final pending = Completer<LiveGameUpdate>();

        bool askIfNeeded(LiveGameUpdate trigger) => coordinator.request(
          gameId: 'g-gap',
          trigger: trigger,
          ask: (_, __) {
            askCount++;
            return (answer: pending.future, cancel: () {});
          },
          isStillActive: () => true,
          latestStreamPly: () => hub.latestPlyForGame('g-gap'),
          latestStreamFen: () => hub.streamStateForGame('g-gap')?.fen,
          isStreamAlive: () => hub.isGameStreamAlive('g-gap'),
          recentStreamMoves: () => hub.recentMovesForGame('g-gap'),
          boardAppliedPly: () => appliedPly,
          onAccepted: (fetched, {required isCorrection}) {
            game = ChessGame.fromPgn('g-gap', fetched.pgn!);
            appliedPly = game.mainline.length;
            pointer = <int>[appliedPly - 1];
            final replayed = replayDirectMovesOntoBroadcastGame(
              currentGame: game,
              currentCanonicalPly: appliedPly,
              currentPointer: pointer,
              recentMoves: hub.recentMovesForGame('g-gap', afterPly: appliedPly),
            );
            if (replayed != null) {
              game = replayed.game;
              pointer = replayed.pointer;
              appliedPly = replayed.appliedPly;
            }
          },
        );

        expect(
          askIfNeeded(
            LiveGameUpdate(
              gameId: 'g-gap',
              fen: lineA.positions[42].fen,
              lastMove: lineA.ucis[41],
              isDirectStream: true,
              directPly: 42,
            ),
          ),
          isTrue,
        );
        for (final ply in [43, 44]) {
          conn.emitDelta(
            version: ply,
            boards: [
              {
                'id': 'g-gap',
                'n': 1,
                'ply': ply,
                'fen': lineA.positions[ply].fen,
                'lm': lineA.ucis[ply - 1],
                'st': '*',
              },
            ],
          );
          await Future<void>.delayed(Duration.zero);
          expect(
            askIfNeeded(
              LiveGameUpdate(
                gameId: 'g-gap',
                fen: lineA.positions[ply].fen,
                lastMove: lineA.ucis[ply - 1],
                isDirectStream: true,
                directPly: ply,
              ),
            ),
            isFalse,
          );
        }
        expect(askCount, 1);

        pending.complete(
          LiveGameUpdate(
            gameId: 'g-gap',
            pgn: pgnAt(41),
            fen: lineA.positions[41].fen,
            lastMove: lineA.ucis[40],
            isFullRow: true,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(appliedPly, 44);
        expect(game.mainline.last.fen, lineA.positions[44].fen);
      }

      // 3a) Take-back in between while gap read is pending: old 42/43 cleared,
      //     new 42/43 replayed after row at 41 resolves.
      {
        final (:hub, :conn) = await openHub();
        conn.emitSnapshot(
          version: 1,
          boards: [
            {
              'id': 'g-gap',
              'n': 1,
              'ply': 42,
              'fen': lineA.positions[42].fen,
              'lm': lineA.ucis[41],
              'st': '*',
            },
          ],
        );
        conn.emitDelta(
          version: 2,
          boards: [
            {
              'id': 'g-gap',
              'n': 1,
              'ply': 43,
              'fen': lineA.positions[43].fen,
              'lm': lineA.ucis[42],
              'st': '*',
            },
          ],
        );
        await Future<void>.delayed(Duration.zero);

        final coordinator = BoardDirectGapReadCoordinator();
        var game = ChessGame.fromPgn('g-gap', pgnAt(40));
        var pointer = <int>[39];
        var appliedPly = 40;
        var askCount = 0;
        final pending = Completer<LiveGameUpdate>();

        coordinator.request(
          gameId: 'g-gap',
          trigger: LiveGameUpdate(
            gameId: 'g-gap',
            fen: lineA.positions[42].fen,
            lastMove: lineA.ucis[41],
            isDirectStream: true,
            directPly: 42,
          ),
          ask: (_, __) {
            askCount++;
            return (answer: pending.future, cancel: () {});
          },
          isStillActive: () => true,
          latestStreamPly: () => hub.latestPlyForGame('g-gap'),
          latestStreamFen: () => hub.streamStateForGame('g-gap')?.fen,
          isStreamAlive: () => hub.isGameStreamAlive('g-gap'),
          recentStreamMoves: () => hub.recentMovesForGame('g-gap'),
          boardAppliedPly: () => appliedPly,
          onAccepted: (fetched, {required isCorrection}) {
            game = ChessGame.fromPgn('g-gap', fetched.pgn!);
            appliedPly = game.mainline.length;
            pointer = <int>[appliedPly - 1];
            final replayed = replayDirectMovesOntoBroadcastGame(
              currentGame: game,
              currentCanonicalPly: appliedPly,
              currentPointer: pointer,
              recentMoves: hub.recentMovesForGame('g-gap', afterPly: appliedPly),
            );
            if (replayed != null) {
              game = replayed.game;
              pointer = replayed.pointer;
              appliedPly = replayed.appliedPly;
            }
          },
        );

        // Take-back to 41 clears kept 42_old/43_old; upgrade in-flight read.
        conn.emitDelta(
          version: 3,
          boards: [
            {
              'id': 'g-gap',
              'n': 1,
              'ply': 41,
              'fen': lineA.positions[41].fen,
              'lm': lineA.ucis[40],
              'corrected': true,
              'st': '*',
            },
          ],
        );
        await Future<void>.delayed(Duration.zero);
        expect(hub.recentMovesForGame('g-gap').map((r) => r.ply), [41]);
        expect(
          coordinator.request(
            gameId: 'g-gap',
            trigger: LiveGameUpdate(
              gameId: 'g-gap',
              fen: lineA.positions[41].fen,
              lastMove: lineA.ucis[40],
              isDirectStream: true,
              isDirectCorrection: true,
              directPly: 41,
            ),
            ask: (_, __) {
              askCount++;
              return (answer: Completer<LiveGameUpdate>().future, cancel: () {});
            },
            isStillActive: () => true,
            latestStreamPly: () => hub.latestPlyForGame('g-gap'),
            latestStreamFen: () => hub.streamStateForGame('g-gap')?.fen,
            isStreamAlive: () => hub.isGameStreamAlive('g-gap'),
            recentStreamMoves: () => hub.recentMovesForGame('g-gap'),
            boardAppliedPly: () => appliedPly,
            onAccepted: (_, {required isCorrection}) {},
          ),
          isFalse,
        );
        expect(askCount, 1);

        // New line 42_new, 43_new arrive before DB row at 41 resolves.
        conn.emitDelta(
          version: 4,
          boards: [
            {
              'id': 'g-gap',
              'n': 1,
              'ply': 42,
              'fen': pos42Alt.fen,
              'lm': alt42Move.uci,
              'st': '*',
            },
          ],
        );
        conn.emitDelta(
          version: 5,
          boards: [
            {
              'id': 'g-gap',
              'n': 1,
              'ply': 43,
              'fen': pos43Alt.fen,
              'lm': alt43Move.uci,
              'st': '*',
            },
          ],
        );
        await Future<void>.delayed(Duration.zero);

        pending.complete(
          LiveGameUpdate(
            gameId: 'g-gap',
            pgn: pgnAt(41),
            fen: lineA.positions[41].fen,
            lastMove: lineA.ucis[40],
            isFullRow: true,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(appliedPly, 43);
        expect(game.mainline[41].uci, alt42Move.uci);
        expect(game.mainline[42].uci, alt43Move.uci);
        expect(game.mainline.last.fen, pos43Alt.fen);
      }

      // 3b) Board already at 43 on old line; stale pre-takeback DB rows at 43
      //     and 42 are refused, corrected row at 41 is accepted and replays new 42/43.
      {
        final (:hub, :conn) = await openHub();
        for (final ply in [41, 42, 43]) {
          conn.emitDelta(
            version: ply,
            boards: [
              {
                'id': 'g-gap',
                'n': 1,
                'ply': ply,
                'fen': lineA.positions[ply].fen,
                'lm': lineA.ucis[ply - 1],
                'st': '*',
              },
            ],
          );
        }
        // Take-back to 41 omitting `lm` preserves UCI when FEN matches.
        conn.emitDelta(
          version: 44,
          boards: [
            {
              'id': 'g-gap',
              'n': 1,
              'ply': 41,
              'fen': lineA.positions[41].fen,
              'corrected': true,
              'st': '*',
            },
          ],
        );
        conn.emitDelta(
          version: 45,
          boards: [
            {
              'id': 'g-gap',
              'n': 1,
              'ply': 42,
              'fen': pos42Alt.fen,
              'lm': alt42Move.uci,
              'st': '*',
            },
          ],
        );
        conn.emitDelta(
          version: 46,
          boards: [
            {
              'id': 'g-gap',
              'n': 1,
              'ply': 43,
              'fen': pos43Alt.fen,
              'lm': alt43Move.uci,
              'st': '*',
            },
          ],
        );
        await Future<void>.delayed(Duration.zero);

        final recent = hub.recentMovesForGame('g-gap');
        expect(recent.first.ply, 41);
        expect(recent.first.uci, lineA.ucis[40]);

        expect(
          shouldApplyBoardGapRead(
            fetchedRow: LiveGameUpdate(
              gameId: 'g-gap',
              pgn: pgnAt(43),
              fen: lineA.positions[43].fen,
              isFullRow: true,
            ),
            latestStreamPly: 43,
            latestStreamFen: pos43Alt.fen,
            streamAlive: true,
            isCorrection: true,
            expectedCorrectionFen: lineA.positions[41].fen,
            recentStreamMoves: recent,
            boardAppliedPly: 43,
          ),
          isFalse,
        );
        expect(
          shouldApplyBoardGapRead(
            fetchedRow: LiveGameUpdate(
              gameId: 'g-gap',
              pgn: pgnAt(42),
              fen: lineA.positions[42].fen,
              isFullRow: true,
            ),
            latestStreamPly: 43,
            latestStreamFen: pos43Alt.fen,
            streamAlive: true,
            isCorrection: true,
            expectedCorrectionFen: lineA.positions[41].fen,
            recentStreamMoves: recent,
            boardAppliedPly: 43,
          ),
          isFalse,
        );
        expect(
          shouldApplyBoardGapRead(
            fetchedRow: LiveGameUpdate(
              gameId: 'g-gap',
              pgn: pgnAt(41),
              fen: lineA.positions[41].fen,
              isFullRow: true,
            ),
            latestStreamPly: 43,
            latestStreamFen: pos43Alt.fen,
            streamAlive: true,
            isCorrection: true,
            expectedCorrectionFen: lineA.positions[41].fen,
            recentStreamMoves: recent,
            boardAppliedPly: 43,
          ),
          isTrue,
        );

        final rolledBack = ChessGame.fromPgn('g-gap', pgnAt(41));
        final replayed = replayDirectMovesOntoBroadcastGame(
          currentGame: rolledBack,
          currentCanonicalPly: 41,
          currentPointer: const <int>[40],
          recentMoves: hub.recentMovesForGame('g-gap', afterPly: 41),
        );
        expect(replayed, isNotNull);
        expect(replayed!.appliedPly, 43);
        expect(replayed.game.mainline[41].uci, alt42Move.uci);
        expect(replayed.game.mainline[42].uci, alt43Move.uci);
        expect(replayed.game.mainline.last.fen, pos43Alt.fen);
      }
    });
  });
}

extension on LiveGameUpdate {
  LiveGameUpdate copyWithForTest() => LiveGameUpdate(
    gameId: gameId,
    pgn: pgn,
    fen: fen,
    lastMove: lastMove,
    lastMoveTime: '2026-12-29T12:00:00.500Z',
    lastClockWhite: lastClockWhite,
    lastClockBlack: lastClockBlack,
    status: status,
    isFullRow: isFullRow,
  );
}

class _StalledLiveStreamRepository extends GameStreamRepository {
  _StalledLiveStreamRepository(this.stream);

  final Stream<LiveGameUpdate?> stream;

  @override
  Stream<LiveGameUpdate?> subscribeToLiveGameUpdate(String gameId) => stream;
}

class _SequencedLiveStreamRepository extends GameStreamRepository {
  _SequencedLiveStreamRepository(this.streams);

  final List<Stream<LiveGameUpdate?>> streams;
  int subscriptionCount = 0;

  @override
  Stream<LiveGameUpdate?> subscribeToLiveGameUpdate(String gameId) {
    final index = subscriptionCount++;
    return streams[index < streams.length ? index : streams.length - 1];
  }
}

const String _afterE4 =
    'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
const String _afterE4E5 =
    'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
const String _afterNf3 =
    'rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';

GamesTourModel _liveGame({
  required String pgn,
  required String fen,
  required String lastMove,
  required DateTime lastMoveTime,
  required int whiteClockSeconds,
  required int blackClockSeconds,
}) {
  return GamesTourModel(
    gameId: 'game-1',
    whitePlayer: PlayerCard(
      name: 'White',
      federation: '',
      title: '',
      rating: 2500,
      countryCode: '',
      team: null,
    ),
    blackPlayer: PlayerCard(
      name: 'Black',
      federation: '',
      title: '',
      rating: 2500,
      countryCode: '',
      team: null,
    ),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    whiteClockSeconds: whiteClockSeconds,
    blackClockSeconds: blackClockSeconds,
    gameStatus: GameStatus.ongoing,
    fen: fen,
    pgn: pgn,
    lastMove: lastMove,
    lastMoveTime: lastMoveTime,
    roundId: 'round-1',
    tourId: 'tour-1',
  );
}

({List<Position> positions, List<String> ucis}) _buildLegalLine(int plyCount) {
  final positions = <Position>[Chess.initial];
  final ucis = <String>[];
  final seen = <String>{Chess.initial.fen.split(' ').take(4).join(' ')};
  Position pos = Chess.initial;
  for (var i = 0; i < plyCount; i++) {
    final move = _pickAlternativeMove(pos, seenKeys: seen);
    pos = pos.play(move);
    positions.add(pos);
    ucis.add(move.uci);
    seen.add(pos.fen.split(' ').take(4).join(' '));
  }
  return (positions: positions, ucis: ucis);
}

Move _pickAlternativeMove(
  Position pos, {
  String? avoidUci,
  Set<String>? seenKeys,
}) {
  final candidates = <Move>[];
  for (final entry in pos.legalMoves.entries) {
    final from = entry.key;
    for (final to in entry.value.squares) {
      candidates.add(NormalMove(from: from, to: to));
    }
  }
  candidates.sort((a, b) => a.uci.compareTo(b.uci));
  for (final move in candidates) {
    if (move.uci == avoidUci) continue;
    final next = pos.play(move);
    if (next.isGameOver) continue;
    final key = next.fen.split(' ').take(4).join(' ');
    if (seenKeys != null && seenKeys.contains(key)) continue;
    return move;
  }
  for (final move in candidates) {
    if (move.uci == avoidUci) continue;
    return move;
  }
  throw StateError('No legal move found from ${pos.fen}');
}

class _FakeBoardDirectTransport implements DirectBroadcastTransport {
  final List<_FakeBoardDirectConnection> connections = [];

  @override
  Future<DirectBroadcastStreamConnection> open(
    Uri uri, {
    Duration connectTimeout = const Duration(seconds: 6),
  }) async {
    final conn = _FakeBoardDirectConnection();
    connections.add(conn);
    return conn;
  }

  @override
  Future<bool> postViewport(
    Uri uri, {
    required String streamId,
    required String? boards,
    Duration timeout = const Duration(seconds: 5),
  }) async => true;
}

class _FakeBoardDirectConnection implements DirectBroadcastStreamConnection {
  final StreamController<String> _lines = StreamController<String>();
  bool closed = false;

  @override
  Stream<String> get lines => _lines.stream;

  void emitHello({required String roundId, required int epoch, int version = 0}) {
    if (!closed && !_lines.isClosed) {
      _lines.add(
        jsonEncode(<String, Object?>{
          't': 'hello',
          'round': roundId,
          'v': version,
          'boards': 1,
          'heartbeat': 30000,
          'resumed': false,
          'streamId': 'stream-$epoch',
          'epoch': epoch,
          'viewport': 1,
          'clamped': false,
          'missing': 0,
          'maxViewport': 250,
        }),
      );
    }
  }

  void emitSnapshot({
    required int version,
    required List<Map<String, Object?>> boards,
  }) {
    if (!closed && !_lines.isClosed) {
      _lines.add(
        jsonEncode(<String, Object?>{'t': 'snapshot', 'v': version, 'b': boards}),
      );
    }
  }

  void emitDelta({
    required int version,
    required List<Map<String, Object?>> boards,
  }) {
    if (!closed && !_lines.isClosed) {
      _lines.add(
        jsonEncode(<String, Object?>{'t': 'd', 'v': version, 'b': boards}),
      );
    }
  }

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _lines.close();
  }
}
