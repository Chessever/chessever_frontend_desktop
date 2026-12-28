import 'dart:async';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart';
import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/services/billing/premium_current_plan.dart';
import 'package:chessever/desktop/services/billing/premium_trial.dart';
import 'package:chessever/desktop/services/billing/site_premium_checkout.dart';
import 'package:chessever/desktop/services/desktop_subscription_stub.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/services/microsoft_store.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/lifetime_seat_board.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_hero.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/paywall/mac_app_store_plans.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/holiday_strip.dart';
import 'package:chessever/web/premium_attribution.dart';
import 'package:chessever/web/premium_plan_memory.dart';
import 'package:chessever/web/premium_return_memory.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart' show FIcons;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

/// Wait before the page retries a failed price lookup: 10 s, doubling, at
/// most 2 minutes.
@visibleForTesting
Duration sitePremiumPriceBackoff(int failures) =>
    Duration(seconds: (10 << failures.clamp(0, 4)).clamp(10, 120));

enum _Plan {
  monthly('Monthly', 'month', PremiumPlanPeriod.monthly),
  annual('Annual', 'year', PremiumPlanPeriod.annual),
  lifetime('Lifetime', 'lifetime', PremiumPlanPeriod.lifetime);

  const _Plan(this.title, this.interval, this.period);
  final String title, interval;
  final PremiumPlanPeriod period;
}

/// The Premium page's plans. The Mac App Store edition sells Apple's own
/// plans and prices here: it never asks for the website's prices, sale,
/// seats or gift, and has no way to its checkout (App Review 3.1.1).
class SitePremiumPlans extends StatelessWidget {
  const SitePremiumPlans({
    super.key,
    this.initialInterval,
    this.canceled = false,
    required this.document,
    required this.onLink,
  });
  final String? initialInterval;

  /// Stripe itself sent the reader back from an unpaid checkout.
  final bool canceled;
  final SitePageDocument document;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) =>
      !kIsWeb && isMacAppStore
          ? const _StorePremiumPlans()
          : _WebsitePremiumPlans(
            initialInterval: initialInterval,
            canceled: canceled,
            document: document,
            onLink: onLink,
          );
}

class _StorePremiumPlans extends StatelessWidget {
  const _StorePremiumPlans();

  @override
  Widget build(BuildContext context) {
    final tone = PremiumTone.of(context);
    return DefaultTextStyle.merge(
      style: TextStyle(
        fontSize: 14,
        color: context.chessColors.foreground,
        height: 1.45,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SitePremiumHero(
                width: width,
                wide:
                    width >= 940 &&
                    MediaQuery.textScalerOf(context).scale(14) <= 17,
                tone: tone,
                offer: const MacAppStorePlans(),
              ),
              SitePremiumUnlocks(
                width: width,
                tone: tone,
                pictured: false,
                websitePrices: false,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _WebsitePremiumPlans extends ConsumerStatefulWidget {
  const _WebsitePremiumPlans({
    this.initialInterval,
    required this.canceled,
    required this.document,
    required this.onLink,
  });
  final String? initialInterval;
  final bool canceled;
  final SitePageDocument document;
  final SiteHrefHandler onLink;

  @override
  ConsumerState<_WebsitePremiumPlans> createState() => _PlansState();
}

class _PlansState extends ConsumerState<_WebsitePremiumPlans> {
  _Plan _plan = _Plan.annual;

  /// The reader (or the link that opened the page) chose a plan. Until then
  /// a member's own plan is the one shown.
  bool _picked = false;
  bool _busy = false;
  bool _signingIn = false;
  String? _problem;

  /// The reader is back from Stripe without having paid as far as this page
  /// knows.
  bool _leftCheckout = false;
  ({String path, String? title})? _cameFrom;
  RankingGameTarget? _rankingGame;
  Timer? _leaving;
  PremiumAttribution _attribution = readPremiumAttribution();
  Timer? _cutoff;
  Timer? _priceRetry;
  int _priceFailures = 0;
  Timer? _seatsRetry;
  int _seatsFailures = 0;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    final pending = takePendingPremiumPlan();
    _leftCheckout = takePremiumCheckout() != null || widget.canceled;
    _cameFrom = readPremiumReturn();
    if (pending != null || _leftCheckout) {
      _rankingGame = readRankingGameReturn()?.game;
    }
    ref.listenManual(desktopPremiumAccessProvider, (_, access) {
      if (_rankingGame != null && access == DesktopAccess.allowed) {
        scheduleMicrotask(_returnToGameIfMember);
      }
    });
    for (final plan in _Plan.values) {
      if (plan.interval == (widget.initialInterval ?? pending)) {
        _plan = plan;
        _picked = true;
      }
    }
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _refresh();
        _refreshSeats();
        _retryPrices();
      },
      onShow: () {
        _stopLeaving();
        _retryPrices();
        _retrySeats();
      },
    );
    ref.listenManual(requestedPremiumPlanProvider, (_, interval) {
      if (interval != null) _selectRequested(interval);
    });
    ref.listenManual(sitePremiumPricesProvider, _pricesChanged);
    ref.listenManual(lifetimeSeatsProvider, _seatsChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(requestedPremiumPlanProvider) case final interval?) {
        _selectRequested(interval);
      }
      _returnToGameIfMember();
      _retryPrices();
      _retrySeats();
    });
  }

  /// Shows the plan picked in the paywall, also on a page already open.
  void _selectRequested(String interval) {
    _cameFrom = readPremiumReturn();
    _rankingGame = readRankingGameReturn()?.game;
    clearPendingPremiumPlan();
    // The request may arrive while another widget builds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final requests = ref.read(requestedPremiumPlanProvider.notifier);
      if (requests.state == interval) requests.state = null;
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    if (_busy) return;
    for (final plan in _Plan.values) {
      if (plan.interval != interval) continue;
      setState(() {
        _plan = plan;
        _picked = true;
        _problem = null;
      });
    }
  }

  // A guest may sign in with an existing Premium account. This also runs
  // after a full-page OAuth redirect. Never start checkout from a hint.
  bool _returnToGameIfMember() {
    final path = _cameFrom?.path;
    if (_rankingGame == null ||
        path == null ||
        !mounted ||
        !_stillHere() ||
        ref.read(desktopPremiumAccessProvider) != DesktopAccess.allowed) {
      return false;
    }
    final saved = readRankingGameReturn();
    final account = ref.read(desktopEntitlementProvider);
    if (saved == null ||
        saved.game != _rankingGame ||
        !account.hasPermanentAccount ||
        (saved.account != null && saved.account != account.accountId)) {
      return false;
    }
    _rankingGame = null;
    unawaited(
      openDesktopWebLocation(
        Uri.parse(path),
        ProviderScope.containerOf(context, listen: false),
      ),
    );
    return true;
  }

  void _refresh() {
    if (mounted) setState(() => _attribution = readPremiumAttribution());
  }

  /// A failed lookup never stays failed: it is tried again with backoff while
  /// the page is shown, and at once when the tab regains focus or visibility.
  void _pricesChanged(
    AsyncValue<SitePremiumPrices>? _,
    AsyncValue<SitePremiumPrices> next,
  ) {
    if (next.isLoading) return;
    _priceRetry?.cancel();
    if (!next.hasError) {
      _priceFailures = 0;
      return;
    }
    final wait = sitePremiumPriceBackoff(_priceFailures++);
    _priceRetry = Timer(wait, () {
      final state = SchedulerBinding.instance.lifecycleState;
      // A hidden tab retries when it is shown again.
      if (state != AppLifecycleState.hidden &&
          state != AppLifecycleState.paused) {
        _retryPrices();
      }
    });
  }

  void _seatsChanged(AsyncValue<int>? _, AsyncValue<int> next) {
    if (next.isLoading) return;
    _seatsRetry?.cancel();
    if (!next.hasError) {
      _seatsFailures = 0;
      return;
    }
    final wait = sitePremiumPriceBackoff(_seatsFailures++);
    _seatsRetry = Timer(wait, () {
      final state = SchedulerBinding.instance.lifecycleState;
      if (state != AppLifecycleState.hidden &&
          state != AppLifecycleState.paused) {
        _retrySeats();
      }
    });
  }

  void _retryPrices() {
    if (!mounted) return;
    final prices = ref.read(sitePremiumPricesProvider);
    if (prices.hasError && !prices.isLoading) {
      _priceRetry?.cancel();
      ref.invalidate(sitePremiumPricesProvider);
    }
  }

  void _refreshSeats() {
    if (!mounted) return;
    if (!ref.read(lifetimeSeatsProvider).isLoading) {
      _seatsRetry?.cancel();
      ref.invalidate(lifetimeSeatsProvider);
    }
  }

  void _retrySeats() {
    if (!mounted) return;
    final seats = ref.read(lifetimeSeatsProvider);
    if (seats.hasError && !seats.isLoading) {
      _seatsRetry?.cancel();
      ref.invalidate(lifetimeSeatsProvider);
    }
  }

  bool _stillHere() =>
      mounted &&
      TickerMode.valuesOf(context).enabled &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  /// What the [plan] card offers this reader. This page sells through the
  /// website's Stripe checkout, in the browser and on desktop alike.
  PremiumPlanOffer _offer(SubscriptionState subscription, _Plan plan) =>
      premiumPlanOffer(
        subscription: subscription,
        plan: plan.period,
        sellingStore: PremiumStore.web,
        buyLabel: 'Upgrade to Premium',
        now: ref.read(sitePremiumClockProvider)(),
        storeEdition: !kIsWeb && isMacAppStore,
      );

  Future<void> _openManage(Uri uri) async {
    setState(() => _problem = null);
    var opened = false;
    try {
      opened = await launchDesktopWebUrl(uri);
    } catch (_) {}
    if (!opened && mounted) {
      setState(() => _problem = 'Could not open ${uri.host}. Try again.');
    }
  }

  Future<void> _upgrade() async {
    if (_busy) return;
    // Never a sale to a member's own plan, a plan their store bills, or
    // while the membership is still unknown.
    if (_offer(ref.read(subscriptionProvider), _plan).status !=
        PremiumPlanStatus.purchasable) {
      return;
    }
    final checkout = ref.read(sitePremiumCheckoutProvider);
    final interval = _plan.interval;
    if (checkout == null) {
      widget.onLink(
        Uri(
          path: '/premium',
          queryParameters: {'view': 'plans', 'interval': interval},
        ).toString(),
      );
      return;
    }
    // What the page promises now. Signing in may change who may have it, and
    // checkout then refuses rather than billing at once.
    var trialDays =
        ref.read(premiumTrialProvider).valueOrNull?.daysFor(interval) ?? 0;
    setState(() {
      _signingIn = checkout.accountId == null;
      _busy = true;
      _problem = null;
    });
    WebEvent.planSelect.track(WebPlacement.premium);
    var leaving = false;
    try {
      if (_signingIn) {
        rememberPendingPremiumPlan(interval);
        try {
          final signedIn = await showVisitorGateSheet(
            context,
            VisitorGateAction.upgrade,
            bullets: [
              ...VisitorGateAction.upgrade.bullets,
              _plan.period.recurring
                  ? 'Cancel anytime'
                  : 'You pay once, and nothing renews',
            ],
          );
          if (!signedIn || !_stillHere() || _returnToGameIfMember()) return;
          setState(() => _signingIn = false);
        } finally {
          clearPendingPremiumPlan();
        }
      }
      final account = checkout.accountId;
      if (account == null) throw PremiumCheckoutProblem.signedOut;
      if (trialDays == 0) {
        // A quick tap can come before the answer; nobody loses a trial to it.
        final trial = await ref
            .read(premiumTrialProvider.future)
            .timeout(const Duration(seconds: 3), onTimeout: () => null);
        if (!_stillHere()) return;
        if (trial?.confirmed == true) trialDays = trial!.daysFor(interval);
      }
      if (!await openSitePremiumCheckout(
        checkout: checkout,
        account: account,
        rankingGame:
            _rankingGame == readRankingGameReturn()?.game ? _rankingGame : null,
        interval: interval,
        prices: _checkoutPrices(),
        now: ref.read(sitePremiumClockProvider)(),
        stillHere: _stillHere,
        trialDays: trialDays,
      )) {
        return;
      }
      leaving = true;
    } on PremiumTrialRefused catch (refused) {
      clearPendingPremiumPlan();
      if (mounted) {
        final account = checkout.accountId;
        if (account != null) {
          ref
              .read(premiumTrialRefusedProvider.notifier)
              .update((seen) => {...seen, account});
        }
        _problem = refused.message;
      }
    } catch (error) {
      clearPendingPremiumPlan();
      WebEvent.checkoutError.track(WebPlacement.premium);
      if (mounted) {
        if (_plan == _Plan.lifetime) _refreshSeats();
        _problem =
            error is PremiumCheckoutProblem
                ? error.message
                : PremiumCheckoutProblem.unavailable.message;
      }
    } finally {
      if (mounted && leaving) {
        // This tab is loading Stripe: a live button would start another
        // checkout. It comes back if the page does not leave after all.
        _leaving?.cancel();
        _leaving = Timer(const Duration(seconds: 20), _stopLeaving);
      } else if (mounted) {
        setState(() {
          _busy = false;
          _signingIn = false;
        });
      }
    }
  }

  void _stopLeaving() {
    if (_leaving == null) return;
    _leaving?.cancel();
    _leaving = null;
    if (mounted) setState(() => _busy = false);
  }

  /// Checkout never waits for the quote. The checkout service prices the
  /// plan for this visitor and Stripe shows that amount before payment.
  SitePremiumPrices? _checkoutPrices() {
    final prices = ref.read(sitePremiumPricesProvider).valueOrNull;
    if (prices == null) _retryPrices();
    return prices;
  }

  @override
  void dispose() {
    _cutoff?.cancel();
    _leaving?.cancel();
    _priceRetry?.cancel();
    _seatsRetry?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prices = ref.watch(sitePremiumPricesProvider);
    final seats = ref.watch(lifetimeSeatsProvider);
    final subscription = ref.watch(subscriptionProvider);
    final ownPlan = PremiumMembership.of(subscription)?.period;
    if (!_picked && !_busy) {
      for (final plan in _Plan.values) {
        if (plan.period == ownPlan) _plan = plan;
      }
    }
    final now = ref.watch(sitePremiumClockProvider)();
    final phase = HolidayPhase.at(now);
    final sale =
        phase == HolidayPhase.sale &&
        !_attribution.forPlan(_plan.interval).hasPromo;
    _cutoff?.cancel();
    if (phase.next case final next?) {
      _cutoff = Timer(next.difference(now), _refresh);
    }
    // The winter square belongs to the sale. After it, the everyday page
    // returns by itself, also in a tab that stays open past the cutoff.
    final winter = phase == HolidayPhase.sale;
    final tone =
        winter ? PremiumTone.holiday(context) : PremiumTone.of(context);
    return DefaultTextStyle.merge(
      style: TextStyle(
        fontSize: 14,
        color: context.chessColors.foreground,
        height: 1.45,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          final wide =
              width >= 940 && MediaQuery.textScalerOf(context).scale(14) <= 17;
          final offer = _offerCard(
            tone: tone,
            wide: wide,
            winter: winter,
            sale: sale,
            prices: prices,
            seats: seats,
            ownPlan: ownPlan,
            offer: _offer(subscription, _plan),
            now: now,
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (winter)
                SitePremiumWinterHero(width: width, wide: wide, offer: offer)
              else
                SitePremiumHero(
                  width: width,
                  wide: wide,
                  tone: tone,
                  offer: offer,
                ),
              SitePremiumUnlocks(width: width, tone: tone, pictured: winter),
            ],
          );
        },
      ),
    );
  }

  Widget _offerCard({
    required PremiumTone tone,
    required bool wide,
    required bool winter,
    required bool sale,
    required AsyncValue<SitePremiumPrices> prices,
    required AsyncValue<int> seats,
    required PremiumPlanPeriod? ownPlan,
    required PremiumPlanOffer offer,
    required DateTime now,
  }) {
    final lifetime = _plan == _Plan.lifetime;
    final buying = offer.status == PremiumPlanStatus.purchasable;
    // A member is never quoted a first payment they can't make.
    final onSale = sale && buying;
    final enterCode =
        onSale && !lifetime && !ref.watch(saleAppliedAtCheckoutProvider);
    final regular =
        lifetime
            ? SitePremiumPrices.lifetimeAmount
            : _plan == _Plan.annual
            ? prices.valueOrNull?.annual
            : prices.valueOrNull?.monthly;
    final quote =
        regular == null
            ? null
            : PremiumQuote(
              interval: _plan.interval,
              regular: regular,
              money: DesktopPricing.formatUsd,
              sale: onSale,
              trial:
                  buying ? ref.watch(premiumTrialProvider).valueOrNull : null,
              now: now,
              codeToEnter: enterCode ? HolidayPhase.saleCode : null,
            );
    final savings = prices.valueOrNull?.pricing.annualSavingsPercent ?? 0;
    final notice =
        onSale
            ? (
              lifetime
                  ? 'Lifetime is not in the sale'
                  : '27% off until ${DateFormat('MMMM d', 'en_US').format(HolidayPhase.saleEnd.toLocal())}',
              lifetime ? null : _timeLeft(now),
            )
            : savings > 0
            ? ('Annual costs $savings% less than paying monthly', null)
            : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_leftCheckout && buying) ...[
          _LeftCheckout(
            canceled: widget.canceled,
            plan: _plan.title,
            cameFrom: _cameFrom,
            tone: tone,
            // Not onLink: a page link to Play or Reports asks for Premium
            // first, and this only returns to where the reader was.
            onBack:
                (path) => unawaited(
                  openDesktopWebLocation(
                    Uri.parse(path),
                    ProviderScope.containerOf(context, listen: false),
                  ),
                ),
          ),
          const SizedBox(height: 18),
        ],
        if (notice case (final text, final left)) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    color: tone.deal,
                    fontSize: 14.5,
                    height: 1.4,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (left != null)
                Text(left, style: TextStyle(color: tone.quiet, fontSize: 14.5)),
            ],
          ),
          const SizedBox(height: 14),
        ],
        PremiumPlanSwitch<_Plan>(
          plans: const [_Plan.annual, _Plan.monthly, _Plan.lifetime],
          selected: _plan,
          title: (plan) => plan.title,
          badge:
              (plan) =>
                  plan.period == ownPlan
                      ? kPremiumCurrentPlanLabel
                      : plan != _Plan.lifetime
                      ? null
                      : switch (seats.valueOrNull) {
                        0 => 'Sold out',
                        final int n => '$n left',
                        null => null,
                      },
          tone: tone,
          onChanged:
              _busy
                  ? null
                  : (plan) => setState(() {
                    _plan = plan;
                    _picked = true;
                    _problem = null;
                  }),
        ),
        const SizedBox(height: 20),
        if (quote != null)
          PremiumPrice(quote, tone: tone, centered: !wide, size: wide ? 56 : 46)
        else
          _unpriced(prices),
        if (lifetime) ...[const SizedBox(height: 18), _seats(seats)],
        const SizedBox(height: 18),
        if (enterCode && quote != null) ...[
          PremiumSaleCode(tone: tone),
          const SizedBox(height: 10),
        ],
        ..._planAction(
          offer,
          tone: tone,
          lifetime: lifetime,
          seats: seats.valueOrNull,
          // Never name an amount the payment page would not open with.
          buyLabel:
              quote == null || (enterCode && quote.trialDays == 0)
                  ? 'Get ${_plan.title}'
                  : quote.action(_plan.title),
        ),
        if (buying) ...[
          const SizedBox(height: 11),
          PremiumTerms(
            quote?.terms ?? 'Secure checkout. Cancel anytime.',
            tone: tone,
          ),
        ],
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _problem!,
                textAlign: TextAlign.center,
                style: _note(
                  context,
                ).copyWith(color: context.chessColors.error),
              ),
            ),
          ),
        if (winter && !isMicrosoftStore) ...[
          const SizedBox(height: 16),
          _button(
            context,
            'Give a year as a gift',
            const Color(0x00000000),
            () => widget.onLink('/gift'),
            icon: FIcons.gift,
          ),
        ],
        PremiumStoreRatings(
          tone: tone,
          alignment:
              winter || !wide ? WrapAlignment.center : WrapAlignment.start,
          padding: const EdgeInsets.only(top: 20),
        ),
      ],
    );
  }

  /// "10 days left", in the reader's own hours.
  static String _timeLeft(DateTime now) {
    final days = HolidayPhase.saleEnd.difference(now).inDays;
    return switch (days) {
      0 => 'Last day',
      1 => '1 day left',
      _ => '$days days left',
    };
  }

  Widget _seats(AsyncValue<int> seats) {
    if (seats.valueOrNull case final int count) {
      return LifetimeSeatBoard(remaining: count);
    }
    if (seats.isLoading) {
      return Text('Checking founding seats…', style: _note(context));
    }
    return Wrap(
      spacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('Seat count unavailable', style: _note(context)),
        DesktopKeyboardAction(
          label: 'Retry seat count',
          focusRingRadius: 4,
          onPress: _retrySeats,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Retry',
              style: TextStyle(color: context.chessColors.accent),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _planAction(
    PremiumPlanOffer offer, {
    required PremiumTone tone,
    required bool lifetime,
    required int? seats,
    required String buyLabel,
  }) {
    final soldOut = lifetime && seats == 0;
    final busy = _busy && !_signingIn;
    final String label;
    final VoidCallback? press;
    switch (offer.status) {
      case PremiumPlanStatus.purchasable:
        label =
            busy
                ? 'Opening checkout…'
                : soldOut
                ? 'Lifetime sold out'
                : offer.label != 'Upgrade to Premium'
                ? offer.label
                : lifetime && seats == null
                ? 'Check Lifetime availability'
                : buyLabel;
        press = _busy || soldOut ? null : _upgrade;
      case PremiumPlanStatus.switchTo:
        label = offer.label;
        final manage = offer.manage;
        press = manage == null ? null : () => unawaited(_openManage(manage));
      case PremiumPlanStatus.unverified:
        label = offer.label;
        press =
            () => unawaited(
              DesktopSubscriptionNotifier.current?.refreshFromBackend(
                forceSessionRefresh: true,
              ),
            );
      default:
        label = offer.label;
        press = null;
    }
    final strong =
        press != null &&
        (offer.status == PremiumPlanStatus.purchasable ||
            offer.status == PremiumPlanStatus.switchTo);
    final manage =
        offer.status == PremiumPlanStatus.switchTo ? null : offer.manage;
    return [
      if (strong)
        WebPremiumCheckoutButton(label: label, onPress: press, tone: tone)
      else
        _button(
          context,
          label,
          context.chessColors.hover,
          press,
          textColor: press == null ? context.chessColors.secondary : null,
        ),
      if (offer.renewal != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            offer.renewal!,
            textAlign: TextAlign.center,
            style: _note(context),
          ),
        ),
      if (offer.note != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            offer.note!,
            textAlign: TextAlign.center,
            style: _note(context),
          ),
        ),
      if (manage != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Center(
            child: DesktopKeyboardAction(
              label: kPremiumManageSubscriptionLabel,
              focusRingRadius: 4,
              onPress: () => unawaited(_openManage(manage)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  kPremiumManageSubscriptionLabel,
                  style: TextStyle(
                    color: context.chessColors.accent,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ),
        ),
    ];
  }

  static TextStyle _note(BuildContext context) => TextStyle(
    fontSize: 12,
    height: 1.5,
    color: context.chessColors.secondary,
  );

  /// The regional price is loading or did not load.
  Widget _unpriced(AsyncValue<SitePremiumPrices> prices) {
    if (prices.isLoading || !prices.hasError) {
      return Text('Checking local prices…', style: _note(context));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'Couldn’t load your local price.',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            DesktopKeyboardAction(
              label: 'Retry loading prices',
              focusRingRadius: 4,
              onPress: _retryPrices,
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  'Retry',
                  style: TextStyle(
                    color: context.chessColors.accent,
                    fontWeight: FontWeight.w700,
                    decoration: TextDecoration.underline,
                    decorationColor: context.chessColors.accent,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'You can still upgrade. Checkout shows your exact price before you pay.',
          style: _note(context),
        ),
      ],
    );
  }
}

/// Back from Stripe without a purchase: what happened, and the way back.
class _LeftCheckout extends StatelessWidget {
  const _LeftCheckout({
    required this.canceled,
    required this.plan,
    required this.cameFrom,
    required this.tone,
    required this.onBack,
  });

  final bool canceled;
  final String plan;
  final ({String path, String? title})? cameFrom;
  final PremiumTone tone;
  final ValueChanged<String> onBack;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
      decoration: BoxDecoration(
        color: tone.plot,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            canceled
                ? 'You left checkout. You were not charged.'
                : 'Your checkout is not finished.',
            style: TextStyle(
              color: tone.ink,
              fontSize: 15,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            '$plan is still selected.',
            style: TextStyle(color: tone.quiet, fontSize: 14, height: 1.45),
          ),
          if (cameFrom case final from?)
            DesktopKeyboardAction(
              label: from.title == null ? 'Go back' : 'Back to ${from.title}',
              focusRingRadius: 4,
              onPress: () => onBack(from.path),
              child: Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Text(
                  from.title == null ? 'Go back' : 'Back to ${from.title}',
                  style: TextStyle(
                    color: context.chessColors.accent,
                    fontSize: 14,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// A quiet action beside the one that buys a plan.
Widget _button(
  BuildContext context,
  String text,
  Color background,
  VoidCallback? onPress, {
  Color? textColor,
  IconData? icon,
}) => DesktopKeyboardAction(
  label: text,
  onPress: onPress,
  focusRingRadius: 24,
  child: Container(
    alignment: Alignment.center,
    constraints: const BoxConstraints(minHeight: 48),
    padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 16),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(
        color: context.chessColors.secondary.withValues(alpha: .45),
      ),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 9,
      children: [
        if (icon != null)
          Icon(icon, size: 18, color: context.chessColors.foreground),
        Flexible(
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: textColor ?? context.chessColors.foreground,
            ),
          ),
        ),
      ],
    ),
  ),
);
