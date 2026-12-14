/// Published tournament rosters are distinct from the live board standings.
/// Keep the organizer's order, ratings and links, including unlinked names.
class EventPlayers {
  const EventPlayers._({
    required this.heading,
    required this.sections,
    this.note,
    this.count,
    this.hasCountBySection = false,
    this.named,
  });

  final String heading;
  final String? note;
  final int? count;
  final bool hasCountBySection;
  final String? named;
  final List<EventPlayerSection> sections;

  /// An older endpoint returns only entries. A missing or empty structured
  /// response should keep rendering those entries.
  static EventPlayers? parse(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final sections = <EventPlayerSection>[];
    for (final section in _maps(value['sections'])) {
      final players = <EventPlayer>[];
      for (final player in _maps(section['players'])) {
        final name = _text(player['name']);
        if (name == null) continue;
        final href = _text(player['href']);
        players.add((
          name: name,
          title: _text(player['title']),
          federation: _text(player['federation']),
          rating: _positive(player['rating']),
          href: href != null && _profilePath.hasMatch(href) ? href : null,
        ));
      }
      final total = _positive(section['totalPlayers']);
      if (players.isEmpty && total == null) continue;
      sections.add((
        name: _text(section['name']),
        totalPlayers: total,
        averageRating: _positive(section['averageRating']),
        players: players,
      ));
    }
    final count = _positive(value['count']);
    final named = _text(value['named']);
    if (sections.isEmpty && count == null && named == null) return null;
    return EventPlayers._(
      heading: _text(value['heading']) ?? 'Players',
      note: _text(value['note']),
      count: count,
      hasCountBySection: value['hasCountBySection'] == true,
      named: named,
      sections: sections,
    );
  }

  // Never construct a profile from a name or send a malformed link outside
  // the app. The website already resolves aliases and ambiguous identities.
  static final _profilePath = RegExp(r'^/player/[a-z0-9-]+/[1-9][0-9]*$');

  static String? _text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  static int? _positive(Object? value) =>
      value is int && value > 0 ? value : null;

  static Iterable<Map<String, dynamic>> _maps(Object? value) =>
      value is List ? value.whereType<Map<String, dynamic>>() : const [];
}

typedef EventPlayerSection =
    ({
      String? name,
      int? totalPlayers,
      int? averageRating,
      List<EventPlayer> players,
    });

typedef EventPlayer =
    ({
      String name,
      String? title,
      String? federation,
      int? rating,
      String? href,
    });
