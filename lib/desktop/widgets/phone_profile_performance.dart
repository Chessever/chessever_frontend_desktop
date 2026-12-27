import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/number_format_utils.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

/// Results from the player's perspective. Only completed games have a result.
@immutable
class PhonePerformanceRecord {
  const PhonePerformanceRecord(this.wins, this.draws, this.losses);

  final int wins;
  final int draws;
  final int losses;

  int get games => wins + draws + losses;
  String get description => '$wins wins, $draws draws, $losses losses';

  String _percent(num count, [int decimals = 1]) =>
      games == 0 ? '–' : '${(count * 100 / games).toStringAsFixed(decimals)}%';

  String _score([int decimals = 1]) => _percent(wins + draws / 2, decimals);

  int _count(_Result result) => switch (result) {
    _Result.win => wins,
    _Result.draw => draws,
    _Result.loss => losses,
  };
}

enum _Result {
  win('Win Rate', 'Wins'),
  draw('Draw Rate', 'Draws'),
  loss('Loss Rate', 'Losses');

  const _Result(this.rate, this.label);
  final String rate;
  final String label;
  Color color(ChessColors colors) => switch (this) {
    _Result.win => colors.statusGreen,
    _Result.draw => colors.hint,
    _Result.loss => colors.error,
  };
}

final _count = NumberFormat.decimalPattern();

// The three counts share a single scale so a long count doesn't shrink alone.
String _shortCount(int n) {
  if (n < 10000) return _count.format(n);
  if (n < 100000) return '${(n / 1000).toStringAsFixed(1)}K';
  if (n < 1000000) return '${(n / 1000).round()}K';
  return formatCompactCount(n);
}

BoxDecoration _surface(BuildContext context) => BoxDecoration(
  color: context.chessColors.panel,
  borderRadius: BorderRadius.all(Radius.circular(12)),
);
TextStyle _heading(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontWeight: FontWeight.w700,
  fontSize: 14,
  height: 22 / 14,
);
TextStyle _caption(BuildContext context) => TextStyle(
  color: context.chessColors.hint,
  fontWeight: FontWeight.w400,
  fontSize: 12,
  height: 20 / 12,
);
TextStyle _value(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontWeight: FontWeight.w700,
  fontSize: 16,
  height: 24 / 16,
);
TextStyle _large(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontWeight: FontWeight.w700,
  fontSize: 18,
  height: 26 / 18,
);

/// The compact About panel shared by public profiles and Prepare. Public
/// profiles filter on the rates, downloaded pools filter on the counts.
/// The owner toggles a repeated selection and keeps Games in sync.
class PhoneProfilePerformance extends StatelessWidget {
  const PhoneProfilePerformance({
    super.key,
    required this.total,
    required this.white,
    required this.black,
    required this.onOutcome,
    required this.onSide,
    this.selectedOutcome,
    this.selectedWhite,
    this.averageOpponent,
    this.localSource = false,
    this.heading,
  });

  final PhonePerformanceRecord total;
  final PhonePerformanceRecord white;
  final PhonePerformanceRecord black;
  final ValueChanged<String> onOutcome;
  final ValueChanged<bool> onSide;
  final String? selectedOutcome;
  final bool? selectedWhite;
  final int? averageOpponent;
  final bool localSource;

  /// Replacement for both the section title and its spacing, e.g. a filter row.
  final Widget? heading;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (heading != null)
          heading!
        else ...[
          Semantics(
            header: true,
            child: Text('Overall Performance', style: _heading(context)),
          ),
          SizedBox(height: localSource ? 8 : 12),
        ],
        Container(
          decoration: _surface(context),
          padding: EdgeInsets.all(localSource ? 12 : 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                spacing: localSource ? 6 : 12,
                children: [
                  for (final result in _Result.values)
                    Expanded(child: _rate(context, result)),
                ],
              ),
              if (localSource) ...[
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _metric(
                        context,
                        'Games analyzed',
                        _count.format(total.games),
                      ),
                    ),
                    Expanded(child: _metric(context, 'Score', total._score())),
                    if ((averageOpponent ?? 0) > 0)
                      Expanded(
                        child: _metric(
                          context,
                          'Avg. Opponent',
                          '$averageOpponent',
                        ),
                      ),
                  ],
                ),
                if (total.games > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: _bar(context, total, 7),
                  ),
                Row(
                  children: [
                    for (final result in _Result.values)
                      Expanded(child: _resultButton(context, result)),
                  ],
                ),
              ] else ...[
                const SizedBox(height: 16),
                _bar(context, total, 8),
                const SizedBox(height: 16),
                _publicTotals(context),
              ],
            ],
          ),
        ),
        SizedBox(height: localSource ? 20 : 24),
        if (localSource)
          Container(
            decoration: _surface(context),
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      'Performance by colour',
                      style: _heading(
                        context,
                      ).copyWith(fontWeight: FontWeight.w500),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _side(context, true, white),
                const SizedBox(height: 12),
                _side(context, false, black),
              ],
            ),
          )
        else ...[
          Semantics(
            header: true,
            child: Text('Performance by Color', style: _heading(context)),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, space) {
              final textSize = MediaQuery.textScalerOf(context).scale(14);
              if (space.maxWidth < textSize * 19) {
                return Column(
                  spacing: 12,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _side(context, true, white),
                    _side(context, false, black),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Expanded(child: _side(context, true, white)),
                  Expanded(child: _side(context, false, black)),
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _metric(
    BuildContext context,
    String label,
    String value, {
    Color? color,
    CrossAxisAlignment alignment = CrossAxisAlignment.center,
  }) {
    final edge = alignment != CrossAxisAlignment.center;
    return Column(
      crossAxisAlignment: alignment,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: (edge ? _large(context) : _value(context)).copyWith(
              color: color,
            ),
          ),
        ),
        if (!localSource && !edge) const SizedBox(height: 2),
        Text(
          label,
          style:
              localSource
                  ? _caption(context)
                  : _caption(context).copyWith(
                    color: context.chessColors.subduedText(
                      darkAlpha: edge ? .5 : .6,
                    ),
                  ),
          textAlign:
              edge
                  ? (alignment == CrossAxisAlignment.start
                      ? TextAlign.start
                      : TextAlign.end)
                  : TextAlign.center,
        ),
      ],
    );
  }

  Widget _rate(BuildContext context, _Result result) {
    final selected = !localSource && selectedOutcome == result.name;
    final tile = AnimatedContainer(
      duration: DesktopMotion.hoverFadeDuration,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: result
            .color(context.chessColors)
            .withValues(
              alpha:
                  context.chessColors.isLight
                      ? (selected ? .12 : .08)
                      : localSource
                      ? .12
                      : selected
                      ? .25
                      : .15,
            ),
        boxShadow:
            selected && !context.chessColors.isLight
                ? [
                  BoxShadow(
                    color: result
                        .color(context.chessColors)
                        .withValues(alpha: .2),
                    blurRadius: 8,
                  ),
                ]
                : null,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border:
            selected
                ? Border.all(
                  color: result.color(context.chessColors),
                  width: 1.5,
                )
                : null,
      ),
      padding: EdgeInsets.symmetric(vertical: localSource ? 9 : 12),
      child: _metric(
        context,
        result.rate,
        total._percent(total._count(result)),
        color: result.color(context.chessColors),
      ),
    );
    if (localSource) return tile;
    return Semantics(
      selected: selected,
      child: DesktopTappable(
        onPress: () => onOutcome(result.name),
        child: AnimatedScale(
          scale: selected ? 1.02 : 1,
          duration: DesktopMotion.hoverFadeDuration,
          child: tile,
        ),
      ),
    );
  }

  Widget _resultButton(BuildContext context, _Result result) {
    final selected = selectedOutcome == result.name;
    return Semantics(
      selected: selected,
      child: DesktopTappable(
        onPress: () => onOutcome(result.name),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border:
                selected
                    ? Border.all(color: result.color(context.chessColors))
                    : null,
          ),
          child: _metric(
            context,
            result.label,
            _count.format(total._count(result)),
            color: result.color(context.chessColors),
          ),
        ),
      ),
    );
  }

  Widget _publicTotals(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _metric(
            context,
            'Total Games',
            '${total.games}',
            alignment: CrossAxisAlignment.start,
          ),
        ),
        Expanded(
          child: Semantics(
            label: total.description,
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  for (final result in _Result.values)
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _shortCount(total._count(result)),
                          style: _heading(context).copyWith(
                            color: result.color(context.chessColors),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          result.label[0],
                          style: _caption(
                            context,
                          ).copyWith(color: result.color(context.chessColors)),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
        if ((averageOpponent ?? 0) > 0)
          Expanded(
            child: _metric(
              context,
              'Avg. Opponent',
              '$averageOpponent',
              alignment: CrossAxisAlignment.end,
            ),
          ),
      ],
    );
  }

  Widget _bar(
    BuildContext context,
    PhonePerformanceRecord record,
    double height, {
    bool side = false,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child:
            record.games == 0
                ? ColoredBox(color: context.chessColors.hover)
                : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final result in _Result.values)
                      if (record._count(result) > 0)
                        Expanded(
                          flex: record._count(result),
                          child: ColoredBox(
                            color:
                                side
                                    ? switch (result) {
                                      _Result.win => context.chessColors.accent,
                                      _Result.draw =>
                                        context.chessColors.tertiary,
                                      _Result.loss => context.chessColors.error,
                                    }
                                    : result.color(context.chessColors),
                          ),
                        ),
                  ],
                ),
      ),
    );
  }

  Widget _side(
    BuildContext context,
    bool asWhite,
    PhonePerformanceRecord record,
  ) {
    final selected = selectedWhite == asWhite;
    final name = Text(
      asWhite ? 'As White' : 'As Black',
      style: _heading(context).copyWith(
        fontWeight: FontWeight.w500,
        color:
            selected
                ? Color.lerp(
                  context.chessColors.foreground,
                  context.chessColors.accent,
                  .5,
                )
                : context.chessColors.foreground,
      ),
    );
    final border =
        selected
            ? context.chessColors.accent
            : context.chessColors.foreground.withValues(
              alpha: localSource ? 0 : .08,
            );
    return Semantics(
      selected: selected,
      child: DesktopTappable(
        onPress: () => onSide(asWhite),
        child: AnimatedContainer(
          duration: DesktopMotion.hoverFadeDuration,
          decoration: _surface(context).copyWith(
            color:
                selected
                    ? context.chessColors.accent.withValues(alpha: .12)
                    : context.chessColors.panel,
            boxShadow:
                selected
                    ? [
                      BoxShadow(
                        color: context.chessColors.accent.withValues(
                          alpha: .15,
                        ),
                        blurRadius: 10,
                      ),
                    ]
                    : null,
          ),
          // A thicker outline must not shift one card below its neighbour.
          foregroundDecoration: BoxDecoration(
            borderRadius: _surface(context).borderRadius,
            border: Border.all(color: border, width: selected ? 2 : 1),
          ),
          padding:
              localSource
                  ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
                  : const EdgeInsets.all(16),
          child:
              localSource
                  ? _poolSide(context, name, record)
                  : _profileSide(context, name, record, asWhite, selected),
        ),
      ),
    );
  }

  Widget _poolSide(
    BuildContext context,
    Widget name,
    PhonePerformanceRecord record,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: name),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(record._score(0), style: _large(context)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _bar(context, record, 4, side: true),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            Text(
              '${_count.format(record.games)} ${record.games == 1 ? 'game' : 'games'}',
              style: _caption(context),
            ),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '+${record.wins}',
                    style: TextStyle(color: context.chessColors.accent),
                  ),
                  TextSpan(text: '  =${record.draws}'),
                  TextSpan(
                    text: '  −${record.losses}',
                    style: TextStyle(color: context.chessColors.error),
                  ),
                ],
              ),
              style: _caption(context).copyWith(fontWeight: FontWeight.w500),
              semanticsLabel: record.description,
            ),
          ],
        ),
      ],
    );
  }

  Widget _profileSide(
    BuildContext context,
    Widget name,
    PhonePerformanceRecord record,
    bool asWhite,
    bool selected,
  ) {
    final score = _large(context).copyWith(
      fontSize: 20,
      height: 28 / 20,
      color:
          selected
              ? Color.lerp(
                context.chessColors.foreground,
                context.chessColors.accent,
                .3,
              )
              : context.chessColors.foreground,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          spacing: 8,
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: asWhite ? kWhiteColor : kBlackColor,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color:
                      selected
                          ? context.chessColors.accent
                          : context.chessColors.foreground.withValues(
                            alpha: .3,
                          ),
                ),
              ),
            ),
            Expanded(child: name),
          ],
        ),
        const SizedBox(height: 12),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(record._score(), style: score),
        ),
        Text(
          'Score',
          style: _caption(
            context,
          ).copyWith(color: context.chessColors.subduedText(darkAlpha: .5)),
        ),
        const SizedBox(height: 8),
        Semantics(
          label: record.description,
          excludeSemantics: true,
          child: Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              for (final result in _Result.values)
                _indicator(context, result, record._count(result)),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${record.games} games',
          style: _caption(
            context,
          ).copyWith(color: context.chessColors.subduedText(darkAlpha: .4)),
        ),
      ],
    );
  }

  Widget _indicator(BuildContext context, _Result result, int value) {
    final color = switch (result) {
      _Result.win => context.chessColors.success,
      _Result.draw => context.chessColors.secondary,
      _Result.loss => context.chessColors.error,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$value',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            TextSpan(text: result.label[0]),
          ],
        ),
        style: _caption(
          context,
        ).copyWith(fontWeight: FontWeight.w500, color: color),
      ),
    );
  }
}
