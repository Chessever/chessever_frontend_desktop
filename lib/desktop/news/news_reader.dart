import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/news/article_event_links.dart';
import 'package:chessever/desktop/news/news_content.dart';
import 'package:chessever/desktop/news/news_cover.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/news/news_repository.dart';
import 'package:chessever/desktop/news/news_rich_blocks.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/editorial/editorial_links.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/theme/app_theme.dart';

/// Widest the article's text runs; longer lines stop reading well.
const double kNewsReadingWidth = 720;

/// The reader's content edges when no page grid places it.
const EdgeInsets kNewsReaderMargin = EdgeInsets.symmetric(horizontal: 32);

/// Copies the article's chessever.com address (the website's
/// `/news/<id>/<slug>`, partners under `/news/partners/<source>/...`,
/// Auxiliary News at `/auxnews/<id>/<slug>`).
Future<void> copyNewsLink(BuildContext context, FeedNews news) async {
  final url = newsReaderDocument(news).shareUrl;
  try {
    await Clipboard.setData(ClipboardData(text: url));
    if (context.mounted) showDesktopToast(context, 'Link copied');
  } catch (_) {
    if (context.mounted) {
      showDesktopToast(context, "Couldn't copy the link.", error: true);
    }
  }
}

/// Opens the partner’s credited original in the browser.
Future<void> _openNewsOriginal(BuildContext context, FeedNews news) async {
  final uri = newsReaderDocument(news).webUri;
  var opened = false;
  if (uri != null) {
    try {
      opened = await launchDesktopWebUrl(uri);
    } catch (_) {
      opened = false;
    }
  }
  if (!opened && context.mounted) {
    showDesktopToast(context, "Couldn't open the link.", error: true);
  }
}

/// The label of [openNewsOriginal] for [news].
String _newsOriginalLabel(FeedNews news) => 'Read on ${news.publisher.name}';

/// One article, typeset for reading: cover, headline, byline, the body's
/// rich blocks, the story's source and its related articles. The body is a
/// lazy sliver list, so a long results table or a dozen pictures far below
/// cost nothing until they scroll in.
class DesktopNewsReader extends ConsumerStatefulWidget {
  const DesktopNewsReader({
    super.key,
    required this.news,
    required this.controller,
    required this.onOpenArticle,
    this.margin = kNewsReaderMargin,
  });

  final FeedNews news;

  /// Where the page's content edges sit inside the reader: the actions row
  /// ends on the right one and the article column is centred between them.
  final EdgeInsets margin;

  /// Owned by the pane, so PageUp / PageDown can scroll the article.
  final ScrollController controller;

  /// Shows another article (by [FeedNews.key]) in this reader.
  final ValueChanged<String> onOpenArticle;

  @override
  ConsumerState<DesktopNewsReader> createState() => _DesktopNewsReaderState();
}

class _DesktopNewsReaderState extends ConsumerState<DesktopNewsReader> {
  void _openLink(Uri uri) {
    // Another story opens right here, in the reader.
    final link = NewsLink.parse(uri);
    if (link?.key case final String key) {
      if (key != widget.news.key) widget.onOpenArticle(key);
      return;
    }
    final listed = newsArticleAt(uri, [
      ...ref.read(desktopNewsCatalogProvider).items,
      ...ref.read(desktopAuxNewsCatalogProvider).items,
    ]);
    if (listed != null) {
      if (listed.key != widget.news.key) widget.onOpenArticle(listed.key);
      return;
    }
    // A share image or OG card of a chessever.com page (standings.png, a
    // player's profile.png, /api/og/player) means that page, as on the
    // phone. Ordinary links keep their own address, fragment included.
    final path = uri.path;
    if (path.endsWith('.png') || path.startsWith('/api/og/')) {
      final internal = normalizeNewsInternalHref(uri.toString());
      if (internal != null) {
        uri = Uri.parse(kChesseverSiteUrl).resolve(internal);
      }
    }
    // Events, games, players and app pages open in the workspace; anything
    // else in the browser. The editorial opener owns both decisions.
    if (editorialLink(uri.toString()) == null) {
      showDesktopToast(context, "Couldn't open the link.", error: true);
      return;
    }
    unawaited(ref.read(desktopEditorialLinkOpenerProvider)(context, uri));
  }

  @override
  Widget build(BuildContext context) {
    final news = widget.news;
    final document = newsReaderDocument(news);
    final margin = widget.margin;
    return LayoutBuilder(
      builder: (context, constraints) {
        // The article column is centred between the page's content edges;
        // the actions above it end on the page's end edge, under the title
        // row's own controls.
        final available = math.max(
          0.0,
          constraints.maxWidth - margin.horizontal,
        );
        final column = math.min(kNewsReadingWidth, available);
        final start = margin.left + (available - column) / 2;
        final end = math.max(0.0, constraints.maxWidth - start - column);
        final items = _items(news, document, column);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                margin.left,
                0,
                margin.right,
                PageGrid.space3,
              ),
              child: _ReaderActions(news: news),
            ),
            Expanded(
              child: SelectionArea(
                child: CustomScrollView(
                  key: ValueKey('news_reader_${news.key}'),
                  controller: widget.controller,
                  physics: const DesktopScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        start,
                        PageGrid.space2,
                        end,
                        56,
                      ),
                      sliver: SliverList.builder(
                        itemCount: items.length,
                        itemBuilder: (context, index) => items[index](),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// The article top to bottom, each piece built only when it scrolls in.
  List<Widget Function()> _items(
    FeedNews news,
    NewsReaderDocument document,
    double column,
  ) {
    final aspect = news.publisher.coverAspectRatio ?? 16 / 9;
    Widget gap(double height, Widget child) =>
        Padding(padding: EdgeInsets.only(bottom: height), child: child);
    return [
      if (news.imageUrl != null)
        () => gap(
          28,
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: NewsCoverImage(
              url: news.imageUrl,
              width: column,
              height: math.min(column / aspect, 420),
              sourceAspectRatio: aspect,
            ),
          ),
        ),
      () => gap(12, _PublisherLine(news: news)),
      () => gap(
        document.author == null && !document.showLead ? 28 : 14,
        Semantics(
          header: true,
          child: Text(
            news.title,
            style: const TextStyle(
              color: kWhiteColor,
              fontSize: 30,
              height: 1.22,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
            ),
          ),
        ),
      ),
      if (document.author case final NewsAuthor author)
        () => gap(
          document.showLead ? 16 : 28,
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'By '),
                TextSpan(
                  text: author.displayName,
                  style: const TextStyle(
                    color: kWhiteColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(text: '  ·  ${author.role}'),
              ],
            ),
            style: const TextStyle(color: kWhiteColor70, fontSize: 13.5),
          ),
        ),
      if (news.publisher == NewsPublisher.chessever)
        () => ArticleEventLinks(
          key: ValueKey('article_events_${news.key}'),
          articleKey: news.key,
          onOpen: _openLink,
        ),
      if (document.showLead)
        () => gap(
          28,
          Text(
            news.summary,
            style: const TextStyle(
              color: kWhiteColor70,
              fontSize: 17.5,
              height: 1.55,
            ),
          ),
        ),
      for (final block in document.blocks) () => gap(22, _block(block, column)),
      if (document.photoCredit case final String credit)
        () => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: _PhotoCredit(
            key: ValueKey('photo_credit_${news.key}'),
            markdown: credit,
            onLink: _openLink,
          ),
        ),
      if (document.sourceUri case final Uri source)
        () => Padding(
          padding: EdgeInsets.only(top: document.photoCredit == null ? 16 : 8),
          child: _FooterLink(
            label: document.sourceLabel ?? 'Open Source',
            onPress: () => _openLink(source),
          ),
        ),
      if (news.publisher.isPartner && document.webUri != null)
        () => Padding(
          padding: EdgeInsets.only(top: document.sourceUri == null ? 16 : 8),
          child: _FooterLink(
            label: _newsOriginalLabel(news),
            onPress: () => unawaited(_openNewsOriginal(context, news)),
          ),
        ),
      if (!news.publisher.isPartner)
        () => NewsRelatedArticles(
          key: ValueKey('news_related_${news.key}'),
          articleId: news.id,
          publisher: news.publisher,
          onOpen: widget.onOpenArticle,
        ),
    ];
  }

  Widget _block(NewsBlock block, double column) => switch (block) {
    NewsMarkdownBlock(:final markdown) => NewsMarkdown(
      markdown: markdown,
      onLink: _openLink,
    ),
    NewsParagraphBlock(:final text) => NewsMarkdown(
      markdown: sanitizeNewsMarkdown(text),
      onLink: _openLink,
    ),
    NewsSectionBlock(:final text) => NewsSectionHeading(text: text),
    NewsYoutubeBlock(:final videoId) => NewsYoutubeCard(
      videoId: videoId,
      onLink: _openLink,
      width: column,
    ),
    NewsResultsBlock(:final snapshot) => NewsResultsView(
      snapshot: snapshot,
      onLink: _openLink,
    ),
    NewsPairingsBlock(:final snapshot) => NewsPairingsView(
      snapshot: snapshot,
      onLink: _openLink,
    ),
  };
}

/// `ChessEver News · December 5, 2026`: whose story and when.
class _PublisherLine extends StatelessWidget {
  const _PublisherLine({required this.news});

  final FeedNews news;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: news.publisher.name,
          style: const TextStyle(
            color: kWhiteColor,
            fontWeight: FontWeight.w600,
          ),
        ),
        TextSpan(text: '  ·  ${formatNewsDate(news.publishedAt)}'),
      ],
    ),
    style: const TextStyle(color: kWhiteColor70, fontSize: 13),
  );
}

/// Copy link and the credited original, above the article.
class _ReaderActions extends StatelessWidget {
  const _ReaderActions({required this.news});

  final FeedNews news;

  @override
  Widget build(BuildContext context) {
    final hasOriginal =
        news.publisher.isPartner && newsReaderDocument(news).webUri != null;
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        _ActionPill(
          label: 'Copy link',
          icon: Icons.link_rounded,
          onPress: () => unawaited(copyNewsLink(context, news)),
        ),
        if (hasOriginal) ...[
          const SizedBox(width: PageGrid.space2),
          _ActionPill(
            label: _newsOriginalLabel(news),
            icon: Icons.north_east_rounded,
            onPress: () => unawaited(_openNewsOriginal(context, news)),
          ),
        ],
      ],
    );
  }
}

/// The toolbar pill, reachable with Tab, Enter and Space.
class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.label,
    required this.icon,
    required this.onPress,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => DesktopKeyboardAction(
    label: label,
    onPress: onPress,
    child: DesktopToolbarPillButton(label: label, icon: icon, onPress: onPress),
  );
}

/// Keeps full linked attribution available without interrupting the story.
class _PhotoCredit extends StatefulWidget {
  const _PhotoCredit({super.key, required this.markdown, required this.onLink});

  final String markdown;
  final NewsLinkHandler onLink;

  @override
  State<_PhotoCredit> createState() => _PhotoCreditState();
}

class _PhotoCreditState extends State<_PhotoCredit> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        expanded: _expanded,
        child: _FooterLink(
          label: 'Photo credit',
          expanded: _expanded,
          onPress: () => setState(() => _expanded = !_expanded),
        ),
      ),
      if (_expanded)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: NewsMarkdown(markdown: widget.markdown, onLink: widget.onLink),
        ),
    ],
  );
}

class _FooterLink extends StatelessWidget {
  const _FooterLink({
    required this.label,
    required this.onPress,
    this.expanded,
  });

  final bool? expanded;

  final String label;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => NewsLinkSurface(
    label: label,
    onPress: onPress,
    builder:
        (hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            color: hovered ? kBlack3Color : kBlack2Color,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: hovered ? kWhiteColor : kWhiteColor70,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (expanded case final bool open)
                Icon(
                  open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                  size: 20,
                  color: hovered ? kWhiteColor : kWhiteColor70,
                )
              else
                NewsOutArrow(color: hovered ? kWhiteColor : kWhiteColor70),
            ],
          ),
        ),
  );
}

/// The other stories of this article's daily group, newest first, paged as
/// on the phone. A click shows the story in this reader.
class NewsRelatedArticles extends ConsumerStatefulWidget {
  const NewsRelatedArticles({
    super.key,
    required this.articleId,
    required this.publisher,
    required this.onOpen,
    this.inline = false,
  });

  final int articleId;

  /// ChessEver News or Auxiliary News: each has its own groups.
  final NewsPublisher publisher;
  final ValueChanged<String> onOpen;
  final bool inline;

  @override
  ConsumerState<NewsRelatedArticles> createState() => _RelatedArticlesState();
}

// Kept alive: the reader body is a lazy list, and recreating this section
// after it scrolls out would refetch the group and drop loaded pages.
class _RelatedArticlesState extends ConsumerState<NewsRelatedArticles>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final List<NewsGroupArticle> _items = [];
  bool _loading = true;
  bool _failed = false;
  bool _more = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final page = await ref
          .read(newsGroupRepositoryProviderFor(widget.publisher))
          .load(widget.articleId, offset: _items.length);
      if (!mounted) return;
      setState(() {
        _items.addAll(page.items);
        _more = page.hasMore;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!_loading && !_failed && _items.isEmpty) return const SizedBox.shrink();
    final time = DateFormat('MMM d · h:mm a');
    return Padding(
      padding: EdgeInsets.only(top: widget.inline ? 0 : 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.inline) ...[
            const Text('More from this day', style: PageTitleRow.sectionStyle),
            const SizedBox(height: 10),
          ],
          for (final item in _items)
            NewsLinkSurface(
              key: ValueKey('news_related_row_${item.key}'),
              label: item.title,
              onPress: () => widget.onOpen(item.key),
              builder:
                  (hovered) => AnimatedContainer(
                    duration: const Duration(milliseconds: 100),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: hovered ? kBlack3Color : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kWhiteColor,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          time.format(item.publishedAt.toLocal()),
                          style: const TextStyle(
                            color: kWhiteColor70,
                            fontSize: 12,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                child: SizedBox.square(
                  dimension: 18,
                  child: DesktopSpinner(strokeWidth: 2, color: kPrimaryColor),
                ),
              ),
            )
          else if (_failed || _more)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: _ActionPill(
                  label:
                      _failed
                          ? "Couldn't load. Retry"
                          : widget.inline
                          ? 'Load more articles'
                          : 'More from this day',
                  icon:
                      _failed
                          ? Icons.refresh_rounded
                          : Icons.expand_more_rounded,
                  onPress: () => unawaited(_load()),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A reader for an article known only by its key: the list's copy when it
/// has one, otherwise fetched.
class DesktopNewsReaderForKey extends ConsumerWidget {
  const DesktopNewsReaderForKey({
    super.key,
    required this.articleKey,
    required this.controller,
    required this.onOpenArticle,
    this.margin = kNewsReaderMargin,
  });

  final String articleKey;
  final ScrollController controller;
  final ValueChanged<String> onOpenArticle;

  /// See [DesktopNewsReader.margin].
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listed = ref.watch(
      newsCatalogProviderFor(
        DesktopNewsFeed.ofKey(articleKey),
      ).select((state) => state.byKey(articleKey)),
    );
    if (listed != null) {
      return DesktopNewsReader(
        news: listed,
        controller: controller,
        onOpenArticle: onOpenArticle,
        margin: margin,
      );
    }
    final article = ref.watch(desktopNewsArticleProvider(articleKey));
    return article.when(
      loading:
          () => const Center(
            child: SizedBox.square(
              dimension: 20,
              child: DesktopSpinner(strokeWidth: 2, color: kPrimaryColor),
            ),
          ),
      error:
          (_, _) => NewsPaneMessage(
            title: "Couldn't load this article",
            body: 'Check your connection and try again.',
            actionLabel: 'Retry',
            onAction:
                () => ref.invalidate(desktopNewsArticleProvider(articleKey)),
          ),
      data:
          (news) =>
              news == null
                  ? const NewsPaneMessage(
                    title: 'Article unavailable',
                    body: 'It may have been unpublished or moved.',
                  )
                  : DesktopNewsReader(
                    news: news,
                    controller: controller,
                    onOpenArticle: onOpenArticle,
                    margin: margin,
                  ),
    );
  }
}

/// A centred title, a line of help and at most one action: the empty,
/// error and unavailable states, as the Likes pane draws them.
class NewsPaneMessage extends StatelessWidget {
  const NewsPaneMessage({
    super.key,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: DesktopScrollHost(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: kWhiteColor,
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                body,
                textAlign: TextAlign.center,
                style: const TextStyle(color: kWhiteColor70, fontSize: 13),
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 12),
              _ActionPill(
                label: actionLabel!,
                icon: Icons.refresh_rounded,
                onPress: onAction!,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
