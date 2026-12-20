import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/png_asset.dart';

/// Shared presentation for browser and direct-download desktop subscriptions.
/// Membership, prices and checkout remain owned by DesktopPaywallView.
/// The Mac App Store edition uses its own store-supplied plans.
class WebPremiumPaywall extends StatelessWidget {
  const WebPremiumPaywall({
    super.key,
    required this.headline,
    required this.children,
    this.detail,
  });

  static const maxWidth = 480.0;
  static double maxHeight(double windowHeight) =>
      (windowHeight * .9).clamp(0.0, 800.0);

  final String headline;
  final String? detail;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final narrow = constraints.maxWidth < 400;
      final inset = narrow ? 18.0 : 26.0;
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: const Alignment(.15, -.38),
            colors: [
              context.chessColors.accent.withValues(alpha: .105),
              context.chessColors.accent.withValues(alpha: 0),
            ],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Keep dismissal visible at large text sizes and short heights.
            Padding(
              padding: EdgeInsets.fromLTRB(inset, narrow ? 12 : 16, 14, 10),
              child: Row(
                children: [
                  Image.asset(
                    PngAsset.premium2Icon,
                    width: 20,
                    height: 20,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'ChessEver Premium',
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                  ),
                  DesktopDialogIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    onPress: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
            ),
            Flexible(
              child: DesktopScrollHost(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(inset, 2, inset, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          headline,
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontSize: narrow ? 23 : 27,
                            height: 1.18,
                            letterSpacing: -.65,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (detail != null) ...[
                        const SizedBox(height: 7),
                        Text(
                          detail!,
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ],
                      SizedBox(height: narrow ? 16 : 20),
                      ...children,
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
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

/// Show both actual charges, with the monthly equivalent of an annual plan.
class WebPremiumPlans extends StatelessWidget {
  const WebPremiumPlans({
    super.key,
    required this.pricing,
    required this.interval,
    required this.showsTrial,
    required this.onChanged,
  });

  final DesktopResolvedPricing? pricing;
  final String interval;
  final bool showsTrial;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final resolved = pricing;
    final tier = resolved?.pricing;
    final monthly = interval == 'month';
    String amount(double value) =>
        DesktopPricing.formatAmount(value, resolved!.currencyCode);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PlanChoice(
          label: 'Monthly',
          selected: monthly,
          price: tier == null ? '—' : amount(tier.monthlyAmount),
          unit: 'per month',
          onPress: onChanged == null ? null : () => onChanged!('month'),
        ),
        const SizedBox(height: 10),
        _PlanChoice(
          label: 'Annual',
          selected: !monthly,
          price: tier == null ? '—' : amount(tier.annualAmount),
          unit: 'per year',
          detail:
              tier == null
                  ? null
                  : '${amount(tier.annualMonthlyEquivalent)} per month',
          // This comparison uses twelve full-price months.
          savings: tier?.annualSavingsPercent ?? 0,
          onPress: onChanged == null ? null : () => onChanged!('year'),
        ),
        if (showsTrial && DesktopPricing.trialDays > 0) ...[
          const SizedBox(height: 10),
          Text(
            '${DesktopPricing.trialDays} days free before your first payment.',
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 12,
            ),
          ),
        ],
      ],
    );
  }
}

class _PlanChoice extends StatelessWidget {
  const _PlanChoice({
    required this.label,
    required this.price,
    required this.unit,
    required this.selected,
    required this.onPress,
    this.detail,
    this.savings = 0,
  });

  final String label;
  final String price;
  final String unit;
  final String? detail;
  final int savings;
  final bool selected;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) {
    final description = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 9,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              label,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 16,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
            if (savings > 0)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: context.chessColors.positive.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  child: Text(
                    'Save $savings%',
                    style: TextStyle(
                      color: context.chessColors.positive,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (detail != null) ...[
          const SizedBox(height: 4),
          Text(
            detail!,
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 12.5,
              height: 1.35,
            ),
          ),
        ],
      ],
    );
    BoxDecoration frame({bool hover = false}) => BoxDecoration(
      color:
          selected
              ? context.chessColors.accent.withValues(alpha: hover ? .16 : .10)
              : hover
              ? context.chessColors.hover
              : context.chessColors.background,
      borderRadius: BorderRadius.circular(11),
      border: Border.all(
        color:
            selected
                ? context.chessColors.accent
                : context.chessColors.foreground.withValues(
                  alpha: hover ? .40 : .14,
                ),
        width: selected ? 1.5 : 1,
      ),
    );

    return FTheme(
      data: context.chessColors.forui,
      child: Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: FButton.raw(
          onPress: onPress,
          style: FButtonStyle.ghost(
            (style) => style.copyWith(
              decoration: FWidgetStateMap({
                WidgetState.hovered | WidgetState.focused: frame(hover: true),
                WidgetState.any: frame(),
              }),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 20,
                  color:
                      selected
                          ? context.chessColors.accent
                          : context.chessColors.hint,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, bounds) {
                      final scale =
                          MediaQuery.textScalerOf(context).scale(14) / 14;
                      final stacked = bounds.maxWidth < 216 * scale;
                      final amount = _charge(context, stacked);
                      return stacked
                          ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              description,
                              const SizedBox(height: 6),
                              amount,
                            ],
                          )
                          : Row(
                            children: [
                              Expanded(flex: 3, child: description),
                              const SizedBox(width: 8),
                              Expanded(flex: 2, child: amount),
                            ],
                          );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _charge(BuildContext context, bool stacked) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment:
        stacked ? CrossAxisAlignment.start : CrossAxisAlignment.end,
    children: [
      Text(
        price,
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: 22,
          fontWeight: FontWeight.w600,
          height: 1.2,
          letterSpacing: -.4,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
      const SizedBox(height: 2),
      Text(
        unit,
        style: TextStyle(
          color: context.chessColors.secondary,
          fontSize: 12,
          height: 1.3,
        ),
      ),
    ],
  );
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
  Widget build(BuildContext context) => FTheme(
    data: context.chessColors.forui,
    child: Padding(
      padding: const EdgeInsets.only(top: 8),
      child: FButton.raw(
        style: desktopDialogButtonStyle(
          context,
          tone: DesktopDialogButtonTone.secondary,
          radius: 11,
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

/// Keep renewal information and the membership check on one line when possible.
///
/// A browser visitor has no membership to refresh, so [signIn] replaces the
/// refresh link with "Already Premium? Sign in" for them.
class WebPremiumRefresh extends StatelessWidget {
  const WebPremiumRefresh({
    super.key,
    required this.onPress,
    required this.refreshing,
    required this.showsTrial,
    this.signIn = false,
  });

  final VoidCallback? onPress;
  final bool refreshing;
  final bool showsTrial;

  /// Offer sign-in instead of a membership refresh.
  final bool signIn;

  @override
  Widget build(BuildContext context) => FTheme(
    data: context.chessColors.forui,
    child: Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      children: [
        Text(
          showsTrial && DesktopPricing.trialDays > 0
              ? DesktopPricing.premiumAssuranceLabel(showsTrial: true)
              : 'Cancel anytime',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: context.chessColors.secondary,
            fontSize: 12.5,
            height: 1.4,
          ),
        ),
        FButton(
          onPress: onPress,
          mainAxisSize: MainAxisSize.min,
          prefix: Icon(
            signIn ? Icons.login_rounded : Icons.refresh_rounded,
            size: 16,
            color: context.chessColors.accent,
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
                color: context.chessColors.accent,
                fontSize: 12.5,
                height: 1.4,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class WebPremiumCheckoutButton extends StatelessWidget {
  const WebPremiumCheckoutButton({
    super.key,
    required this.label,
    required this.onPress,
    this.autofocus = false,
    this.isPlanAction = false,
  });
  final String label;
  final VoidCallback? onPress;
  final bool autofocus;
  final bool isPlanAction;

  @override
  Widget build(BuildContext context) => FTheme(
    data: context.chessColors.forui,
    child: FButton(
      onPress: onPress,
      autofocus: autofocus,
      suffix:
          isPlanAction && onPress != null
              ? Icon(
                Icons.arrow_forward_rounded,
                size: 18,
                color: context.chessColors.background,
              )
              : null,
      style: FButtonStyle.primary(
        (style) => style.copyWith(
          decoration: FWidgetStateMap({
            WidgetState.disabled: BoxDecoration(
              color: context.chessColors.hover,
              borderRadius: BorderRadius.circular(8),
            ),
            WidgetState.hovered | WidgetState.focused: BoxDecoration(
              color:
                  isPlanAction
                      ? Color.lerp(
                        context.chessColors.accent,
                        context.chessColors.foreground,
                        .22,
                      )
                      : context.chessColors.foreground.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(8),
            ),
            WidgetState.any: BoxDecoration(
              color:
                  isPlanAction
                      ? context.chessColors.accent
                      : context.chessColors.foreground,
              borderRadius: BorderRadius.circular(8),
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
                    : context.chessColors.background,
            fontSize: isPlanAction ? 15 : 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}
