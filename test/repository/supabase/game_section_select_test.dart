import 'package:chessever/desktop/services/likes/community_likes_repository.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A game's rating list is read from its own section. A select that embeds
  // `tours` and leaves these out puts its rows back on the event's label.
  const sectionColumns = [
    'tc:info->>tc',
    'fide_tc:info->>fideTC',
    'fide_tc_legacy:info->>fideTc',
    'section_name:name',
  ];

  test('every select that embeds tours asks for the section', () {
    final selects = {
      ...tourEmbeddingGameSelectsForTesting,
      'rankedLikes': rankedGameColumnsForTesting,
    };
    expect(selects, hasLength(5));
    for (final MapEntry(key: name, value: select) in selects.entries) {
      final compact = select.replaceAll(RegExp(r'\s+'), '');
      expect(compact, contains('tours!games_tour_id_fkey('), reason: name);
      for (final column in sectionColumns) {
        expect(compact, contains(column), reason: '$name: $column');
      }
    }
  });

  test('the list selects still carry the event label and no extra PGN', () {
    final summary = tourEmbeddingGameSelectsForTesting['summary']!;
    expect(summary, contains('time_control'));
    expect(RegExp(r'\bpgn\b').hasMatch(summary), isFalse);
    // The score card's rows do carry PGN: a forfeit is read from it.
    expect(
      RegExp(r'\bpgn\b').hasMatch(tourEmbeddingGameSelectsForTesting['list']!),
      isTrue,
    );
  });

  test('the unplayed check reads the position and the PGN, nothing more', () {
    expect(unplayedCheckSelectColumns.split(','), [
      'id',
      'status',
      'fen',
      'last_move',
      'pgn',
    ]);
    expect(kUnplayedCheckInFilterChunkSize, lessThanOrEqualTo(150));
  });
}
