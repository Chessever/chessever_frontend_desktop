@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/auth/web_prep_access.dart';
import 'package:chessever/desktop/repertoire/repertoire_actions.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final paid in [false, true]) {
    test(
      'web pass opens games but capacity follows subscription (paid=$paid)',
      () {
        final c = ProviderContainer(
          overrides: [
            subscriptionProvider.overrideWith(
              (_) => SubscriptionNotifier.stub(
                SubscriptionState(isSubscribed: paid),
              ),
            ),
            desktopEntitlementProvider.overrideWith(
              (ref) => const DesktopEntitlementSnapshot(
                accountId: 'acct',
                generation: 1,
              ).copyWith(webRewardUntil: ref.watch(webRewardProvider)),
            ),
          ],
        );
        addTearDown(c.dispose);
        expect(c.read(repertoireOpeningAccessProvider), paid);
        c.read(webRewardProvider.notifier).grant();
        expect(c.read(repertoireOpeningAccessProvider), isTrue);
        expect(
          readDesktopAccess(c.read, webPrepContentAccess).isAllowed,
          isTrue,
        );
        expect(webPrepCapacityAccess(c.read).isAllowed, paid);
        expect(
          desktopPaywallVerified(
            c.read,
            account: 'acct',
            reason: DesktopAccessReason.premiumRepertoireGames,
          ),
          isTrue,
        );
        for (final reason in [
          DesktopAccessReason.premiumRepertoireEntries,
          DesktopAccessReason.quotaPrepOpponents,
          DesktopAccessReason.quotaPrepOwnAccounts,
          DesktopAccessReason.quotaFavoritePlayers,
          DesktopAccessReason.quotaCloudDatabases,
          DesktopAccessReason.quotaCloudSavedGames,
          DesktopAccessReason.premiumCollectionMembership,
        ]) {
          expect(
            desktopPaywallVerified(
              c.read,
              account: 'acct',
              reason: reason,
              accessContext:
                  reason == DesktopAccessReason.quotaPrepOpponents ||
                          reason == DesktopAccessReason.quotaPrepOwnAccounts
                      ? webPrepContentAccess
                      : null,
            ),
            paid,
            reason: reason.name,
          );
        }
        c.invalidate(webRewardProvider);
        expect(c.read(repertoireOpeningAccessProvider), paid);
        expect(readDesktopAccess(c.read, webPrepContentAccess).isAllowed, paid);
      },
    );
  }
}
