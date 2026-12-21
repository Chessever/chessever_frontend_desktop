import 'dart:async';

import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart';
import 'package:chessever/desktop/services/billing/premium_current_plan.dart';
import 'package:chessever/desktop/services/billing/site_premium_checkout.dart';
import 'package:chessever/desktop/services/desktop_subscription_stub.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/lifetime_seat_board.dart';
import 'package:chessever/desktop/site_pages/widgets/site_marketing_layout.dart'
    show kSiteSectionBodyKey;
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_scene.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/holiday_strip.dart';
import 'package:chessever/web/premium_attribution.dart';
import 'package:chessever/web/premium_plan_memory.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart' show FIcons;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

/// The paid plan's tint over the app's card colour.
Color _premiumCard(BuildContext context) => Color.alphaBlend(
  context.chessColors.accent.withValues(alpha: .06),
  context.chessColors.panel,
);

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

// Keep the campaign switch independent of whether the visitor closed the
// shell's banner. Long-lived tabs must stop quoting an expired promotion.
final sitePremiumClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

class SitePremiumPlans extends ConsumerStatefulWidget {
  const SitePremiumPlans({
    super.key,
    this.initialInterval,
    required this.document,
    required this.onLink,
  });
  final String? initialInterval;
  final SitePageDocument document;
  final SiteHrefHandler onLink;

  @override
  ConsumerState<SitePremiumPlans> createState() => _PlansState();
}

class _PlansState extends ConsumerState<SitePremiumPlans> {
  _Plan _plan = _Plan.annual;

  /// The reader (or the link that opened the page) chose a plan. Until then
  /// a member's own plan is the one shown.
  bool _picked = false;
  bool _busy = false;
  bool _signingIn = false;
  String? _problem;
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
        _retryPrices();
        _retrySeats();
      },
    );
    ref.listenManual(sitePremiumPricesProvider, _pricesChanged);
    ref.listenManual(lifetimeSeatsProvider, _seatsChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _retryPrices();
      _retrySeats();
    });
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
    setState(() {
      _signingIn = checkout.accountId == null;
      _busy = true;
      _problem = null;
    });
    WebEvent.planSelect.track(WebPlacement.premium);
    try {
      if (_signingIn) {
        rememberPendingPremiumPlan(interval);
        try {
          final signedIn = await showDesktopAccountSignIn(
            context,
            surface: 'premium_checkout',
            title: 'Sign in to upgrade',
            message:
                'Sign in to continue with the ${_plan.title} plan. You’ll review the price before paying.',
          );
          if (!signedIn || !_stillHere()) return;
          setState(() => _signingIn = false);
        } finally {
          clearPendingPremiumPlan();
        }
      }
      final account = checkout.accountId;
      if (account == null) throw PremiumCheckoutProblem.signedOut;
      // Checkout never waits for the quote. The checkout service prices the
      // plan for this visitor and Stripe shows that amount before payment.
      final prices = ref.read(sitePremiumPricesProvider).valueOrNull;
      if (prices == null) _retryPrices();
      final attribution = readPremiumAttribution();
      final onSale =
          HolidayPhase.at(ref.read(sitePremiumClockProvider)()) ==
          HolidayPhase.sale;
      final url = await checkout.create(
        account: account,
        interval: interval,
        attribution: attribution,
        stillHere: _stillHere,
        saleCode: onSale ? HolidayPhase.saleCode : null,
      );
      if (!_stillHere()) return;
      if (account != checkout.accountId) throw PremiumCheckoutProblem.signedOut;
      // This hint is never revenue (the website reports the server receipt),
      // so it is skipped rather than guessed when the quote is missing.
      if (prices != null) {
        attribution.rememberCheckout(
          tier: prices.pricing.tier,
          interval: interval,
          amount: switch (_plan) {
            _Plan.monthly => prices.monthly,
            _Plan.annual => prices.annual,
            _Plan.lifetime => prices.lifetime,
          },
        );
      }
      // Cancel and browser Back can restore the selected plan, never an action.
      rememberPendingPremiumPlan(interval);
      WebEvent.beginCheckout.track(WebPlacement.premium);
      if (!await checkout.open(url)) throw PremiumCheckoutProblem.unavailable;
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
      if (mounted) {
        setState(() {
          _busy = false;
          _signingIn = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _cutoff?.cancel();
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
    final sale = phase == HolidayPhase.sale && !_attribution.hasPromo;
    _cutoff?.cancel();
    if (phase.next case final next?) {
      _cutoff = Timer(next.difference(now), _refresh);
    }
    return DefaultTextStyle.merge(
      style: TextStyle(
        fontSize: 14,
        color: context.chessColors.foreground,
        height: 1.45,
      ),
      child: SitePremiumScene(
        winter: phase == HolidayPhase.sale || phase == HolidayPhase.gift,
        child: LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth;
            final phone = width < 680;
            final stacked =
                width < 776 || MediaQuery.textScalerOf(context).scale(14) > 18;
            final free = _card(paid: false, prices: prices, sale: sale);
            final premium = _card(
              paid: true,
              prices: prices,
              sale: sale,
              seats: seats,
              offer: _offer(subscription, _plan),
            );
            final inset = PageGrid.inset(width);
            final titleSize = width >= 768 ? 44.0 : 32.0;
            return Padding(
              padding: EdgeInsets.fromLTRB(
                inset,
                PageGrid.headerTop,
                inset,
                48,
              ),
              child: Column(
                key: kSiteSectionBodyKey,
                children: [
                  Text(
                    'CHESSEVER PREMIUM',
                    style: TextStyle(
                      color: context.chessColors.accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Semantics(
                    header: true,
                    child: Text(
                      phone
                          ? widget.document.title.replaceFirst('. ', '.\n')
                          : widget.document.title,
                      textAlign: TextAlign.center,
                      style: PageTitleRow.titleStyle
                          .copyWith(color: context.chessColors.foreground)
                          .copyWith(
                            fontSize: titleSize,
                            letterSpacing: -titleSize * 0.015,
                            height: 1.12,
                          ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 580),
                    child: Text(
                      widget.document.description,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: phone ? 14 : 16,
                        height: 1.55,
                      ),
                    ),
                  ),
                  if (sale) ...[
                    const SizedBox(height: 32),
                    _Coupon(onLink: widget.onLink),
                  ],
                  const SizedBox(height: 36),
                  _selector(seats, ownPlan),
                  const SizedBox(height: 24),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: stacked ? 490 : 896),
                    child:
                        stacked
                            ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 18,
                              children: [premium, free],
                            )
                            : IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 24,
                                children: [
                                  Expanded(child: free),
                                  Expanded(child: premium),
                                ],
                              ),
                            ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Prices in USD. Confirm the final amount and availability at checkout.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: context.chessColors.secondary,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _selector(AsyncValue<int> seats, PremiumPlanPeriod? ownPlan) {
    final seatBadge = switch (seats.valueOrNull) {
      0 => 'Sold out',
      final int n => '$n left',
      null => seats.isLoading ? 'Checking…' : 'Unavailable',
    };
    // The app's segmented control (DesktopSegmentedTabs), with each plan's
    // badge beside its name.
    return Container(
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Row(
        spacing: 3,
        children: [
          for (final plan in _Plan.values)
            Expanded(
              flex: plan == _Plan.annual ? 14 : 11,
              child: Semantics(
                selected: plan == _plan,
                child: DesktopKeyboardAction(
                  label: plan.title,
                  focusRingRadius: 7,
                  onPress:
                      _busy
                          ? null
                          : () => setState(() {
                            _plan = plan;
                            _picked = true;
                            _problem = null;
                          }),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color:
                          plan == _plan
                              ? context.chessColors.accent.withValues(
                                alpha: 0.06,
                              )
                              : const Color(0x00000000),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color:
                            plan == _plan
                                ? context.chessColors.accent.withValues(
                                  alpha: 0.18,
                                )
                                : const Color(0x00000000),
                      ),
                    ),
                    child: Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 6,
                      ),
                      constraints: const BoxConstraints(minHeight: 36),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 2,
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            plan.title,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight:
                                  plan == _plan
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                              color:
                                  plan == _plan
                                      ? context.chessColors.foreground
                                      : context.chessColors.secondary,
                            ),
                          ),
                          if (plan.period == ownPlan || plan != _Plan.monthly)
                            Container(
                              decoration: BoxDecoration(
                                color: context.chessColors.accent.withValues(
                                  alpha: 0.14,
                                ),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              child: Text(
                                plan.period == ownPlan
                                    ? kPremiumCurrentPlanLabel
                                    : plan == _Plan.annual
                                    ? 'BEST VALUE'
                                    : seatBadge,
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: context.chessColors.accent,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _card({
    AsyncValue<int>? seats,
    required bool paid,
    required AsyncValue<SitePremiumPrices> prices,
    required bool sale,
    PremiumPlanOffer? offer,
  }) {
    final lifetime = _plan == _Plan.lifetime;
    final yearly = _plan == _Plan.annual;
    final soldOut = lifetime && seats?.valueOrNull == 0;
    final features =
        paid
            ? [
              'Ad-free experience',
              'Expanded storage · sync up to 100,000 games',
              'Unlimited favorite players',
              'Premium collections in the ChessEver app',
              'Opponent preparation',
              'Detailed game reports',
              'Deeper opening exploration',
              'Build opening trees',
              'PGN import & copy',
              'Unlimited Prep profiles',
              'Premium customization, including a personalized home screen',
              'Web access & all Premium features in ChessEver Desktop',
              if (lifetime) 'Every future Premium feature included',
            ]
            : const [
              'Follow live tournaments',
              'Browse grandmaster games',
              'Follow up to 3 favorite players',
              'Auto-pin Favorites and Countrymen games',
              'Picture-in-Picture mode',
              'Basic game storage',
              'iOS, Android & web apps',
            ];
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: paid ? _premiumCard(context) : context.chessColors.panel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color:
                  paid
                      ? context.chessColors.accent.withValues(alpha: 0.45)
                      : context.chessColors.edge,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                paid ? 'PREMIUM' : 'FREE',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.2,
                  color:
                      paid
                          ? context.chessColors.accent
                          : context.chessColors.secondary,
                ),
              ),
              const SizedBox(height: 16),
              if (paid)
                _price(prices, sale: sale)
              else ...[
                const Text('Free', style: _amount),
                const SizedBox(height: 6),
                Text('No card required', style: _note(context)),
              ],
              if (lifetime && seats != null) ...[
                const SizedBox(height: 28),
                if (seats.valueOrNull case final int count)
                  LifetimeSeatBoard(remaining: count)
                else if (seats.isLoading)
                  Text('Checking founding seats…', style: _note(context))
                else
                  Wrap(
                    spacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('Seat count unavailable', style: _note(context)),
                      DesktopKeyboardAction(
                        label: 'Retry seat count',
                        focusRingRadius: 4,
                        onPress: _retrySeats,
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            'Retry',
                            style: TextStyle(color: context.chessColors.accent),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
              const SizedBox(height: 32),
              Text(
                !paid
                    ? 'Start with the essentials'
                    : lifetime
                    ? 'Everything in Free, for life'
                    : 'Everything in Free, plus',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              for (final (i, feature) in features.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Icon(
                          FIcons.check,
                          size: 14,
                          color:
                              paid
                                  ? context.chessColors.accent
                                  : context.chessColors.secondary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          feature,
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontWeight:
                                paid && i == 0
                                    ? FontWeight.w700
                                    : FontWeight.w400,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (!paid)
                Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'On mobile, unlock selected advanced tools by watching an ad.',
                    style: _note(context),
                  ),
                ),
              const SizedBox(height: 22),
              if (paid && offer != null)
                ..._planAction(offer, lifetime: lifetime, soldOut: soldOut)
              else
                _button(
                  context,
                  'Get the app',
                  context.chessColors.hover,
                  () => widget.onLink('/apps#download'),
                  darkText: false,
                ),
              if (paid && _problem != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _problem!,
                      style: _note(
                        context,
                      ).copyWith(color: context.chessColors.error),
                    ),
                  ),
                ),
              if (paid && offer?.status == PremiumPlanStatus.purchasable) ...[
                const SizedBox(height: 10),
                Text(
                  lifetime
                      ? 'Secure checkout · One payment · Final sale'
                      : 'Secure checkout · Cancel anytime · Every device',
                  textAlign: TextAlign.center,
                  style: _note(context),
                ),
              ],
            ],
          ),
        ),
        if (paid && offer?.isCurrent == true)
          Positioned(
            top: -11,
            right: 20,
            child: Semantics(
              container: true,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: context.chessColors.panel,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: context.chessColors.foreground.withValues(
                      alpha: 0.28,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    Icon(
                      FIcons.check,
                      size: 11,
                      color: context.chessColors.foreground,
                    ),
                    Text(
                      kPremiumCurrentPlanLabel,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontWeight: FontWeight.w700,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        else if (paid && yearly)
          Positioned(
            top: -11,
            right: 20,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: context.chessColors.accent,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'BEST VALUE',
                style: TextStyle(
                  color: context.chessColors.background,
                  fontWeight: FontWeight.w800,
                  fontSize: 10,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// The paid card's button and, for a member, what it says about their
  /// plan: renewal date, why the button is off, and Manage subscription.
  List<Widget> _planAction(
    PremiumPlanOffer offer, {
    required bool lifetime,
    required bool soldOut,
  }) {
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
                : lifetime
                ? 'Check Lifetime availability'
                : offer.label;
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
      _button(
        context,
        label,
        strong ? context.chessColors.accent : context.chessColors.hover,
        press,
        darkText: strong,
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

  static const _amount = TextStyle(
    fontSize: 46,
    fontWeight: FontWeight.w700,
    height: 1.1,
    letterSpacing: -0.8,
  );
  static TextStyle _note(BuildContext context) => TextStyle(
    fontSize: 12,
    height: 1.5,
    color: context.chessColors.secondary,
  );
  String _money(double value) => '\$${value.toStringAsFixed(2)}';

  Widget _price(AsyncValue<SitePremiumPrices> prices, {required bool sale}) {
    final yearly = _plan == _Plan.annual;
    final lifetime = _plan == _Plan.lifetime;
    final regular =
        lifetime
            ? SitePremiumPrices.lifetimeAmount
            : yearly
            ? prices.valueOrNull?.annual
            : prices.valueOrNull?.monthly;
    if (regular == null) {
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
    final discount = sale && !lifetime;
    final cost = discount ? SitePremiumPrices.holidayPrice(regular) : regular;
    final divisor = yearly ? 12 : 1;
    final price = _money(cost / divisor);
    final billing = yearly ? 'year' : 'month';
    final description =
        lifetime
            ? 'One payment for permanent access. No renewal.'
            : discount
            ? '${_money(cost)} for your first $billing with HOLIDAYS27, then ${_money(regular)}/$billing'
            : yearly
            ? '${_money(regular)} billed annually'
            : 'Billed monthly';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 8,
          runSpacing: 4,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(price, style: _amount),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text(lifetime ? 'once' : '/month', style: _note(context)),
            ),
            if (discount)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  _money(regular / divisor),
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    decoration: TextDecoration.lineThrough,
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(description, style: _note(context)),
      ],
    );
  }
}

Widget _button(
  BuildContext context,
  String text,
  Color background,
  VoidCallback? onPress, {
  bool darkText = true,
  Color? textColor,
}) => DesktopKeyboardAction(
  label: text,
  onPress: onPress,
  focusRingRadius: 8,
  child: Container(
    alignment: Alignment.center,
    constraints: const BoxConstraints(minHeight: 42),
    padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(
        color:
            background == context.chessColors.accent
                ? context.chessColors.accent.withValues(alpha: 0.5)
                : context.chessColors.divider,
      ),
    ),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color:
            textColor ??
            (darkText
                ? context.chessColors.background
                : context.chessColors.foreground),
      ),
    ),
  ),
);

class _Coupon extends StatefulWidget {
  const _Coupon({required this.onLink});
  final SiteHrefHandler onLink;
  @override
  State<_Coupon> createState() => _CouponState();
}

class _CouponState extends State<_Coupon> {
  String _label = 'Copy';
  Timer? _reset;
  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    String value;
    try {
      await Clipboard.setData(const ClipboardData(text: 'HOLIDAYS27'));
      value = 'Copied';
    } catch (_) {
      value = 'Try again';
    }
    if (!mounted) return;
    setState(() => _label = value);
    _reset?.cancel();
    _reset = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _label = 'Copy');
    });
  }

  @override
  Widget build(BuildContext context) {
    final deadline = HolidayPhase.saleEnd.toLocal();
    final expiry = DateFormat(
      "EEEE, MMM d 'at' h:mm a",
      'en_US',
    ).format(deadline);
    final offer = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '27% off for the holidays',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        SizedBox(height: 7),
        Text(
          'Off your first Premium payment, monthly or annual, and off gifts. Lifetime excluded. Enter the code at checkout. Ends $expiry (your local time).',
          style: TextStyle(
            color: context.chessColors.secondary,
            fontSize: 12,
            height: 1.55,
          ),
        ),
      ],
    );
    final actions = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesktopKeyboardAction(
          label: 'Copy HOLIDAYS27',
          onPress: _copy,
          focusRingRadius: 6,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: context.chessColors.panel,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: context.chessColors.accent.withValues(alpha: 0.5),
              ),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'HOLIDAYS27',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                  ),
                ),
                Text(
                  _label,
                  style: TextStyle(
                    color: context.chessColors.accent,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        _button(
          context,
          'Gift Premium',
          context.chessColors.hover,
          () => widget.onLink('/gift'),
          darkText: false,
        ),
      ],
    );
    return Container(
      constraints: const BoxConstraints(maxWidth: 576),
      padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 20),
      decoration: BoxDecoration(
        color: _premiumCard(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: context.chessColors.accent.withValues(alpha: 0.3),
        ),
      ),
      child: LayoutBuilder(
        builder:
            (context, box) =>
                box.maxWidth < 480 ||
                        MediaQuery.textScalerOf(context).scale(14) > 16
                    ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 18,
                      children: [offer, actions],
                    )
                    : Row(
                      spacing: 24,
                      children: [
                        Expanded(child: offer),
                        SizedBox(width: 217, child: actions),
                      ],
                    ),
      ),
    );
  }
}
