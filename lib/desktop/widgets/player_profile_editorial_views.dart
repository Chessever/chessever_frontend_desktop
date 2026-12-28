import 'dart:async';

import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/news/news_cover.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_rankings_button.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/memorial_player_about_view.dart'
    show formatMemorialProfileDate;
import 'package:chessever/desktop/widgets/player_about_layout.dart';
import 'package:chessever/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

TextStyle _heading(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontWeight: FontWeight.w700,
  fontSize: 18,
);
TextStyle _label(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontWeight: FontWeight.w600,
  fontSize: 14,
);
TextStyle _body(BuildContext context) =>
    TextStyle(color: context.chessColors.secondary, fontSize: 14, height: 1.5);
EdgeInsets _editorialPadding(BuildContext context) =>
    isCompactWebLayout(context)
        ? const EdgeInsets.fromLTRB(16, 12, 16, 128)
        : const EdgeInsets.all(20);

/// A regular player's About page, in the Memorial page's design.
///
/// The results come from the same statistics the Overview tab shows, so this
/// page asks the server for nothing of its own.
class PlayerBiographyView extends ConsumerWidget {
  const PlayerBiographyView({
    super.key,
    required this.biography,
    required this.title,
    required this.birthday,
    required this.peakClassical,
    required this.playerKey,
  });

  final PlayerBiography biography;
  final String? title;

  /// The birth year on the player's FIDE record.
  final String? birthday;
  final PlayerPeakRating? peakClassical;
  final PlayerProfileKey playerKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A phone shows the life story alone; the results are on Overview.
    final stats =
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
    final analytics = stats.valueOrNull;
    final hasGames = (analytics?.resultStats.totalGames ?? 0) > 0;
    final facts = _facts();
    return PlayerAboutLayout(
      facts:
          facts.isEmpty
              ? null
              : PlayerAboutPanel(
                title: 'At a glance',
                child: Column(
                  children: [
                    for (final (index, fact) in facts.indexed)
                      PlayerAboutFact(
                        first: index == 0,
                        label: fact.label,
                        value: fact.value,
                        detail: fact.detail,
                        last: index == facts.length - 1,
                      ),
                    const SizedBox(height: 12),
                    PeakRankingsLink(month: peakClassical?.month),
                  ],
                ),
              ),
      story: PlayerAboutStory(
        summary: biography.summary,
        highlights: biography.achievements,
        footer:
            biography.sources.isEmpty
                ? null
                : BiographySources(biography.sources),
      ),
      record:
          hasGames || (analytics == null && stats.isLoading)
              ? PlayerAboutRecord(analytics: analytics)
              : null,
    );
  }

  List<({String label, String value, String? detail})> _facts() {
    final born = biography.birthDate ?? birthday?.trim();
    final titleName = chessTitleName(title);
    return [
      if (born != null && born.isNotEmpty)
        (
          label: 'Born',
          value: formatMemorialProfileDate(born),
          detail: biography.birthPlace,
        ),
      if (titleName != null)
        (
          label: 'Chess title',
          value: titleName,
          detail: switch (biography.titleYear) {
            final year? => 'Since $year',
            null => null,
          },
        ),
      if (peakClassical case final peak?)
        (
          label: 'Peak classical',
          value: '${peak.rating}',
          detail: switch (peak.month) {
            final month? => formatMemorialProfileDate(month),
            null => null,
          },
        ),
    ];
  }
}

const _titleNames = {
  'GM': 'Grandmaster',
  'IM': 'International Master',
  'FM': 'FIDE Master',
  'CM': 'Candidate Master',
  'WGM': 'Woman Grandmaster',
  'WIM': 'Woman International Master',
  'WFM': 'Woman FIDE Master',
  'WCM': 'Woman Candidate Master',
};

String? chessTitleName(String? title) =>
    _titleNames[title?.trim().toUpperCase()];

/// Opens the world rankings of the month a player peaked, under "At a glance".
class PeakRankingsLink extends StatelessWidget {
  const PeakRankingsLink({super.key, required this.month});

  /// As `YYYY-MM`; without one the link opens the Time Machine itself.
  final String? month;

  @override
  Widget build(BuildContext context) {
    final history = playerPeakRankings(month);
    return _EditorialAction(
      history.anchor == null
          ? 'Rankings Time Machine'
          : 'World rankings at peak',
      () => openRankingsLocation(
        ProviderScope.containerOf(context, listen: false),
        history,
      ),
    );
  }
}

/// Where a biography's facts come from, at its foot.
class BiographySources extends StatelessWidget {
  const BiographySources(this.sources, {super.key});

  final List<({String label, Uri url})> sources;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const PlayerAboutHeading('Sources'),
      const SizedBox(height: 14),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final source in sources)
            _EditorialAction(
              source.label,
              () => unawaited(_openSource(context, source.url)),
              external: true,
            ),
        ],
      ),
    ],
  );

  Future<void> _openSource(BuildContext context, Uri url) async {
    try {
      if (await launchContentUrl(url)) return;
    } on Exception {
      // Also handle browsers with a blocked or missing link handler.
    }
    if (context.mounted) {
      showDesktopToast(context, "Couldn't open the source.", error: true);
    }
  }
}

class PlayerRelatedNewsView extends StatelessWidget {
  const PlayerRelatedNewsView({
    super.key,
    required this.playerName,
    required this.editorial,
    required this.onRetry,
  });

  final String playerName;
  final AsyncValue<PlayerEditorial> editorial;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final groups = editorial.valueOrNull?.news;
    if (groups == null) {
      return PlayerEditorialStatus(
        loading: editorial.isLoading,
        message: 'Could not load player news.',
        onRetry: onRetry,
      );
    }
    final site = Uri.https('chessever.com');
    final padding = _editorialPadding(context);
    // A player can have hundreds of stories. Build only the rows in and
    // around the viewport, including their cover images and disclosures.
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = ((constraints.maxWidth - 1024) / 2).clamp(
          padding.left,
          double.infinity,
        );
        final columns = constraints.maxWidth - 2 * side >= 680 ? 2 : 1;
        final rows = (groups.length + columns - 1) ~/ columns;
        Widget card(int index) {
          final group = groups[index];
          return _PlayerNewsCard(
            key: ValueKey(group.latest.path),
            group: group,
            site: site,
          );
        }

        return ListView.builder(
          primary: false,
          padding: padding.copyWith(left: side, right: side),
          itemCount: rows + 2,
          itemBuilder: (_, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('News about $playerName', style: _heading(context)),
                  if (groups.isEmpty) ...[
                    const SizedBox(height: 12),
                    Text('No related news yet.', style: _body(context)),
                  ],
                ],
              );
            }
            if (index == rows + 1) {
              return Padding(
                padding: const EdgeInsets.only(top: 16),
                child: _EditorialAction(
                  'More ChessEver News',
                  () => _openNews(context, site.resolve('/news')),
                ),
              );
            }
            final first = (index - 1) * columns;
            return Padding(
              padding: const EdgeInsets.only(top: 16),
              child:
                  columns == 1
                      ? card(first)
                      : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: card(first)),
                          const SizedBox(width: 16),
                          if (first + 1 < groups.length)
                            Expanded(child: card(first + 1))
                          else
                            const Spacer(),
                        ],
                      ),
            );
          },
        );
      },
    );
  }
}

class _PlayerNewsCard extends StatelessWidget {
  const _PlayerNewsCard({super.key, required this.group, required this.site});

  final PlayerNewsGroup group;
  final Uri site;

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: context.chessColors.panel,
      border: Border.all(color: context.chessColors.divider),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ArticleLink(article: group.latest, site: site, feature: group),
        if (group.articles.length > 1)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: FAccordion(
              children: [
                FAccordionItem(
                  title: Text('Show all ${group.articles.length} articles'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final article in group.articles)
                        _ArticleLink(article: article, site: site),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _ArticleLink extends StatelessWidget {
  const _ArticleLink({required this.article, required this.site, this.feature});

  final PlayerNewsArticle article;
  final Uri site;
  final PlayerNewsGroup? feature;

  @override
  Widget build(BuildContext context) {
    final uri = site.resolve(article.path);
    final link = NewsLink.parse(uri);
    if (link == null || link.id == null || link.publisher.isAuxiliary) {
      return const SizedBox.shrink();
    }
    final ratio = link.publisher.coverAspectRatio ?? 16 / 9;
    final story = feature;
    final date = article.publishedAt;
    final credit = [
      link.publisher.name,
      if (date != null) DateFormat.yMMMd('en_US').format(date.toUtc()),
    ].join(' · ');

    return DesktopRankingsButton(
      onPress: () => _openNews(context, uri),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (story != null)
            LayoutBuilder(
              builder: (_, constraints) {
                final width = constraints.maxWidth;
                final image = story.imageUrl?.trim();
                final source =
                    image == null || image.isEmpty ? null : Uri.tryParse(image);
                final cover = source == null ? null : site.resolveUri(source);
                return NewsCoverImage(
                  url:
                      cover != null &&
                              cover.scheme == 'https' &&
                              cover.host.isNotEmpty &&
                              cover.userInfo.isEmpty
                          ? cover.toString()
                          : null,
                  width: width,
                  height: width / ratio,
                  sourceAspectRatio: ratio,
                );
              },
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  credit,
                  style: TextStyle(
                    color: context.chessColors.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  article.title,
                  style:
                      story == null
                          ? _label(context)
                          : _heading(
                            context,
                          ).copyWith(fontSize: 16, height: 1.3),
                ),
                if (story != null && story.description.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    story.description,
                    style: _body(context),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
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

void _openNews(BuildContext context, Uri uri) => unawaited(
  openDesktopAttachment(uri, ProviderScope.containerOf(context, listen: false)),
);

class PlayerEditorialStatus extends StatelessWidget {
  const PlayerEditorialStatus({
    super.key,
    required this.loading,
    required this.message,
    required this.onRetry,
  });

  final bool loading;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child:
        loading
            ? const SizedBox.square(
              dimension: 20,
              child: DesktopSpinner(strokeWidth: 2, semanticsLabel: 'Loading'),
            )
            : SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    message,
                    style: _body(context),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  _EditorialAction('Retry', onRetry),
                ],
              ),
            ),
  );
}

class _EditorialAction extends StatelessWidget {
  const _EditorialAction(this.label, this.onPress, {this.external = false});

  final String label;
  final VoidCallback onPress;
  final bool external;

  @override
  Widget build(BuildContext context) => DesktopRankingsButton(
    outlined: true,
    onPress: onPress,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: isCompactWebLayout(context) ? 44 : 36,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                label,
                style: _label(context),
                textAlign: TextAlign.center,
              ),
            ),
            if (external) ...[
              const SizedBox(width: 8),
              Icon(
                FIcons.externalLink,
                size: 14,
                color: context.chessColors.secondary,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
