import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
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
    required this.subtitle,
    required this.children,
    this.contextDetail,
    this.capacityLine,
  });

  static const maxWidth = 856.0;
  static double maxHeight(double windowHeight) =>
      (windowHeight * .9).clamp(0.0, 800.0);

  final String subtitle;
  final String? contextDetail;
  final String? capacityLine;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide =
          constraints.maxWidth >= 760 &&
          MediaQuery.textScalerOf(context).scale(14) <= 18;
      final panelWidth = wide ? constraints.maxWidth * .48 : 0.0;
      final headlineSize =
          wide
              ? 28.0
              : constraints.maxWidth < 320
              ? 20.0
              : 23.0;
      final intro = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              subtitle,
              style: TextStyle(
                color: kWhiteColor,
                fontSize: headlineSize,
                height: 1.18,
                letterSpacing: -.65,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (contextDetail != null) ...[
            const SizedBox(height: 10),
            Text(
              contextDetail!,
              style: const TextStyle(
                color: kWhiteColor70,
                fontSize: 14,
                height: 1.48,
              ),
            ),
          ],
          if (capacityLine != null) ...[
            const SizedBox(height: 8),
            Text(
              capacityLine!,
              style: const TextStyle(
                color: kWhiteColor,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      );
      final checkout = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );

      // Keep dismissal fixed while plans and messages share one scroll
      // position. On narrow screens put checkout before the benefits.
      final body =
          wide
              ? _wideBody(panelWidth, intro, checkout)
              : Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    intro,
                    const SizedBox(height: 16),
                    checkout,
                    const Divider(height: 26, color: kDividerColor),
                    const _Benefits(compact: true),
                  ],
                ),
              );

      return SizedBox(
        width: wide ? constraints.maxWidth : 520,
        child: Stack(
          children: [
            if (wide)
              Positioned(
                top: 0,
                bottom: 0,
                left: 0,
                width: panelWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color.alphaBlend(
                          kPrimaryColor.withValues(alpha: .12),
                          kBackgroundColor,
                        ),
                        kBackgroundColor,
                      ],
                    ),
                    border: const Border(
                      right: BorderSide(color: kDividerColor),
                    ),
                  ),
                ),
              ),

            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _header(context, panelWidth),
                Flexible(
                  child: DesktopScrollHost(
                    child: SingleChildScrollView(child: body),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );

  Widget _header(BuildContext context, double panelWidth) {
    final wide = panelWidth > 0;
    return Padding(
      padding:
          wide
              ? const EdgeInsets.fromLTRB(28, 22, 14, 20)
              : const EdgeInsets.fromLTRB(20, 12, 14, 10),
      child: Row(
        children: [
          if (wide) ...[
            SizedBox(width: panelWidth, child: const _Brand()),
            const Expanded(
              child: Text(
                'Choose your plan',
                style: TextStyle(
                  color: kWhiteColor,
                  fontSize: 19,
                  letterSpacing: -.3,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ] else
            const Expanded(child: _Brand()),
          DesktopDialogIconButton(
            icon: Icons.close_rounded,
            tooltip: 'Close',
            onPress: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }

  Widget _wideBody(double panelWidth, Widget intro, Widget checkout) => Stack(
    children: [
      Positioned(
        left: 0,
        bottom: 0,
        width: panelWidth,
        child: SvgPicture.asset(
          'assets/svgs/premium_board.svg',
          excludeFromSemantics: true,
        ),
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: panelWidth,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  intro,
                  const SizedBox(height: 26),
                  const _Benefits(),
                  // Reserve the illustration's height even before it loads.
                  SizedBox(height: panelWidth * .4),
                ],
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 0, 28, 22),
              child: checkout,
            ),
          ),
        ],
      ),
    ],
  );
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Image.asset(
        PngAsset.premium2Icon,
        width: 22,
        height: 22,
        excludeFromSemantics: true,
      ),
      const SizedBox(width: 11),
      const Expanded(
        child: Text(
          'ChessEver Premium',
          style: TextStyle(
            color: kWhiteColor,
            fontSize: 16,
            fontWeight: FontWeight.w600,
            height: 1.2,
          ),
        ),
      ),
    ],
  );
}

class _Benefits extends StatelessWidget {
  const _Benefits({this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Every plan includes',
        style: TextStyle(
          fontSize: 14,
          color: kWhiteColor,
          fontWeight: FontWeight.w600,
        ),
      ),
      SizedBox(height: compact ? 10 : 14),
      for (final benefit in kPremiumPlanBenefits)
        PremiumPlanBenefit(benefit, highlighted: true, compact: compact),
    ],
  );
}

/// What every Premium plan unlocks, in every edition. The Mac App Store
/// paywall shows the same list beside its prices (App Review 3.1.2(c)).
const kPremiumPlanBenefits = <String>[
  'Full games, databases and player profiles',
  'Unlimited game reports, saves and favorites',
  'Advanced Explorer, opening trees and preparation',
  'Play, engine tournaments and more Botvinnik access',
];

/// One checked line of [kPremiumPlanBenefits].
class PremiumPlanBenefit extends StatelessWidget {
  const PremiumPlanBenefit(
    this.title, {
    super.key,
    this.highlighted = false,
    this.compact = false,
  });
  final String title;
  final bool highlighted;
  final bool compact;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      bottom:
          compact
              ? 8
              : highlighted
              ? 12
              : 9,
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.check_rounded,
          size: highlighted ? 18 : 16,
          color: highlighted ? kPrimaryColor : kWhiteColor70,
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color:
                  highlighted
                      ? kWhiteColor.withValues(alpha: .85)
                      : kWhiteColor70,
              fontSize: highlighted && !compact ? 13 : 12,
              letterSpacing: highlighted ? -.1 : null,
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
            style: const TextStyle(color: kWhiteColor70, fontSize: 12),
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
              style: const TextStyle(
                color: kWhiteColor,
                fontSize: 16,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
            if (savings > 0)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: kPositiveColor.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  child: Text(
                    'Save $savings%',
                    style: const TextStyle(
                      color: kPositiveColor,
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
            style: const TextStyle(
              color: kWhiteColor70,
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
              ? kPrimaryColor.withValues(alpha: hover ? .16 : .10)
              : hover
              ? kBlack3Color
              : kBackgroundColor,
      borderRadius: BorderRadius.circular(11),
      border: Border.all(
        color:
            selected
                ? kPrimaryColor
                : kWhiteColor.withValues(alpha: hover ? .40 : .14),
        width: selected ? 1.5 : 1,
      ),
    );

    return FTheme(
      data: FThemes.zinc.dark,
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
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 20,
                  color: selected ? kPrimaryColor : kSubtleIconColor,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, bounds) {
                      final scale =
                          MediaQuery.textScalerOf(context).scale(14) / 14;
                      final stacked = bounds.maxWidth < 216 * scale;
                      final amount = _charge(stacked);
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

  Widget _charge(bool stacked) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment:
        stacked ? CrossAxisAlignment.start : CrossAxisAlignment.end,
    children: [
      Text(
        price,
        style: const TextStyle(
          color: kWhiteColor,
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
        style: const TextStyle(color: kWhiteColor70, fontSize: 12, height: 1.3),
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
    data: FThemes.zinc.dark,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        const Row(
          children: [
            Expanded(child: Divider(height: 1, color: kDividerColor)),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'or',
                style: TextStyle(color: kWhiteColor70, fontSize: 12),
              ),
            ),
            Expanded(child: Divider(height: 1, color: kDividerColor)),
          ],
        ),
        const SizedBox(height: 14),
        FButton(
          style: desktopDialogButtonStyle(
            tone: DesktopDialogButtonTone.secondary,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          ),
          onPress: onPress,
          prefix: const Icon(
            Icons.play_circle_outline_rounded,
            size: 20,
            color: kWhiteColor,
          ),
          child: Flexible(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: kWhiteColor,
                fontSize: 13.5,
                height: 1.3,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(height: 9),
        Semantics(
          liveRegion: true,
          child: Text(
            message ??
                'Eligible tools only. Access ends if you reload this tab.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: kWhiteColor70,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ),
      ],
    ),
  );
}

/// A secondary action with a wrapping label at larger text sizes.
class WebPremiumRefresh extends StatelessWidget {
  const WebPremiumRefresh({
    super.key,
    required this.onPress,
    required this.refreshing,
  });

  final VoidCallback? onPress;
  final bool refreshing;

  @override
  Widget build(BuildContext context) => FTheme(
    data: FThemes.zinc.dark,
    child: FButton(
      onPress: onPress,
      style: desktopDialogButtonStyle(tone: DesktopDialogButtonTone.ghost),
      child: Flexible(
        child: Text.rich(
          TextSpan(
            children: [
              if (!refreshing) const TextSpan(text: 'Already Premium?  '),
              TextSpan(
                text: refreshing ? 'Refreshing…' : 'Refresh',
                style: const TextStyle(
                  color: kPrimaryColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          style: const TextStyle(
            color: kWhiteColor70,
            fontSize: 13,
            height: 1.4,
            fontWeight: FontWeight.w400,
          ),
          textAlign: TextAlign.center,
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
    this.isPlanAction = false,
  });
  final String label;
  final VoidCallback? onPress;
  final bool autofocus;
  final bool isPlanAction;

  @override
  Widget build(BuildContext context) => FTheme(
    data: FThemes.zinc.dark,
    child: FButton(
      onPress: onPress,
      autofocus: autofocus,
      suffix:
          isPlanAction && onPress != null
              ? const Icon(
                Icons.arrow_forward_rounded,
                size: 18,
                color: kBackgroundColor,
              )
              : null,
      style: FButtonStyle.primary(
        (style) => style.copyWith(
          decoration: FWidgetStateMap({
            WidgetState.disabled: BoxDecoration(
              color: kBlack3Color,
              borderRadius: BorderRadius.circular(8),
            ),
            WidgetState.hovered | WidgetState.focused: BoxDecoration(
              color:
                  isPlanAction
                      ? Color.lerp(kPrimaryColor, kWhiteColor, .22)
                      : kWhiteColor.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(8),
            ),
            WidgetState.any: BoxDecoration(
              color: isPlanAction ? kPrimaryColor : kWhiteColor,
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
            color: onPress == null ? kWhiteColor70 : kBackgroundColor,
            fontSize: isPlanAction ? 15 : 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}
