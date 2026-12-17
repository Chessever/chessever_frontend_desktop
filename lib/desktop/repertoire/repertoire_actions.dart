import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/widgets/search/opening_search_suggestion.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_add_dialogs.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_opening_picker.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/widgets/paywall/premium_paywall_sheet.dart';

/// Read access only. Every save and the allowance counter use billing state.
final repertoireOpeningAccessProvider = Provider<bool>((ref) {
  if (kIsWeb) return ref.watch(webToolAccessProvider) == DesktopAccess.allowed;
  return ref.watch(subscriptionProvider.select((s) => s.isSubscribed));
});

/// The whole repertoire's games are open to a reader with Premium, and to
/// one who saved positions only: a saved position's games are free and
/// opening games are Premium, including an active web pass.
bool repertoireUnionGamesOpen({
  required bool hasOpenings,
  required bool subscribed,
}) => !hasOpenings || subscribed;

/// One entry's games: an opening's are Premium, a position's are free.
bool repertoireEntryGamesOpen({
  required bool isOpening,
  required bool subscribed,
}) => !isOpening || subscribed;

/// What Repertoire asks Premium for.
enum RepertoirePremiumAsk {
  /// Opening games (the phone's `my_repertoire_games`).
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

/// Whether a free reader's openings and positions fill every free slot.
bool repertoireIsFull(WidgetRef ref, String? scope) =>
    !_subscribed(ref) &&
    repertoireFull(
      openings: ref.read(myRepertoireProvider(scope)).openings.length,
      positions: ref.read(repertoirePositionsProvider(scope)).length,
    );

/// Picks openings and saves each one through the path a single save takes,
/// so account sync reports every one. Resolves to the last saved opening's
/// id, or null.
Future<String?> addRepertoireOpening(
  BuildContext context,
  WidgetRef ref, {
  ValueChanged<String>? onSeeGames,
  bool keepOpen = false,
}) async {
  final scope = repertoireScope(ref);
  if (repertoireIsFull(ref, scope)) {
    await ref.read(repertoirePremiumPromptProvider)(
      context,
      RepertoirePremiumAsk.entries,
    );
    return null;
  }
  String? lastId;
  Set<String> savedIds() => {
    for (final opening in ref.read(myRepertoireProvider(scope)).openings)
      opening.id,
  };
  int? room() =>
      _subscribed(ref)
          ? null
          : (freeRepertoireEntries -
                  ref.read(myRepertoireProvider(scope)).openings.length -
                  ref.read(repertoirePositionsProvider(scope)).length)
              .clamp(0, freeRepertoireEntries);

  Future<OpeningBatchResult?> save(
    List<OpeningSearchSelection> selections,
  ) async {
    if (!context.mounted || repertoireScope(ref) != scope) return null;
    final notifier = ref.read(myRepertoireProvider(scope).notifier);
    var saved = 0;
    var failed = 0;
    var limited = false;
    for (final selection in selections) {
      if (!context.mounted || repertoireScope(ref) != scope) return null;
      final result = await notifier.save(selection, premium: _subscribed(ref));
      if (result == RepertoireSave.saved) {
        saved++;
        lastId = RepertoireOpening(selection).id;
      } else if (result == RepertoireSave.unavailable) {
        failed++;
      } else if (result == RepertoireSave.limit) {
        limited = true;
        break;
      }
    }
    if (!context.mounted || repertoireScope(ref) != scope) return null;
    if (saved > 0) {
      WebEvent.repertoireSave.track(WebPlacement.library);
      if (!keepOpen) {
        showDesktopToast(
          context,
          saved == 1 ? 'Opening added' : '$saved openings added',
          actionLabel: onSeeGames == null ? null : 'See games',
          onAction: onSeeGames == null ? null : () => onSeeGames(lastId!),
        );
      }
    } else if (failed == 0 && !limited) {
      showDesktopToast(context, 'That opening is already in your repertoire.');
    }
    if (failed > 0) {
      showDesktopToast(
        context,
        failed == 1
            ? 'Couldn’t save one opening. Try again.'
            : 'Couldn’t save $failed openings. Try again.',
        error: true,
      );
    }
    if (limited) {
      await ref.read(repertoirePremiumPromptProvider)(
        context,
        RepertoirePremiumAsk.entries,
      );
    }
    if (!context.mounted || repertoireScope(ref) != scope) return null;
    return (added: saved, savedIds: savedIds(), room: room());
  }

  final selections = await showRepertoireOpeningPicker(
    context,
    savedIds: savedIds(),
    room: room(),
    onSave: keepOpen ? save : null,
  );
  if (selections.isNotEmpty) await save(selections);
  return lastId;
}

/// Names and saves a position: [fen] and [moves] from a board, or typed in
/// the dialog when null. Resolves to the saved position's id, or null.
Future<String?> addRepertoirePosition(
  BuildContext context,
  WidgetRef ref, {
  String? fen,
  List<String> moves = const [],
  String? suggestedTitle,
  ValueChanged<String>? onSeeGames,
  bool keepOpen = false,
}) async {
  final scope = repertoireScope(ref);
  if (repertoireIsFull(ref, scope)) {
    await ref.read(repertoirePremiumPromptProvider)(
      context,
      RepertoirePremiumAsk.entries,
    );
    return null;
  }
  if (fen != null) {
    final key = repertoireKeyOfFen(fen);
    if (ref
        .read(repertoirePositionsProvider(scope))
        .any((position) => position.id == key)) {
      showDesktopToast(context, 'That position is already in your repertoire.');
      return null;
    }
  }
  String? lastId;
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
            actionLabel: onSeeGames == null ? null : 'See games',
            onAction: onSeeGames == null ? null : () => onSeeGames(position.id),
          );
        }
        lastId = position.id;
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

  final position = await showRepertoirePositionDialog(
    context,
    fen: fen,
    moves: moves,
    suggestedTitle: suggestedTitle,
    onSave: keepOpen && fen == null ? save : null,
  );
  if (position != null) await save(position);
  return lastId;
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
  final container = ProviderScope.containerOf(context, listen: false);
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
  final container = ProviderScope.containerOf(context, listen: false);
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
  final container = ProviderScope.containerOf(context, listen: false);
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

/// Opens a Premium ask for opening games without waiting on it.
void askRepertoireGamesPremium(BuildContext context, WidgetRef ref) {
  unawaited(
    ref.read(repertoirePremiumPromptProvider)(
      context,
      RepertoirePremiumAsk.games,
    ),
  );
}
