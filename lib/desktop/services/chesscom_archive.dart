/// The public paths and prize data of the Events page's Chess.com choice.
library;

import 'package:intl/intl.dart';

const chesscomArchiveRoot = '/events/chesscom';

const chesscomCompetitions = {
  'titled-tuesday': 'Titled Tuesday',
  'thursday': '3+0 Thursday',
  'freestyle-friday': 'Freestyle Friday',
  'bullet-brawl': 'Bullet Brawl',
  'speed-chess-championship': 'Speed Chess Championship',
  'chesscom-open': 'Chess.com Open',
};

/// The series with an event page of their own, holding every edition.
const chesscomEventSeries = {
  'titled-tuesday',
  'thursday',
  'freestyle-friday',
  'bullet-brawl',
};

/// The series with an address of their own under [chesscomArchiveRoot]
/// (`CHESSCOM_SERIES` in web_worker/public_routes.js).
const chesscomArchiveSeries = {...chesscomEventSeries, 'chesscom-open'};

/// The series of a recorded edition, from its id.
String? chesscomEditionSeries(String id) =>
    id.startsWith('3-0-thursday-')
        ? 'thursday'
        : chesscomCompetitions.keys
            .where((series) => id.startsWith('$series-'))
            .firstOrNull;

enum ChesscomArchiveView { overview, results, earnings, edition, player }

typedef ChesscomArchiveLocation =
    ({ChesscomArchiveView view, String? series, String? detail});

final _archiveId = RegExp(r'^[a-z0-9][a-z0-9-]*$');

ChesscomArchiveLocation? parseChesscomArchivePath(String path) {
  final normalized =
      path.endsWith('/') ? path.substring(0, path.length - 1) : path;
  if (normalized == chesscomArchiveRoot) {
    return (view: ChesscomArchiveView.overview, series: null, detail: null);
  }
  if (!normalized.startsWith('$chesscomArchiveRoot/')) return null;
  final parts = normalized.substring(chesscomArchiveRoot.length + 1).split('/');
  if (parts.length == 2 && _archiveId.hasMatch(parts.last)) {
    final detailView = switch (parts.first) {
      'editions' => ChesscomArchiveView.edition,
      'players' => ChesscomArchiveView.player,
      _ => null,
    };
    if (detailView != null) {
      return (view: detailView, series: null, detail: parts.last);
    }
  }
  final series =
      chesscomCompetitions.containsKey(parts.first) ? parts.first : null;
  final view = switch (parts) {
    ['results'] || [_, 'results'] when parts.length == 1 || series != null =>
      ChesscomArchiveView.results,
    ['earnings'] || [_, 'earnings'] when parts.length == 1 || series != null =>
      ChesscomArchiveView.earnings,
    [_] when series != null => ChesscomArchiveView.overview,
    _ => null,
  };
  return view == null ? null : (view: view, series: series, detail: null);
}

String chesscomArchivePath(ChesscomArchiveView view, [String? series]) =>
    '$chesscomArchiveRoot${series == null ? '' : '/$series'}'
    '${view == ChesscomArchiveView.overview ? '' : '/${view.name}'}';

/// Resolves the website's old series and view query selectors on archive lists.
ChesscomArchiveLocation? chesscomArchiveLocation(Uri uri) {
  final parsed = parseChesscomArchivePath(uri.path);
  if (parsed == null || parsed.detail != null) return parsed;
  final query = uri.queryParameters;
  final oldSeries = query['series'];
  return (
    view:
        parsed.view == ChesscomArchiveView.overview
            ? switch (query['view']) {
              'results' => ChesscomArchiveView.results,
              'earnings' => ChesscomArchiveView.earnings,
              _ => parsed.view,
            }
            : parsed.view,
    series:
        parsed.series ??
        (chesscomCompetitions.containsKey(oldSeries) ? oldSeries : null),
    detail: null,
  );
}

class ChesscomEdition {
  ChesscomEdition.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      series = json['series'] as String,
      name = json['name'] as String,
      date = DateTime.parse(json['date'] as String),
      dateVerified = json['dateVerified'] != false,
      partialAwards = json['coverage'] == 'partial-awards',
      coverage = json['coverageNote'] as String?,
      resultWinner = (json['resultWinner'] as Map?)?['name'] as String?,
      sources = {
        if (json['sourceUrl'] case final String url) url,
        for (final source in (json['corroboratingSources'] as List? ?? []))
          source['url'] as String,
        for (final award in json['awards'] as List)
          if (award['sourceUrl'] case final String url) url,
      },
      games = [
        for (final game in (json['games'] as List? ?? []))
          (
            url: game['url'] as String,
            count: game['gameCount'] as int,
            name: game['name'] as String?,
          ),
      ],
      awards = [
        for (final award
            in (json['awards'] as List).cast<Map<String, dynamic>>())
          ChesscomAward.fromJson(award),
      ];

  final String id, series, name;
  final DateTime date;
  final bool dateVerified, partialAwards;
  final String? coverage, resultWinner;
  final Set<String> sources;
  final List<({String url, int count, String? name})> games;
  final List<ChesscomAward> awards;

  ChesscomAward? get winningAward =>
      awards.where((award) => award.placing && award.place == 1).firstOrNull;
}

class ChesscomAward {
  ChesscomAward.fromJson(Map<String, dynamic> json)
    : id = json['playerId'] as String,
      name = json['name'] as String,
      category = json['category'] as String,
      cents = ((json['amount'] as num) * 100).round(),
      place = json['place'] as int?,
      score = json['score']?.toString(),
      title = json['title'] as String?,
      fideId = json['fideId']?.toString(),
      blitzRating = json['blitzRating'] as int?,
      federation = json['federation'] as String?,
      derived = json['awardBasis'] == 'schedule_derived_from_official_results';

  final String id, name, category;
  final int cents;
  final int? place, blitzRating;
  final String? score, title, fideId, federation;
  final bool derived;
  bool get placing => category == 'placing';
  String get label =>
      placing ? (place == null ? 'Placing prize' : 'Place $place') : category;
  String get displayName => title == null ? name : '$title $name';
  String get ratingDetails => [
    displayName,
    if (federation case final code?) code,
    if (blitzRating case final rating? when rating > 0) '$rating blitz',
  ].join(' · ');
}

class ChesscomEarnings {
  ChesscomEarnings(this.player);
  final ChesscomAward player;
  final history = <({ChesscomEdition edition, ChesscomAward award})>[];
  final editions = <String>{}, wins = <String>{}, podiums = <String>{};
  int cents = 0;
}

Map<String, ChesscomEarnings> chesscomEarnings(
  Iterable<ChesscomEdition> editions,
) {
  final byPlayer = <String, ChesscomEarnings>{};
  for (final edition in editions) {
    for (final award in edition.awards) {
      final entry = byPlayer.putIfAbsent(
        award.id,
        () => ChesscomEarnings(award),
      );
      entry
        ..cents += award.cents
        ..history.add((edition: edition, award: award))
        ..editions.add(edition.id);
      final place = award.place;
      if (award.placing && place != null) {
        if (place == 1) entry.wins.add(edition.id);
        if (place <= 3) entry.podiums.add(edition.id);
      }
    }
  }
  return byPlayer;
}

final _wholeDollars = NumberFormat.currency(
  locale: 'en_US',
  symbol: r'$',
  decimalDigits: 0,
);
final _dollarsAndCents = NumberFormat.currency(locale: 'en_US', symbol: r'$');

/// "$42,200", with cents only when there are any.
String prizeMoney(int cents) =>
    (cents % 100 == 0 ? _wholeDollars : _dollarsAndCents).format(cents / 100);
