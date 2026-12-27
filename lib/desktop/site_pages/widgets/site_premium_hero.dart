import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/site_pages/widgets/gift_scene.dart';
import 'package:chessever/desktop/site_pages/widgets/site_marketing_layout.dart'
    show kSiteSectionBodyKey;
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/holiday_strip.dart';

/// The Premium page's first screen while the holiday sale runs: the winter
/// square with one offer card, so the price and the button never sit below
/// the art or a coupon box.
class SitePremiumWinterHero extends StatelessWidget {
  const SitePremiumWinterHero({
    super.key,
    required this.width,
    required this.wide,
    required this.offer,
  });

  final double width;
  final bool wide;
  final Widget offer;

  static const _sky = Color(0xFF0E171D);

  // The art is 480×216. Its cabin roof starts 38 rows down.
  static const _artWidth = 480.0;
  static const _artHeight = 216.0;

  /// The nearest scale to [wanted] that keeps every art pixel a whole number
  /// of device pixels.
  static double _snap(double wanted, double ratio, {bool up = false}) =>
      math.max(
        1,
        up ? (wanted * ratio - .15).ceil() : (wanted * ratio).round(),
      ) /
      ratio;

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final light = context.chessColors.isLight;
    final double sceneWidth, left, top, height;
    if (wide) {
      sceneWidth = math.max(
        width,
        _artWidth * _snap(width / _artWidth, ratio, up: true),
      );
      left = 0;
      top = math.max(40, 250 - 38 * sceneWidth / _artWidth);
      height = math.min(top + sceneWidth * _artHeight / _artWidth, 900);
    } else {
      // Phones look at the lit window, the lights and the pieces. A tablet
      // fits the whole square, with the pieces in the middle.
      final tablet = width >= PageGrid.compactBelow;
      final scale =
          tablet
              ? _snap(width / _artWidth, ratio, up: true)
              : _snap(math.max(1.5, width / 250), ratio);
      sceneWidth = _artWidth * scale;
      left =
          tablet
              ? (width / 2 - 256 * scale).clamp(width - sceneWidth, 0)
              : -131 * scale;
      top = 80;
      // Leaves the price and the button above a phone's bottom menu.
      height = math.min(top + 174 * scale, tablet ? 460 : 420);
    }
    final title = PremiumHeadline(
      'Make ${HolidayPhase.end.year} your',
      second: 'best year of chess.',
      size: wide ? 72 : (width < 360 ? 38 : 43),
      color: Colors.white,
      emphasis: const Color(0xFFFFD9A0),
      align: wide ? TextAlign.start : TextAlign.center,
    );
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: light ? Colors.white : const Color(0xFF14212A),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: light ? const Color(0xFFD9E3EA) : const Color(0xFF3A4C58),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x73000000),
            blurRadius: 60,
            offset: Offset(0, 22),
          ),
        ],
      ),
      child: Padding(padding: EdgeInsets.all(wide ? 25 : 18), child: offer),
    );
    return Stack(
      children: [
        Positioned.fill(
          child: ExcludeSemantics(
            child: _WinterSquare(
              sky: _sky,
              page: context.chessColors.background,
              sceneWidth: sceneWidth,
              left: left,
              top: top,
              // Below the art the page's own surface continues.
              height: height + (wide ? 0 : 56),
              words: Rect.fromLTWH(
                wide ? PageGrid.marketingInset(width) - 8 : 0,
                0,
                wide ? 560 : width,
                wide ? 250 : 106,
              ),
            ),
          ),
        ),
        if (wide)
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: height),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: PageGrid.marketingInset(width),
                vertical: 40,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 14,
                      children: [
                        title,
                        const Text(
                          'Every Premium tool, on every device.',
                          style: TextStyle(
                            color: Color(0xFFE3EEF4),
                            fontSize: 18,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 24),
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: SizedBox(width: 392, child: card),
                  ),
                ],
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: height,
                    minWidth: double.infinity,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 24),
                    child: title,
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: card,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _WinterSquare extends StatelessWidget {
  const _WinterSquare({
    required this.sky,
    required this.page,
    required this.sceneWidth,
    required this.left,
    required this.top,
    required this.height,
    required this.words,
  });

  final Color sky;
  final Color page;
  final double sceneWidth;
  final double left;
  final double top;
  final double height;

  /// The headline's place, kept clear of falling snow.
  final Rect words;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = sceneWidth / SitePremiumWinterHero._artWidth;
      final shown = math.min(box.maxHeight, height);
      return ColoredBox(
        color: page,
        child: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: double.infinity,
            height: shown,
            child: ClipRect(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: sky,
                  image: DecorationImage(
                    image: const AssetImage(
                      'assets/site_pages/premium-sky-stars.png',
                    ),
                    alignment: Alignment.topLeft,
                    scale: 1 / scale,
                    fit: BoxFit.none,
                    repeat: ImageRepeat.repeat,
                    filterQuality: FilterQuality.none,
                  ),
                ),
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    Positioned(
                      left: left,
                      top: top,
                      width: sceneWidth,
                      height: SitePremiumWinterHero._artHeight * scale,
                      child: Image.asset(
                        'assets/site_pages/premium-winter-poster.png',
                        excludeFromSemantics: true,
                        filterQuality: FilterQuality.none,
                        fit: BoxFit.fill,
                      ),
                    ),
                    if (seasonLookOn(DateTime.now()))
                      Positioned.fill(
                        child: IgnorePointer(
                          child: SquareNight(
                            scale: scale,
                            left: left,
                            top: top,
                            fireworks: newYearLookOn(DateTime.now()),
                            words: words,
                          ),
                        ),
                      ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 64,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [page.withValues(alpha: 0), page],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The everyday first screen: the plans beside the app they unlock.
class SitePremiumHero extends StatefulWidget {
  const SitePremiumHero({
    super.key,
    required this.width,
    required this.wide,
    required this.tone,
    required this.offer,
  });

  final double width;
  final bool wide;
  final PremiumTone tone;
  final Widget offer;

  @override
  State<SitePremiumHero> createState() => _SitePremiumHeroState();
}

enum _Tool {
  reports('Game reports', 'assets/marketing/game-report.jpg'),
  preparation('Opponent prep', 'assets/marketing/player-preparation.jpg'),
  openings('Openings', 'assets/marketing/opening-preparation.jpg');

  const _Tool(this.title, this.image);
  final String title;
  final String image;
}

class _SitePremiumHeroState extends State<SitePremiumHero> {
  _Tool _tool = _Tool.reports;

  @override
  Widget build(BuildContext context) {
    final tone = widget.tone;
    final light = context.chessColors.isLight;
    final page = context.chessColors.background;
    final tabs = Wrap(
      alignment: widget.wide ? WrapAlignment.start : WrapAlignment.center,
      spacing: widget.wide ? 8 : 5,
      runSpacing: 6,
      children: [
        for (final tool in _Tool.values)
          Semantics(
            selected: tool == _tool,
            child: DesktopKeyboardAction(
              label: tool.title,
              focusRingRadius: 22,
              onPress: () => setState(() => _tool = tool),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: EdgeInsets.symmetric(
                  horizontal: widget.wide ? 18 : 11,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: tool == _tool ? tone.accent : tone.track,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Text(
                  tool.title,
                  style: TextStyle(
                    color: tool == _tool ? tone.onAccent : tone.ink,
                    fontSize: widget.wide ? 14.5 : 13,
                    height: 1.6,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    final title = PremiumHeadline(
      widget.wide ? 'Every tool.\nOne plan.' : 'Every tool. One plan.',
      size: widget.wide ? 72 : (widget.width < 360 ? 36 : 42),
      color: tone.ink,
      align: widget.wide ? TextAlign.start : TextAlign.center,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient:
            light
                ? null
                : LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, .72, 1],
                  colors: [
                    const Color(0xFF0D1830),
                    const Color(0xFF0D1830),
                    page,
                  ],
                ),
      ),
      child:
          widget.wide
              ? Padding(
                padding: EdgeInsets.fromLTRB(
                  PageGrid.marketingInset(widget.width),
                  48,
                  // The window runs off the page until the page has margins.
                  widget.width > PageGrid.marketingWidth
                      ? PageGrid.marketingInset(widget.width)
                      : 0,
                  56,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 416,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          title,
                          const SizedBox(height: 14),
                          Text(
                            'Reports, opponent prep and openings on web, '
                            'desktop and mobile.',
                            style: TextStyle(
                              color: tone.quiet,
                              fontSize: 17,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: 26),
                          widget.offer,
                        ],
                      ),
                    ),
                    const SizedBox(width: 56),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 20,
                        children: [tabs, _screenshot(light)],
                      ),
                    ),
                  ],
                ),
              )
              : Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        title,
                        const SizedBox(height: 14),
                        tabs,
                        const SizedBox(height: 12),
                        _ToolCard(_tool, tone: tone, light: light),
                        const SizedBox(height: 20),
                        widget.offer,
                      ],
                    ),
                  ),
                ),
              ),
    );
  }

  /// The right of the app's window, where the tool itself is. The window runs
  /// off the page's edge.
  Widget _screenshot(bool light) => LayoutBuilder(
    builder: (context, box) {
      final width = math.max(880.0, box.maxWidth / .652);
      final height = width * 688 / 1280;
      return Container(
        height: height,
        width: double.infinity,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: const Color(0xFF17191D),
          borderRadius:
              widget.width > PageGrid.marketingWidth
                  ? BorderRadius.circular(20)
                  : const BorderRadius.horizontal(left: Radius.circular(20)),
          border: Border.all(
            color: light ? const Color(0xFFB9C6CF) : const Color(0xFF33446A),
          ),
        ),
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(
              left: -width * .348,
              width: width,
              height: height,
              child: Image.asset(
                _tool.image,
                semanticLabel: '${_tool.title} in ChessEver',
                fit: BoxFit.cover,
                alignment: Alignment.topRight,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// A phone can't read a whole app window, so it gets the same numbers large.
class _ToolCard extends StatelessWidget {
  const _ToolCard(this.tool, {required this.tone, required this.light});

  final _Tool tool;
  final PremiumTone tone;
  final bool light;

  TextStyle get _label =>
      TextStyle(color: tone.quiet, fontSize: 13, height: 1.4);
  TextStyle _strong(double size) => TextStyle(
    color: tone.ink,
    fontSize: size,
    height: 1.25,
    fontWeight: FontWeight.w700,
    letterSpacing: size > 20 ? -.5 : 0,
  );

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 268),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: light ? Colors.white : const Color(0xFF17191D),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(
        color: light ? const Color(0xFFD9E3EA) : const Color(0xFF33446A),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: switch (tool) {
        _Tool.reports => [
          _versus('Caruana', '', 'So', 15),
          _versus('93.8%', 'Accuracy', '98.2%', 28),
          _versus('2706', 'Game rating', '2840', 16),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: CustomPaint(
              size: const Size.fromHeight(60),
              painter: PremiumReportGraph(
                line: tone.ink,
                plot: tone.plot,
                moments: true,
              ),
            ),
          ),
          const SizedBox(height: 10),
          _versus('0', 'Great moves', '10', 14),
          _versus('0', 'Top moves', '2', 14),
          _versus('2', 'Inaccuracies', '0', 14),
        ],
        _Tool.preparation => [
          Text('GM Javokhir Sindarov', style: _strong(17)),
          const SizedBox(height: 10),
          Row(
            spacing: 24,
            children: [
              for (final (value, label) in const [
                ('12,247', 'games to study'),
                ('59%', 'wins'),
              ])
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(value, style: _strong(28)),
                      ),
                      Text(label, style: _label),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          for (final (source, games) in const [
            ('Lichess', '10,007 games'),
            ('ChessEver', '2,240 games'),
          ])
            Container(
              padding: const EdgeInsets.symmetric(vertical: 13),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color:
                        light
                            ? const Color(0xFFD9E3EA)
                            : const Color(0xFF333A44),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      source,
                      style: _strong(15).copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(games, style: _label.copyWith(fontSize: 15)),
                ],
              ),
            ),
        ],
        _Tool.openings => [
          Text('What Sindarov’s games show', style: _strong(17)),
          const SizedBox(height: 4),
          Text('White wins, draws, Black wins', style: _label),
          const SizedBox(height: 14),
          PremiumMoveBars(
            tone: tone,
            gap: 13,
            bars: const [
              PremiumMoveBar('e4', 52, 37),
              PremiumMoveBar('d4', 31, 55),
              PremiumMoveBar('Nf3', 43, 46),
              PremiumMoveBar('c4', 38, 47),
              PremiumMoveBar('b3', 43, 49),
            ],
          ),
        ],
      },
    ),
  );

  Widget _versus(String white, String label, String black, double size) => Row(
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: [
      Expanded(child: Text(white, maxLines: 1, style: _strong(size))),
      Text(label, style: _label),
      Expanded(
        child: Text(
          black,
          maxLines: 1,
          textAlign: TextAlign.end,
          style: _strong(size),
        ),
      ),
    ],
  );
}

/// Every benefit, under either first screen.
class SitePremiumUnlocks extends StatelessWidget {
  const SitePremiumUnlocks({
    super.key,
    required this.width,
    required this.tone,
    required this.pictured,
    this.websitePrices = true,
  });

  final double width;
  final PremiumTone tone;

  /// Phones draw the first two benefits, unless the first screen already did.
  final bool pictured;

  /// False where Apple sells the plans, in the buyer's own currency.
  final bool websitePrices;

  @override
  Widget build(BuildContext context) {
    final light = context.chessColors.isLight;
    final large = MediaQuery.textScalerOf(context).scale(14) > 18;
    final columns =
        large
            ? 1
            : width >= 940
            ? 3
            : width >= 640
            ? 2
            : 0;
    final cards =
        light
            ? tone
            : tone.copyWith(tile: const Color(0xFF1B2733), accent: tone.accent);
    final inset = PageGrid.marketingInset(width);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        inset,
        width >= 640 ? 36 : 40,
        inset,
        width >= 640 ? 48 : 32,
      ),
      child: Column(
        key: kSiteSectionBodyKey,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PremiumHeadline(
            'Everything you unlock.',
            size: width >= 640 ? 48 : 38,
            color: tone.ink,
            align: width >= 640 ? TextAlign.start : TextAlign.center,
          ),
          SizedBox(height: width >= 640 ? 26 : 18),
          if (columns > 0)
            PremiumBenefitGrid(
              benefits: const [
                PremiumBenefit.reports,
                PremiumBenefit.openings,
                PremiumBenefit.preparation,
                PremiumBenefit.events,
                PremiumBenefit.favorites,
                PremiumBenefit.games,
              ],
              tone: cards,
              columns: columns,
              large: columns > 1,
              brief: columns == 1,
              gap: columns == 1 ? 10 : 16,
            )
          else ...[
            if (pictured) ...[
              PremiumBenefitGrid(
                benefits: const [
                  PremiumBenefit.reports,
                  PremiumBenefit.openings,
                ],
                tone: cards,
                columns: 1,
              ),
              const SizedBox(height: 10),
            ],
            PremiumBenefitGrid(
              benefits: [
                if (!pictured) ...[
                  PremiumBenefit.reports,
                  PremiumBenefit.openings,
                ],
                PremiumBenefit.preparation,
                PremiumBenefit.games,
                PremiumBenefit.favorites,
                PremiumBenefit.events,
              ],
              tone: cards,
              columns: 2,
              brief: true,
            ),
          ],
          SizedBox(height: width >= 640 ? 26 : 18),
          PremiumChecks(
            [
              // The store edition has none to remove.
              if (kIsWeb || !isMacAppStore) 'No ads',
              'PGN import and export',
              'Build opening trees',
              !kIsWeb && isMacAppStore
                  ? 'One plan for all your devices'
                  : 'One plan for iOS, Android, desktop and web',
            ],
            tone: tone,
            size: width >= 640 ? 16 : 15,
          ),
          if (websitePrices) ...[
            const SizedBox(height: 22),
            Text(
              'Prices in USD. Confirm the final amount and availability at '
              'checkout.',
              style: TextStyle(color: tone.quiet, fontSize: 12.5, height: 1.5),
            ),
          ],
        ],
      ),
    );
  }
}
