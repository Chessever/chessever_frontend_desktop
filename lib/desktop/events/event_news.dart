import 'dart:async';

import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/news/news_cover.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/news/news_providers.dart' show formatNewsDate;
import 'package:chessever/desktop/news/news_rich_blocks.dart'
    show NewsLinkSurface;
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_rankings_button.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

typedef _Story = ({NewsLink link, String title, DateTime? date, String? image});

_Story? _parseStory(Map<String, dynamic> entry) {
  final title = entry['title'];
  final href = entry['href'];
  if (title is! String || title.trim().isEmpty || href is! String) return null;
  final uri = Uri.tryParse(href);
  if (uri == null) return null;
  final site = Uri.https('chessever.com');
  final link = NewsLink.parse(site.resolveUri(uri));
  if (link == null || link.id == null || link.publisher.isAuxiliary) {
    return null;
  }
  final raw = entry['imageUrl'];
  final parsed =
      raw is String && raw.trim().isNotEmpty ? Uri.tryParse(raw) : null;
  final cover = parsed == null ? null : site.resolveUri(parsed);
  return (
    link: link,
    title: title.trim(),
    date: DateTime.tryParse(entry['publishedAt']?.toString() ?? ''),
    image:
        cover != null &&
                cover.scheme == 'https' &&
                cover.host.isNotEmpty &&
                cover.userInfo.isEmpty
            ? cover.toString()
            : null,
  );
}

/// The same news routes serve the full article reader and the event list.
/// Legacy entries contain only a title and link, so derive credit from the link.
class EventNewsView extends StatelessWidget {
  const EventNewsView({
    super.key,
    required this.entries,
    required this.partnerUnavailable,
    required this.onRetry,
  });

  final List<Map<String, dynamic>> entries;
  final bool partnerUnavailable;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final stories = entries.map(_parseStory).nonNulls.toList(growable: false);
    final phone = isCompactWebLayout(context);
    final side = phone ? 14.0 : PageGrid.gutter;
    return Align(
      alignment: AlignmentDirectional.topStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: CollapsingHeaderScrollView.builder(
          primary: false,
          padding: EdgeInsets.fromLTRB(side, 14, side, phone ? 100 : 32),
          itemCount:
              stories.length + (stories.isEmpty || partnerUnavailable ? 1 : 0),
          itemBuilder: (context, index) {
            if (index == stories.length) {
              return Column(
                children: [
                  const SizedBox(height: 18),
                  Text(
                    partnerUnavailable
                        ? 'Partner coverage is temporarily unavailable.'
                        : 'No news has been published for this event.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 14,
                    ),
                  ),
                  if (partnerUnavailable) ...[
                    const SizedBox(height: 12),
                    DesktopRankingsButton(
                      outlined: true,
                      onPress: onRetry,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        child: Text(
                          'Retry',
                          style: TextStyle(
                            color: context.chessColors.accent,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              );
            }
            final story = stories[index];
            final publisher = story.link.publisher;
            final date = story.date;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: NewsLinkSurface(
                label: '${story.title}. ${publisher.name}',
                onPress:
                    () => unawaited(
                      openDesktopAttachment(
                        Uri.https('chessever.com').resolve(story.link.path),
                        ProviderScope.containerOf(context, listen: false),
                      ),
                    ),
                builder:
                    (hovered) => Container(
                      decoration: BoxDecoration(
                        color:
                            hovered
                                ? context.chessColors.hover
                                : context.chessColors.panel,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: context.chessColors.divider),
                      ),
                      padding: const EdgeInsets.all(13),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 3,
                                  children: [
                                    Text(
                                      publisher.name,
                                      style: TextStyle(
                                        color: context.chessColors.accent,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (date != null)
                                      Text(
                                        formatNewsDate(date),
                                        style: TextStyle(
                                          color: context.chessColors.secondary,
                                          fontSize: 12,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  story.title,
                                  style: TextStyle(
                                    color: context.chessColors.foreground,
                                    fontSize: phone ? 15 : 17,
                                    height: 1.35,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (story.image case final image?) ...[
                            const SizedBox(width: 12),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(7),
                              child: NewsCoverImage(
                                url: image,
                                width: phone ? 86 : 142,
                                height: phone ? 65 : 84,
                                sourceAspectRatio:
                                    publisher.coverAspectRatio ?? 16 / 9,
                                alignment: Alignment.center,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
              ),
            );
          },
        ),
      ),
    );
  }
}
