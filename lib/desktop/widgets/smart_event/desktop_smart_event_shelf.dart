import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/desktop_smart_games.dart';
import 'package:chessever/desktop/state/smart_event_keep.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/smart_event/desktop_smart_event_card.dart';
import 'package:chessever/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_state.dart';

/// Between two cards of the row: the gap between Home's game cards.
const double kSmartEventShelfGap = 14;

/// The smart-event cards to show on For You, in order: the card the applied
/// For You filter makes (a draft, until the reader keeps it), then the smart
/// events the reader keeps.
///
/// Pure so the merge rule is testable:
/// - Kept criteria draw one card, the kept one with its star and its place:
///   the filter's draft is not drawn beside it.
/// - Dismissal is keyed on `cardDismissKey`, i.e. on criteria, never on the
///   source tab.
/// - Kept rows are de-duplicated by criteria, so legacy v1 and v2 rows of
///   the same criteria render once.
@visibleForTesting
({SmartEventCardData? generated, List<SmartEventRequest> saved})
selectDesktopSmartEventCards({
  required SmartEventCardData? generated,
  required Set<String> dismissedKeys,
  required List<SmartEventRequest> savedRequests,
}) {
  final seenCriteria = <String>{};
  final saved = <SmartEventRequest>[];
  for (final request in savedRequests) {
    if (seenCriteria.add(request.criteriaKey)) saved.add(request);
  }
  var visibleGenerated = visibleSmartEventCardData(generated, dismissedKeys);
  if (visibleGenerated != null &&
      seenCriteria.contains(visibleGenerated.request.criteriaKey)) {
    visibleGenerated = null;
  }
  return (generated: visibleGenerated, saved: saved);
}

/// Home's Smart Events row, above the For You feed: the filter's draft and
/// every smart event the reader keeps (pinned in My Space on any device, or
/// starred), each an event-style card ([DesktopSmartEventCard]).
class DesktopSmartEventShelf extends ConsumerWidget {
  const DesktopSmartEventShelf({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kept = ref.watch(keptSmartEventsProvider);
    final cards = selectDesktopSmartEventCards(
      generated: _generatedCard(ref, ref.watch(forYouAppliedFilterProvider)),
      dismissedKeys: ref.watch(dismissedSmartEventCardKeysProvider),
      savedRequests: [for (final entry in kept) entry.request],
    );
    final generated = cards.generated;
    if (generated == null && kept.isEmpty) return const SizedBox.shrink();

    void open(SmartEventRequest request, {String? savedCriteriaKey}) {
      ref
          .read(desktopSmartEventOpenerProvider)
          .open(request, savedCriteriaKey: savedCriteriaKey);
    }

    final keptByKey = {for (final entry in kept) entry.criteriaKey: entry};
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: DesktopScrollHost(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          // Room for the cards' hover shadow and focus ring.
          clipBehavior: Clip.none,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (generated != null)
                DesktopSmartEventCard(
                  key: ValueKey<String>(
                    'smart-draft:${generated.request.criteriaKey}',
                  ),
                  request: generated.request,
                  draft: true,
                  onOpen: open,
                  onDismiss:
                      () => ref
                          .read(dismissedSmartEventCardKeysProvider.notifier)
                          .update(
                            (keys) => {
                              ...keys,
                              generated.request.cardDismissKey,
                            },
                          ),
                ),
              for (final (index, request) in cards.saved.indexed) ...[
                if (generated != null || index > 0)
                  const SizedBox(width: kSmartEventShelfGap),
                _KeptSmartEventCard(
                  key: ValueKey<String>('smart-kept:${request.criteriaKey}'),
                  entry: keptByKey[request.criteriaKey]!,
                  onOpen:
                      (shown) =>
                          open(shown, savedCriteriaKey: request.criteriaKey),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  SmartEventCardData? _generatedCard(WidgetRef ref, FilterPopupState filter) {
    if (filter.formatsAndStates.isEmpty &&
        !filter.hasEloFilter &&
        filter.eco.isAll) {
      return null;
    }
    final criteria = SmartEventCriteria(
      minElo: filter.minElo ?? kFilterMinElo.round(),
      maxElo: filter.maxElo ?? kFilterMaxElo.round(),
      formatsAndStates: filter.formatsAndStates,
      eco: filter.eco,
    );
    final events =
        ref.watch(smartEventResolvedEventsProvider(criteria)).valueOrNull;
    if (events == null) return null;
    return SmartEventCardData.fromState(
      filter: filter,
      events: events,
      source: SmartEventSource.forYou,
    );
  }
}

class _KeptSmartEventCard extends ConsumerWidget {
  const _KeptSmartEventCard({
    super.key,
    required this.entry,
    required this.onOpen,
  });

  final KeptSmartEvent entry;
  final ValueChanged<SmartEventRequest> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = entry.criteriaKey;
    // A starred row keeps its member snapshot in step with the server (and
    // runs the legacy v1 -> v2 re-key) while its card is on screen. A pin
    // holds no snapshot, so it has nothing to sync.
    final syncFailed =
        entry.starred && ref.watch(savedSmartEventSyncProvider(key)).hasError;
    return DesktopSmartEventCard(
      request: entry.request,
      onOpen: onOpen,
      syncFailed: syncFailed,
      onRetrySync: () => ref.invalidate(savedSmartEventSyncProvider(key)),
    );
  }
}
