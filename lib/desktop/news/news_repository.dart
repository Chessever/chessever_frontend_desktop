import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/news/news_content.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/news/news_models.dart';

// Ported from the phone's `lib/screens/feed/news/news_repository.dart` and
// `news_group_repository.dart`: the same tables, filters and ordering, so the
// desktop and web News list is the phone's News screen, story for story.
//
// The phone also keeps a SQLite copy of the Feed's first 20 stories. The
// News screen itself never reads it (it pages the catalogue fresh on every
// open), so the desktop has no persistent cache either: the loaded pages
// live in the pane's provider for as long as the app runs.

/// Reads [limit] rows starting at [offset], newest first.
typedef NewsPageRowsFetcher =
    Future<List<Map<String, dynamic>>> Function(int offset, int limit);

/// Every `news_daily_feed` column the list reads except the article bodies.
const String _newsStampColumns =
    'id,title,summary,source_url,image_url,status,published_at,created_at,'
    'group_broadcast_id,'
    'updated_at';

const String _groupedNewsStampColumns =
    '$_newsStampColumns,feed_published_at,group_article_count';

/// Every `partner_news` column the list reads except the bodies.
const String _partnerStampColumns =
    'id,source_id,url,title,summary,image_url,published_at,updated_at';

const Duration _requestTimeout = Duration(seconds: 12);

/// ChessEver's published stories, one row per daily group (the server's
/// `news_daily_feed` view), newest first.
Future<List<Map<String, dynamic>>> fetchPublishedNewsPage(
  int offset,
  int limit,
) async {
  final rows = await Supabase.instance.client
      .from('news_daily_feed')
      .select('$_groupedNewsStampColumns,content')
      .eq('status', 'published')
      .order('feed_published_at', ascending: false)
      .order('created_at', ascending: false)
      .order('id', ascending: false)
      .range(offset, offset + limit - 1)
      .timeout(_requestTimeout);
  return List<Map<String, dynamic>>.from(rows);
}

/// Auxiliary News' published stories, one row per daily group (the
/// server's `auxnews_daily_feed` view), newest first: the website's
/// `getAuxNewsFeedPage` (auxnews.ts), same filter and ordering.
Future<List<Map<String, dynamic>>> fetchPublishedAuxNewsPage(
  int offset,
  int limit,
) async {
  final rows = await Supabase.instance.client
      .from('auxnews_daily_feed')
      .select('$_groupedNewsStampColumns,content')
      .eq('status', 'published')
      .order('feed_published_at', ascending: false)
      .order('created_at', ascending: false)
      .order('id', ascending: false)
      .range(offset, offset + limit - 1)
      .timeout(_requestTimeout);
  return List<Map<String, dynamic>>.from(rows);
}

/// Published articles of the partners this build can credit
/// ([NewsPublisher.partnerSourceIds]); row-level security also hides a
/// disabled partner's.
Future<List<Map<String, dynamic>>> fetchPartnerNewsPage(
  int offset,
  int limit,
) async {
  final rows = await Supabase.instance.client
      .from('partner_news')
      .select('$_partnerStampColumns,content')
      .eq('status', 'published')
      .inFilter('source_id', NewsPublisher.partnerSourceIds)
      .order('published_at', ascending: false)
      .order('id', ascending: false)
      .range(offset, offset + limit - 1)
      .timeout(_requestTimeout);
  return List<Map<String, dynamic>>.from(rows);
}

/// One published article by its address, even outside the loaded pages
/// (related articles, a shared link). Never an unfiltered query: only
/// published rows, and a partner's only under its own source.
Future<FeedNews?> loadPublishedNewsArticle(NewsLink link) async {
  final id = link.id;
  if (id == null) return null;
  final partner = link.publisher.isPartner;
  final auxiliary = link.publisher.isAuxiliary;
  final query = Supabase.instance.client
      .from(
        partner
            ? 'partner_news'
            : auxiliary
            ? 'auxnews'
            : 'news',
      )
      .select(
        partner
            ? '$_partnerStampColumns,content'
            : '$_newsStampColumns,content',
      )
      .eq('id', id)
      .eq('status', 'published');
  final row = await (partner
          ? query.eq('source_id', link.publisher.sourceId!)
          : query)
      .maybeSingle()
      .timeout(_requestTimeout);
  if (row == null) return null;
  return partner
      ? normalizePartnerNewsRow(row)
      : normalizeNewsRow(row, auxiliary: auxiliary);
}

@immutable
class NewsCatalogPage {
  const NewsCatalogPage({required this.items, required this.hasMore});

  final List<FeedNews> items;
  final bool hasMore;
}

/// One browsing session of a News list: each call reads the next page.
abstract interface class NewsPageSource {
  Future<NewsCatalogPage> loadNext();
}

/// A browsing session over both publishers. Each source has its own cursor
/// and unread buffer: fetching equal offsets and simply merging each batch
/// would put old partner stories ahead of newer ChessEver stories on page 2.
/// Failed reads commit no cursors, so retrying cannot skip an article.
class NewsCatalogRepository implements NewsPageSource {
  NewsCatalogRepository({
    NewsPageRowsFetcher? fetchOwn,
    NewsPageRowsFetcher? fetchPartners,
    this.pageSize = 12,
  }) : assert(pageSize > 0),
       _fetchOwn = fetchOwn ?? fetchPublishedNewsPage,
       _fetchPartners = fetchPartners ?? fetchPartnerNewsPage;

  final int pageSize;
  final NewsPageRowsFetcher _fetchOwn;
  final NewsPageRowsFetcher _fetchPartners;
  List<FeedNews> _own = [];
  List<FeedNews> _partners = [];
  int _ownOffset = 0;
  int _partnerOffset = 0;
  bool _ownMore = true;
  bool _partnerMore = true;
  final Set<String> _seen = {};
  Future<NewsCatalogPage>? _inFlight;

  @override
  Future<NewsCatalogPage> loadNext() =>
      _inFlight ??= _loadNext().whenComplete(() => _inFlight = null);

  Future<NewsCatalogPage> _loadNext() async {
    final own = [..._own];
    final partners = [..._partners];
    var ownOffset = _ownOffset;
    var partnerOffset = _partnerOffset;
    var ownMore = _ownMore;
    var partnerMore = _partnerMore;
    final seen = {..._seen};
    final items = <FeedNews>[];

    while (items.length < pageSize) {
      // Refill both heads before choosing the next article. Bodies already
      // in the buffers are reused when a publisher dominates several pages.
      final batches = await Future.wait([
        if (own.isEmpty && ownMore)
          _fetchOwn(ownOffset, pageSize)
        else
          Future.value(<Map<String, dynamic>>[]),
        if (partners.isEmpty && partnerMore)
          _fetchPartners(partnerOffset, pageSize)
        else
          Future.value(<Map<String, dynamic>>[]),
      ]);
      if (own.isEmpty && ownMore) {
        final rows = batches[0];
        ownOffset += rows.length;
        ownMore = rows.length == pageSize;
        own.addAll([
          for (final row in rows)
            if (normalizeNewsRow(row) case final FeedNews item) item,
        ]);
      }
      if (partners.isEmpty && partnerMore) {
        final rows = batches[1];
        partnerOffset += rows.length;
        partnerMore = rows.length == pageSize;
        partners.addAll([
          for (final row in rows)
            if (normalizePartnerNewsRow(row) case final FeedNews item) item,
        ]);
      }
      // Invalid rows may leave an empty head while more rows still exist.
      if ((own.isEmpty && ownMore) || (partners.isEmpty && partnerMore)) {
        continue;
      }
      if (own.isEmpty && partners.isEmpty) break;
      final useOwn =
          partners.isEmpty ||
          (own.isNotEmpty &&
              !own.first.publishedAt.isBefore(partners.first.publishedAt));
      final next = (useOwn ? own : partners).removeAt(0);
      if (seen.add(next.key)) items.add(next);
    }

    _own = own;
    _partners = partners;
    _ownOffset = ownOffset;
    _partnerOffset = partnerOffset;
    _ownMore = ownMore;
    _partnerMore = partnerMore;
    _seen.addAll(seen);
    return NewsCatalogPage(
      items: List.unmodifiable(items),
      hasMore: own.isNotEmpty || partners.isNotEmpty || ownMore || partnerMore,
    );
  }
}

/// A browsing session over Auxiliary News (`auxnews_daily_feed`), one
/// publisher and one cursor. Like [NewsCatalogRepository], a failed read
/// commits nothing, so a retry cannot skip a story.
class AuxNewsCatalogRepository implements NewsPageSource {
  AuxNewsCatalogRepository({NewsPageRowsFetcher? fetch, this.pageSize = 12})
    : assert(pageSize > 0),
      _fetch = fetch ?? fetchPublishedAuxNewsPage;

  final int pageSize;
  final NewsPageRowsFetcher _fetch;
  int _offset = 0;
  bool _more = true;

  /// Stories read past the last page, shown first on the next.
  List<FeedNews> _buffer = const [];
  final Set<String> _seen = {};
  Future<NewsCatalogPage>? _inFlight;

  @override
  Future<NewsCatalogPage> loadNext() =>
      _inFlight ??= _loadNext().whenComplete(() => _inFlight = null);

  Future<NewsCatalogPage> _loadNext() async {
    var offset = _offset;
    var more = _more;
    final seen = {..._seen};
    final buffer = [..._buffer];
    // Rows the web would not publish are skipped; read on until the page is
    // full or the feed ends, so a bad row never ends the list early.
    while (buffer.length < pageSize && more) {
      final rows = await _fetch(offset, pageSize);
      offset += rows.length;
      more = rows.length == pageSize;
      for (final row in rows) {
        final item = normalizeNewsRow(row, auxiliary: true);
        if (item != null && seen.add(item.key)) buffer.add(item);
      }
    }
    final items = buffer.take(pageSize).toList(growable: false);
    _buffer = buffer.skip(pageSize).toList(growable: false);
    _offset = offset;
    _more = more;
    _seen.addAll(seen);
    return NewsCatalogPage(
      items: List.unmodifiable(items),
      hasMore: _buffer.isNotEmpty || more,
    );
  }
}

// -----------------------------------------------------------------------------
// Related articles (the phone's news_group_repository.dart)
// -----------------------------------------------------------------------------

@immutable
class NewsGroupArticle {
  const NewsGroupArticle({
    required this.id,
    required this.title,
    required this.publishedAt,
    this.groupBroadcastId,
    this.publisher = NewsPublisher.chessever,
  });

  final int id;
  final String title;
  final DateTime publishedAt;
  final String? groupBroadcastId;

  /// ChessEver News or Auxiliary News: groups never mix the two.
  final NewsPublisher publisher;

  /// The [FeedNews.key] of this article.
  String get key => newsArticleKey(publisher, id);

  /// Builds one row of `news_group_articles`; null for a malformed row.
  static NewsGroupArticle? fromRow(
    Map<String, dynamic> row, {
    NewsPublisher publisher = NewsPublisher.chessever,
  }) {
    final id = row['id'];
    final published = row['feed_published_at'];
    final publishedAt =
        published is String ? DateTime.tryParse(published) : null;
    if (id is! int || publishedAt == null) return null;
    final title = (row['title'] as String?)?.trim() ?? '';
    return NewsGroupArticle(
      id: id,
      title: title.isEmpty ? 'Chess news' : title,
      publishedAt: publishedAt,
      groupBroadcastId: row['group_broadcast_id'] as String?,
      publisher: publisher,
    );
  }
}

@immutable
class NewsGroupPage {
  const NewsGroupPage(this.items, {required this.hasMore});

  final List<NewsGroupArticle> items;
  final bool hasMore;
}

/// Reads one anchor row's group key; null when the article has no group.
typedef NewsGroupAnchorFetcher =
    Future<Map<String, dynamic>?> Function(int articleId);

/// Reads the siblings of a group (anchor excluded), newest first.
typedef NewsGroupRowsFetcher =
    Future<List<Map<String, dynamic>>> Function(
      Map<String, dynamic> anchor,
      int articleId,
      int offset,
      int limit,
    );

/// The other stories of an article's daily group: the web's published UTC-day
/// scope (parent group, tour, round, game). The server's group key is
/// authoritative; nothing is inferred here. Bodies are fetched only when the
/// reader opens a sibling.
///
/// [publisher] picks the view's `source`: `news` for ChessEver News,
/// `auxnews` for Auxiliary News (the website's `news-group.ts`).
class NewsGroupRepository {
  NewsGroupRepository({
    NewsGroupAnchorFetcher? fetchAnchor,
    NewsGroupRowsFetcher? fetchRows,
    this.publisher = NewsPublisher.chessever,
  }) : assert(!publisher.isPartner),
       _fetchAnchor =
           fetchAnchor ??
           ((id) => _fetchGroupAnchor(_groupSource(publisher), id)),
       _fetchRows =
           fetchRows ??
           ((anchor, id, offset, limit) => _fetchGroupRows(
             _groupSource(publisher),
             anchor,
             id,
             offset,
             limit,
           ));

  static const int pageSize = 20;

  final NewsPublisher publisher;
  final NewsGroupAnchorFetcher _fetchAnchor;
  final NewsGroupRowsFetcher _fetchRows;

  Future<NewsGroupPage> load(int articleId, {int offset = 0}) async {
    final anchor = await _fetchAnchor(articleId);
    if (anchor == null || anchor['group_day'] == null) {
      return const NewsGroupPage([], hasMore: false);
    }
    // One row past the page tells whether another page exists.
    final rows = await _fetchRows(anchor, articleId, offset, pageSize + 1);
    return NewsGroupPage([
      for (final row in rows.take(pageSize))
        if (NewsGroupArticle.fromRow(row, publisher: publisher)
            case final NewsGroupArticle item)
          item,
    ], hasMore: rows.length > pageSize);
  }
}

/// `news_group_articles.source` for [publisher].
String _groupSource(NewsPublisher publisher) => publisher.section ?? 'news';

Future<Map<String, dynamic>?> _fetchGroupAnchor(String source, int articleId) =>
    Supabase.instance.client
        .from('news_group_articles')
        .select('group_day,group_key,group_broadcast_id')
        .eq('source', source)
        .eq('id', articleId)
        .maybeSingle()
        .timeout(_requestTimeout);

Future<List<Map<String, dynamic>>> _fetchGroupRows(
  String source,
  Map<String, dynamic> anchor,
  int articleId,
  int offset,
  int limit,
) async {
  final rows = await Supabase.instance.client
      .from('news_group_articles')
      .select('id,title,feed_published_at,group_broadcast_id')
      .eq('source', source)
      .eq('group_day', anchor['group_day'])
      .eq('group_key', anchor['group_key'])
      .neq('id', articleId)
      .order('feed_published_at', ascending: false)
      .order('created_at', ascending: false)
      .order('id', ascending: false)
      .range(offset, offset + limit - 1)
      .timeout(_requestTimeout);
  return List<Map<String, dynamic>>.from(rows);
}
