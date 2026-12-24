import 'package:chessever/utils/event_dates.dart';
import 'package:intl/intl.dart';

class TimeUtils {
  static DateTime? toLocal(DateTime? dateTime) {
    return dateTime?.toLocal();
  }

  static String formatDateRange(DateTime? start, DateTime? end) =>
      eventDatesLabel(start, end);

  static String timeUntilStart(DateTime? startDateTime) {
    final localStart = toLocal(startDateTime);
    if (localStart == null) return "";

    final now = DateTime.now();
    if (localStart.isBefore(now)) return "Started";

    final diff = localStart.difference(now);
    final days = diff.inDays;

    if (days < 30) {
      if (days == 0) {
        final hours = diff.inHours;
        if (hours == 0) {
          final minutes = diff.inMinutes;
          return "In $minutes minute${minutes == 1 ? '' : 's'}";
        }
        return "In $hours hour${hours == 1 ? '' : 's'}";
      } else if (days == 1) {
        return "In 1 day";
      } else {
        return "In $days days";
      }
    } else if (days < 365) {
      final months = (days / 30).round();
      return "In $months month${months == 1 ? '' : 's'}";
    } else {
      final years = (days / 365).round();
      return "In $years year${years == 1 ? '' : 's'}";
    }
  }

  static String formatSingleDate(DateTime? date) {
    final localDate = toLocal(date);
    if (localDate == null) return 'TBD';
    return DateFormat('d MMMM, h:mm a').format(localDate);
  }

  /// Format for round dropdown: "29 Dec 2025 17:00"
  /// Displays in phone's local timezone
  static String formatRoundDateTime(DateTime? date) {
    if (date == null) return '';
    final localDate = date.toLocal();
    return DateFormat('d MMM yyyy HH:mm').format(localDate);
  }
}
