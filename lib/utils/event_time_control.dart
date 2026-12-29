import 'package:chessever/utils/fide_time_control_pool.dart';
import 'package:collection/collection.dart';

/// Broadcast / game time-control categories used by the home Filter popup.
///
/// The chips store `{standard, rapid, blitz}`. The database mixes `standard`
/// with `classical`, and Blitz events are sometimes tagged `bullet`. Matching
/// is by bucket so every surface (home list, search, smart-event fetch) agrees.
enum TimeControlBucket { classical, rapid, blitz }

final RegExp timeControlWord = RegExp(
  r'\b(classical|standard|rapid|blitz|bullet)\b',
  caseSensitive: false,
);

/// The time controls [text] names: two for "Rapid & Blitz".
Set<TimeControlBucket> timeControlsNamedIn(String text) => {
  for (final word in timeControlWord.allMatches(text))
    if (timeControlBucketFor(word.group(1)) case final control?) control,
};

/// A section's time control, from its [clock] ("3 min + 2 sec / move"), else
/// its own [name]. The feed's FIDE category is not asked: it says "standard"
/// for the World Rapid Championship.
TimeControlBucket? sectionTimeControl({required String name, String? clock}) {
  final timed = timeControlBucketFor(fidePoolFromTimeControlText(clock));
  if (timed != null) return timed;
  // The last part that names one, and only one: "Rapid & Blitz" is neither.
  final named =
      name
          .split('|')
          .map(timeControlsNamedIn)
          .where((controls) => controls.isNotEmpty)
          .lastOrNull;
  return named?.singleOrNull;
}

/// Maps a stored or UI time-control token onto a filter chip.
TimeControlBucket? timeControlBucketFor(String? raw) {
  final value = raw?.trim().toLowerCase();
  if (value == null || value.isEmpty) return null;
  switch (value) {
    case 'standard':
    case 'classical':
      return TimeControlBucket.classical;
    case 'rapid':
      return TimeControlBucket.rapid;
    case 'blitz':
    case 'bullet':
      return TimeControlBucket.blitz;
    default:
      return null;
  }
}

Set<TimeControlBucket> timeControlBucketsFor(Iterable<String> tokens) {
  return {
    for (final token in tokens)
      if (timeControlBucketFor(token) case final bucket?) bucket,
  };
}

/// Selecting every Time Control chip is the same as selecting none: do not
/// hide unknown or untagged events.
bool selectsEveryTimeControlBucket(Iterable<String> tokens) {
  return timeControlBucketsFor(tokens).containsAll(TimeControlBucket.values);
}

/// Whether [timeControl] satisfies the popup's Time Control chips.
///
/// Unknown / empty values pass when no chip is selected, or when every chip
/// is selected. A partial selection (e.g. Blitz only) still drops them.
bool broadcastMatchesTimeControlFilter(
  String? timeControl,
  Iterable<String> requestedFormats,
) {
  final buckets = timeControlBucketsFor(requestedFormats);
  if (buckets.isEmpty || buckets.containsAll(TimeControlBucket.values)) {
    return true;
  }
  final actual = timeControlBucketFor(timeControl);
  if (actual == null) return false;
  return buckets.contains(actual);
}

/// Both casings PostgREST equality needs for `group_broadcasts.time_control`.
///
/// Empty when [requestedFormats] selects every bucket (or none) — callers
/// should then skip event-level time-control scoping.
List<String> postgrestTimeControlValues(Iterable<String> requestedFormats) {
  if (selectsEveryTimeControlBucket(requestedFormats)) return const [];
  final values = <String>{};
  void addBothCases(String token) {
    values.add(token);
    if (token.isEmpty) return;
    values.add('${token[0].toUpperCase()}${token.substring(1)}');
  }

  for (final bucket in timeControlBucketsFor(requestedFormats)) {
    switch (bucket) {
      case TimeControlBucket.classical:
        addBothCases('standard');
        addBothCases('classical');
      case TimeControlBucket.rapid:
        addBothCases('rapid');
      case TimeControlBucket.blitz:
        addBothCases('blitz');
        addBothCases('bullet');
    }
  }
  return values.toList(growable: false);
}
