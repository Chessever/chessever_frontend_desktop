import 'dart:async';

import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever/screens/tour_detail/provider/event_sections_watch.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Finds sections added to the selected event while its page is on screen.
/// Nothing runs behind another tab, in a hidden window or for a past event.
class KeepEventSectionsCurrent extends HookConsumerWidget {
  const KeepEventSectionsCurrent({super.key, required this.onScreen});

  final bool onScreen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eventId = ref.watch(
      selectedBroadcastModelProvider.select((event) => event?.id),
    );
    final loaded = ref.watch(
      tourDetailScreenProvider.select((detail) => detail.hasValue),
    );
    final active =
        onScreen &&
        loaded &&
        TickerMode.valuesOf(context).enabled &&
        ref.watch(liveGameStreamingLifecycleProvider);
    final watch = useRef<EventSectionsWatch?>(null);
    useEffect(() {
      if (!active) return null;
      final event = ref.read(tourDetailScreenProvider.notifier);
      final sections = EventSectionsWatch(
        look: (minAge) => unawaited(event.refreshTourDetails(minAge: minAge)),
        waitFor: event.sectionsWait,
        mayChangeNow: () => event.sectionsMayChangeNow,
      );
      watch.value = sections..start();
      return () {
        sections.stop();
        watch.value = null;
      };
    }, [active, eventId]);
    ref.listen(liveTourIdProvider, (previous, next) {
      final before = previous?.valueOrNull;
      final now = next.valueOrNull;
      if (watch.value == null || before == null || now == null) return;
      final known = {
        ...before,
        for (final model
            in ref.read(tourDetailScreenProvider).valueOrNull?.tours ??
                const [])
          model.tour.id,
      };
      if (now.any((id) => !known.contains(id))) {
        watch.value?.unknownTourWentLive();
      }
    });
    return const SizedBox.shrink();
  }
}

/// The list of sections that contains [tourId] was opened: look for new ones.
void lookForSectionsOnOpen(WidgetRef ref, String? tourId) {
  final tours = ref.read(tourDetailScreenProvider).valueOrNull?.tours;
  if (tours == null || !tours.any((model) => model.tour.id == tourId)) return;
  unawaited(
    ref
        .read(tourDetailScreenProvider.notifier)
        .refreshTourDetails(minAge: kSectionsAgeOnOpen),
  );
}
