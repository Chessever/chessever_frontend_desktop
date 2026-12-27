import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/news/article_event_links.dart';
import 'package:chessever/desktop/news/news_content.dart';
import 'package:chessever/desktop/news/news_cover.dart';
import 'package:chessever/desktop/news/news_controls.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/news/news_repository.dart';
import 'package:chessever/desktop/news/news_rich_blocks.dart';
import 'package:chessever/desktop/news/news_story.dart';
import 'package:chessever/desktop/news/news_story_board.dart';
import 'package:chessever/desktop/news/news_story_view.dart';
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
const double kNewsReadingWidth = 848;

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
    this.navigation,
    this.onNext,
    this.margin = kNewsReaderMargin,
  });

  final FeedNews news;

  /// Where the page's content edges sit inside the reader: the actions row
  /// ends on the right one and the article column is centred between them.
  final EdgeInsets margin;
  final Widget? navigation;
  final VoidCallback? onNext;

  /// Owned by the pane, so PageUp / PageDown can scroll the article.
  final ScrollController controller;

  /// Shows another article (by [FeedNews.key]) in this reader.
  final ValueChanged<String> onOpenArticle;

  @override
  ConsumerState<DesktopNewsReader> createState() => _DesktopNewsReaderState();
}

final _readingSize = StateProvider<int>((_) => 0);

class _DesktopNewsReaderState extends ConsumerState<DesktopNewsReader> {
  bool _adjusting = false;

  void _expandCover() {
    final article = widget.news;
    unawaited(
      showDesktopDialog<void>(
        context,
        builder:
            (context) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: LayoutBuilder(
                  builder:
                      (context, bounds) => Stack(
                        children: [
                          InteractiveViewer(
                            child: NewsCoverImage(
                              url: article.imageUrl,
                              width: bounds.maxWidth,
                              height: bounds.maxHeight,
                              fit: BoxFit.contain,
                              alignment: Alignment.center,
                            ),
                          ),
                          Positioned(
                            right: 8,
                            top: 8,
                            child: ColoredBox(
                              color: context.chessColors.panel,
                              child: NewsIconButton(
                                'Close photo',
                                Icons.close_rounded,
                                () => Navigator.of(context).pop(),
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
  }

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
    final size = ref.watch(_readingSize);
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = math.max(
          0.0,
          constraints.maxWidth - margin.horizontal,
        );
        final column = math.min(kNewsReadingWidth, available);
        // The text keeps its measure and starts where the page does.
        final start = margin.left;
        final story =
            news.publisher == NewsPublisher.chessever &&
            isNewsStory(document.blocks);
        final end = math.max(
          0.0,
          constraints.maxWidth -
              start -
              (story ? math.min(kNewsStoryWidth, available) : column),
        );
        final tabs =
            newsDayLabel(news.title) == null
                ? null
                : NewsDayTabs(news: news, onOpen: widget.onOpenArticle);
        final items =
            story
                ? const <Widget Function()>[]
                : [
                  if (tabs != null)
                    () => Padding(
                      padding: const EdgeInsets.only(bottom: 20),
                      child: tabs,
                    ),
                  ..._items(news, document, column),
                ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                start,
                column < 420 ? 10 : 18,
                end,
                10,
              ),
              child: Row(
                children: [
                  if (widget.navigation case final navigation?) navigation,
                  const Spacer(),
                  NewsIconButton(
                    'Text size',
                    Icons.text_fields_rounded,
                    () => setState(() => _adjusting = !_adjusting),
                    active: _adjusting,
                  ),
                  const SizedBox(width: 8),
                  if (column < 380)
                    NewsIconButton(
                      'Copy link',
                      Icons.link_rounded,
                      () => unawaited(copyNewsLink(context, news)),
                    )
                  else
                    _ActionPill(
                      label: 'Copy link',
                      icon: Icons.link_rounded,
                      onPress: () => unawaited(copyNewsLink(context, news)),
                    ),
                ],
              ),
            ),
            if (_adjusting)
              Padding(
                padding: EdgeInsets.only(right: end, bottom: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    NewsIconButton(
                      'Smaller text',
                      Icons.remove_rounded,
                      size <= -2
                          ? null
                          : () => ref.read(_readingSize.notifier).state--,
                    ),
                    _ActionPill(
                      label: '${100 + size * 10}%',
                      icon: Icons.restart_alt_rounded,
                      onPress: () => ref.read(_readingSize.notifier).state = 0,
                    ),
                    NewsIconButton(
                      'Larger text',
                      Icons.add_rounded,
                      size >= 5
                          ? null
                          : () => ref.read(_readingSize.notifier).state++,
                    ),
                  ],
                ),
              ),
            Expanded(
              child:
                  story
                      ? NewsStoryView(
                        key: ValueKey('news_reader_${news.key}'),
                        blocks: document.blocks,
                        controller: widget.controller,
                        margin: margin,
                        onLink: _openLink,
                        block: _block,
                        scaled: (child) => _scaled(context, size, child),
                        tabs: tabs,
                        head: (column) => _storyHead(news, document, column),
                        foot: [
                          for (final item in _foot(news, document)) item(),
                        ],
                      )
                      : SelectionArea(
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
                                // Leave the last control above the shell's
                                // 56px chat launcher, its 24px bottom inset
                                // and a 16px gap.
                                96,
                              ),
                              sliver: SliverList.builder(
                                itemCount: items.length,
                                itemBuilder:
                                    (context, index) =>
                                        _scaled(context, size, items[index]()),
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

  Widget _scaled(BuildContext context, int size, Widget child) {
    if (size == 0) return child;
    final media = MediaQuery.of(context);
    final sizePx = kNewsBodyStyle.fontSize!;
    final scale = media.textScaler.scale(sizePx) / sizePx;
    return MediaQuery(
      data: media.copyWith(
        textScaler: TextScaler.linear(scale * (1 + size / 10)),
      ),
      child: child,
    );
  }

  /// A story opens on its headline and lead: the event and the round stand
  /// in the line above, and the board takes the place of the photo.
  Widget _storyHead(FeedNews news, NewsReaderDocument document, double column) {
    final title = newsStoryTitle(news.title);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title.event case final event?)
          Wrap(
            spacing: 14,
            runSpacing: 2,
            children: [
              Text(
                event,
                style: TextStyle(
                  color: context.chessColors.accent,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                formatNewsDate(news.publishedAt),
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 14,
                ),
              ),
            ],
          )
        else
          _PublisherLine(news: news),
        const SizedBox(height: 12),
        Semantics(
          header: true,
          child: Text(
            title.headline,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: (column * 0.075).clamp(28.0, 40.0),
              height: 1.1,
              fontWeight: FontWeight.w700,
              letterSpacing: -1,
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (document.showLead)
          NewsMarkdown.lead(
            markdown: newsLinkedNames(news.summary, document.blocks),
            onLink: _openLink,
          ),
        const SizedBox(height: 20),
      ],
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
            borderRadius: BorderRadius.circular(12),
            child: Stack(
              children: [
                NewsCoverImage(
                  url: news.imageUrl,
                  width: column,
                  height: math.min(column / aspect, 320),
                  sourceAspectRatio: aspect,
                ),
                Positioned(
                  bottom: 12,
                  right: 12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.chessColors.panel,
                      border: Border.all(color: context.chessColors.divider),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: NewsIconButton(
                      'Expand photo',
                      Icons.open_in_full_rounded,
                      _expandCover,
                    ),
                  ),
                ),
              ],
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
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: (column * 0.049).clamp(27.0, 32.0),
              height: 1.16,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.9,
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
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(text: '  ·  ${author.role}'),
              ],
            ),
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 13.5,
            ),
          ),
        ),
      if (document.showLead)
        () => gap(
          28,
          Text(
            news.summary,
            style: kNewsBodyStyle.copyWith(
              color: context.chessColors.secondary,
              height: 1.55,
            ),
          ),
        ),
      for (final block in document.blocks) () => gap(22, _block(block, column)),
      ..._foot(news, document),
    ];
  }

  /// What closes every article: its events, sources and neighbours.
  List<Widget Function()> _foot(FeedNews news, NewsReaderDocument document) {
    return [
      if (news.publisher == NewsPublisher.chessever)
        () => ArticleEventLinks(
          key: ValueKey('article_events_${news.key}'),
          articleKey: news.key,
          onOpen: _openLink,
        ),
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
          padding: EdgeInsets.only(top: document.photoCredit == null ? 16 : 8),
          child: _FooterLink(
            label: _newsOriginalLabel(news),
            onPress: () => unawaited(_openNewsOriginal(context, news)),
          ),
        ),
      if (news.publisher == NewsPublisher.chessever)
        () => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _FooterLink(
            label: 'Follow ChessEver News on Telegram',
            onPress: () => _openLink(Uri.parse('https://t.me/chesseverapp')),
          ),
        ),
      if (!news.publisher.isPartner)
        () => NewsRelatedArticles(
          key: ValueKey('news_related_${news.key}'),
          articleId: news.id,
          publisher: news.publisher,
          onOpen: widget.onOpenArticle,
        ),
      if (widget.onNext case final next?)
        () => Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Align(
            alignment: Alignment.centerRight,
            child: _ActionPill(
              label: 'Next story',
              icon: Icons.arrow_forward_rounded,
              onPress: next,
            ),
          ),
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
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: 20,
        height: 2,
        child: ColoredBox(color: context.chessColors.accent),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: news.publisher.name,
                style: TextStyle(
                  color: context.chessColors.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
              TextSpan(text: '   ·   ${formatNewsDate(news.publishedAt)}'),
            ],
          ),
          style: TextStyle(
            color: context.chessColors.secondary,
            fontSize: 13.5,
          ),
        ),
      ),
    ],
  );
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
          icon: Icons.photo_camera_outlined,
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
    this.icon = Icons.link_rounded,
  });

  final bool? expanded;
  final IconData icon;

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
            color:
                hovered ? context.chessColors.hover : context.chessColors.panel,
            border: Border.all(color: context.chessColors.divider),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(icon, size: 18, color: context.chessColors.secondary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color:
                        hovered
                            ? context.chessColors.foreground
                            : context.chessColors.secondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (expanded case final bool open)
                Icon(
                  open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                  size: 20,
                  color:
                      hovered
                          ? context.chessColors.foreground
                          : context.chessColors.secondary,
                )
              else
                NewsOutArrow(
                  color:
                      hovered
                          ? context.chessColors.foreground
                          : context.chessColors.secondary,
                ),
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
  bool _expanded = false;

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
      padding: EdgeInsets.only(top: widget.inline ? 0 : 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.inline)
            _FooterLink(
              label: 'Related articles',
              icon: Icons.newspaper_rounded,
              expanded: _expanded,
              onPress: () => setState(() => _expanded = !_expanded),
            ),
          if (widget.inline || _expanded) ...[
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
                        color:
                            hovered
                                ? context.chessColors.hover
                                : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.chessColors.foreground,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            time.format(item.publishedAt.toLocal()),
                            style: TextStyle(
                              color: context.chessColors.secondary,
                              fontSize: 12,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
              ),
            if (_loading)
              Padding(
                padding: EdgeInsets.all(16),
                child: Center(
                  child: SizedBox.square(
                    dimension: 18,
                    child: DesktopSpinner(
                      strokeWidth: 2,
                      color: context.chessColors.accent,
                    ),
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
    this.navigation,
    this.onNext,
    this.margin = kNewsReaderMargin,
  });

  final String articleKey;
  final ScrollController controller;
  final ValueChanged<String> onOpenArticle;

  /// See [DesktopNewsReader.margin].
  final EdgeInsets margin;
  final Widget? navigation;
  final VoidCallback? onNext;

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
        navigation: navigation,
        onNext: onNext,
        margin: margin,
      );
    }
    // Keep Back and list controls reachable even for a broken deep link.
    Widget status(Widget child) {
      final controls = navigation;
      if (controls == null) return child;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(margin.left, 12, margin.right, 8),
            child: controls,
          ),
          Expanded(child: child),
        ],
      );
    }

    final article = ref.watch(desktopNewsArticleProvider(articleKey));
    return article.when(
      loading:
          () => status(
            Center(
              child: SizedBox.square(
                dimension: 20,
                child: DesktopSpinner(
                  strokeWidth: 2,
                  color: context.chessColors.accent,
                ),
              ),
            ),
          ),
      error:
          (_, _) => status(
            NewsPaneMessage(
              title: "Couldn't load this article",
              body: 'Check your connection and try again.',
              actionLabel: 'Retry',
              onAction:
                  () => ref.invalidate(desktopNewsArticleProvider(articleKey)),
            ),
          ),
      data:
          (news) =>
              news == null
                  ? status(
                    const NewsPaneMessage(
                      title: 'Article unavailable',
                      body: 'It may have been unpublished or moved.',
                    ),
                  )
                  : DesktopNewsReader(
                    news: news,
                    controller: controller,
                    onOpenArticle: onOpenArticle,
                    navigation: navigation,
                    onNext: onNext,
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
              style: TextStyle(
                color: context.chessColors.foreground,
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
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 13,
                ),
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
