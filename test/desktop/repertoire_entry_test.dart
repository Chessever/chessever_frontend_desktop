import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_actions.dart';
import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/repertoire/repertoire_feed.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_notation.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_add_dialogs.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/repository/local_storage/local_storage_repository.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

String _fenAfter(List<String> moves) => repertoireLineEnd(moves)!.fen;

const _najdorf = [
  'e4', 'c5', 'Nf3', 'd6', 'd4', 'cxd4', 'Nxd4', 'Nf6', 'Nc3', 'a6', //
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

  group('the Add Position notation', () {
    List<int> play(RepertoireNotation notation, String sans) {
      for (final san in sans.split(' ')) {
        notation.play(notation.position.parseSan(san)!);
      }
      return notation.pointer;
    }

    test('another move anywhere starts a subline and loses nothing', () {
      final notation = RepertoireNotation();
      play(notation, 'e4 c5 Nf3 d6 d4');
      notation.jump([1]);
      play(notation, 'Nc3 Nc6 f4');
      // One inside the subline too, and another first move.
      notation.jump([1, 0, 0]);
      play(notation, 'e6');
      expect(notation.moves, ['e4', 'c5', 'Nc3', 'e6']);
      notation.toStart();
      play(notation, 'd4');
      expect(notation.moves, ['d4']);
      notation.back();
      expect(notation.pointer, isEmpty);

      // A move the notation has is followed, never written twice.
      final before = exportGameToPgn(notation.game);
      play(notation, 'd4');
      notation.toStart();
      play(notation, 'e4 c5 Nc3 e6');
      expect(exportGameToPgn(notation.game), before);
      expect(notation.game.mainline.map((move) => move.san), [
        'e4', 'c5', 'Nf3', 'd6', 'd4', //
      ]);
    });

    test('castling by hand follows castling from a pasted line', () {
      final notation =
          RepertoireNotation()
            ..load(['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'Nf6', 'O-O', 'Nxe4']);
      notation.jump([5]);
      notation.play(const NormalMove(from: Square.e1, to: Square.g1));
      expect(notation.pointer, [6]);
    });

    test('promote and delete keep the rest of the notation', () {
      final notation = RepertoireNotation();
      play(notation, 'e4 c5 Nf3 d6');
      notation.jump([1]);
      play(notation, 'Nc3 Nc6');
      notation.promote([1, 0, 0]);
      expect(notation.game.mainline.map((move) => move.san), [
        'e4', 'c5', 'Nc3', 'Nc6', //
      ]);
      notation.jump([1, 0, 1]);
      expect(notation.moves, ['e4', 'c5', 'Nf3', 'd6']);
      notation.deleteLine([1, 0, 0]);
      expect(notation.moves, ['e4', 'c5']);
      notation.deleteAfter([0]);
      expect(notation.game.mainline.map((move) => move.san), ['e4']);
    });

    test('Undo of a reset brings the notation back until the next move', () {
      final notation = RepertoireNotation();
      expect((notation..reset()).canUndoReset, isFalse);
      play(notation, 'e4 c5 Nf3');
      notation.jump([1]);
      play(notation, 'Nc3 Nc6');
      final game = notation.game;
      final pointer = notation.pointer;
      notation.reset();
      expect(notation.atStart, isTrue);
      notation.undoReset();
      expect(notation.game, same(game));
      expect(notation.pointer, pointer);
      expect(notation.moves, ['e4', 'c5', 'Nc3', 'Nc6']);
      expect(notation.canUndoReset, isFalse);

      notation.reset();
      play(notation, 'd4');
      expect(notation.canUndoReset, isFalse);
    });

    test('a FEN starts a new notation without moves to replay', () {
      final notation = RepertoireNotation();
      play(notation, 'e4');
      final fen = _fenAfter(['e4', 'c5', 'Nf3']);
      notation.load(const [], fen: fen);
      expect(notation.position.fen, fen);
      play(notation, 'd6');
      expect(notation.moves, isEmpty);
      expect(notation.atStart, isFalse);
    });

    test('a saved position is known by every move order, saved once', () async {
      SharedPreferences.setMockInitialValues({});
      await SharedPreferencesService.instance.ensureInitialized();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final provider = repertoirePositionsProvider('user-1');
      Set<String> keys() => {
        for (final position in container.read(provider)) position.id,
      };
      Future<PositionSave> save(RepertoireNotation notation) => container
          .read(provider.notifier)
          .save(
            RepertoirePosition(
              fen: notation.position.fen,
              title: 'A line',
              moves: notation.moves,
            ),
            premium: false,
          );

      final notation = RepertoireNotation();
      play(notation, 'd4 d5 c4 e6 Nc3');
      expect(await save(notation), PositionSave.saved);
      notation.toStart();
      play(notation, 'c4 e6 Nc3 d5 d4');
      final key = repertoirePositionKey(notation.position.fen);
      expect(keys(), {key});
      expect(await save(notation), PositionSave.duplicate);

      // Deleting its moves leaves the saved position; Undo takes it.
      notation.deleteLine([0, 0, 0]);
      expect(keys(), {key});
      await container.read(provider.notifier).remove(key, undoesAdd: true);
      expect(keys(), isEmpty);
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
