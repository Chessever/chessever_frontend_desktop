import 'dart:async';

import 'package:chessever/desktop/news/news_cover.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_rankings_button.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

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
TextStyle _paragraph(BuildContext context) =>
    TextStyle(color: context.chessColors.foreground, fontSize: 15, height: 1.6);

EdgeInsets _editorialPadding(BuildContext context) =>
    isCompactWebLayout(context)
        ? const EdgeInsets.fromLTRB(16, 12, 16, 128)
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
    return SingleChildScrollView(
      primary: false,
      padding: _editorialPadding(context),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Player biography', style: _heading(context)),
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
                          Text(label, style: _body(context)),
                          Text(value, style: _label(context)),
                        ],
                      ),
                  ],
                ),
              ],
              for (final paragraph in biography.summary) ...[
                const SizedBox(height: 12),
                Text(paragraph, style: _paragraph(context)),
              ],
              if (biography.achievements.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text('Career highlights', style: _heading(context)),
                for (final achievement in biography.achievements)
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsetsDirectional.only(start: 12),
                    decoration: BoxDecoration(
                      border: BorderDirectional(
                        start: BorderSide(
                          color: context.chessColors.accent,
                          width: 2,
                        ),
                      ),
                    ),
                    child: Text(
                      [
                        if (achievement.year case final year?) year,
                        achievement.label,
                      ].join(' · '),
                      style: _paragraph(context),
                    ),
                  ),
              ],
              if (biography.sources.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text('Sources', style: _heading(context)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final source in biography.sources)
                      _EditorialAction(
                        source.label,
                        () => unawaited(_openSource(context, source.url)),
                        external: true,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openSource(BuildContext context, Uri url) async {
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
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
