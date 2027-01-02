import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';

void main() {
  final now = DateTime(2026, 9, 10, 12);
  final free = SubscriptionState();
  final premium = SubscriptionState(
    isSubscribed: true,
    expirationDate: now.add(const Duration(days: 30)),
  );
  final checking = SubscriptionState(isLoading: true);
  final unknown = SubscriptionState(error: 'timeout');

  const member = DesktopEntitlementSnapshot(accountId: 'acct-a', generation: 1);
  const guest = DesktopEntitlementSnapshot.guest;
  const anonymous = DesktopEntitlementSnapshot(
    accountId: 'anon-1',
    isAnonymous: true,
  );

  DesktopAccessDecision decide(
    DesktopAccessContext context, {
    SubscriptionState? sub,
    DesktopEntitlementSnapshot entitlement = member,
    DesktopUsage? usage,
  }) => evaluateDesktopAccess(
    context: context,
    subscription: sub ?? free,
    entitlement: usage == null ? entitlement : entitlement.withUsage(usage),
    now: now,
  );

  const broadcastOpen = DesktopAccessContext(
    feature: DesktopFeature.broadcast,
    action: DesktopAction.openContent,
    origin: DesktopDiscoveryOrigin.broadcast,
  );
  const gamebaseOpen = DesktopAccessContext(
    feature: DesktopFeature.gamebase,
    action: DesktopAction.openContent,
    origin: DesktopDiscoveryOrigin.gamebase,
  );
  test(
    'web rewards expire at ten minutes and cannot transfer to another identity or desktop',
    () {
      final expiry = now.add(const Duration(minutes: 10));
      final rewarded = member.copyWith(webRewardUntil: expiry);
      DesktopAccessDecision check(
        DesktopEntitlementSnapshot snapshot,
        DateTime at, {
        bool web = true,
      }) => evaluateDesktopAccess(
        context: gamebaseOpen,
        subscription: free,
        entitlement: snapshot,
        now: at,
        isWebApp: web,
      );
      expect(check(member, now).isAllowed, isFalse);
      expect(check(rewarded, now).reason, DesktopAccessReason.allowedWebReward);
      expect(
        check(
          rewarded,
          expiry.subtract(const Duration(milliseconds: 1)),
        ).isAllowed,
        isTrue,
      );
      expect(check(rewarded, expiry).isAllowed, isFalse);
      expect(check(rewarded, now, web: false).isAllowed, isFalse);
      expect(
        check(rewarded.copyWith(accountId: 'other'), now).isAllowed,
        isFalse,
      );
      expect(check(rewarded.copyWith(generation: 2), now).isAllowed, isFalse);
      expect(free.isSubscribed, isFalse);
    },
  );

  const saveGame = DesktopAccessContext(
    feature: DesktopFeature.ownedDocument,
    action: DesktopAction.save,
    origin: DesktopDiscoveryOrigin.broadcast,
  );

  Iterable<DesktopAccessContext> everyRequest({
    int? plies,
    DateTime? date,
    int filters = 0,
  }) sync* {
    for (final feature in DesktopFeature.values) {
      for (final action in DesktopAction.values) {
        for (final origin in DesktopDiscoveryOrigin.values) {
          yield DesktopAccessContext(
            feature: feature,
            action: action,
            origin: origin,
            playedPlies: plies,
            contentDate: date,
            filterCriteriaCount: filters,
          );
        }
      }
    }
  }

  group('outcome matrix', () {
    test('accountRequired: purchase and Botvinnik without an account', () {
      final purchase = decide(
        const DesktopAccessContext(
          feature: DesktopFeature.purchase,
          action: DesktopAction.acquireSource,
          origin: DesktopDiscoveryOrigin.deepLink,
        ),
        entitlement: guest,
      );
      expect(purchase.outcome, DesktopAccess.accountRequired);
      expect(purchase.reason, DesktopAccessReason.accountRequiredForPurchase);

      final botvinnik = decide(
        const DesktopAccessContext(
          feature: DesktopFeature.botvinnik,
          action: DesktopAction.view,
          origin: DesktopDiscoveryOrigin.deepLink,
        ),
        entitlement: anonymous,
      );
      expect(botvinnik.outcome, DesktopAccess.accountRequired);
      expect(botvinnik.reason, DesktopAccessReason.accountRequiredForBotvinnik);
    });

    test('premiumRequired: paid content with a known free entitlement', () {
      final decision = decide(gamebaseOpen);
      expect(decision.outcome, DesktopAccess.premiumRequired);
      expect(decision.reason, DesktopAccessReason.premiumPaidSource);
      expect(decision.mayOfferPurchase, isTrue);
    });

    test('an active web reward cannot raise cloud storage limits', () {
      final result = evaluateDesktopAccess(
        context: saveGame,
        subscription: free,
        entitlement: member.copyWith(
          usage: const DesktopUsage(cloudSavedGames: 10),
          webRewardUntil: now.add(const Duration(minutes: 10)),
        ),
        now: now,
        isWebApp: true,
      );
      expect(result.outcome, DesktopAccess.quotaExceeded);
    });

    test('temporarilyUnavailable: paid content with an unknown entitlement',
        () {
      final decision = decide(gamebaseOpen, sub: unknown);
      expect(decision.outcome, DesktopAccess.temporarilyUnavailable);
      expect(decision.reason, DesktopAccessReason.entitlementUnknown);
      expect(decision.mayOfferPurchase, isFalse);
    });

  });

  group('unknown entitlement never unlocks and never upsells', () {
    const overLimit = DesktopUsage(
      favoritePlayers: 9,
      cloudDatabases: 9,
      cloudSavedGames: 99,
      gameReportsOnUtcDay: 5,
    );
    final stale = now.subtract(const Duration(days: 30));

    test('error: no paid request is allowed without the offline grace', () {
      for (final context in everyRequest(plies: 40, date: stale, filters: 3)) {
        final decision = decide(context, sub: unknown, usage: overLimit);
        final asFree = decide(context, sub: free, usage: overLimit);
        if (!asFree.isAllowed) {
          expect(decision.isAllowed, isFalse, reason: '$context');
        }
      }
    });

    test('loading: no request anywhere produces a purchase prompt', () {
      for (final context in everyRequest(plies: 40, date: stale, filters: 3)) {
        final decision = decide(context, sub: checking, usage: overLimit);
        expect(
          decision.mayOfferPurchase,
          isFalse,
          reason: '$context -> $decision',
        );
      }
    });

    test('quota over the free limit with an unknown entitlement is Retry', () {
      final decision = decide(
        saveGame,
        sub: unknown,
        usage: const DesktopUsage(cloudSavedGames: 10),
      );
      expect(decision.outcome, DesktopAccess.temporarilyUnavailable);
      expect(decision.capacity!.used, 10);
    });

  });

  group('guests get the free tier', () {
    const zeroUsage = DesktopUsage(
      favoritePlayers: 0,
      cloudDatabases: 0,
      cloudSavedGames: 0,
      gameReportsOnUtcDay: 0,
    );

    test('saving, favouriting, creating databases and reports need no account',
        () {
      final requests = [
        saveGame,
        const DesktopAccessContext(
          feature: DesktopFeature.favorites,
          action: DesktopAction.create,
          origin: DesktopDiscoveryOrigin.playerProfile,
        ),
        const DesktopAccessContext(
          feature: DesktopFeature.ownedDocument,
          action: DesktopAction.create,
          origin: DesktopDiscoveryOrigin.ownedDocument,
        ),
        const DesktopAccessContext(
          feature: DesktopFeature.gameReport,
          action: DesktopAction.create,
          origin: DesktopDiscoveryOrigin.broadcast,
        ),
        broadcastOpen,
        const DesktopAccessContext(
          feature: DesktopFeature.openingExplorer,
          action: DesktopAction.fetchPgn,
          origin: DesktopDiscoveryOrigin.broadcast,
          playedPlies: 20,
        ),
      ];
      for (final context in requests) {
        final decision = decide(context, entitlement: guest, usage: zeroUsage);
        expect(decision.outcome, DesktopAccess.allowed, reason: '$context');
      }
    });

  });

  group('quotas at limit - 1, limit, limit + 1', () {
    void expectLadder(
      DesktopAccessContext context,
      DesktopUsage Function(int used) usage,
      int limit,
      DesktopAccessReason exceeded,
    ) {
      final under = decide(context, usage: usage(limit - 1));
      expect(under.outcome, DesktopAccess.allowed);
      expect(under.reason, DesktopAccessReason.allowedWithinFreeQuota);
      expect(under.capacity!.remaining, 1);

      final at = decide(context, usage: usage(limit));
      expect(at.outcome, DesktopAccess.quotaExceeded);
      expect(at.reason, exceeded);
      expect(at.capacity!.used, limit);
      expect(at.capacity!.limit, limit);

      final over = decide(context, usage: usage(limit + 1));
      expect(over.outcome, DesktopAccess.quotaExceeded);
      expect(over.capacity!.remaining, 0);

      final premiumOver = decide(context, sub: premium, usage: usage(limit + 1));
      expect(premiumOver.outcome, DesktopAccess.allowed);
    }

    test('cloud databases (3)', () {
      expectLadder(
        const DesktopAccessContext(
          feature: DesktopFeature.ownedDocument,
          action: DesktopAction.create,
          origin: DesktopDiscoveryOrigin.ownedDocument,
        ),
        (used) => DesktopUsage(cloudDatabases: used),
        3,
        DesktopAccessReason.quotaCloudDatabases,
      );
    });

    test('cloud saved games (10)', () {
      expectLadder(
        saveGame,
        (used) => DesktopUsage(cloudSavedGames: used),
        10,
        DesktopAccessReason.quotaCloudSavedGames,
      );
    });

    test('over the limit after a downgrade: read, edit, export, remove', () {
      const usage = DesktopUsage(cloudSavedGames: 14, favoritePlayers: 7);
      final edit = decide(saveGame.copyWith(additions: 0), usage: usage);
      expect(edit.outcome, DesktopAccess.allowed);
      expect(edit.reason, DesktopAccessReason.allowedNoNewSlot);

      for (final action in [
        DesktopAction.view,
        DesktopAction.openContent,
        DesktopAction.export,
        DesktopAction.copy,
        DesktopAction.share,
        DesktopAction.edit,
        DesktopAction.remove,
      ]) {
        expect(
          decide(saveGame.copyWith(action: action), usage: usage).outcome,
          DesktopAccess.allowed,
          reason: action.name,
        );
      }

      final unfavourite = decide(
        const DesktopAccessContext(
          feature: DesktopFeature.favorites,
          action: DesktopAction.create,
          origin: DesktopDiscoveryOrigin.favorites,
          additions: 0,
        ),
        usage: usage,
      );
      expect(unfavourite.outcome, DesktopAccess.allowed);
    });

  });

  group('ownership does not grant paid-source fetching', () {
    const ownedCopy = DesktopAccessContext(
      feature: DesktopFeature.ownedDocument,
      action: DesktopAction.openContent,
      origin: DesktopDiscoveryOrigin.gamebase,
      ownedDocument: true,
      retainedSaveId: 'save-1',
    );

    test('owning a copied document does not unlock the next paid game', () {
      for (final action in desktopSourceReachingActions) {
        final decision = decide(ownedCopy.copyWith(action: action));
        expect(
          decision.outcome,
          DesktopAccess.premiumRequired,
          reason: action.name,
        );
        expect(decision.reason, DesktopAccessReason.premiumPaidSource);
      }

      // The next game in the source is a fresh request with no retained row.
      final nextGame = decide(
        ownedCopy.copyWith(
          feature: DesktopFeature.gamebase,
          clearRetainedSaveId: true,
        ),
      );
      expect(nextGame.outcome, DesktopAccess.premiumRequired);

      // An ownership flag without the retained row it applies to is nothing.
      expect(
        decide(ownedCopy.copyWith(clearRetainedSaveId: true)).outcome,
        DesktopAccess.premiumRequired,
      );
      expect(
        decide(ownedCopy.copyWith(action: DesktopAction.fetchPgn), sub: premium)
            .outcome,
        DesktopAccess.allowed,
      );
    });
  });

  group('provenance decides, not game identity', () {
    const paidOrigins = [
      DesktopDiscoveryOrigin.countrymen,
      DesktopDiscoveryOrigin.smartCollection,
      DesktopDiscoveryOrigin.playerProfile,
    ];

    test('the same game is free through an ordinary broadcast', () {
      expect(decide(broadcastOpen).outcome, DesktopAccess.allowed);
      expect(
        decide(broadcastOpen.copyWith(action: DesktopAction.fetchPgn)).outcome,
        DesktopAccess.allowed,
      );
    });

    test('and gated through Countrymen, a smart collection or a profile', () {
      const surfaces = {
        DesktopDiscoveryOrigin.countrymen: DesktopFeature.countrymen,
        DesktopDiscoveryOrigin.smartCollection: DesktopFeature.smartCollection,
        DesktopDiscoveryOrigin.playerProfile: DesktopFeature.playerProfile,
      };
      for (final origin in paidOrigins) {
        final decision = decide(
          DesktopAccessContext(
            feature: surfaces[origin]!,
            action: DesktopAction.openContent,
            origin: origin,
          ),
        );
        expect(decision.outcome, DesktopAccess.premiumRequired,
            reason: origin.name);
      }
    });

    test('a gated game carried onto an ordinary board stays gated', () {
      for (final origin in paidOrigins) {
        expect(
          decide(broadcastOpen.copyWith(origin: origin)).outcome,
          DesktopAccess.premiumRequired,
          reason: origin.name,
        );
      }
    });

  });

  group('opening explorer', () {
    const stats = DesktopAccessContext(
      feature: DesktopFeature.openingExplorer,
      action: DesktopAction.fetchPgn,
      origin: DesktopDiscoveryOrigin.broadcast,
    );

    test('statistics are free through ply 20 inclusive', () {
      expect(decide(stats.copyWith(playedPlies: 19)).outcome,
          DesktopAccess.allowed);
      expect(decide(stats.copyWith(playedPlies: 20)).outcome,
          DesktopAccess.allowed);
      final deeper = decide(stats.copyWith(playedPlies: 21));
      expect(deeper.outcome, DesktopAccess.premiumRequired);
      expect(deeper.reason, DesktopAccessReason.premiumExplorerDepth);
    });

  });

  group('Prepare and player profiles', () {
    const prepare = DesktopAccessContext(
      feature: DesktopFeature.prepare,
      action: DesktopAction.view,
      origin: DesktopDiscoveryOrigin.playerProfile,
    );

    test('Prepare targets, sources and computed analysis are Premium', () {
      const premiumActions = {
        DesktopAction.create: DesktopAccessReason.premiumPrepareTarget,
        DesktopAction.acquireSource: DesktopAccessReason.premiumPrepareSource,
        DesktopAction.fetchPgn: DesktopAccessReason.premiumPrepareSource,
        DesktopAction.recompute: DesktopAccessReason.premiumPrepareComputed,
      };
      premiumActions.forEach((action, reason) {
        final decision = decide(prepare.copyWith(action: action));
        expect(decision.outcome, DesktopAccess.premiumRequired,
            reason: action.name);
        expect(decision.reason, reason);
        expect(
          decide(prepare.copyWith(action: action), sub: premium).outcome,
          DesktopAccess.allowed,
        );
        expect(
          decide(prepare.copyWith(action: action), sub: unknown).outcome,
          DesktopAccess.temporarilyUnavailable,
        );
      });
    });

  });

  group('likes window', () {
    const like = DesktopAccessContext(
      feature: DesktopFeature.likes,
      action: DesktopAction.openContent,
      origin: DesktopDiscoveryOrigin.likes,
    );

    test('day 6 free, day 7 Premium, members unrestricted', () {
      expect(
        decide(like.copyWith(contentDate: DateTime(2026, 9, 4, 9))).outcome,
        DesktopAccess.allowed,
      );
      final old = like.copyWith(contentDate: DateTime(2026, 9, 3, 23, 59));
      expect(decide(old).reason, DesktopAccessReason.premiumLikesOutsideWindow);
      expect(decide(old, sub: premium).outcome, DesktopAccess.allowed);
    });

  });

  group('offline verification grace', () {
    DesktopEntitlementSnapshot graced({
      String account = 'acct-a',
      Duration age = const Duration(days: 13),
      DateTime? expiry,
      bool wasActive = true,
      bool billingGrace = false,
    }) => member.copyWith(
      offline: DesktopOfflineVerification(
        accountId: account,
        verifiedAt: now.subtract(age),
        wasActive: wasActive,
        knownExpiry: expiry ?? now.add(const Duration(days: 5)),
        inBillingGracePeriod: billingGrace,
      ),
    );

    test('a verified member keeps Premium within 14 days offline', () {
      final decision = decide(gamebaseOpen, sub: unknown, entitlement: graced());
      expect(decision.outcome, DesktopAccess.allowed);
      expect(decision.reason, DesktopAccessReason.allowedOfflineGrace);
    });

    test('bound to the same account', () {
      expect(
        decide(
          gamebaseOpen,
          sub: unknown,
          entitlement: graced().copyWith(accountId: 'acct-b'),
        ).outcome,
        DesktopAccess.temporarilyUnavailable,
      );
      expect(
        decide(
          gamebaseOpen,
          sub: unknown,
          entitlement: graced().copyWith(clearAccountId: true),
        ).outcome,
        DesktopAccess.temporarilyUnavailable,
      );
    });

    test('an authoritative inactive result overrides the grace', () {
      expect(
        decide(gamebaseOpen, sub: unknown, entitlement: graced(wasActive: false))
            .outcome,
        DesktopAccess.temporarilyUnavailable,
      );
      expect(
        decide(gamebaseOpen, sub: free, entitlement: graced()).outcome,
        DesktopAccess.premiumRequired,
      );
    });

  });

  group('stale contexts', () {
    final stamped = member.stamp(gamebaseOpen);

    test('a response evaluated after logout is rejected', () {
      final afterLogout = decide(
        stamped,
        sub: premium,
        entitlement: const DesktopEntitlementSnapshot(generation: 2),
      );
      expect(afterLogout.isStale, isTrue);
      expect(afterLogout.outcome, DesktopAccess.temporarilyUnavailable);
      expect(afterLogout.mayOfferPurchase, isFalse);
    });

  });

  group('locked content actions', () {
    test('interactive preview navigation is gated on every paid origin', () {
      for (final origin in const [
        DesktopDiscoveryOrigin.gamebase,
        DesktopDiscoveryOrigin.twic,
        DesktopDiscoveryOrigin.countrymen,
        DesktopDiscoveryOrigin.smartCollection,
        DesktopDiscoveryOrigin.playerProfile,
      ]) {
        final navigate = decide(
          broadcastOpen.copyWith(
            action: DesktopAction.previewNavigate,
            origin: origin,
          ),
        );
        expect(navigate.outcome, DesktopAccess.premiumRequired,
            reason: origin.name);
        expect(
          decide(
            broadcastOpen.copyWith(action: DesktopAction.view, origin: origin),
          ).outcome,
          DesktopAccess.allowed,
          reason: '${origin.name} static preview',
        );
      }
      expect(
        decide(gamebaseOpen.copyWith(action: DesktopAction.previewNavigate))
            .outcome,
        DesktopAccess.premiumRequired,
      );
      expect(
        decide(broadcastOpen.copyWith(action: DesktopAction.previewNavigate))
            .outcome,
        DesktopAccess.allowed,
      );
    });

  });

  group('engine tournaments', () {
  });

  group('opening trees', () {
    const tree = DesktopAccessContext(
      feature: DesktopFeature.openingTree,
      action: DesktopAction.view,
      origin: DesktopDiscoveryOrigin.localFile,
      ownedDocument: true,
      retainedSaveId: 'tree-1',
    );

    test('files and existing work stay free', () {
      for (final action in [
        DesktopAction.view,
        DesktopAction.remove,
        DesktopAction.export,
      ]) {
        expect(
          decide(tree.copyWith(action: action)).outcome,
          DesktopAccess.allowed,
          reason: action.name,
        );
      }
    });
  });

  group('miniatures', () {
    const miniature = DesktopAccessContext(
      feature: DesktopFeature.miniatures,
      action: DesktopAction.openContent,
      origin: DesktopDiscoveryOrigin.miniatures,
    );

    test('content is free only when the game is dated today', () {
      expect(
        decide(miniature.copyWith(contentDate: DateTime.utc(2026, 9, 10)))
            .outcome,
        DesktopAccess.allowed,
      );
      for (final date in [
        DateTime.utc(2026, 9, 9),
        DateTime.utc(2026, 9, 11),
      ]) {
        final decision = decide(miniature.copyWith(contentDate: date));
        expect(decision.outcome, DesktopAccess.premiumRequired,
            reason: '$date');
        expect(decision.reason, DesktopAccessReason.premiumMiniatureNotToday);
      }
    });

  });

  group('structured filters and sorts', () {
  });

  group('likes are decided by the window, not by owning the row', () {
  });
}
