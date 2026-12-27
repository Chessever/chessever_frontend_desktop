/// Puts the day a broadcast game was played in its PGN [metadata].
///
/// The feed stamps `Date` with the day a round's boards were created, so a
/// round prepared a week ahead reads a week early. The round's own start is
/// the day it was played, and it replaces the stamp only when the last move
/// agrees: the stamp is earlier, and the game was not played off schedule.
void correctBroadcastPgnDate(
  Map<String, dynamic> metadata, {
  required DateTime? roundStartsAt,
  required DateTime? lastMoveTime,
}) {
  final stamped = metadata['Date']?.toString().trim();
  final match = _pgnDay.firstMatch(stamped ?? '');
  if (match == null || roundStartsAt == null) return;
  final start = roundStartsAt.toUtc();
  if (lastMoveTime != null) {
    final played = lastMoveTime.toUtc().difference(start);
    if (played.isNegative || played > const Duration(hours: 12)) return;
  }
  final day = DateTime.utc(start.year, start.month, start.day);
  final stampedDay = DateTime.utc(
    int.parse(match.group(1)!),
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
  );
  final early = day.difference(stampedDay).inDays;
  // A classic replayed as a broadcast keeps its own year.
  if (early < 1 || early > 365) return;
  // Just after midnight UTC it is still the evening before in the Americas.
  if (early == 1 && start.hour < 6) return;
  final date =
      '${day.year}.${'${day.month}'.padLeft(2, '0')}'
      '.${'${day.day}'.padLeft(2, '0')}';
  metadata['Date'] = date;
  if (metadata['UTCDate']?.toString().trim() == stamped) {
    metadata['UTCDate'] = date;
  }
}

final _pgnDay = RegExp(r'^(\d{4})\.(\d{2})\.(\d{2})$');
