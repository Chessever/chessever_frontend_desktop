import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_paywall_copy.dart';
import 'package:chessever/desktop/panes/play_pane.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DesktopPaywallCopy _copy(DesktopAccessReason reason) => desktopPaywallCopyFor(
  DesktopAccessDecision(DesktopAccess.premiumRequired, reason),
);

void main() {
  test('PGN copy and save share a title that covers both', () {
    final copy = _copy(DesktopAccessReason.premiumPgnCopy);
    expect(copy.planTitle, 'Export games as PGN');
    expect(copy.body, contains('copy or save'));
    expect(copy.body, contains('FEN stays free'));
  });

  test('the archived game sheet says live and current games stay free', () {
    final copy = _copy(DesktopAccessReason.premiumEventDiscovery);
    expect(copy.title, 'Opening archived games is Premium');
    expect(copy.planDetail, contains('live and current events stay free'));
    expect(copy.body, contains('live and current events stay free'));
  });

  test('Play now is marked only when the start opens the paywall', () {
    for (final outcome in DesktopAccess.values) {
      expect(
        desktopPlayStartNeedsPremium(
          DesktopAccessDecision(outcome, DesktopAccessReason.premiumPlay),
        ),
        outcome == DesktopAccess.premiumRequired ||
            outcome == DesktopAccess.quotaExceeded,
        reason: outcome.name,
      );
    }
  });

  testWidgets('the Premium mark renders inside a button row', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [Text('Play now'), PlayPremiumMark(color: Colors.black)],
          ),
        ),
      ),
    );
    expect(find.text('Premium'), findsOneWidget);
    expect(find.byIcon(Icons.workspace_premium_rounded), findsOneWidget);
    expect(kPlayStartPremiumNote, contains('Premium'));
    expect(tester.takeException(), isNull);
  });
}
