import 'package:chessever/desktop/state/live_round_board_follow.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';

LiveRoundBoardGameFacts _game(
  String id, {
  int? boardNumber,
  int displayIndex = 1,
  bool isStarted = false,
  bool isLive = false,
  bool isFinished = false,
}) => LiveRoundBoardGameFacts(
  id: id,
  boardNumber: boardNumber,
  displayIndex: displayIndex,
  isStarted: isStarted || isLive || isFinished,
  isLive: isLive,
  isFinished: isFinished,
);

/// One reader on one tab: every look at the open game and the loaded rounds
/// goes through both steps, the way the games rail does it.
class _Reader {
  WatchedGame? _watched;
  LiveRoundBoardFollowState? _follow;

  String? look(
    String gameId, {
    required DateTime at,
    required GameStatus status,
    required DateTime? lastMove,
    LiveRoundBoardGameFacts? nextRoundBoard,
  }) {
    _watched = observeWatchedGame(
      previous: _watched,
      gameId: gameId,
      isFinished: status.isFinished,
      lastMoveTime: lastMove,
      now: at,
    );
    final decision = decideLiveRoundBoardFollow(
      previous: _follow,
      focusedGameId: gameId,
      rounds: [
        if (nextRoundBoard != null)
          LiveRoundBoardRoundFacts(roundId: 'next', games: [nextRoundBoard]),
        LiveRoundBoardRoundFacts(
          roundId: 'open',
          games: [
            LiveRoundBoardGameFacts.fromStatus(
              id: gameId,
              boardNumber: 28,
              displayIndex: 28,
              status: status,
              hasMoves: lastMove != null,
            ),
          ],
        ),
      ],
      sawFocusedGameEnd: _watched?.sawEnd ?? false,
      isUserAnalysing: () => false,
    );
    _follow = decision.state;
    return decision.followGameId;
  }

  void hide() => _watched = watchedGameAfterHiding(_watched);
}

LiveRoundBoardGameFacts _next({required bool hasMoves}) =>
    LiveRoundBoardGameFacts.fromStatus(
      id: 'next-game',
      boardNumber: 28,
      displayIndex: 28,
      status: GameStatus.ongoing,
      hasMoves: hasMoves,
    );

void main() {
  group('who may be taken to the next round', () {
    final opened = DateTime.utc(2026, 12, 24, 8);
    final longAgo = opened.subtract(const Duration(hours: 2));
    DateTime after(int seconds) => opened.add(Duration(seconds: seconds));

    test('a link to a finished game stays, however late the round loads', () {
      final reader = _Reader();
      String? look(int seconds, {LiveRoundBoardGameFacts? next}) => reader.look(
        'linked',
        at: after(seconds),
        status: GameStatus.whiteWins,
        lastMove: longAgo,
        nextRoundBoard: next,
      );
      expect(look(0), isNull);
      // The rest of the event arrives, then the round really starts.
      expect(look(5, next: _next(hasMoves: false)), isNull);
      expect(look(60, next: _next(hasMoves: true)), isNull);
      expect(look(120, next: _next(hasMoves: true)), isNull);
    });

    test('a stale row that still says live does not count as watching', () {
      final reader = _Reader();
      reader.look(
        'linked',
        at: opened,
        status: GameStatus.ongoing,
        lastMove: longAgo.subtract(const Duration(minutes: 5)),
      );
      for (final hasMoves in [false, true]) {
        expect(
          reader.look(
            'linked',
            at: after(20),
            status: GameStatus.whiteWins,
            lastMove: longAgo,
            nextRoundBoard: _next(hasMoves: hasMoves),
          ),
          isNull,
        );
      }
    });

    test('a live watcher moves on the first move, not on the pairing', () {
      final reader = _Reader();
      String? look(
        int seconds,
        GameStatus status, {
        LiveRoundBoardGameFacts? next,
      }) => reader.look(
        'watched',
        at: after(seconds),
        status: status,
        lastMove: after(seconds < 90 ? seconds - 5 : 85),
        nextRoundBoard: next,
      );
      expect(look(0, GameStatus.ongoing), isNull);
      expect(look(60, GameStatus.ongoing), isNull);
      expect(look(90, GameStatus.draw), isNull);
      expect(look(300, GameStatus.draw, next: _next(hasMoves: false)), isNull);
      expect(
        look(600, GameStatus.draw, next: _next(hasMoves: true)),
        'next-game',
      );
      // Back on the finished game: opened again, not watched to its end.
      reader.look(
        'next-game',
        at: after(610),
        status: GameStatus.ongoing,
        lastMove: after(605),
      );
      expect(look(620, GameStatus.draw), isNull);
      expect(look(625, GameStatus.draw, next: _next(hasMoves: true)), isNull);
    });

    test('an ending behind a hidden tab was not seen, a seen one is kept', () {
      for (final hiddenBeforeEnd in [true, false]) {
        final reader = _Reader();
        String? look(int seconds, GameStatus status, {bool next = false}) =>
            reader.look(
              'watched',
              at: after(seconds),
              status: status,
              lastMove: after(seconds < 60 ? seconds : 60),
              nextRoundBoard: next ? _next(hasMoves: true) : null,
            );
        look(0, GameStatus.ongoing);
        look(30, GameStatus.ongoing);
        if (hiddenBeforeEnd) reader.hide();
        if (!hiddenBeforeEnd) look(65, GameStatus.draw);
        if (!hiddenBeforeEnd) reader.hide();
        expect(
          look(900, GameStatus.draw, next: true),
          hiddenBeforeEnd ? isNull : 'next-game',
        );
      }
    });
  });

  test(
    'jumps from finished Round 1 board 1 to newly created Round 2 board 1',
    () {
      // First observation: only Round 1 exists and board 1 just finished.
      final first = decideLiveRoundBoardFollow(
        previous: null,
        focusedGameId: 'r1-b1',
        rounds: [
          LiveRoundBoardRoundFacts(
            roundId: 'round-1',
            games: [
              _game('r1-b1', boardNumber: 1, displayIndex: 1, isFinished: true),
              _game('r1-b2', boardNumber: 2, displayIndex: 2, isFinished: true),
            ],
          ),
        ],
        sawFocusedGameEnd: true,
        isUserAnalysing: () => false,
      );
      expect(first.followGameId, isNull);
      expect(first.state, isNotNull);
      expect(first.state!.suppressed, isFalse);

      // Next refresh: Round 2 appears (newest-first at index 0) and starts.
      final second = decideLiveRoundBoardFollow(
        previous: first.state,
        focusedGameId: 'r1-b1',
        rounds: [
          LiveRoundBoardRoundFacts(
            roundId: 'round-2',
            games: [
              _game('r2-b1', boardNumber: 1, displayIndex: 1, isLive: true),
              _game('r2-b2', boardNumber: 2, displayIndex: 2, isLive: true),
            ],
          ),
          LiveRoundBoardRoundFacts(
            roundId: 'round-1',
            games: [
              _game('r1-b1', boardNumber: 1, displayIndex: 1, isFinished: true),
              _game('r1-b2', boardNumber: 2, displayIndex: 2, isFinished: true),
            ],
          ),
        ],
        sawFocusedGameEnd: true,
        isUserAnalysing: () => false,
      );
      expect(second.followGameId, 'r2-b1');
      expect(second.followRoundId, 'round-2');
    },
  );

  test(
    'ignores unstarted future pairings until the next round actually starts',
    () {
      final initial = decideLiveRoundBoardFollow(
        previous: null,
        focusedGameId: 'r1-b3',
        rounds: [
          LiveRoundBoardRoundFacts(
            roundId: 'round-2',
            games: [_game('r2-b3', boardNumber: 3, displayIndex: 1)],
          ),
          LiveRoundBoardRoundFacts(
            roundId: 'round-1',
            games: [
              _game('r1-b3', boardNumber: 3, displayIndex: 1, isFinished: true),
            ],
          ),
        ],
        sawFocusedGameEnd: true,
        isUserAnalysing: () => false,
      );
      expect(initial.followGameId, isNull);
      expect(initial.state!.suppressed, isFalse);

      // Round 2 board 3 starts live -> advances to r2-b3.
      final started = decideLiveRoundBoardFollow(
        previous: initial.state,
        focusedGameId: 'r1-b3',
        rounds: [
          LiveRoundBoardRoundFacts(
            roundId: 'round-2',
            games: [
              _game('r2-b3', boardNumber: 3, displayIndex: 1, isLive: true),
            ],
          ),
          LiveRoundBoardRoundFacts(
            roundId: 'round-1',
            games: [
              _game('r1-b3', boardNumber: 3, displayIndex: 1, isFinished: true),
            ],
          ),
        ],
        sawFocusedGameEnd: true,
        isUserAnalysing: () => false,
      );
      expect(started.followGameId, 'r2-b3');
      expect(started.followRoundId, 'round-2');
    },
  );

  test(
    'never yanks a spectator who intentionally opened an older round while a newer round is already started',
    () {
      final openedPast = decideLiveRoundBoardFollow(
        previous: null,
        focusedGameId: 'r1-b1',
        rounds: [
          LiveRoundBoardRoundFacts(
            roundId: 'round-2',
            games: [
              _game('r2-b1', boardNumber: 1, displayIndex: 1, isLive: true),
            ],
          ),
          LiveRoundBoardRoundFacts(
            roundId: 'round-1',
            games: [
              _game('r1-b1', boardNumber: 1, displayIndex: 1, isFinished: true),
            ],
          ),
        ],
        sawFocusedGameEnd: true,
        isUserAnalysing: () => false,
      );
      expect(openedPast.followGameId, isNull);
      expect(openedPast.state!.suppressed, isTrue);

      // Even if Round 3 later starts, reviewing Round 1 stays suppressed.
      final round3Started = decideLiveRoundBoardFollow(
        previous: openedPast.state,
        focusedGameId: 'r1-b1',
        rounds: [
          LiveRoundBoardRoundFacts(
            roundId: 'round-3',
            games: [
              _game('r3-b1', boardNumber: 1, displayIndex: 1, isLive: true),
            ],
          ),
          LiveRoundBoardRoundFacts(
            roundId: 'round-2',
            games: [
              _game('r2-b1', boardNumber: 1, displayIndex: 1, isFinished: true),
            ],
          ),
          LiveRoundBoardRoundFacts(
            roundId: 'round-1',
            games: [
              _game('r1-b1', boardNumber: 1, displayIndex: 1, isFinished: true),
            ],
          ),
        ],
        sawFocusedGameEnd: true,
        isUserAnalysing: () => false,
      );
      expect(round3Started.followGameId, isNull);
    },
  );

  test(
    'holds transition while the focused game is still live and fires once it finishes',
    () {
      final watchingLive = decideLiveRoundBoardFollow(
        previous: null,
        focusedGameId: 'r1-b1',
        rounds: [
          LiveRoundBoardRoundFacts(
            roundId: 'round-1',
            games: [
              _game('r1-b1', boardNumber: 1, displayIndex: 1, isLive: true),
            ],
          ),
        ],
        sawFocusedGameEnd: true,
        isUserAnalysing: () => false,
      );

      // Round 2 starts before Round 1 status updates to finished -> hold.
      final held = decideLiveRoundBoardFollow(
        previous: watchingLive.state,
        focusedGameId: 'r1-b1',
        rounds: [
          LiveRoundBoardRoundFacts(
            roundId: 'round-2',
            games: [
              _game('r2-b1', boardNumber: 1, displayIndex: 1, isLive: true),
            ],
          ),
          LiveRoundBoardRoundFacts(
            roundId: 'round-1',
            games: [
              _game('r1-b1', boardNumber: 1, displayIndex: 1, isLive: true),
            ],
          ),
        ],
        sawFocusedGameEnd: true,
        isUserAnalysing: () => false,
      );
      expect(held.followGameId, isNull);

      // Round 1 finishes on the next update -> jumps immediately.
      final jumped = decideLiveRoundBoardFollow(
        previous: held.state,
        focusedGameId: 'r1-b1',
        rounds: [
          LiveRoundBoardRoundFacts(
            roundId: 'round-2',
            games: [
              _game('r2-b1', boardNumber: 1, displayIndex: 1, isLive: true),
            ],
          ),
          LiveRoundBoardRoundFacts(
            roundId: 'round-1',
            games: [
              _game('r1-b1', boardNumber: 1, displayIndex: 1, isFinished: true),
            ],
          ),
        ],
        sawFocusedGameEnd: true,
        isUserAnalysing: () => false,
      );
      expect(jumped.followGameId, 'r2-b1');
    },
  );

  test('does not discard unsaved analysis when the next round starts', () {
    final first = decideLiveRoundBoardFollow(
      previous: null,
      focusedGameId: 'r1-b1',
      rounds: [
        LiveRoundBoardRoundFacts(
          roundId: 'round-1',
          games: [
            _game('r1-b1', boardNumber: 1, displayIndex: 1, isFinished: true),
          ],
        ),
      ],
      sawFocusedGameEnd: true,
      isUserAnalysing: () => true,
    );
    final next = decideLiveRoundBoardFollow(
      previous: first.state,
      focusedGameId: 'r1-b1',
      rounds: [
        LiveRoundBoardRoundFacts(
          roundId: 'round-2',
          games: [
            _game('r2-b1', boardNumber: 1, displayIndex: 1, isLive: true),
          ],
        ),
        LiveRoundBoardRoundFacts(
          roundId: 'round-1',
          games: [
            _game('r1-b1', boardNumber: 1, displayIndex: 1, isFinished: true),
          ],
        ),
      ],
      sawFocusedGameEnd: true,
      isUserAnalysing: () => true,
    );
    expect(next.followGameId, isNull);
  });

  test('falls back to displayIndex when a tournament omits board numbers', () {
    final first = decideLiveRoundBoardFollow(
      previous: null,
      focusedGameId: 'r1-g2',
      rounds: [
        LiveRoundBoardRoundFacts(
          roundId: 'round-1',
          games: [
            _game('r1-g1', displayIndex: 1, isFinished: true),
            _game('r1-g2', displayIndex: 2, isFinished: true),
          ],
        ),
      ],
      sawFocusedGameEnd: true,
      isUserAnalysing: () => false,
    );
    final next = decideLiveRoundBoardFollow(
      previous: first.state,
      focusedGameId: 'r1-g2',
      rounds: [
        LiveRoundBoardRoundFacts(
          roundId: 'round-2',
          games: [
            _game('r2-g1', displayIndex: 1, isLive: true),
            _game('r2-g2', displayIndex: 2, isLive: true),
          ],
        ),
        LiveRoundBoardRoundFacts(
          roundId: 'round-1',
          games: [
            _game('r1-g1', displayIndex: 1, isFinished: true),
            _game('r1-g2', displayIndex: 2, isFinished: true),
          ],
        ),
      ],
      sawFocusedGameEnd: true,
      isUserAnalysing: () => false,
    );
    expect(next.followGameId, 'r2-g2');
    expect(next.followRoundId, 'round-2');
  });
}
