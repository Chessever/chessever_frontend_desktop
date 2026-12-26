import 'dart:convert';

/// Which recurring event an event's name belongs to: the small index of who
/// won what before.
///
/// `tool/past_winners/build.py` builds the index and the files it names in
/// `assets/data/past_winners/`. A wrong history is worse than none: a rule
/// must match the whole name, and an event no rule knows gets nothing.
class PastWinnersIndex {
  PastWinnersIndex.parse(String source)
    : _rules = [
        for (final rule in (jsonDecode(source) as Map)['events'] as List)
          _EventRule(rule as Map<String, dynamic>),
      ];

  final List<_EventRule> _rules;

  /// The event that goes by one of [names].
  PastWinnersEvent? eventFor(Iterable<String> names) {
    for (final name in names) {
      final plain = PastWinners.normalize(name);
      for (final rule in _rules) {
        if (rule.matches(plain)) return PastWinnersEvent._(rule);
      }
    }
    return null;
  }

  static final _youth = RegExp(
    r'\b(u|under|sub)[- ]?\d{1,2}\b',
    caseSensitive: false,
  );

  /// Whether an event has youth groups only. Such an event can carry the plain
  /// name of the national championship.
  static bool isYouthOnly(Iterable<String> sections) =>
      sections.isNotEmpty && sections.every(_youth.hasMatch);

  Iterable<String> get ruleIds => _rules.map((rule) => rule.id);
}

class PastWinnersEvent {
  const PastWinnersEvent._(this._rule);

  final _EventRule _rule;
  String get id => _rule.id;

  /// The file in `assets/data/past_winners/` with this event's winners.
  String get file => _rule.file;
}

/// What one event shows: its winners, or nothing.
class PastWinnersAnswer {
  const PastWinnersAnswer.none()
    : fromServer = false,
      linked = false,
      tab = null,
      _event = null,
      _winners = null;

  const PastWinnersAnswer.builtIn(
    PastWinnersEvent this._event,
    PastWinners this._winners,
  ) : fromServer = false,
      linked = false,
      tab = null;

  const PastWinnersAnswer._server(
    this._event,
    this._winners, {
    this.linked = false,
    this.tab,
  }) : fromServer = true;

  /// Reads the answer of `event_past_winners`. Null when it cannot be used:
  /// another format, or a list that would not draw.
  static PastWinnersAnswer? parse(Object? json) {
    if (json is! Map || json['v'] != 1) return null;
    if (json['none'] == true) {
      return const PastWinnersAnswer._server(null, null);
    }
    try {
      final data = json.cast<String, dynamic>();
      final event = PastWinnersEvent._(
        _EventRule({
          'id': data['event'],
          'file': '',
          'group': data['group'],
          'tabs': data['tabs'],
        }),
      );
      if (event._rule.tabs.isEmpty) return null;
      final winners = PastWinners._read(data);
      // Read every row once, so that nothing can fail while drawing.
      final all = winners.forEvent(event, year: 9999, finished: true);
      if (all != null) {
        for (final tab in all.tabs) {
          tab
            ..record
            ..homeCity;
        }
      }
      return PastWinnersAnswer._server(
        event,
        winners,
        linked: data['linked'] == true,
        tab: data['tab'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  final bool fromServer;

  /// Somebody chose these winners for this very event, so no doubt about its
  /// name or its sections counts.
  final bool linked;

  /// The tab to open first, when somebody chose one for this event.
  final String? tab;
  final PastWinnersEvent? _event;
  final PastWinners? _winners;

  /// See [PastWinners.forEvent].
  PastWinnersHistory? history({
    required int year,
    required bool finished,
    DateTime? until,
  }) => switch (_event) {
    final event? => _winners?.forEvent(
      event,
      year: year,
      finished: finished,
      until: until,
    ),
    null => null,
  };
}

/// The winners of the events in one file, year by year.
class PastWinners {
  PastWinners._(this._series, this._players);

  factory PastWinners.parse(String source) =>
      PastWinners._read(jsonDecode(source) as Map<String, dynamic>);

  factory PastWinners._read(Map<String, dynamic> data) {
    return PastWinners._(
      (data['series'] as Map<String, dynamic>).map(
        (id, value) => MapEntry(id, value as Map<String, dynamic>),
      ),
      (data['players'] as Map<String, dynamic>).map(
        (name, value) => MapEntry(name, value as Map<String, dynamic>),
      ),
    );
  }

  final Map<String, Map<String, dynamic>> _series;
  final Map<String, Map<String, dynamic>> _players;

  /// Title matches are not counted: a defended title is not a new one, and
  /// from 1993 to 2006 there were two champions.
  static const _uncounted = {'wch', 'wwch'};

  /// 2026 for the season "2025/26", 2000 for "1999/00".
  static int? _seasonEnd(Object? label) {
    final parts = RegExp(r'^(\d{4})/(\d\d)$').firstMatch('$label');
    if (parts == null) return null;
    final start = int.parse(parts[1]!);
    final end = start - start % 100 + int.parse(parts[2]!);
    return end < start ? end + 100 : end;
  }

  static const _plain = {
    'a': 'áàâäãåāăą',
    'c': 'çčćĉ',
    'd': 'ďđð',
    'e': 'éèêëēėęě',
    'g': 'ğģ',
    'i': 'íìîïīįı',
    'k': 'ķ',
    'l': 'łļľ',
    'n': 'ñńňņ',
    'o': 'óòôöõøőō',
    'r': 'řŕ',
    's': 'šșşś',
    't': 'țţť',
    'u': 'úùûüūůűų',
    'y': 'ýÿ',
    'z': 'žżź',
  };
  static final _accents = {
    for (final MapEntry(key: plain, value: letters) in _plain.entries)
      for (final letter in letters.split('')) letter: plain,
  };

  /// Lower case letters and numbers, one space between words.
  static String _words(String text) =>
      text
          .toLowerCase()
          // A lower case Turkish İ is an i and a separate dot.
          .replaceAll('\u0307', '')
          .split('')
          .map((letter) => _accents[letter] ?? letter)
          .join()
          .replaceAll(RegExp('[^a-z0-9]+'), ' ')
          .trim();

  /// An event's name without what changes from year to year.
  static String normalize(String name) => _words(name)
      .replaceAll(RegExp(r'\b(19|20)\d\d\b'), ' ')
      .replaceAll(RegExp(' +'), ' ')
      .trim()
      .replaceFirst(
        RegExp(r'^((\d+(st|nd|rd|th)?|[ivxl]+|fide|gct|the) )+'),
        '',
      );

  /// The history to show on an event that starts in [year].
  ///
  /// A later year's winner is never
  /// part of it, and this year's only once that title is decided: the event
  /// has [finished], or the title's own last day has come. World Rapid ends
  /// two days before World Blitz, and a winner enters the file only after the
  /// last game. An event held several times a year ends its list with the
  /// edition that was over by [until], the event's last day.
  PastWinnersHistory? forEvent(
    PastWinnersEvent event, {
    required int year,
    required bool finished,
    DateTime? until,
    DateTime? now,
  }) {
    final rule = event._rule;
    final today = (now ?? DateTime.now()).toUtc();
    bool decided(Map<String, dynamic> row) {
      // A weekly event goes by its day, whatever year its name says.
      if (row['day'] == true) {
        final day = DateTime.parse('${row['end']}T00:00:00Z');
        final last = until ?? today;
        return day.isBefore(DateTime.utc(last.year, last.month, last.day)) ||
            finished && !day.isAfter(last);
      }
      // A league's season ends in the year after it began: "2025/26", and once
      // "2019/21". An event played in spring belongs to the season before.
      if ((_seasonEnd(row['label']), until) case (final ends?, final last?)) {
        return ends < last.year ||
            ends == last.year && (finished || last.month > 7);
      }
      if ((row['year'] as int) < year) return true;
      final end = DateTime.tryParse('${row['end'] ?? ''}T00:00:00Z');
      // An event named after last year and played in January: its own winner
      // can stand under the year it was played in.
      if (row['year'] != year) {
        return finished && end != null && until != null && !end.isAfter(until);
      }
      if (end == null) return finished;
      if (until != null && end.isAfter(until.add(const Duration(days: 1)))) {
        return false;
      }
      return finished || !today.isBefore(end);
    }

    final tabs = [
      for (final tab in rule.tabs)
        if (_editions(tab.series, decided) case final editions
            when editions.isNotEmpty)
          PastWinnersTab._(
            tab,
            _series[tab.series]!['name'] as String,
            rule.group,
            _series[tab.series]!['own'] == true,
            _series[tab.series]!['partial'] == true,
            editions,
          ),
    ];
    // One line is this event's own result, not a history.
    if (tabs.every((tab) => tab.editions.length < 2)) return null;
    return PastWinnersHistory._(tabs);
  }

  List<PastEdition> _editions(
    String series,
    bool Function(Map<String, dynamic> row) decided,
  ) {
    final counts = <String, int>{};
    // Titles count only when every edition is known: not from our broadcasts,
    // and not while some winners still wait for a second source.
    final counted =
        !_uncounted.contains(series) &&
        _series[series]!['own'] != true &&
        _series[series]!['partial'] != true;
    final rows = (_series[series]!['editions'] as List)
        .cast<Map<String, dynamic>>()
        .where(decided);
    // The file is newest first; titles add up from the oldest.
    final oldestFirst = [
      for (final row in rows.toList().reversed)
        PastEdition._(
          year: row['year'] as int,
          label: row['label'] as String?,
          city: row['city'] as String?,
          runnerUp: row['runnerUp'] as String?,
          score: row['score'] as String?,
          note: row['note'] as String?,
          winners: [
            for (final team in row['teams'] as List? ?? const [])
              if (team case {'name': final String name})
                PastWinner._(
                  name,
                  team['fed'] as String?,
                  counted ? counts[name] = (counts[name] ?? 0) + 1 : null,
                  null,
                ),
            for (final winner in row['winners'] as List? ?? const [])
              if (winner case {'name': final String name})
                PastWinner._(
                  name,
                  winner['fed'] as String?,
                  counted ? counts[name] = (counts[name] ?? 0) + 1 : null,
                  _players[name] ?? const {},
                ),
          ],
        ),
    ];
    return oldestFirst.reversed.toList(growable: false);
  }
}

class PastWinnersHistory {
  const PastWinnersHistory._(this.tabs);

  /// What our sections call a women's group, without accents.
  static const _women = {
    'women',
    'womens',
    'femenino',
    'femminile',
    'frauen',
    'kobiet',
    'zen',
  };

  /// One per title the event decides: World Rapid & Blitz has four.
  final List<PastWinnersTab> tabs;

  /// The title that fits the event's selected section, such as
  /// "World Rapid & Blitz 2026 | Blitz | Women", else the first.
  PastWinnersTab tabFor(String? section) {
    final name = section ?? '';
    // What follows the event's own name, when the two are told apart.
    final bar = name.indexOf('|');
    final words =
        PastWinners._words(
          bar < 0 ? name : name.substring(bar + 1),
        ).split(' ').toSet();
    final speeds = {
      for (final tab in tabs)
        if (tab.speed case final speed?
            when words.contains(PastWinners._words(speed)))
          speed,
    };
    // "Open and Women" is the whole event, not the women's half of it.
    final women =
        words.any(_women.contains) &&
        !words.contains('open') &&
        !words.contains('absoluto');
    int fit(PastWinnersTab tab) =>
        ((tab.group == 'Women') == women ? 2 : 0) +
        (words.contains(tab.group?.toLowerCase()) ? 1 : 0) +
        (speeds.length == 1 && speeds.contains(tab.speed) ? 1 : 0);
    return tabs.reduce((best, tab) => fit(tab) > fit(best) ? tab : best);
  }
}

class PastWinnersTab {
  PastWinnersTab._(
    _RuleTab tab,
    this.name,
    this.section,
    this.fromBroadcasts,
    this._partial,
    this.editions,
  ) : speed = tab.speed,
      group = tab.group;

  /// "Rapid" or "Blitz", or the age groups "50+" and "65+", where an event
  /// decides both.
  final String? speed;

  /// "Open" or "Women", where an event decides both.
  final String? group;

  /// The series: "World Rapid Championship".
  final String name;

  /// The section these winners come from when the event has more: "Masters".
  final String? section;

  /// Whether the winners come from our own final standings.
  final bool fromBroadcasts;
  final bool _partial;

  /// Whether editions may be missing between the ones shown.
  bool get hasGaps => fromBroadcasts || _partial;

  /// Newest first.
  final List<PastEdition> editions;

  int get since => editions.last.year;

  /// Whether each edition was a match between two players.
  bool get isMatch => editions.first.score != null;

  /// The city nearly every edition is played in; only the others are worth
  /// naming. Null for an event that moves.
  late final String? homeCity = () {
    final counts = <String, int>{};
    for (final edition in editions) {
      if (edition.city case final city?) {
        counts[city] = (counts[city] ?? 0) + 1;
      }
    }
    for (final MapEntry(key: city, value: count) in counts.entries) {
      if (count * 10 >= editions.length * 6) return city;
    }
    return null;
  }();

  late final bool hasRunnersUp = editions.any((e) => e.runnerUp != null);

  /// Who won most often, when that is one or two names with several titles.
  late final ({List<String> names, int titles})? record = () {
    final counts = <String, int>{};
    for (final edition in editions) {
      for (final winner in edition.winners) {
        if (winner.titles == null) return null;
        counts[winner.name] = (counts[winner.name] ?? 0) + 1;
      }
    }
    if (counts.isEmpty) return null;
    final most = counts.values.reduce((a, b) => a > b ? a : b);
    final names = [
      for (final entry in counts.entries)
        if (entry.value == most) entry.key,
    ];
    return most < 2 || names.length > 2 ? null : (names: names, titles: most);
  }();
}

class PastEdition {
  const PastEdition._({
    required this.year,
    required this.winners,
    this.label,
    this.city,
    this.runnerUp,
    this.score,
    this.note,
  });

  final int year;

  /// The season of a league ("2025/26"), or the day of a weekly event.
  final String? label;

  /// Several for a shared first place, none when no title was given.
  final List<PastWinner> winners;
  final String? city;
  final String? runnerUp;
  final String? score;
  final String? note;
}

class PastWinner {
  PastWinner._(
    this.name,
    this.federation,
    this.titles,
    Map<String, dynamic>? player,
  ) : isTeam = player == null,
      profileName = player?['profile'] as String?,
      title = player?['title'] as String?,
      fideId = player?['fide'] as int?,
      memorialIdentity = player?['memorial'] as String?,
      memorialRoute = player?['route'] as String?,
      _photo = player?['photo'] as String?;

  final String name;

  /// The federation at the time.
  final String? federation;

  /// Which title this was: 1 for the first, null where titles are not counted.
  final int? titles;
  final bool isTeam;

  /// The name the player's own page goes by; null when there is no page.
  final String? profileName;
  final String? title;
  final int? fideId;
  final String? memorialIdentity;
  final String? memorialRoute;
  final String? _photo;

  bool get hasFidePhoto => _photo == 'fide';
  bool get hasMemorialPhoto => _photo == 'memorial';
}

class _EventRule {
  _EventRule(Map<String, dynamic> json)
    : id = json['id'] as String,
      file = json['file'] as String,
      _exact = {...?(json['names'] as List?)?.cast<String>()},
      group = json['group'] as String?,
      _need = json['need'] as String?,
      _names = [
        for (final pattern in json['match'] as List? ?? const [])
          RegExp('^(?:$pattern)\$'),
      ],
      tabs = [
        for (final tab in json['tabs'] as List)
          (
            series: (tab as List)[0] as String,
            speed: tab[1] as String?,
            group: tab[2] as String?,
          ),
      ];

  final String id;
  final String file;
  final String? group;
  final String? _need;

  /// Whole names, for the many events without a pattern of their own.
  final Set<String> _exact;
  final List<RegExp> _names;
  final List<_RuleTab> tabs;

  bool matches(String name) =>
      _exact.contains(name) ||
      (_need == null || name.contains(_need)) &&
          _names.any((pattern) => pattern.hasMatch(name));
}

typedef _RuleTab = ({String series, String? speed, String? group});
