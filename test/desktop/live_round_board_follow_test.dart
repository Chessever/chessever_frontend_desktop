import 'package:chessever/desktop/state/live_round_board_follow.dart';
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

void main() {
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
      isUserAnalysing: () => false,
    );
    expect(next.followGameId, 'r2-g2');
    expect(next.followRoundId, 'round-2');
  });
}
