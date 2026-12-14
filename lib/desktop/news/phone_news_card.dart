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
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  color: kBackgroundColor,
                  borderRadius: _cardRadius,
                  border: Border.fromBorderSide(
                    BorderSide(color: kDividerColor),
                  ),
                ),
              ),
            ),
        Padding(
          padding: EdgeInsets.only(bottom: grouped ? 8 : 0),
          child: Container(
            decoration: BoxDecoration(
              color: kBlack2Color,
              borderRadius: _cardRadius,
              border: Border.all(
                color: selected ? kPrimaryColor : kDividerColor,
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
                        color: hovered ? kBlack3Color : kBlack2Color,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AspectRatio(
                              aspectRatio: 16 / 9,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (news.imageUrl == null)
                                    const ColoredBox(color: kBlack3Color)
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
                                          color: kBackgroundColor,
                                          borderRadius: BorderRadius.circular(
                                            24,
                                          ),
                                          border: Border.all(
                                            color: kDividerColor,
                                          ),
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 6,
                                          ),
                                          child: Text(
                                            '${news.groupArticleCount} articles · Latest',
                                            style: const TextStyle(
                                              color: kWhiteColor,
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
                                    style: const TextStyle(
                                      color: kPrimaryColor,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 2,
                                    ),
                                  ),
                                  Text(
                                    news.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: kWhiteColor,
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
                                      style: const TextStyle(
                                        color: kWhiteColor70,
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
      data: FThemes.zinc.dark,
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
                                color: hovered ? kBlack3Color : kBlack2Color,
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Text(
                                    news.title,
                                    style: const TextStyle(
                                      color: kWhiteColor,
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
