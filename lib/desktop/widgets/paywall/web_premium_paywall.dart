import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/paywall/premium_scene.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/theme/app_theme.dart';

/// Shared presentation for browser and direct-download desktop subscriptions.
/// Membership, prices and checkout remain owned by DesktopPaywallView.
/// The Mac App Store edition uses its own store-supplied plans.
///
/// The tapped feature leads, then what else Premium adds and what Free
/// includes. A wide window shows the offer beside the benefits; a phone, a
/// narrow window or large text stacks them.
class WebPremiumPaywall extends StatelessWidget {
  const WebPremiumPaywall({
    super.key,
    required this.headline,
    required this.children,
    this.footer = const [],
    this.emphasis,
    this.capacity,
    this.detail,
    this.reason,
  });

  static const maxWidth = 1000.0;
  static const _wideFrom = 820.0;
  static double maxHeight(double windowHeight) =>
      (windowHeight - 32).clamp(0.0, 860.0);

  final String headline;

  /// The headline's second line.
  final String? emphasis;

  /// "3 of 3 favorite players used"
  final String? capacity;
  final String? detail;

  /// Keeps the benefit that opened the paywall out of the extra ones.
  final DesktopAccessReason? reason;

  /// The price, its button and its terms.
  final List<Widget> children;

  /// Ratings and help that follow the offer.
  final List<Widget> footer;

  /// The headline already names this one.
  PremiumBenefit? get _tapped => switch (reason) {
    DesktopAccessReason.quotaFavoritePlayers => PremiumBenefit.favorites,
    DesktopAccessReason.premiumEventDiscovery => PremiumBenefit.events,
    DesktopAccessReason.quotaCloudSavedGames ||
    DesktopAccessReason.quotaCloudDatabases => PremiumBenefit.games,
    _ => null,
  };

  List<PremiumBenefit> get _benefits => [
    PremiumBenefit.reports,
    PremiumBenefit.openings,
    PremiumBenefit.preparation,
    switch (reason) {
      DesktopAccessReason.quotaCloudSavedGames ||
      DesktopAccessReason.quotaCloudDatabases ||
      DesktopAccessReason.quotaFavoritePlayers => PremiumBenefit.events,
      DesktopAccessReason.premiumEventDiscovery => PremiumBenefit.favorites,
      _ => PremiumBenefit.games,
    },
  ];

  @override
  Widget build(BuildContext context) {
    final tone = PremiumTone.of(context);
    final light = context.chessColors.isLight;
    final scene = PremiumScene.forReason(reason);
    // On the scene the cards need a little more body to stay readable.
    final onScene = PremiumTone.scene.copyWith(tile: const Color(0x21FFFFFF));
    final offer = light ? Colors.white : const Color(0xFF0F1A2C);
    final line = light ? tone.edge : const Color(0xFF2C3B57);
    final benefits = _benefits;
    final checks = [
      'No ads',
      for (final (benefit, label) in const [
        (PremiumBenefit.favorites, 'Unlimited favorites'),
        (PremiumBenefit.events, 'Every finished event'),
        (PremiumBenefit.games, '100,000 synced games'),
      ])
        if (benefit != _tapped && !benefits.contains(benefit)) label,
      if (reason != DesktopAccessReason.premiumPgnCopy &&
          reason != DesktopAccessReason.premiumPgnImport)
        'PGN import and export',
    ].take(3);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide =
            constraints.maxWidth >= _wideFrom &&
            MediaQuery.textScalerOf(context).scale(14) <= 17;
        final narrow = constraints.maxWidth < 400;
        final inset = wide ? 28.0 : (narrow ? 18.0 : 26.0);
        final heading = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              // The close button sits over the stacked heading's corner.
              padding: EdgeInsets.only(right: wide ? 0 : 40),
              child: PremiumHeadline(
                emphasis == null ? headline : '$headline,',
                second: emphasis,
                size: wide ? 42 : (narrow ? 32 : 36),
                color: onScene.ink,
                emphasis: onScene.emphasis,
              ),
            ),
            if (capacity != null) ...[
              const SizedBox(height: 14),
              _Capacity(capacity!),
            ],
            if (detail != null) ...[
              const SizedBox(height: 10),
              Text(
                detail!,
                style: TextStyle(
                  color: onScene.quiet,
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
            ],
          ],
        );
        // The pieces stand above the headline, unless the window is short.
        final tall = MediaQuery.sizeOf(context).height >= 760;
        final body =
            wide
                ? IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 584,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: PremiumSceneBackdrop(
                                scene,
                                lift: tall ? .3 : .34,
                                fadeFrom: tall ? 90 : 10,
                                fadeTo: tall ? 244 : 144,
                                veil: .88,
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                inset,
                                tall ? 196 : 104,
                                inset,
                                24,
                              ),
                              child: Column(
                                // A taller offer gives the scene more room.
                                mainAxisAlignment: MainAxisAlignment.end,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 20,
                                children: [
                                  heading,
                                  PremiumBenefitGrid(
                                    benefits: benefits,
                                    tone: onScene,
                                    columns: 2,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 414,
                        child: ColoredBox(
                          color: offer,
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(inset, 28, inset, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Spacer(),
                                ...children,
                                const Spacer(),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 7,
                                    children: [
                                      for (final check in checks)
                                        PremiumChecks([check], tone: tone),
                                    ],
                                  ),
                                ),
                                ...footer,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
                : ColoredBox(
                  color: offer,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Stack(
                        children: [
                          Positioned.fill(
                            child: PremiumSceneBackdrop(
                              scene,
                              lift: .31,
                              fadeFrom: 8,
                              fadeTo: 118,
                              veil: .86,
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.fromLTRB(inset, 84, inset, 16),
                            child: heading,
                          ),
                        ],
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(inset, 14, inset, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // A phone browser shows about 550 to 750 px. The price
                            // and its button come first so neither is cut off.
                            ...children,
                            const SizedBox(height: 14),
                            PremiumBenefitGrid(
                              benefits: benefits,
                              // Cards on the offer's own surface need their fill.
                              tone:
                                  light
                                      ? tone.copyWith(
                                        tile: const Color(0xFFEDF5FB),
                                      )
                                      : tone,
                              columns:
                                  MediaQuery.textScalerOf(context).scale(14) >
                                          20
                                      ? 1
                                      : 2,
                              brief: true,
                              gap: 8,
                            ),
                            const SizedBox(height: 12),
                            PremiumChecks(
                              checks.take(2).toList(),
                              tone: tone,
                              alignment: WrapAlignment.center,
                            ),
                            ...footer,
                          ],
                        ),
                      ),
                    ],
                  ),
                );
        return DecoratedBox(
          decoration: BoxDecoration(
            color: offer,
            border: Border.all(color: line),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Stack(
            children: [
              DesktopScrollHost(child: SingleChildScrollView(child: body)),
              // Keep dismissal visible at large text sizes and short heights.
              Positioned(
                top: 12,
                right: 14,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: offer.withValues(alpha: .86),
                    shape: BoxShape.circle,
                  ),
                  child: DesktopDialogIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    onPress: () => Navigator.of(context).maybePop(),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The used-up free allowance, in the paywall's own words.
class _Capacity extends StatelessWidget {
  const _Capacity(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
    decoration: BoxDecoration(
      color: const Color(0xFFF4F8FA),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFD9E3EA)),
    ),
    child: Row(
      spacing: 10,
      children: [
        const Icon(
          Icons.lock_outline_rounded,
          size: 18,
          color: Color(0xFF00658A),
        ),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: Color(0xFF0B1A24),
              fontSize: 14.5,
              height: 1.35,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    ),
  );
}

/// The store edition lists subscription benefits beside its prices.
const kPremiumPlanBenefits = <String>[
  'Full games, databases and player profiles',
  'Unlimited game reports, saves and favorites',
  'Advanced Explorer, opening trees and preparation',
  'Play, engine tournaments and more Botvinnik access',
];

/// One checked line of [kPremiumPlanBenefits].
class PremiumPlanBenefit extends StatelessWidget {
  const PremiumPlanBenefit(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.check_rounded,
          size: 16,
          color: context.chessColors.secondary,
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ),
      ],
    ),
  );
}

/// One plan's price at a time, with Annual and Monthly one tap apart.
class WebPremiumPlans extends StatelessWidget {
  const WebPremiumPlans({
    super.key,
    required this.quotes,
    required this.interval,
    required this.onChanged,
    this.sale = false,
    this.savings = 0,
    this.unpriced,
  });

  /// The regional price of each plan, or null until it is known.
  final ({PremiumQuote month, PremiumQuote year})? quotes;
  final String interval;
  final ValueChanged<String>? onChanged;

  /// HOLIDAYS27 is running and [quotes] carry its price.
  final bool sale;

  /// What Annual saves over twelve regular months, in percent.
  final int savings;

  /// Shown in the price's place while [quotes] is null.
  final Widget? unpriced;

  @override
  Widget build(BuildContext context) {
    final tone = PremiumTone.of(context);
    final quote = interval == 'year' ? quotes?.year : quotes?.month;
    final note =
        sale
            ? 'Holiday price: 27% off your first payment'
            : savings > 0
            ? 'Annual costs $savings% less than paying monthly'
            : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (note != null) ...[
          Padding(
            // Leaves the close button its corner beside the benefits.
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              spacing: 8,
              children: [
                Icon(Icons.sell_outlined, size: 16, color: tone.deal),
                Expanded(
                  child: Text(
                    note,
                    style: TextStyle(
                      color: tone.deal,
                      fontSize: 13.5,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ] else
          const SizedBox(height: 30),
        PremiumPlanSwitch<String>(
          plans: const ['year', 'month'],
          selected: interval,
          title: (plan) => plan == 'year' ? 'Annual' : 'Monthly',
          tone: tone,
          onChanged: onChanged,
        ),
        const SizedBox(height: 20),
        if (quote != null)
          PremiumPrice(quote, tone: tone)
        else
          unpriced ??
              Text(
                'Checking local prices…',
                style: TextStyle(color: tone.quiet, fontSize: 14, height: 1.5),
              ),
      ],
    );
  }
}

/// The alternative to a subscription. Keep time limits and reward status
/// beside the action, including when an ad closes without a reward.
class WebPremiumAdOffer extends StatelessWidget {
  const WebPremiumAdOffer({
    super.key,
    required this.label,
    required this.onPress,
    this.message,
  });

  final String label;
  final VoidCallback? onPress;
  final String? message;

  @override
  Widget build(BuildContext context) => _row(context, PremiumTone.of(context));

  Widget _row(BuildContext context, PremiumTone tone) => FTheme(
    data: context.chessColors.forui,
    child: Padding(
      padding: const EdgeInsets.only(top: 8),
      child: FButton.raw(
        style: FButtonStyle.ghost(
          (style) => style.copyWith(
            decoration: FWidgetStateMap({
              WidgetState.hovered | WidgetState.focused: BoxDecoration(
                color: tone.track,
                borderRadius: BorderRadius.circular(16),
              ),
              WidgetState.any: BoxDecoration(
                color: tone.plot,
                borderRadius: BorderRadius.circular(16),
              ),
            }),
          ),
        ),
        onPress: onPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(
                Icons.play_circle_outline_rounded,
                size: 24,
                color: context.chessColors.foreground,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 14,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        message ?? '10 min on eligible tools · Ends on reload',
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: context.chessColors.secondary,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The membership check under the offer.
///
/// A browser visitor has no membership to refresh, so [signIn] replaces the
/// refresh link with "Already Premium? Sign in" for them.
class WebPremiumRefresh extends StatelessWidget {
  const WebPremiumRefresh({
    super.key,
    required this.onPress,
    required this.refreshing,
    this.signIn = false,
  });

  final VoidCallback? onPress;
  final bool refreshing;

  /// Offer sign-in instead of a membership refresh.
  final bool signIn;

  @override
  Widget build(BuildContext context) => FTheme(
    data: context.chessColors.forui,
    child: Center(
      child: FButton(
        onPress: onPress,
        mainAxisSize: MainAxisSize.min,
        prefix: Icon(
          signIn ? Icons.login_rounded : Icons.refresh_rounded,
          size: 16,
          color: PremiumTone.of(context).emphasis,
        ),
        style: desktopDialogButtonStyle(
          context,
          tone: DesktopDialogButtonTone.ghost,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
        ),
        child: Flexible(
          child: Text(
            signIn
                ? 'Already Premium? Sign in'
                : refreshing
                ? 'Refreshing…'
                : 'Refresh membership',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: PremiumTone.of(context).emphasis,
              fontSize: 13.5,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    ),
  );
}

class WebPremiumCheckoutButton extends StatelessWidget {
  const WebPremiumCheckoutButton({
    super.key,
    required this.label,
    required this.onPress,
    this.autofocus = false,
    this.tone,
  });
  final String label;
  final VoidCallback? onPress;
  final bool autofocus;

  /// Set on the button that buys a plan: the surface's accent, full round.
  final PremiumTone? tone;

  @override
  Widget build(BuildContext context) {
    final plan = tone;
    final radius = BorderRadius.circular(plan == null ? 8 : 27);
    return FTheme(
      data: context.chessColors.forui,
      child: FButton(
        onPress: onPress,
        autofocus: autofocus,
        style: FButtonStyle.primary(
          (style) => style.copyWith(
            decoration: FWidgetStateMap({
              WidgetState.disabled: BoxDecoration(
                color: context.chessColors.hover,
                borderRadius: radius,
              ),
              WidgetState.hovered | WidgetState.focused: BoxDecoration(
                color:
                    plan == null
                        ? context.chessColors.foreground.withValues(alpha: 0.9)
                        : Color.lerp(plan.accent, Colors.white, .18),
                borderRadius: radius,
              ),
              WidgetState.any: BoxDecoration(
                color: plan?.accent ?? context.chessColors.foreground,
                borderRadius: radius,
              ),
            }),
            contentStyle:
                (content) => content.copyWith(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 15,
                  ),
                ),
          ),
        ),
        child: Flexible(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color:
                  onPress == null
                      ? context.chessColors.secondary
                      : plan?.onAccent ?? context.chessColors.background,
              fontSize: plan == null ? 14 : 17,
              height: plan == null ? null : 1.35,
              fontWeight: plan == null ? FontWeight.w600 : FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
