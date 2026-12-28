import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/utils/string_utils.dart';

/// A URL slug: no space and no capital letter. Archive rows keep the event's
/// display name in `tourSlug`, so the field alone does not tell the two apart.
final RegExp _slugPattern = RegExp(r'^[^\s\p{Lu}]+$', unicode: true);

/// [value] as an event name a reader may see, or null when it is blank.
/// A URL slug comes back in words, never as it is written in the address.
String? readableEventTitle(String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) return null;
  if (!_slugPattern.hasMatch(text)) return text;
  final words =
      StringUtils.slugToTitle(text).replaceAll(RegExp(r'\s+'), ' ').trim();
  return words.isEmpty ? null : words;
}

/// [title] for a narrow place: the event, then its section on a line of its own
/// ("Rapid | Open"), so no line starts with the separator.
String eventTitleInLines(String title) => title.replaceFirst(' | ', '\n');

/// The name of [game]'s section ("… | Rapid | Open"), else of its event. The
/// slug is the last resort, in words. Null when the row names no event.
String? gameEventTitle(GamesTourModel game) =>
    readableEventTitle(game.tourName) ??
    readableEventTitle(game.eventName) ??
    readableEventTitle(game.tourSlug);
