import 'package:flutter/foundation.dart' show immutable;
import 'package:intl/intl.dart' show DateFormat;

import 'package:chessever/desktop/services/billing/desktop_billing_service.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';

/// The member's own plan, and what every plan card offers them.
///
/// One rule for every surface that sells Premium here: chessever.com/premium
/// (browser and desktop), the Mac App Store plans and the gift page. The
/// mobile app holds the same rule and the same wording ("Current plan",
/// "Manage subscription", "Switch to …", "Included in Lifetime", "Subscribed
/// via App Store / Google Play / web").
///
/// * A member's own plan is marked and can never be bought again.
/// * A member billed by another store than the one this surface sells
///   through gets no buy button: a second, parallel subscription would charge
///   them twice. They manage it where they bought it.
/// * A Lifetime owner needs no recurring plan.
/// * While the membership is unknown no plan is purchasable.
/// * A visitor, a free account and a reader inside a rewarded-ad grant (which
///   is not a membership) see the plans exactly as before.

/// Billing periods Premium is sold in, on any store.
enum PremiumPlanPeriod {
  monthly('Monthly'),
  threeMonth('3-month'),
  annual('Annual'),
  lifetime('Lifetime');

  const PremiumPlanPeriod(this.title);
  final String title;

  bool get recurring => this != lifetime;

  /// The Stripe checkout interval (`month`, `year`, `lifetime`); null for a
  /// period the website does not sell.
  String? get checkoutInterval => switch (this) {
    monthly => 'month',
    annual => 'year',
    lifetime => 'lifetime',
    threeMonth => null,
  };

  static PremiumPlanPeriod? fromInterval(String? interval) => switch (interval
      ?.trim()
      .toLowerCase()) {
    'month' || 'monthly' => monthly,
    'year' || 'annual' || 'yearly' => annual,
    'lifetime' => lifetime,
    'three_month' || '3_month' || 'quarter' => threeMonth,
    _ => null,
  };

  /// Reads a store product id (`mac_premium_monthly`, `…_annual`, …).
  /// Null when the id names no period; the caller then marks no card.
  static PremiumPlanPeriod? fromProductId(String? productId) {
    final id = productId?.trim().toLowerCase() ?? '';
    if (id.isEmpty) return null;
    if (id.contains('lifetime')) return lifetime;
    if (RegExp(r'(three|3)[_.-]?month|quarter').hasMatch(id)) return threeMonth;
    if (RegExp(r'annual|year').hasMatch(id)) return annual;
    if (id.contains('month')) return monthly;
    return null;
  }
}

/// Who bills a membership.
enum PremiumStore {
  web('web'),
  appStore('App Store'),
  googlePlay('Google Play'),
  phoneApp('the ChessEver phone app'),
  unknown('');

  const PremiumStore(this.name);
  final String name;

  static PremiumStore fromProvider(String? provider) => switch (provider) {
    'stripe' => web,
    'apple' => appStore,
    'google' => googlePlay,
    'revenuecat' => phoneApp,
    _ => unknown,
  };

  /// "Subscribed via App Store"; null when the store is not known.
  String? get subscribedVia => switch (this) {
    unknown => null,
    phoneApp => 'Subscribed in the ChessEver phone app',
    _ => 'Subscribed via $name',
  };
}

const String kAppStoreManageSubscriptionsUrl =
    'https://apps.apple.com/account/subscriptions';
const String kGooglePlayManageSubscriptionsUrl =
    'https://play.google.com/store/account/subscriptions';

/// Where a member manages billing: chessever.com/account (which opens the
/// Stripe customer portal), or the store's own subscriptions page. Null
/// when there is no page to send them to.
///
/// The Mac App Store edition never links to the website (App Review 3.1.1):
/// only an App Store member gets a link there.
Uri? premiumManageSubscriptionUri(
  PremiumStore store, {
  bool storeEdition = false,
}) => switch (store) {
  PremiumStore.appStore => Uri.parse(kAppStoreManageSubscriptionsUrl),
  _ when storeEdition => null,
  PremiumStore.web => Uri.https('chessever.com', '/account', {
    'source': 'premium_plans',
    'action': 'manage_subscription',
  }),
  PremiumStore.googlePlay => Uri.parse(kGooglePlayManageSubscriptionsUrl),
  PremiumStore.phoneApp || PremiumStore.unknown => null,
};

/// The member's current plan as far as the client can tell.
@immutable
class PremiumMembership {
  const PremiumMembership({
    required this.store,
    this.period,
    this.endsAt,
    this.willRenew = true,
    this.gift = false,
    this.inTrial = false,
    this.productId = '',
  });

  /// Reads a verified membership; null for anyone who is not a member.
  ///
  /// A web member's period is the entitlement's `interval`; a store member's
  /// comes from the product id. A claimed gift is a web year with no Stripe
  /// product: it never renews and has no subscription to change.
  static PremiumMembership? of(
    SubscriptionState state, {
    PremiumPlanPeriod? period,
  }) {
    if (!state.isSubscribed) return null;
    final store = PremiumStore.fromProvider(state.provider);
    final productId = state.productId ?? '';
    final known =
        period ??
        PremiumPlanPeriod.fromInterval(state.billingInterval) ??
        PremiumPlanPeriod.fromProductId(productId);
    final gift =
        store == PremiumStore.web &&
        known == PremiumPlanPeriod.annual &&
        productId.isEmpty &&
        state.billingInterval != null;
    return PremiumMembership(
      store: store,
      period: known,
      endsAt: known == PremiumPlanPeriod.lifetime ? null : state.expirationDate,
      willRenew:
          known != PremiumPlanPeriod.lifetime && !gift && state.willRenew,
      gift: gift,
      inTrial: state.inTrial,
      productId: productId,
    );
  }

  final PremiumStore store;
  final PremiumPlanPeriod? period;
  final DateTime? endsAt;
  final bool willRenew;
  final bool gift;

  /// [endsAt] is the end of a free trial.
  final bool inTrial;
  final String productId;

  bool get lifetime => period == PremiumPlanPeriod.lifetime;
}

/// What one plan card offers the reader.
enum PremiumPlanStatus {
  /// Not a member: the card sells as it always did.
  purchasable,

  /// The membership is still being read. Nothing is purchasable.
  checking,

  /// The membership could not be read. Offer to check again, never a sale.
  unverified,

  /// The member's own plan.
  current,

  /// A recurring plan a Lifetime owner does not need.
  includedInLifetime,

  /// Another plan on the store that bills the member, which changes it.
  switchTo,

  /// A plan the member's store bills, but this surface sells elsewhere.
  otherStore,

  /// Lifetime for a member whose recurring plan still renews: buying it now
  /// would charge them twice.
  renewalOn,

  /// A plan that cannot be bought until the current one ends (a gift year).
  afterCurrentPlan,

  /// A member whose plan this client cannot place.
  active,
}

@immutable
class PremiumPlanOffer {
  const PremiumPlanOffer._(
    this.status,
    this.label, {
    this.note,
    this.renewal,
    this.manage,
  });

  final PremiumPlanStatus status;

  /// The card's button.
  final String label;

  /// One line under the button, when the card needs to explain itself.
  final String? note;

  /// "Renews Jan 12" / "Ends Jan 12" on the member's own plan.
  final String? renewal;

  /// The Manage subscription link, when there is one to give.
  final Uri? manage;

  bool get isCurrent => status == PremiumPlanStatus.current;

  /// Whether the button does anything. [purchasable] buys, [switchTo] changes
  /// the plan on its store, [unverified] checks the membership again.
  bool get enabled => const {
    PremiumPlanStatus.purchasable,
    PremiumPlanStatus.switchTo,
    PremiumPlanStatus.unverified,
  }.contains(status);
}

const String kPremiumCurrentPlanLabel = 'Current plan';
const String kPremiumManageSubscriptionLabel = 'Manage subscription';
const String kPremiumIncludedInLifetimeLabel = 'Included in Lifetime';
const String kPremiumCheckingPlanLabel = 'Checking your plan…';

/// "Renews Jan 12" or "Ends Jan 12", and during a free trial "Free until
/// Jan 12, then your plan starts" (with the year when it is not this one).
String? premiumRenewalLine(PremiumMembership member, {required DateTime now}) {
  final ends = member.endsAt;
  if (ends == null || member.lifetime) return null;
  final local = ends.toLocal();
  final date = DateFormat(
    local.year == now.toLocal().year ? 'MMM d' : 'MMM d, y',
    'en_US',
  ).format(local);
  if (member.inTrial && member.willRenew) {
    return 'Free until $date, then your plan starts';
  }
  return member.willRenew ? 'Renews $date' : 'Ends $date';
}

/// The offer on [plan]'s card for the reader whose membership is
/// [subscription].
///
/// [sellingStore] is the store this surface buys through. [buyLabel] is the
/// card's label for a non-member, unchanged from before. [sameStore]
/// overrides the store comparison for a surface that can tell more (the Mac
/// App Store sees whether the member's product is one of its own).
PremiumPlanOffer premiumPlanOffer({
  required SubscriptionState subscription,
  required PremiumPlanPeriod plan,
  required PremiumStore sellingStore,
  required String buyLabel,
  required DateTime now,
  PremiumMembership? membership,
  bool? sameStore,
  bool storeEdition = false,
}) {
  final member = membership ?? PremiumMembership.of(subscription);
  if (member == null) {
    if (subscription.isLoading) {
      return const PremiumPlanOffer._(
        PremiumPlanStatus.checking,
        kPremiumCheckingPlanLabel,
      );
    }
    if (subscription.error != null) {
      return const PremiumPlanOffer._(
        PremiumPlanStatus.unverified,
        'Check your plan again',
        note:
            'Your membership could not be checked, so nothing can be bought '
            'right now.',
      );
    }
    return PremiumPlanOffer._(PremiumPlanStatus.purchasable, buyLabel);
  }

  // A claimed gift has no Stripe customer, so the billing portal answers it
  // with an error: there is nothing to manage.
  final manage =
      member.gift
          ? null
          : premiumManageSubscriptionUri(
            member.store,
            storeEdition: storeEdition,
          );
  // The Mac App Store edition names no other place that sells Premium.
  final elsewhere =
      storeEdition &&
      member.store != PremiumStore.appStore &&
      member.store != PremiumStore.unknown;
  final via = elsewhere ? 'Subscribed elsewhere' : member.store.subscribedVia;
  final manageThere =
      via == null || member.gift
          ? null
          : elsewhere
          ? 'Manage your subscription with the provider you used to subscribe.'
          : _manageThere(via);
  final here = sameStore ?? member.store == sellingStore;
  final renewal = premiumRenewalLine(member, now: now);

  if (member.period == plan) {
    return PremiumPlanOffer._(
      PremiumPlanStatus.current,
      kPremiumCurrentPlanLabel,
      renewal: renewal,
      note: here ? null : manageThere,
      // A Lifetime purchase has no subscription to manage.
      manage: member.lifetime ? null : manage,
    );
  }
  if (member.lifetime) {
    return const PremiumPlanOffer._(
      PremiumPlanStatus.includedInLifetime,
      kPremiumIncludedInLifetimeLabel,
    );
  }
  if (!here) {
    return PremiumPlanOffer._(
      via == null ? PremiumPlanStatus.active : PremiumPlanStatus.otherStore,
      via ?? 'Premium is active',
      note: manageThere,
      manage: manage,
    );
  }
  if (member.period == null) {
    return PremiumPlanOffer._(
      PremiumPlanStatus.active,
      'Premium is active',
      manage: manage,
    );
  }
  if (plan == PremiumPlanPeriod.lifetime) {
    if (!member.willRenew) {
      return const PremiumPlanOffer._(
        PremiumPlanStatus.purchasable,
        'Upgrade to Lifetime',
      );
    }
    return PremiumPlanOffer._(
      PremiumPlanStatus.renewalOn,
      'Upgrade to Lifetime',
      note:
          'Turn off renewal in Manage subscription first, so you aren’t '
          'charged twice.',
      manage: manage,
    );
  }
  if (member.gift) {
    return const PremiumPlanOffer._(
      PremiumPlanStatus.afterCurrentPlan,
      'Available when your plan ends',
    );
  }
  return PremiumPlanOffer._(
    PremiumPlanStatus.switchTo,
    'Switch to ${plan.title}',
    manage: manage,
  );
}

/// "You're subscribed via App Store, manage it there."
String _manageThere(String via) =>
    "You're subscribed${via.substring('Subscribed'.length)}, manage it there.";

/// Whether a website checkout for [interval] must be refused for this
/// membership, re-read from the server just before checkout.
///
/// Mirrors the checkout function's own rule (a member may only add
/// Lifetime), and is stricter: Lifetime is refused while a recurring plan
/// still renews or is billed by another store, so nobody pays twice.
bool premiumCheckoutBlocked(EntitlementSnapshot membership, String interval) {
  if (!membership.isActive) return false;
  if (interval != 'lifetime') return true;
  if (membership.interval == 'lifetime') return true;
  if (membership.provider != 'stripe') return true;
  final gift = membership.productId.isEmpty && membership.interval == 'year';
  return membership.willRenew && !gift;
}
