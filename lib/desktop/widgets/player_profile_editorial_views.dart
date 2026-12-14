import 'dart:async';

import 'package:chessever/desktop/news/news_cover.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_rankings_button.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

const _heading = TextStyle(
  color: kWhiteColor,
  fontWeight: FontWeight.w700,
  fontSize: 18,
);
const _label = TextStyle(
  color: kWhiteColor,
  fontWeight: FontWeight.w600,
  fontSize: 14,
);
const _body = TextStyle(color: kWhiteColor70, fontSize: 13, height: 1.5);

EdgeInsets _editorialPadding(BuildContext context) =>
    isCompactWebLayout(context)
        ? const EdgeInsets.fromLTRB(16, 12, 16, 76)
        : const EdgeInsets.all(20);

class PlayerBiographyView extends StatelessWidget {
  const PlayerBiographyView({
    super.key,
    required this.biography,
    required this.title,
    required this.birthday,
  });

  final PlayerBiography biography;
  final String? title;
  final String? birthday;

  @override
  Widget build(BuildContext context) {
    final facts = [
      if (birthday != null && birthday!.trim().isNotEmpty) ('Born', birthday!),
      if (title != null && title!.trim().isNotEmpty) ('Chess title', title!),
    ];
    return ListView(
      primary: false,
      padding: _editorialPadding(context),
      children: [
        const Text('Player biography', style: _heading),
        if (facts.isNotEmpty) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 24,
            runSpacing: 10,
            children: [
              for (final (label, value) in facts)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: _body),
                    Text(value, style: _label),
                  ],
                ),
            ],
          ),
        ],
        for (final paragraph in biography.summary) ...[
          const SizedBox(height: 12),
          Text(paragraph, style: _body),
        ],
        if (biography.achievements.isNotEmpty) ...[
          const SizedBox(height: 24),
          const Text('Career highlights', style: _heading),
          for (final achievement in biography.achievements)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                [
                  if (achievement.year case final year?) year,
                  achievement.label,
                ].join(' · '),
                style: _body,
              ),
            ),
        ],
        if (biography.sources.isNotEmpty) ...[
          const SizedBox(height: 24),
          const Text('Sources', style: _heading),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final source in biography.sources)
                _EditorialAction(
                  source.label,
                  () => unawaited(
                    launchUrl(source.url, mode: LaunchMode.externalApplication),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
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
    return ListView(
      primary: false,
      padding: _editorialPadding(context),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1024),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('News about $playerName', style: _heading),
                const SizedBox(height: 4),
                const Text(
                  'Published stories linked to this player’s verified FIDE profile.',
                  style: _body,
                ),
                const SizedBox(height: 16),
                if (groups.isEmpty)
                  const Text('No related news yet.', style: _body)
                else
                  LayoutBuilder(
                    builder: (_, constraints) {
                      const gap = 16.0;
                      final width = constraints.maxWidth;
                      final cardWidth =
                          width >= 680 ? (width - gap) / 2 : width;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (final group in groups)
                            SizedBox(
                              key: ValueKey(group.latest.path),
                              width: cardWidth,
                              child: _PlayerNewsCard(group: group, site: site),
                            ),
                        ],
                      );
                    },
                  ),
                const SizedBox(height: 18),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _EditorialAction(
                    'More ChessEver News',
                    () => _openNews(context, site.resolve('/news')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PlayerNewsCard extends StatelessWidget {
  const _PlayerNewsCard({required this.group, required this.site});

  final PlayerNewsGroup group;
  final Uri site;

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: kBlack2Color,
      border: Border.all(color: kDividerColor),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ArticleLink(article: group.latest, site: site, feature: group),
        if (group.articles.length > 1)
          FTheme(
            data: FThemes.zinc.dark,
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
    final story = feature;
    final date = article.publishedAt;
    final dateLabel =
        date == null ? null : DateFormat.yMMMd('en_US').format(date.toUtc());

    return DesktopRankingsButton(
      onPress: () {
        if (NewsLink.parse(uri)?.id != null) _openNews(context, uri);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (story != null)
            LayoutBuilder(
              builder: (_, constraints) {
                final width = constraints.maxWidth;
                final image = story.imageUrl;
                return NewsCoverImage(
                  url: image == null ? null : site.resolve(image).toString(),
                  width: width,
                  height: width * 9 / 16,
                );
              },
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (story != null) ...[
                  if (story.articles.length > 1)
                    Text(
                      '${story.articles.length} articles · Latest',
                      style: _body,
                    ),
                  if (dateLabel != null)
                    Text(
                      dateLabel,
                      style: const TextStyle(
                        color: kPrimaryColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  const SizedBox(height: 4),
                ],
                Text(article.title, style: _label),
                if (story == null && dateLabel != null)
                  Text(dateLabel, style: _body),
                if (story != null && story.description.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    story.description,
                    style: _body,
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
              child: DesktopSpinner(strokeWidth: 2),
            )
            : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(message, style: _body),
                const SizedBox(height: 8),
                _EditorialAction('Retry', onRetry),
              ],
            ),
  );
}

class _EditorialAction extends StatelessWidget {
  const _EditorialAction(this.label, this.onPress);

  final String label;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => DesktopRankingsButton(
    outlined: true,
    onPress: onPress,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Text(label, style: _label),
    ),
  );
}
