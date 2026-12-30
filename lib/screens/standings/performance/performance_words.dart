import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter/foundation.dart';

/// How the performance card names players, places and events. The phone keeps
/// the same helpers in `lib/screens/favorites/story/favorite_story.dart`;
/// change both together.

/// A player, as a sentence names them.
@immutable
class StoryPlayer {
  StoryPlayer({
    required String name,
    required this.fideId,
    this.title,
    this.federation,
    this.rating = 0,
    this.peakRating,
  }) : name = _withoutTitle(name),
       _parts = _split(_withoutTitle(name), federation);

  final String name;
  final int? fideId;
  final String? title;
  final String? federation;

  /// Today's classical rating; 0 when there is none.
  final int rating;

  /// The highest classical rating, only when the record is complete.
  final int? peakRating;

  final ({String first, String last}) _parts;

  /// "Magnus"; empty for a name said whole ("Wei Yi", "Gukesh D").
  String get first => _parts.first;
  String get last => _parts.last;

  String get fullName => first.isEmpty ? last : '$first $last';

  /// The name inside a sentence: "Beat Caruana", "Beat Wei".
  String get inSentence => storySurname(name);

  static final _titles = RegExp(r'^(GM|IM|FM|CM|NM|WGM|WIM|WFM|WCM)\s+');

  static String _withoutTitle(String name) =>
      name.trim().replaceFirst(_titles, '');

  static ({String first, String last}) _split(String name, String? fed) {
    final comma = name.indexOf(',');
    if (comma > 0) {
      final last = name.substring(0, comma).trim();
      // "Moroni, Luca Jr" is Luca Moroni.
      final first = name
          .substring(comma + 1)
          .trim()
          .replaceFirst(RegExp(r'\s+(Jr|Sr)\.?$', caseSensitive: false), '');
      // A family name leads in these countries: "Wei Yi", "Le Quang Liem".
      final whole = const {'CHN', 'VIE', 'CN', 'VN'}.contains(fed);
      return whole
          ? (first: '', last: '$last $first'.trim())
          : (first: first, last: last);
    }
    final words = name.split(RegExp(r'\s+'));
    // "Gukesh D", "Praggnanandhaa R": an initial is no surname.
    if (words.length < 2 || words.last.replaceAll('.', '').length < 2) {
      return (first: '', last: name);
    }
    return (
      first: words.sublist(0, words.length - 1).join(' '),
      last: words.last,
    );
  }
}

/// "Carlsen, Magnus" → "Carlsen"; "Gukesh D" → "Gukesh".
String storySurname(String name) {
  final comma = name.indexOf(',');
  if (comma > 0) return name.substring(0, comma).trim();
  return name
      .trim()
      .split(RegExp(r'\s+'))
      .lastWhere(
        // Not an initial, and not "Md." or "Jr.".
        (word) => word.length > 1 && !word.endsWith('.'),
        orElse: () => name.trim(),
      );
}

String storyPlace(int n) {
  final teen = n % 100 >= 11 && n % 100 <= 13;
  return '$n${teen ? 'th' : switch (n % 10) {
        1 => 'st',
        2 => 'nd',
        3 => 'rd',
        _ => 'th',
      }}';
}

/// The event as people say it: "FIDE World Rapid & Blitz Championships 2026 |
/// Blitz | Open" → "World Blitz", "Titled Tuesday December 22 2026" → "Titled
/// Tuesday".
String shortEventName(String full) {
  final parts = [
    // "FIDE Candidates 2026: Open" names its section after a colon.
    for (final part in full
        .replaceFirstMapped(
          RegExp(r':\s*(Open|Women|Men|Girls|Boys)$', caseSensitive: false),
          (match) => '| ${match[1]}',
        )
        .split('|'))
      if (part.trim().isNotEmpty) part.trim(),
  ];
  if (parts.isEmpty) return '';
  final sections = parts.skip(1).join(' ').toLowerCase();
  var name = parts.first;
  if (RegExp(
    'world rapid (&|and) blitz',
    caseSensitive: false,
  ).hasMatch(name)) {
    final speed =
        sections.contains('blitz')
            ? 'Blitz'
            : sections.contains('rapid')
            ? 'Rapid'
            : null;
    // The children's championships are named the same but for the age: "FIDE
    // World Rapid and Blitz U7-U17 Chess Championships 2026 | Rapid | G15".
    final age = RegExp(r'\b([og])(\d{1,2})\b').firstMatch(sections);
    if (speed != null && age != null) {
      return 'World U${int.parse(age[2]!)} '
          '${age[1] == 'g' ? 'Girls ' : ''}$speed';
    }
    if (speed != null && !RegExp(r'\bU\d').hasMatch(name)) {
      return "${sections.contains('women') ? 'Women’s ' : ''}World $speed";
    }
  }
  // An English name in brackets beside another language's: "Türkiye Satranç
  // Şampiyonası (Turkish Championship)".
  final inBrackets = RegExp(r'\(([A-Za-z][A-Za-z .&-]{5,})\)').firstMatch(name);
  if (inBrackets != null &&
      RegExp(r'[^\x00-\x7F]').hasMatch(name.substring(0, inBrackets.start))) {
    name = inBrackets.group(1)!;
  }
  const months =
      'January|February|March|April|May|June|July|August|September|October|'
      'November|December';
  name =
      name
          .replaceAll(RegExp(r'\s*\([^)]*\d{4}[^)]*\)'), ' ')
          .replaceAll(RegExp('\\b($months)\\s+\\d{1,2}(,)?\\b'), ' ')
          .replaceAll(RegExp(r'\b(19|20)\d\d(\s*[/–-]\s*\d{2,4})?\b'), ' ')
          .replaceFirst(RegExp(r'^\s*FIDE\s+'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .replaceAllMapped(RegExp(r' ([:,])'), (match) => match[1]!)
          .replaceAll(RegExp(r'^[\s,:–-]+|[\s,:–-]+$'), '')
          .trim();
  return name.isEmpty ? parts.first : name;
}

/// "the World Blitz" but "Titled Tuesday".
String eventInSentence(String event) =>
    RegExp(
          r'^World\b|\b(Championships?|Olympiad|Cup|Open|Classic|Memorial|Prix|'
          r'Candidates|League|Festival|Congress|Tournament|Swiss|Masters)\b',
        ).hasMatch(event)
        ? 'the $event'
        : event;

/// The deciding game of a tied match counts for the match, not as a game of
/// its own.
bool isArmageddonGame(GamesTourModel game) => [
  game.roundSlug,
  game.roundId,
  game.tourSlug,
].any((part) => part?.toLowerCase().contains('armageddon') ?? false);
