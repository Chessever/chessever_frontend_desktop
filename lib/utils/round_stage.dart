import 'package:chessever/screens/tour_detail/bracket/utils/knockout_round_name.dart';

/// What a round's slug says about its place in an event, for tables with one
/// column a round.
///
/// "Round 4", "Runda 9", "3. Rodada" and "Game 5" of a match are numbered
/// rounds. In "Semifinals | Game 1", "Tiebreak 1" and "Playoff 1" the number
/// counts games of a stage: read as round 1, the World Blitz Knockout showed
/// a semifinal, a tiebreak and the final in one column.
class RoundStage implements Comparable<RoundStage> {
  RoundStage._({
    required this.slug,
    required this.number,
    required this.label,
    required this.shortLabel,
    required this.isPlain,
    required int stageOrder,
    required int leg,
    required int legIndex,
    this.playedAt,
  }) : _stageOrder = stageOrder,
       _leg = leg,
       _legIndex = legIndex;

  factory RoundStage(String slug, {DateTime? playedAt}) {
    final words =
        slug
            .toLowerCase()
            .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
            .trim();
    final name = parseKnockoutRoundName(words);
    final stage = name.stage;
    int? number = int.tryParse(
      RegExp(r'^round-(\d+)$').firstMatch(stage?.key ?? '')?.group(1) ?? '',
    );
    var plain = number != null && name.legKind == KnockoutLegKind.none;
    if (stage == null) {
      final ofMatch = RegExp(r'^game (\d+)$').firstMatch(words);
      final counted =
          RegExp(r'\b(?:round|rd|r) (\d+)\b').firstMatch(words) ??
          RegExp(r'\b(\d+)\b').firstMatch(words);
      if (ofMatch != null) {
        plain = true;
        number = int.parse(ofMatch.group(1)!);
      } else if (name.legKind == KnockoutLegKind.none &&
          !_ofAStage.hasMatch(words) &&
          counted != null) {
        plain = true;
        number = int.parse(counted.group(1)!);
      }
    }
    return RoundStage._(
      slug: slug,
      number: number,
      isPlain: plain,
      label: plain ? '$number' : _stageLabel(name) ?? _label(words),
      shortLabel: plain ? '$number' : _short(name),
      stageOrder: stage?.sortOrder ?? 1 << 20,
      leg: name.legKind.index,
      legIndex: name.legIndex ?? 0,
      playedAt: playedAt,
    );
  }

  final String slug;

  /// The round's number; also of a leg of that round ("Round 4 | Game 2").
  final int? number;

  /// A round of its own, named by nothing but its [number].
  final bool isPlain;

  /// "7", "Semifinals · 1", "Tiebreak Rapid · 2", "Playoff 1".
  final String label;

  /// [label] in a few letters: "7", "SF 1", "TB 2". Null without one.
  final String? shortLabel;
  final DateTime? playedAt;

  final int _stageOrder;
  final int _leg;
  final int _legIndex;

  static final _ofAStage = RegExp(
    r'final|semi|quart|ottav|tie ?break|arm+ag+ed|play ?off|knock ?out|'
    r'\bgame\b',
  );

  /// "SF 1", "F TB", "4.2", for a column of a few letters. Null when the name
  /// has no short form.
  static String? _short(KnockoutRoundName name) {
    final stage = switch (name.stage?.key) {
      null => '',
      'final' => 'F',
      'semifinal' => 'SF',
      'quarterfinal' => 'QF',
      'third-place' => '3rd',
      final key when key.startsWith('round-of-') => 'R${key.substring(9)}',
      final key when key.startsWith('round-') => key.substring(6),
      _ => null,
    };
    if (stage == null) return null;
    final index = name.legIndex;
    final leg = switch (name.legKind) {
      KnockoutLegKind.none => '',
      KnockoutLegKind.game || KnockoutLegKind.timeControl => '${index ?? ''}',
      KnockoutLegKind.tiebreak => stage.isEmpty ? 'TB ${index ?? ''}' : 'TB',
      KnockoutLegKind.decider => 'Arm',
    };
    final text =
        name.legKind == KnockoutLegKind.game && int.tryParse(stage) != null
            ? '$stage.$leg'
            : '$stage $leg'.trim();
    return text.isEmpty ? null : text;
  }

  /// "Semifinals · 1", "Round of 16 Tiebreak"; null for a name the parser
  /// places only in part.
  static String? _stageLabel(KnockoutRoundName name) {
    final stage = name.stage;
    if (stage == null || stage.isCustom) return null;
    final index = name.legIndex;
    return switch (name.legKind) {
      KnockoutLegKind.none => stage.label,
      KnockoutLegKind.game when index != null => '${stage.label} · $index',
      KnockoutLegKind.tiebreak =>
        '${stage.label} Tiebreak${index == null ? '' : ' $index'}',
      KnockoutLegKind.decider => '${stage.label} Armageddon',
      _ => null,
    };
  }

  static String _label(String words) {
    final game = RegExp(r'\s*\bgame (\d+)\b').firstMatch(words);
    final rest = game == null ? words : words.replaceFirst(game.group(0)!, '');
    final title = [
      for (final word in rest.trim().split(' '))
        switch (word) {
          '' => '',
          'final' || 'finals' => 'Finals',
          'semifinal' => 'Semifinals',
          'quarterfinal' => 'Quarterfinals',
          'tie' => 'Tie',
          'tiebreaks' => 'Tiebreak',
          'break' || 'breaks' => 'break',
          _ => '${word[0].toUpperCase()}${word.substring(1)}',
        },
    ].join(' ').replaceAll('Tie break', 'Tiebreak');
    return game == null ? title : '$title · ${game.group(1)}';
  }

  /// Numbered rounds first, each followed by its own legs, then the stages in
  /// the order they were played.
  @override
  int compareTo(RoundStage other) {
    int legs() {
      for (final order in [
        _leg.compareTo(other._leg),
        _legIndex.compareTo(other._legIndex),
      ]) {
        if (order != 0) return order;
      }
      return slug.compareTo(other.slug);
    }

    final a = number, b = other.number;
    if (a != null && b != null) return a != b ? a.compareTo(b) : legs();
    if (a != null) return -1;
    if (b != null) return 1;
    final played = playedAt, otherPlayed = other.playedAt;
    if (played != null && otherPlayed != null) {
      final order = played.compareTo(otherPlayed);
      if (order != 0) return order;
    } else if (played != null || otherPlayed != null) {
      return played != null ? -1 : 1; // Not played yet comes last.
    }
    final order = _stageOrder.compareTo(other._stageOrder);
    return order != 0 ? order : legs();
  }
}

/// The stage of every slug among [games], each at the time of its first move
/// or, before that, of its start.
Map<String, RoundStage> roundStages<T>(
  Iterable<T> games, {
  required String Function(T game) slug,
  required DateTime? Function(T game) playedAt,
}) {
  final first = <String, DateTime?>{};
  for (final game in games) {
    final at = playedAt(game);
    first.update(
      slug(game),
      (known) => known == null || at != null && at.isBefore(known) ? at : known,
      ifAbsent: () => at,
    );
  }
  return {
    for (final MapEntry(:key, :value) in first.entries)
      key: RoundStage(key, playedAt: value),
  };
}
