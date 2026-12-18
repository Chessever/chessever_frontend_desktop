import 'package:chessever/providers/player_backfill_provider.dart';
import 'package:chessever/repository/supabase/chess_player/chess_player_repository.dart';
import 'package:chessever/utils/placeholder_player_name.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  test('placeholder names are recognised, real names are not', () {
    for (final name in [
      null,
      '',
      '  ',
      'TBD',
      'tbd',
      'TBA',
      'BYE',
      'bye',
      '?',
      '??',
      'N.N.',
      'Unknown',
      'To be determined',
      'Winner of QF1',
      'Loser of SF 2',
    ]) {
      expect(isPlaceholderPlayerName(name), isTrue, reason: '$name');
    }
    for (final name in [
      'Carlsen, Magnus',
      'Tbilisi Team',
      'Byers, John',
      'Nn, Anna',
      'Le, Quang Liem',
    ]) {
      expect(isPlaceholderPlayerName(name), isFalse, reason: name);
    }
  });

  test('a placeholder name never reaches the player search', () async {
    final repository = _CountingRepository();
    final container = ProviderContainer(
      overrides: [chessPlayerRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);

    for (final name in ['TBD', 'BYE', '?', '']) {
      expect(
        await container.read(chessPlayerByNameProvider(name).future),
        null,
      );
    }
    expect(repository.searches, isEmpty);

    await container.read(chessPlayerByNameProvider('Carlsen, Magnus').future);
    expect(repository.searches, ['Carlsen, Magnus']);
  });
}

class _CountingRepository implements ChessPlayerRepository {
  final searches = <String>[];

  @override
  Future<List<ChessPlayer>> searchAllPlayers({
    required String query,
    int limit = 30,
    int offset = 0,
    Iterable<String>? titles,
  }) async {
    searches.add(query);
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
