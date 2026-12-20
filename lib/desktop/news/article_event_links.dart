import 'dart:convert';

import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/news/news_rich_blocks.dart';
import 'package:chessever/desktop/services/public_website_api.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart' show FIcons;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

typedef ArticleEventLink = ({String title, Uri uri});

final _eventPath = RegExp(r'^/events/[a-zA-Z0-9_~-]{1,200}$');

/// The article API supplies canonical event roots, never arbitrary URLs,
/// alternate tabs or the separate Chess.com directory.
bool isArticleEventPath(String path) =>
    path != '/events/chesscom' && _eventPath.hasMatch(path);

final articleEventClientProvider = Provider.autoDispose<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// A story's publisher is part of its identity. A partner can have the same
/// numeric ID as an unrelated ChessEver story.
final articleEventLinksProvider = FutureProvider.autoDispose
    .family<List<ArticleEventLink>, String>((ref, key) async {
      final link = newsLinkOfKey(key);
      if (link == null ||
          link.publisher != NewsPublisher.chessever ||
          link.id == null) {
        return const [];
      }
      final response = await ref
          .watch(articleEventClientProvider)
          .get(publicWebsiteApi('/api/news/${link.id}/events'))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 404) return const [];
      if (response.statusCode != 200) {
        throw StateError('Event links unavailable');
      }
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      if (json case {'events': final List events}) {
        final seen = <String>{};
        return [
          for (final row in events)
            if (row
                case {'title': final String title, 'href': final String path}
                when title.trim().isNotEmpty &&
                    isArticleEventPath(path) &&
                    seen.add(path))
              (title: title.trim(), uri: Uri.https('chessever.com', path)),
        ];
      }
      throw const FormatException('Missing event links');
    });

/// A distinct sliver so a slow response cannot delay reading the article.
/// Keep its subscription while scrolling away and back to the headline.
class ArticleEventLinks extends ConsumerStatefulWidget {
  const ArticleEventLinks({
    super.key,
    required this.articleKey,
    required this.onOpen,
  });

  final String articleKey;
  final NewsLinkHandler onOpen;

  @override
  ConsumerState<ArticleEventLinks> createState() => _ArticleEventLinksState();
}

class _ArticleEventLinksState extends ConsumerState<ArticleEventLinks>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final links = articleEventLinksProvider(widget.articleKey);
    return ref
        .watch(links)
        .when(
          loading: () => const SizedBox.shrink(),
          error:
              (_, _) => _button(
                'Retry tournament links',
                FIcons.refreshCw,
                () => ref.invalidate(links),
              ),
          data:
              (events) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final event in events)
                    _button(
                      event.title,
                      FIcons.trophy,
                      () => widget.onOpen(event.uri),
                    ),
                ],
              ),
        );
  }

  Widget _button(String label, IconData icon, VoidCallback onPress) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: NewsLinkSurface(
      label: label,
      onPress: onPress,
      builder:
          (hovered) => Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: context.chessColors.accent.withValues(
                alpha: hovered ? .16 : .08,
              ),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: context.chessColors.accent.withValues(alpha: .28),
              ),
            ),
            child: Row(
              children: [
                Icon(icon, color: context.chessColors.accent, size: 17),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.35,
                      color: context.chessColors.foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  FIcons.chevronRight,
                  color: context.chessColors.accent,
                  size: 16,
                ),
              ],
            ),
          ),
    ),
  );
}
