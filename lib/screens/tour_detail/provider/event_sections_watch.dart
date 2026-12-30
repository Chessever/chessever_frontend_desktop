import 'dart:async';
import 'dart:math';

import 'package:chessever/repository/supabase/tour/tour.dart';

/// How long after the last look the Section list being opened looks again.
const Duration kSectionsAgeOnOpen = Duration(seconds: 30);

/// The same for everything that happens without a click.
const Duration kSectionsAgeByItself = Duration(seconds: 60);

/// Whether an event is finished, so that it gets no new sections: nothing is
/// live and its last known round began more than a day ago. Within that day a
/// knockout can still follow a Swiss whose every round is over.
bool eventSectionsAreFinal({
  required Iterable<Tour> tours,
  required Iterable<String> liveTourIds,
  required DateTime? eventEnd,
  required DateTime now,
}) {
  if (tours.any((tour) => liveTourIds.contains(tour.id))) return false;
  final limit = now.subtract(const Duration(days: 1));
  return ![
    if (eventEnd != null) eventEnd,
    for (final tour in tours) ...tour.dates,
  ].any((date) => date.isAfter(limit));
}

/// Whether an event is close enough to look at it regularly: not final, and
/// its first round at most a day away.
bool eventSectionsMayChangeNow({
  required Iterable<Tour> tours,
  required Iterable<String> liveTourIds,
  required DateTime? eventStart,
  required DateTime? eventEnd,
  required DateTime now,
}) {
  if (eventSectionsAreFinal(
    tours: tours,
    liveTourIds: liveTourIds,
    eventEnd: eventEnd,
    now: now,
  )) {
    return false;
  }
  if (tours.any((tour) => liveTourIds.contains(tour.id))) return true;
  final soon = now.add(const Duration(days: 1));
  return [
    if (eventStart != null) eventStart,
    for (final tour in tours) ...tour.dates,
  ].any((date) => date.isBefore(soon));
}

/// Decides when an event page on screen looks for new sections. It exists
/// only while the page can be seen, and opens no live channel of its own.
class EventSectionsWatch {
  EventSectionsWatch({
    required this.look,
    required this.waitFor,
    required this.mayChangeNow,
    Random? random,
  }) : _random = random ?? Random();

  /// Looks, unless the last look is younger than the given age.
  final void Function(Duration minAge) look;

  /// How long until a look with the given age may run.
  final Duration Function(Duration minAge) waitFor;
  final bool Function() mayChangeNow;
  final Random _random;

  Timer? _regular;
  Timer? _afterLive;

  /// The page came on screen, or back to it.
  void start() {
    look(kSectionsAgeByItself);
    _arm();
  }

  /// A section this page does not know went live somewhere. Every open page
  /// hears of it in the same second, so each waits a little on its own.
  void unknownTourWentLive() {
    if (_afterLive?.isActive ?? false) return;
    _afterLive = Timer(
      waitFor(kSectionsAgeByItself) + _between(2000, 8000),
      () {
        look(kSectionsAgeByItself);
        _arm();
      },
    );
  }

  void stop() {
    _regular?.cancel();
    _afterLive?.cancel();
  }

  void _arm() {
    _regular?.cancel();
    if (!mayChangeNow()) return;
    _regular = Timer(_between(150000, 210000), () {
      if (mayChangeNow()) look(kSectionsAgeByItself);
      _arm();
    });
  }

  Duration _between(int from, int to) =>
      Duration(milliseconds: from + _random.nextInt(to - from));
}
