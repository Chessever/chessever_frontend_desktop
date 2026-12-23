import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/repository/gamebase/memorial_player.dart';
import 'package:chessever/repository/gamebase/memorial_player_about.dart';
import 'package:chessever/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/number_format_utils.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

class MemorialPlayerAboutView extends ConsumerWidget {
  const MemorialPlayerAboutView({
    super.key,
    required this.sourceIdentity,
    required this.playerName,
    required this.playerKey,
  });

  final String sourceIdentity;
  final String playerName;
  final PlayerProfileKey playerKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(memorialPlayerOverviewProvider(sourceIdentity));
    final analytics = ref.watch(
      twicPlayerStatsProvider(
        TwicPlayerStatsRequest(
          playerKey: playerKey,
          scope: TwicStatsScope.allGames,
        ),
      ),
    );
    return overview.when(
      data:
          (data) =>
              data == null
                  ? const _MemorialAboutStatus(
                    message: 'Historical profile details are unavailable.',
                  )
                  : _MemorialAboutContent(
                    overview: data,
                    fallbackName: playerName,
                    analytics: analytics.valueOrNull,
                    analyticsLoading: analytics.isLoading,
                  ),
      loading:
          () => const _MemorialAboutStatus(
            message: 'Loading historical profile…',
            loading: true,
          ),
      error:
          (_, _) => const _MemorialAboutStatus(
            message: 'Historical profile details are unavailable.',
          ),
    );
  }
}

class _MemorialAboutContent extends StatelessWidget {
  const _MemorialAboutContent({
    required this.overview,
    required this.fallbackName,
    required this.analytics,
    required this.analyticsLoading,
  });

  final MemorialPlayerOverview overview;
  final String fallbackName;
  final PlayerAnalytics? analytics;
  final bool analyticsLoading;

  @override
  Widget build(BuildContext context) {
    final player = overview.player;
    final about = overview.about;
    final name = _naturalName(player.name.isEmpty ? fallbackName : player.name);
    final summary =
        about?.summary.isNotEmpty == true
            ? about!.summary
            : <String>[
              _fallbackSummary(
                name: name,
                title: player.title,
                federation: player.fed,
                birthDate: player.birthDate,
                deathDate: player.deathDate,
              ),
            ];
    final achievements = about?.achievements ?? const [];
    final highlights = achievements
        .where((item) => !_isPeakRatingAchievement(item.label))
        .toList(growable: false);
    final phone = isCompactWebLayout(context);
    final gap = phone ? 12.0 : 14.0;

    return DesktopScrollHost(
      child: SingleChildScrollView(
        padding:
            phone
                ? const EdgeInsets.fromLTRB(12, 12, 12, 76)
                : PageGrid.sides(context, top: 16, bottom: 24, phone: 20),
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1400),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final life = _LifePanel(
                  player: player,
                  about: about,
                  peakDate: memorialPeakDate(achievements),
                );
                final biography = _BiographyPanel(
                  summary: summary,
                  highlights: highlights,
                );
                final record =
                    analytics != null || analyticsLoading
                        ? _RecordPanel(
                          analytics: analytics,
                          loading: analyticsLoading,
                        )
                        : null;
                // The life story leads; dates and results sit beside it.
                if (constraints.maxWidth >= 900) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 62, child: biography),
                      SizedBox(width: gap),
                      Expanded(
                        flex: 38,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            life,
                            if (record != null) ...[
                              SizedBox(height: gap),
                              record,
                            ],
                          ],
                        ),
                      ),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    life,
                    SizedBox(height: gap),
                    biography,
                    if (record != null) ...[SizedBox(height: gap), record],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _MemorialPanel extends StatelessWidget {
  const _MemorialPanel({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final phone = isCompactWebLayout(context);
    return Container(
      padding: EdgeInsets.all(phone ? 16 : 20),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.1,
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _BiographyPanel extends StatelessWidget {
  const _BiographyPanel({required this.summary, required this.highlights});

  final List<String> summary;
  final List<MemorialPlayerAchievement> highlights;

  @override
  Widget build(BuildContext context) {
    return _MemorialPanel(
      title: 'Life & career',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (index, paragraph) in summary.indexed)
            Padding(
              padding: EdgeInsets.only(top: index == 0 ? 0 : 12),
              child: ConstrainedBox(
                // Longer lines are hard to follow.
                constraints: const BoxConstraints(maxWidth: 760),
                child: Text(
                  paragraph,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 15,
                    height: 1.65,
                  ),
                ),
              ),
            ),
          if (highlights.isNotEmpty) ...[
            const SizedBox(height: 28),
            Text(
              'Career highlights',
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            for (final (index, highlight) in highlights.indexed)
              _CareerHighlight(
                highlight: highlight,
                // Some entries span years ("1950s–1970s").
                yearWidth:
                    highlights.any((item) => item.year.length > 5) ? 92 : 48,
                last: index == highlights.length - 1,
              ),
          ],
        ],
      ),
    );
  }
}

class _LifePanel extends StatelessWidget {
  const _LifePanel({
    required this.player,
    required this.about,
    required this.peakDate,
  });

  final MemorialPlayer player;
  final MemorialPlayerAbout? about;
  final String? peakDate;

  @override
  Widget build(BuildContext context) {
    final age = memorialAge(player.birthDate, player.deathDate);
    return _MemorialPanel(
      title: 'At a glance',
      child: Column(
        children: [
          _FactRow(
            first: true,
            label: 'Born',
            value: formatMemorialProfileDate(player.birthDate),
            detail: about?.birthPlace,
          ),
          _FactRow(
            label: 'Died',
            value: formatMemorialProfileDate(player.deathDate),
            detail: [
              if (age != null) 'Aged $age',
              if (about?.deathPlace case final place?) place,
            ].join(' · '),
            last: player.ratingClassical <= 0,
          ),
          if (player.ratingClassical > 0)
            _FactRow(
              label: 'Peak classical',
              value: player.ratingClassical.toString(),
              detail: peakDate,
              last: true,
            ),
        ],
      ),
    );
  }
}

class _RecordPanel extends StatelessWidget {
  const _RecordPanel({required this.analytics, required this.loading});

  final PlayerAnalytics? analytics;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final value = analytics;
    if (value == null) {
      return const _MemorialPanel(
        title: 'Chess record',
        child: SizedBox(
          height: 72,
          child: Center(
            child: SizedBox.square(
              dimension: 18,
              child: DesktopSpinner(strokeWidth: 1.5),
            ),
          ),
        ),
      );
    }

    final stats = value.resultStats;
    final sides = value.colorStats;
    final topOpening = value.openingStats.firstOrNull;
    return _MemorialPanel(
      title: 'Chess record',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 8,
            children: [
              for (final (label, count, color) in [
                ('Won', stats.wins, context.chessColors.statusGreen),
                ('Draw', stats.draws, context.chessColors.draw),
                ('Lost', stats.losses, context.chessColors.error),
              ])
                Expanded(
                  child: _RecordTile(
                    label: label,
                    count: count,
                    total: stats.totalGames,
                    color: color,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _RecordBar(
            wins: stats.wins,
            draws: stats.draws,
            losses: stats.losses,
            height: 8,
          ),
          const SizedBox(height: 8),
          _FactRow(label: 'Games', value: formatCompactCount(stats.totalGames)),
          if (sides.whiteGames > 0)
            _FactRow(
              label: 'Score as White',
              value: '${(sides.whiteScore * 100).round()}%',
              detail: '${formatCompactCount(sides.whiteGames)} games',
            ),
          if (sides.blackGames > 0)
            _FactRow(
              label: 'Score as Black',
              value: '${(sides.blackScore * 100).round()}%',
              detail: '${formatCompactCount(sides.blackGames)} games',
            ),
          if (value.avgOpponentRating > 0)
            _FactRow(
              label: 'Average opponent',
              value: value.avgOpponentRating.toString(),
              last: topOpening == null,
            ),
          if (topOpening != null)
            _FactRow(
              label: 'Most played opening',
              value: topOpening.eco,
              detail: topOpening.openingName,
              last: true,
            ),
        ],
      ),
    );
  }
}

/// The profile Overview's result tile, without its filter.
class _RecordTile extends StatelessWidget {
  const _RecordTile({
    required this.label,
    required this.count,
    required this.total,
    required this.color,
  });

  final String label;
  final int count;
  final int total;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final light = context.chessColors.isLight;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: light ? .06 : .12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          children: [
            Text(
              total == 0 ? '–' : '${(count / total * 100).toStringAsFixed(1)}%',
              style: TextStyle(
                color: color,
                fontSize: 18,
                height: 1,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 5),
            Text.rich(
              TextSpan(
                text: '$label  ',
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
                children: [
                  TextSpan(
                    text: formatCompactCount(count),
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecordBar extends StatelessWidget {
  const _RecordBar({
    required this.wins,
    required this.draws,
    required this.losses,
    required this.height,
  });

  final int wins;
  final int draws;
  final int losses;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (count, color) in [
              (wins, context.chessColors.statusGreen),
              (draws, const Color(0xFF6D7487)),
              (losses, context.chessColors.error),
            ])
              if (count > 0)
                Expanded(flex: count, child: ColoredBox(color: color)),
          ],
        ),
      ),
    );
  }
}

/// One fact: its name on the left, its value on the right.
class _FactRow extends StatelessWidget {
  const _FactRow({
    required this.label,
    required this.value,
    this.detail,
    this.first = false,
    this.last = false,
  });

  final String label;
  final String value;
  final String? detail;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(top: first ? 0 : 10, bottom: last ? 0 : 10),
      decoration:
          last
              ? null
              : BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: context.chessColors.divider),
                ),
              ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: context.chessColors.metadata,
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  value,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 14,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (detail?.isNotEmpty == true) ...[
                  const SizedBox(height: 2),
                  Text(
                    detail!,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: context.chessColors.metadata,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One step on the career timeline. The line runs from dot to dot.
class _CareerHighlight extends StatelessWidget {
  const _CareerHighlight({
    required this.highlight,
    required this.yearWidth,
    required this.last,
  });

  final MemorialPlayerAchievement highlight;
  final double yearWidth;
  final bool last;

  static const _dotTop = 6.0;
  static const _dot = 8.0;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        if (!last)
          Positioned(
            left: _dot / 2 - 0.5,
            top: _dotTop + _dot + 3,
            bottom: 3 - _dotTop,
            width: 1,
            child: ColoredBox(
              color: context.chessColors.foreground.withValues(alpha: 0.2),
            ),
          ),
        Padding(
          padding: EdgeInsets.only(bottom: last ? 0 : 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: _dot,
                height: _dot,
                margin: const EdgeInsets.only(top: _dotTop),
                decoration: BoxDecoration(
                  color: context.chessColors.accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 14),
              SizedBox(
                width:
                    yearWidth *
                    math.max(
                      1,
                      MediaQuery.textScalerOf(context).scale(14) / 14,
                    ),
                child: Text(
                  highlight.year,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 14,
                    height: 1.45,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  highlight.label,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MemorialAboutStatus extends StatelessWidget {
  const _MemorialAboutStatus({required this.message, this.loading = false});

  final String message;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading) ...[
            const SizedBox(
              width: 16,
              height: 16,
              child: DesktopSpinner(strokeWidth: 1.5),
            ),
            const SizedBox(width: 10),
          ],
          Text(message, style: TextStyle(color: context.chessColors.hint)),
        ],
      ),
    );
  }
}

String formatMemorialProfileDate(String? value) {
  final raw = value?.trim();
  if (raw == null || raw.isEmpty) return 'Unknown';
  final match = RegExp(r'^(\d{4})(?:-(\d{2})(?:-(\d{2}))?)?$').firstMatch(raw);
  if (match == null) return raw;
  final year = int.tryParse(match.group(1) ?? '');
  final month = int.tryParse(match.group(2) ?? '');
  final day = int.tryParse(match.group(3) ?? '');
  if (year == null) return raw;
  if (month == null) return year.toString();
  const months = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  if (month < 1 || month > 12) return raw;
  if (day == null) return '${months[month - 1]} $year';
  return '${months[month - 1]} $day, $year';
}

/// A Memorial player's years for the profile header, such as "1943 – 2008".
String? memorialLifespan(String? born, String? died) {
  String? year(String? date) =>
      RegExp(r'^\d{4}').firstMatch(date?.trim() ?? '')?[0];
  final from = year(born), to = year(died);
  return from == null || to == null ? null : '$from – $to';
}

/// The player's age at death, when both dates are known to the day.
@visibleForTesting
int? memorialAge(String? born, String? died) {
  final day = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  if (!day.hasMatch(born?.trim() ?? '') || !day.hasMatch(died?.trim() ?? '')) {
    return null;
  }
  final from = DateTime.tryParse(born!.trim());
  final to = DateTime.tryParse(died!.trim());
  if (from == null || to == null || !to.isAfter(from)) return null;
  // January 1 often stands for a birthday nobody recorded.
  if (from.month == 1 && from.day == 1) return null;
  final beforeBirthday =
      to.month < from.month || to.month == from.month && to.day < from.day;
  return to.year - from.year - (beforeBirthday ? 1 : 0);
}

/// When the peak rating was published ("July 1972"), from the biography's own
/// peak rating line.
@visibleForTesting
String? memorialPeakDate(List<MemorialPlayerAchievement> achievements) {
  final date = RegExp(r'(?:[A-Z][a-z]{2,8} )?\d{4}$');
  for (final item in achievements) {
    if (!_isPeakRatingAchievement(item.label)) continue;
    final match = RegExp(r'[A-Z][a-z]{2,8} \d{4}$').firstMatch(item.label);
    return match?[0] ?? date.firstMatch(item.year)?[0];
  }
  return null;
}

String _naturalName(String value) {
  final parts = value.split(',');
  if (parts.length < 2) return value.trim();
  return '${parts.skip(1).join(' ').trim()} ${parts.first.trim()}'.trim();
}

String _fallbackSummary({
  required String name,
  required String? title,
  required String federation,
  required String? birthDate,
  required String? deathDate,
}) {
  final titleText = title?.trim().isNotEmpty == true ? ' ${title!.trim()}' : '';
  final federationText =
      federation.trim().isEmpty ? '' : ' who represented ${federation.trim()}';
  return '$name was a$titleText chess player$federationText. ChessEver’s reviewed historical record lists ${formatMemorialProfileDate(birthDate)} – ${formatMemorialProfileDate(deathDate)}.';
}

bool _isPeakRatingAchievement(String label) {
  return RegExp(
    r'^(?:Peak\b.*\brating\b|Reached a peak\b.*\brating\b)',
    caseSensitive: false,
  ).hasMatch(label);
}
