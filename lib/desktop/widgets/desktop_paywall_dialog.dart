import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/web/rewarded_ad.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_analytics.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/auth/desktop_paywall_copy.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/services/billing/desktop_billing_service.dart';
import 'package:chessever/desktop/services/billing/site_premium_checkout.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/web/holiday_strip.dart';
import 'package:chessever/web/premium_attribution.dart';
import 'package:chessever/web/premium_plan_memory.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing_provider.dart';
import 'package:chessever/desktop/services/billing/desktop_trial_eligibility_provider.dart';
import 'package:chessever/desktop/services/desktop_subscription_stub.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/widgets/paywall/mac_app_store_plans.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/auth/auth_upgrade_sheet.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

/// One open paywall per window container. N simultaneous gate hits join it.
final Map<ProviderContainer, Future<bool>> _pendingDesktopPaywalls = {};

@visibleForTesting
int get debugPendingDesktopPaywallCount => _pendingDesktopPaywalls.length;

/// Test seam for the sign-in hand-off. Production calls the shared
/// `showAuthUpgradeSheet`, which opens desktop sign-in.
@visibleForTesting
Future<bool> Function(BuildContext context) debugDesktopPaywallSignIn =
    _sharedSignIn;

Future<bool> _sharedSignIn(BuildContext context) =>
    showAuthUpgradeSheet(context: context);

/// Presents a desktop access decision: pricing and checkout for
/// `premiumRequired` / `quotaExceeded`, sign-in for `accountRequired`, and
/// Retry (never pricing) for `checking` / `temporarilyUnavailable`.
///
/// Public entry point for every desktop gate (and for Botvinnik's
/// "See Premium").
///
/// * One dialog per [ProviderContainer]: concurrent calls share the first
///   call's future; later [resume]s are dropped.
/// * Resolves `true` only when a re-read of the live membership admits
///   [accessContext] (or, without one, Premium is verified active) for the
///   same account that started the flow. The dialog's own return value is
///   never trusted.
/// * [resume] runs at most once, after that verification, and only when its
///   `stillMatches` still holds. Nothing the caller had open (selection,
///   board position, draft, destination dialog) is touched.
Future<bool> showDesktopPaywall(
  BuildContext context,
  DesktopAccessDecision decision, {
  DesktopAccessContext? accessContext,
  DesktopAccessResume? resume,
  String surface = 'paywall',
}) {
  if (decision.isAllowed) return Future<bool>.value(true);
  if (decision.isStale) return Future<bool>.value(false);
  final container = ProviderScope.containerOf(context, listen: false);
  final pending = _pendingDesktopPaywalls[container];
  if (pending != null) return pending;
  final task = _presentPaywall(
    context,
    container,
    decision,
    accessContext: accessContext,
    resume: resume,
    surface: surface,
  );
  _pendingDesktopPaywalls[container] = task;
  return task.whenComplete(() {
    if (identical(_pendingDesktopPaywalls[container], task)) {
      _pendingDesktopPaywalls.remove(container);
    }
  });
}

/// Paywall for a caller that has no request context (the legacy shared
/// guards). Premium verified active resolves `true` without a dialog; an
/// unknown entitlement shows Retry, never pricing.
Future<bool> showDesktopPremiumPaywall(
  BuildContext context, {
  DesktopAccessDecision? decision,
  DesktopAccessContext? accessContext,
  String surface = 'legacy_premium_guard',
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  final live = readDesktopAccess(
    container.read,
    accessContext ?? _premiumProbe,
    allowWebReward: _rewardEligible(accessContext, decision?.reason),
  );
  if (live.isAllowed) return Future<bool>.value(true);
  final shown =
      decision ??
      (live.outcome == DesktopAccess.premiumRequired && accessContext == null
          ? const DesktopAccessDecision(
            DesktopAccess.premiumRequired,
            DesktopAccessReason.premiumPaidSource,
          )
          : live);
  return showDesktopPaywall(
    context,
    shown,
    accessContext: accessContext,
    surface: surface,
  );
}

/// Published collections require a server-recognized entitlement. A local
/// web pass cannot confirm a purchase, a member price or a protected read.
Future<bool> showCollectionMembershipPaywall(
  BuildContext context, {
  required String surface,
  bool isWebApp = kIsWeb,
  bool allowVerifiedReward = false,
}) async {
  if (!isWebApp) return showDesktopPremiumPaywall(context, surface: surface);
  final container = ProviderScope.containerOf(context, listen: false);
  bool admitted() =>
      container.read(desktopPremiumAccessProvider) == DesktopAccess.allowed ||
      (allowVerifiedReward &&
          container.read(verifiedCollectionPassProvider) != null);
  if (admitted()) return true;
  final allowed = await showDesktopPaywall(
    context,
    DesktopAccessDecision(
      DesktopAccess.premiumRequired,
      allowVerifiedReward
          ? DesktopAccessReason.premiumCollectionRead
          : DesktopAccessReason.premiumCollectionMembership,
    ),
    surface: surface,
  );
  // A concurrent request can share an already-open, ad-eligible dialog.
  return allowed && admitted();
}

/// Mutable facts one paywall session collects while it is open.
class _PaywallSession {
  _PaywallSession(this.account);

  /// The account the flow is bound to. A guest who signs in inside the flow
  /// rebinds it to the new permanent account; any OTHER change voids resume.
  String? account;
}

Future<bool> _presentPaywall(
  BuildContext context,
  ProviderContainer container,
  DesktopAccessDecision decision, {
  DesktopAccessContext? accessContext,
  DesktopAccessResume? resume,
  required String surface,
}) async {
  DesktopAccessAnalytics.gateShown(
    decision,
    context: accessContext,
    surface: surface,
  );
  final session = _PaywallSession(
    container.read(desktopEntitlementProvider).accountId,
  );
  await showDesktopModal<void>(
    context,
    maxWidth: kIsWeb || !isMacAppStore ? WebPremiumPaywall.maxWidth : 480,
    maxHeight:
        (kIsWeb || !isMacAppStore)
            ? WebPremiumPaywall.maxHeight(MediaQuery.sizeOf(context).height)
            : null,
    shape:
        (kIsWeb || !isMacAppStore)
            ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))
            : null,
    builder:
        (_) => DesktopPaywallView(
          decision: decision,
          accessContext: accessContext,
          surface: surface,
          onAccountBound: (account) => session.account = account,
        ),
  );
  final verified = desktopPaywallVerified(
    container.read,
    accessContext: accessContext,
    account: session.account,
    reason: decision.reason,
  );
  if (!verified) return false;
  if (resume != null && (resume.stillMatches?.call() ?? true)) {
    DesktopAccessAnalytics.continuationResumed(
      decision,
      context: accessContext,
      surface: surface,
    );
    await resume.run();
  }
  return true;
}

/// A request that only Premium satisfies, used to ask "is Premium verified
/// active?" through the single evaluator (offline grace included).
const DesktopAccessContext _premiumProbe = DesktopAccessContext(
  feature: DesktopFeature.gamebase,
  action: DesktopAction.openContent,
  origin: DesktopDiscoveryOrigin.gamebase,
);

bool _rewardEligible(
  DesktopAccessContext? context,
  DesktopAccessReason? reason,
) =>
    permitsWebReward(context) &&
    !const {
      DesktopAccessReason.premiumCollectionMembership,
      DesktopAccessReason.premiumRepertoireEntries,
      DesktopAccessReason.premiumTobyPrediction,
      DesktopAccessReason.premiumBotvinnikAllowance,
      DesktopAccessReason.quotaFavoritePlayers,
      DesktopAccessReason.quotaCloudDatabases,
      DesktopAccessReason.quotaCloudSavedGames,
      DesktopAccessReason.quotaPrepOwnAccounts,
      DesktopAccessReason.quotaPrepOpponents,
    }.contains(reason);

/// Whether the live membership admits [accessContext] for [account].
///
/// Purchase and quota requests are verified as "Premium is active", because a
/// quota context without measured usage cannot be re-evaluated here and a
/// purchase context only proves an account exists.
bool desktopPaywallVerified(
  DesktopProviderRead read, {
  DesktopAccessContext? accessContext,
  required String? account,
  DesktopAccessReason? reason,
}) {
  final entitlement = read(desktopEntitlementProvider);
  if (entitlement.accountId != account) return false;
  if (reason == DesktopAccessReason.premiumCollectionRead) {
    return read(desktopPremiumAccessProvider) == DesktopAccess.allowed ||
        read(verifiedCollectionPassProvider)?.tokenFor(account) != null;
  }
  if (reason == DesktopAccessReason.premiumCollectionMembership) {
    return read(desktopPremiumAccessProvider) == DesktopAccess.allowed;
  }
  final probe =
      accessContext == null ||
              accessContext.feature == DesktopFeature.purchase ||
              accessContext.effectiveQuota != DesktopQuota.none
          ? _premiumProbe
          : accessContext.copyWith(
            entitlementGeneration: desktopUnassertedGeneration,
          );
  return evaluateDesktopAccess(
    context: probe,
    subscription: read(subscriptionProvider),
    entitlement: entitlement,
    allowWebReward: _rewardEligible(accessContext, reason),
  ).isAllowed;
}

enum _PaywallPhase { idle, openingCheckout, awaitingCheckout, refreshing }

/// The paywall body. Content is fully visible at rest; nothing waits on an
/// entrance animation.
class DesktopPaywallView extends ConsumerStatefulWidget {
  const DesktopPaywallView({
    super.key,
    required this.decision,
    this.accessContext,
    this.surface = 'paywall',
    this.onAccountBound,
  });

  final DesktopAccessDecision decision;
  final DesktopAccessContext? accessContext;
  final String surface;
  final ValueChanged<String?>? onAccountBound;

  bool get permitsAdOffer => _rewardEligible(accessContext, decision.reason);

  @override
  ConsumerState<DesktopPaywallView> createState() => _DesktopPaywallViewState();
}

class _DesktopPaywallViewState extends ConsumerState<DesktopPaywallView> {
  String _interval = 'year';
  _PaywallPhase _phase = _PaywallPhase.idle;
  bool _needsSignIn = false;
  bool _closing = false;
  String? _error;

  /// A created Checkout Session held back because the trial it was sold
  /// with turned out not to be granted. Same shape as the website's
  /// pending checkout: the session exists in Stripe either way, and
  /// declining just never opens it.
  DesktopCheckoutSession? _pendingTrialCheckout;
  StreamSubscription<EntitlementSnapshot>? _pollSub;

  @override
  void initState() {
    super.initState();
    WebEvent.paywallView.track(WebPlacement.premium);
    _needsSignIn = widget.decision.outcome == DesktopAccess.accountRequired;
  }

  @override
  void dispose() {
    unawaited(_pollSub?.cancel());
    super.dispose();
  }

  bool _requestingReward = false;
  String? _rewardMessage;

  Future<void> _watchAd() async {
    if (_requestingReward || _phase != _PaywallPhase.idle) return;
    final initial = ref.read(desktopEntitlementProvider);
    if (!initial.hasPermanentAccount) return _signIn();
    final container = ProviderScope.containerOf(context, listen: false);
    bool sameViewer() {
      final current = container.read(desktopEntitlementProvider);
      return current.accountId == initial.accountId &&
          current.generation == initial.generation &&
          current.isAnonymous == initial.isAnonymous;
    }

    setState(() {
      _requestingReward = true;
      _rewardMessage = null;
    });
    var result = 'unavailable';
    try {
      final flow = container.read(collectionRewardFlowProvider);
      bool eligible() =>
          mounted &&
          !_closing &&
          _phase == _PaywallPhase.idle &&
          ModalRoute.of(context)?.isCurrent == true &&
          sameViewer() &&
          flow?.hasSignedInSession == true;
      if (flow != null && flow.hasSignedInSession) {
        result = await flow.unlock(
          current: sameViewer,
          grantLocalTool:
              widget.decision.reason ==
                      DesktopAccessReason.premiumCollectionRead
                  ? null
                  : () => container.read(webRewardProvider.notifier).grant(),
          present:
              (prepare) => watchWebReward(eligible, () {}, prepare: prepare),
          onPending: () {
            if (mounted) {
              setState(() => _rewardMessage = 'Confirming your reward…');
            }
          },
          activate: (pass) {
            if (sameViewer()) {
              container.read(webRewardProvider.notifier).grant(pass);
            }
          },
        );
      }
    } catch (_) {
      // Blocked scripts and unsupported browsers must leave checkout usable.
    }
    if (!mounted) return;
    setState(() {
      _requestingReward = false;
      _rewardMessage = switch (result) {
        'blocked' =>
          'Ads appear to be blocked. Pause your ad blocker for ChessEver, then reload and try again.',
        'load_failed' =>
          'The ad couldn’t load. Check your connection. If you use an ad blocker, pause it for ChessEver and reload.',
        'offline' => 'You’re offline. Reconnect and try again.',
        'pending' =>
          'Waiting for confirmation. Check again without watching another ad.',
        'expired' => 'This reward has expired.',
        'unconfirmed' => 'The ad closed without a confirmed reward.',
        'closed' => 'Ad closed. No reward earned.',
        'earned' => null,
        _ => 'No ad available right now. Try again later.',
      };
    });
  }

  bool get _targetsPremium {
    final context = widget.accessContext;
    return context == null ||
        context.feature == DesktopFeature.purchase ||
        widget.decision.outcome == DesktopAccess.quotaExceeded ||
        context.effectiveQuota != DesktopQuota.none;
  }

  /// The decision the dialog shows right now: the caller's specific decision,
  /// replaced by a live read when the membership moves.
  DesktopAccessDecision _live(
    SubscriptionState subscription,
    DesktopEntitlementSnapshot entitlement,
  ) {
    final context = widget.accessContext;
    final initial = widget.decision;
    if (initial.reason == DesktopAccessReason.premiumCollectionRead &&
        ref
                .watch(verifiedCollectionPassProvider)
                ?.tokenFor(entitlement.accountId) !=
            null) {
      return const DesktopAccessDecision(
        DesktopAccess.allowed,
        DesktopAccessReason.allowedWebReward,
      );
    }
    if (initial.reason == DesktopAccessReason.premiumCollectionMembership ||
        initial.reason == DesktopAccessReason.premiumCollectionRead) {
      final access = desktopPremiumAccess(subscription);
      return switch (access) {
        DesktopAccess.allowed => const DesktopAccessDecision(
          DesktopAccess.allowed,
          DesktopAccessReason.allowedPremium,
        ),
        DesktopAccess.checking => const DesktopAccessDecision(
          DesktopAccess.checking,
          DesktopAccessReason.entitlementChecking,
        ),
        DesktopAccess.temporarilyUnavailable => const DesktopAccessDecision(
          DesktopAccess.temporarilyUnavailable,
          DesktopAccessReason.entitlementUnknown,
        ),
        _ => initial,
      };
    }
    if (!_targetsPremium && context != null) {
      final live = evaluateDesktopAccess(
        context: context.copyWith(
          entitlementGeneration: desktopUnassertedGeneration,
        ),
        subscription: subscription,
        entitlement: entitlement,
        allowWebReward: widget.permitsAdOffer,
      );
      return live.outcome == DesktopAccess.accountRequired ? initial : live;
    }
    final premium = evaluateDesktopAccess(
      context: _premiumProbe,
      allowWebReward: _rewardEligible(context, initial.reason),
      subscription: subscription,
      entitlement: entitlement,
    );
    if (premium.isAllowed) return premium;
    if (premium.outcome == DesktopAccess.temporarilyUnavailable &&
        initial.outcome != DesktopAccess.quotaExceeded) {
      return premium;
    }
    if (initial.outcome == DesktopAccess.checking ||
        initial.outcome == DesktopAccess.temporarilyUnavailable) {
      return premium.outcome == DesktopAccess.premiumRequired
          ? DesktopAccessDecision(
            DesktopAccess.premiumRequired,
            context == null
                ? DesktopAccessReason.premiumPaidSource
                : initial.reason,
          )
          : premium;
    }
    return initial;
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  Future<void> _refresh() async {
    setState(() {
      _phase = _PaywallPhase.refreshing;
      _error = null;
    });
    try {
      await DesktopSubscriptionNotifier.current?.refreshFromBackend(
        forceSessionRefresh: true,
      );
    } catch (_) {
      DesktopAccessAnalytics.operationalError(
        widget.decision,
        context: widget.accessContext,
        surface: widget.surface,
        stage: 'refresh',
      );
      if (mounted) {
        setState(() => _error = 'Could not reach ChessEver. Try again.');
      }
    } finally {
      if (mounted && _phase == _PaywallPhase.refreshing) {
        setState(() => _phase = _PaywallPhase.idle);
      }
    }
  }

  Future<void> _signIn() async {
    final signedIn = await debugDesktopPaywallSignIn(context);
    if (!mounted) return;
    final entitlement = ref.read(desktopEntitlementProvider);
    if (signedIn || entitlement.hasPermanentAccount) {
      widget.onAccountBound?.call(entitlement.accountId);
      setState(() => _needsSignIn = false);
    }
  }

  /// A signed-in reader goes straight to the checkout the Premium page opens.
  /// Signing in can reload the tab, which would lose this dialog, so everyone
  /// else continues on the Premium page with the same plan selected.
  Future<void> _buyInBrowser(SitePremiumCheckout checkout) async {
    final account = checkout.accountId;
    if (account == null) return _openPlansInApp();
    setState(() {
      _phase = _PaywallPhase.openingCheckout;
      _error = null;
    });
    WebEvent.premiumClick.track(WebPlacement.premium);
    DesktopAccessAnalytics.upgradeStarted(
      widget.decision,
      context: widget.accessContext,
      surface: widget.surface,
      interval: _interval,
    );
    try {
      await openSitePremiumCheckout(
        checkout: checkout,
        account: account,
        interval: _interval,
        prices: ref.read(sitePremiumPricesProvider).valueOrNull,
        now: ref.read(sitePremiumClockProvider)(),
        stillHere: () => mounted && !_closing,
      );
    } catch (error) {
      clearPendingPremiumPlan();
      WebEvent.checkoutError.track(WebPlacement.premium);
      DesktopAccessAnalytics.operationalError(
        widget.decision,
        context: widget.accessContext,
        surface: widget.surface,
        stage: 'checkout_open',
      );
      if (mounted) {
        _error =
            error is PremiumCheckoutProblem
                ? error.message
                : PremiumCheckoutProblem.unavailable.message;
      }
    } finally {
      if (mounted) setState(() => _phase = _PaywallPhase.idle);
    }
  }

  void _openPlansInApp() {
    WebEvent.premiumClick.track(WebPlacement.premium);
    DesktopAccessAnalytics.upgradeStarted(
      widget.decision,
      context: widget.accessContext,
      surface: widget.surface,
      interval: _interval,
    );
    rememberPendingPremiumPlan(_interval);
    final container = ProviderScope.containerOf(context, listen: false);
    container.read(requestedPremiumPlanProvider.notifier).state = _interval;
    _close();
    unawaited(openDesktopWebLocation(SitePage.premium.webAppUri, container));
  }

  Future<void> _purchase(DesktopResolvedPricing? pricing) async {
    // Purchasing is itself a request: it needs a permanent account.
    final purchase = readDesktopAccess(
      ref.read,
      const DesktopAccessContext(
        feature: DesktopFeature.purchase,
        action: DesktopAction.create,
        origin: DesktopDiscoveryOrigin.broadcast,
      ),
    );
    if (purchase.outcome == DesktopAccess.accountRequired) {
      setState(() => _needsSignIn = true);
      return;
    }
    if (pricing == null) {
      setState(() => _error = 'Prices are still loading. Try again.');
      return;
    }
    widget.onAccountBound?.call(ref.read(desktopEntitlementProvider).accountId);
    setState(() {
      _phase = _PaywallPhase.openingCheckout;
      _error = null;
    });
    DesktopAccessAnalytics.upgradeStarted(
      widget.decision,
      context: widget.accessContext,
      surface: widget.surface,
      interval: _interval,
    );
    // Whether THIS purchase was sold as a trial, read before the round trip.
    final soldAsTrial = DesktopPricing.offersTrial(
      ref.read(desktopTrialEligibilityOverrideProvider) ??
          ref.read(desktopTrialEligibilityProvider).valueOrNull,
    );
    final DesktopCheckoutSession created;
    try {
      created = await DesktopBillingService.instance.createCheckoutSession(
        tier: pricing.pricing.tier,
        interval: _interval,
      );
    } catch (_) {
      DesktopAccessAnalytics.operationalError(
        widget.decision,
        context: widget.accessContext,
        surface: widget.surface,
        stage: 'checkout_open',
      );
      if (mounted) {
        setState(() {
          _phase = _PaywallPhase.idle;
          _error = 'Checkout could not be opened. Try again.';
        });
      }
      return;
    }
    if (!mounted) return;
    // We promised a trial and Stripe is not giving one: either this person
    // has already had theirs, or an eligibility read failed and fell
    // closed. Opening the browser anyway would charge someone who clicked a
    // button that said "free", so stop and let them choose — the same stop
    // chessever.com/premium makes. The columns above re-render without the
    // trial first, so the notice explains a change already on screen.
    if (soldAsTrial && created.trialDays == 0) {
      ref.read(desktopTrialEligibilityOverrideProvider.notifier).state = false;
      setState(() {
        _phase = _PaywallPhase.idle;
        _pendingTrialCheckout = created;
      });
      return;
    }
    await _openSessionAndPoll(created);
  }

  /// Opens a created session in the browser and watches for the purchase.
  Future<void> _openSessionAndPoll(DesktopCheckoutSession created) async {
    try {
      await DesktopBillingService.instance.launchCheckoutUrl(created.url);
    } catch (_) {
      DesktopAccessAnalytics.operationalError(
        widget.decision,
        context: widget.accessContext,
        surface: widget.surface,
        stage: 'checkout_open',
      );
      if (mounted) {
        setState(() {
          _phase = _PaywallPhase.idle;
          _error = 'Checkout could not be opened. Try again.';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _phase = _PaywallPhase.awaitingCheckout;
      _pendingTrialCheckout = null;
    });
    await _pollSub?.cancel();
    _pollSub = DesktopBillingService.instance
        .pollAfterCheckout(created.authToken)
        .listen(
          (entry) {
            // The poll is a hint, not proof. Re-read the notifier; the live
            // decision closes the dialog once IT says Premium is active.
            if (entry.isActive) unawaited(_refresh());
          },
          onError: (Object _) {
            DesktopAccessAnalytics.operationalError(
              widget.decision,
              context: widget.accessContext,
              surface: widget.surface,
              stage: 'checkout_poll',
            );
          },
        );
  }

  Future<void> _confirmPendingTrialCheckout() async {
    final pending = _pendingTrialCheckout;
    if (pending == null || _phase != _PaywallPhase.idle) return;
    setState(() => _phase = _PaywallPhase.openingCheckout);
    await _openSessionAndPoll(pending);
  }

  @override
  Widget build(BuildContext context) {
    final subscription = ref.watch(subscriptionProvider);
    final entitlement = ref.watch(desktopEntitlementProvider);
    final live = _live(subscription, entitlement);
    if (live.isAllowed) _close();

    final showSignIn =
        !live.isAllowed &&
        (_needsSignIn || live.outcome == DesktopAccess.accountRequired);
    final shown =
        showSignIn
            ? const DesktopAccessDecision(
              DesktopAccess.accountRequired,
              DesktopAccessReason.accountRequiredForPurchase,
            )
            : live;
    final copy = desktopPaywallCopyFor(
      widget.decision.outcome == DesktopAccess.accountRequired && showSignIn
          ? widget.decision
          : shown,
      context: widget.accessContext,
    );

    if ((kIsWeb || !isMacAppStore) &&
        (shown.outcome == DesktopAccess.premiumRequired ||
            shown.outcome == DesktopAccess.quotaExceeded)) {
      final general =
          copy.planTitle == null && copy.title == 'Choose your plan';
      final scene = PaywallScene.of(
        shown.reason,
        widget.accessContext,
        ownCountry: ref.watch(temporaryCountryProvider) == null,
      );
      final (headline, emphasis) =
          scene.title ??
          // A plan overview names no feature to lead with.
          (general
              ? ('Every tool,', 'one plan.')
              : ('${copy.planTitle ?? copy.title},', 'and a lot more.'));
      return WebPremiumPaywall(
        headline: headline,
        emphasis: emphasis,
        scene: scene,
        country:
            scene.subject == PaywallSubject.flag
                ? ref.watch(effectiveCountryProvider).valueOrNull?.countryCode
                : null,
        players:
            scene.subject == PaywallSubject.lineup
                ? ref.watch(favoritePlayersProviderNew).valueOrNull ?? const []
                : const [],
        capacity: copy.capacityLine,
        detail: scene.line ?? copy.planDetail,
        reason: shown.reason,
        footer: _pricingFooter(),
        children: [
          ..._pricingBody(),
          // Beside the button that failed, not below everything else.
          if (_error != null) ...[
            const SizedBox(height: 10),
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.error,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ],
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: DesktopScrollHost(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 20, 16, 24),
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(title: copy.title),
                if (copy.body.isNotEmpty) const SizedBox(height: 8),
                if (shown.outcome == DesktopAccess.checking)
                  // The progress row carries the body line; the title already
                  // names what is being checked.
                  _Progress(label: copy.body)
                else if (copy.body.isNotEmpty)
                  Text(
                    copy.body,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                if (copy.capacityLine != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    copy.capacityLine!,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
                if (shown.outcome != DesktopAccess.checking) ...[
                  const SizedBox(height: 20),
                  ..._bodyFor(shown),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: context.chessColors.error,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _adOffer(DesktopEntitlementSnapshot entitlement) {
    if (!entitlement.hasPermanentAccount) {
      return WebPremiumAdOffer(
        label: 'Sign in to watch an ad',
        message: '10 free minutes. Ends if you reload the page.',
        onPress: _signIn,
      );
    }
    return WebPremiumAdOffer(
      label:
          _requestingReward
              ? (_rewardMessage == null ? 'Loading ad…' : 'Checking reward…')
              : ref.read(collectionRewardFlowProvider)?.pending == true
              ? 'Check reward'
              : 'Watch an ad for 10 free minutes',
      busy: _requestingReward,
      message: _rewardMessage,
      onPress: _requestingReward ? null : _watchAd,
    );
  }

  List<Widget> _bodyFor(DesktopAccessDecision shown) {
    switch (shown.outcome) {
      case DesktopAccess.allowed:
      case DesktopAccess.checking:
        return const [];
      case DesktopAccess.temporarilyUnavailable:
        return [
          Align(
            alignment: Alignment.centerLeft,
            child: DesktopDialogButton(
              label: _phase == _PaywallPhase.refreshing ? 'Retrying' : 'Retry',
              tone: DesktopDialogButtonTone.primary,
              icon: Icons.refresh_rounded,
              onPress: _phase == _PaywallPhase.refreshing ? null : _refresh,
            ),
          ),
        ];
      case DesktopAccess.accountRequired:
        return [
          Align(
            alignment: Alignment.centerLeft,
            child: DesktopDialogButton(
              label: 'Sign in',
              tone: DesktopDialogButtonTone.primary,
              icon: Icons.login_rounded,
              onPress: _signIn,
            ),
          ),
        ];
      case DesktopAccess.premiumRequired:
      case DesktopAccess.quotaExceeded:
        return [..._pricingBody(), ..._pricingFooter()];
    }
  }

  List<Widget> _pricingBody() {
    if (!kIsWeb && isMacAppStore) {
      return [MacAppStorePlans(onAccountBound: widget.onAccountBound)];
    }
    final pricingState = ref.watch(desktopPricingProvider);
    final pricing = pricingState.valueOrNull;
    final showsTrial = DesktopPricing.offersTrial(
      effectiveTrialEligibility(ref),
    );
    if (_phase == _PaywallPhase.awaitingCheckout) {
      return [
        const _Progress(
          label: 'Finish checkout in your browser. This updates on its own.',
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: DesktopDialogButton(
            label: 'I have paid, refresh',
            tone: DesktopDialogButtonTone.primary,
            icon: Icons.refresh_rounded,
            onPress: _phase == _PaywallPhase.refreshing ? null : _refresh,
          ),
        ),
      ];
    }
    final pendingTrial = _pendingTrialCheckout;
    final checkout = ref.watch(sitePremiumCheckoutProvider);
    final idle = _phase == _PaywallPhase.idle && pendingTrial == null;
    // The browser sells at the website's own regional quote. A desktop build
    // opens its own checkout, which takes no sale code, so it never quotes
    // the sale.
    final sitePrices =
        checkout == null ? null : ref.watch(sitePremiumPricesProvider);
    final sale =
        checkout != null &&
        HolidayPhase.at(ref.watch(sitePremiumClockProvider)()) ==
            HolidayPhase.sale &&
        !readPremiumAttribution().forPlan(_interval).hasPromo;
    final enterCode = sale && !ref.watch(saleAppliedAtCheckoutProvider);
    final tier =
        checkout == null ? pricing?.pricing : sitePrices!.valueOrNull?.pricing;
    final currency = checkout == null ? pricing?.currencyCode ?? 'USD' : 'USD';
    PremiumQuote quote(String interval, double amount) => PremiumQuote(
      interval: interval,
      regular: amount,
      sale: sale,
      money: (value) => DesktopPricing.formatAmount(value, currency),
    );
    final quotes =
        tier == null
            ? null
            : (
              month: quote('month', tier.monthlyAmount),
              year: quote('year', tier.annualAmount),
            );
    final selected = _interval == 'year' ? quotes?.year : quotes?.month;
    final plan = _interval == 'year' ? 'Annual' : 'Monthly';
    // The website's checkout prices the plan itself and Stripe shows the
    // amount before payment, so a slow quote never blocks it there.
    final canCheckout = idle && (checkout != null || pricing != null);
    final tone = PremiumTone.of(context);
    return [
      WebPremiumPlans(
        quotes: quotes,
        interval: _interval,
        sale: sale,
        savings: tier?.annualSavingsPercent ?? 0,
        trialNote:
            showsTrial && DesktopPricing.trialDays > 0
                ? '${DesktopPricing.trialDays} days free before your first payment.'
                : null,
        unpriced:
            sitePrices?.hasError == true && !sitePrices!.isLoading
                ? _PriceProblem(
                  onRetry: () => ref.invalidate(sitePremiumPricesProvider),
                )
                : null,
        onChanged:
            idle
                ? (interval) {
                  WebEvent.planSelect.track(WebPlacement.premium);
                  setState(() => _interval = interval);
                }
                : null,
      ),
      const SizedBox(height: 18),
      if (enterCode && quotes != null) ...[
        PremiumSaleCode(tone: tone),
        const SizedBox(height: 10),
      ],
      if (checkout == null && pricing == null && pricingState.hasError) ...[
        DesktopDialogButton(
          label: 'Could not load prices. Retry',
          fillWidth: true,
          onPress: () => ref.invalidate(desktopPricingProvider),
        ),
        const SizedBox(height: 10),
      ],
      WebPremiumCheckoutButton(
        tone: tone,
        label:
            _phase == _PaywallPhase.openingCheckout
                ? 'Opening checkout'
                : checkout == null && pricing == null
                ? 'Loading prices'
                // Never name an amount the payment page would not open with.
                : selected == null || enterCode
                ? 'Get $plan'
                : 'Get $plan for ${selected.price}',
        onPress:
            !canCheckout
                ? null
                : checkout != null
                ? () => _buyInBrowser(checkout)
                : () => _purchase(pricing),
      ),
      const SizedBox(height: 10),
      PremiumTerms(selected?.terms ?? 'Cancel anytime.', tone: tone),
      if (checkout != null &&
          _phase == _PaywallPhase.idle &&
          widget.permitsAdOffer)
        _adOffer(ref.watch(desktopEntitlementProvider)),
    ];
  }

  /// What follows the offer: proof and membership help.
  List<Widget> _pricingFooter() {
    if ((!kIsWeb && isMacAppStore) ||
        _phase == _PaywallPhase.awaitingCheckout) {
      return const [];
    }
    final tone = PremiumTone.of(context);
    final pendingTrial = _pendingTrialCheckout;
    final visitor = ref.watch(webVisitorProvider);
    return [
      PremiumStoreRatings(
        tone: tone,
        padding: const EdgeInsets.only(top: 18, bottom: 2),
      ),
      const SizedBox(height: 6),
      WebPremiumRefresh(
        refreshing: _phase == _PaywallPhase.refreshing,
        // A browser visitor has no membership to refresh. Signing in binds
        // the flow to the account, and a Premium account closes the dialog
        // and resumes the action that opened it.
        signIn: visitor,
        onPress:
            _phase == _PaywallPhase.idle
                ? (visitor ? _signIn : _refresh)
                : null,
      ),
      if (pendingTrial != null) ...[
        const SizedBox(height: 16),
        _PendingTrialConfirm(
          busy: _phase != _PaywallPhase.idle,
          onConfirm: _confirmPendingTrialCheckout,
          onDismiss: () => setState(() => _pendingTrialCheckout = null),
        ),
      ],
    ];
  }
}

/// The website's regional price did not load. Checkout still works: Stripe
/// shows the exact amount before payment.
class _PriceProblem extends StatelessWidget {
  const _PriceProblem({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 8,
    children: [
      Text(
        'Couldn’t load your local price. Checkout shows it before you pay.',
        style: TextStyle(
          color: context.chessColors.secondary,
          fontSize: 14,
          height: 1.45,
        ),
      ),
      DesktopDialogButton(label: 'Retry', onPress: onRetry),
    ],
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              title,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 18,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        DesktopDialogIconButton(
          icon: Icons.close_rounded,
          tooltip: 'Close',
          onPress: () => Navigator.of(context).maybePop(),
        ),
      ],
    );
  }
}

/// The withheld-trial stop: same copy as chessever.com/premium's pending
/// checkout. The plan columns above have already re-rendered without the
/// trial, so this explains a change the user can see.
class _PendingTrialConfirm extends StatelessWidget {
  const _PendingTrialConfirm({
    required this.busy,
    required this.onConfirm,
    required this.onDismiss,
  });

  final bool busy;
  final VoidCallback onConfirm;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.chessColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            "You've already used your free trial",
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Continuing starts your subscription today at the price shown above.',
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 12.5,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              DesktopDialogButton(
                label: busy ? 'Opening checkout' : 'Continue to checkout',
                tone: DesktopDialogButtonTone.primary,
                onPress: busy ? null : onConfirm,
              ),
              DesktopDialogButton(
                label: 'Not now',
                tone: DesktopDialogButtonTone.ghost,
                onPress: busy ? null : onDismiss,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 14,
          height: 14,
          child: DesktopSpinner(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
            backgroundColor: context.chessColors.divider,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 13,
            ),
          ),
        ),
      ],
    );
  }
}

/// A locked placeholder a surface renders INSTEAD of loading gated content.
///
/// Rendering it never opens a paywall and starts no fetch. Its one button is
/// an explicit action: pricing for a known denial, Retry for an unknown
/// entitlement, nothing while membership is still loading.
class DesktopAccessLockedSurface extends ConsumerWidget {
  const DesktopAccessLockedSurface({
    super.key,
    required this.decision,
    this.accessContext,
    this.surface = 'locked_surface',
    this.resume,
  });

  final DesktopAccessDecision decision;
  final DesktopAccessContext? accessContext;
  final String surface;
  final DesktopAccessResume? resume;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copy = desktopPaywallCopyFor(decision, context: accessContext);
    final Widget? action = switch (decision.outcome) {
      DesktopAccess.allowed || DesktopAccess.checking => null,
      DesktopAccess.temporarilyUnavailable => DesktopDialogButton(
        label: 'Retry',
        tone: DesktopDialogButtonTone.primary,
        icon: Icons.refresh_rounded,
        onPress:
            () => unawaited(
              DesktopSubscriptionNotifier.current?.refreshFromBackend(
                forceSessionRefresh: true,
              ),
            ),
      ),
      _ => DesktopDialogButton(
        label:
            decision.outcome == DesktopAccess.accountRequired
                ? 'Sign in'
                : 'See Premium',
        tone: DesktopDialogButtonTone.primary,
        onPress:
            () => unawaited(
              showDesktopPaywall(
                context,
                decision,
                accessContext: accessContext,
                resume: resume,
                surface: surface,
              ),
            ),
      ),
    };
    return Center(
      child: DesktopScrollHost(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  copy.title,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
                if (copy.body.isNotEmpty) const SizedBox(height: 8),
                if (decision.outcome == DesktopAccess.checking)
                  // The progress row carries the body line; the title already
                  // names what is being checked.
                  _Progress(label: copy.body)
                else if (copy.body.isNotEmpty)
                  Text(
                    copy.body,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                if (copy.capacityLine != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    copy.capacityLine!,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
                if (action != null) ...[const SizedBox(height: 16), action],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Registers this window's paywall presenter for its container. Place it
/// inside the `MaterialApp.builder` of every desktop window root.
class DesktopPaywallHost extends ConsumerStatefulWidget {
  const DesktopPaywallHost({
    super.key,
    required this.navigatorKey,
    required this.child,
    this.isWebApp = kIsWeb,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  final bool isWebApp;

  @override
  ConsumerState<DesktopPaywallHost> createState() => _DesktopPaywallHostState();
}

class _DesktopPaywallHostState extends ConsumerState<DesktopPaywallHost> {
  VoidCallback? _unregister;
  ProviderContainer? _container;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final container = ProviderScope.containerOf(context, listen: false);
    if (identical(container, _container)) return;
    _unregister?.call();
    _container = container;
    _unregister = registerDesktopPaywallPresenter(container, (
      decision, {
      DesktopAccessContext? context,
      DesktopAccessResume? resume,
      required String surface,
    }) {
      final navigatorContext = widget.navigatorKey.currentContext;
      if (navigatorContext == null || !navigatorContext.mounted) {
        return Future<bool>.value(false);
      }
      return showDesktopPaywall(
        navigatorContext,
        decision,
        accessContext: context,
        resume: resume,
        surface: surface,
      );
    });
  }

  @override
  void dispose() {
    _unregister?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isWebApp) {
      // The dialog can close before verification finishes. Listen at the
      // window root so only an activated pass triggers feedback.
      ref.listen<DateTime?>(webRewardProvider, (previous, expiry) {
        if (expiry != null &&
            expiry != previous &&
            expiry.isAfter(DateTime.now())) {
          showDesktopToast(context, 'Reward granted');
        }
      });
    }
    return widget.child;
  }
}
