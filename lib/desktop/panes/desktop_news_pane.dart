import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart'
    show WebAccountSignInPane;
import 'package:chessever/desktop/news/news_content.dart';
import 'package:chessever/desktop/news/news_controls.dart';
import 'package:chessever/desktop/news/news_cover.dart';
import 'package:chessever/desktop/news/news_filter.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/news/news_reader.dart';
import 'package:chessever/desktop/news/news_repository.dart';
import 'package:chessever/desktop/news/news_rich_blocks.dart';
import 'package:chessever/desktop/news/phone_news_card.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/desktop_width_breakpoint.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/theme/app_theme.dart';

/// Below this width the list and the reader take turns.
const double kNewsSplitBreakpoint = 900;

/// Every story row is this tall, so the list lays out without measuring. A
/// day's group adds its earlier stories below ([_groupExtent]).
const double kNewsRowExtent = 96;

/// One earlier story of a group: up to two lines of headline.
const double _groupStoryExtent = 54;
const double _groupMoreExtent = 42;

/// The edges of the stack under a group, and the space to the next row.
const double _groupStackExtent = 22;

/// Earlier stories a group shows before "Show all".
const int _groupPreview = 5;

bool _isGrouped(FeedNews news) =>
    news.groupArticleCount > 1 && !news.publisher.isPartner;

/// How many earlier stories the group's row makes room for.
int _groupStories(FeedNews news, bool expanded) => math.min(
  news.groupArticleCount - 1,
  expanded ? NewsGroupRepository.pageSize : _groupPreview,
);

/// The height of a story's row, known from its count alone so that nothing
/// moves when the earlier stories arrive.
double _storyExtent(FeedNews news, bool expanded) =>
    !_isGrouped(news)
        ? kNewsRowExtent
        : kNewsRowExtent +
            _groupStories(news, expanded) * _groupStoryExtent +
            (news.groupArticleCount - 1 > _groupPreview
                ? _groupMoreExtent
                : 0) +
            _groupStackExtent;

/// A story row's width beside the reader, its hover fill included.
const double _listWidth = 424;

/// How far a row's hover and selection fill reach past its content, so the
/// covers and headlines start on the page's edge.
const double _rowBleed = 10;
const double _thumbWidth = 108;
const double _thumbHeight = 76;

/// Discovery › News: the phone's News screen on desktop and in the browser.
///
/// ChessEver's daily stories and partner reporting, newest first, in a lazy
/// list on the left and the selected story's reader on the right. Narrow
/// panes show the list, then the reader in its place with a way back.
///
/// Only ChessEver's own News is offered. Auxiliary News (the website's
/// `/auxnews`) is not shown here: its links open the News list instead.
///
/// Keys: ArrowUp / ArrowDown move through the stories, Enter or Space opens
/// one on a narrow pane, Escape goes back to the list there, and PageUp /
/// PageDown scroll the article.
class DesktopNewsPane extends ConsumerStatefulWidget {
  const DesktopNewsPane({super.key, required this.tabId, this.onNavigate});

  /// Public browser pages open the next article at its own address.
  final ValueChanged<String?>? onNavigate;

  final String tabId;

  @override
  ConsumerState<DesktopNewsPane> createState() => _DesktopNewsPaneState();
}

class _DesktopNewsPaneState extends ConsumerState<DesktopNewsPane> {
  /// One scroll position per feed, so switching back lands where it was.
  final Map<DesktopNewsFeed, ScrollController> _lists = {
    for (final feed in DesktopNewsFeed.values) feed: _FeedListController(),
  };
  final Map<DesktopNewsFeed, ScrollController> _phoneLists = {
    for (final feed in DesktopNewsFeed.values) feed: _FeedListController(),
  };
  final Map<String, GlobalKey> _phoneCardKeys = {};

  /// Groups of more than [_groupPreview] earlier stories shown in full.
  final Set<String> _expandedGroups = {};

  /// A new article starts at its top, never at the last one's offset.
  final ScrollController _reader = DesktopScrollController(
    keepScrollOffset: false,
  );
  final FocusNode _focus = FocusNode(debugLabel: 'desktop-news-pane');

  /// The highlighted story on a narrow pane, before Enter opens it.
  String? _cursor;
  bool _narrow = false;
  bool _phone = false;
  bool _favorites = false;
  bool _collapsed = false;
  NewsPublisher? _publisher;
  final _search = TextEditingController();
  String _query = '';
  bool get _filtered => _favorites || _publisher != null || _query.isNotEmpty;
  late NewsCatalogState _visible;

  void _filter(VoidCallback update) {
    setState(() {
      update();
      _cursor = null;
    });
    // At the list address the first match is shown implicitly. Never leave
    // an excluded story's slug in the address bar while showing a new one.
    if (!_narrow && widget.onNavigate == null && _filtered) {
      _openSelection(null);
    }
    if (_list.hasClients) _list.jumpTo(0);
    if (!_filtered) _fillViewport(_feed);
  }

  /// The list on screen, as the last build resolved it.
  DesktopNewsFeed _feed = DesktopNewsFeed.main;
  ValueListenable<TickerModeData>? _tickerMode;

  ScrollController get _list => (_phone ? _phoneLists : _lists)[_feed]!;

  StateNotifierProvider<DesktopNewsCatalogNotifier, NewsCatalogState>
  get _catalog => newsCatalogProviderFor(_feed);

  @override
  void initState() {
    super.initState();
    for (final controllers in [_lists, _phoneLists]) {
      for (final MapEntry(key: feed, value: controller)
          in controllers.entries) {
        controller.addListener(() {
          if (controller == _list) _nearEnd(feed);
        });
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncFeedToSelection(ref.read(desktopNewsSelectedArticleIdProvider));
      _claimFocus();
    });
  }

  /// The offered list a story belongs to wins. A story from a feed the pane
  /// does not show (Auxiliary News) leaves the list as it is.
  void _syncFeedToSelection(String? key) {
    if (key == null) return;
    final feed = DesktopNewsFeed.shownOfKey(key);
    if (feed == null) return;
    final current = ref.read(desktopNewsFeedProvider.notifier);
    if (current.state != feed) current.state = feed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A hidden tab loses focus; take it back when the tab is shown again.
    final notifier = TickerMode.getValuesNotifier(context);
    if (!identical(notifier, _tickerMode)) {
      _tickerMode?.removeListener(_onTickerMode);
      _tickerMode = notifier..addListener(_onTickerMode);
    }
  }

  void _onTickerMode() {
    if (_tickerMode?.value.enabled != true) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _claimFocus();
    });
  }

  /// Takes keyboard focus unless a text field, a dialog or another part of
  /// this pane already holds it.
  void _claimFocus() {
    if (!TickerMode.valuesOf(context).enabled) return;
    final primary = FocusManager.instance.primaryFocus;
    if (primary != null && primary != _focus && primary.canRequestFocus) {
      if (primary.ancestors.contains(_focus)) return;
      final primaryContext = primary.context;
      if (primaryContext != null) {
        if (primaryContext.widget is EditableText ||
            primaryContext.findAncestorWidgetOfExactType<EditableText>() !=
                null) {
          return;
        }
        final route = ModalRoute.of(primaryContext);
        final ours = ModalRoute.of(context);
        if (route != null && ours != null && route != ours) return;
      }
    }
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _tickerMode?.removeListener(_onTickerMode);
    for (final controller in [..._lists.values, ..._phoneLists.values]) {
      controller.dispose();
    }
    _search.dispose();
    _reader.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ paging

  void _nearEnd(DesktopNewsFeed feed) {
    if (feed != _feed || _filtered) return;
    if (!_list.hasClients || _list.position.extentAfter >= 600) return;
    _loadMoreIfIdle();
  }

  void _loadMoreIfIdle() {
    final state = ref.read(_catalog);
    if (state.hasMore && !state.loading && !state.failed && !state.refreshing) {
      unawaited(ref.read(_catalog.notifier).loadNext());
    }
  }

  /// A first page shorter than the pane never scrolls, so ask for the next
  /// one until the list fills it (the phone's near-the-end rule, unscrolled).
  void _fillViewport(DesktopNewsFeed feed) {
    if (feed != _feed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (feed != _feed || _filtered) return;
      if (!mounted || !_list.hasClients) return;
      final position = _list.position;
      if (position.hasContentDimensions && position.extentAfter < 600) {
        _loadMoreIfIdle();
      }
    });
  }

  Future<void> _refresh() async {
    final ok = await ref.read(_catalog.notifier).refresh();
    if (!ok && mounted) {
      showDesktopToast(context, "Couldn't refresh news.", error: true);
    }
  }

  // --------------------------------------------------------------- selection

  void _openSelection(String? key) {
    if (widget.onNavigate case final navigate?) {
      navigate(key);
      return;
    }
    ref.read(desktopNewsSelectedArticleIdProvider.notifier).state = key;
  }

  void _select(String key) {
    WebEvent.newsSelect.track(WebPlacement.news);
    if (_filtered && !_visible.indexByKey.containsKey(key)) {
      // Related stories and editorial links can point outside this filter.
      _filter(() {
        _favorites = false;
        _publisher = null;
        _query = '';
        _search.clear();
      });
    }
    _openSelection(key);
    setState(() => _cursor = key);
    if (!_focus.hasFocus) _focus.requestFocus();
  }

  void _back() {
    final selected = ref.read(desktopNewsSelectedArticleIdProvider);
    _openSelection(null);
    setState(() => _cursor = selected);
    final index = selected == null ? null : _visible.indexByKey[selected];
    if (index != null && !_phone) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(index));
    }
  }

  /// The story the list marks: the open one, else on a wide pane the newest
  /// (which the reader shows until another is picked).
  String? _current(NewsCatalogState state, String? selected) {
    if (_narrow) return _cursor ?? selected;
    if (_filtered &&
        widget.onNavigate == null &&
        !state.indexByKey.containsKey(selected)) {
      return state.items.firstOrNull?.key;
    }
    return selected ?? state.items.firstOrNull?.key;
  }

  void _move(int delta) {
    final state = _visible;
    if (state.items.isEmpty) return;
    final selected = ref.read(desktopNewsSelectedArticleIdProvider);
    final current = _current(state, selected);
    final from = current == null ? null : state.indexByKey[current];
    final index = (from == null
            ? (delta > 0 ? 0 : state.items.length - 1)
            : from + delta)
        .clamp(0, state.items.length - 1);
    final key = state.items[index].key;
    if (_narrow) {
      setState(() => _cursor = key);
    } else {
      _openSelection(key);
      setState(() => _cursor = key);
    }
    _reveal(index);
    if (index >= state.items.length - 3) _loadMoreIfIdle();
  }

  /// Scrolls the list just enough to show row [index].
  void _reveal(int index) {
    if (!_list.hasClients) return;
    if (_phone) {
      _revealPhoneCard(index);
      return;
    }
    final position = _list.position;
    final items = _visible.items;
    if (index >= items.length) return;
    double extent(int i) =>
        _storyExtent(items[i], _expandedGroups.contains(items[i].key));
    var top = _listTopPadding;
    for (var i = 0; i < index; i++) {
      top += extent(i);
    }
    final bottom = top + extent(index);
    double? target;
    if (top < position.pixels) {
      target = top - _listTopPadding;
    } else if (bottom > position.pixels + position.viewportDimension) {
      target = bottom - position.viewportDimension + 8;
    }
    if (target == null) return;
    unawaited(
      _list.animateTo(
        target.clamp(position.minScrollExtent, position.maxScrollExtent),
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _revealPhoneCard(int index, {bool retry = true}) {
    if (!mounted || !_phone || !_list.hasClients) return;
    final items = _visible.items;
    if (index >= items.length) return;
    final position = _list.position;
    final box =
        _phoneCardKeys[items[index].key]?.currentContext?.findRenderObject();
    if (box == null || !box.attached) {
      if (!retry) return;
      // Lazy cards only have geometry after they enter the viewport's cache.
      final mountedIndex = items.indexWhere(
        (item) => _phoneCardKeys[item.key]?.currentContext != null,
      );
      final target =
          index == 0
              ? position.minScrollExtent
              : position.pixels +
                  (mountedIndex > index ? -1 : 1) * position.viewportDimension;
      position.jumpTo(
        target.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _revealPhoneCard(index, retry: false),
      );
      return;
    }
    final viewport = RenderAbstractViewport.of(box);
    final top = viewport.getOffsetToReveal(box, 0).offset;
    final bottom = viewport.getOffsetToReveal(box, 1).offset;
    final target = top < position.pixels || bottom > top ? top : bottom;
    if (top >= position.pixels && bottom <= position.pixels) return;
    unawaited(
      position.animateTo(
        target.clamp(position.minScrollExtent, position.maxScrollExtent),
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _pageReader(double direction) {
    if (!_reader.hasClients) return;
    final position = _reader.position;
    unawaited(
      _reader.animateTo(
        (position.pixels + direction * position.viewportDimension * 0.9).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    // Leave every chord (global search, tab switching) to the shell.
    if (keyboard.isMetaPressed ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final primary = FocusManager.instance.primaryFocus?.context;
    if (primary != null &&
        (primary.widget is EditableText ||
            primary.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return KeyEventResult.ignored;
    }
    final selected = ref.read(desktopNewsSelectedArticleIdProvider);
    final reading = _narrow && selected != null;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.pageDown ||
        key == LogicalKeyboardKey.pageUp) {
      if (_narrow && !reading) return KeyEventResult.ignored;
      _pageReader(key == LogicalKeyboardKey.pageDown ? 1 : -1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (!reading) return KeyEventResult.ignored;
      _back();
      return KeyEventResult.handled;
    }
    if (reading) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowDown) {
      _move(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _move(-1);
      return KeyEventResult.handled;
    }
    if (_narrow &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter ||
            key == LogicalKeyboardKey.space)) {
      final cursor = _cursor;
      if (cursor == null) return KeyEventResult.ignored;
      _select(cursor);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    for (final feed in DesktopNewsFeed.values) {
      ref.listen<NewsCatalogState>(newsCatalogProviderFor(feed), (
        previous,
        next,
      ) {
        if (previous?.items.length != next.items.length) _fillViewport(feed);
      });
    }
    ref.listen<String?>(desktopNewsSelectedArticleIdProvider, (_, next) {
      _syncFeedToSelection(next);
      if (next != null && _filtered && !_visible.indexByKey.containsKey(next)) {
        // An external deep link or browser history entry wins over the filter.
        _favorites = false;
        _publisher = null;
        _query = '';
        _search.clear();
        _cursor = null;
      }
    });
    ref.listen<DesktopNewsFeed>(desktopNewsFeedProvider, (previous, next) {
      if (previous != next && mounted) setState(() => _cursor = null);
    });
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: ColoredBox(
        color: context.chessColors.background,
        child: DesktopWidthBreakpoint(
          breakpoint: kNewsSplitBreakpoint,
          child: Builder(builder: _layout),
        ),
      ),
    );
  }

  Widget _layout(BuildContext context) {
    _phone = isCompactWebLayout(context);
    _narrow = _phone || DesktopWidthBreakpoint.isBelow(context);
    final selected = ref.watch(desktopNewsSelectedArticleIdProvider);
    // Only an offered list has a story here. An Auxiliary key left in a
    // restored tab reads as no story, never as an Auxiliary article, and the
    // open story's own list is used so the list and the reader never
    // disagree for a frame.
    final DesktopNewsFeed? shown =
        selected == null ? null : DesktopNewsFeed.shownOfKey(selected);
    final DesktopNewsFeed feed = shown ?? ref.watch(desktopNewsFeedProvider);
    final String? articleKey = shown == null ? null : selected;
    _feed = feed;
    final catalog = newsCatalogProviderFor(feed);
    final all = ref.watch(catalog);
    final favorites = _favorites ? ref.watch(newsFavoritesProvider) : null;
    final matches = favorites?.asData?.value;
    // Suppress duplicate recaps even when a filter excludes the original.
    final state =
        !_filtered
            ? all.grouped
            : all.copyWith(
              items: all.grouped.items
                  .where(
                    (news) =>
                        (_publisher == null || _publisher == news.publisher) &&
                        (!_favorites ||
                            (matches != null && matches.matches(news))) &&
                        matchesNewsQuery(news, _query),
                  )
                  .toList(growable: false),
            );
    _visible = state;
    // Bound automatic paging even when a favorite rarely makes the news.
    if (matches != null &&
        !matches.isEmpty &&
        state.items.length < 4 &&
        all.items.length < 36 &&
        all.hasMore &&
        all.started &&
        !all.loading &&
        !all.failed &&
        !all.refreshing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _favorites && feed == _feed) _loadMoreIfIdle();
      });
    }
    if (!state.started) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(catalog.notifier).ensureLoaded();
      });
    }
    final reading = _narrow && articleKey != null;
    final current = _current(state, articleKey);
    return LayoutBuilder(
      builder:
          (context, constraints) => _page(
            width: constraints.maxWidth,
            favorites: favorites,
            feed: feed,
            state: state,
            articleKey: articleKey,
            reading: reading,
            current: current,
          ),
    );
  }

  Widget _page({
    required double width,
    required DesktopNewsFeed feed,
    required NewsCatalogState state,
    required String? articleKey,
    required bool reading,
    required String? current,
    required AsyncValue<NewsFavorites?>? favorites,
  }) {
    final catalog = newsCatalogProviderFor(feed);
    final inset = PageGrid.inset(width);
    final split = !_narrow;
    final controls = _FeedHeader(
      onManage:
          favorites?.asData?.value == null
              ? null
              : () => ref
                  .read(desktopTabsProvider.notifier)
                  .open(TabKind.favorites),
      compact: _phone,
      favorites: _favorites,
      onFavorites: (value) => _filter(() => _favorites = value),
      search: _search,
      onSearch: (value) => _filter(() => _query = normalizeNewsWords(value)),
      publisher: _publisher,
      onPublisher: (value) => _filter(() => _publisher = value),
      onRefresh: state.refreshing ? null : () => unawaited(_refresh()),
    );
    final placeholder = favorites?.when<Widget?>(
      loading:
          () => Center(
            child: DesktopSpinner(
              strokeWidth: 2,
              color: context.chessColors.accent,
            ),
          ),
      error:
          (_, _) => NewsPaneMessage(
            title: "Couldn't load favorites",
            body: 'Check your connection and try again.',
            actionLabel: 'Retry',
            onAction: () {
              ref.invalidate(favoritePlayersProviderNew);
              ref.invalidate(favoriteEventsProvider);
            },
          ),
      data: (value) {
        if (value == null) {
          // A visitor gets the feature's preview (what favorites bring, the
          // sign-in buttons and links to browse meanwhile), not a lone pill.
          return needsWebAccount
              ? const WebAccountSignInPane(
                action: 'see news about your favorites',
                gate: VisitorGateAction.newsFavorites,
                child: SizedBox.shrink(),
              )
              : const NewsPaneMessage(
                title: 'Sign in to see your favorites',
                body:
                    'News about your favorite players and events will appear here.',
              );
        }
        if (value.isEmpty) {
          return const NewsPaneMessage(
            title: 'No favorites yet',
            body: 'Tap the heart on a player or event to see their news here.',
          );
        }
        return null;
      },
    );
    final stories =
        placeholder ??
        _StoryList(
          filtered: _filtered,
          key: ValueKey('news_list_${feed.name}'),
          state: state,
          controller: _list,
          current: state.parents[current]?.key ?? current,
          onSelect: _select,
          expandedGroups: _expandedGroups,
          onToggleGroup:
              (key) => setState(() {
                if (!_expandedGroups.remove(key)) _expandedGroups.add(key);
              }),
          onRetry: () => unawaited(ref.read(catalog.notifier).loadNext()),
          padding:
              _phone
                  ? EdgeInsets.symmetric(horizontal: inset)
                  : EdgeInsets.fromLTRB(
                    inset - _rowBleed,
                    0,
                    split ? PageGrid.space3 : inset - _rowBleed,
                    0,
                  ),
          phoneCardKey:
              _phone
                  ? (key) => _phoneCardKeys.putIfAbsent(key, GlobalKey.new)
                  : null,
        );
    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            inset,
            _phone ? 10 : 20,
            split ? 22 : inset,
            14,
          ),
          child: controls,
        ),
        Expanded(child: stories),
      ],
    );
    final readerMargin = EdgeInsets.symmetric(horizontal: inset);
    if (_phone) {
      return IndexedStack(
        index: reading ? 1 : 0,
        sizing: StackFit.expand,
        children: [
          ExcludeFocus(
            excluding: reading,
            child: TickerMode(enabled: !reading, child: list),
          ),
          if (reading)
            _readerFor(articleKey, margin: readerMargin)
          else
            const SizedBox.shrink(),
        ],
      );
    }
    if (_narrow) {
      return reading ? _readerFor(articleKey, margin: readerMargin) : list;
    }
    final hidden = _collapsed && current != null;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!hidden) ...[
          SizedBox(
            width: inset - _rowBleed + _listWidth + PageGrid.space3,
            child: list,
          ),
          SizedBox(
            width: 1,
            child: ColoredBox(color: context.chessColors.divider),
          ),
        ],
        Expanded(
          key: const ValueKey('news_reading_column'),
          child: _readerFor(
            current,
            margin: EdgeInsets.fromLTRB(
              hidden ? inset : PageGrid.space6,
              0,
              inset,
              0,
            ),
          ),
        ),
      ],
    );
  }

  Widget _readerFor(String? key, {required EdgeInsets margin}) {
    if (key == null) {
      if (_filtered || _visible.loading || !_visible.started) {
        return const SizedBox.shrink();
      }
      return const NewsPaneMessage(
        title: 'Choose a story',
        body: 'Pick a story from the list to read it here.',
      );
    }
    final index = _visible.indexByKey[key];
    final navigation =
        _narrow
            ? _Pill(
              label: 'All news',
              icon: Icons.arrow_back_rounded,
              onPress: _back,
            )
            : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                NewsIconButton(
                  _collapsed ? 'Show news list' : 'Hide news list',
                  Icons.view_sidebar_outlined,
                  () => setState(() => _collapsed = !_collapsed),
                  active: _collapsed,
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 1,
                  height: 18,
                  child: ColoredBox(color: context.chessColors.divider),
                ),
                const SizedBox(width: 8),
                NewsIconButton(
                  'Previous story',
                  Icons.keyboard_arrow_up_rounded,
                  index == null || index == 0 ? null : () => _move(-1),
                ),
                NewsIconButton(
                  'Next story',
                  Icons.keyboard_arrow_down_rounded,
                  index != null && index + 1 >= _visible.items.length
                      ? null
                      : () => _move(1),
                ),
              ],
            );
    return DesktopNewsReaderForKey(
      key: ValueKey('news_reader_for_$key'),
      articleKey: key,
      controller: _reader,
      onOpenArticle: _select,
      margin: margin,
      navigation: navigation,
      onNext:
          index == null || index + 1 >= _visible.items.length
              ? null
              : () {
                if (_narrow) {
                  _select(_visible.items[index + 1].key);
                } else {
                  _move(1);
                }
              },
    );
  }
}

const double _listTopPadding = 0;

/// A feed's list controller that remembers its position across pane changes.
class _FeedListController extends DesktopScrollController {
  _FeedListController() : super(keepScrollOffset: false);

  double _offset = 0;

  @override
  double get initialScrollOffset {
    // A list rebuilt in place (crossing the split breakpoint) is created
    // while the old one is still attached: start where that one is.
    for (final p in positions.toList().reversed) {
      if (!p.hasPixels) continue;
      return p.hasContentDimensions
          ? p.pixels.clamp(p.minScrollExtent, p.maxScrollExtent).toDouble()
          : p.pixels;
    }
    return _offset;
  }

  @override
  void detach(ScrollPosition position) {
    if (position.hasPixels) {
      // An overscrolled list comes back at its edge, not past it.
      _offset =
          position.hasContentDimensions
              ? position.pixels.clamp(
                position.minScrollExtent,
                position.maxScrollExtent,
              )
              : position.pixels;
    }
    super.detach(position);
  }
}

class _FeedHeader extends StatefulWidget {
  const _FeedHeader({
    required this.compact,
    required this.onManage,
    required this.favorites,
    required this.onFavorites,
    required this.onSearch,
    required this.search,
    required this.publisher,
    required this.onPublisher,
    required this.onRefresh,
  });

  final bool compact;
  final VoidCallback? onManage;
  final bool favorites;
  final ValueChanged<bool> onFavorites;
  final TextEditingController search;
  final ValueChanged<String> onSearch;
  final NewsPublisher? publisher;
  final ValueChanged<NewsPublisher?> onPublisher;
  final VoidCallback? onRefresh;

  @override
  State<_FeedHeader> createState() => _FeedHeaderState();
}

class _FeedHeaderState extends State<_FeedHeader> {
  late bool _searching = widget.search.text.isNotEmpty;
  bool _sources = false;

  void _toggleSearch() {
    setState(() => _searching = !_searching);
    if (!_searching) _clearSearch();
  }

  void _clearSearch() {
    widget.search.clear();
    widget.onSearch('');
  }

  @override
  Widget build(BuildContext context) {
    final tabs = DesktopSegmentedTabs<bool>(
      selected: widget.favorites,
      onChanged: widget.onFavorites,
      tabs: const [
        DesktopSegmentedTab(
          value: false,
          label: 'Latest',
          icon: Icons.newspaper_rounded,
        ),
        DesktopSegmentedTab(
          value: true,
          label: 'Favorites',
          icon: Icons.favorite_rounded,
        ),
      ],
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        NewsIconButton(
          'Search news',
          Icons.search_rounded,
          _toggleSearch,
          active: _searching,
        ),
        NewsIconButton('Filter by source', Icons.tune_rounded, () {
          if (widget.publisher != null) {
            widget.onPublisher(null);
          } else {
            setState(() => _sources = !_sources);
          }
        }, active: _sources || widget.publisher != null),
        if (widget.compact && widget.onManage != null)
          NewsIconButton(
            'Manage favorites',
            Icons.settings_outlined,
            widget.onManage,
          ),
        if (!widget.compact || _sources)
          NewsIconButton(
            widget.onRefresh == null ? 'Refreshing' : 'Refresh',
            Icons.refresh_rounded,
            widget.onRefresh,
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.compact)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [tabs, actions],
          )
        else ...[
          PageTitleRow(title: 'News', actions: [actions], stackBelow: 0),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 4,
            children: [
              tabs,
              if (widget.onManage != null)
                _Pill(
                  label: 'Manage',
                  icon: Icons.settings_outlined,
                  onPress: widget.onManage,
                ),
            ],
          ),
        ],
        if (_searching || widget.search.text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: DesktopSearchField(
              hintText: 'Search loaded stories',
              maxWidth: double.infinity,
              autofocus: true,
              controller: widget.search,
              onChanged: widget.onSearch,
              onClear: _clearSearch,
              onDismissEmpty: _toggleSearch,
            ),
          ),
        if (_sources || widget.publisher != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final source in [
                  null,
                  NewsPublisher.chessever,
                  NewsPublisher.rookReview,
                ])
                  NewsChoice(
                    source?.name ?? 'All',
                    widget.publisher == source,
                    () {
                      widget.onPublisher(source);
                      setState(() => _sources = false);
                    },
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A title-row control: the app's toolbar pill at the segmented tabs'
/// height, pressable with Tab, Enter and Space and by screen readers.
class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.icon, required this.onPress});

  final String label;
  final IconData icon;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    enabled: onPress != null,
    label: label,
    onTap: onPress,
    excludeSemantics: true,
    child: DesktopKeyboardAction(
      focusRingRadius: 8,
      onPress: onPress,
      child: DesktopToolbarPillButton(
        label: label,
        icon: icon,
        height: 38,
        onPress: onPress,
      ),
    ),
  );
}

/// The stories, lazily built at heights known before layout, with the paging
/// state as the last row.
class _StoryList extends StatelessWidget {
  const _StoryList({
    super.key,
    required this.filtered,
    required this.state,
    required this.controller,
    required this.current,
    required this.onSelect,
    required this.expandedGroups,
    required this.onToggleGroup,
    required this.onRetry,
    required this.padding,
    this.phoneCardKey,
  });

  /// The list's side padding: the page inset, less a row's hover bleed.
  final EdgeInsets padding;

  final bool filtered;
  final NewsCatalogState state;
  final ScrollController controller;
  final String? current;
  final ValueChanged<String> onSelect;
  final Set<String> expandedGroups;
  final ValueChanged<String> onToggleGroup;
  final VoidCallback onRetry;
  final GlobalKey Function(String)? phoneCardKey;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _buildList(constraints.maxWidth),
  );

  Widget _buildList(double width) {
    final items = state.items;
    if (items.isEmpty && state.started && !state.loading && !state.refreshing) {
      return state.failed
          ? NewsPaneMessage(
            title: "Couldn't load news",
            body: 'Check your connection and try again.',
            actionLabel: 'Retry',
            onAction: onRetry,
          )
          : filtered
          ? NewsPaneMessage(
            title: 'No matching stories',
            body: 'Try a different filter or search.',
            actionLabel: state.hasMore ? 'Load older stories' : null,
            onAction: onRetry,
          )
          : const NewsPaneMessage(
            title: 'No news yet',
            body: 'New stories appear here as they are published.',
          );
    }
    final skeleton = items.isEmpty;
    final now = DateTime.now();
    final cardKey = phoneCardKey;
    final columns = cardKey != null && width >= 768 ? 2 : 1;
    final rowKeyPrefix = columns == 1 ? 'news_row_' : 'news_pair_';
    final count = skeleton ? (cardKey == null ? 8 : columns * 3) : items.length;
    Widget story(int index) {
      if (skeleton) {
        return cardKey == null
            ? const _StorySkeleton()
            : const _PhoneStorySkeleton();
      }
      final news = items[index];
      final key = ValueKey('news_row_${news.key}');
      // On a phone the newest story leads with its picture.
      final lead = index == 0 && columns == 1 && !filtered;
      if (cardKey != null && news.groupArticleCount <= 1 && !lead) {
        return SizedBox(
          key: key,
          height: kNewsRowExtent,
          child: _StoryRow(
            key: cardKey(news.key),
            news: news,
            now: now,
            selected: news.key == current,
            onSelect: () => onSelect(news.key),
          ),
        );
      }
      if (cardKey != null) {
        return Padding(
          key: key,
          padding: const EdgeInsets.only(bottom: 20),
          child: PhoneNewsCard(
            key: cardKey(news.key),
            news: news,
            selected: news.key == current,
            onOpen: onSelect,
          ),
        );
      }
      if (_isGrouped(news)) {
        return _GroupRow(
          key: key,
          news: news,
          now: now,
          current: current,
          expanded: expandedGroups.contains(news.key),
          onSelect: onSelect,
          onToggle: () => onToggleGroup(news.key),
        );
      }
      return _StoryRow(
        key: key,
        news: news,
        now: now,
        selected: news.key == current,
        onSelect: () => onSelect(news.key),
      );
    }

    final delegate = SliverChildBuilderDelegate(
      (context, index) {
        if (columns == 1) return story(index);
        final first = index * columns;
        return Row(
          key: skeleton ? null : ValueKey('$rowKeyPrefix${items[first].key}'),
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 20,
          children: [
            Expanded(child: story(first)),
            Expanded(
              child:
                  first + 1 < count
                      ? story(first + 1)
                      : const SizedBox.shrink(),
            ),
          ],
        );
      },
      childCount: (count + columns - 1) ~/ columns,
      findChildIndexCallback:
          skeleton
              ? null
              : (key) {
                if (key is! ValueKey<String>) return null;
                final value = key.value;
                if (!value.startsWith(rowKeyPrefix)) return null;
                final itemIndex =
                    state.indexByKey[value.substring(rowKeyPrefix.length)];
                return itemIndex == null ? null : itemIndex ~/ columns;
              },
    );
    return CustomScrollView(
      controller: controller,
      physics: const DesktopScrollPhysics(),
      scrollCacheExtent:
          cardKey == null ? null : const ScrollCacheExtent.pixels(500),
      slivers: [
        SliverPadding(
          padding: padding.copyWith(top: _listTopPadding, bottom: 0),
          sliver:
              cardKey == null
                  ? SliverVariedExtentList(
                    itemExtentBuilder:
                        (index, _) =>
                            index >= count
                                ? null
                                : skeleton
                                ? kNewsRowExtent
                                : _storyExtent(
                                  items[index],
                                  expandedGroups.contains(items[index].key),
                                ),
                    delegate: delegate,
                  )
                  : SliverList(delegate: delegate),
        ),
        if (!skeleton)
          SliverToBoxAdapter(
            child:
                filtered &&
                        state.hasMore &&
                        !state.loading &&
                        !state.failed &&
                        !state.refreshing
                    ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: _Pill(
                          label: 'Load older stories',
                          icon: Icons.expand_more_rounded,
                          onPress: onRetry,
                        ),
                      ),
                    )
                    : _ListFooter(state: state, onRetry: onRetry),
          ),
      ],
    );
  }
}

class _PhoneStorySkeleton extends StatelessWidget {
  const _PhoneStorySkeleton();

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: 20),
    child: ClipRRect(
      borderRadius: BorderRadius.all(Radius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ColoredBox(color: context.chessColors.hover),
          ),
          SizedBox(
            height: 152,
            child: ColoredBox(color: context.chessColors.panel),
          ),
        ],
      ),
    ),
  );
}

class _ListFooter extends StatelessWidget {
  const _ListFooter({required this.state, required this.onRetry});

  final NewsCatalogState state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (state.failed) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          children: [
            Text(
              "Couldn't load more news",
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 10),
            _Pill(
              label: 'Retry',
              icon: Icons.refresh_rounded,
              onPress: onRetry,
            ),
          ],
        ),
      );
    }
    if (state.hasMore) {
      // The next page is asked for before the reader reaches this row.
      return SizedBox(
        height: 64,
        child: Center(
          child: SizedBox.square(
            dimension: 18,
            child: DesktopSpinner(
              strokeWidth: 2,
              color: context.chessColors.accent,
            ),
          ),
        ),
      );
    }
    return const SizedBox(height: 20);
  }
}

/// One story: cover, headline, and who published it how long ago.
class _StoryRow extends StatefulWidget {
  const _StoryRow({
    super.key,
    required this.news,
    required this.now,
    required this.selected,
    required this.onSelect,
    this.leadsGroup = false,
  });

  final FeedNews news;
  final DateTime now;
  final bool selected;
  final VoidCallback onSelect;

  /// Tops a [_GroupRow]: the count sits on the cover, and the group's card
  /// draws the outline.
  final bool leadsGroup;

  @override
  State<_StoryRow> createState() => _StoryRowState();
}

class _StoryRowState extends State<_StoryRow> {
  bool _hovered = false;

  void _hover(bool value) {
    if (_hovered != value && mounted) setState(() => _hovered = value);
  }

  @override
  Widget build(BuildContext context) {
    final news = widget.news;
    final selected = widget.selected;
    final lead = widget.leadsGroup;
    final meta = [
      // Every Auxiliary row is Auxiliary News; the switch already says so.
      if (!news.publisher.isAuxiliary) news.publisher.name,
      formatNewsAge(news.publishedAt, widget.now),
    ].join('  ·  ');
    return Semantics(
      button: true,
      selected: selected,
      label:
          lead
              ? '${news.title}. $meta. ${news.groupArticleCount} articles'
              : '${news.title}. $meta',
      excludeSemantics: true,
      onTap: widget.onSelect,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        // Rows sliding under a resting pointer during a scroll stay quiet.
        onEnter: (_) {
          if (!scrollHoverSuppressed) _hover(true);
        },
        onHover: (_) {
          if (!_hovered && !scrollHoverSuppressed) _hover(true);
        },
        onExit: (_) => _hover(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onSelect,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: lead ? 0 : 3),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color:
                    selected
                        ? context.chessColors.accent.withValues(
                          alpha: _hovered ? 0.16 : 0.10,
                        )
                        : _hovered
                        ? context.chessColors.hover
                        : null,
                // A hairline between rows stays straight; only a filled row
                // has corners.
                borderRadius:
                    !lead && (selected || _hovered)
                        ? BorderRadius.circular(8)
                        : null,
                border:
                    lead
                        ? null
                        : selected
                        ? Border.all(
                          color: context.chessColors.accent.withValues(
                            alpha: 0.45,
                          ),
                        )
                        : _hovered
                        ? null
                        : Border(
                          bottom: BorderSide(
                            color: context.chessColors.divider,
                          ),
                        ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: NewsCoverImage(
                            url: news.imageUrl,
                            width: _thumbWidth,
                            height: _thumbHeight,
                            alignment: Alignment.center,
                            sourceAspectRatio:
                                news.publisher.coverAspectRatio ?? 16 / 9,
                          ),
                        ),
                        if (lead)
                          Positioned(
                            right: 5,
                            bottom: 5,
                            child: _GroupCount(news.groupArticleCount),
                          ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Flexible(
                            child: Text(
                              news.title,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: context.chessColors.foreground,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                height: 1.3,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color:
                                  selected
                                      ? context.chessColors.accent
                                      : context.chessColors.secondary,
                              fontSize: 12,
                              height: 1.2,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// How many articles a group holds, on its cover as on the phone.
class _GroupCount extends StatelessWidget {
  const _GroupCount(this.count);

  final int count;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.chessColors.background,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(5, 2, 7, 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.layers_outlined,
            size: 14,
            color: context.chessColors.foreground,
          ),
          const SizedBox(width: 4),
          Text(
            '$count',
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 12.5,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

/// A day's stories about one event: the newest with its cover, the earlier
/// ones under it, so a new story never hides the last one.
class _GroupRow extends ConsumerStatefulWidget {
  const _GroupRow({
    super.key,
    required this.news,
    required this.now,
    required this.current,
    required this.expanded,
    required this.onSelect,
    required this.onToggle,
  });

  final FeedNews news;
  final DateTime now;

  /// The open story, which may be one of the earlier ones.
  final String? current;
  final bool expanded;
  final ValueChanged<String> onSelect;
  final VoidCallback onToggle;

  @override
  ConsumerState<_GroupRow> createState() => _GroupRowState();
}

// Kept alive: scrolling the row away and back must not fetch the group again.
class _GroupRowState extends ConsumerState<_GroupRow>
    with AutomaticKeepAliveClientMixin {
  List<NewsGroupArticle> _earlier = const [];
  bool _failed = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(_GroupRow old) {
    super.didUpdateWidget(old);
    if (old.news.groupArticleCount != widget.news.groupArticleCount) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final page = await ref
          .read(newsGroupRepositoryProviderFor(widget.news.publisher))
          .load(widget.news.id);
      if (mounted) setState(() => _earlier = page.items);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = context.chessColors;
    final news = widget.news;
    const radius = BorderRadius.all(Radius.circular(12));
    final outline = Border.all(color: colors.divider);
    final rows = _groupStories(news, widget.expanded);
    return Stack(
      children: [
        for (final depth in [if (news.groupArticleCount > 2) 2, 1])
          Positioned(
            left: depth * 6,
            right: depth * 6,
            top: 20,
            bottom: _groupStackExtent - 3 - depth * 5,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.background,
                borderRadius: radius,
                border: outline,
              ),
            ),
          ),
        Positioned.fill(
          top: 3,
          bottom: _groupStackExtent - 3,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(borderRadius: radius, border: outline),
            child: ClipRRect(
              borderRadius: radius,
              child: ColoredBox(
                color: colors.panel,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _StoryRow(
                        news: news,
                        now: widget.now,
                        selected: news.key == widget.current,
                        onSelect: () => widget.onSelect(news.key),
                        leadsGroup: true,
                      ),
                    ),
                    for (var i = 0; i < rows; i++)
                      SizedBox(
                        height: _groupStoryExtent,
                        child: _earlierStory(context, i),
                      ),
                    if (news.groupArticleCount - 1 > _groupPreview)
                      SizedBox(
                        height: _groupMoreExtent,
                        child: _line(
                          context,
                          label:
                              widget.expanded
                                  ? 'Show fewer articles'
                                  : 'Show all ${news.groupArticleCount} articles',
                          onPress: widget.onToggle,
                          child: Text(
                            widget.expanded
                                ? 'Show fewer'
                                : 'Show all ${news.groupArticleCount} articles',
                            style: TextStyle(
                              color: colors.accent,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _earlierStory(BuildContext context, int index) {
    final colors = context.chessColors;
    if (index >= _earlier.length) {
      // Still loading, or the first row offers another try.
      if (_failed && index == 0) {
        return _line(
          context,
          label: "Couldn't load earlier articles. Retry",
          onPress: () => unawaited(_load()),
          child: Text(
            "Couldn't load earlier articles. Retry",
            style: TextStyle(color: colors.secondary, fontSize: 13),
          ),
        );
      }
      return DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.divider)),
        ),
      );
    }
    final story = _earlier[index];
    final selected = story.key == widget.current;
    final age = formatNewsAge(story.publishedAt, widget.now);
    return _line(
      context,
      label: '${story.title}. $age',
      selected: selected,
      onPress: () => widget.onSelect(story.key),
      child: Row(
        children: [
          SizedBox(
            width: 58,
            child: Text(
              age,
              maxLines: 1,
              style: TextStyle(
                color: selected ? colors.accent : colors.secondary,
                fontSize: 12,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Expanded(
            child: Text(
              story.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.foreground,
                fontSize: 13.5,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _line(
    BuildContext context, {
    required String label,
    required VoidCallback onPress,
    required Widget child,
    bool selected = false,
  }) => NewsLinkSurface(
    label: label,
    onPress: onPress,
    builder:
        (hovered) => DecoratedBox(
          decoration: BoxDecoration(
            color:
                selected
                    ? context.chessColors.accent.withValues(
                      alpha: hovered ? 0.16 : 0.10,
                    )
                    : hovered
                    ? context.chessColors.hover
                    : null,
            border: Border(top: BorderSide(color: context.chessColors.divider)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Align(alignment: Alignment.centerLeft, child: child),
          ),
        ),
  );
}

/// The first page's stand-in: the same row geometry, so nothing moves when
/// the stories arrive.
class _StorySkeleton extends StatelessWidget {
  const _StorySkeleton();

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: 3, horizontal: 10),
    child: Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          child: SizedBox(
            width: _thumbWidth,
            height: _thumbHeight,
            child: ColoredBox(color: context.chessColors.hover),
          ),
        ),
        SizedBox(width: 14),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FractionallySizedBox(
                widthFactor: 0.9,
                child: SizedBox(
                  height: 12,
                  child: ColoredBox(color: context.chessColors.hover),
                ),
              ),
              SizedBox(height: 8),
              FractionallySizedBox(
                widthFactor: 0.55,
                child: SizedBox(
                  height: 10,
                  child: ColoredBox(color: context.chessColors.hover),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
