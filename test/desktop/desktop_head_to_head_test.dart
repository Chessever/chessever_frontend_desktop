import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/head_to_head/featured_matchups.dart';
import 'package:chessever/desktop/head_to_head/versus_models.dart';
import 'package:chessever/desktop/head_to_head/versus_provider.dart';
import 'package:chessever/desktop/panes/desktop_head_to_head_pane.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';

const _players = (
  VersusSide.player(fideId: 1503014, name: 'Carlsen, Magnus'),
  VersusSide.player(fideId: 4100018, name: 'Kasparov, Garry'),
);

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

  group('matchup', () {
    late ProviderContainer container;
    late DesktopTabsNotifier tabs;
    late String versusTab;

    (String?, String?) sides() => (
      container.read(versusSideProvider(0))?.id,
      container.read(versusSideProvider(1))?.id,
    );

    void expectPicked() {
      expect(sides(), ('1503014', '4100018'));
      expect(container.read(versusQueryProvider), 'sicilian');
      expect(container.read(versusFilterProvider).hasActiveFilters, isTrue);
    }

    void expectFresh() {
      expect(sides(), (null, null));
      expect(container.read(versusQueryProvider), isEmpty);
      expect(container.read(versusFilterProvider).hasActiveFilters, isFalse);
    }

    setUp(() {
      container = ProviderContainer();
      addTearDown(container.dispose);
      tabs = container.read(desktopTabsProvider.notifier);
      versusTab = tabs.open(TabKind.headToHead);
      container.read(versusVisitProvider);
      container.read(versusSideProvider(0).notifier).state = _players.$1;
      container.read(versusSideProvider(1).notifier).state = _players.$2;
      container.read(versusQueryProvider.notifier).state = 'sicilian';
      container.read(versusFilterProvider.notifier).state = GameFilter(
        result: GameResultFilter.draw,
      );
    });

    test('Reset empties both sides, the search and the filters', () {
      expectPicked();
      container.read(versusVisitProvider).reset();
      expectFresh();
    });

    test('closing the tab forgets both players', () {
      tabs.close(versusTab);
      expectFresh();
    });

    test('going Home or to another page forgets them, though the tab stays '
        'open', () {
      tabs.showHome();
      expect(container.read(desktopTabsProvider).tabs, hasLength(1));
      expectFresh();

      tabs.activate(versusTab);
      container.read(versusSideProvider(0).notifier).state = _players.$1;
      tabs.open(TabKind.reports);
      expectFresh();
    });

    test('a game opened in the same tab leads back to the matchup', () {
      tabs.navigateActive(TabKind.board, title: 'Carlsen - Kasparov');
      expectPicked();
      tabs.goBack();
      expect(
        container.read(desktopTabsProvider).active?.kind,
        TabKind.headToHead,
      );
      expectPicked();

      // Leaving from the game itself ends the visit too.
      tabs.goForward();
      expectPicked();
      tabs.showHome();
      expectFresh();
    });

    test('a game in its own tab keeps the matchup until Head to Head is '
        'closed', () {
      tabs.open(TabKind.board, reuseExisting: false);
      expectPicked();
      tabs.activate(versusTab);
      expectPicked();
      tabs.open(TabKind.board);
      tabs.close(versusTab);
      expectFresh();
    });
  });

  test('every address of Head to Head opens it, and a famous matchup keeps '
      'its own', () async {
    for (final address in [
      '/head-to-head',
      '/app/head-to-head',
      '/app/head-to-head/countries',
      '/app/versus',
      featuredMatchups.first.path,
    ]) {
      expect(
        desktopWebListKind(Uri.parse(address)),
        TabKind.headToHead,
        reason: address,
      );
    }
    expect(desktopWebListKind(Uri.parse('/head-to-head/a-vs-b')), isNull);

    for (final matchup in featuredMatchups) {
      final (a, b) = (matchup.pair.a, matchup.pair.b);
      expect(featuredMatchupAt(Uri.parse(matchup.path)), matchup);
      expect(headToHeadPath(a, b), matchup.path);
      expect(headToHeadPath(b, a), matchup.path);
    }
    expect(
      headToHeadPath(featuredMatchups.first.pair.a, null),
      '/head-to-head',
    );
  });

  test('a visitor who lands on a famous matchup sees its two players, and '
      'Back leads to the page before', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    List<VersusSide?> sides() => [
      for (final slot in [0, 1]) container.read(versusSideProvider(slot)),
    ];
    for (final matchup in featuredMatchups.take(3)) {
      await openDesktopWebLocation(Uri.parse(matchup.path), container);
      expect(sides(), [matchup.pair.a, matchup.pair.b]);
      expect(container.read(desktopWebLocationProvider), matchup.path);
    }

    await openDesktopWebLocation(Uri.parse('/app/versus'), container);
    container.read(versusVisitProvider).reset();
    expect(container.read(desktopWebLocationProvider), '/head-to-head');
    final back = captureDesktopWebPage(container);
    final next = featuredMatchups.last;
    await openDesktopWebLocation(Uri.parse(next.path), container);
    expect(container.read(desktopWebLocationProvider), next.path);
    back();
    expect(sides(), [null, null]);
    expect(container.read(desktopWebLocationProvider), '/head-to-head');
  });

  test('the website lists the same famous matchups to search engines', () {
    final served =
        jsonDecode(File('web_worker/head_to_head.json').readAsStringSync())
            as Map<String, dynamic>;
    final fide = {
      for (final player in (served['players'] as List).cast<Map>())
        player['slug'] as String: player['fide'] as int,
    };
    expect(
      [
        for (final pair in (served['matchups'] as List).cast<List>())
          (
            '/head-to-head/${pair[0]}-vs-${pair[1]}',
            fide[pair[0]],
            fide[pair[1]],
          ),
      ],
      [
        for (final matchup in featuredMatchups)
          (matchup.path, matchup.pair.a.fideId, matchup.pair.b.fideId),
      ],
    );
  });
}
