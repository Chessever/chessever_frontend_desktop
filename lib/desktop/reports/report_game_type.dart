import 'package:flutter/material.dart';

/// The kinds of game story a saved report can tell. Mirrors the phone's
/// `report_game_type.dart`: the [key]s are the wire keys the server writes
/// into `games.report_game_classification.tags`, shared by every app.
///
/// Stories can overlap; null (no type) means every saved report.
///
/// Deadlock was retired for Brilliant on the phone (39.17.2). The server still
/// writes its tag for older builds; this build ignores it, and an old
/// `/reports/deadlock` link opens All ([kRetiredReportGameTypeKeys]).
enum ReportGameType {
  missedChance(
    'missed_chance',
    'Missed Chance',
    'A player throws away a clearly winning position and does not win.',
  ),
  brilliant(
    'brilliant',
    'Brilliant',
    'A player finds a Brilliant move: a sound sacrifice the engine confirms.',
  ),
  upsideDown(
    'upside_down',
    'Upside Down',
    'Control changes sides multiple times.',
  ),
  comeback(
    'comeback',
    'Comeback',
    'The winner recovers from a clearly losing position.',
  ),
  oneBlunder(
    'one_blunder',
    'One Blunder',
    'One major mistake creates a lasting losing position.',
  ),
  greatEscape(
    'great_escape',
    'Great Escape',
    'A player saves a draw from a clearly losing position.',
  ),
  domination(
    'domination',
    'Domination',
    'The winner holds a clear advantage for much of the game.',
  ),
  squeeze(
    'squeeze',
    'Squeeze',
    'The winner gradually builds an edge and converts it.',
  ),
  miniature(
    'miniature',
    'Miniature',
    'A decisive game that finishes in under 25 moves.',
  ),
  marathon(
    'marathon',
    'Marathon',
    'A completed game lasting 80 moves or more.',
  );

  const ReportGameType(this.key, this.label, this.description);
  final String key;
  final String label;
  final String description;

  /// The type a wire key names, or null for All, an unknown key and a
  /// retired one. Used to read a filter back from a URL.
  static ReportGameType? fromKey(String? key) {
    final normalized = key?.trim().toLowerCase() ?? '';
    for (final type in values) {
      if (type.key == normalized) return type;
    }
    return null;
  }
}

/// Report type keys older builds shared that no longer name a type here.
const kRetiredReportGameTypeKeys = {'deadlock'};

/// A backend without the classification column has no type filters.
class ReportGameTypesUnavailable implements Exception {
  const ReportGameTypesUnavailable();
}

/// The filter row's order, as on the phone: All, then Missed Chance and
/// Brilliant, then the rest.
final List<ReportGameType?> kReportGameTypeOrder = List.unmodifiable([
  null,
  ReportGameType.missedChance,
  ReportGameType.brilliant,
  for (final type in ReportGameType.values)
    if (type != ReportGameType.missedChance && type != ReportGameType.brilliant)
      type,
]);

/// The phone's marks for each type (`ReportTypeChips.iconFor`).
IconData reportGameTypeIcon(ReportGameType? type) => switch (type) {
  null => Icons.assessment_rounded,
  ReportGameType.missedChance => Icons.heart_broken_rounded,
  ReportGameType.brilliant => Icons.diamond_rounded,
  ReportGameType.upsideDown => Icons.swap_vert_rounded,
  ReportGameType.comeback => Icons.u_turn_right_rounded,
  ReportGameType.oneBlunder => Icons.priority_high_rounded,
  ReportGameType.greatEscape => Icons.directions_run_rounded,
  ReportGameType.domination => Icons.castle_rounded,
  ReportGameType.squeeze => Icons.compress_rounded,
  ReportGameType.miniature => Icons.bolt_rounded,
  ReportGameType.marathon => Icons.route_rounded,
};

String reportGameTypeLabel(ReportGameType? type) => type?.label ?? 'All';

String reportGameTypeDescription(ReportGameType? type) =>
    type?.description ?? 'Every saved report, including unclassified games.';
