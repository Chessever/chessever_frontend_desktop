import 'package:chessever/desktop/services/engine/game_analysis_report.dart'
    show GameReportStatus;
import 'package:chessever/desktop/widgets/engine_panel.dart'
    show reportRunsAgain, reportWentUnanswered;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/services/lichess_move_annotations_service.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';

GamesTourModel _stablePointsGame() => GamesTourModel(
  gameId: 'stable-game',
  whitePlayer: PlayerCard(
    name: 'Rozen, Eytan',
    federation: 'ISR',
    title: 'IM',
    rating: 2498,
    countryCode: 'ISR',
    team: null,
  ),
  blackPlayer: PlayerCard(
    name: 'Martirosyan, Haik M.',
    federation: 'ARM',
    title: 'GM',
    rating: 2653,
    countryCode: 'ARM',
    team: null,
  ),
  whiteTimeDisplay: '',
  blackTimeDisplay: '',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: GameStatus.draw,
  roundId: 'round-3',
  tourId: 'stable-tour',
  source: GameSource.supabase,
);

void main() {
  test('explorer line previews hide stale move decorations', () {
    expect(
      shouldShowBoardMoveDecorations(
        hasMovePreview: false,
        hasLinePreview: true,
      ),
      isFalse,
    );
    expect(
      shouldShowBoardMoveDecorations(
        hasMovePreview: true,
        hasLinePreview: false,
      ),
      isFalse,
    );
    expect(
      shouldShowBoardMoveDecorations(
        hasMovePreview: false,
        hasLinePreview: false,
      ),
      isTrue,
    );
  });

  test('generated report assessment preserves incoming Lichess commentary', () {
    final merged = mergeReportMoveAnnotations(
      lichessAnnotations: const <int, LichessMoveAnnotation>{
        2: LichessMoveAnnotation(
          type: LichessMoveAnnotationType.inaccuracy,
          comment: 'Lichess: Strong knight retreat.',
        ),
      },
      reportAnnotations: const <int, LichessMoveAnnotation>{
        2: LichessMoveAnnotation(
          type: LichessMoveAnnotationType.blunder,
          comment: '',
          useClassificationIcon: true,
        ),
      },
    );

    expect(merged[2]?.type, LichessMoveAnnotationType.blunder);
    expect(merged[2]?.useClassificationIcon, isTrue);
    expect(merged[2]?.comment, 'Lichess: Strong knight retreat.');
  });

  test('user quality assessment overrides the generated report badge', () {
    final resolved = resolveBoardMoveAssessment(
      isOnMainline: true,
      userNags: const <int>[4],
      pgnNags: const <int>[6, 16],
      moveAnnotation: const LichessMoveAnnotation(
        type: LichessMoveAnnotationType.inaccuracy,
        comment: '',
        useClassificationIcon: true,
        reportOwnsMoveQuality: true,
      ),
    );

    expect(resolved.annotation?.type, LichessMoveAnnotationType.blunder);
    expect(resolved.glyph, isNull);
  });

  test('pressing Report asks for it; moving on only shows existing ones', () {
    // Passing by without a report open: nothing is looked up or shown.
    var state = const GameReportRevealState().activate('game-a');
    expect(state.isLookingFor('game-a'), isFalse);

    // Pressed: asked for at once.
    state = state.toggle();
    expect(state.isVisibleFor('game-a'), isTrue);

    // Moved on with it open: only a lookup, which keeps the space calm.
    state = state.activate('game-b');
    expect(state.isVisibleFor('game-b'), isFalse);
    expect(state.isLookingFor('game-b'), isTrue);
    expect(state.keepsSpaceFor('game-b'), isTrue);

    // None exists: nothing is shown, and a late answer changes nothing.
    state = state.settle('game-b', exists: false);
    expect(state.isVisibleFor('game-b'), isFalse);
    expect(state.keepsSpaceFor('game-b'), isFalse);
    expect(state.settle('game-b', exists: true), same(state));

    // The next game has one: shown without another press.
    state = state.activate('game-c');
    expect(state.keepsSpaceFor('game-c'), isFalse);
    state = state.settle('game-c', exists: true);
    expect(state.isVisibleFor('game-c'), isTrue);

    // Opening the same game again keeps it; closing it ends the lookups.
    state = state.reopened().activate('game-c again');
    expect(state.isVisibleFor('game-c again'), isTrue);
    state = state.toggle().activate('game-d');
    expect(state.isLookingFor('game-d'), isFalse);

    // Asked, but refused or left before anything came of it: closed again.
    bool unanswered({
      bool loading = false,
      bool explained = false,
      GameReportStatus status = GameReportStatus.idle,
    }) => reportWentUnanswered(
      asked: true,
      loading: loading,
      explained: explained,
      status: status,
    );
    expect(unanswered(), isTrue);
    expect(unanswered(loading: true), isFalse);
    expect(unanswered(explained: true), isFalse);
    expect(unanswered(status: GameReportStatus.running), isFalse);
    expect(unanswered(status: GameReportStatus.completed), isFalse);
    expect(state.toggle().close().keepsSpaceFor('game-d'), isFalse);
  });

  test('Try Again on a slow report asks for it again', () {
    bool again({
      required bool answered,
      bool askedAgain = false,
      bool restarting = false,
      bool signedInForIt = false,
    }) => reportRunsAgain(
      answered: answered,
      askedAgain: askedAgain,
      restarting: restarting,
      signedInForIt: signedInForIt,
    );
    // The cancelled run still belongs to this game, so it has an answer.
    expect(again(answered: true, askedAgain: true, restarting: true), isTrue);
    // Any other answer is final, the second run's own included.
    expect(again(answered: true, askedAgain: true), isFalse);
    expect(again(answered: true, restarting: true), isFalse);
    // Another game asked meanwhile, or the reader signed in for the report.
    expect(again(answered: false, askedAgain: true), isTrue);
    expect(again(answered: false, signedInForIt: true), isTrue);
    expect(again(answered: false), isFalse);
  });

  test('clearing user quality reveals the cached report assessment', () {
    final resolved = resolveBoardMoveAssessment(
      isOnMainline: true,
      userNags: const <int>[],
      pgnNags: const <int>[6, 16],
      moveAnnotation: const LichessMoveAnnotation(
        type: LichessMoveAnnotationType.inaccuracy,
        comment: '',
        useClassificationIcon: true,
        reportOwnsMoveQuality: true,
      ),
    );

    expect(resolved.annotation?.type, LichessMoveAnnotationType.inaccuracy);
    expect(resolved.glyph, isNull);
  });

  test('reopened user quality marker overrides cached report assessment', () {
    final resolved = resolveBoardMoveAssessment(
      isOnMainline: true,
      userNags: const <int>[],
      pgnNags: const <int>[4, 16, 248],
      moveAnnotation: const LichessMoveAnnotation(
        type: LichessMoveAnnotationType.inaccuracy,
        comment: '',
        useClassificationIcon: true,
        reportOwnsMoveQuality: true,
      ),
    );

    expect(resolved.annotation?.type, LichessMoveAnnotationType.blunder);
    expect(resolved.glyph, isNull);
  });

  test(
    'neutral report yields to user quality while suppressing source quality',
    () {
      final merged = mergeReportMoveAnnotations(
        lichessAnnotations: const <int, LichessMoveAnnotation>{
          2: LichessMoveAnnotation(
            type: LichessMoveAnnotationType.inaccuracy,
            comment: 'Lichess: Keep this explanation.',
          ),
        },
        reportAnnotations: const <int, LichessMoveAnnotation>{},
        reportAnalyzedPlies: const <int>{2},
      );

      expect(merged[2]?.reportOwnsMoveQuality, isTrue);
      expect(merged[2]?.comment, 'Lichess: Keep this explanation.');

      final userResolved = resolveBoardMoveAssessment(
        isOnMainline: true,
        userNags: const <int>[2],
        pgnNags: const <int>[6],
        moveAnnotation: merged[2],
      );
      expect(userResolved.annotation?.type, LichessMoveAnnotationType.mistake);
      expect(userResolved.glyph, isNull);

      final sourceResolved = resolveBoardMoveAssessment(
        isOnMainline: true,
        userNags: const <int>[],
        pgnNags: const <int>[6],
        moveAnnotation: merged[2],
      );
      expect(sourceResolved.annotation, isNull);
      expect(sourceResolved.glyph, isNull);
    },
  );

  test('maps finished board results from each player perspective', () {
    expect(
      boardPlayerResultForSide(GameStatus.whiteWins, isWhite: true),
      DesktopBoardPlayerResult.won,
    );
    expect(
      boardPlayerResultForSide(GameStatus.whiteWins, isWhite: false),
      DesktopBoardPlayerResult.lost,
    );
    expect(
      boardPlayerResultForSide(GameStatus.blackWins, isWhite: false),
      DesktopBoardPlayerResult.won,
    );
    expect(
      boardPlayerResultForSide(GameStatus.draw, isWhite: true),
      DesktopBoardPlayerResult.draw,
    );
    expect(boardPlayerResultForSide(GameStatus.ongoing, isWhite: true), isNull);
  });

  test('finished board results show only at the start and original ending', () {
    const endingPly = 5;

    expect(
      shouldShowFinishedBoardResult(
        const <int>[],
        gameEndingPlyIndex: endingPly,
      ),
      isTrue,
    );
    expect(
      shouldShowFinishedBoardResult(const <int>[
        2,
      ], gameEndingPlyIndex: endingPly),
      isFalse,
    );
    expect(
      shouldShowFinishedBoardResult(const <int>[
        endingPly,
      ], gameEndingPlyIndex: endingPly),
      isTrue,
    );
    expect(
      shouldShowFinishedBoardResult(const <int>[
        endingPly,
        0,
        0,
      ], gameEndingPlyIndex: endingPly),
      isFalse,
    );
    expect(
      shouldShowFinishedBoardResult(const <int>[
        endingPly + 1,
      ], gameEndingPlyIndex: endingPly),
      isFalse,
    );
    expect(
      shouldShowFinishedBoardResult(
        const <int>[],
        gameEndingPlyIndex: endingPly,
        isPreviewing: true,
      ),
      isFalse,
    );
    expect(
      shouldShowFinishedBoardResult(
        const <int>[endingPly],
        gameEndingPlyIndex: endingPly,
        isPreviewing: true,
      ),
      isFalse,
    );
  });

  test('resolves compact board points from canonical standings', () {
    const standings = [
      PlayerStandingModel(
        countryCode: 'IND',
        name: 'Iniyan, Pa',
        score: 2581,
        scoreChange: 0,
        matchScore: '2 / 3',
        fideId: 25002767,
      ),
      PlayerStandingModel(
        countryCode: 'USA',
        name: 'Name Fallback',
        score: 2400,
        scoreChange: 0,
        matchScore: '1.5 / 2',
      ),
    ];

    expect(
      boardPlayerMatchScore(
        standings: standings,
        fideId: 25002767,
        name: 'Different spelling',
      ),
      '2/3',
    );
    expect(
      boardPlayerMatchScore(
        standings: standings,
        fideId: null,
        name: 'Name-Fallback',
      ),
      '1.5/2',
    );
    expect(compactBoardMatchScore('0 / 0'), isNull);
  });

  test('parses the Board round without reading digits from an opaque id', () {
    final game = _stablePointsGame().copyWith(
      roundId: 'opaque-2026-round-id',
      roundSlug: 'Round_7',
    );

    expect(boardGameRoundNumber(game), 7);
    expect(
      boardGameRoundNumber(
        _stablePointsGame().copyWith(roundId: 'opaque-2026-round-id'),
      ),
      isNull,
    );
    expect(
      boardGameRoundNumber(
        _stablePointsGame().copyWith(roundId: 'playground-7'),
      ),
      isNull,
    );
  });

  test('standing scope includes sibling board-category tour ids', () {
    final tourIds = resolveActiveStandingTourIds(
      selectedTourId: 'open-boards-1-66',
      selectedTourName: 'Open | Boards 1-66',
      tours: const [
        (id: 'open-boards-1-66', name: 'Open | Boards 1-66'),
        (id: 'open-boards-67-126', name: 'Open | Boards 67-126'),
        (id: 'women-boards-1-66', name: 'Women | Boards 1-66'),
      ],
    );

    expect(tourIds, contains('open-boards-1-66'));
    expect(tourIds, contains('open-boards-67-126'));
    expect(tourIds, isNot(contains('women-boards-1-66')));
  });

  test('board hover history key includes every tab-scoped sibling tour id', () {
    final key = boardPlayerHistoryKey(
      eventKey: const BoardTabEventGamesKey(tourId: 'open-boards-1-66'),
      eventGames: const <TournamentGameSummary>[
        TournamentGameSummary(
          id: 'board-1',
          name: 'Board 1',
          whitePlayer: 'Player One',
          blackPlayer: 'Opponent One',
          hasPgn: true,
          tourId: 'open-boards-1-66',
        ),
        TournamentGameSummary(
          id: 'board-67',
          name: 'Board 67',
          whitePlayer: 'Player One',
          blackPlayer: 'Opponent Two',
          hasPgn: true,
          tourId: 'open-boards-67-126',
        ),
      ],
      playerName: 'Player One',
      fideId: 1234,
      ownerId: 'board-tab',
    );

    expect(key?.tourIds, <String>['open-boards-1-66', 'open-boards-67-126']);
  });

  test('desktop board eval bar follows its own setting', () {
    expect(
      shouldShowDesktopBoardEvalBar(
        const EngineSettings(showEngineAnalysis: false, showEngineGauge: true),
      ),
      isTrue,
    );
    expect(
      shouldShowDesktopBoardEvalBar(
        const EngineSettings(showEngineAnalysis: true, showEngineGauge: false),
      ),
      isFalse,
    );
    expect(
      shouldShowDesktopBoardEvalBar(
        const EngineSettings(showEngineAnalysis: true, showEngineGauge: true),
      ),
      isTrue,
    );
  });

  test('game-card eval bar follows engine gauge setting only after load', () {
    expect(
      shouldShowGameCardEvalBarFromSettings(
        const AsyncValue.data(EngineSettings(showEngineGauge: true)),
      ),
      isTrue,
    );
    expect(
      shouldShowGameCardEvalBarFromSettings(
        const AsyncValue.data(EngineSettings(showEngineGauge: false)),
      ),
      isFalse,
    );
    expect(
      shouldShowGameCardEvalBarFromSettings(
        const AsyncValue<EngineSettings>.loading(),
      ),
      isFalse,
    );
  });

  test('board annotation clear hit-test sweeps clicks on board squares', () {
    const contentSize = Size(1000, 800);
    const boardSize = 600.0;
    const boardWithBar = 636.0;
    const topRowHeight = 44.0;
    const bottomRowHeight = 44.0;
    const headerGap = 4.0;

    // Column is centered: left = 182, board top = 76. Board itself starts
    // after the eval bar reservation and ends at x=818.
    expect(
      shouldClearBoardAnnotationsForBoardAreaClick(
        localPosition: const Offset(500, 350),
        contentSize: contentSize,
        boardSize: boardSize,
        boardWithBar: boardWithBar,
        topRowHeight: topRowHeight,
        bottomRowHeight: bottomRowHeight,
        headerGap: headerGap,
      ),
      isTrue,
      reason: 'left-clicks on the board sweep every drawn annotation',
    );
  });

  test('board annotation clear hit-test accepts empty board margin', () {
    expect(
      shouldClearBoardAnnotationsForBoardAreaClick(
        localPosition: const Offset(80, 350),
        contentSize: const Size(1000, 800),
        boardSize: 600,
        boardWithBar: 636,
        topRowHeight: 44,
        bottomRowHeight: 44,
        headerGap: 4,
      ),
      isTrue,
      reason: 'empty side margin around the board is the clear-all gesture',
    );
  });

  test('board annotation clear hit-test ignores player/control rows', () {
    expect(
      shouldClearBoardAnnotationsForBoardAreaClick(
        localPosition: const Offset(80, 40),
        contentSize: const Size(1000, 800),
        boardSize: 600,
        boardWithBar: 636,
        topRowHeight: 44,
        bottomRowHeight: 44,
        headerGap: 4,
      ),
      isFalse,
      reason: 'clicking player headers or board controls should not clear',
    );
  });

  test(
    'dirty board close confirmation only appears for notation-changing edits',
    () {
      expect(
        shouldConfirmBoardTabCloseForLocalNotationEdits(
          dirtySinceLoad: false,
          currentPgn: '1. e4 e5',
          lastAppliedPgn: '1. e4',
        ),
        isFalse,
      );
      expect(
        shouldConfirmBoardTabCloseForLocalNotationEdits(
          dirtySinceLoad: true,
          currentPgn: '1. e4 e5',
          lastAppliedPgn: '1. e4 e5',
        ),
        isFalse,
      );
      expect(
        shouldConfirmBoardTabCloseForLocalNotationEdits(
          dirtySinceLoad: true,
          currentPgn: '1. e4 e5',
          lastAppliedPgn: '1. e4',
        ),
        isTrue,
      );
      expect(
        shouldConfirmBoardTabCloseForLocalNotationEdits(
          dirtySinceLoad: true,
          currentPgn: '1. e4',
          lastAppliedPgn: null,
        ),
        isTrue,
      );
    },
  );

  test('empty board args do not overwrite a restored build-tree session', () {
    expect(
      shouldApplyEmptyBoardArgsSeed(
        hasRestoredSession: false,
        hasCurrentMoves: true,
        dirtySinceLoad: true,
        loadedFrom: 'tab:Player tree',
      ),
      isTrue,
    );
    expect(
      shouldApplyEmptyBoardArgsSeed(
        hasRestoredSession: true,
        hasCurrentMoves: true,
        dirtySinceLoad: true,
        loadedFrom: 'tab:Player tree',
      ),
      isFalse,
    );
    expect(
      shouldApplyEmptyBoardArgsSeed(
        hasRestoredSession: true,
        hasCurrentMoves: false,
        dirtySinceLoad: false,
        loadedFrom: 'tab:Player tree',
      ),
      isFalse,
    );
  });

  test('hydrated tab PGN is persisted even for background Board tabs', () {
    const args = BoardTabGameArgs(
      gameId: 'game-1',
      pgn: '',
      label: 'Alpha vs Beta',
      whiteName: 'Alpha',
      blackName: 'Beta',
    );

    expect(
      shouldPersistHydratedBoardTabPgn(
        hydratedTabId: 'background-tab',
        currentArgs: args,
        expectedGameId: 'game-1',
      ),
      isTrue,
    );
    expect(
      shouldApplyHydratedBoardTabPgn(
        activeTabId: 'explorer-tab',
        hydratedTabId: 'background-tab',
      ),
      isFalse,
    );
  });

  test('hydrated tab PGN is ignored when the tab changed games', () {
    const args = BoardTabGameArgs(
      gameId: 'game-2',
      pgn: '',
      label: 'Gamma vs Delta',
      whiteName: 'Gamma',
      blackName: 'Delta',
    );

    expect(
      shouldPersistHydratedBoardTabPgn(
        hydratedTabId: 'board-tab',
        currentArgs: args,
        expectedGameId: 'game-1',
      ),
      isFalse,
    );
  });
}
