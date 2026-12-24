import 'package:intl/intl.dart';

/// An event's days, written one way on every card and page: "Dec 20",
/// "Dec 18–20", "Nov 28–Dec 3".
///
/// With [now], days of that year go without the year; otherwise the year is
/// always named. Empty when neither day is known.
///
/// The days are read as they are given and never moved to the reader's time
/// zone. A round at 22:00 UTC would make a one-day event two days long for
/// half the world, and midnight UTC would be the day before in the Americas.
String eventDatesLabel(DateTime? start, DateTime? end, {DateTime? now}) {
  final first = start ?? end;
  final last = end ?? start;
  if (first == null || last == null) return '';
  final thisYear =
      now != null && first.year == now.year && last.year == now.year;
  final day = DateFormat.MMMd('en_US');
  final full = thisYear ? day : DateFormat.yMMMd('en_US');
  if (first.year != last.year) {
    return '${full.format(first)}–${full.format(last)}';
  }
  if (first.month != last.month) {
    return '${day.format(first)}–${full.format(last)}';
  }
  if (first.day == last.day) return full.format(last);
  final to = thisYear ? '${last.day}' : '${last.day}, ${last.year}';
  return '${day.format(first)}–$to';
}
