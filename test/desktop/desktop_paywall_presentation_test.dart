import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:chessever/desktop/auth/desktop_access_analytics.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing_provider.dart';
import 'package:chessever/desktop/services/billing/desktop_trial_eligibility_provider.dart';
import 'package:chessever/desktop/services/billing/site_premium_checkout.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/png_asset.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _member = DesktopEntitlementSnapshot(
  accountId: 'free-member',
  generation: 1,
);
const _guest = DesktopEntitlementSnapshot(
  accountId: 'anonymous-guest',
  isAnonymous: true,
  generation: 1,
);
const _countrymen = DesktopAccessContext(
  feature: DesktopFeature.countrymen,
  action: DesktopAction.openContent,
  origin: DesktopDiscoveryOrigin.countrymen,
);
const _twic = DesktopAccessContext(
  feature: DesktopFeature.twic,
  action: DesktopAction.openContent,
  origin: DesktopDiscoveryOrigin.twic,
);
const _adAction = 'Watch an ad';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final originalSignIn = debugDesktopPaywallSignIn;
  final captureKey = GlobalKey();

  setUpAll(() async {
    final foruiFont = FontLoader(FThemes.zinc.dark.typography.defaultFontFamily)
      ..addFont(
        rootBundle.load('packages/forui/assets/fonts/inter/Inter-Regular.ttf'),
      );
    final appFont = FontLoader('Geist')
      ..addFont(rootBundle.load('assets/fonts/Geist-VariableFont_wght.ttf'));
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await Future.wait([foruiFont.load(), appFont.load(), icons.load()]);
  });

  setUp(() {
    DesktopAccessAnalytics.debugSink = (_, _) {};
  });

  tearDown(() {
    DesktopAccessAnalytics.debugSink = null;
    debugDesktopPaywallSignIn = originalSignIn;
  });

  Future<void> mount(
    WidgetTester tester, {
    DesktopEntitlementSnapshot entitlement = _member,
    Future<DesktopResolvedPricing>? pendingPrice,
    bool browser = false,
    DesktopAccessContext? accessContext = _countrymen,
    DesktopAccessDecision decision = const DesktopAccessDecision(
      DesktopAccess.premiumRequired,
      DesktopAccessReason.premiumPaidSource,
    ),
    Size size = const Size(1040, 920),
    double scale = 1,
    bool visitor = false,
  }) async {
    // Run the actual native DesktopPaywallView branch, not a stand-alone
    // presentation widget that could pass while desktop still uses old plans.
    expect(kIsWeb, isFalse);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subscriptionProvider.overrideWith(
            (_) => SubscriptionNotifier.stub(SubscriptionState()),
          ),
          desktopEntitlementProvider.overrideWithValue(entitlement),
          desktopPricingProvider.overrideWith(
            (_) async => pendingPrice ?? DesktopPricing.resolveForCountry('US'),
          ),
          desktopTrialEligibilityProvider.overrideWith((_) async => false),
          webVisitorProvider.overrideWithValue(visitor),
          if (browser)
            sitePremiumCheckoutProvider.overrideWithValue(
              const SitePremiumCheckout(),
            ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData.dark().copyWith(
            scaffoldBackgroundColor: kBackgroundColor,
            textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Geist'),
          ),
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: FTheme(data: FThemes.zinc.dark, child: child!),
              ),
          home: Scaffold(
            body: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: (size.width - 32).clamp(
                    0.0,
                    WebPremiumPaywall.maxWidth,
                  ),
                  maxHeight: WebPremiumPaywall.maxHeight(size.height),
                ),
                child: RepaintBoundary(
                  key: captureKey,
                  child: Material(
                    color: kBlack2Color,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: const BorderSide(color: kDividerColor),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: DesktopPaywallView(
                      decision: decision,
                      accessContext: accessContext,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> capture(WidgetTester tester, String name) async {
    final directory = Platform.environment['CHESSEVER_PAYWALL_QA_DIR'];
    if (directory == null) return;
    await tester.runAsync(() async {
      await precacheImage(
        const AssetImage(PngAsset.premium2Icon),
        tester.element(find.byType(WebPremiumPaywall)),
      );
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final boundary =
          captureKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(directory).create(recursive: true);
      await File(
        '$directory/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets('desktop uses regular regional prices for both plan choices', (
    tester,
  ) async {
    await mount(tester, accessContext: _twic);
    expect(find.byType(WebPremiumPaywall), findsOneWidget);
    expect(find.text('Unlock ChessEver games'), findsOneWidget);
    expect(find.textContaining('TWIC'), findsNothing);
    expect(find.text(_adAction), findsNothing);
    await capture(tester, 'native-monthly');
    for (final interval in ['month', 'year', 'month']) {
      if (tester
              .widget<WebPremiumPlans>(find.byType(WebPremiumPlans))
              .interval !=
          interval) {
        await tester.tap(find.text(interval == 'month' ? 'Monthly' : 'Annual'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
      }
      expect(
        tester.widget<WebPremiumPlans>(find.byType(WebPremiumPlans)).interval,
        interval,
      );
      expect(find.text(r'$10.99'), findsOneWidget);
      expect(find.text(r'$99.99'), findsOneWidget);
      expect(find.text(r'$0.99'), findsNothing);
      expect(find.text('Save 24%'), findsOneWidget);
      expect(find.text('Continue to checkout').hitTestable(), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  for (final viewer in [DesktopEntitlementSnapshot.guest, _guest]) {
    for (final collection in [false, true]) {
      testWidgets(
        'web ad requires sign-in (anonymous: ${viewer.isAnonymous}, collection: $collection)',
        (tester) async {
          var signIns = 0;
          debugDesktopPaywallSignIn = (_) async {
            signIns++;
            return false;
          };
          await mount(
            tester,
            entitlement: viewer,
            browser: true,
            accessContext: collection ? null : _twic,
            decision: DesktopAccessDecision(
              DesktopAccess.premiumRequired,
              collection
                  ? DesktopAccessReason.premiumCollectionRead
                  : DesktopAccessReason.premiumPaidSource,
            ),
          );
          expect(find.text(_adAction), findsNothing);
          final signIn = find.text('Sign in to watch an ad');
          await tester.ensureVisible(signIn);
          await tester.tap(signIn);
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pumpAndSettle();
          expect(signIns, 1);
          expect(find.text(_adAction), findsNothing);
          expect(signIn, findsOneWidget);
        },
      );
    }
  }

  testWidgets('guest sees the standard price and signs in before checkout', (
    tester,
  ) async {
    var signInCalls = 0;
    debugDesktopPaywallSignIn = (_) async {
      signInCalls++;
      return false;
    };
    await mount(tester, entitlement: _guest);
    expect(find.text(r'$10.99'), findsOneWidget);
    expect(find.text(r'$0.99'), findsNothing);
    await tester.tap(find.text('Continue to checkout'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.byType(WebPremiumCheckoutButton), findsNothing);
    await tester.tap(find.text('Sign in'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(signInCalls, 1);
    expect(find.text('Sign in'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('checkout waits for the regional price', (tester) async {
    final pending = Completer<DesktopResolvedPricing>();
    await mount(tester, pendingPrice: pending.future);
    WebPremiumCheckoutButton checkout() =>
        tester.widget<WebPremiumCheckoutButton>(
          find.byType(WebPremiumCheckoutButton),
        );
    expect(find.text('Loading prices'), findsOneWidget);
    expect(checkout().onPress, isNull);
    expect(find.textContaining('Save '), findsNothing);
    pending.complete(DesktopPricing.resolveForCountry('US'));
    await tester.pumpAndSettle();
    expect(find.text('Continue to checkout'), findsOneWidget);
    expect(checkout().onPress, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the ChessEver database prompt compares both plans in the browser',
    (tester) async {
      await mount(tester, browser: true, accessContext: _twic);

      expect(find.text('Unlock ChessEver games'), findsOneWidget);
      expect(find.textContaining('browse for free'), findsNothing);
      expect(find.textContaining('Every plan includes'), findsNothing);
      expect(find.textContaining('10 min on eligible tools'), findsOneWidget);
      expect(find.text('Refresh membership'), findsOneWidget);
      expect(find.text(r'$0.99'), findsNothing);
      expect(find.text(r'$10.99'), findsOneWidget);
      expect(find.text(r'$99.99'), findsOneWidget);
      expect(find.text('Save 24%'), findsOneWidget);
      expect(find.text('Continue with Monthly').hitTestable(), findsOneWidget);
      expect(find.text(_adAction).hitTestable(), findsOneWidget);
      expect(
        tester
            .widget<WebPremiumCheckoutButton>(
              find.byType(WebPremiumCheckoutButton),
            )
            .onPress,
        isNotNull,
      );
      await capture(tester, 'browser-chessever-monthly');

      await tester.tap(find.text(r'$99.99'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(
        tester.widget<WebPremiumPlans>(find.byType(WebPremiumPlans)).interval,
        'year',
      );
      expect(find.text(r'$10.99'), findsOneWidget);
      expect(find.text(r'$0.99'), findsNothing);
      expect(find.text('Continue with Annual').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await capture(tester, 'browser-chessever-annual');
    },
  );

  for (final reason in [
    DesktopAccessReason.premiumPlay,
    DesktopAccessReason.premiumEventDiscovery,
    DesktopAccessReason.premiumPgnCopy,
  ]) {
    testWidgets(
      'a browser visitor gets "Already Premium? Sign in" (${reason.name})',
      (tester) async {
        var signIns = 0;
        debugDesktopPaywallSignIn = (_) async {
          signIns++;
          return false;
        };
        await mount(
          tester,
          entitlement: DesktopEntitlementSnapshot.guest,
          browser: true,
          visitor: true,
          accessContext: null,
          decision: DesktopAccessDecision(
            DesktopAccess.premiumRequired,
            reason,
          ),
        );
        expect(find.text('Refresh membership'), findsNothing);
        final signIn = find.text('Already Premium? Sign in');
        expect(signIn, findsOneWidget);
        // Prices and checkout are untouched.
        expect(find.text(r'$10.99'), findsOneWidget);
        expect(find.text('Continue with Monthly'), findsOneWidget);
        await tester.ensureVisible(signIn);
        await tester.tap(signIn);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(signIns, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a visitor still signs in to watch an ad', (tester) async {
    var signIns = 0;
    debugDesktopPaywallSignIn = (_) async {
      signIns++;
      return false;
    };
    await mount(
      tester,
      entitlement: DesktopEntitlementSnapshot.guest,
      browser: true,
      visitor: true,
      accessContext: _twic,
    );
    expect(find.text('Already Premium? Sign in'), findsOneWidget);
    expect(find.text('Sign in to watch an ad'), findsOneWidget);
    expect(find.text('Refresh membership'), findsNothing);
    await tester.ensureVisible(find.text('Sign in to watch an ad'));
    await tester.tap(find.text('Sign in to watch an ad'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(signIns, 1);
  });

  testWidgets('a signed-in member keeps Refresh membership', (tester) async {
    var signIns = 0;
    debugDesktopPaywallSignIn = (_) async {
      signIns++;
      return false;
    };
    await mount(
      tester,
      browser: true,
      accessContext: null,
      decision: const DesktopAccessDecision(
        DesktopAccess.premiumRequired,
        DesktopAccessReason.premiumPlay,
      ),
    );
    expect(find.text('Refresh membership'), findsOneWidget);
    expect(find.text('Already Premium? Sign in'), findsNothing);
    await tester.ensureVisible(find.text('Refresh membership'));
    await tester.tap(find.text('Refresh membership'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(signIns, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a visitor on an archived game reads what stays free', (
    tester,
  ) async {
    await mount(
      tester,
      entitlement: DesktopEntitlementSnapshot.guest,
      browser: true,
      visitor: true,
      accessContext: null,
      decision: const DesktopAccessDecision(
        DesktopAccess.premiumRequired,
        DesktopAccessReason.premiumEventDiscovery,
      ),
    );
    expect(find.text('Open archived games'), findsOneWidget);
    expect(
      find.textContaining('live and current events stay free'),
      findsOneWidget,
    );
    expect(find.text('Already Premium? Sign in'), findsOneWidget);
  });

  testWidgets('an export uses the game source even on a restored board', (
    tester,
  ) async {
    await mount(
      tester,
      browser: true,
      accessContext: const DesktopAccessContext(
        feature: DesktopFeature.broadcast,
        action: DesktopAction.export,
        origin: DesktopDiscoveryOrigin.countrymen,
      ),
    );
    expect(find.text('Export Countrymen games'), findsOneWidget);
    expect(find.text('Unlock ChessEver games'), findsNothing);
    expect(find.text('Continue with Monthly').hitTestable(), findsOneWidget);
  });

  testWidgets('a game report has its own prompt without a discovery source', (
    tester,
  ) async {
    await mount(
      tester,
      browser: true,
      accessContext: null,
      decision: const DesktopAccessDecision(
        DesktopAccess.premiumRequired,
        DesktopAccessReason.premiumGameReport,
      ),
    );
    expect(find.text('Get unlimited game reports'), findsOneWidget);
    expect(find.text('Choose your plan'), findsNothing);
    await capture(tester, 'browser-reports');
  });

  testWidgets('Explorer asks to continue at the current depth', (tester) async {
    await mount(
      tester,
      browser: true,
      accessContext: const DesktopAccessContext(
        feature: DesktopFeature.openingExplorer,
        action: DesktopAction.previewNavigate,
        origin: DesktopDiscoveryOrigin.gamebase,
        playedPlies: 21,
      ),
      decision: const DesktopAccessDecision(
        DesktopAccess.premiumRequired,
        DesktopAccessReason.premiumExplorerDepth,
      ),
    );
    expect(find.text('Explore beyond move 10'), findsOneWidget);
    expect(find.text('Unlock ChessEver games'), findsNothing);
    expect(find.text(_adAction), findsOneWidget);
    await capture(tester, 'browser-explorer');
  });

  for (final reason in [
    DesktopAccessReason.premiumRepertoireEntries,
    DesktopAccessReason.quotaPrepOwnAccounts,
    DesktopAccessReason.quotaPrepOpponents,
  ]) {
    testWidgets('${reason.name} offers only a subscription', (tester) async {
      await mount(
        tester,
        browser: true,
        accessContext: null,
        decision: DesktopAccessDecision(
          reason == DesktopAccessReason.premiumRepertoireEntries
              ? DesktopAccess.premiumRequired
              : DesktopAccess.quotaExceeded,
          reason,
        ),
      );
      expect(find.byType(WebPremiumAdOffer), findsNothing);
      expect(find.byType(WebPremiumCheckoutButton), findsOneWidget);
    });
  }

  testWidgets(
    'a storage limit keeps its count and never offers a temporary pass',
    (tester) async {
      await mount(
        tester,
        browser: true,
        accessContext: null,
        decision: const DesktopAccessDecision(
          DesktopAccess.quotaExceeded,
          DesktopAccessReason.quotaCloudSavedGames,
          capacity: DesktopQuotaCapacity(
            quota: DesktopQuota.cloudSavedGames,
            used: 10,
            limit: 10,
            requested: 1,
          ),
        ),
      );
      expect(find.text('Save unlimited games'), findsOneWidget);
      expect(find.text('10 of 10 saved games used'), findsOneWidget);
      expect(find.byType(WebPremiumAdOffer), findsNothing);
      await capture(tester, 'browser-saves');
    },
  );

  testWidgets(
    'general upgrades give a short overview without naming a source',
    (tester) async {
      await mount(tester, browser: true, accessContext: null);
      expect(find.text('Choose your plan'), findsOneWidget);
      expect(find.textContaining('unlimited reports'), findsOneWidget);
      expect(find.text('Unlock ChessEver games'), findsNothing);
      await capture(tester, 'browser-general');
    },
  );

  testWidgets('a membership prompt distinguishes separately sold collections', (
    tester,
  ) async {
    await mount(
      tester,
      browser: true,
      accessContext: null,
      decision: const DesktopAccessDecision(
        DesktopAccess.premiumRequired,
        DesktopAccessReason.premiumCollectionMembership,
      ),
    );
    expect(find.text('Get Premium for collections'), findsOneWidget);
    expect(find.textContaining('separate purchase'), findsOneWidget);
    expect(find.byType(WebPremiumAdOffer), findsNothing);
  });

  for (final (size, scale) in [
    (const Size(390, 844), 1.0),
    (const Size(320, 480), 2.0),
  ]) {
    testWidgets('Ad and checkout remain reachable at $size × $scale', (
      tester,
    ) async {
      await mount(
        tester,
        browser: true,
        accessContext: _twic,
        size: size,
        scale: scale,
      );
      await capture(
        tester,
        'browser-chessever-${size.width.toInt()}-${scale.toInt()}x',
      );
      final close = find.byIcon(Icons.close_rounded);
      final ad = find.text(_adAction);
      await tester.ensureVisible(ad);
      await tester.pumpAndSettle();
      await tester.tap(ad);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // The native test's ad stub has no inventory. Checkout must still work.
      expect(find.textContaining('No ad available'), findsOneWidget);
      expect(close.hitTestable(), findsOneWidget);
      final checkout = find.byType(WebPremiumCheckoutButton);
      await tester.ensureVisible(checkout);
      await tester.pumpAndSettle();
      expect(find.text('Continue with Monthly').hitTestable(), findsOneWidget);
      expect(
        tester.widget<WebPremiumCheckoutButton>(checkout).onPress,
        isNotNull,
      );
      expect(close.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
