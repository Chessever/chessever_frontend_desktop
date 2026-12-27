import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/auth/desktop_event_discovery_access.dart';
import 'package:chessever/providers/group_event_category.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader(FThemes.zinc.dark.typography.defaultFontFamily);
    font.addFont(
      rootBundle.load('packages/forui/assets/fonts/inter/Inter-Regular.ttf'),
    );
    await font.load();
    final appFont = FontLoader('Geist');
    appFont.addFont(
      rootBundle.load('assets/fonts/Geist-VariableFont_wght.ttf'),
    );
    await appFont.load();
    final icons = FontLoader('MaterialIcons');
    icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  final now = DateTime(2026, 11, 4);
  final premium = SubscriptionState(
    isSubscribed: true,
    expirationDate: DateTime(2099),
  );

  test('all event discovery is free before opening a game', () {
    for (final category in GroupEventCategory.values) {
      final decision = evaluateDesktopAccess(
        context: desktopEventDiscoveryContext(category),
        subscription: SubscriptionState(),
        entitlement: DesktopEntitlementSnapshot.guest,
        now: now,
      );
      expect(decision.outcome, DesktopAccess.allowed);
      expect(
        evaluateDesktopAccess(
          context: desktopEventDiscoveryContext(category),
          subscription: premium,
          entitlement: const DesktopEntitlementSnapshot(accountId: 'member'),
          now: now,
        ).isAllowed,
        isTrue,
      );
    }
  });

  test(
    'event discovery never reads membership, even when it is unavailable',
    () {
      final container = ProviderContainer(
        overrides: [
          subscriptionProvider.overrideWith(
            (_) => throw StateError('must not read'),
          ),
          desktopEntitlementProvider.overrideWith(
            (_) => throw StateError('must not read'),
          ),
        ],
      );
      addTearDown(container.dispose);
      for (final category in GroupEventCategory.values) {
        expect(
          container
              .read(desktopEventDiscoveryAccessProvider(category))
              .isAllowed,
          isTrue,
          reason: category.name,
        );
      }
    },
  );
}
