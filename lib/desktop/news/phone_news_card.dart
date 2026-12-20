import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/news/news_cover.dart';
import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/news/news_reader.dart';
import 'package:chessever/desktop/news/news_rich_blocks.dart';
import 'package:chessever/theme/app_theme.dart';

const _cardRadius = BorderRadius.all(Radius.circular(16));

/// The image-led story card used in the mobile website's News index.
class PhoneNewsCard extends StatelessWidget {
  const PhoneNewsCard({
    super.key,
    required this.news,
    required this.selected,
    required this.onOpen,
  });

  final FeedNews news;
  final bool selected;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final grouped = news.groupArticleCount > 1 && !news.publisher.isPartner;
    final date = formatNewsDate(news.publishedAt);
    return Stack(
      children: [
        if (grouped)
          for (
            var depth = news.groupArticleCount > 2 ? 2 : 1;
            depth >= 1;
            depth--
          )
            Positioned(
              left: depth * 4,
              right: depth * 4,
              top: depth * 4,
              bottom: (2 - depth) * 4,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: context.chessColors.background,
                  borderRadius: _cardRadius,
                  border: Border.fromBorderSide(
                    BorderSide(color: context.chessColors.divider),
                  ),
                ),
              ),
            ),
        Padding(
          padding: EdgeInsets.only(bottom: grouped ? 8 : 0),
          child: Container(
            decoration: BoxDecoration(
              color: context.chessColors.panel,
              borderRadius: _cardRadius,
              border: Border.all(
                color:
                    selected
                        ? context.chessColors.accent
                        : context.chessColors.divider,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NewsLinkSurface(
                  label: '${news.title}. $date. ${news.summary}',
                  onPress: () => onOpen(news.key),
                  builder:
                      (hovered) => ColoredBox(
                        color:
                            hovered
                                ? context.chessColors.hover
                                : context.chessColors.panel,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AspectRatio(
                              aspectRatio: 16 / 9,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (news.imageUrl == null)
                                    ColoredBox(color: context.chessColors.hover)
                                  else
                                    LayoutBuilder(
                                      builder:
                                          (_, size) => NewsCoverImage(
                                            url: news.imageUrl,
                                            width: size.maxWidth,
                                            height: size.maxHeight,
                                            alignment: Alignment.center,
                                            sourceAspectRatio:
                                                news
                                                    .publisher
                                                    .coverAspectRatio ??
                                                16 / 9,
                                          ),
                                    ),
                                  if (grouped)
                                    Positioned(
                                      bottom: 12,
                                      right: 12,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: context.chessColors.background,
                                          borderRadius: BorderRadius.circular(
                                            24,
                                          ),
                                          border: Border.all(
                                            color: context.chessColors.divider,
                                          ),
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 6,
                                          ),
                                          child: Text(
                                            '${news.groupArticleCount} articles · Latest',
                                            style: TextStyle(
                                              color:
                                                  context
                                                      .chessColors
                                                      .foreground,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 12,
                                children: [
                                  Text(
                                    date.toUpperCase(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: context.chessColors.accent,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 2,
                                    ),
                                  ),
                                  Text(
                                    news.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: context.chessColors.foreground,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w600,
                                      height: 1.35,
                                    ),
                                  ),
                                  if (news.summary.isNotEmpty)
                                    Text(
                                      news.summary,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: context.chessColors.secondary,
                                        fontSize: 14,
                                        height: 1.7,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                ),
                if (grouped) _GroupDisclosure(news: news, onOpen: onOpen),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _GroupDisclosure extends StatefulWidget {
  const _GroupDisclosure({required this.news, required this.onOpen});

  final FeedNews news;
  final ValueChanged<String> onOpen;

  @override
  State<_GroupDisclosure> createState() => _GroupDisclosureState();
}

class _GroupDisclosureState extends State<_GroupDisclosure> {
  late final _controller = FAccordionController()..addListener(_onToggle);
  bool _requested = false;

  void _onToggle() => setState(() {
    _requested |= _controller.expanded.isNotEmpty;
  });

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final news = widget.news;
    return FTheme(
      data: context.chessColors.forui,
      child: FAccordion(
        controller: _controller,
        children: [
          FAccordionItem(
            title: Text(
              _controller.expanded.isEmpty
                  ? 'Show all ${news.groupArticleCount} articles'
                  : 'Hide articles',
            ),
            child:
                _requested
                    ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        NewsLinkSurface(
                          label: news.title,
                          onPress: () => widget.onOpen(news.key),
                          builder:
                              (hovered) => ColoredBox(
                                color:
                                    hovered
                                        ? context.chessColors.hover
                                        : context.chessColors.panel,
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Text(
                                    news.title,
                                    style: TextStyle(
                                      color: context.chessColors.foreground,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ),
                        ),
                        NewsRelatedArticles(
                          articleId: news.id,
                          publisher: news.publisher,
                          onOpen: widget.onOpen,
                          inline: true,
                        ),
                      ],
                    )
                    : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}
