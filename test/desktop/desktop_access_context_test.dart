import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';

void main() {
  final full = DesktopAccessContext(
    feature: DesktopFeature.countrymen,
    action: DesktopAction.openContent,
    origin: DesktopDiscoveryOrigin.countrymen,
    ownedDocument: true,
    retainedSaveId: 'save-42',
    contentDate: DateTime(2026, 9, 1, 18, 30),
    playedPlies: 17,
    filterCriteriaCount: 2,
    sortKeyCount: 2,
    playerScoped: true,
    accountId: 'acct-a',
    entitlementGeneration: 4,
    quota: DesktopQuota.cloudSavedGames,
    additions: 3,
  );

  group('JSON', () {
    test('round-trips every field through an encoded string', () {
      final decoded = DesktopAccessContext.fromJson(
        jsonDecode(jsonEncode(full.toJson())) as Map<String, Object?>,
      );
      expect(decoded, full);
      expect(decoded.contentDate!.isUtc, isFalse);
    });

    test('an unrecognised payload decodes as a paid source, never as free',
        () {
      final decoded = DesktopAccessContext.fromJson(const {
        'feature': 'somethingFromANewerBuild',
        'action': 'teleport',
        'origin': null,
        'quota': 'mystery',
        'additions': -5,
        'filterCriteriaCount': -1,
      });
      expect(decoded.feature, DesktopFeature.gamebase);
      expect(decoded.origin, DesktopDiscoveryOrigin.gamebase);
      expect(decoded.action, DesktopAction.openContent);
      expect(decoded.quota, DesktopQuota.cloudSavedGames);
      expect(decoded.additions, 1);
      expect(decoded.filterCriteriaCount, 0);
      expect(decoded.sortKeyCount, 0);
      expect(decoded.playerScoped, isFalse);

      final decision = evaluateDesktopAccess(
        context: decoded,
        subscription: SubscriptionState(),
        entitlement: DesktopEntitlementSnapshot.guest,
        now: DateTime(2026, 9, 10),
      );
      expect(decision.outcome, DesktopAccess.premiumRequired);
    });

    test('a restored Countrymen board stays gated after the round trip', () {
      const tab = DesktopAccessContext(
        feature: DesktopFeature.broadcast,
        action: DesktopAction.openContent,
        origin: DesktopDiscoveryOrigin.countrymen,
      );
      final restored = DesktopAccessContext.fromJson(
        jsonDecode(jsonEncode(tab.toJson())) as Map<String, Object?>,
      );
      final decision = evaluateDesktopAccess(
        context: restored,
        subscription: SubscriptionState(),
        entitlement: DesktopEntitlementSnapshot.guest,
        now: DateTime(2026, 9, 10),
      );
      expect(decision.outcome, DesktopAccess.premiumRequired);
      expect(decision.reason, DesktopAccessReason.premiumPaidSource);
    });
  });

  group('effective quota errs toward charging', () {
    DesktopQuota quotaOf(
      DesktopFeature feature,
      DesktopAction action, {
      DesktopQuota? explicit,
    }) => DesktopAccessContext(
      feature: feature,
      action: action,
      origin: DesktopDiscoveryOrigin.ownedDocument,
      quota: explicit,
    ).effectiveQuota;

    test('exemptions must be explicit', () {
      expect(
        quotaOf(
          DesktopFeature.ownedDocument,
          DesktopAction.create,
          explicit: DesktopQuota.none,
        ),
        DesktopQuota.none,
      );
    });

    test('moving a like into a regular database is a charged save', () {
      expect(
        quotaOf(DesktopFeature.likes, DesktopAction.save),
        DesktopQuota.cloudSavedGames,
      );
    });

  });

}
