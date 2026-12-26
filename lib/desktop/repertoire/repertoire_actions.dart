import 'dart:async';

import 'package:flutter/foundation.dart' show ValueNotifier, kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/widgets/search/opening_search_suggestion.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/repertoire/repertoire_notation.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_add_dialogs.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_notation_dialog.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_opening_picker.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/widgets/paywall/premium_paywall_sheet.dart';

/// Where every Repertoire card's game comes from. The access policy asks for
/// Premium on it however the game is opened: a tap, the card's menu, a drag
/// or a new window (Trello #1529, #1564).
const DesktopAccessContext kRepertoireAccessContext = DesktopAccessContext(
  feature: DesktopFeature.repertoire,
  action: DesktopAction.openContent,
  origin: DesktopDiscoveryOrigin.broadcast,
);

/// How many games a reader without Premium sees in one feed (the phone's
/// `kRepertoireFreePreviewGames`).
const int kRepertoireFreePreviewGames = 20;

/// How many games of each group, in order, a preview shows.
List<int> repertoirePreviewCounts(Iterable<int> counts) {
  var room = kRepertoireFreePreviewGames;
  return [
    for (final count in counts)
      () {
        final shown = count < room ? count : room;
        room -= shown;
        return shown;
      }(),
  ];
}

/// Whether the reader may open Repertoire games and read past the preview:
/// Premium, or on the web an active watch-an-ad pass. Read access only; every save and
/// the allowance counter use billing state.
final repertoireOpeningAccessProvider = Provider<bool>((ref) {
  if (kIsWeb) return ref.watch(webToolAccessProvider) == DesktopAccess.allowed;
  return ref.watch(subscriptionProvider.select((s) => s.isSubscribed));
});

/// The whole repertoire's games. Every Repertoire game is Premium, an
/// opening's and a saved position's alike (Trello #1529, the phone's
/// 40.7.1): a repertoire of positions alone is no longer free.
bool repertoireUnionGamesOpen({required bool subscribed}) => subscribed;

/// One entry's games, an opening's or a position's: Premium, as the whole
/// repertoire's ([repertoireUnionGamesOpen]).
bool repertoireEntryGamesOpen({required bool subscribed}) => subscribed;

/// What Repertoire asks Premium for.
enum RepertoirePremiumAsk {
  /// Repertoire games, an opening's or a position's (the phone's
  /// `my_repertoire_games`).
  games(DesktopAccessReason.premiumRepertoireGames),

  /// Room past [freeRepertoireEntries] (the phone's `my_repertoire_entries`).
  entries(DesktopAccessReason.premiumRepertoireEntries);

  const RepertoirePremiumAsk(this.reason);

  final DesktopAccessReason reason;
}

/// Shows the paywall for [ask]. Resolves to whether Premium is now on.
typedef RepertoirePremiumPrompt =
    Future<bool> Function(BuildContext context, RepertoirePremiumAsk ask);

/// The prompt Repertoire asks with, a provider so tests can stand in for it.
final repertoirePremiumPromptProvider = Provider<RepertoirePremiumPrompt>(
  (ref) =>
      (context, ask) => showPremiumPaywallSheet(
        context: context,
        desktopDecision: DesktopAccessDecision(
          DesktopAccess.premiumRequired,
          ask.reason,
        ),
      ),
);

/// The Repertoire scope of whoever is signed in: their account id, or null
/// signed out (the phone's scopes).
String? repertoireScope(WidgetRef ref) => ref.read(currentUserProvider)?.id;

bool _subscribed(WidgetRef ref) => ref.read(subscriptionProvider).isSubscribed;

/// The app's own container. A board tab has one of its own, which goes with
/// the tab, while a toast's Undo and the account's lists live on.
ProviderContainer _appContainer(BuildContext context) =>
    ProviderScope.containerOf(
      Navigator.of(context, rootNavigator: true).context,
      listen: false,
    );

/// Whether a free reader's openings and positions fill every free slot.
bool repertoireIsFull(WidgetRef ref, String? scope) =>
    !_subscribed(ref) &&
    repertoireFull(
      openings: ref.read(myRepertoireProvider(scope)).openings.length,
      positions: ref.read(repertoirePositionsProvider(scope)).length,
    );

/// Opens the opening picker as an editing session over the reader's saved
/// openings: ticks add, unticking a saved opening removes it, and each
/// press of the picker's save button applies the whole batch in one write
/// ([MyRepertoireNotifier.applyEdits]) while the picker stays open for more.
/// Only Done, Cancel, Esc or Back close it. Resolves to the last added
/// opening's id, or null.
Future<String?> addRepertoireOpening(
  BuildContext context,
  WidgetRef ref, {
  ValueChanged<String>? onSeeGames,
}) async {
  final scope = repertoireScope(ref);
  if (repertoireIsFull(ref, scope) &&
      ref.read(myRepertoireProvider(scope)).openings.isEmpty) {
    await ref.read(repertoirePremiumPromptProvider)(
      context,
      RepertoirePremiumAsk.entries,
    );
    return null;
  }
  final before = {
    for (final opening in ref.read(myRepertoireProvider(scope)).openings)
      opening.id,
  };
  final container = _appContainer(context);
  RepertoireRoom now() {
    final openings = container.read(myRepertoireProvider(scope)).openings;
    final positions = container.read(repertoirePositionsProvider(scope));
    return (
      saved: [for (final opening in openings) opening.selection],
      room:
          container.read(subscriptionProvider).isSubscribed
              ? null
              : repertoireRoom(
                openings: openings.length,
                positions: positions.length,
              ),
    );
  }

  // The picker follows the account while it is open: an entry saved on
  // another device reads as saved here and takes its free slot at once.
  final live = ValueNotifier(now());
  final following = [
    for (final provider in <ProviderListenable<Object?>>[
      myRepertoireProvider(scope),
      repertoirePositionsProvider(scope),
      subscriptionProvider,
    ])
      container.listen(provider, (_, _) => live.value = now()),
  ];

  // A removal that empties the repertoire takes the star with it; the next
  // add in the same session gives it back, as Undo does on the page.
  var takenStar = RepertoireStarChoice.off;
  Future<OpeningBatchResult?> save(
    List<OpeningSearchSelection> add,
    List<OpeningSearchSelection> remove, {
    bool undo = false,
  }) async {
    if (!context.mounted || repertoireScope(ref) != scope) return null;
    final provider = myRepertoireProvider(scope);
    final starBefore = ref.read(provider).star;
    final edit = await ref
        .read(provider.notifier)
        .applyEdits(
          add: add,
          removeIds: {
            for (final selection in remove) RepertoireOpening(selection).id,
          },
          premium: _subscribed(ref),
          // A batch is saved whole or not at all; an Undo brings back what
          // fits.
          whole: !undo,
          undoesAdds: undo,
        );
    if (!context.mounted || repertoireScope(ref) != scope) return null;
    if (edit.limited.isNotEmpty && !undo) {
      // More than the free plan has room for: nothing was saved, the ticks
      // stay. With Premium now on, the same batch goes through.
      await ref.read(repertoirePremiumPromptProvider)(
        context,
        RepertoirePremiumAsk.entries,
      );
      if (!context.mounted || !_subscribed(ref)) return null;
      return save(add, remove);
    }
    final starNow = ref.read(provider).star;
    if (starNow == RepertoireStarChoice.off &&
        starBefore != RepertoireStarChoice.off) {
      takenStar = starBefore;
    } else if (edit.added.isNotEmpty &&
        takenStar != RepertoireStarChoice.off &&
        starNow == RepertoireStarChoice.off) {
      await ref.read(provider.notifier).setStar(takenStar);
      takenStar = RepertoireStarChoice.off;
    }
    if (edit.added.isNotEmpty) {
      WebEvent.repertoireSave.track(WebPlacement.library);
    }
    if (edit.limited.isNotEmpty && context.mounted) {
      await ref.read(repertoirePremiumPromptProvider)(
        context,
        RepertoirePremiumAsk.entries,
      );
    }
    if (!context.mounted || repertoireScope(ref) != scope) return null;
    return (
      added: [for (final opening in edit.added) opening.selection],
      removed: [for (final opening in edit.removed) opening.selection],
      now: now(),
      failed: edit.failed ? [...add, ...remove] : edit.unavailable,
      limited: edit.limited,
    );
  }

  try {
    await showRepertoireOpeningPicker(context, live: live, onSave: save);
  } finally {
    for (final subscription in following) {
      subscription.close();
    }
  }
  if (!context.mounted || repertoireScope(ref) != scope) return null;
  // Back on the page: one summary of what the session added (net of
  // anything removed again), with the way to its games when the page
  // offers one.
  final added = [
    for (final opening in ref.read(myRepertoireProvider(scope)).openings)
      if (!before.contains(opening.id)) opening.id,
  ];
  if (added.isEmpty) return null;
  if (onSeeGames != null) {
    showDesktopToast(
      context,
      added.length == 1 ? 'Opening added' : '${added.length} openings added',
      actionLabel: 'See games',
      onAction: () => onSeeGames(added.last),
    );
  }
  return added.last;
}

/// The saved position a board stands on, or null when it is not saved.
RepertoirePosition? savedRepertoirePosition(WidgetRef ref, String fen) {
  final key = repertoireKeyOfFen(fen);
  return ref
      .read(repertoirePositionsProvider(repertoireScope(ref)))
      .where((position) => position.id == key)
      .firstOrNull;
}

/// Saves a position: [fen] and [moves] from a board, or played and typed in
/// the dialog when null. With [name] false a board's position is saved at
/// once under its opening's name, so the reader stays on the board and adds
/// the next one. The dialog goes on with [notation], which the page keeps, so
/// closing it loses nothing. Resolves to the saved position's id, or null.
Future<String?> addRepertoirePosition(
  BuildContext context,
  WidgetRef ref, {
  String? fen,
  List<String> moves = const [],
  bool name = true,
  RepertoireNotation? notation,
  ValueChanged<String>? onSeeGames,
}) async {
  final scope = repertoireScope(ref);
  final container = _appContainer(context);
  // A line typed or played in the dialog keeps the dialog open between
  // saves; a position from a board is one save.
  final keepOpen = fen == null;
  if (repertoireIsFull(ref, scope)) {
    await ref.read(repertoirePremiumPromptProvider)(
      context,
      RepertoirePremiumAsk.entries,
    );
    return null;
  }
  if (fen != null && savedRepertoirePosition(ref, fen) != null) {
    showDesktopToast(context, 'That position is already in your repertoire.');
    return null;
  }
  // What this session saved and did not undo, in order.
  final added = <String>[];
  Future<bool> undo(String id) async {
    final removed = await container
        .read(repertoirePositionsProvider(scope).notifier)
        .remove(id, undoesAdd: true);
    if (removed) added.remove(id);
    return removed;
  }

  Future<bool> save(RepertoirePosition position) async {
    if (!context.mounted || repertoireScope(ref) != scope) return false;
    final result = await ref
        .read(repertoirePositionsProvider(scope).notifier)
        .save(position, premium: _subscribed(ref));
    if (!context.mounted || repertoireScope(ref) != scope) return false;
    switch (result) {
      case PositionSave.saved:
        WebEvent.repertoireSave.track(WebPlacement.library);
        if (!keepOpen) {
          showDesktopToast(
            context,
            'Position added to Repertoire',
            // Short: the toast lies over the board's move buttons, which
            // the reader needs for the next position.
            duration: const Duration(seconds: 4),
            actionLabel: 'Undo',
            onAction: () => unawaited(undo(position.id)),
          );
        }
        added.add(position.id);
        return true;
      case PositionSave.duplicate:
        showDesktopToast(
          context,
          'That position is already in your repertoire.',
        );
      case PositionSave.limit:
        await ref.read(repertoirePremiumPromptProvider)(
          context,
          RepertoirePremiumAsk.entries,
        );
      case PositionSave.unavailable:
        showDesktopToast(
          context,
          'Couldn’t save this position. Try again.',
          error: true,
        );
    }
    return false;
  }

  if (fen == null) {
    await showRepertoireNotationDialog(
      context,
      scope: scope,
      notation: notation ?? RepertoireNotation(),
      onSave: save,
      onUndo: undo,
    );
  } else {
    final position =
        name
            ? await showRepertoirePositionDialog(
              context,
              fen: fen,
              moves: moves,
            )
            : boardRepertoirePosition(fen, moves);
    if (position != null) await save(position);
  }
  // Back on the page after a session of saves: one summary, with the way
  // to the last position's games when the page offers one.
  final id = added.lastOrNull;
  if (keepOpen && onSeeGames != null && context.mounted && id != null) {
    showDesktopToast(
      context,
      added.length == 1
          ? 'Position added to Repertoire'
          : '${added.length} positions added to Repertoire',
      actionLabel: 'See games',
      onAction: () => onSeeGames(id),
    );
  }
  return id;
}

/// Removes an opening at once; the toast's Undo saves it again through the
/// path a new one takes (it comes back last), and gives back a star the
/// removal took. The toast works on the account's own providers, so it
/// outlives the pane.
Future<bool> removeRepertoireOpening(
  BuildContext context,
  WidgetRef ref,
  RepertoireOpening opening,
) async {
  final scope = repertoireScope(ref);
  final container = _appContainer(context);
  final provider = myRepertoireProvider(scope);
  final star = container.read(provider).star;
  final removed = await container.read(provider.notifier).remove(opening.id);
  if (!context.mounted) return removed;
  if (!removed) {
    showDesktopToast(context, 'Couldn’t remove this opening.', error: true);
    return false;
  }
  showDesktopToast(
    context,
    'Opening removed',
    actionLabel: 'Undo',
    onAction: () async {
      final result = await container
          .read(provider.notifier)
          .save(
            opening.selection,
            premium: container.read(subscriptionProvider).isSubscribed,
          );
      if (result == RepertoireSave.saved &&
          star != RepertoireStarChoice.off &&
          container.read(provider).star == RepertoireStarChoice.off) {
        await container.read(provider.notifier).setStar(star);
      }
    },
  );
  return true;
}

Future<bool> removeRepertoirePosition(
  BuildContext context,
  WidgetRef ref,
  RepertoirePosition position,
) async {
  final scope = repertoireScope(ref);
  final container = _appContainer(context);
  final provider = repertoirePositionsProvider(scope);
  final star = container.read(myRepertoireProvider(scope)).star;
  final removed = await container.read(provider.notifier).remove(position.id);
  if (!context.mounted) return removed;
  if (!removed) {
    showDesktopToast(context, 'Couldn’t remove this position.', error: true);
    return false;
  }
  showDesktopToast(
    context,
    'Position removed',
    actionLabel: 'Undo',
    onAction: () async {
      final result = await container
          .read(provider.notifier)
          .save(
            position,
            premium: container.read(subscriptionProvider).isSubscribed,
          );
      final repertoire = myRepertoireProvider(scope);
      if (result == PositionSave.saved &&
          star != RepertoireStarChoice.off &&
          container.read(repertoire).star == RepertoireStarChoice.off) {
        await container.read(repertoire.notifier).setStar(star);
      }
    },
  );
  return true;
}

/// Removes several entries at once, each through the notifier a single
/// removal uses (so account sync reports every one), under one toast whose
/// Undo saves them all again in their order and gives back a star the
/// removal took. One entry takes the single path and its own toast.
/// Resolves to the ids that left.
Future<Set<String>> removeRepertoireEntries(
  BuildContext context,
  WidgetRef ref,
  List<RepertoireEntry> entries,
) async {
  if (entries.isEmpty) return const {};
  if (entries.length == 1) {
    final entry = entries.single;
    final opening = entry.opening;
    final position = entry.position;
    final removed =
        opening != null
            ? await removeRepertoireOpening(context, ref, opening)
            : position != null
            ? await removeRepertoirePosition(context, ref, position)
            : false;
    return removed ? {entry.id} : const {};
  }
  final scope = repertoireScope(ref);
  final container = _appContainer(context);
  final openingsProvider = myRepertoireProvider(scope);
  final positionsProvider = repertoirePositionsProvider(scope);
  final star = container.read(openingsProvider).star;
  final openings = <RepertoireOpening>[];
  final positions = <RepertoirePosition>[];
  // One at a time: each notifier refuses a write while its last is open.
  for (final entry in entries) {
    final opening = entry.opening;
    final position = entry.position;
    if (opening != null &&
        await container.read(openingsProvider.notifier).remove(opening.id)) {
      openings.add(opening);
    } else if (position != null &&
        await container.read(positionsProvider.notifier).remove(position.id)) {
      positions.add(position);
    }
  }
  final removed = openings.length + positions.length;
  if (!context.mounted) {
    return {for (final o in openings) o.id, for (final p in positions) p.id};
  }
  final failed = entries.length - removed;
  if (failed > 0) {
    showDesktopToast(
      context,
      failed == 1
          ? 'Couldn’t remove one entry.'
          : 'Couldn’t remove $failed entries.',
      error: true,
    );
  }
  if (removed == 0) return const {};
  showDesktopToast(
    context,
    repertoireRemovedMessage(
      openings: openings.length,
      positions: positions.length,
    ),
    actionLabel: 'Undo',
    onAction: () async {
      var restored = false;
      for (final opening in openings) {
        final result = await container
            .read(openingsProvider.notifier)
            .save(
              opening.selection,
              premium: container.read(subscriptionProvider).isSubscribed,
            );
        restored |= result == RepertoireSave.saved;
      }
      for (final position in positions) {
        final result = await container
            .read(positionsProvider.notifier)
            .save(
              position,
              premium: container.read(subscriptionProvider).isSubscribed,
            );
        restored |= result == PositionSave.saved;
      }
      if (restored &&
          star != RepertoireStarChoice.off &&
          container.read(openingsProvider).star == RepertoireStarChoice.off) {
        await container.read(openingsProvider.notifier).setStar(star);
      }
    },
  );
  return {for (final o in openings) o.id, for (final p in positions) p.id};
}

/// "2 openings removed", "1 opening and 2 positions removed".
String repertoireRemovedMessage({
  required int openings,
  required int positions,
}) {
  String count(int n, String one, String many) => '$n ${n == 1 ? one : many}';
  final parts = [
    if (openings > 0) count(openings, 'opening', 'openings'),
    if (positions > 0) count(positions, 'position', 'positions'),
  ];
  return '${parts.join(' and ')} removed';
}

/// Opens a Premium ask for Repertoire games without waiting on it.
void askRepertoireGamesPremium(BuildContext context, WidgetRef ref) {
  unawaited(
    ref.read(repertoirePremiumPromptProvider)(
      context,
      RepertoirePremiumAsk.games,
    ),
  );
}
