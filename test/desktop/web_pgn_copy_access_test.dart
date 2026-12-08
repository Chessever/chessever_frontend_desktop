import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/auth/web_pgn_access.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// In the browser a PGN leaving the board (Copy PGN, Save PGN to file, a
/// My Likes row copy) is Premium, as on the phone.
void main() {
  final now = DateTime(2026, 12, 8, 12);
  const member = DesktopEntitlementSnapshot(accountId: 'acct-a', generation: 1);

  DesktopAccessDecision decide(SubscriptionState subscription) =>
      evaluateDesktopAccess(
        context: webPgnAccessContext(importing: false),
        subscription: subscription,
        entitlement: member,
        now: now,
        isWebApp: true,
      );

  test('a free reader cannot take a PGN out of the web app', () {
    final decision = decide(SubscriptionState());
    expect(decision.isAllowed, isFalse);
    expect(decision.outcome, DesktopAccess.premiumRequired);
    expect(decision.reason, DesktopAccessReason.premiumPgnCopy);
  });

  test('a Premium member can', () {
    final decision = decide(
      SubscriptionState(
        isSubscribed: true,
        expirationDate: now.add(const Duration(days: 30)),
      ),
    );
    expect(decision.isAllowed, isTrue);
  });

  test('the copy context is the PGN copy feature, not an import', () {
    final context = webPgnAccessContext(importing: false);
    expect(context.feature, DesktopFeature.pgnCopy);
    expect(context.action, DesktopAction.copy);
  });
}
