import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/news/news_cover.dart';
import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/news/news_reader.dart';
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
import 'package:chessever/theme/app_theme.dart';

/// Below this width the list and the reader take turns.
const double kNewsSplitBreakpoint = 900;

/// Every story row is this tall, so the list lays out without measuring.
const double kNewsRowExtent = 92;

/// A story row's width beside the reader, its hover fill included.
const double _listWidth = 380;

/// How far a row's hover and selection fill reach past its content, so the
/// covers and headlines start on the page's edge.
const double _rowBleed = 10;
const double _thumbWidth = 112;
const double _thumbHeight = 63;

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

  /// A new article starts at its top, never at the last one's offset.
  final ScrollController _reader = DesktopScrollController(
    keepScrollOffset: false,
  );
  final FocusNode _focus = FocusNode(debugLabel: 'desktop-news-pane');

  /// The highlighted story on a narrow pane, before Enter opens it.
  String? _cursor;
  bool _narrow = false;
  bool _phone = false;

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
    _reader.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ paging

  void _nearEnd(DesktopNewsFeed feed) {
    if (feed != _feed) return;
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
      if (feed != _feed) return;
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
    _openSelection(key);
    setState(() => _cursor = key);
    if (!_focus.hasFocus) _focus.requestFocus();
  }

  void _back() {
    final selected = ref.read(desktopNewsSelectedArticleIdProvider);
    _openSelection(null);
    setState(() => _cursor = selected);
    final index =
        selected == null ? null : ref.read(_catalog).indexByKey[selected];
    if (index != null && !_phone) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(index));
    }
  }

  /// The story the list marks: the open one, else on a wide pane the newest
  /// (which the reader shows until another is picked).
  String? _current(NewsCatalogState state, String? selected) {
    if (_narrow) return _cursor ?? selected;
    return selected ?? state.items.firstOrNull?.key;
  }

  void _move(int delta) {
    final state = ref.read(_catalog);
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
    final top = _listTopPadding + index * kNewsRowExtent;
    final bottom = top + kNewsRowExtent;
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
    final items = ref.read(_catalog).items;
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
    ref.listen<String?>(
      desktopNewsSelectedArticleIdProvider,
      (_, next) => _syncFeedToSelection(next),
    );
    ref.listen<DesktopNewsFeed>(desktopNewsFeedProvider, (previous, next) {
      if (previous != next && mounted) setState(() => _cursor = null);
    });
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: ColoredBox(
        color: kBackgroundColor,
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
    final state = ref.watch(catalog);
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
            feed: feed,
            state: state,
            articleKey: articleKey,
            reading: reading,
            current: current,
          ),
    );
  }

  /// The page on the app's grid: the title row on the page edges, the
  /// stories' covers on its start edge, the reader's actions on its end.
  Widget _page({
    required double width,
    required DesktopNewsFeed feed,
    required NewsCatalogState state,
    required String? articleKey,
    required bool reading,
    required String? current,
  }) {
    final catalog = newsCatalogProviderFor(feed);
    final inset = PageGrid.inset(width);
    final split = !_narrow;
    final header = _Header(
      inset: inset,
      compact: _phone,
      reading: reading,
      refreshing: state.refreshing,
      onBack: _back,
      onRefresh: () => unawaited(_refresh()),
    );
    final list = _StoryList(
      key: ValueKey('news_list_${feed.name}'),
      state: state,
      controller: _list,
      current: current,
      onSelect: _select,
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
    final readerMargin = EdgeInsets.symmetric(horizontal: inset);

    if (_phone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(
            child: IndexedStack(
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
            ),
          ),
        ],
      );
    }
    if (_narrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(
            child:
                reading ? _readerFor(articleKey, margin: readerMargin) : list,
          ),
        ],
      );
    }
    // The list beside the reader, on the page's background: the list's
    // covers start on the title's edge, a rule divides it from the reader,
    // and the reader's actions end on the title row's end edge.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: inset - _rowBleed + _listWidth + PageGrid.space3,
                child: list,
              ),
              const SizedBox(width: 1, child: ColoredBox(color: kDividerColor)),
              Expanded(
                child: _readerFor(
                  current,
                  state: state,
                  margin: EdgeInsets.fromLTRB(PageGrid.space6, 0, inset, 0),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _readerFor(
    String? key, {
    NewsCatalogState? state,
    EdgeInsets margin = kNewsReaderMargin,
  }) {
    if (key == null) {
      final NewsCatalogState catalog = state ?? ref.read(_catalog);
      if (catalog.items.isEmpty && (catalog.loading || !catalog.started)) {
        return const SizedBox.shrink();
      }
      return const NewsPaneMessage(
        title: 'Choose a story',
        body: 'Pick a story from the list to read it here.',
      );
    }
    return DesktopNewsReaderForKey(
      key: ValueKey('news_reader_for_$key'),
      articleKey: key,
      controller: _reader,
      onOpenArticle: _select,
      margin: margin,
    );
  }
}

/// The list starts right under the title row, which keeps its own gap.
const double _listTopPadding = 0;

/// A feed's list controller that remembers where its list was.
///
/// Switching feeds (or opening a story on a narrow pane) disposes the list's
/// Scrollable and its position with it, so the offset is kept here when the
/// position detaches and handed to the next one as its starting offset. It
/// does not lean on PageStorage: the shell's bucket identifies a scrollable
/// by its ancestors' storage keys, which both feeds' lists share, so one
/// feed's saved offset would land on the other.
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

/// The News page's title row on the page grid: the title and Refresh; on a
/// narrow pane while reading, the way back to the list in the title's place.
/// On phone widths the shell's bar already names the page.
class _Header extends StatelessWidget {
  const _Header({
    required this.inset,
    required this.compact,
    required this.reading,
    required this.refreshing,
    required this.onBack,
    required this.onRefresh,
  });

  final double inset;
  final bool compact;
  final bool reading;
  final bool refreshing;
  final VoidCallback onBack;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      inset,
      compact ? PageGrid.space4 : PageGrid.headerTop,
      inset,
      compact ? PageGrid.space4 : PageGrid.headerBottom,
    ),
    child: PageTitleRow(
      title: reading || compact ? null : 'News',
      leading:
          reading
              ? _Pill(
                label: 'All news',
                icon: Icons.arrow_back_rounded,
                onPress: onBack,
              )
              : null,
      actions: [
        if (!reading)
          _Pill(
            label: refreshing ? 'Refreshing' : 'Refresh',
            icon: Icons.refresh_rounded,
            onPress: refreshing ? null : onRefresh,
          ),
      ],
      // Two short controls never squeeze the title.
      stackBelow: 0,
    ),
  );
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

/// The stories, lazily built at one fixed row height, with the paging state
/// as the last row.
class _StoryList extends StatelessWidget {
  const _StoryList({
    super.key,
    required this.state,
    required this.controller,
    required this.current,
    required this.onSelect,
    required this.onRetry,
    required this.padding,
    this.phoneCardKey,
  });

  /// The list's side padding: the page inset, less a row's hover bleed.
  final EdgeInsets padding;

  final NewsCatalogState state;
  final ScrollController controller;
  final String? current;
  final ValueChanged<String> onSelect;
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
                  ? SliverFixedExtentList(
                    itemExtent: kNewsRowExtent,
                    delegate: delegate,
                  )
                  : SliverList(delegate: delegate),
        ),
        if (!skeleton)
          SliverToBoxAdapter(
            child: _ListFooter(state: state, onRetry: onRetry),
          ),
      ],
    );
  }
}

class _PhoneStorySkeleton extends StatelessWidget {
  const _PhoneStorySkeleton();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(bottom: 20),
    child: ClipRRect(
      borderRadius: BorderRadius.all(Radius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ColoredBox(color: kBlack3Color),
          ),
          SizedBox(height: 152, child: ColoredBox(color: kBlack2Color)),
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
            const Text(
              "Couldn't load more news",
              style: TextStyle(color: kWhiteColor70, fontSize: 13),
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
      return const SizedBox(
        height: 64,
        child: Center(
          child: SizedBox.square(
            dimension: 18,
            child: DesktopSpinner(strokeWidth: 2, color: kPrimaryColor),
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
  });

  final FeedNews news;
  final DateTime now;
  final bool selected;
  final VoidCallback onSelect;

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
    final grouped = news.groupArticleCount > 1 && !news.publisher.isPartner;
    final meta = [
      // Every Auxiliary row is Auxiliary News; the switch already says so.
      if (!news.publisher.isAuxiliary) news.publisher.name,
      formatNewsAge(news.publishedAt, widget.now),
      if (grouped) '${news.groupArticleCount} articles',
    ].join('  ·  ');
    return Semantics(
      button: true,
      selected: selected,
      label: '${news.title}. $meta',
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
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color:
                    selected
                        ? kPrimaryColor.withValues(
                          alpha: _hovered ? 0.16 : 0.10,
                        )
                        : _hovered
                        ? kBlack3Color
                        : null,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color:
                      selected
                          ? kPrimaryColor.withValues(alpha: 0.35)
                          : const Color(0x00000000),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: NewsCoverImage(
                        url: news.imageUrl,
                        width: _thumbWidth,
                        height: _thumbHeight,
                        sourceAspectRatio:
                            news.publisher.coverAspectRatio ?? 16 / 9,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            news.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: kWhiteColor,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: selected ? kPrimaryColor : kWhiteColor70,
                              fontSize: 11.5,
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

/// The first page's stand-in: the same row geometry, so nothing moves when
/// the stories arrive.
class _StorySkeleton extends StatelessWidget {
  const _StorySkeleton();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 3, horizontal: 10),
    child: Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          child: SizedBox(
            width: _thumbWidth,
            height: _thumbHeight,
            child: ColoredBox(color: kBlack3Color),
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
                  child: ColoredBox(color: kBlack3Color),
                ),
              ),
              SizedBox(height: 8),
              FractionallySizedBox(
                widthFactor: 0.55,
                child: SizedBox(
                  height: 10,
                  child: ColoredBox(color: kBlack3Color),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
