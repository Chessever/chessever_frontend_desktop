import 'package:country_picker/country_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/head_to_head/versus_models.dart';
import 'package:chessever/desktop/head_to_head/versus_provider.dart';
import 'package:chessever/desktop/panes/desktop_head_to_head_pane.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';

/// A reader from Norway, with nothing read from storage or the network.
class _Norway extends StateNotifier<AsyncValue<Country>>
    implements SelectedCountryNotifier {
  _Norway() : super(AsyncData(CountryService().findByCode('NO')!));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _players = (
  VersusSide.player(fideId: 1503014, name: 'Carlsen, Magnus'),
  VersusSide.player(fideId: 4100018, name: 'Kasparov, Garry'),
);
final _countries = (VersusSide.country('IND'), VersusSide.country('USA'));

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

    (String?, String?) sides(VersusKind kind) => (
      container.read(versusSideProvider((kind, 0)))?.id,
      container.read(versusSideProvider((kind, 1)))?.id,
    );

    void expectPicked() {
      expect(sides(VersusKind.players), ('1503014', '4100018'));
      expect(sides(VersusKind.countries), ('IND', 'USA'));
      expect(container.read(versusQueryProvider), 'sicilian');
      expect(container.read(versusFilterProvider).hasActiveFilters, isTrue);
    }

    void expectNotNarrowed() {
      expect(container.read(versusQueryProvider), isEmpty);
      expect(container.read(versusFilterProvider).hasActiveFilters, isFalse);
    }

    // A new visit: no players, and only the reader's own country.
    void expectFresh() {
      expect(sides(VersusKind.players), (null, null));
      expect(sides(VersusKind.countries), ('NOR', null));
      expectNotNarrowed();
    }

    setUp(() {
      container = ProviderContainer(
        overrides: [countryDropdownProvider.overrideWith((ref) => _Norway())],
      );
      addTearDown(container.dispose);
      tabs = container.read(desktopTabsProvider.notifier);
      versusTab = tabs.open(TabKind.headToHead);
      container.read(versusVisitProvider);
      for (final (kind, picked) in [
        (VersusKind.players, _players),
        (VersusKind.countries, _countries),
      ]) {
        container.read(versusSideProvider((kind, 0)).notifier).state =
            picked.$1;
        container.read(versusSideProvider((kind, 1)).notifier).state =
            picked.$2;
      }
      container.read(versusQueryProvider.notifier).state = 'sicilian';
      container.read(versusFilterProvider.notifier).state = GameFilter(
        result: GameResultFilter.draw,
      );
    });

    for (final kind in VersusKind.values) {
      test('Reset empties both ${kind.name}, the search and the filters', () {
        expectPicked();
        container.read(versusVisitProvider).reset(kind);
        expect(sides(kind), (null, null));
        expectNotNarrowed();
        final other = VersusKind.values.firstWhere((k) => k != kind);
        expect(sides(other).$2, isNotNull);
      });
    }

    test('closing the tab forgets players and countries', () {
      tabs.close(versusTab);
      expectFresh();
    });

    test('going Home or to another page forgets them, though the tab stays '
        'open', () {
      tabs.showHome();
      expect(container.read(desktopTabsProvider).tabs, hasLength(1));
      expectFresh();

      tabs.activate(versusTab);
      container
          .read(versusSideProvider((VersusKind.players, 0)).notifier)
          .state = _players.$1;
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

  test('web routes do not open the hidden tab', () {
    // Head to Head is hidden for now; its routes are commented out.
    expect(desktopWebListKind(Uri.parse('/app/head-to-head')), isNull);
    expect(desktopWebListKind(Uri.parse('/head-to-head')), isNull);
    expect(TabKind.headToHead.defaultTitle, 'Head to Head');
  });
}
