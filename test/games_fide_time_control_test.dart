import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/screens/standings/utils/fide_rating_change.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// The section's own FIDE label and name on the game models, their JSON and
// what compares them. The phone's test of the same fields is
// chessever-frontend test/games_fide_time_control_test.dart.

Map<String, dynamic> _row(Map<String, dynamic>? tours) => {
  'id': '9B4dQJvp',
  'round_id': 'w5MIG2OT',
  'round_slug': 'round-9',
  'tour_id': 'EkpniHMl',
  'tour_slug': 'croatian-team-championship-1-a-hsl',
  'status': '1-0',
  'fen': '2rk4/pp2P3/5qp1/8/4P1Q1/6BP/P4PPK/3r4 b - - 0 33',
  'last_move': 'd7e7',
  'players': [
    {'name': 'Kuru, Atilla', 'rating': 2523, 'fideId': 51607948},
    {'name': 'Horvath, Dominik', 'rating': 2566, 'fideId': 1642561},
  ],
  'tours': tours,
};

void main() {
  const section = 'Croatian Team Championship 2026 - 1. A HŠL';
  // The embed as PostgREST returns it for the Croatian Team Championship.
  const croatia = <String, dynamic>{
    'avg_elo': 2577,
    'tc': '90/40 + 30 min + 30 sec/move',
    'fide_tc': 'standard',
    'fide_tc_legacy': 'standard',
    'section_name': section,
    'group_broadcasts': {'time_control': 'rapid'},
  };

  test('the section label is read beside the event label, not over it', () {
    final game = Games.fromJson(_row(croatia));
    // Filters, cards and saved games still see the event's label.
    expect(game.timeControl, 'rapid');
    expect(game.timeControlText, '90/40 + 30 min + 30 sec/move');
    expect(game.fideTimeControl, 'standard');
    expect(game.sectionName, section);
    // The alias does not stand in for the tour name a list asks for.
    expect(game.tourName, isNull);
  });

  test('either spelling of the section label is read', () {
    Games withTours(Map<String, dynamic> tours) =>
        Games.fromJson(_row({...croatia, ...tours}));
    // Speed Chess Championship carries only Lichess's `fideTC`.
    expect(
      withTours({'fide_tc': 'blitz', 'fide_tc_legacy': null}).fideTimeControl,
      'blitz',
    );
    expect(
      withTours({'fide_tc': null, 'fide_tc_legacy': 'rapid'}).fideTimeControl,
      'rapid',
    );
    expect(
      withTours({'fide_tc': ' ', 'fide_tc_legacy': null}).fideTimeControl,
      isNull,
    );
    expect(
      withTours({'fide_tc': 3, 'fide_tc_legacy': null}).fideTimeControl,
      isNull,
    );
  });

  test('the tour name a list loads is the same column', () {
    // A select that embeds `name` and not the alias still names its section.
    final game = Games.fromJson(
      _row({'name': section, 'tc': '90/40 + 30 min + 30 sec/move'}),
    );
    expect(game.tourName, section);
    expect(game.sectionName, section);
  });

  test('the disk cache keeps it', () {
    final cached = Games.fromJson(Games.fromJson(_row(croatia)).toJson());
    expect(cached.fideTimeControl, 'standard');
    expect(cached.timeControl, 'rapid');
    expect(cached.timeControlText, '90/40 + 30 min + 30 sec/move');
    expect(cached.sectionName, section);
    expect(cached.copyWith(status: '0-1').fideTimeControl, 'standard');
    expect(cached.copyWith(status: '0-1').sectionName, cached.sectionName);
  });

  group('a row cached by an older build', () {
    // What `Games.toJson` wrote before the section fields existed.
    final old = Games.fromJson({
      ..._row(null),
      'time_control': 'rapid',
      'time_control_text': '90/40 + 30 min + 30 sec/move',
      'tour_name': section,
    });

    test('still resolves from its clock', () {
      expect(old.fideTimeControl, isNull);
      expect(ratingPoolForGame(GamesTourModel.fromGame(old)), 'standard');
    });

    test('has its section name from the list key it did write', () {
      expect(old.sectionName, section);
    });

    test('is not the network row, which replaces it', () {
      final fresh = GamesTourModel.fromGame(
        Games.fromJson(_row({...croatia, 'name': section})),
      );
      final cached = GamesTourModel.fromGame(old);
      expect(cached, isNot(fresh));
      expect(cached.copyWith(fideTimeControl: 'standard'), isNot(cached));
    });

    test('changes what the standings were computed from', () {
      String signature(Games game) =>
          standingsGamesSignature(AsyncValue.data([game]));
      final fresh = Games.fromJson(_row({...croatia, 'name': section}));
      expect(signature(old), isNot(signature(fresh)));
      expect(signature(fresh), signature(Games.fromJson(fresh.toJson())));
      for (final changed in [
        fresh.copyWith(timeControlText: '15 min + 10 sec'),
        fresh.copyWith(fideTimeControl: 'rapid'),
        fresh.copyWith(sectionName: '$section | Rapid'),
      ]) {
        expect(signature(changed), isNot(signature(fresh)));
      }
    });
  });

  test('the game model carries it into the rating list', () {
    final model = GamesTourModel.fromGame(Games.fromJson(_row(croatia)));
    expect(model.fideTimeControl, 'standard');
    expect(model.sectionName, section);
    expect(model.timeControl, 'rapid');
    expect(ratingPoolForGame(model), 'standard');
    expect(model.copyWith(boardNr: 3).fideTimeControl, 'standard');
    expect(model.copyWith(boardNr: 3).sectionName, section);
    expect(model.copyWith(boardNr: 3).hashCode, isNot(model.hashCode));
    expect(model.copyWith(), model);
    expect(model.copyWith().hashCode, model.hashCode);
  });

  test('a cloned clock is overruled by the section name on the model', () {
    final biel = GamesTourModel.fromGame(
      Games.fromJson(
        _row({
          'tc': '10 minutes + 5 seconds increment per move',
          'fide_tc': 'standard',
          'section_name': 'Biel 2026 | Biel Hospital Center(TRI)|Standard',
          'group_broadcasts': {'time_control': 'standard'},
        }),
      ),
    );
    expect(ratingPoolForGame(biel), 'standard');
  });

  test('a section reads its FIDE label under either key', () {
    expect(TourInfo.fromJson(const {'fideTC': 'rapid'}).fideTc, 'rapid');
    expect(TourInfo.fromJson(const {'fideTc': 'blitz'}).fideTc, 'blitz');
    expect(
      TourInfo.fromJson(const {'fideTC': 'rapid', 'fideTc': 'standard'}).fideTc,
      'rapid',
    );
    expect(TourInfo.fromJson(const {'fideTC': 3}).fideTc, isNull);
    expect(TourInfo.fromJson(const {}).fideTc, isNull);
  });
}
