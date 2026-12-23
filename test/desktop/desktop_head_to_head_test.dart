import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/panes/desktop_head_to_head_pane.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';

void main() {
  group('access', () {
    DesktopAccessDecision decide(DesktopAction action, {required bool web}) =>
        evaluateDesktopAccess(
          context: DesktopAccessContext(
            feature: DesktopFeature.headToHead,
            action: action,
            origin: DesktopDiscoveryOrigin.gamebase,
          ),
          subscription: SubscriptionState(),
          entitlement: DesktopEntitlementSnapshot.guest,
          isWebApp: web,
        );

    for (final web in [false, true]) {
      test('${web ? 'web' : 'native'}: picking is free, the score is '
          'Premium', () {
        expect(decide(DesktopAction.view, web: web).isAllowed, isTrue);
        final open = decide(DesktopAction.openContent, web: web);
        expect(open.outcome, DesktopAccess.premiumRequired);
        expect(open.reason, DesktopAccessReason.premiumHeadToHead);
        expect(
          decide(DesktopAction.previewNavigate, web: web).outcome,
          DesktopAccess.premiumRequired,
        );
      });
    }

    test('Premium opens it', () {
      expect(
        evaluateDesktopAccess(
          context: kHeadToHeadAccessContext,
          subscription: SubscriptionState(isSubscribed: true),
          entitlement: DesktopEntitlementSnapshot.guest,
        ).isAllowed,
        isTrue,
      );
    });
  });

  test('web routes do not open the hidden tab', () {
    // Head to Head is hidden for now; its routes are commented out.
    expect(desktopWebListKind(Uri.parse('/app/head-to-head')), isNull);
    expect(desktopWebListKind(Uri.parse('/head-to-head')), isNull);
    expect(TabKind.headToHead.defaultTitle, 'Head to Head');
  });
}
