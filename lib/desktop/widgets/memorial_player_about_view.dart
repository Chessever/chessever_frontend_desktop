import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/player_about_layout.dart';
import 'package:chessever/desktop/widgets/player_profile_editorial_views.dart'
    show BiographySources, PeakRankingsLink, chessTitleName;
import 'package:chessever/repository/gamebase/memorial_player.dart';
import 'package:chessever/repository/gamebase/memorial_player_about.dart';
import 'package:chessever/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever/theme/app_theme.dart';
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
    // A phone shows the life story alone, so it does not ask for results.
    final analytics =
        isCompactWebLayout(context)
            ? const AsyncValue<PlayerAnalytics?>.data(null)
            : ref.watch(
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
    final sources = about?.sources ?? const [];
    final hasGames = (analytics?.resultStats.totalGames ?? 0) > 0;
    final highlights = achievements
        .where((item) => !_isPeakRatingAchievement(item.label))
        .toList(growable: false);
    return PlayerAboutLayout(
      facts: _LifePanel(
        player: player,
        about: about,
        peakDate: memorialPeakDate(achievements),
      ),
      story: PlayerAboutStory(
        summary: summary,
        highlights: [
          for (final item in highlights) (year: item.year, label: item.label),
        ],
        footer: sources.isEmpty ? null : BiographySources(sources),
      ),
      record:
          hasGames || (analytics == null && analyticsLoading)
              ? PlayerAboutRecord(analytics: analytics)
              : null,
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
    final titleName = chessTitleName(player.title);
    final peakMonth = memorialPeakMonth(peakDate);
    return PlayerAboutPanel(
      title: 'At a glance',
      child: Column(
        children: [
          PlayerAboutFact(
            first: true,
            label: 'Born',
            value: formatMemorialProfileDate(player.birthDate),
            detail: about?.birthPlace,
          ),
          PlayerAboutFact(
            label: 'Died',
            value: formatMemorialProfileDate(player.deathDate),
            detail: [
              if (age != null) 'Aged $age',
              if (about?.deathPlace case final place?) place,
            ].join(' · '),
            last: titleName == null && player.ratingClassical <= 0,
          ),
          if (titleName != null)
            PlayerAboutFact(
              label: 'Chess title',
              value: titleName,
              last: player.ratingClassical <= 0,
            ),
          if (player.ratingClassical > 0)
            PlayerAboutFact(
              label: 'Peak classical',
              value: player.ratingClassical.toString(),
              detail:
                  peakMonth == null
                      ? peakDate
                      : formatMemorialProfileDate(peakMonth),
              last: true,
            ),
          const SizedBox(height: 12),
          PeakRankingsLink(month: peakMonth),
        ],
      ),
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

/// [memorialPeakDate] as `YYYY-MM`, or null when it names no month.
@visibleForTesting
String? memorialPeakMonth(String? peakDate) {
  final match = RegExp(
    r'^([A-Z][a-z]{2})[a-z]* (\d{4})$',
  ).firstMatch(peakDate ?? '');
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final month = match == null ? 0 : months.indexOf(match[1]!) + 1;
  return month == 0 ? null : '${match![2]}-${'$month'.padLeft(2, '0')}';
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
