import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';

void main() {
  group('broadcast result metadata', () {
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

}

class _StalledLiveStreamRepository extends GameStreamRepository {
  _StalledLiveStreamRepository(this.stream);

  final Stream<LiveGameUpdate?> stream;

  @override
  Stream<LiveGameUpdate?> subscribeToLiveGameUpdate(String gameId) => stream;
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
