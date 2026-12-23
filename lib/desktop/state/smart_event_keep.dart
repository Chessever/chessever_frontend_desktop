import 'package:chessever/utils/unfinished_work.dart';
import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/state/smart_event_space_pins.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// The two things a reader can do with a smart event, the phone's two, in the
// phone's two places:
//
// - keep it in My Space: a pin (`smartEventSpacePinsProvider`);
// - star it: its favourites row (`favoriteEventsProvider`), which on the
//   phone is also its push subscription.
//
// They are independent. Home's Smart Events row lists both.

/// The key the phone's dispatcher reads on a starred row: `false` is "Just
/// star", no pushes. This app cannot ask the phone's "Get notifications?",
/// and the phone treats an unanswered ask as Just star, so a star made here
/// says so. A row that already carries an answer keeps it.
const String kSmartEventStarAlertsKey = 'starAlertsOptIn';

/// One smart event the reader keeps: pinned in My Space, starred, or both.
@immutable
class KeptSmartEvent {
  const KeptSmartEvent({
    required this.request,
    required this.pinned,
    required this.star,
  });

  final SmartEventRequest request;

  /// In My Space.
  final bool pinned;

  /// The favourites row, when starred.
  final FavoriteEvent? star;

  bool get starred => star != null;
  String get criteriaKey => request.criteriaKey;
}

/// Merges My Space pins and starred rows into one list, one entry per set of
/// criteria: pins first in My Space's order, then stars with no pin, newest
/// first as the favourites list has them. A starred entry shows the star's
/// request, which carries the last event snapshot for its first paint.
List<KeptSmartEvent> mergeKeptSmartEvents({
  required List<SmartEventSpacePin> pins,
  required List<FavoriteEvent> favorites,
}) {
  final stars = <String, FavoriteEvent>{};
  final starRequests = <String, SmartEventRequest>{};
  final starOrder = <String>[];
  for (final favorite in favorites) {
    if (!isSmartFavoriteEvent(favorite)) continue;
    final request = SmartEventRequest.fromFavoriteEvent(favorite);
    final key = request.criteriaKey;
    // Legacy v1 and v2 rows of the same criteria draw once.
    if (stars.containsKey(key)) continue;
    stars[key] = favorite;
    starRequests[key] = request;
    starOrder.add(key);
  }

  final kept = <KeptSmartEvent>[];
  final seen = <String>{};
  for (final pin in pins) {
    if (!seen.add(pin.targetId)) continue;
    kept.add(
      KeptSmartEvent(
        request: starRequests[pin.targetId] ?? pin.request,
        pinned: true,
        star: stars[pin.targetId],
      ),
    );
  }
  for (final key in starOrder) {
    if (!seen.add(key)) continue;
    kept.add(
      KeptSmartEvent(
        request: starRequests[key]!,
        pinned: false,
        star: stars[key],
      ),
    );
  }
  return kept;
}

/// The smart events the reader keeps. Empty for a web visitor.
final keptSmartEventsProvider = Provider<List<KeptSmartEvent>>((ref) {
  if (ref.watch(webVisitorProvider)) return const [];
  return mergeKeptSmartEvents(
    pins: ref.watch(smartEventSpacePinsProvider).valueOrNull ?? const [],
    favorites: ref.watch(favoriteEventsProvider).valueOrNull ?? const [],
  );
});

/// The kept entry for [criteriaKey], or null when it is neither pinned nor
/// starred.
final keptSmartEventProvider = Provider.family<KeptSmartEvent?, String>((
  ref,
  criteriaKey,
) {
  for (final kept in ref.watch(keptSmartEventsProvider)) {
    if (kept.criteriaKey == criteriaKey) return kept;
  }
  return null;
});

/// True while a star or My Space write is on the wire: a second tap waits.
final smartEventKeepBusyProvider = StateProvider<bool>((ref) => false);

Future<T?> _guarded<T>(
  ProviderContainer container,
  Future<T> Function() write,
) async {
  final busy = container.read(smartEventKeepBusyProvider.notifier);
  if (busy.state) return null;
  busy.state = true;
  try {
    // Counted from here: the lists may still load before anything is written.
    return await UnfinishedWork.track(write);
  } finally {
    busy.state = false;
  }
}

/// Every favourites row of [request]'s criteria, legacy ids included.
List<FavoriteEvent> _starRows(
  ProviderContainer container,
  SmartEventRequest request,
) {
  final key = request.criteriaKey;
  return [
    for (final row
        in container.read(favoriteEventsProvider).valueOrNull ??
            const <FavoriteEvent>[])
      if (isSmartFavoriteEvent(row) &&
          SmartEventRequest.fromFavoriteEvent(row).criteriaKey == key)
        row,
  ];
}

/// Stars or unstars [request]: the one path behind every smart event star
/// in this app.
///
/// A new star also keeps the smart event in My Space, as a star on the
/// phone's Search does, so it is on the reader's phone. An unstar never
/// takes it out of My Space.
Future<void> toggleSmartEventStar({
  required BuildContext context,
  required SmartEventRequest request,
}) async {
  final allowed = await requestVisitorGate(
    context,
    VisitorGateAction.favoriteEvent,
  );
  if (!allowed || !context.mounted) return;
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    await _guarded(container, () async {
      // Loading is not evidence that the event is unstarred.
      await container.read(favoriteEventsProvider.future);
      final notifier = container.read(favoriteEventsProvider.notifier);
      final rows = _starRows(container, request);
      if (rows.isNotEmpty) {
        for (final row in rows) {
          await notifier.removeFavorite(row.eventId);
        }
        return;
      }
      await notifier.addFavorite(
        eventId: request.favoriteEventId,
        eventName: request.displayName,
        maxAvgElo: request.minElo > 0 ? request.minElo : null,
        extraMetadata: {
          ...request.toFavoriteMetadata(),
          kSmartEventStarAlertsKey: false,
        },
      );
      try {
        await container.read(smartEventSpacePinsProvider.notifier).add(request);
      } catch (error) {
        // The star stands; My Space can be retried from the card's menu.
        debugPrint('[SmartEventKeep] star kept, My Space pin failed: $error');
      }
    });
  } catch (error) {
    debugPrint('[SmartEventKeep] star toggle failed: $error');
    if (context.mounted) {
      showDesktopToast(
        context,
        "Couldn't change this smart event's star. Try again.",
        error: true,
      );
    }
  }
}

/// Adds [request] to My Space, or takes it out. The star is never touched:
/// a starred smart event taken out of My Space stays in the Smart Events row
/// until it is unstarred, as it stays in the phone's Starred Smart Events.
Future<void> toggleSmartEventSpacePin({
  required BuildContext context,
  required SmartEventRequest request,
}) async {
  final allowed = await requestVisitorGate(
    context,
    VisitorGateAction.favoriteEvent,
  );
  if (!allowed || !context.mounted) return;
  final container = ProviderScope.containerOf(context, listen: false);
  final key = request.criteriaKey;
  try {
    final removed = await _guarded(container, () async {
      final pins = container.read(smartEventSpacePinsProvider.notifier);
      await container.read(smartEventSpacePinsProvider.future);
      if (container.read(smartEventSpacePinnedProvider(key))) {
        await pins.remove(key);
        return true;
      }
      await pins.add(request);
      return false;
    });
    if (removed == null || !context.mounted) return;
    if (!removed) {
      showDesktopToast(context, 'Added to My Space');
    } else if (_starRows(container, request).isNotEmpty) {
      showDesktopToast(
        context,
        'Removed from My Space. It stays here while starred.',
      );
    } else {
      showDesktopToast(context, 'Removed from My Space');
    }
  } catch (error) {
    debugPrint('[SmartEventKeep] My Space toggle failed: $error');
    if (context.mounted) {
      showDesktopToast(
        context,
        "Couldn't update My Space. Try again.",
        error: true,
      );
    }
  }
}

/// Moves a kept smart event from the criteria keyed [previousKey] onto
/// [updated]: its star row and its My Space pin, whichever it has. Nothing
/// is deleted before the new state is written. Throws when a write fails.
Future<void> persistKeptSmartEventCriteria({
  required ProviderContainer container,
  required String previousKey,
  required SmartEventRequest updated,
}) async {
  final star = container.read(smartEventSavedFavoriteProvider(previousKey));
  if (star != null) {
    await persistSmartEventCriteriaChange(
      notifier: container.read(favoriteEventsProvider.notifier),
      savedFavorite: star,
      updated: updated,
    );
  }
  await container
      .read(smartEventSpacePinsProvider.notifier)
      .rekey(previousKey: previousKey, updated: updated);
}
