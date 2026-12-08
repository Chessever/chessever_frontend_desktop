import 'package:chessever/desktop/services/engine/game_analysis_report.dart';
import 'package:chessever/desktop/services/play/bot_identity.dart';
import 'package:chessever/desktop/services/play/play_live_move_classifier.dart';
import 'package:chessever/desktop/services/play/play_models.dart';
import 'package:chessever/desktop/state/play_live_move_judgements.dart';
import 'package:chessever/desktop/state/play_session.dart';
import 'package:chessever/desktop/state/toby_enabled.dart';
import 'package:chessever/desktop/widgets/play_post_game_brief.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:dartchess/dartchess.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _start = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
const _moves = ['e2e4', 'e7e5', 'g1f3', 'b8c6'];

/// Answers 202 until [readyAfter] polls, then White's estimate.
class _Gamebase extends GamebaseRepository {
  _Gamebase(this.readyAfter) : super(Dio(), baseUrl: 'http://example.test');

  final int readyAfter;
  int calls = 0;

  @override
  Future<GamebaseTobyReply> getTobyPerformance(
    Map<String, Object?> body,
    CancelToken cancelToken, {
    bool recheckAccess = false,
  }) async {
    calls++;
    if (calls <= readyAfter) {
      return (
        statusCode: 202,
        data: <String, dynamic>{
          'status': 'pending',
          'progress': {'done': calls, 'total': 4},
        },
        retryAfter: const Duration(seconds: 2),
      );
    }
    return (
      statusCode: 200,
      data: <String, dynamic>{
        'model': 'toby2-level-v1',
        'cadence': 'blitz',
        'white': {
          'rating': 1775,
          'display': '1775',
          'method': 'rated',
          'moves': 2,
          'sd': 400,
        },
        'black': null,
      },
      retryAfter: null,
    );
  }
}

class _TobyOn extends TobyEnabledNotifier {
  @override
  bool build() => true;
}

/// Every move judged; the report a finished game would build.
class _Judged extends PlayLiveMoveClassifier {
  _Judged() : super(openEvaluator: () async => null) {
    state = const PlayLiveMoveJudgements(judgedMoves: 4);
  }

  int? whiteRatingAsked;

  @override
  GameAnalysisReport? completeReport({int? whiteRating, int? blackRating}) {
    whiteRatingAsked = whiteRating;
    final game = playLiveClassifierGame(_start, _moves);
    return GameAnalysisReport(
      fingerprint: 'fp-brief',
      positions: [
        for (final fen in [
          game.startingFen,
          for (final move in game.mainline) move.fen,
        ])
          GameReportPosition(
            fen: fen,
            lines: const [GameReportLine(moves: [], depth: 20, centipawns: 20)],
          ),
      ],
      moves: const [],
      whiteAccuracy: 67.1,
      blackAccuracy: 82.4,
      whiteEstimatedRating: 912,
      blackEstimatedRating: 1460,
      generatedAt: DateTime.utc(2026),
    );
  }
}

PlaySessionState _finished() => PlaySessionState(
  config: const PlayConfig(
    engine: BotEngineKind.stockfish,
    elo: 1400,
    category: TimeControlCategory.bullet,
    baseSeconds: 60,
    incrementSeconds: 0,
    color: PlayColorChoice.white,
  ),
  humanSide: Side.white,
  botIdentity: const BotIdentity(
    firstName: 'David',
    lastName: 'Brooks',
    countryCode: 'US',
    elo: 1400,
  ),
  position: Chess.initial,
  startingFen: _start,
  history: _moves,
  whiteMillis: 1000,
  blackMillis: 1000,
  lastClockTick: null,
  activeClock: null,
  engineThinking: false,
  premoves: const [],
  engineReady: true,
  engineStatus: '',
  endReason: PlayEndReason.blackResigned,
  outcome: Outcome.whiteWins,
  lastMove: null,
);

void main() {
  testWidgets('the game rating and accuracy show at once, beside the '
      "opponent's, and Toby's estimate joins when it comes", (tester) async {
    final gamebase = _Gamebase(2);
    final judged = _Judged();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          gamebaseRepositoryProvider.overrideWithValue(gamebase),
          tobyEnabledProvider.overrideWith(_TobyOn.new),
          playLiveMoveJudgementsProvider.overrideWith((ref, _) => judged),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 560,
              child: PlayPostGameBrief(
                state: _finished(),
                tabId: 'play-1',
                humanRating: 864,
                onPlayAgain: () {},
                onRematch: () {},
                onOpenReport: () {},
              ),
            ),
          ),
        ),
      ),
    );

    // Before Gamebase has answered anything.
    expect(find.text('Game rating'), findsOneWidget);
    expect(find.text('912'), findsOneWidget);
    expect(find.text('vs Brooks 1460'), findsOneWidget);
    expect(find.text('67.1'), findsOneWidget);
    expect(find.text('vs Brooks 82.4'), findsOneWidget);
    // The player's own rating anchors the estimate.
    expect(judged.whiteRatingAsked, 864);
    expect(find.text('Toby is reading your moves'), findsOneWidget);

    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(gamebase.calls, 3);
    expect(find.text('Toby rating 1775'), findsOneWidget);
    expect(find.text('Toby is reading your moves'), findsNothing);
  });
}
