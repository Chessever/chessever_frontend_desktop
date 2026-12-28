import 'dart:async';
import 'dart:math' as math;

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
import 'package:chessever/desktop/state/desktop_window_role.dart';
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart';
import 'package:chessever/desktop/widgets/paywall/premium_checkout_waiting.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/desktop/widgets/paywall/premium_welcome.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/web/holiday_strip.dart';
import 'package:chessever/web/premium_attribution.dart';
import 'package:chessever/web/premium_plan_memory.dart';
import 'package:chessever/web/premium_return_memory.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing_provider.dart';
import 'package:chessever/desktop/services/billing/premium_purchase.dart';
import 'package:chessever/desktop/services/billing/premium_trial.dart';
import 'package:chessever/desktop/services/desktop_subscription_stub.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/widgets/paywall/mac_app_store_plans.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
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

final paywallRewardPresenterProvider = Provider((ref) => watchWebReward);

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
/// * [game] is the game that was pressed: its players stand beside the offer.
Future<bool> showDesktopPaywall(
  BuildContext context,
  DesktopAccessDecision decision, {
  DesktopAccessContext? accessContext,
  DesktopAccessResume? resume,
  PaywallGame? game,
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
    game: game,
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
  PaywallGame? game,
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
    maxWidth: WebPremiumPaywall.maxWidth,
    maxHeight: WebPremiumPaywall.maxHeight(MediaQuery.sizeOf(context).height),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    builder:
        (_) => DesktopPaywallView(
          decision: decision,
          accessContext: accessContext,
          game: game,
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
  final purchases = PremiumPurchases.instance;
  if (!verified) {
    // The payment may still arrive with this paywall closed. The window's
    // host then welcomes the reader and takes them on from here.
    purchases.of(session.account)?.resume ??= resume;
    return false;
  }
  if (container.read(subscriptionProvider).isSubscribed &&
      purchases.complete(session.account) != null &&
      context.mounted) {
    unawaited(purchases.bringToFront?.call());
    final goOn = await showPremiumWelcome(
      context,
      resumes: resume != null || accessContext != null,
    );
    if (!goOn) return false;
  }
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
    this.game,
    this.surface = 'paywall',
    this.onAccountBound,
  });

  final DesktopAccessDecision decision;
  final DesktopAccessContext? accessContext;

  /// The game that was pressed, when there is one.
  final PaywallGame? game;
  final String surface;
  final ValueChanged<String?>? onAccountBound;

  bool get permitsAdOffer => _rewardEligible(accessContext, decision.reason);

  @override
  ConsumerState<DesktopPaywallView> createState() => _DesktopPaywallViewState();
}

class _DesktopPaywallViewState extends ConsumerState<DesktopPaywallView> {
  RankingGameTarget? get _rankingGame =>
      widget.accessContext?.origin == DesktopDiscoveryOrigin.countrymen
          ? widget.accessContext?.rankingGame
          : null;
  bool _trackedRankingOffer = false;

  String _interval = 'year';
  _PaywallPhase _phase = _PaywallPhase.idle;
  bool _needsSignIn = false;
  bool _closing = false;
  String? _error;

  /// What the browser is asking the reader to pay for, while it does.
  ({DesktopCheckoutSession session, String plan})? _checkout;
  bool _checkingPayment = false;
  bool _slowPayment = false;
  bool _polling = false;
  bool _reopened = false;
  String? _notice;
  StreamSubscription<PremiumCheckoutReturn>? _returns;
  Timer? _leaving;
  late final AppLifecycleListener _lifecycle;

  Timer? _declineTimer;
  StreamSubscription<EntitlementSnapshot>? _pollSub;

  @override
  void initState() {
    super.initState();
    if (_rankingGame == null) WebEvent.paywallView.track(WebPlacement.premium);
    _needsSignIn = widget.decision.outcome == DesktopAccess.accountRequired;
    _returns = PremiumCheckoutReturns.instance.stream.listen(_onReturn);
    // The browser's Back button can restore this page as it was left.
    _lifecycle = AppLifecycleListener(onShow: _stopLeaving);
  }

  @override
  void dispose() {
    _declineTimer?.cancel();
    _leaving?.cancel();
    _lifecycle.dispose();
    unawaited(_returns?.cancel());
    unawaited(_pollSub?.cancel());
    super.dispose();
  }

  bool _requestingReward = false;
  String? _rewardMessage;
  String? _adWarningTitle;

  Future<void> _watchAd() async {
    if (_requestingReward || _phase != _PaywallPhase.idle) return;
    final initial = ref.read(desktopEntitlementProvider);
    final visitor = !initial.hasPermanentAccount;
    final collection =
        widget.decision.reason == DesktopAccessReason.premiumCollectionRead;
    if (visitor && collection) return _signIn();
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
      _adWarningTitle = null;
    });
    final placement =
        collection ? WebPlacement.collection : WebPlacement.premium;
    var result = 'unavailable';
    try {
      final present = container.read(paywallRewardPresenterProvider);
      final flow =
          visitor ? null : container.read(collectionRewardFlowProvider);
      bool eligible() =>
          mounted &&
          !_closing &&
          _phase == _PaywallPhase.idle &&
          ModalRoute.of(context)?.isCurrent == true &&
          sameViewer() &&
          (visitor || flow?.hasSignedInSession == true);
      if (visitor) {
        // Guests earn only the tab timer. No account or server pass is created.
        WebEvent.rewardAdStart.track(placement);
        result = await present(
          eligible,
          () {},
          prepare: (_) async => 'local-tool',
        );
        if (result == 'earned' && eligible()) {
          container.read(webRewardProvider.notifier).grant();
        }
      } else if (flow == null || !flow.hasSignedInSession) {
        result = 'session_missing';
      } else {
        result = await flow.unlock(
          current: sameViewer,
          grantLocalTool:
              collection
                  ? null
                  : () => container.read(webRewardProvider.notifier).grant(),
          present: (prepare) {
            // Checking a pending reward doesn't request another ad.
            WebEvent.rewardAdStart.track(placement);
            return present(eligible, () {}, prepare: prepare);
          },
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
    // Send only fixed categories, even if the user dismissed the paywall.
    // Never forward the attempt, account, ad unit or an exception.
    final (failure, message) = switch (result) {
      'session_missing' => (
        WebEvent.rewardAdSessionMissing,
        'We couldn’t confirm your sign-in. Reload ChessEver and sign in again.',
      ),
      'module_failed' => (
        WebEvent.rewardAdModuleFailed,
        'The ad player couldn’t load. Reload ChessEver and try again.',
      ),
      'blocked' => (
        WebEvent.rewardAdBlocked,
        'Disable your ad blocker for ChessEver and try again.',
      ),
      'offline' => (
        WebEvent.rewardAdOffline,
        'You’re offline. Reconnect and try again.',
      ),
      'load_failed' => (
        WebEvent.rewardAdLoadFailed,
        'Check your connection. If you use an ad blocker, disable it for ChessEver and try again.',
      ),
      'timeout' => (
        WebEvent.rewardAdTimeout,
        'The ad took too long to load. Check your connection and try again.',
      ),
      'unsupported' => (
        WebEvent.rewardAdUnsupported,
        'This page can’t show a rewarded ad. Try opening ChessEver in another browser.',
      ),
      'no_fill' => (
        WebEvent.rewardAdNoFill,
        'No ads are available right now. Please try again later.',
      ),
      'prepare_failed' => (
        WebEvent.rewardAdPrepareFailed,
        'ChessEver couldn’t set up your reward. Please try again.',
      ),
      'show_failed' => (
        WebEvent.rewardAdShowFailed,
        'The ad loaded but couldn’t open. Reload the page and try again.',
      ),
      'pending' => (
        null,
        'Waiting for confirmation. Check again without watching another ad.',
      ),
      'expired' => (null, 'This reward has expired.'),
      'unconfirmed' => (null, 'The ad closed without a confirmed reward.'),
      'closed' => (null, 'Ad closed. No reward earned.'),
      'earned' => (null, null),
      _ => (
        WebEvent.rewardAdUnavailable,
        'The ad couldn’t start. Please try again.',
      ),
    };
    failure?.track(placement);
    if (!mounted) return;
    setState(() {
      _requestingReward = false;
      _adWarningTitle = switch (result) {
        'blocked' => 'Ads appear to be blocked',
        'load_failed' => 'The ad couldn’t load',
        _ => null,
      };
      _rewardMessage = message;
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
    // A same-tab OAuth handoff destroys this dialog. With an in-place
    // sign-in the original admission future continues and owns the open.
    final game = _rankingGame;
    if (game != null) rememberPremiumReturn(rankingGame: game);
    final bool signedIn;
    try {
      signedIn = await debugDesktopPaywallSignIn(context);
    } finally {
      if (game != null) clearRankingGameReturn(game);
    }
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
    rememberPremiumReturn(rankingGame: _rankingGame);
    var leaving = false;
    try {
      leaving = await openSitePremiumCheckout(
        checkout: checkout,
        account: account,
        rankingGame: _rankingGame,
        interval: _interval,
        prices: ref.read(sitePremiumPricesProvider).valueOrNull,
        now: ref.read(sitePremiumClockProvider)(),
        stillHere: () => mounted && !_closing,
        trialDays:
            ref.read(premiumTrialProvider).valueOrNull?.daysFor(_interval) ?? 0,
      );
    } on PremiumTrialRefused catch (refused) {
      clearPendingPremiumPlan();
      if (mounted) {
        _refuseTrial();
        _error = refused.message;
      }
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
      final game = _rankingGame;
      if (!leaving && game != null) clearRankingGameReturn(game);
      if (mounted && leaving) {
        // This tab is loading Stripe. A live button would start another
        // checkout; it only comes back if the page does not leave.
        _leaving?.cancel();
        _leaving = Timer(const Duration(seconds: 20), _stopLeaving);
      } else if (mounted) {
        setState(() => _phase = _PaywallPhase.idle);
      }
    }
  }

  void _stopLeaving() {
    if (_leaving == null) return;
    _leaving?.cancel();
    _leaving = null;
    if (mounted) setState(() => _phase = _PaywallPhase.idle);
  }

  void _openPlansInApp() {
    rememberPremiumReturn(rankingGame: _rankingGame);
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
    final trialDays =
        ref.read(premiumTrialProvider).valueOrNull?.daysFor(_interval) ?? 0;
    final account = ref.read(desktopEntitlementProvider).accountId;
    final plan = '$_interval:$trialDays:${pricing.pricing.tier}';
    final DesktopCheckoutSession created;
    try {
      final open =
          account == null
              ? null
              : PremiumPurchases.instance.openCheckout(account, plan);
      created =
          open ??
          await DesktopBillingService.instance.createCheckoutSession(
            tier: pricing.pricing.tier,
            interval: _interval,
            trialDays: trialDays,
          );
    } on PremiumTrialRefused catch (refused) {
      if (mounted) {
        _refuseTrial();
        setState(() {
          _phase = _PaywallPhase.idle;
          _error = refused.message;
        });
      }
      return;
    } on DesktopCheckoutException catch (refused) {
      // The server's own reason, such as an account that already has Premium.
      if (mounted) {
        setState(() {
          _phase = _PaywallPhase.idle;
          _error = refused.message;
        });
        unawaited(_readMembership());
      }
      return;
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
    if (account != null) {
      PremiumPurchases.instance.checkoutOpened(account, plan, created);
    }
    final amount =
        _interval == 'year'
            ? pricing.pricing.annualAmount
            : pricing.pricing.monthlyAmount;
    final name = _interval == 'year' ? 'Annual' : 'Monthly';
    _checkout = (
      session: created,
      plan:
          trialDays > 0
              ? '$name, $trialDays days free'
              : '$name, ${DesktopPricing.formatAmount(amount, pricing.currencyCode)}',
    );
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
      _slowPayment = false;
      _notice = null;
    });
    if (created.trialDays > 0) _watchForDecline();
    // Opening the page again joins the check that is already running.
    if (_polling) return;
    _polling = true;
    _pollSub = DesktopBillingService.instance
        .pollAfterCheckout(created.authToken)
        .listen(
          (entry) {
            // The poll is a hint, not proof. Re-read the notifier; the live
            // decision closes the dialog once IT says Premium is active.
            if (entry.isActive) unawaited(_readMembership());
          },
          onDone: () {
            _polling = false;
            if (mounted && _phase == _PaywallPhase.awaitingCheckout) {
              setState(() => _slowPayment = true);
            }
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

  Future<bool> _readMembership() async {
    try {
      final entry = await DesktopSubscriptionNotifier.current
          ?.refreshFromBackend(forceSessionRefresh: true);
      return entry?.isActive == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _checkPayment() async {
    if (_checkingPayment) return;
    setState(() {
      _checkingPayment = true;
      _notice = null;
    });
    final active = await _readMembership();
    if (!mounted) return;
    setState(() {
      _checkingPayment = false;
      if (!active) {
        _notice =
            'No payment has reached us yet. It can take a minute after you pay.';
      }
    });
  }

  /// The same checkout again, never a second one beside it.
  Future<void> _reopenCheckout() async {
    final open = _checkout;
    if (open == null) return _backToPlans();
    await _openSessionAndPoll(open.session);
    if (mounted) setState(() => _reopened = true);
  }

  Future<void> _startOver() async {
    // Paid at the last moment: no second checkout then.
    await _checkPayment();
    if (!mounted || _closing || ref.read(subscriptionProvider).isSubscribed) {
      return;
    }
    PremiumPurchases.instance.forgetCheckout(
      ref.read(desktopEntitlementProvider).accountId,
    );
    _reopened = false;
    _notice = null;
    await _purchase(ref.read(desktopPricingProvider).valueOrNull);
  }

  void _backToPlans({String? notice}) {
    // The check goes on: the page in the browser can still be paid.
    _declineTimer?.cancel();
    setState(() {
      _phase = _PaywallPhase.idle;
      _slowPayment = false;
      _notice = notice;
      _error = null;
    });
  }

  void _onReturn(PremiumCheckoutReturn value) {
    if (!mounted || _phase != _PaywallPhase.awaitingCheckout) return;
    switch (value) {
      case PremiumCheckoutReturn.paid:
        unawaited(_checkPayment());
      case PremiumCheckoutReturn.canceled:
        // Stripe's own way back from a page that was not paid.
        _backToPlans(notice: 'You left checkout. You were not charged.');
    }
  }

  /// A trial can end right after checkout, when its card has had one before.
  /// Premium then never arrives, so ask why instead of waiting in silence.
  void _watchForDecline() {
    _declineTimer?.cancel();
    var left = 18;
    _declineTimer = Timer.periodic(const Duration(seconds: 10), (timer) async {
      if (!mounted || _phase == _PaywallPhase.idle || left-- == 0) {
        timer.cancel();
        return;
      }
      final reason = await DesktopBillingService.instance.fetchTrialDecline();
      if (reason == null || !mounted || !timer.isActive) return;
      timer.cancel();
      await _pollSub?.cancel();
      _polling = false;
      if (!mounted) return;
      // That checkout is used up. Another card may still get the trial.
      PremiumPurchases.instance.forgetCheckout(
        ref.read(desktopEntitlementProvider).accountId,
      );
      if (!const {'card_used', 'card_unreadable'}.contains(reason)) {
        _refuseTrial();
      }
      setState(() {
        _phase = _PaywallPhase.idle;
        _error = premiumTrialDeclinedMessage(reason);
      });
    });
  }

  void _refuseTrial() {
    final account = ref.read(desktopEntitlementProvider).accountId;
    if (account == null) return;
    ref
        .read(premiumTrialRefusedProvider.notifier)
        .update((seen) => {...seen, account});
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

    if (shown.outcome == DesktopAccess.premiumRequired ||
        shown.outcome == DesktopAccess.quotaExceeded) {
      final federation = _rankingGame?.federation;
      if (federation != null && !_trackedRankingOffer) {
        _trackedRankingOffer = true;
        WebEvent.paywallView.track(
          WebPlacement.countryRankings,
          federation: federation,
        );
      }
      final general =
          copy.planTitle == null && copy.title == 'Choose your plan';
      final scene = PaywallScene.of(
        shown.reason,
        widget.accessContext,
        ownCountry:
            federation == null && ref.watch(temporaryCountryProvider) == null,
        game: widget.game,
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
                ? federation ??
                    ref.watch(effectiveCountryProvider).valueOrNull?.countryCode
                : null,
        players: switch (scene.subject) {
          PaywallSubject.lineup =>
            ref.watch(favoritePlayersProviderNew).valueOrNull ?? const [],
          PaywallSubject.versus => widget.game?.players ?? const [],
          _ => const [],
        },
        capacity: copy.capacityLine,
        detail: scene.line ?? copy.planDetail,
        reason: shown.reason,
        footer: _pricingFooter(),
        children: [
          ..._pricingBody(),
          if (_planNotice(entitlement.accountId) case final notice?) ...[
            const SizedBox(height: 10),
            Semantics(
              liveRegion: true,
              child: Text(
                notice,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
            ),
          ],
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
          if (ref.watch(sitePremiumCheckoutProvider) != null &&
              _phase == _PaywallPhase.idle &&
              widget.permitsAdOffer)
            _adOffer(ref.watch(desktopEntitlementProvider)),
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

  /// What to know before pressing the plan button again.
  String? _planNotice(String? account) {
    if (_phase != _PaywallPhase.idle) return null;
    // The browser and Apple's plans open no page beside this one.
    if (_notice != null ||
        isMacAppStore ||
        ref.read(sitePremiumCheckoutProvider) != null) {
      return _notice;
    }
    final trial = ref.read(premiumTrialProvider).valueOrNull;
    final tier = ref.read(desktopPricingProvider).valueOrNull?.pricing.tier;
    final other = PremiumPurchases.instance.hasOtherCheckout(
      account,
      '$_interval:${trial?.daysFor(_interval) ?? 0}:$tier',
    );
    return other
        ? 'Another plan’s payment page is still open in your browser. '
            'Close it, so you only pay once.'
        : null;
  }

  Widget _adOffer(DesktopEntitlementSnapshot entitlement) {
    if (!entitlement.hasPermanentAccount &&
        widget.decision.reason == DesktopAccessReason.premiumCollectionRead) {
      return WebPremiumAdOffer(
        label: 'Sign in to unlock this collection',
        message: 'Collection access requires a verified account.',
        onPress: _signIn,
      );
    }
    return WebPremiumAdOffer(
      label:
          _requestingReward
              ? (_rewardMessage == null ? 'Loading ad…' : 'Checking reward…')
              : _adWarningTitle ??
                  (ref.read(collectionRewardFlowProvider)?.pending == true
                      ? 'Check reward'
                      : 'Watch an ad for 10 free minutes'),
      busy: _requestingReward,
      message: _rewardMessage,
      warning: _adWarningTitle != null,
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
      return [
        MacAppStorePlans(
          onAccountBound: widget.onAccountBound,
          // The paywall lists them beside the plans.
          benefits: false,
        ),
      ];
    }
    final pricingState = ref.watch(desktopPricingProvider);
    final pricing = pricingState.valueOrNull;
    if (_phase == _PaywallPhase.awaitingCheckout) {
      return [
        PremiumCheckoutWaiting(
          plan: _checkout?.plan ?? 'Premium',
          checking: _checkingPayment,
          slow: _slowPayment,
          message: _notice,
          onReopen: () => unawaited(_reopenCheckout()),
          onCheck: () => unawaited(_checkPayment()),
          onBack: _backToPlans,
          onStartOver:
              _reopened || _slowPayment ? () => unawaited(_startOver()) : null,
        ),
      ];
    }
    final checkout = ref.watch(sitePremiumCheckoutProvider);
    final idle = _phase == _PaywallPhase.idle;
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
      trial: ref.watch(premiumTrialProvider).valueOrNull,
      now: ref.watch(sitePremiumClockProvider)(),
      codeToEnter: enterCode ? HolidayPhase.saleCode : null,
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
                : selected == null || (enterCode && selected.trialDays == 0)
                ? 'Get $plan'
                : selected.action(plan),
        onPress:
            !canCheckout
                ? null
                : checkout != null
                ? () => _buyInBrowser(checkout)
                : () => _purchase(pricing),
      ),
      const SizedBox(height: 10),
      PremiumTerms(selected?.terms ?? 'Cancel anytime.', tone: tone),
    ];
  }

  /// What follows the offer: proof and membership help.
  List<Widget> _pricingFooter() {
    if ((!kIsWeb && isMacAppStore) ||
        _phase == _PaywallPhase.awaitingCheckout) {
      return const [];
    }
    final tone = PremiumTone.of(context);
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
    this.game,
    this.onBack,
  });

  final DesktopAccessDecision decision;
  final DesktopAccessContext? accessContext;
  final String surface;
  final DesktopAccessResume? resume;

  /// The locked game. With one, a Premium lock shows its players in a scene.
  final PaywallGame? game;

  /// The way out beside "See Premium" in that scene, where the page around it
  /// has none.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (game case final game?
        when decision.outcome == DesktopAccess.premiumRequired) {
      return _LockedGame(
        game,
        onBack: onBack,
        onPremium:
            () => unawaited(
              showDesktopPaywall(
                context,
                decision,
                accessContext: accessContext,
                resume: resume,
                game: game,
                surface: surface,
              ),
            ),
      );
    }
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

/// A locked game's page, behind its paywall: who plays, and the two ways on.
class _LockedGame extends StatelessWidget {
  const _LockedGame(this.game, {required this.onPremium, this.onBack});

  final PaywallGame game;
  final VoidCallback onPremium;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 700;
      final size = math.min(box.maxWidth * .1, box.maxHeight * .09);
      return Stack(
        fit: StackFit.expand,
        children: [
          PaywallBackdrop(
            const PaywallScene(PaywallArt.night, PaywallSubject.versus),
            wide: wide,
            alignment: wide ? const Alignment(0, -.35) : Alignment.topCenter,
          ),
          DesktopScrollHost(
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        height: (box.maxHeight * .36).clamp(130.0, 270.0),
                        child: PaywallPicture(
                          const PaywallScene(
                            PaywallArt.night,
                            PaywallSubject.versus,
                          ),
                          players: game.players,
                        ),
                      ),
                      const SizedBox(height: 14),
                      PremiumHeadline(
                        game.headline,
                        second: 'move by move.',
                        size: size.clamp(36.0, 64.0),
                        color: PremiumTone.scene.ink,
                        emphasis: PremiumTone.scene.emphasis,
                        align: TextAlign.center,
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'This game is part of Premium.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFFE3EEF4),
                          fontSize: 16,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 22),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _button(
                            'See Premium',
                            onPremium,
                            fill: PremiumTone.scene.accent,
                            ink: PremiumTone.scene.onAccent,
                          ),
                          if (onBack case final onBack?)
                            _button(
                              'Go back',
                              onBack,
                              fill: const Color(0x29FFFFFF),
                              ink: Colors.white,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  static Widget _button(
    String label,
    VoidCallback onPress, {
    required Color fill,
    required Color ink,
  }) => DesktopTappable(
    semanticsLabel: label,
    onPress: onPress,
    borderRadius: BorderRadius.circular(24),
    child: ExcludeSemantics(
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 12),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: ink,
            fontSize: 16,
            height: 1.4,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
  );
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
  StreamSubscription<PremiumCheckoutReturn>? _returns;
  bool _awaitingPayment = false;

  @override
  void initState() {
    super.initState();
    _returns = PremiumCheckoutReturns.instance.stream.listen(_onReturn);
  }

  bool get _paywallOpen => _pendingDesktopPaywalls.containsKey(_container);

  /// A return from Stripe that no open paywall is waiting for.
  void _onReturn(PremiumCheckoutReturn value) {
    final container = _container;
    if (!mounted || container == null || _paywallOpen) return;
    final account = container.read(desktopEntitlementProvider).accountId;
    if (PremiumPurchases.instance.of(account) == null) return;
    switch (value) {
      case PremiumCheckoutReturn.canceled:
        final shown = widget.navigatorKey.currentContext;
        if (shown != null && shown.mounted) {
          showDesktopToast(shown, 'You left checkout. You were not charged.');
        }
      case PremiumCheckoutReturn.paid:
        unawaited(_awaitPayment(account));
    }
  }

  /// Stripe's page returns a moment before the membership is written.
  Future<void> _awaitPayment(String? account) async {
    if (_awaitingPayment) return;
    _awaitingPayment = true;
    try {
      for (var tries = 0; tries < 30 && mounted; tries++) {
        if (PremiumPurchases.instance.of(account) == null) return;
        await DesktopSubscriptionNotifier.current?.refreshFromBackend(
          forceSessionRefresh: tries == 0,
        );
        await Future<void>.delayed(const Duration(seconds: 4));
      }
    } finally {
      _awaitingPayment = false;
    }
  }

  /// Premium arrived with the paywall closed: welcome the reader and take
  /// them to what they wanted, if it is still on screen.
  Future<void> _welcome() async {
    final container = _container;
    final shown = widget.navigatorKey.currentContext;
    if (container == null || _paywallOpen || shown == null || !shown.mounted) {
      return;
    }
    final purchases = PremiumPurchases.instance;
    final bought = purchases.complete(
      container.read(desktopEntitlementProvider).accountId,
    );
    if (bought == null) return;
    final resume = bought.resume;
    bool matches() => resume != null && (resume.stillMatches?.call() ?? true);
    unawaited(purchases.bringToFront?.call());
    final goOn = await showPremiumWelcome(shown, resumes: matches());
    if (goOn && matches()) await resume!.run();
  }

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
    unawaited(_returns?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(desktopWindowRoleProvider) == DesktopWindowRole.main) {
      ref.listen<SubscriptionState>(subscriptionProvider, (_, next) {
        // After this change has reached the providers built on it.
        if (next.isSubscribed) Future<void>.microtask(_welcome);
      });
    }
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
