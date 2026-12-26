import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/theme/app_theme.dart';

/// Shared presentation for browser and direct-download desktop subscriptions.
/// Membership, prices and checkout remain owned by DesktopPaywallView.
/// The Mac App Store edition uses its own store-supplied plans.
///
/// The tapped feature leads, in a picture and in words, then what else Premium
/// adds and what Free includes. A wide window shows the offer beside them; a
/// phone, a narrow window or large text shows it under the picture.
class WebPremiumPaywall extends StatelessWidget {
  const WebPremiumPaywall({
    super.key,
    required this.headline,
    required this.emphasis,
    required this.scene,
    required this.children,
    this.footer = const [],
    this.country,
    this.players = const [],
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
  final String emphasis;

  final PaywallScene scene;

  /// ISO or FIDE code of the country a [PaywallSubject.flag] shows.
  final String? country;

  /// The reader's favorites, for a [PaywallSubject.lineup].
  final List<FavoritePlayer> players;

  /// "3 of 3 favorite players used"
  final String? capacity;
  final String? detail;

  /// Keeps the benefit that opened the paywall out of the extra ones.
  final DesktopAccessReason? reason;

  /// The price, its button, its terms and the ad.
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
    final offer = light ? Colors.white : const Color(0xFF0F1A2C);
    final line = light ? tone.edge : const Color(0xFF2C3B57);
    final benefits = _benefits;
    final checks =
        [
          // The store edition has none to remove.
          if (kIsWeb || !isMacAppStore) 'No ads',
          for (final (benefit, label) in const [
            (PremiumBenefit.favorites, 'Unlimited favorites'),
            (PremiumBenefit.events, 'Every finished event'),
            (PremiumBenefit.games, '100,000 synced games'),
          ])
            if (benefit != _tapped && !benefits.contains(benefit)) label,
          if (reason != DesktopAccessReason.premiumPgnCopy &&
              reason != DesktopAccessReason.premiumPgnImport)
            'PGN import and export',
        ].take(2).toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide =
            constraints.maxWidth >= _wideFrom &&
            MediaQuery.textScalerOf(context).scale(14) <= 17;
        final narrow = constraints.maxWidth < 400;
        final inset = wide ? 28.0 : (narrow ? 18.0 : 26.0);
        final heading = [
          if (capacity != null) ...[
            Center(child: _Capacity(capacity!)),
            const SizedBox(height: 12),
          ],
          PremiumHeadline(
            headline,
            second: emphasis,
            size: wide ? 44 : (narrow ? 34 : 38),
            color: PremiumTone.scene.ink,
            emphasis: PremiumTone.scene.emphasis,
            align: TextAlign.center,
          ),
          if (detail != null) ...[
            SizedBox(height: wide ? 10 : 6),
            Text(
              detail!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFFE3EEF4),
                fontSize: 14.5,
                height: 1.4,
              ),
            ),
          ],
        ];
        PaywallSceneLayout picture({
          required List<Widget> words,
          required EdgeInsets padding,
          required double least,
          double most = double.infinity,
          Widget? offer,
        }) => PaywallSceneLayout(
          window: constraints.maxHeight,
          least: least,
          most: most,
          backdrop: PaywallBackdrop(scene),
          picture: PaywallPicture(scene, country: country, players: players),
          words: Padding(
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: words,
            ),
          ),
          offer: offer,
        );
        final body =
            wide
                ? IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 584,
                        child: picture(
                          least: 262,
                          padding: EdgeInsets.fromLTRB(inset, 0, inset, 22),
                          words: [
                            ...heading,
                            const SizedBox(height: 20),
                            _Extras(benefits, checks),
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
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [...children, ...footer],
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
                      picture(
                        least: 60,
                        most: 250,
                        padding: EdgeInsets.fromLTRB(inset, 0, inset, 16),
                        words: heading,
                        // A phone browser shows about 550 to 750 px. The price
                        // and its button come first so neither is cut off.
                        offer: Padding(
                          padding: EdgeInsets.fromLTRB(inset, 14, inset, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: children,
                          ),
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(inset, 0, inset, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            PremiumBenefitGrid(
                              benefits: benefits,
                              // Cards on the offer's own surface need a fill.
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
                              checks,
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
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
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

/// What else Premium adds, each beside what Free includes.
class _Extras extends StatelessWidget {
  const _Extras(this.benefits, this.others);

  final List<PremiumBenefit> benefits;
  final List<String> others;

  @override
  Widget build(BuildContext context) {
    const tone = PremiumTone.scene;
    Widget cell(String title, [String? free]) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 9,
      children: [
        Icon(Icons.check_rounded, size: 18, color: tone.deal),
        Expanded(
          child: Text.rich(
            TextSpan(
              text: title,
              children: [
                if (free != null)
                  TextSpan(
                    text: '\n$free',
                    style: TextStyle(
                      color: tone.quiet,
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
              ],
            ),
            style: TextStyle(
              color: tone.ink,
              fontSize: 14.5,
              height: 1.35,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
    final cells = [
      for (final benefit in benefits) cell(benefit.title, benefit.free),
      for (final other in others) cell(other),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0x17FFFFFF),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x24FFFFFF)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
        child: Column(
          spacing: 12,
          children: [
            for (var i = 0; i < cells.length; i += 2)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 14,
                children: [
                  for (final cell in cells.skip(i).take(2))
                    Expanded(child: cell),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// The used-up free allowance, over the paywall's picture.
class _Capacity extends StatelessWidget {
  const _Capacity(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 8, 15, 8),
    decoration: BoxDecoration(
      color: const Color(0x9E050B11),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0x2EFFFFFF)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        Icon(
          Icons.lock_outline_rounded,
          size: 16,
          color: PremiumTone.scene.emphasis,
        ),
        Flexible(
          child: Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              height: 1.35,
              fontWeight: FontWeight.w600,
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
    this.trialNote,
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
  final String? trialNote;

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
        if (trialNote != null) ...[
          const SizedBox(height: 8),
          Text(
            trialNote!,
            style: TextStyle(color: tone.quiet, fontSize: 13, height: 1.4),
          ),
        ],
      ],
    );
  }
}

/// The alternative to a subscription: a small gray button that hugs its words,
/// plainly one to press and no rival to the purchase above it. Its limit, or
/// why the last ad gave nothing, stands under it.
class WebPremiumAdOffer extends StatelessWidget {
  const WebPremiumAdOffer({
    super.key,
    required this.label,
    required this.onPress,
    this.busy = false,
    this.message,
    this.warning = false,
  });

  final String label;
  final VoidCallback? onPress;
  final bool busy;
  final String? message;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final tone = PremiumTone.of(context);
    final ink = onPress == null ? tone.quiet : tone.ink;
    BoxDecoration fill(Color color) =>
        BoxDecoration(color: color, borderRadius: BorderRadius.circular(18));
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          FTheme(
            data: context.chessColors.forui,
            child: FButton(
              mainAxisSize: MainAxisSize.min,
              onPress: onPress,
              prefix:
                  busy
                      ? SizedBox.square(
                        dimension: 14,
                        child: DesktopSpinner(strokeWidth: 1.6, color: ink),
                      )
                      : Icon(Icons.play_arrow_rounded, size: 19, color: ink),
              style: FButtonStyle.ghost(
                (style) => style.copyWith(
                  decoration: FWidgetStateMap({
                    WidgetState.disabled: fill(tone.track),
                    WidgetState.hovered | WidgetState.focused: fill(
                      Color.lerp(tone.track, tone.ink, .12)!,
                    ),
                    WidgetState.any: fill(tone.track),
                  }),
                  contentStyle:
                      (content) => content.copyWith(
                        padding: const EdgeInsets.fromLTRB(11, 8, 16, 8),
                        spacing: 6,
                      ),
                ),
              ),
              child: Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: ink,
                    fontSize: 13.5,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
          Semantics(
            liveRegion: true,
            child:
                warning && message != null
                    ? _AdWarning(message!)
                    : Text(
                      message ?? 'Ends if you reload the page.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: tone.quiet,
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
          ),
        ],
      ),
    );
  }
}

class _AdWarning extends StatelessWidget {
  const _AdWarning(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    final banner = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFB4232D),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          height: 1.35,
        ),
      ),
    );
    if (MediaQuery.disableAnimationsOf(context)) return banner;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: .78, end: 1.0),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
      builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
      child: banner,
    );
  }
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
