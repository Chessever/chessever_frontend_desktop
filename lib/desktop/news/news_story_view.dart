import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/news/news_rich_blocks.dart';
import 'package:chessever/desktop/news/news_story.dart';
import 'package:chessever/desktop/news/news_story_board.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/theme/app_theme.dart';

/// Widest a story runs: its text and the board beside it.
const double kNewsStoryWidth = 1240;

/// A heading and what stands under it, with the game it is about.
class _Section {
  _Section(this.heading);

  final String? heading;
  final key = GlobalKey();
  final parts = <Object>[];
  String? gameId;

  bool get hasStandings =>
      parts.any((part) => part is NewsStoryTable && !part.isPlayers);
  bool get hasGames => parts.any((part) => part is NewsStoryGames);
}

/// An article told over a board. Side by side where there is room, the board
/// standing still while the text moves; on a phone the board follows the
/// headline and a small one takes over once it has scrolled away.
class NewsStoryView extends ConsumerStatefulWidget {
  const NewsStoryView({
    super.key,
    required this.blocks,
    required this.controller,
    required this.margin,
    required this.onLink,
    required this.block,
    required this.scaled,
    required this.head,
    required this.foot,
    this.tabs,
  });

  final List<NewsBlock> blocks;
  final ScrollController controller;
  final EdgeInsets margin;
  final NewsLinkHandler onLink;

  /// Any block a story does not lay out itself (a video, a results table),
  /// at the given column width.
  final Widget Function(NewsBlock block, double column) block;

  /// Applies the reader's text size.
  final Widget Function(Widget child) scaled;

  /// Headline and lead at the given column width.
  final Widget Function(double column) head;
  final List<Widget> foot;
  final Widget? tabs;

  @override
  ConsumerState<NewsStoryView> createState() => _NewsStoryViewState();
}

class _NewsStoryViewState extends ConsumerState<NewsStoryView> {
  /// Below this the board stands in the text instead of beside it.
  static const double _sideBySide = 600;

  late List<_Section> _sections;
  late NewsBoardController _board;
  final _viewport = GlobalKey();
  final _bigBoard = GlobalKey();
  bool _mini = false;

  /// The side of the board that stands in the text.
  double _square = 0;
  bool _measuring = false;

  /// The section game the board last followed the reader to.
  String? _followed;

  /// Scrolling leaves the board alone for a moment after the reader used it.
  DateTime _used = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _read();
    widget.controller.addListener(_scrolled);
  }

  @override
  void didUpdateWidget(NewsStoryView old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_scrolled);
      widget.controller.addListener(_scrolled);
    }
    if (!identical(old.blocks, widget.blocks) &&
        !_sameBlocks(old.blocks, widget.blocks)) {
      _board.dispose();
      _read();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_scrolled);
    _board.dispose();
    super.dispose();
  }

  static String? _markdown(NewsBlock block) => switch (block) {
    NewsMarkdownBlock(:final markdown) => markdown,
    NewsSectionBlock(:final text) => text,
    _ => null,
  };

  static bool _sameBlocks(List<NewsBlock> a, List<NewsBlock> b) =>
      a.length == b.length &&
      [
        for (var i = 0; i < a.length; i++) _markdown(a[i]) == _markdown(b[i]),
      ].every((same) => same);

  void _read() {
    _sections = [];
    for (final block in widget.blocks) {
      if (block is NewsSectionBlock) {
        _sections.add(_Section(block.text));
        continue;
      }
      if (_sections.isEmpty) _sections.add(_Section(null));
      final section = _sections.last;
      if (block is NewsMarkdownBlock) {
        section.parts.addAll(newsStoryParts(block.markdown));
        section.gameId ??= firstNewsMove(block.markdown)?.gameId;
      } else {
        section.parts.add(block);
      }
    }
    _followed = _sections.map((section) => section.gameId).nonNulls.first;
    _board = NewsBoardController(
      _followed!,
      names: newsStoryNames(widget.blocks),
    );
    _mini = false;
  }

  void _show(Uri uri, String text) {
    final move = NewsMoveLink.parse(uri);
    if (move == null) return widget.onLink(uri);
    _used = DateTime.now();
    _board.show(move, text);
  }

  void _openGame(String gameId) {
    _used = DateTime.now();
    _board.open(gameId);
  }

  double? _top(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    final view = _viewport.currentContext?.findRenderObject();
    if (box is! RenderBox || view is! RenderBox) return null;
    if (!box.attached || !box.hasSize || !view.hasSize) return null;
    return box.localToGlobal(Offset.zero, ancestor: view).dy;
  }

  /// Measured once the page stands where it scrolled to.
  void _scrolled() {
    if (_measuring) return;
    _measuring = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _measuring = false;
        if (mounted) _follow();
      })
      ..ensureVisualUpdate();
  }

  void _follow() {
    final view = _viewport.currentContext?.size;
    if (view == null) return;
    // The small board steps in only when the big one is gone above, never
    // over a headline still on its way to it.
    final top = _top(_bigBoard);
    final mini = top != null && top + NewsBoardPanel.playerRow + _square < 120;
    if (mini != _mini) setState(() => _mini = mini);

    if (DateTime.now().difference(_used).inMilliseconds < 900) return;
    _Section? reading;
    for (final section in _sections) {
      if (section.gameId == null) continue;
      final at = _top(section.key);
      if (at != null && (reading == null || at < view.height / 2)) {
        reading = section;
      }
    }
    final gameId = reading?.gameId;
    if (gameId == null || gameId == _followed) return;
    _followed = gameId;
    if (_board.gameId != gameId) _board.open(gameId);
  }

  void _jump(_Section section) {
    final at = _top(section.key);
    if (at == null || !widget.controller.hasClients) return;
    final position = widget.controller.position;
    final clear = _bigBoard.currentContext == null ? 12 : 152;
    unawaited(
      position.animateTo(
        (position.pixels + at - clear).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Every game the text tells stays loaded while the story is open, so
    // the board changes games without a pause.
    for (final id in _sections.map((s) => s.gameId).nonNulls.toSet()) {
      ref.watch(newsStoryGameProvider(id).select((_) => null));
    }
    final colors = context.chessColors;
    return LayoutBuilder(
      builder: (context, box) {
        final margin = widget.margin;
        final available = math.min(
          kNewsStoryWidth,
          math.max(0.0, box.maxWidth - margin.horizontal),
        );
        final beside = available >= _sideBySide;
        final gap = available >= 900 ? 48.0 : 28.0;
        final board = (available * 0.46).clamp(280.0, 540.0);
        final column = beside ? available - board - gap : available;
        _square = math.min(column, 520);
        final text = widget.scaled(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              widget.head(column),
              _jumps(),
              if (!beside)
                Padding(
                  key: _bigBoard,
                  padding: const EdgeInsets.only(bottom: 20),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: MediaQuery.withNoTextScaling(
                      child: NewsBoardPanel(
                        controller: _board,
                        width: _square,
                        onLink: widget.onLink,
                      ),
                    ),
                  ),
                ),
              for (final section in _sections) _section(section, column),
              ...widget.foot,
            ],
          ),
        );
        return Stack(
          key: _viewport,
          children: [
            Positioned.fill(
              child: SelectionArea(
                child: CustomScrollView(
                  controller: widget.controller,
                  physics: const DesktopScrollPhysics(),
                  slivers: [
                    if (widget.tabs case final tabs?)
                      SliverPadding(
                        padding: EdgeInsets.only(
                          left: margin.left,
                          right: math.max(
                            0,
                            box.maxWidth - margin.left - column,
                          ),
                        ),
                        sliver: SliverToBoxAdapter(child: tabs),
                      ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        margin.left,
                        beside ? 24 : 18,
                        math.max(0, box.maxWidth - margin.left - column),
                        96,
                      ),
                      // One piece, not a lazy list: the board follows the
                      // sections, so all of them have to be in place.
                      sliver: SliverToBoxAdapter(child: text),
                    ),
                  ],
                ),
              ),
            ),
            if (beside)
              Positioned(
                left: margin.left + column + gap,
                top: 0,
                width: board,
                child: Listener(
                  onPointerSignal: _wheel,
                  child: NewsBoardPanel(
                    controller: _board,
                    width: board,
                    maxHeight: box.maxHeight - 12,
                    onLink: widget.onLink,
                  ),
                ),
              )
            else if (_mini)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: MediaQuery.withNoTextScaling(
                  child: ColoredBox(
                    color: colors.background,
                    child: NewsMiniBoard(
                      controller: _board,
                      margin: margin,
                      onLink: widget.onLink,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// The wheel over the board moves the text, as anywhere else on the page.
  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !widget.controller.hasClients) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      final delta = (event as PointerScrollEvent).scrollDelta.dy;
      widget.controller.position.pointerScroll(delta);
    });
  }

  Widget _jumps() {
    final standings =
        _sections.where((section) => section.hasStandings).firstOrNull;
    final games = _sections.where((section) => section.hasGames).firstOrNull;
    if (standings == null && games == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Wrap(
        spacing: 20,
        runSpacing: 4,
        children: [
          for (final (label, section) in [
            ('Standings', standings),
            ('All the day’s games', games),
          ])
            if (section != null)
              NewsLinkSurface(
                label: label,
                onPress: () => _jump(section),
                builder:
                    (hovered) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        label,
                        style: TextStyle(
                          color:
                              hovered
                                  ? context.chessColors.foreground
                                  : context.chessColors.accent,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
              ),
        ],
      ),
    );
  }

  Widget _section(_Section section, double column) {
    // A table of players sets its own heading, across from the hearts.
    final first = section.parts.firstOrNull;
    final headed = first is NewsStoryTable && first.isPlayers;
    final heading = section.heading;
    return Padding(
      key: section.key,
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (heading != null && !headed) NewsSectionHeading(text: heading),
          for (final part in section.parts)
            switch (part) {
              NewsStoryText(:final markdown) => _Prose(
                markdown: markdown,
                board: _board,
                onLink: _show,
              ),
              NewsStoryTable() => NewsScoreTable(
                table: part,
                title: identical(part, first) ? heading : null,
                playersKey: newsStoryPlayersKey(
                  newsStoryPlayerIds(widget.blocks),
                ),
                onLink: widget.onLink,
              ),
              NewsStoryGames() => NewsGameList(
                games: part,
                controller: _board,
                onOpen: _openGame,
              ),
              final NewsBlock block => widget.block(block, column),
              _ => const SizedBox.shrink(),
            },
        ],
      ),
    );
  }
}

/// Story text whose moves are set apart, the one on the board marked.
class _Prose extends ConsumerWidget {
  const _Prose({
    required this.markdown,
    required this.board,
    required this.onLink,
  });

  final String markdown;
  final NewsBoardController board;
  final void Function(Uri uri, String text) onLink;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    listenable: board,
    builder: (context, _) {
      final ply =
          board.ply ??
          ref.watch(
            newsStoryGameProvider(
              board.gameId,
            ).select((game) => game.valueOrNull?.opening),
          );
      return NewsMarkdown.story(
        markdown: newsMovesMarkdown(
          markdown,
          ply == null ? null : NewsMoveLink(board.gameId, ply, board.line),
        ),
        onMove: onLink,
      );
    },
  );
}
