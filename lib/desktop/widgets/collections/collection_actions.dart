/// What a reader does with a collection: open it in its own tab, put one of
/// its games on the board, unlock it, follow one of its events.
library;

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_past_event_access.dart';
import 'package:chessever/desktop/panes/library_pane.dart'
    show libraryReadOnlyBoardArgs;
import 'package:chessever/desktop/services/billing/collection_purchase_client.dart';
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/services/desktop_deep_link_router.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/collection_game_videos.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/collections/collection_purchase_dialog.dart';
import 'package:chessever/desktop/widgets/collections/collection_text.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/library/utils/saved_analysis_converters.dart';

/// The provenance a board tab carries for a game opened from a collection.
/// It is what keeps the game from being copied, saved or exported there,
/// unless the collection lets this reader (CONTRACT §8).
const DesktopAccessContext collectionAccessContext = DesktopAccessContext(
  feature: DesktopFeature.collection,
  action: DesktopAction.openContent,
  origin: DesktopDiscoveryOrigin.collection,
);

/// Whether [context] says a game was opened from a published collection.
bool isCollectionProvenance(DesktopAccessContext? context) =>
    context?.origin == DesktopDiscoveryOrigin.collection;

/// The collection an opened-collection tab shows.
@immutable
class CollectionWorkspaceArgs {
  const CollectionWorkspaceArgs({required this.slug, required this.title});

  final String slug;
  final String title;
}

enum CollectionWorkspaceSection { about, games, players }

final collectionWorkspaceSectionProvider =
    StateProvider.family<CollectionWorkspaceSection?, String>(
      (ref, tabId) => null,
    );

final collectionWorkspaceArgsByTabIdProvider =
    StateProvider<Map<String, CollectionWorkspaceArgs>>(
      (_) => const <String, CollectionWorkspaceArgs>{},
    );

/// Opens [slug] in its own tab, or brings forward the tab that already
/// shows it.
String openCollectionWorkspaceTab(
  WidgetRef ref, {
  required String slug,
  required String title,
  String? subtitle,
}) => openCollectionWorkspaceTabFromContainer(
  ProviderScope.containerOf(ref.context, listen: false),
  slug: slug,
  title: title,
  subtitle: subtitle,
);

String openCollectionWorkspaceTabFromContainer(
  ProviderContainer container, {
  required String slug,
  required String title,
  String? subtitle,
}) {
  final tabs = container.read(desktopTabsProvider);
  final argsByTabId = container.read(collectionWorkspaceArgsByTabIdProvider);
  final existing = tabs.tabs.firstWhereOrNull(
    (tab) =>
        tab.kind == TabKind.collectionWorkspace &&
        argsByTabId[tab.id]?.slug == slug,
  );
  if (existing != null) {
    container.read(desktopTabsProvider.notifier).activate(existing.id);
    return existing.id;
  }
  final tabId = container
      .read(desktopTabsProvider.notifier)
      .open(
        TabKind.collectionWorkspace,
        title: title,
        subtitle: subtitle ?? 'Collection',
        reuseExisting: false,
      );
  container.read(collectionWorkspaceArgsByTabIdProvider.notifier).update((
    current,
  ) {
    return <String, CollectionWorkspaceArgs>{
      ...current,
      tabId: CollectionWorkspaceArgs(slug: slug, title: title),
    };
  });
  return tabId;
}

/// Opens [collection] in its own tab.
String openCollectionTab(WidgetRef ref, Collection collection) =>
    openCollectionWorkspaceTab(
      ref,
      slug: collection.slug,
      title: collection.title,
      subtitle: collectionKindLabel(collection.kind),
    );

/// Puts [row] on the board. [displayed] is the list the reader was looking
/// at, in its order: the board's previous and next walk exactly that. The
/// board replays each game's text as it was published.
///
/// [collection], when the caller has the detail, is the one gate: the
/// board gets [Collection.effectiveCanCopy] / [Collection.effectiveCanSave]
/// (the server's verdicts closed locally while the PGN is restricted,
/// CONTRACT §12) and each game's effective level from
/// [collectionGameCopyLevel]. [canCopy], [canSave] and
/// [collectionCopyLevel] are the older, separate readings, still accepted
/// for callers that pass them instead.
///
/// Each game of [games] gets its own copy level carried by game id, so
/// stepping to another game never applies this one's answer.
Future<void> openCollectionGame(
  WidgetRef ref, {
  required String collectionTitle,
  required List<CollectionGame> games,
  required SavedAnalysis row,
  required List<SavedAnalysis> displayed,
  String? initialFen,
  Collection? collection,
  bool? canCopy,
  bool? canSave,
  CollectionCopyLevel? collectionCopyLevel,
}) async {
  final container = ProviderScope.containerOf(ref.context, listen: false);
  final sourceGame = savedAnalysisToCardGame(row);
  // Read before any wait: [games] were answered for this reader, and an
  // account that changes meanwhile must not inherit their videos.
  final videoViewer = container.read(collectionVideoViewerProvider);
  final access = await resolveDesktopGameEventAccess(
    container,
    game: sourceGame,
    access: collectionAccessContext,
  );
  if (!ref.context.mounted ||
      !await requireDesktopAction(
        container,
        access,
        surface: 'collection_game',
      ) ||
      !ref.context.mounted) {
    return;
  }
  // A published collection can mix unrelated event editions. Like the phone,
  // a free reader opens one admitted game; list navigation remains available
  // for Premium after the usual server-authoritative collection access.
  final singleGame =
      container.read(desktopPastEventAccessEnabledProvider) &&
      !readDesktopAccess(container.read, desktopPastEventOpenContext).isAllowed;
  final pgnById = {for (final game in games) game.id: game.pgn};
  openBoardGameTab(
    ref,
    libraryReadOnlyBoardArgs(
      row,
      databaseTitle: collectionTitle,
      displayed: singleGame ? [row] : displayed,
      sourcePgnById: pgnById,
      initialFen: initialFen,
      accessContext: access,
    ).copyWith(
      sourceGame:
          container.read(desktopPastEventAccessEnabledProvider)
              ? sourceGame
              : null,
      allowGameCopy: collection?.effectiveCanCopy ?? canCopy,
      allowGameSave: collection?.effectiveCanSave ?? canSave,
      gameCopyLevels:
          collection == null
              ? collectionGameCopyLevels(games, collection: collectionCopyLevel)
              : collectionEffectiveGameCopyLevels(games, collection),
      collectionVideos:
          collection == null
              ? null
              : CollectionGameVideos.of(
                games.map((game) => game.card),
                gameIds: {
                  row.id,
                  if (!singleGame)
                    for (final other in displayed) other.id,
                },
                collection: collection,
                viewer: videoViewer,
                owned: collectionIsOwned(
                  collection,
                  container.read(ownedCollectionIdsProvider).valueOrNull ??
                      const <String>{},
                ),
              ),
    ),
    reuseExisting: false,
  );
}

/// Each game's copy level by game id (CONTRACT §10): the card's `copy`,
/// else [collection] (the collection's `analysis`), else `full`.
Map<String, CollectionCopyLevel> collectionGameCopyLevels(
  Iterable<CollectionGame> games, {
  CollectionCopyLevel? collection,
}) => {
  for (final game in games)
    if (game.id.isNotEmpty) game.id: game.card.copyLevelIn(collection),
};

/// Each game's effective copy level by game id in [collection] (CONTRACT
/// §12), through [collectionGameCopyLevel]: `none` for every game while
/// the PGN is restricted, and `none` for a per-game-scoped game the server
/// gave no level of its own.
Map<String, CollectionCopyLevel> collectionEffectiveGameCopyLevels(
  Iterable<CollectionGame> games,
  Collection collection,
) => {
  for (final game in games)
    if (game.id.isNotEmpty)
      game.id: collectionGameCopyLevel(game.card, collection),
};

/// How long each re-read waits for a purchase to reach the server. About
/// thirty-five seconds in all, as the phone app gives it.
const List<Duration> kCollectionPremiumConfirmWaits = [
  Duration.zero,
  Duration(seconds: 2),
  Duration(seconds: 3),
  Duration(seconds: 5),
  Duration(seconds: 8),
  Duration(seconds: 8),
  Duration(seconds: 9),
];

/// Slugs whose Premium is being confirmed right now, so the page can say so.
final collectionConfirmingProvider = StateProvider<Set<String>>(
  (_) => const <String>{},
);

/// Re-reads [slug] until the server reports it open for this account, each
/// read asking it to judge anew. True once it is open (the games and players
/// are then re-read too); false when every wait passed and it is still
/// locked. Serves a Premium membership and a purchase alike: a paid
/// collection counts as open only on the server's explicit verdict (or its
/// "owned"), never on a missing one.
///
/// Runs on the container, not on the pressed button's ref: the loop outlives
/// the button, which the page swaps for a "Confirming" line on the first
/// read, and it holds the collection itself so a page that scrolls away
/// between two reads does not drop it.
Future<bool> confirmCollectionAccess(
  ProviderContainer container,
  String slug, {
  List<Duration> waits = kCollectionPremiumConfirmWaits,
}) async {
  final reader = container.read(collectionsReaderProvider);
  final confirming = container.read(collectionConfirmingProvider.notifier);
  confirming.update((current) => {...current, slug});
  ProviderSubscription<AsyncValue<Collection>>? held;
  try {
    for (final wait in waits) {
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      final release = reader.holdFreshAccess(slug);
      try {
        container.invalidate(collectionDetailProvider(slug));
        held ??= container.listen(collectionDetailProvider(slug), (_, _) {});
        final detail = await container.read(
          collectionDetailProvider(slug).future,
        );
        final open =
            detail.isPaid
                ? detail.contentLocked == false || detail.owned == true
                : !(detail.contentLocked ?? false);
        if (open) {
          container.invalidate(collectionGamesProvider(slug));
          container.invalidate(collectionPlayersProvider(slug));
          return true;
        }
      } catch (_) {
        // A failed read is one more wait, not an answer.
      } finally {
        release();
      }
    }
    return false;
  } finally {
    held?.close();
    confirming.update((current) => {...current}..remove(slug));
  }
}

/// The Premium confirm, as it was named before purchases. Same loop.
Future<bool> confirmCollectionPremium(
  ProviderContainer container,
  String slug, {
  List<Duration> waits = kCollectionPremiumConfirmWaits,
}) => confirmCollectionAccess(container, slug, waits: waits);

/// The unlock press on a locked collection, by how it is offered: a paid one
/// opens the buy dialog (Stripe, or Apple in the Mac App Store edition,
/// CONTRACT §9), a Premium one the membership dialog and then the confirm
/// loop once it reports Premium.
Future<void> unlockCollection(
  BuildContext context,
  Collection collection,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final premiumReads = collection.mode.premiumReads;
  if (collection.isPaid) {
    final sells = container.read(collectionPurchaseClientProvider).sells;
    if (premiumReads && container.read(subscriptionProvider).isSubscribed) {
      // premium_or_paid and already Premium: nothing to buy. The server is
      // asked again; a reader whose membership it confirms reads at once.
      final opened = await confirmCollectionAccess(container, collection.slug);
      if (opened || !context.mounted) return;
      showDesktopToast(
        context,
        "Couldn't confirm your Premium just now.",
        error: true,
        actionLabel: 'Try again',
        onAction: () => unawaited(unlockCollection(context, collection)),
      );
      return;
    }
    if (sells) {
      await showCollectionPurchaseDialog(context, collection);
      return;
    }
    if (!premiumReads) {
      showDesktopToast(context, 'This collection is not available here.');
      return;
    }
    // Not sold in this edition, but Premium opens it: the membership path.
  }
  final premium = await showCollectionMembershipPaywall(
    context,
    allowVerifiedReward: collection.isPremium,
    surface: switch (collection.kind) {
      CollectionKind.book => 'collection_books',
      CollectionKind.event => 'collection_events',
      CollectionKind.analysis => 'collection_analysis',
    },
  );
  if (!premium || !context.mounted) return;
  final opened = await confirmCollectionAccess(container, collection.slug);
  if (opened || !context.mounted) return;
  showDesktopToast(
    context,
    "Couldn't confirm your Premium just now.",
    error: true,
    actionLabel: 'Try again',
    onAction: () => unawaited(unlockCollection(context, collection)),
  );
}

/// Whether [event] leads somewhere this app can open.
bool collectionEventOpens(CollectionEventRef event) => switch (event
    .open
    ?.kind) {
  CollectionEventOpenKind.broadcast ||
  CollectionEventOpenKind.collection => true,
  _ => false,
};

/// Follows one of a collection's bound events: a broadcast opens its event
/// tab, an event collection opens as a collection.
Future<void> openCollectionEvent(
  BuildContext context,
  WidgetRef ref,
  CollectionEventRef event,
) async {
  final open = event.open;
  if (open == null) return;
  switch (open.kind) {
    case CollectionEventOpenKind.collection:
      final slug = open.slug;
      if (slug == null) return;
      openCollectionWorkspaceTab(
        ref,
        slug: slug,
        title: event.title,
        subtitle: collectionKindLabel(CollectionKind.event),
      );
    case CollectionEventOpenKind.broadcast:
      final id = open.groupBroadcastId;
      if (id == null) return;
      final container = ProviderScope.containerOf(context, listen: false);
      final opened = await DesktopDeepLinkRouter.instance.handle(
        Uri.https('chessever.com', '/broadcast/$id'),
        container,
      );
      if (!opened && context.mounted) {
        showDesktopToast(context, "Couldn't open this event", error: true);
      }
    default:
      break;
  }
}
