import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_actions.dart';
import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/repertoire/repertoire_feed.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_add_dialogs.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

String _fenAfter(List<String> moves) => repertoireLineEnd(moves)!.fen;

const _najdorf = [
  'e4', 'c5', 'Nf3', 'd6', 'd4', 'cxd4', 'Nxd4', 'Nf6', 'Nc3', 'a6', //
];

void main() {
  group('ordered replay', () {
    test('lands on the highest-priority position the game reaches', () {
      final game = [..._najdorf, 'Be3', 'e5'];
      final sicilian = _fenAfter(['e4', 'c5']);
      final najdorf = _fenAfter(_najdorf);
      // Najdorf first in priority: the game reaches it, so it wins even
      // though the Sicilian comes earlier in the game.
      expect(
        repertoireReplayIndex(
          startingFen: Chess.initial.fen,
          moves: game,
          candidates: [najdorf, sicilian],
        ),
        _najdorf.length - 1,
      );
      expect(
        repertoireReplayIndex(
          startingFen: Chess.initial.fen,
          moves: game,
          candidates: [sicilian, najdorf],
        ),
        1,
      );
      expect(
        repertoireReplayFen(
          startingFen: Chess.initial.fen,
          moves: game,
          candidates: [najdorf],
        ),
        najdorf,
      );
    });

    test('a position reached by another move order still lands', () {
      // 1.Nf3 c5 2.e4 d6 reaches the same position as 1.e4 c5 2.Nf3 d6.
      final target = _fenAfter(['e4', 'c5', 'Nf3', 'd6']);
      expect(
        repertoireReplayIndex(
          startingFen: Chess.initial.fen,
          moves: ['Nf3', 'c5', 'e4', 'd6', 'd4'],
          candidates: [target],
        ),
        3,
      );
    });

    test('a game reaching none opens where it always does', () {
      expect(
        repertoireReplayFenForPgn(
          '1. d4 d5 2. c4 *',
          candidates: [
            _fenAfter(['e4']),
          ],
        ),
        isNull,
      );
      expect(
        repertoireReplayFenForPgn(
          '1. e4 c5 2. Nf3 *',
          candidates: [
            _fenAfter(['e4', 'c5']),
          ],
        ),
        _fenAfter(['e4', 'c5']),
      );
    });

    test('positions come first, then openings from the longest line', () {
      final short =
          RepertoireOpening.fromJson({
            'eco': 'B20',
            'label': 'Sicilian',
            'moves': ['e4', 'c5'],
            'aggregate': false,
          })!;
      final long =
          RepertoireOpening.fromJson({
            'eco': 'B90',
            'label': 'Najdorf',
            'moves': _najdorf,
            'aggregate': false,
          })!;
      final position =
          RepertoirePosition.fromJson({
            'fen': _fenAfter(['d4', 'd5']),
            'title': 'QG',
            'moves': ['d4', 'd5'],
          })!;
      expect(
        repertoireReplayFens(openings: [short, long], positions: [position]),
        [
          position.fen,
          _fenAfter(_najdorf),
          _fenAfter(['e4', 'c5']),
        ],
      );
    });
  });

  group('entries', () {
    test('a named line: its end board and "code · After" caption', () {
      final entry = RepertoireEntry.opening(
        RepertoireOpening.fromJson({
          'eco': 'B90',
          'label': 'Sicilian Najdorf',
          'moves': _najdorf,
          'aggregate': false,
        })!,
      );
      expect(entry.boardFen, _fenAfter(_najdorf));
      expect(entry.lastMove, isNotNull);
      expect(entry.caption, 'B90 · After 5...a6');
      expect(entry.gamesArePremium, isTrue);
    });

    test('a position: its own board, Premium games (Trello #1529)', () {
      final fen = _fenAfter(['e4', 'e5', 'Nf3']);
      final entry = RepertoireEntry.position(
        RepertoirePosition.fromJson({
          'fen': fen,
          'title': 'Open game',
          'moves': ['e4', 'e5', 'Nf3'],
        })!,
      );
      expect(entry.boardFen, fen);
      expect(entry.caption, 'After 2.Nf3');
      expect(entry.historyFen, fen);
      expect(entry.gamesArePremium, isTrue);
    });

    test('a FEN or a move line both read as a position', () {
      final moves = readRepertoirePositionInput('1.e4 c5 2.Nf3');
      expect(moves.moves, ['e4', 'c5', 'Nf3']);
      expect(moves.fen, _fenAfter(['e4', 'c5', 'Nf3']));
      final fen = readRepertoirePositionInput(Chess.initial.fen);
      expect(fen.fen, Chess.initial.fen);
      expect(fen.moves, isEmpty);
      expect(readRepertoirePositionInput('1.e4 Ke7 2.Qxf7').error, isNotNull);
    });
  });

  group('every Repertoire game is Premium, as on the phone (#1529)', () {
    test('the whole feed opens only with access, positions alone too', () {
      expect(repertoireUnionGamesOpen(subscribed: false), isFalse);
      expect(repertoireUnionGamesOpen(subscribed: true), isTrue);
    });

    test('one entry, an opening or a position, opens only with access', () {
      expect(repertoireEntryGamesOpen(subscribed: false), isFalse);
      expect(repertoireEntryGamesOpen(subscribed: true), isTrue);
    });

    test('a guest and a free account may look, never open or copy', () {
      for (final action in DesktopAction.values) {
        final looks =
            const {
              DesktopAction.view,
              DesktopAction.sort,
              DesktopAction.filter,
            }.contains(action) ||
            desktopNeverGatedActions.contains(action);
        final decision = desktopAccessWithoutMembership(
          kRepertoireAccessContext.copyWith(
            action: action,
            quota: DesktopQuota.none,
          ),
        );
        expect(decision.isAllowed, looks, reason: action.name);
      }
    });

    test('a preview shows the first 20 games over all days', () {
      expect(repertoirePreviewCounts([3, 30, 4]), [3, 17, 0]);
      expect(repertoirePreviewCounts([2, 5]), [2, 5]);
    });
  });

  test('the feed view reads the phone\'s saved filters and sort', () {
    final view = RepertoireFeedFilter.of(
      GameFilter(
        timeControl: GameTimeControlFilter.blitz,
        minRating: 2400,
        sorts: const [
          GameSortCriterion(
            field: GamebaseSortField.avgElo,
            direction: GamebaseSortDirection.desc,
          ),
        ],
      ),
    );
    expect(view.pace, GameTimeControlFilter.blitz);
    expect(view.minRating, 2400);
    expect(view.sort?.field, GamebaseSortField.avgElo);
    expect(view.narrowed, isTrue);
    expect(
      RepertoireFeedKey(RepertoireMatch.empty, view),
      RepertoireFeedKey(
        RepertoireMatch.empty,
        RepertoireFeedFilter.of(
          GameFilter(
            timeControl: GameTimeControlFilter.blitz,
            minRating: 2400,
            sorts: const [
              GameSortCriterion(
                field: GamebaseSortField.avgElo,
                direction: GamebaseSortDirection.desc,
              ),
            ],
          ),
        ),
      ),
    );
  });
}
