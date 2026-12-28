import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/news/news_content.dart';
import 'package:chessever/desktop/news/news_coverage.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/news/news_repository.dart';

/// The article the News pane shows: a [FeedNews.key] (`828` for ChessEver's
/// article 828, `rookreview:170140` for a partner's, `auxnews:623` for
/// Auxiliary News' article 623), or null for none.
///
/// The selection is shared by the reader and the browser address bar.
final desktopNewsSelectedArticleIdProvider = StateProvider<String?>(
  (_) => null,
);

/// Keeps a published slug from the incoming link while the article loads.
final desktopNewsArrivalLinkProvider = StateProvider<NewsLink?>((_) => null);

final desktopNewsSelectedArticleProvider = Provider.autoDispose<FeedNews?>((
  ref,
) {
  final key = ref.watch(desktopNewsSelectedArticleIdProvider);
  if (key == null || DesktopNewsFeed.shownOfKey(key) == null) return null;
  return ref.watch(
        desktopNewsCatalogProvider.select((state) => state.byKey(key)),
      ) ??
      ref.watch(desktopNewsArticleProvider(key)).valueOrNull;
});

final desktopNewsBrowserPathProvider = Provider<String>((ref) {
  final key = ref.watch(desktopNewsSelectedArticleIdProvider);
  if (key == null || DesktopNewsFeed.shownOfKey(key) == null) return '/news';
  final loaded = ref.watch(desktopNewsSelectedArticleProvider);
  if (loaded != null) return newsPath(loaded);
  final arrival = ref.watch(desktopNewsArrivalLinkProvider);
  return (arrival?.key == key ? arrival : newsLinkOfKey(key))?.path ?? '/news';
});

/// The lists of the News pane: ChessEver News (with partners), the website's
/// `/news`, and Auxiliary News, its `/auxnews`.
///
/// Only [shown] feeds have a place in the app's News pane. Auxiliary News is
/// still understood — its rows, addresses and reader work — so an article read
/// through the data layer is credited correctly, but the desktop app and the
/// webapp do not offer it and its links land on the main News list.
enum DesktopNewsFeed {
  main(label: 'News'),
  auxiliary(label: 'Auxiliary');

  const DesktopNewsFeed({required this.label});

  /// The feed's label, where a feed is named on screen.
  final String label;

  /// The feeds the News pane offers, in the order it offers them.
  static const List<DesktopNewsFeed> shown = [main];

  /// The feed whose list holds the article behind [key].
  static DesktopNewsFeed ofKey(String key) {
    final split = key.indexOf(':');
    if (split < 0) return main;
    final publisher = NewsPublisher.ofKeyPrefix(key.substring(0, split));
    return publisher != null && publisher.isAuxiliary ? auxiliary : main;
  }

  /// The offered feed whose list holds the article behind [key]; null when
  /// that feed is not shown, as Auxiliary News is not.
  static DesktopNewsFeed? shownOfKey(String key) {
    final feed = ofKey(key);
    return shown.contains(feed) ? feed : null;
  }
}

/// The list the News pane shows. Top level so the shell can mirror it in the
/// web address (`/news`); Auxiliary News is not offered, so it stays
/// [DesktopNewsFeed.main].
final desktopNewsFeedProvider = StateProvider<DesktopNewsFeed>(
  (_) => DesktopNewsFeed.main,
);

/// A fresh catalogue cursor, per pane load and per refresh.
final desktopNewsCatalogFactoryProvider =
    Provider<NewsCatalogRepository Function()>(
      (_) => () => NewsCatalogRepository(),
    );

/// A fresh Auxiliary News cursor, per first open and per refresh.
final desktopAuxNewsCatalogFactoryProvider =
    Provider<NewsPageSource Function()>(
      (_) => () => AuxNewsCatalogRepository(),
    );

/// Loads one published article by its address.
final desktopNewsArticleLoaderProvider =
    Provider<Future<FeedNews?> Function(NewsLink)>(
      (_) => loadPublishedNewsArticle,
    );

final desktopNewsGroupRepositoryProvider = Provider<NewsGroupRepository>(
  (_) => NewsGroupRepository(),
);

/// Related articles of an Auxiliary News story (`source = auxnews`).
final desktopAuxNewsGroupRepositoryProvider = Provider<NewsGroupRepository>(
  (_) => NewsGroupRepository(publisher: NewsPublisher.auxiliary),
);

/// The related-articles reader for [publisher]'s stories.
Provider<NewsGroupRepository> newsGroupRepositoryProviderFor(
  NewsPublisher publisher,
) =>
    publisher.isAuxiliary
        ? desktopAuxNewsGroupRepositoryProvider
        : desktopNewsGroupRepositoryProvider;

/// The loaded pages of the News list and how the next one is going.
@immutable
class NewsCatalogState {
  NewsCatalogState({
    this.items = const [],
    this.parents = const {},
    this.hasMore = true,
    this.loading = false,
    this.failed = false,
    this.refreshing = false,
    this.started = false,
  }) : indexByKey = {for (var i = 0; i < items.length; i++) items[i].key: i} {
    for (final entry in parents.entries) {
      indexByKey[entry.key] = indexByKey[entry.value.key]!;
    }
  }

  // Presentation only. Paging, filtering and direct reads use the full catalog.
  final Map<String, FeedNews> parents;
  late final Map<String, FeedNews> matches = coverageParents(items);
  late final NewsCatalogState grouped =
      matches.isEmpty
          ? this
          : NewsCatalogState(
            items:
                items.where((item) => !matches.containsKey(item.key)).toList(),
            parents: matches,
            hasMore: hasMore,
            loading: loading,
            failed: failed,
            refreshing: refreshing,
            started: started,
          );

  final List<FeedNews> items;
  final bool hasMore;

  /// A page is being read.
  final bool loading;

  /// The last page read failed; the list so far stays.
  final bool failed;
  final bool refreshing;

  /// The first page has been asked for.
  final bool started;

  /// Position of each item by its [FeedNews.key].
  final Map<String, int> indexByKey;

  FeedNews? byKey(String? key) {
    final index = key == null ? null : indexByKey[key];
    return index == null ? null : items[index];
  }

  NewsCatalogState copyWith({
    List<FeedNews>? items,
    bool? hasMore,
    bool? loading,
    bool? failed,
    bool? refreshing,
    bool? started,
  }) => NewsCatalogState(
    items: items ?? this.items,
    hasMore: hasMore ?? this.hasMore,
    loading: loading ?? this.loading,
    failed: failed ?? this.failed,
    refreshing: refreshing ?? this.refreshing,
    started: started ?? this.started,
  );
}

/// The phone's News screen paging (`news_screen.dart`), lifted out of the
/// widget so the list survives tab switches and every pane shares it.
class DesktopNewsCatalogNotifier extends StateNotifier<NewsCatalogState> {
  DesktopNewsCatalogNotifier(this._create)
    : _repository = _create(),
      super(NewsCatalogState());

  final NewsPageSource Function() _create;
  NewsPageSource _repository;
  Future<void>? _pending;

  /// Reads the first page once.
  void ensureLoaded() {
    if (state.started) return;
    unawaited(loadNext());
  }

  /// Reads the next page; joins one already in flight.
  Future<void> loadNext() =>
      _pending ??= _fetchNext().whenComplete(() {
        _pending = null;
      });

  Future<void> _fetchNext() async {
    if (!state.hasMore || state.refreshing) return;
    state = state.copyWith(loading: true, failed: false, started: true);
    final repository = _repository;
    try {
      final page = await repository.loadNext();
      if (!mounted || !identical(repository, _repository)) return;
      state = state.copyWith(
        items: List.unmodifiable([...state.items, ...page.items]),
        hasMore: page.hasMore,
        loading: false,
      );
    } catch (error) {
      debugPrint('[DesktopNews] page failed: $error');
      if (mounted) state = state.copyWith(loading: false, failed: true);
    }
  }

  /// Replaces the list with a fresh first page. False when that failed; the
  /// list already shown stays usable then.
  Future<bool> refresh() async {
    if (state.refreshing) return false;
    state = state.copyWith(refreshing: true, started: true);
    // Finish any page in flight before replacing its cursor.
    await _pending;
    if (!mounted) return false;
    final fresh = _create();
    try {
      final page = await fresh.loadNext();
      if (!mounted) return false;
      _repository = fresh;
      state = NewsCatalogState(
        items: page.items,
        hasMore: page.hasMore,
        started: true,
      );
      return true;
    } catch (error) {
      debugPrint('[DesktopNews] refresh failed: $error');
      if (mounted) state = state.copyWith(refreshing: false);
      return false;
    }
  }
}

final desktopNewsCatalogProvider =
    StateNotifierProvider<DesktopNewsCatalogNotifier, NewsCatalogState>(
      (ref) => DesktopNewsCatalogNotifier(
        ref.watch(desktopNewsCatalogFactoryProvider),
      ),
    );

/// The Auxiliary News list, paged like [desktopNewsCatalogProvider] and
/// read only once the reader first opens that feed.
final desktopAuxNewsCatalogProvider =
    StateNotifierProvider<DesktopNewsCatalogNotifier, NewsCatalogState>(
      (ref) => DesktopNewsCatalogNotifier(
        ref.watch(desktopAuxNewsCatalogFactoryProvider),
      ),
    );

/// The list of [feed].
StateNotifierProvider<DesktopNewsCatalogNotifier, NewsCatalogState>
newsCatalogProviderFor(DesktopNewsFeed feed) => switch (feed) {
  DesktopNewsFeed.main => desktopNewsCatalogProvider,
  DesktopNewsFeed.auxiliary => desktopAuxNewsCatalogProvider,
};

/// The article behind a [FeedNews.key]: the loaded list's copy when it has
/// one, otherwise read from the server (a related article, a shared link).
/// Null when the address names no published article.
final desktopNewsArticleProvider = FutureProvider.autoDispose
    .family<FeedNews?, String>((ref, key) async {
      final listed = ref
          .read(newsCatalogProviderFor(DesktopNewsFeed.ofKey(key)))
          .byKey(key);
      if (listed != null) return listed;
      final link = newsLinkOfKey(key);
      if (link == null) return null;
      return ref.read(desktopNewsArticleLoaderProvider)(link);
    });

/// The address a [FeedNews.key] stands for; null for a malformed key.
NewsLink? newsLinkOfKey(String key) {
  final split = key.indexOf(':');
  final idText = split < 0 ? key : key.substring(split + 1);
  if (!RegExp(r'^[1-9][0-9]{0,15}$').hasMatch(idText)) return null;
  final id = int.tryParse(idText);
  if (id == null) return null;
  if (split < 0) return NewsLink(id: id);
  final publisher = NewsPublisher.ofKeyPrefix(key.substring(0, split));
  return publisher == null ? null : NewsLink(id: id, publisher: publisher);
}

// -----------------------------------------------------------------------------
// Reader document: everything the reader derives from an article, once
// -----------------------------------------------------------------------------

/// An article prepared for reading. Building it parses the whole body
/// (markers, results snapshots, markdown runs), so it is made once per
/// article instance and never in a build.
@immutable
class NewsReaderDocument {
  const NewsReaderDocument._({
    required this.blocks,
    required this.photoCredit,
    required this.author,
    required this.showLead,
    required this.webUri,
    required this.shareUrl,
    required this.sourceUri,
    required this.sourceLabel,
  });

  factory NewsReaderDocument._of(FeedNews news) {
    final sourceHref = newsSourceContextHref(news);
    final sourceUri = resolveNewsHref(sourceHref);
    // A source that is this very article would be a dead click.
    final showSource =
        sourceHref != null &&
        sourceUri != null &&
        !news.publisher.isPartner &&
        newsArticleAt(sourceUri, [news])?.key != news.key;
    final blocks = newsReaderBlocks(news.content);
    final credit =
        news.publisher.isAuxiliary
            ? null
            : takeNewsPhotoCredit(
              blocks,
              partnerCover: news.publisher.isPartner && news.imageUrl != null,
            );
    return NewsReaderDocument._(
      blocks: List.unmodifiable(blocks),
      photoCredit: credit,
      author: resolveNewsAuthor(news.content),
      // A summary the row did not set is the body's first words; skip it
      // then. A partner's summary is usually its first paragraph.
      showLead:
          news.summary.isNotEmpty &&
          (news.publisher.isPartner
              ? !newsSummaryRepeatsBody(news.summary, news.content)
              : !cleanNewsText(
                newsContentText(news.content),
              ).startsWith(news.summary)),
      webUri: news.webUrl == null ? null : Uri.tryParse(news.webUrl!),
      shareUrl: newsShareUrl(news),
      sourceUri: showSource ? sourceUri : null,
      sourceLabel: showSource ? newsSourceContextLabel(sourceHref) : null,
    );
  }

  final List<NewsBlock> blocks;
  final String? photoCredit;
  final NewsAuthor? author;

  /// Whether the summary adds something above the body.
  final bool showLead;

  /// The credited original: chessever.com for ChessEver's articles, the
  /// partner's own page for a partner's.
  final Uri? webUri;

  /// The chessever.com address that reopens this article, partners included.
  final String shareUrl;

  /// The event, standings or page the story is about, when it has one.
  final Uri? sourceUri;
  final String? sourceLabel;
}

final Expando<NewsReaderDocument> _documents = Expando('news_reader_document');

/// [news] prepared for the reader, parsed on first use and kept with the
/// article instance.
NewsReaderDocument newsReaderDocument(FeedNews news) =>
    _documents[news] ??= NewsReaderDocument._of(news);

// -----------------------------------------------------------------------------
// Dates
// -----------------------------------------------------------------------------

/// `September 23, 2026`, like the web's `formatNewsDate`.
String formatNewsDate(DateTime date) =>
    DateFormat('MMMM d, y').format(date.toLocal());

/// How long ago [date] was, for a list row: `Just now`, `14m ago`, `3h ago`,
/// `Yesterday`, `4 days ago`, then the day itself.
String formatNewsAge(DateTime date, DateTime now) {
  final local = date.toLocal();
  final age = now.difference(local);
  if (age.isNegative || age.inMinutes < 1) return 'Just now';
  if (age.inMinutes < 60) return '${age.inMinutes}m ago';
  if (age.inHours < 24) return '${age.inHours}h ago';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final days = today.difference(day).inDays;
  if (days <= 1) return 'Yesterday';
  if (days < 7) return '$days days ago';
  return local.year == now.year
      ? DateFormat('MMM d').format(local)
      : DateFormat('MMM d, y').format(local);
}
