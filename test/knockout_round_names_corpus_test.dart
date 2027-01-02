// The shared knockout round-name corpus
// (`_hubs/chessever/contracts/knockout-round-names-contract.md` §6), run
// through the phone's real parser and ordering. The fixture is byte-identical
// in chessever-frontend, chessever_frontend_desktop and chessever_web_frontend.
import 'dart:convert';
import 'dart:io';

import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/screens/tour_detail/bracket/utils/knockout_round_name.dart';
import 'package:chessever/screens/tour_detail/bracket/utils/knockout_stage_parser.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:flutter_test/flutter_test.dart';

class _Case {
  _Case(Map<String, dynamic> json)
    : name = json['name'] as String,
      lang = json['lang'] as String,
      stageKey = json['stageKey'] as String?,
      lane = json['lane'] as String?,
      legKind = json['legKind'] as String,
      legIndex = json['legIndex'] as int?;

  final String name;
  final String lang;
  final String? stageKey;
  final String? lane;
  final String legKind;
  final int? legIndex;
}

List<_Case> _loadCorpus() {
  final json =
      jsonDecode(
            File(
              'test/fixtures/knockout_round_names_corpus.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  return [
    for (final entry in json['cases'] as List<dynamic>)
      _Case(entry as Map<String, dynamic>),
  ];
}

void main() {
  final corpus = _loadCorpus();

  test('parseKnockoutRoundName reads every corpus name', () {
    for (final entry in corpus) {
      final parsed = parseKnockoutRoundName(entry.name);
      expect(
        (
          stageKey: parsed.stage?.key,
          lane: parsed.lane?.id,
          legKind: parsed.legKind.id,
          legIndex: parsed.legIndex,
        ),
        (
          stageKey: entry.stageKey,
          lane: entry.lane,
          legKind: entry.legKind,
          legIndex: entry.legIndex,
        ),
        reason: entry.name,
      );
    }
  });

  test('resolveLogicalKnockoutStage reads every corpus name', () {
    for (final entry in corpus) {
      final stage = resolveLogicalKnockoutStage(entry.name, '');
      final expected = entry.stageKey;
      if (expected == null) {
        expect(stage, isNull, reason: entry.name);
        continue;
      }
      final key = knockoutContractStageKey(stage!.key);
      final lane = entry.lane;
      expect(
        key,
        lane == null ? expected : '$lane:$expected',
        reason: entry.name,
      );
      // A custom prefix is labelled as written.
      if (expected.startsWith('custom:')) {
        expect(entry.name.startsWith(stage.label), isTrue);
      }
    }
  });

  group('ordering never depends on names', () {
  });

  test(
    'Games-tab grouping places every corpus round, never in Other pairings',
    () {
      // All corpus names as rounds of one knockout tour, each with games.
      final rounds = [
        for (var index = 0; index < corpus.length; index++)
          Round(
            id: 'r$index',
            slug: '',
            tourId: 'tour',
            tourSlug: 'tour',
            name: corpus[index].name,
            createdAt: DateTime.utc(2026, 8, 1).add(Duration(days: index)),
            startsAt: DateTime.utc(2026, 8, 1).add(Duration(days: index)),
            url: '',
          ),
      ];
      final groups = groupSingleTourKnockoutSourceRounds(
        sourceRounds: rounds,
        roundModels: [
          for (final round in rounds)
            GamesAppBarModel(
              id: round.id,
              name: round.name,
              startsAt: round.startsAt,
              roundStatus: RoundStatus.completed,
              sourceRoundIds: [round.id],
            ),
        ],
        gameRoundIds: [for (final round in rounds) round.id],
      );
      expect(
        groups.map((group) => group.stage.label),
        isNot(contains('Other pairings')),
      );
      final placed = {
        for (final group in groups)
          for (final round in group.sourceRounds) round.id: group.stage,
      };
      expect(placed.keys.toSet(), {for (final round in rounds) round.id});
      for (var index = 0; index < corpus.length; index++) {
        final expected = corpus[index].stageKey;
        if (expected == null) continue;
        final lane = corpus[index].lane;
        expect(
          knockoutContractStageKey(placed['r$index']!.key),
          lane == null ? expected : '$lane:$expected',
          reason: corpus[index].name,
        );
      }
    },
  );
}
