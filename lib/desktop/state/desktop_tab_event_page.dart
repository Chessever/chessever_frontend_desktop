import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';

/// Which event a tab was showing, kept with its Back / Forward entry.
///
/// The event panes read their event by tab id, so opening a second event in
/// the same tab replaces the first one's values. Without this, Back restored
/// the first event's title over the second event's page.
class DesktopTabEventPage {
  const DesktopTabEventPage({
    this.location,
    this.preview,
    this.home,
    this.tournament,
  });

  final EventLocation? location;
  final EventPagePreview? preview;
  final HomeEventSource? home;
  final GroupEventCardModel? tournament;

  /// Null for a page that does not show an event.
  static DesktopTabEventPage? capture(Ref ref, String tabId, TabKind kind) =>
      kind != TabKind.eventDetail && kind != TabKind.tournamentDetail
          ? null
          : DesktopTabEventPage(
            location: ref.read(eventLocationByTabProvider)[tabId],
            preview: ref.read(eventPreviewByTabProvider)[tabId],
            home: ref.read(homeEventSourceByTabProvider)[tabId],
            tournament: ref.read(tournamentByTabIdProvider)[tabId],
          );

  void restore(Ref ref, String tabId) {
    void put<T>(StateProvider<Map<String, T>> provider, T? value) => ref
        .read(provider.notifier)
        .update(
          (values) =>
              value == null
                  ? ({...values}..remove(tabId))
                  : {...values, tabId: value},
        );
    put(eventLocationByTabProvider, location);
    put(eventPreviewByTabProvider, preview);
    put(homeEventSourceByTabProvider, home);
    put(tournamentByTabIdProvider, tournament);
  }
}
