import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever/utils/event_liveness.dart';

/// The ids of every event that is live now, for [isEventLive].
///
/// The same set the event cards classify themselves with
/// (`GroupEventCardModel.getCategory`), so a card, its header and the
/// chessever.com directory rows agree. Empty until the first resolve.
final liveEventIdsProvider = Provider.autoDispose<Set<String>>((ref) {
  final ids = ref.watch(liveGroupBroadcastIdsProvider).valueOrNull;
  return ids == null ? const <String>{} : Set<String>.unmodifiable(ids);
});

/// [isEventLive] against [liveEventIdsProvider].
bool watchIsEventLive(
  WidgetRef ref, {
  String? serverState,
  bool isLiveCategory = false,
  Iterable<String> eventIds = const [],
}) {
  if (serverState == 'live' || isLiveCategory) return true;
  if (serverState == 'past') return false;
  final ids = eventIds.where((id) => id.isNotEmpty).toList(growable: false);
  if (ids.isEmpty) return false;
  return isEventLive(
    serverState: serverState,
    eventIds: ids,
    liveEventIds: ref.watch(liveEventIdsProvider),
  );
}
