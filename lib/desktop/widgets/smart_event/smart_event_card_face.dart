import 'package:chessever/desktop/widgets/smart_event/smart_event_board_window.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever/screens/group_event/smart_event/smart_event_tiers.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_state.dart';
import 'package:chessever/utils/eco_openings.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show RangeValues;

// What a smart event's card says, ported from the phone app
// (`smart_event_request_card.dart`, `smart_event_builder_sheet.dart`) so a
// smart event reads the same on every device.

const List<({String token, String caption})> _formats = [
  (token: 'standard', caption: 'Classical'),
  (token: 'rapid', caption: 'Rapid'),
  (token: 'blitz', caption: 'Blitz'),
];

const List<({String token, String caption})> _statuses = [
  (token: 'live', caption: 'Live'),
  (token: 'completed', caption: 'Completed'),
];

/// One sentence for a set of criteria: "Game average 2500+, rapid or blitz,
/// live events, B20–B99". Null with nothing picked.
String? smartEventBuilderSummary(FilterPopupState filter) {
  final parts = <String>[
    if (filter.minElo case final min? when min > kFilterMinElo)
      'Game average $min+'
    else if (filter.maxElo case final max? when max < kFilterMaxElo)
      'Game average under ${max + 1}',
    if (_orList([
          for (final f in _formats)
            if (filter.formatsAndStates.contains(f.token)) f.caption,
        ])
        case final formats?)
      formats,
    if (_orList([
          for (final s in _statuses)
            if (filter.formatsAndStates.contains(s.token)) s.caption,
        ])
        case final statuses?)
      '$statuses events',
  ];
  // Read as one sentence joined by commas. Words after the first drop their
  // capital; the ECO code, always last, keeps its own.
  for (var i = 1; i < parts.length; i++) {
    parts[i] = parts[i][0].toLowerCase() + parts[i].substring(1);
  }
  if (!filter.eco.isAll) parts.add(_ecoCode(filter.eco));
  return parts.isEmpty ? null : parts.join(', ');
}

String? _orList(List<String> items) {
  if (items.isEmpty) return null;
  final rest = [for (final s in items.skip(1)) s.toLowerCase()];
  if (rest.isEmpty) return items.first;
  final head = [items.first, ...rest.take(rest.length - 1)].join(', ');
  return '$head or ${rest.last}';
}

String _ecoCode(GameEcoFilter eco) {
  final family = EcoOpenings.getFamily(eco.code);
  final label = family?.rangeLabel ?? eco.displayText;
  return label.replaceAll('-', '–');
}

/// The criteria of [request] in the builder's words, the level left out: a
/// level card names its floor on the line above.
String? smartEventCardSummary(SmartEventRequest request) =>
    smartEventBuilderSummary(request.criteria.toPopupState());

/// Every criterion of [request] in one sentence, the level included: the
/// smart event pane's subtitle.
String? smartEventCriteriaSentence(SmartEventRequest request) {
  final state = request.criteria.toPopupState();
  return smartEventBuilderSummary(
    request.hasEloRange
        ? state.copyWith(
          eloRange: RangeValues(
            request.minElo.toDouble(),
            request.maxElo.toDouble(),
          ),
        )
        : state,
  );
}

/// Whether one of the events [request] holds is live.
bool smartEventHasLive(SmartEventRequest request) =>
    request.events.any((e) => e.tourEventCategory == TourEventCategory.live);

/// What a smart event's card says and draws, from its request and the
/// members today's broadcasts give it (null while they load).
///
/// - An opening never claims a number of events: membership is read from
///   the event-level criteria, which carry no ECO code. Its card names the
///   codes it covers ("ECO B20-B99") and its plate shows the position.
/// - A level never claims one either: membership cannot see a game's
///   rating. Its card names its floor ("Game average 2700+").
/// - Anything else (a time control, a status) counts its events and their
///   average, as an event list would.
@immutable
class SmartEventCardFace {
  const SmartEventCardFace({
    required this.shown,
    required this.count,
    required this.avg,
    required this.summary,
    this.metaText,
    this.deckEvents,
    this.opening,
  });

  /// The request with its members, when they count.
  final SmartEventRequest shown;
  final int count;
  final int avg;
  final String? summary;

  /// Replaces "3 events · Ø 2728" when the smart event is not a number of
  /// events.
  final String? metaText;
  final int? deckEvents;
  final SmartPlateLine? opening;

  /// The card's count line: [metaText], else "27 events · Ø 2712".
  String get metaLine {
    if (metaText case final meta?) return meta;
    final label = count == 1 ? shown.countSingular : shown.countPlural;
    return avg > 0 ? '$count $label · Ø $avg' : '$count $label';
  }

  /// Whether a member event is live now.
  bool get live => smartEventHasLive(shown);
}

/// [SmartEventCardFace] for [request], with [members] when they are read.
SmartEventCardFace smartEventCardFace(
  SmartEventRequest request,
  List<GroupEventCardModel>? members,
) {
  final shown = members == null ? request : request.withEvents(members);
  if (!request.eco.isAll) {
    return SmartEventCardFace(
      shown: shown,
      count: 0,
      avg: 0,
      metaText: smartEventOpeningLabel(request.eco),
      // An opening counts no events: one neutral board if it ever falls back
      // to the deck.
      deckEvents: 1,
      summary: smartEventOpeningCaption(request),
      opening: smartPlateLineFor(request),
    );
  }
  if (request.hasEloRange) {
    return SmartEventCardFace(
      shown: shown,
      count: 0,
      avg: 0,
      metaText: smartEventLevelMeta(request),
      summary: smartEventLevelCaption(request),
    );
  }
  final elos = [
    for (final e in shown.events)
      if (e.maxAvgElo > 0) e.maxAvgElo,
  ];
  return SmartEventCardFace(
    shown: shown,
    count: shown.events.length,
    avg:
        elos.isEmpty ? 0 : (elos.reduce((a, b) => a + b) / elos.length).round(),
    summary: smartEventCardSummary(shown),
  );
}

/// The opening [request] is built on, as its plate draws it; null without
/// one.
SmartPlateLine? smartPlateLineFor(SmartEventRequest request) {
  if (request.eco.isAll) return null;
  return SmartPlateLine(
    ecoCode: request.eco.code,
    moves: request.openingContext?.movePath ?? const <String>[],
  );
}

/// A level smart event's count line: "Game average 2700+", a band's
/// "Game average 2400–2599", or "Game average under 2400" for a ceiling
/// alone.
String smartEventLevelMeta(SmartEventRequest request) {
  final hasFloor = request.minElo > kFilterMinElo;
  final hasCeiling = request.maxElo < kFilterMaxElo;
  if (hasFloor && hasCeiling) {
    return 'Game average ${request.minElo}–${request.maxElo}';
  }
  if (hasCeiling) return 'Game average under ${request.maxElo + 1}';
  return 'Game average ${request.minElo}+';
}

/// A level smart event's last line, under its floor: what narrows it besides
/// the level, in the builder's words ("Rapid, live events"), else the tier's
/// title ("Super Grandmaster level"), never the floor again.
String smartEventLevelCaption(SmartEventRequest request) {
  final criteria = smartEventCardSummary(request);
  if (criteria != null) return criteria;
  final tier = smartTierForFloor(request.minElo);
  return tier == null ? 'Every time control' : '${tier.title} level';
}

/// What an opening smart event covers, in its card's count line: the ECO
/// range of a family ("ECO B20-B99"), else its one code ("ECO B90").
String smartEventOpeningLabel(GameEcoFilter eco) {
  final code = eco.code;
  final family = EcoOpenings.getFamily(code);
  if (family != null) return 'ECO ${family.rangeLabel}';
  return code == null ? 'ECO' : 'ECO ${code.trim().toUpperCase()}';
}

/// An opening smart event's last line, under the codes it covers: what
/// narrows it besides the opening ("Game average 2500+, classical"), else
/// the opening's moves ("1. e4 c5"), else what it gathers.
String smartEventOpeningCaption(SmartEventRequest request) {
  final state = request.criteria.toPopupState();
  final criteria = smartEventBuilderSummary(
    FilterPopupState(
      formatsAndStates: state.formatsAndStates,
      eloRange:
          request.hasEloRange
              ? RangeValues(
                request.minElo.toDouble(),
                request.maxElo.toDouble(),
              )
              : state.eloRange,
    ),
  );
  if (criteria != null) return criteria;
  final moves = request.openingContext?.movePath ?? const <String>[];
  if (moves.isNotEmpty) return formatOpeningMovePath(moves);
  return 'Current games in this opening';
}
