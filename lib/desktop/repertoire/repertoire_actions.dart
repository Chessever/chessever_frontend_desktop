import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_add_dialogs.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_opening_picker.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/widgets/paywall/premium_paywall_sheet.dart';

/// The whole repertoire's games are open to a reader with Premium, and to
/// one who saved positions only: a saved position's games are free and
/// opening games are Premium. This is the phone's rule
/// (`_gamesAreOpen = openings.isEmpty || premiumAccess`); the desktop has no
/// watch-an-ad unlock, so Premium is the subscription.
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
  WidgetRef ref,
) async {
  final scope = repertoireScope(ref);
  if (repertoireIsFull(ref, scope)) {
    await ref.read(repertoirePremiumPromptProvider)(
      context,
      RepertoirePremiumAsk.entries,
    );
    return null;
  }
  final subscribed = _subscribed(ref);
  final selections = await showRepertoireOpeningPicker(
    context,
    savedIds: {
      for (final opening in ref.read(myRepertoireProvider(scope)).openings)
        opening.id,
    },
    room:
        subscribed
            ? null
            : freeRepertoireEntries -
                ref.read(myRepertoireProvider(scope)).openings.length -
                ref.read(repertoirePositionsProvider(scope)).length,
  );
  if (selections.isEmpty || !context.mounted) return null;
  if (repertoireScope(ref) != scope) return null;
  final notifier = ref.read(myRepertoireProvider(scope).notifier);
  String? lastId;
  var saved = 0;
  var failed = 0;
  var limited = false;
  for (final selection in selections) {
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
  if (!context.mounted) return lastId;
  if (saved > 0) {
    showDesktopToast(
      context,
      saved == 1 ? 'Opening added' : '$saved openings added',
    );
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
  final position = await showRepertoirePositionDialog(
    context,
    fen: fen,
    moves: moves,
    suggestedTitle: suggestedTitle,
  );
  if (position == null || !context.mounted) return null;
  if (repertoireScope(ref) != scope) return null;
  final result = await ref
      .read(repertoirePositionsProvider(scope).notifier)
      .save(position, premium: _subscribed(ref));
  if (!context.mounted) return null;
  switch (result) {
    case PositionSave.saved:
      showDesktopToast(context, 'Position added to Repertoire');
      return position.id;
    case PositionSave.duplicate:
      showDesktopToast(context, 'That position is already in your repertoire.');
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
  return null;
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

/// Opens a Premium ask for opening games without waiting on it.
void askRepertoireGamesPremium(BuildContext context, WidgetRef ref) {
  unawaited(
    ref.read(repertoirePremiumPromptProvider)(
      context,
      RepertoirePremiumAsk.games,
    ),
  );
}
