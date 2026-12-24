import 'dart:async';

import 'package:chessever/revenue_cat_service/revenue_cat_service.dart';
import 'package:chessever/services/analytics/analytics_service.dart';
import 'package:chessever/services/appsflyer_service.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final subscriptionProvider =
    StateNotifierProvider<SubscriptionNotifier, SubscriptionState>((ref) {
      final notifier = SubscriptionNotifier();
      // Register global callback for app resume sync
      RevenueCatService().onAppResumeCallback = notifier.syncAndRefresh;
      ref.onDispose(() {
        RevenueCatService().onAppResumeCallback = null;
        // Note: notifier.dispose() is called automatically by StateNotifier
      });
      return notifier;
    });

class SubscriptionNotifier extends StateNotifier<SubscriptionState> {
  final _revenueCat = RevenueCatService();
  Timer? _periodicSyncTimer;
  Timer? _expirationTimer;

  /// How often to sync subscription state when app stays open (1 hour)
  static const _periodicSyncInterval = Duration(hours: 1);

  /// Pending offer-code redemption metadata, if the user just opened a
  /// redemption flow. Used to attribute the resulting entitlement transition
  /// to the redemption when the customer-info listener fires.
  _PendingRedemption? _pendingRedemption;

  /// Window for matching an entitlement activation to a pending redemption.
  /// Beyond this, we assume the activation came from elsewhere (cross-device
  /// purchase sync, manual restore, etc.) and don't double-attribute.
  static const _redemptionWindow = Duration(minutes: 30);

  /// Mark that the user just initiated a code redemption. Call before
  /// presenting the iOS sheet or launching the Android Play Store deep link.
  void markRedemptionPending({required String source, String? code}) {
    _pendingRedemption = _PendingRedemption(
      source: source,
      code: code,
      initiatedAt: DateTime.now(),
    );
    debugPrint('🎟️ Redemption pending: $source');
  }

  SubscriptionNotifier() : super(SubscriptionState()) {
    _revenueCat.setCustomerInfoListener((customerInfo) {
      _updateStateFromCustomerInfo(customerInfo);
    });
    _initialize();
    _startPeriodicSync();
  }

  /// Inert constructor used by the desktop build. The supplied [state] is used
  /// verbatim so paywall-gated UI renders while desktop billing is replaced.
  SubscriptionNotifier.stub(super.initialState);

  @override
  void dispose() {
    _periodicSyncTimer?.cancel();
    _expirationTimer?.cancel();
    super.dispose();
  }

  /// Start periodic sync timer to catch expirations while app stays open
  void _startPeriodicSync() {
    _periodicSyncTimer?.cancel();
    _periodicSyncTimer = Timer.periodic(_periodicSyncInterval, (_) {
      debugPrint('⏰ Periodic subscription sync triggered');
      syncAndRefresh();
    });
  }

  /// Schedule a sync right when the subscription is about to expire
  void _scheduleExpirationCheck() {
    _expirationTimer?.cancel();

    final expirationDate = state.expirationDate;
    if (expirationDate == null || !state.isSubscribed) return;

    final now = DateTime.now();
    final timeUntilExpiration = expirationDate.difference(now);

    // If already expired, sync immediately
    if (timeUntilExpiration.isNegative) {
      debugPrint('⚠️ Subscription already expired, syncing now');
      syncAndRefresh();
      return;
    }

    // Schedule sync 1 minute after expiration to catch it promptly
    final syncDelay = timeUntilExpiration + const Duration(minutes: 1);

    // Only schedule if within reasonable timeframe (< 7 days)
    if (syncDelay.inDays < 7) {
      debugPrint(
        '📅 Scheduling expiration check in ${syncDelay.inHours}h ${syncDelay.inMinutes % 60}m',
      );
      _expirationTimer = Timer(syncDelay, () {
        debugPrint('⏰ Expiration timer triggered, syncing subscription status');
        syncAndRefresh();
      });
    }
  }

  Future<void> _initialize() async {
    state = state.copyWith(isLoading: true);

    try {
      // Fetch products and customer info in parallel (2 API calls, not 3)
      final results = await Future.wait([
        _revenueCat.getProducts(),
        _revenueCat.getCustomerInfo(),
      ]);
      final products = results[0] as List<Package>;
      final customerInfo = results[1] as CustomerInfo?;

      // Derive isSubscribed from customerInfo (no extra API call)
      bool isSubscribed = false;
      DateTime? expirationDate;
      String? managementUrl;
      bool willRenew = true;

      if (customerInfo != null) {
        // Check entitlements from the already-fetched customerInfo
        final activeEntitlements = customerInfo.entitlements.active;
        // Only the Premium entitlement is Premium. A purchase that carries
        // no entitlement (a collection) or another one never counts.
        final entitlement =
            activeEntitlements[RevenueCatService.premiumEntitlement];
        isSubscribed = entitlement != null;

        if (entitlement != null) {
          if (entitlement.expirationDate != null) {
            expirationDate = DateTime.tryParse(entitlement.expirationDate!);
          }
          willRenew = entitlement.willRenew;
        }
        managementUrl = customerInfo.managementURL;
      }

      state = state.copyWith(
        isSubscribed: isSubscribed,
        products: products,
        isLoading: false,
        expirationDate: expirationDate,
        managementUrl: managementUrl,
        willRenew: willRenew,
      );

      // Schedule expiration check if subscribed
      if (isSubscribed && expirationDate != null) {
        _scheduleExpirationCheck();
      }
    } catch (e) {
      debugPrint('❌ Subscription initialization error: $e');
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  /// Refresh subscription status (call after auth changes)
  Future<void> refresh() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      // Fetch products and customer info in parallel (2 API calls, not 3)
      final results = await Future.wait([
        _revenueCat.getProducts(),
        _revenueCat.getCustomerInfo(),
      ]);
      final products = results[0] as List<Package>;
      final customerInfo = results[1] as CustomerInfo?;

      // Derive isSubscribed from customerInfo (no extra API call)
      bool isSubscribed = false;
      DateTime? expirationDate;
      String? managementUrl;
      bool willRenew = true;

      if (customerInfo != null) {
        final activeEntitlements = customerInfo.entitlements.active;
        // Only the Premium entitlement is Premium. A purchase that carries
        // no entitlement (a collection) or another one never counts.
        final entitlement =
            activeEntitlements[RevenueCatService.premiumEntitlement];
        isSubscribed = entitlement != null;

        if (entitlement != null) {
          if (entitlement.expirationDate != null) {
            expirationDate = DateTime.tryParse(entitlement.expirationDate!);
          }
          willRenew = entitlement.willRenew;
        }
        managementUrl = customerInfo.managementURL;
      }

      state = state.copyWith(
        isSubscribed: isSubscribed,
        products: products,
        isLoading: false,
        expirationDate: expirationDate,
        managementUrl: managementUrl,
        willRenew: willRenew,
      );

      // Schedule expiration check if subscribed
      if (isSubscribed && expirationDate != null) {
        _scheduleExpirationCheck();
      }
    } catch (e) {
      debugPrint('❌ Subscription refresh error: $e');
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  /// Sync purchases and update local state.
  /// Call this on app resume/foreground to catch expired subscriptions.
  Future<void> syncAndRefresh() async {
    try {
      final customerInfo = await _revenueCat.syncPurchases();
      if (customerInfo != null) {
        _updateStateFromCustomerInfo(customerInfo);
      }
    } catch (e) {
      debugPrint('❌ Subscription sync error: $e');
    }
  }

  /// Update state from CustomerInfo (used by listener and sync)
  void _updateStateFromCustomerInfo(CustomerInfo customerInfo) {
    // Only the Premium entitlement is Premium (CONTRACT §5): a purchase
    // with no entitlement, or another entitlement, never counts.
    final premium =
        customerInfo.entitlements.active[RevenueCatService.premiumEntitlement];
    final isSubscribed = premium != null;

    DateTime? expirationDate;
    bool willRenew = true;
    String? activeProductId;
    if (premium != null) {
      final entitlement = premium;
      if (entitlement.expirationDate != null) {
        expirationDate = DateTime.tryParse(entitlement.expirationDate!);
      }
      willRenew = entitlement.willRenew;
      activeProductId = entitlement.productIdentifier;
    }

    final previouslySubscribed = state.isSubscribed;
    state = state.copyWith(
      isSubscribed: isSubscribed,
      expirationDate: expirationDate,
      managementUrl: customerInfo.managementURL,
      willRenew: willRenew,
    );

    // Log subscription status changes for debugging
    if (previouslySubscribed != isSubscribed) {
      debugPrint(
        '🔄 Subscription status changed: $previouslySubscribed → $isSubscribed',
      );
    }

    // Inactive→active transition with a pending redemption means the user
    // just successfully redeemed an offer code. Fire the AppsFlyer completion
    // event with the captured metadata so partner dashboards see the funnel
    // close. Direct purchases go through `purchaseSubscription` and already
    // log via that path, so we'd double-count if we didn't gate on the
    // pending-redemption marker.
    if (!previouslySubscribed && isSubscribed) {
      _maybeAttributeRedemption(activeProductId);
    }

    // Schedule a check for when subscription expires (if subscribed)
    if (isSubscribed && expirationDate != null) {
      _scheduleExpirationCheck();
    }
  }

  void _maybeAttributeRedemption(String? productId) {
    final pending = _pendingRedemption;
    if (pending == null) return;

    final age = DateTime.now().difference(pending.initiatedAt);
    if (age > _redemptionWindow) {
      debugPrint(
        '🎟️ Pending redemption expired (${age.inMinutes}m old), discarding',
      );
      _pendingRedemption = null;
      return;
    }

    debugPrint('🎟️ Attributing redemption: ${pending.source}');
    unawaited(
      AppsflyerService.instance.logRedemptionCompleted(
        source: pending.source,
        code: pending.code,
        productId: productId,
      ),
    );
    _pendingRedemption = null;
  }

  /// Purchase a subscription package
  /// Returns the result indicating success, cancellation, or error
  Future<PurchaseAttemptResult> purchaseSubscription(Package package) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await _revenueCat.purchaseSubscription(package);

      if (result.success) {
        state = state.copyWith(isSubscribed: true, isLoading: false);

        final productId = package.storeProduct.identifier;
        final price = package.storeProduct.price;
        final currency = package.storeProduct.currencyCode;
        final packageType = package.packageType.toString();

        AnalyticsService.instance.trackEventDetached(
          'Subscription Purchased',
          properties: {
            'product_id': productId,
            'package_type': packageType,
            'price': price,
            'currency_code': currency,
          },
        );

        // AppsFlyer predefined revenue event — drives partner payout reporting
        // and store-level ROAS dashboards. Sent alongside the generic analytics
        // event above so attribution dashboards receive the purchase.
        unawaited(
          AppsflyerService.instance.logSubscriptionPurchase(
            productId: productId,
            price: price,
            currency: currency,
            packageType: packageType,
          ),
        );
      } else if (result.wasCancelled) {
        // User cancelled - not an error, just reset loading state
        state = state.copyWith(isLoading: false);
      } else {
        // Actual error occurred
        state = state.copyWith(
          isLoading: false,
          error: result.errorMessage ?? 'Purchase failed',
        );
      }

      return result;
    } catch (e) {
      debugPrint('❌ Purchase exception: $e');
      state = state.copyWith(error: e.toString(), isLoading: false);
      return PurchaseAttemptResult.error(e.toString());
    }
  }

  Future<bool> restorePurchases() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final success = await _revenueCat.restorePurchases();
      state = state.copyWith(isSubscribed: success, isLoading: false);
      return success;
    } catch (e) {
      debugPrint('❌ Restore purchases error: $e');
      state = state.copyWith(error: e.toString(), isLoading: false);
      return false;
    }
  }

  /// Clear error state
  void clearError() {
    state = state.copyWith(error: null);
  }
}

class SubscriptionState {
  final bool isSubscribed;
  final bool isLoading;
  final List<Package> products;
  final String? error;
  final DateTime? expirationDate;
  final String? managementUrl;

  /// True if the subscription will auto-renew at the end of the billing period.
  /// False if user has cancelled (but may still have access until expirationDate).
  final bool willRenew;

  /// 'stripe' | 'apple' | 'google' | 'revenuecat' | null. On desktop this
  /// comes from the entitlement edge fn and decides where the billing-issue
  /// dialog sends the user: chessever.com/account for Stripe vs the store
  /// on their phone.
  final String? provider;

  /// True when the store / backend reports a failed payment but the
  /// entitlement is still honored (Stripe past_due / App Store / Play
  /// billing-retry window). Drives the billing-issue dialog so the user can
  /// update their card before access ends.
  final bool inBillingGracePeriod;

  /// The active plan's product id (store product, or the Stripe product on
  /// desktop and the web). Null when unknown.
  final String? productId;

  /// The web plan's billing interval on desktop and the web (`month`,
  /// `year`, `lifetime`). Null for store purchases and on mobile.
  final String? billingInterval;

  /// Inside a free trial, so [expirationDate] is the first payment, not a
  /// renewal. Desktop and the web only.
  final bool inTrial;

  SubscriptionState({
    this.isSubscribed = false,
    this.isLoading = false,
    this.products = const [],
    this.error,
    this.expirationDate,
    this.managementUrl,
    this.willRenew = true,
    this.provider,
    this.inBillingGracePeriod = false,
    this.productId,
    this.billingInterval,
    this.inTrial = false,
  });

  SubscriptionState copyWith({
    bool? isSubscribed,
    bool? isLoading,
    List<Package>? products,
    String? error,
    DateTime? expirationDate,
    String? managementUrl,
    bool? willRenew,
    String? provider,
    bool? inBillingGracePeriod,
    String? productId,
    String? billingInterval,
    bool? inTrial,
  }) {
    return SubscriptionState(
      isSubscribed: isSubscribed ?? this.isSubscribed,
      isLoading: isLoading ?? this.isLoading,
      products: products ?? this.products,
      error: error,
      expirationDate: expirationDate ?? this.expirationDate,
      managementUrl: managementUrl ?? this.managementUrl,
      willRenew: willRenew ?? this.willRenew,
      provider: provider ?? this.provider,
      inBillingGracePeriod: inBillingGracePeriod ?? this.inBillingGracePeriod,
      productId: productId ?? this.productId,
      billingInterval: billingInterval ?? this.billingInterval,
      inTrial: inTrial ?? this.inTrial,
    );
  }
}

class _PendingRedemption {
  _PendingRedemption({
    required this.source,
    required this.initiatedAt,
    this.code,
  });

  final String source;
  final String? code;
  final DateTime initiatedAt;
}
