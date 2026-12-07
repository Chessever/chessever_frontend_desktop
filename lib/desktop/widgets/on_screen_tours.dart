import 'package:chessever/screens/tour_detail/games_tour/providers/on_screen_tours.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Lists [tourIds] in the [OnScreenTourRegistry] while [onScreen] holds, for
/// as long as the calling widget is mounted. A tour's catalog and roster
/// refresh only while some surface lists it.
void useOnScreenTours(
  WidgetRef ref, {
  required String consumerId,
  required Iterable<String> tourIds,
  required bool onScreen,
}) {
  final registry = ref.read(onScreenTourRegistryProvider);
  // One registration per widget, even when two widgets share a consumer id.
  final token = useMemoized(Object.new);
  final id = '$consumerId#${identityHashCode(token)}';
  final ids =
      onScreen
          ? ({
              for (final tourId in tourIds)
                if (tourId.trim().isNotEmpty) tourId.trim(),
            }.toList()
            ..sort())
          : const <String>[];
  final idsKey = ids.join('\u0000');

  useEffect(() {
    if (registry == null) return null;
    return () => registry.hide(id);
  }, [registry, id]);
  useEffect(() {
    registry?.show(id, ids);
    return null;
  }, [registry, id, idsKey]);
}

/// Lists the tours of the event this subtree shows while it is on screen:
/// while the shell's [TickerMode] is on (hidden tabs turn it off) and
/// [onScreen] holds.
///
/// The selected event's tours are listed when [includeSelectedEvent] is set,
/// alongside [tourIds]. Listing a tour costs nothing until something keeps
/// its catalog alive.
class OnScreenTours extends HookConsumerWidget {
  const OnScreenTours({
    super.key,
    required this.consumerId,
    this.tourIds = const <String>[],
    this.includeSelectedEvent = false,
    this.onScreen = true,
    required this.child,
  });

  final String consumerId;
  final Iterable<String> tourIds;
  final bool includeSelectedEvent;
  final bool onScreen;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = onScreen && TickerMode.valuesOf(context).enabled;
    final eventTourIds =
        includeSelectedEvent && visible
            ? ref.watch(
              tourDetailScreenProvider.select(
                (state) =>
                    state.valueOrNull?.tours
                        .map((tour) => tour.tour.id)
                        .join('\u0000') ??
                    '',
              ),
            )
            : '';
    useOnScreenTours(
      ref,
      consumerId: consumerId,
      tourIds: [
        ...tourIds,
        if (eventTourIds.isNotEmpty) ...eventTourIds.split('\u0000'),
      ],
      onScreen: visible,
    );
    // The same child instance: a show or hide rebuilds nothing below.
    return child;
  }
}
