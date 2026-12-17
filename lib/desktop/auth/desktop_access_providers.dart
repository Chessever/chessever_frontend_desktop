/// Riverpod wrappers over the pure desktop access policy.
///
/// These are the extension points the feature surfaces plug into. The policy
/// itself stays in pure functions (`evaluateDesktopAccess`) so it can be
/// tested without a container.
library;

import 'dart:async';
import 'package:chessever/web/web_collection_reward.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/services/desktop_subscription_stub.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';

/// The raw Premium signal. Prefer [desktopAccessDecisionProvider] for a
/// specific request: this one knows nothing about provenance, quotas or the
/// offline grace.
final desktopPremiumAccessProvider = Provider<DesktopAccess>(
  (ref) => desktopPremiumAccess(ref.watch(subscriptionProvider)),
);

/// Browser tools may use a short ad pass without changing billing state.
final webToolAccessProvider = Provider<DesktopAccess>((ref) {
  final paid = ref.watch(desktopPremiumAccessProvider);
  if (kIsWeb &&
      (ref.watch(webRewardProvider)?.isAfter(DateTime.now()) ?? false)) {
    return DesktopAccess.allowed;
  }
  return paid;
});

/// Account, generation and offline verification for the current identity.
///
/// Usage counters are left unmeasured. A quota guard measures them with a
/// fresh COUNT at admission time and evaluates
/// `evaluateDesktopAccess(entitlement: snapshot.withUsage(...))`, then
/// re-reads this provider after the await and discards the result if the
/// account or generation moved.
final _membership = Provider<DesktopEntitlementSnapshot>((ref) {
  ref.watch(subscriptionProvider);
  final notifier = ref.watch(subscriptionProvider.notifier);
  if (notifier is DesktopSubscriptionNotifier) {
    return notifier.entitlementSnapshot;
  }
  return DesktopEntitlementSnapshot.guest;
});

final collectionRewardFlowProvider = Provider<CollectionRewardFlow?>((ref) {
  final identity = ref.watch(
    _membership.select((e) => (e.accountId, e.generation, e.isAnonymous)),
  );
  final id = identity.$1;
  if (id == null || identity.$3) return null;
  final flow = CollectionRewardFlow(id);
  ref.onDispose(flow.dispose);
  return flow;
});

/// Only this provider, never the tab's general tool timer, admits Collections.
final verifiedCollectionPassProvider = Provider<VerifiedWebPass?>((ref) {
  final expiry = ref.watch(webRewardProvider);
  if (expiry == null || !expiry.isAfter(DateTime.now())) return null;
  final pass = ref.watch(webRewardProvider.notifier).verified;
  return pass != null && pass.remaining > Duration.zero ? pass : null;
});

// In-memory only. Never persist an ad reward as a paid subscription.
final webRewardProvider = NotifierProvider<WebReward, DateTime?>(WebReward.new);

class WebReward extends Notifier<DateTime?> {
  Timer? _expiry;
  VerifiedWebPass? verified;

  @override
  DateTime? build() {
    ref.watch(
      _membership.select((e) => (e.accountId, e.generation, e.isAnonymous)),
    );
    verified = null;
    ref.onDispose(() => _expiry?.cancel());
    return null;
  }

  void grant([VerifiedWebPass? pass]) {
    final duration = pass?.remaining ?? const Duration(minutes: 10);
    if (duration <= Duration.zero) return;
    verified = pass;
    _expiry?.cancel();
    _expiry = Timer(duration, () {
      verified = null;
      state = null;
    });
    state = DateTime.now().add(duration);
  }
}

final desktopEntitlementProvider = Provider<DesktopEntitlementSnapshot>((ref) {
  final membership = ref.watch(_membership);
  if (!kIsWeb) return membership;
  final until = ref.watch(webRewardProvider);
  return until == null
      ? membership
      : membership.copyWith(webRewardUntil: until);
});

/// Reactive decision for one request context. Rebuilds whenever the
/// membership or identity changes, including at the exact expiry instant
/// (the subscription notifier publishes then).
///
/// Safe for rendering: evaluating a locked surface never opens a paywall.
/// Quota-bearing contexts resolve to `usageUnknown` here by design; see
/// [desktopEntitlementProvider] for how guards attach measured usage.
final desktopAccessDecisionProvider = Provider.autoDispose
    .family<DesktopAccessDecision, DesktopAccessContext>(
      (ref, context) => evaluateDesktopAccess(
        context: context,
        subscription: ref.watch(subscriptionProvider),
        entitlement: ref.watch(desktopEntitlementProvider),
      ),
    );
