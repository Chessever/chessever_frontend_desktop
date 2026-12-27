import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/services/billing/premium_trial.dart';
import 'package:chessever/desktop/services/store_ratings.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/holiday_strip.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';

/// What the paywall and the Premium page share: the headline face, the
/// benefits with what Free includes beside each, the plan switch, the price
/// and the store ratings.

const _serifFamily = 'InstrumentSerif';
Future<void>? _serif;

/// Loaded on first use. A family in the pubspec manifest is fetched before
/// every page's first frame, and only the Premium surfaces draw this one.
Future<void> loadPremiumSerif() =>
    _serif ??= (FontLoader(_serifFamily)
          ..addFont(
            rootBundle.load('assets/site_pages/InstrumentSerif-Regular.ttf'),
          )
          ..addFont(
            rootBundle.load('assets/site_pages/InstrumentSerif-Italic.ttf'),
          ))
        .load()
        .catchError((Object _) => _serif = null);

/// The colours one Premium surface draws its cards and controls with.
@immutable
class PremiumTone {
  const PremiumTone({
    required this.accent,
    required this.onAccent,
    required this.ink,
    required this.quiet,
    required this.tile,
    required this.edge,
    required this.plot,
    required this.track,
    required this.selected,
    required this.onSelected,
    required this.emphasis,
    required this.deal,
  });

  /// The dark theme, and a paywall's picture or the welcome in either theme.
  static const scene = PremiumTone(
    accent: Color(0xFF2CC4F2),
    onAccent: Color(0xFF06202B),
    ink: Colors.white,
    quiet: Color(0xFFB9C6CF),
    tile: Color(0x12FFFFFF),
    edge: Color(0x00FFFFFF),
    plot: Color(0x47000000),
    track: Color(0x1AFFFFFF),
    selected: Colors.white,
    onSelected: Color(0xFF0B1A24),
    emphasis: Color(0xFFBFEFFC),
    deal: Color(0xFFF6C37A),
  );

  /// The paywall and the everyday Premium page.
  factory PremiumTone.of(BuildContext context) {
    final colors = context.chessColors;
    return colors.isLight
        ? PremiumTone(
          accent: colors.accent,
          onAccent: Colors.white,
          ink: colors.foreground,
          quiet: colors.secondary,
          tile: Colors.white,
          edge: const Color(0xFFD9E3EA),
          plot: const Color(0xFFE9F1F6),
          track: const Color(0xFFDCE6ED),
          selected: Colors.white,
          onSelected: colors.foreground,
          emphasis: colors.accent,
          deal: colors.highlight,
        )
        : scene;
  }

  /// The sale's colours, matching the site's holiday strip.
  factory PremiumTone.holiday(BuildContext context) =>
      PremiumTone.of(context).copyWith(
        accent: const Color(0xFFF4B45E),
        onAccent: const Color(0xFF2A1600),
        emphasis: const Color(0xFFFFD9A0),
      );

  final Color accent;
  final Color onAccent;
  final Color ink;
  final Color quiet;
  final Color tile;
  final Color edge;
  final Color plot;
  final Color track;
  final Color selected;
  final Color onSelected;

  /// The second line of a headline.
  final Color emphasis;

  /// Sale lines, readable on the offer's own background.
  final Color deal;

  PremiumTone copyWith({
    Color? accent,
    Color? onAccent,
    Color? emphasis,
    Color? tile,
  }) => PremiumTone(
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    ink: ink,
    quiet: quiet,
    tile: tile ?? this.tile,
    edge: edge,
    plot: plot,
    track: track,
    selected: selected,
    onSelected: onSelected,
    emphasis: emphasis ?? this.emphasis,
    deal: deal,
  );
}

/// A two-line serif headline whose second line carries the emphasis.
class PremiumHeadline extends StatefulWidget {
  const PremiumHeadline(
    this.first, {
    super.key,
    this.second,
    required this.size,
    required this.color,
    this.emphasis,
    this.align = TextAlign.start,
  });

  final String first;
  final String? second;
  final double size;
  final Color color;
  final Color? emphasis;
  final TextAlign align;

  @override
  State<PremiumHeadline> createState() => _PremiumHeadlineState();
}

class _PremiumHeadlineState extends State<PremiumHeadline> {
  @override
  void initState() {
    super.initState();
    unawaited(loadPremiumSerif());
  }

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text.rich(
      TextSpan(
        text: widget.first,
        children: [
          if (widget.second case final second?)
            TextSpan(
              text: '\n$second',
              style: TextStyle(
                color: widget.emphasis,
                fontStyle: FontStyle.italic,
              ),
            ),
        ],
      ),
      textAlign: widget.align,
      style: TextStyle(
        fontFamily: _serifFamily,
        fontFamilyFallback: const ['Geist'],
        fontWeight: FontWeight.w400,
        fontSize: widget.size,
        height: 1.06,
        letterSpacing: -widget.size * .01,
        color: widget.color,
      ),
    ),
  );
}

/// What Premium adds, each beside what a free account already has. The free
/// amounts come from the access policy, so a changed limit changes here too.
enum PremiumBenefit {
  reports('Unlimited game reports', 'Unlimited', 'game reports'),
  openings('Every opening move', 'Every move', 'in openings'),
  preparation('Prepare for any opponent', 'Any player', 'to prepare for'),
  games('Sync 100,000 games', '100,000', 'synced games'),
  favorites('Unlimited favorite players', 'Unlimited', 'favorite players'),
  events('Every finished event', 'Every game', 'from past events');

  const PremiumBenefit(this.title, this.value, this.label);

  final String title;
  final String value;
  final String label;

  /// [free] in a phone-width card.
  String get freeBrief =>
      this == openings
          ? 'Free stops at ${desktopFreeExplorerPlies ~/ 2}'
          : free;

  String get free => switch (this) {
    reports => 'Free includes $desktopFreeGameReportsPerUtcDay',
    openings => 'Free stops at move ${desktopFreeExplorerPlies ~/ 2}',
    preparation => 'Free includes 1',
    games => 'Free saves $desktopFreeCloudSavedGames',
    favorites => 'Free follows $desktopFreeFavoritePlayers',
    events => 'Free is browse only',
  };
}

/// Benefits in equal rows of [columns].
class PremiumBenefitGrid extends StatelessWidget {
  const PremiumBenefitGrid({
    super.key,
    required this.benefits,
    required this.tone,
    required this.columns,
    this.large = false,
    this.brief = false,
    this.gap = 10,
  });

  final List<PremiumBenefit> benefits;
  final PremiumTone tone;
  final int columns;

  /// Page cards. The paywall uses the smaller ones.
  final bool large;

  /// Words only, for phones and large text.
  final bool brief;
  final double gap;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: gap,
    children: [
      for (var row = 0; row < benefits.length; row += columns)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: gap,
            children: [
              for (var i = row; i < row + columns; i++)
                Expanded(
                  child:
                      i < benefits.length
                          ? PremiumBenefitCard(
                            benefits[i],
                            tone: tone,
                            large: large,
                            brief: brief,
                          )
                          : const SizedBox.shrink(),
                ),
            ],
          ),
        ),
    ],
  );
}

class PremiumBenefitCard extends StatelessWidget {
  const PremiumBenefitCard(
    this.benefit, {
    super.key,
    required this.tone,
    this.large = false,
    this.brief = false,
  });

  final PremiumBenefit benefit;
  final PremiumTone tone;
  final bool large;
  final bool brief;

  @override
  Widget build(BuildContext context) {
    final free = Text(
      brief ? benefit.freeBrief : benefit.free,
      style: TextStyle(
        color: tone.quiet,
        fontSize: large ? 14.5 : 13,
        height: 1.4,
      ),
    );
    return Semantics(
      container: true,
      label: '${benefit.title}. ${benefit.free}.',
      excludeSemantics: true,
      child: Container(
        constraints: BoxConstraints(
          minHeight:
              brief
                  ? 0
                  : large
                  ? 190
                  : 134,
        ),
        padding:
            large
                ? const EdgeInsets.symmetric(horizontal: 22, vertical: 20)
                : brief
                ? const EdgeInsets.fromLTRB(14, 11, 12, 12)
                : const EdgeInsets.fromLTRB(16, 13, 16, 15),
        decoration: BoxDecoration(
          color: tone.tile,
          borderRadius: BorderRadius.circular(large ? 20 : 16),
          border: Border.all(color: tone.edge),
        ),
        child:
            brief
                ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      benefit.value,
                      style: TextStyle(
                        color: tone.ink,
                        fontSize: 19,
                        height: 1.26,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.2,
                      ),
                    ),
                    Text(
                      benefit.label,
                      style: TextStyle(
                        color: tone.ink,
                        fontSize: 14,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 3),
                    free,
                  ],
                )
                : Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          benefit.title,
                          style: TextStyle(
                            color: tone.ink,
                            fontSize: large ? 19 : 15.5,
                            height: 1.35,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        free,
                      ],
                    ),
                    _BenefitPreview(benefit, tone: tone, large: large),
                  ],
                ),
      ),
    );
  }
}

/// The pictures use the games and players in the site's own screenshots
/// (`assets/marketing/`), never the visitor's.
class _BenefitPreview extends StatelessWidget {
  const _BenefitPreview(this.benefit, {required this.tone, this.large = false});

  final PremiumBenefit benefit;
  final PremiumTone tone;
  final bool large;

  TextStyle get _small =>
      TextStyle(color: tone.ink, fontSize: large ? 15 : 13, height: 1.4);

  @override
  Widget build(BuildContext context) => switch (benefit) {
    PremiumBenefit.reports => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _named('Caruana', '93.8%'),
            const SizedBox(width: 8),
            _named('So', '98.2%'),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: CustomPaint(
            size: Size.fromHeight(large ? 56 : 30),
            painter: PremiumReportGraph(line: tone.accent, plot: tone.plot),
          ),
        ),
      ],
    ),
    PremiumBenefit.openings => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        // One player's results, which are nothing like everyone's.
        Text(
          'In Javokhir Sindarov’s games',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _small,
        ),
        PremiumMoveBars(
          tone: tone,
          gap: large ? 6 : 4,
          bars: [
            const PremiumMoveBar('e4', 52, 37),
            const PremiumMoveBar('d4', 31, 55),
            if (large) const PremiumMoveBar('Nf3', 43, 46),
          ],
        ),
      ],
    ),
    PremiumBenefit.preparation => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('GM Javokhir Sindarov', style: _small),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '12,247 games',
            style: TextStyle(
              color: tone.ink,
              fontSize: large ? 34 : 22,
              height: 1.25,
              fontWeight: FontWeight.w700,
              letterSpacing: -.4,
            ),
          ),
        ),
      ],
    ),
    PremiumBenefit.games => Column(
      spacing: 6,
      children: [
        _amount('Free', .05, tone.quiet),
        _amount('Premium', 1, tone.accent),
      ],
    ),
    PremiumBenefit.favorites => _players(),
    PremiumBenefit.events => Row(
      children: [
        Container(
          width: large ? 44 : 36,
          height: large ? 44 : 36,
          decoration: BoxDecoration(color: tone.accent, shape: BoxShape.circle),
          child: Icon(Icons.play_arrow_rounded, color: tone.onAccent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'Sinquefield Cup 2026',
            style: _small.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  };

  Widget _named(String name, String value) => Flexible(
    child: Text.rich(
      TextSpan(
        text: '$name ',
        children: [
          TextSpan(
            text: value,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _small,
    ),
  );

  Widget _amount(String name, double share, Color color) => Row(
    children: [
      SizedBox(
        width: large ? 74 : 66,
        child: FittedBox(
          alignment: Alignment.centerLeft,
          fit: BoxFit.scaleDown,
          child: Text(name, style: _small),
        ),
      ),
      Expanded(
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: share,
            child: Container(
              height: 12,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _players() {
    final size = large ? 50.0 : 38.0;
    final step = size - 8;
    final players = [
      (initials: 'MC', fideId: 1503014),
      (initials: 'HN', fideId: 2016192),
      (initials: 'FC', fideId: 2020009),
      (initials: 'AF', fideId: 12573981),
      (initials: 'GD', fideId: 46616543),
      if (large) (initials: 'WS', fideId: 5202213),
    ];
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: SizedBox(
        width: step * players.length + size,
        height: size,
        child: Stack(
          children: [
            for (final (i, player) in [...players, null].indexed)
              Positioned(
                left: step * i,
                child: Container(
                  width: size,
                  height: size,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color:
                        player == null ? tone.accent : const Color(0xFF3B566D),
                    shape: BoxShape.circle,
                    border: Border.all(
                      width: 2,
                      color:
                          tone.tile.a < 1 ? const Color(0xFF16263F) : tone.tile,
                    ),
                  ),
                  child:
                      player == null
                          ? Icon(
                            Icons.add_rounded,
                            size: 20,
                            color: tone.onAccent,
                          )
                          : Consumer(
                            builder: (context, ref, initials) {
                              final url =
                                  ref
                                      .watch(playerPhotoProvider(player.fideId))
                                      .valueOrNull;
                              return url == null
                                  ? initials!
                                  : PlayerInitialsAvatarCompact(
                                    photoUrl: url,
                                    initials: player.initials,
                                    size: size - 4,
                                    borderRadius: size / 2,
                                  );
                            },
                            child: Text(
                              player.initials,
                              textScaler: TextScaler.noScaling,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Opening moves under one another, in one [tone].
class PremiumMoveBars extends StatelessWidget {
  const PremiumMoveBars({
    super.key,
    required this.tone,
    required this.bars,
    this.gap = 6,
  });

  final PremiumTone tone;
  final List<PremiumMoveBar> bars;
  final double gap;

  @override
  Widget build(BuildContext context) => _MoveBarTone(
    tone: tone,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: gap,
      children: bars,
    ),
  );
}

class _MoveBarTone extends InheritedWidget {
  const _MoveBarTone({required this.tone, required super.child});
  final PremiumTone tone;
  @override
  bool updateShouldNotify(_MoveBarTone oldWidget) => tone != oldWidget.tone;
}

/// One opening move: White's wins, draws, Black's wins.
class PremiumMoveBar extends StatelessWidget {
  const PremiumMoveBar(this.move, this.white, this.black, {super.key});

  final String move;
  final int white;
  final int black;

  @override
  Widget build(BuildContext context) {
    final tone =
        context.dependOnInheritedWidgetOfExactType<_MoveBarTone>()?.tone ??
        PremiumTone.of(context);
    Widget share(int value, Color fill, Color? ink) => Expanded(
      flex: value,
      child: ColoredBox(
        color: fill,
        child:
            ink == null
                ? null
                : Center(
                  child: Text(
                    '$value%',
                    maxLines: 1,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      color: ink,
                      fontSize: 12.5,
                      height: 1,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
      ),
    );
    return Row(
      children: [
        SizedBox(
          width: 34,
          child: FittedBox(
            alignment: Alignment.centerLeft,
            fit: BoxFit.scaleDown,
            child: Text(
              move,
              style: TextStyle(
                color: tone.ink,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        Expanded(
          child: Container(
            height: 22,
            clipBehavior: Clip.antiAlias,
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: tone.edge),
            ),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(6)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                share(white, Colors.white, const Color(0xFF0B1A24)),
                share(100 - white - black, const Color(0xFF8D9AA5), null),
                share(black, const Color(0xFF0B0E12), Colors.white),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The evaluation of the reported game, drawn from its own screenshot.
class PremiumReportGraph extends CustomPainter {
  const PremiumReportGraph({
    required this.line,
    required this.plot,
    this.moments = false,
  });

  final Color line;
  final Color plot;
  final bool moments;

  static const _points = <(double, double)>[
    (0, .42),
    (.1, .45),
    (.2, .47),
    (.3, .51),
    (.42, .51),
    (.45, .47),
    (.51, .55),
    (.6, .57),
    (.62, .66),
    (.7, .72),
    (.8, .75),
    (.82, .71),
    (.87, .81),
    (.92, .79),
    (.94, .85),
    (1, .85),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = plot);
    Offset at((double, double) p) =>
        Offset(p.$1 * size.width, p.$2 * size.height);
    final trace = Path()..moveTo(0, at(_points.first).dy);
    for (final point in _points.skip(1)) {
      trace.lineTo(at(point).dx, at(point).dy);
    }
    canvas.drawPath(
      Path.from(trace)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close(),
      Paint()..color = line.withValues(alpha: .18),
    );
    canvas.drawPath(
      trace,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.25,
    );
    if (!moments) return;
    for (final (x, y, color) in const [
      (.1, .45, Color(0xFF35C46F)),
      (.3, .51, Color(0xFF6E8BFF)),
      (.54, .56, Color(0xFF35C46F)),
      (.62, .66, Color(0xFFFF9D4D)),
      (.7, .72, Color(0xFF6E8BFF)),
      (.83, .73, Color(0xFFFF9D4D)),
    ]) {
      canvas.drawCircle(at((x, y)), 4, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(PremiumReportGraph old) =>
      line != old.line || plot != old.plot || moments != old.moments;
}

/// A row of short ticked benefits.
class PremiumChecks extends StatelessWidget {
  const PremiumChecks(
    this.items, {
    super.key,
    required this.tone,
    this.size = 14,
    this.alignment = WrapAlignment.start,
  });

  final List<String> items;
  final PremiumTone tone;
  final double size;
  final WrapAlignment alignment;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: alignment,
    spacing: 20,
    runSpacing: 6,
    children: [
      for (final item in items)
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 7,
          children: [
            Icon(Icons.check_rounded, size: size + 3, color: tone.deal),
            Flexible(
              child: Text(
                item,
                style: TextStyle(color: tone.ink, fontSize: size, height: 1.4),
              ),
            ),
          ],
        ),
    ],
  );
}

/// The plan switch. [badge] adds a member's own plan or the seats left.
class PremiumPlanSwitch<T> extends StatelessWidget {
  const PremiumPlanSwitch({
    super.key,
    required this.plans,
    required this.selected,
    required this.title,
    required this.tone,
    required this.onChanged,
    this.badge,
  });

  final List<T> plans;
  final T selected;
  final String Function(T plan) title;
  final String? Function(T plan)? badge;
  final PremiumTone tone;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: tone.track,
      borderRadius: BorderRadius.circular(27),
    ),
    child: IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          for (final plan in plans)
            Expanded(
              child: Semantics(
                selected: plan == selected,
                inMutuallyExclusiveGroup: true,
                child: DesktopKeyboardAction(
                  label: title(plan),
                  focusRingRadius: 23,
                  onPress: onChanged == null ? null : () => onChanged!(plan),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color:
                          plan == selected
                              ? tone.selected
                              : const Color(0x00000000),
                      borderRadius: BorderRadius.circular(23),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title(plan),
                            style: TextStyle(
                              color:
                                  plan == selected
                                      ? tone.onSelected
                                      : tone.quiet,
                              fontSize: 15,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (badge?.call(plan) case final note?)
                            Text(
                              note,
                              style: TextStyle(
                                color:
                                    plan == selected
                                        ? tone.onSelected
                                        : tone.quiet,
                                fontSize: 11,
                                height: 1.25,
                                fontWeight: FontWeight.w600,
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
    ),
  );
}

/// What one plan costs and how it is said. HOLIDAYS27 takes 27% off the first
/// monthly or annual payment and never touches Lifetime.
@immutable
class PremiumQuote {
  const PremiumQuote({
    required this.interval,
    required this.regular,
    required this.money,
    bool sale = false,
    this.trial,
    this.now,
    this.codeToEnter,
  }) : discounted = sale && interval != 'lifetime';

  final String interval;
  final double regular;
  final String Function(double amount) money;
  final bool discounted;

  /// The free trial this reader may be shown, counted from [now].
  final PremiumTrial? trial;
  final DateTime? now;

  /// The code the reader has to type at checkout to pay [price], if checkout
  /// does not apply it. Without it the first payment is [regular].
  final String? codeToEnter;

  int get trialDays => now == null ? 0 : trial?.daysFor(interval) ?? 0;

  /// The button's words for [plan], such as "Annual".
  String action(String plan) =>
      trialDays == 0 ? 'Get $plan for $price' : trial!.action(interval);

  double get charge =>
      discounted ? SitePremiumPrices.holidayPrice(regular) : regular;
  String get price => money(charge);
  // The button and checkout always use the full charge. Only the comparison
  // above a trial button expresses both plans in monthly terms.
  String _display(double amount) =>
      money(trialDays > 0 && interval == 'year' ? amount / 12 : amount);
  String get displayPrice => _display(charge);
  String? get was => discounted ? _display(regular) : null;

  String get _period => interval == 'year' ? 'year' : 'month';

  /// Keep the discount condition next to the price, above the code field.
  String get unit {
    if (interval == 'lifetime') return 'once · no renewal';
    if (trialDays > 0) {
      final condition = codeToEnter != null ? ' with code' : '';
      if (interval == 'year') {
        return discounted
            ? '$price for the first year$condition'
            : 'Billed annually at $price';
      }
      return discounted ? 'First month$condition' : 'Billed monthly';
    }
    final label = discounted ? 'first $_period' : 'a $_period';
    return interval == 'year'
        ? '$label · ${money(charge / 12)} a month'
        : label;
  }

  String get terms =>
      trialDays > 0
          ? trial!.terms(interval, regular: money(regular), now: now!)
          : interval == 'lifetime'
          ? 'One payment. Final sale.'
          : discounted
          ? 'Then ${money(regular)}/$_period. Cancel anytime.'
          : 'Renews at ${money(regular)}/$_period. Cancel anytime.';
}

class PremiumPrice extends StatelessWidget {
  const PremiumPrice(
    this.quote, {
    super.key,
    required this.tone,
    this.size = 56,
    this.centered = false,
  });

  final PremiumQuote quote;
  final PremiumTone tone;
  final double size;
  final bool centered;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment:
        centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
    children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          spacing: 10,
          children: [
            Text(
              quote.displayPrice,
              style: TextStyle(
                color: tone.ink,
                fontSize: size,
                height: 1.1,
                fontWeight: FontWeight.w700,
                letterSpacing: -size * .03,
              ),
            ),
            if (quote.trialDays > 0)
              Text(
                '/month',
                style: TextStyle(color: tone.quiet, fontSize: 19, height: 1.1),
              ),
            if (quote.was case final was?)
              Text(
                was,
                semanticsLabel: 'instead of $was',
                style: TextStyle(
                  color: tone.quiet,
                  fontSize: 18,
                  fontWeight: FontWeight.w500,
                  decoration: TextDecoration.lineThrough,
                  decorationColor: tone.quiet,
                ),
              ),
          ],
        ),
      ),
      Text(
        quote.unit,
        textAlign: centered ? TextAlign.center : TextAlign.start,
        style: TextStyle(color: tone.quiet, fontSize: 15, height: 1.45),
      ),
    ],
  );
}

/// "Then $99.99/year. Cancel anytime."
class PremiumTerms extends StatelessWidget {
  const PremiumTerms(this.text, {super.key, required this.tone});

  final String text;
  final PremiumTone tone;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    spacing: 8,
    children: [
      Icon(Icons.verified_user_outlined, size: 15, color: tone.deal),
      Flexible(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(color: tone.quiet, fontSize: 13.5, height: 1.4),
        ),
      ),
    ],
  );
}

/// While checkout can't take the code itself, the buyer enters it on Stripe.
/// Showing the sale price without saying so would misquote the charge.
class PremiumSaleCode extends StatefulWidget {
  const PremiumSaleCode({super.key, required this.tone});

  final PremiumTone tone;

  @override
  State<PremiumSaleCode> createState() => _PremiumSaleCodeState();
}

class _PremiumSaleCodeState extends State<PremiumSaleCode> {
  String _action = 'Copy';
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    String next;
    try {
      await Clipboard.setData(const ClipboardData(text: HolidayPhase.saleCode));
      next = 'Copied';
    } catch (_) {
      next = 'Try again';
    }
    if (!mounted) return;
    setState(() => _action = next);
    _reset?.cancel();
    _reset = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _action = 'Copy');
    });
  }

  @override
  Widget build(BuildContext context) {
    final tone = widget.tone;
    return DesktopKeyboardAction(
      label: 'Copy ${HolidayPhase.saleCode}. Enter it at checkout.',
      focusRingRadius: 14,
      onPress: _copy,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: tone.deal.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: tone.deal.withValues(alpha: .45)),
        ),
        child: Row(
          spacing: 10,
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: 'Enter ',
                  children: [
                    TextSpan(
                      text: HolidayPhase.saleCode,
                      style: TextStyle(
                        color: tone.ink,
                        fontWeight: FontWeight.w700,
                        letterSpacing: .3,
                      ),
                    ),
                    const TextSpan(text: ' at checkout'),
                  ],
                ),
                style: TextStyle(color: tone.ink, fontSize: 14, height: 1.35),
              ),
            ),
            Text(
              _action,
              style: TextStyle(
                color: tone.deal,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The App Store and Google Play averages. A store without one is left out.
class PremiumStoreRatings extends ConsumerWidget {
  const PremiumStoreRatings({
    super.key,
    required this.tone,
    this.alignment = WrapAlignment.center,
    this.padding = EdgeInsets.zero,
  });

  final PremiumTone tone;
  final WrapAlignment alignment;

  /// Applied only when there is a rating to show.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ratings = ref.watch(storeRatingsProvider).valueOrNull;
    final stores = [
      if (ratings?.ios case final rating?)
        ('assets/marketing/store-apple.svg', 'App Store', 'ratings', rating),
      if (ratings?.android case final rating?)
        ('assets/marketing/store-play.svg', 'Google Play', 'reviews', rating),
    ];
    if (stores.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Wrap(
        alignment: alignment,
        spacing: 26,
        runSpacing: 12,
        children: [
          for (final (icon, store, noun, rating) in stores)
            _StoreRating(
              icon: icon,
              store: store,
              noun: noun,
              rating: rating,
              tone: tone,
            ),
        ],
      ),
    );
  }
}

class _StoreRating extends StatelessWidget {
  const _StoreRating({
    required this.icon,
    required this.store,
    required this.noun,
    required this.rating,
    required this.tone,
  });

  final String icon;
  final String store;
  final String noun;
  final StoreRating rating;
  final PremiumTone tone;

  @override
  Widget build(BuildContext context) {
    final score = rating.score.toStringAsFixed(1);
    final count = switch (rating.count) {
      null => null,
      1 => '1 ${noun.substring(0, noun.length - 1)}',
      final n => '$n $noun',
    };
    return Semantics(
      container: true,
      label: '$score out of 5 on $store${count == null ? '' : ', $count'}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 9,
        children: [
          SvgPicture.asset(
            icon,
            width: 24,
            height: 24,
            colorFilter: ColorFilter.mode(tone.ink, BlendMode.srcIn),
          ),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CustomPaint(
                  size: const Size(80, 15),
                  painter: _StarsPainter(
                    rating.score / 5,
                    empty: tone.quiet.withValues(alpha: .35),
                  ),
                ),
                const SizedBox(height: 3),
                Text.rich(
                  TextSpan(
                    text: score,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                    children: [
                      if (count != null)
                        TextSpan(
                          text: ' · $count',
                          style: const TextStyle(fontWeight: FontWeight.w400),
                        ),
                    ],
                  ),
                  style: TextStyle(color: tone.ink, fontSize: 13, height: 1.3),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Five stars filled to the exact average, so 4.8 is not drawn as 5.
class _StarsPainter extends CustomPainter {
  const _StarsPainter(this.share, {required this.empty});

  final double share;
  final Color empty;

  @override
  void paint(Canvas canvas, Size size) {
    final stars = Path();
    final step = size.width / 5;
    for (var i = 0; i < 5; i++) {
      final center = Offset(step * i + size.height / 2, size.height / 2 + .5);
      for (var point = 0; point < 10; point++) {
        final radius = size.height / 2 * (point.isEven ? 1 : .46);
        final angle = -math.pi / 2 + point * math.pi / 5;
        final corner = center + Offset.fromDirection(angle, radius);
        point == 0
            ? stars.moveTo(corner.dx, corner.dy)
            : stars.lineTo(corner.dx, corner.dy);
      }
      stars.close();
    }
    canvas.drawPath(stars, Paint()..color = empty);
    canvas.save();
    // The last star ends before its step does.
    final full = (share * 5).floor();
    final part = share * 5 - full;
    canvas.clipRect(
      Rect.fromLTWH(0, 0, step * full + size.height * part, size.height + 1),
    );
    canvas.drawPath(stars, Paint()..color = const Color(0xFFF5B323));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StarsPainter old) =>
      share != old.share || empty != old.empty;
}
