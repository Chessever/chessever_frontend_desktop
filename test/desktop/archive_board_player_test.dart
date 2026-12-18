import 'package:chessever/desktop/services/archive_board_player.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/screens/gamebase/models/gamebase_game.dart';
import 'package:chessever/screens/gamebase/models/gamebase_player.dart';
import 'package:flutter_test/flutter_test.dart';

const maurizzi = GamebasePlayer(
  id: 'white',
  fideId: '36083534',
  name: 'Maurizzi, MarcAndria',
  gender: PlayerGender.male,
  fed: 'FRA',
);

class _Archive extends Fake implements GamebaseRepository {
  List<GamebasePlayer> results = [maurizzi];
  int searches = 0;

  @override
  Future<GamebasePlayer?> getPlayerById(String id) async =>
      id == 'white' ? maurizzi : null;

  @override
  Future<List<GamebasePlayer>> getPlayers({
    String? name,
    String? fideId,
    int pageNumber = 0,
    int pageSize = 20,
  }) async {
    searches++;
    return results;
  }
}

void main() {
  const key = (name: 'Marc`andria MAURIZZI', playerId: null);

  test('the 2023 broadcast spelling resolves to the French profile', () async {
    final result = await resolveArchiveBoardPlayer(_Archive(), key);
    expect(result?.fideId, '36083534');
    expect(result?.fed, 'FRA');
  });

  test('linked players take precedence, even on a failed lookup', () async {
    final archive = _Archive();
    for (final id in ['white', 'missing']) {
      final player = await resolveArchiveBoardPlayer(archive, (
        name: key.name,
        playerId: id,
      ));
      expect(player, id == 'white' ? maurizzi : null);
    }
    expect(archive.searches, 0);
  });

  test(
    'ambiguous, partial and truncated results cannot supply a photo',
    () async {
      final archive = _Archive();
      for (final results in [
        [maurizzi, maurizzi.copyWith(id: 'other', fideId: '99')],
        [maurizzi.copyWith(name: 'Maurizzi, MarcAndria Junior')],
        [maurizzi.copyWith(fideId: '0')],
        List.filled(20, maurizzi),
      ]) {
        archive.results = results;
        expect(await resolveArchiveBoardPlayer(archive, key), isNull);
      }
    },
  );

  test('skip placeholders and incomplete names', () async {
    final archive = _Archive();
    for (final name in ['?', 'Winner of QF1', 'White', 'M Maurizzi']) {
      expect(
        await resolveArchiveBoardPlayer(archive, (name: name, playerId: null)),
        isNull,
      );
    }
    expect(archive.searches, 0);
  });

  test('direct archive games retain FIDE IDs outside the PGN', () {
    final game = GamebaseGameWithPgn.fromJson({
      'id': 'game',
      'date': '2023-09-29T00:00:00Z',
      'result': 'W',
      'timeControl': 'CLASSICAL',
      'whiteFideId': 36083534,
      'blackFideId': 13905465,
      'blackPlayerId': 'black',
    });
    expect(game.whiteFideId, 36083534);
    expect(game.blackFideId, 13905465);
    expect(game.blackPlayerId, 'black');
  });
}
