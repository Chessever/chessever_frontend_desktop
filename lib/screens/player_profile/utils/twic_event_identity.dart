import 'package:chessever/repository/library/library_game_event.dart';
import 'package:flutter/foundation.dart';

final RegExp _lichessBroadcastSlugPattern = RegExp(
  r'lichess\.org/broadcast/([^/?#]+)/',
  caseSensitive: false,
);

final RegExp _yearPattern = RegExp(r'\b(19|20)\d{2}\b');

/// True when [title] is a round/pairing label rather than an event. The one
/// detector is [looksLikeRoundPairingEvent]; the players' names, when known,
/// also catch labels in any language ("Ronda 5: A - B", Trello #1540).
bool isTwicRoundPairingEventTitle(
  String title, {
  String? whiteName,
  String? blackName,
}) {
  return looksLikeRoundPairingEvent(
    title,
    whiteName: whiteName,
    blackName: blackName,
  );
}

@visibleForTesting
String? twicBroadcastParentSlugFromSite(String? site) {
  final value = site?.trim();
  if (value == null || value.isEmpty) return null;
  final match = _lichessBroadcastSlugPattern.firstMatch(value);
  final slug = match?.group(1)?.trim();
  return (slug == null || slug.isEmpty) ? null : slug;
}

@visibleForTesting
String? twicEventTitleFromBroadcastSite(String? site) {
  final slug = twicBroadcastParentSlugFromSite(site);
  if (slug == null) return null;
  return slug
      .split(RegExp(r'[-_]+'))
      .where((part) => part.trim().isNotEmpty)
      .map(_titleWord)
      .join(' ');
}

String _titleWord(String raw) {
  final word = raw.trim();
  if (word.isEmpty) return word;
  if (RegExp(r'^\d+(st|nd|rd|th)$', caseSensitive: false).hasMatch(word)) {
    return word.toLowerCase();
  }
  if (_yearPattern.hasMatch(word)) return word;
  return word[0].toUpperCase() + word.substring(1).toLowerCase();
}

/// The edition an event title names itself ("... Championships 2026"), or null.
int? twicEventTitleYear(String title) {
  final year = _yearPattern.firstMatch(title)?.group(0);
  return year == null ? null : int.parse(year);
}

/// The event without its edition: two years of one tournament share this key.
/// Compare [twicEventTitleYear] too before treating them as the same event.
String twicCanonicalEventKey(String title) {
  final withoutYear = title.toLowerCase().replaceAll(_yearPattern, ' ');
  final withoutNoise = withoutYear
      .replaceAll(RegExp(r'\bannual\b'), ' ')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
  return withoutNoise;
}

String preferredTwicEventTitle({
  required String event,
  String? site,
  String? whiteName,
  String? blackName,
}) {
  final raw = event.trim();
  if (!isTwicRoundPairingEventTitle(
    raw,
    whiteName: whiteName,
    blackName: blackName,
  )) {
    return raw.isNotEmpty ? raw : 'Gamebase';
  }

  final fromSite = twicEventTitleFromBroadcastSite(site);
  if (fromSite != null && fromSite.trim().isNotEmpty) {
    return fromSite.trim();
  }

  return raw.isNotEmpty ? raw : 'Gamebase';
}
