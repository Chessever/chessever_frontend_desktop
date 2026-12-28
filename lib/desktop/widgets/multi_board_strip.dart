import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/engine/pv_san_formatter.dart';
import 'package:chessever/desktop/state/board_analysis_preferences.dart';
import 'package:chessever/desktop/state/board_eval.dart';
import 'package:chessever/desktop/state/board_split_view.dart';
import 'package:chessever/desktop/state/engine_formatted_display.dart';
import 'package:chessever/desktop/widgets/desktop_header_icon_button.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/engine_panel.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart'
    show BoardMoveNavigationStrip, BoardToolbarButton;
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:chessever/theme/app_theme.dart';

/// Everything the active board has under it while other boards share the
/// screen: its moves on one line, the engine on one line, and the few
/// controls. The full analysis panel opens from the last button.
class MultiBoardStrip extends StatelessWidget {
  const MultiBoardStrip({
    super.key,
    required this.game,
    required this.pointer,
    required this.onJump,
    required this.fen,
    required this.engineAllowed,
    required this.onFirst,
    required this.onPrevious,
    required this.onNext,
    required this.onLast,
    required this.onFlip,
    required this.hasUnseenLiveMove,
    this.mainlineOnly = false,
    this.onPlayPause,
    this.isPlaying = false,
    this.more,
  });

  /// Raw PGN: the moves as played, without the lines branching off.
  final bool mainlineOnly;

  /// What the strip takes from the board above it. On a low window its buttons
  /// stay small, so that the board does not.
  static double heightOf(BuildContext context) =>
      _large(context) ? _lines + 56 + 8 : _lines + 44 + 8;

  static bool _large(BuildContext context) =>
      MediaQuery.sizeOf(context).height >= 680;

  /// The moves and the engine, one line each.
  static const double _lines = 40 + 34;

  final ChessGame game;
  final ChessMovePointer pointer;
  final ValueChanged<ChessMovePointer> onJump;

  /// The position the engine line reads.
  final String fen;
  final bool engineAllowed;

  /// Null where there is nothing to go to.
  final VoidCallback? onFirst;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onLast;
  final VoidCallback onFlip;
  final bool hasUnseenLiveMove;
  final VoidCallback? onPlayPause;
  final bool isPlaying;

  /// The board's own menu, as a button this wide; null for a small one.
  final Widget Function(double? width)? more;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: heightOf(context),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          children: [
            SizedBox(
              height: 40,
              child: MovesOnOneLine(
                mainlineOnly: mainlineOnly,
                game: game,
                pointer: pointer,
                onJump: onJump,
              ),
            ),
            SizedBox(
              height: 34,
              child: _EngineOnOneLine(fen: fen, allowed: engineAllowed),
            ),
            Expanded(
              child: _large(context) ? _largeControls() : _smallControls(),
            ),
          ],
        ),
      ),
    ),
  );

  /// The same row the board has under its notation when it is alone.
  Widget _largeControls() => Padding(
    padding: const EdgeInsets.all(8),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth < 380 ? 38.0 : 46.0;
        return Row(
          spacing: 6,
          children: [
            Expanded(
              child: BoardMoveNavigationStrip(
                beside: true,
                canGoBack: onFirst != null,
                canGoForward: onLast != null,
                canStepForward: onNext != null,
                onFirst: () => onFirst?.call(),
                onPrevious: () => onPrevious?.call(),
                onNext: () => onNext?.call(),
                onLast: () => onLast?.call(),
                onPlayPause: onPlayPause,
                isPlaying: isPlaying,
                hasUnseenLiveMove: hasUnseenLiveMove,
              ),
            ),
            _ShowVideoButton(width: width),
            BoardToolbarButton(
              icon: Icons.flip_camera_android_rounded,
              tooltip: 'Flip board',
              onTap: onFlip,
              width: width,
            ),
            if (more case final more?) more(width),
            _AnalysisButton(
              builder:
                  (label, open, toggle) => BoardToolbarButton(
                    icon: Icons.menu_book_outlined,
                    tooltip: label,
                    selected: open,
                    onTap: toggle,
                    width: width,
                  ),
            ),
          ],
        );
      },
    ),
  );

  Widget _smallControls() {
    Widget button(
      IconData icon,
      String message,
      VoidCallback? onPress, {
      bool selected = false,
    }) => DesktopHeaderIconButton(
      icon: icon,
      message: message,
      unboxed: true,
      selected: selected,
      disabled: onPress == null,
      onPress: onPress,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        spacing: 6,
        children: [
          button(Icons.first_page_rounded, 'First move', onFirst),
          button(Icons.chevron_left_rounded, 'Previous move', onPrevious),
          button(Icons.chevron_right_rounded, 'Next move', onNext),
          button(
            Icons.last_page_rounded,
            hasUnseenLiveMove
                ? 'New move: go to the live position'
                : 'Last move',
            onLast,
            selected: hasUnseenLiveMove,
          ),
          // On a very narrow board these give way, never the button that
          // closes the full analysis.
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Row(
                spacing: 6,
                children: [
                  const _ShowVideoButton(),
                  button(
                    Icons.flip_camera_android_rounded,
                    'Flip board',
                    onFlip,
                  ),
                  if (more case final more?) more(null),
                ],
              ),
            ),
          ),
          _AnalysisButton(
            builder:
                (label, open, toggle) => button(
                  Icons.menu_book_rounded,
                  label,
                  toggle,
                  selected: open,
                ),
          ),
        ],
      ),
    );
  }
}

/// Opens and closes the full analysis panel.
class _AnalysisButton extends ConsumerWidget {
  const _AnalysisButton({required this.builder});

  final Widget Function(String label, bool open, VoidCallback toggle) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(multiBoardToolsOpenProvider);
    return builder(
      open ? 'Close full analysis' : 'Moves, engine and explorer',
      open,
      () => ref.read(multiBoardToolsOpenProvider.notifier).state = !open,
    );
  }
}

/// Brings the stream back after it was closed. Not there while it shows, or
/// when the event has none.
class _ShowVideoButton extends ConsumerWidget {
  const _ShowVideoButton({this.width});

  /// Null for a small one.
  final double? width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final show = ref.watch(sideVideoShowProvider);
    if (show == null) return const SizedBox.shrink();
    if (width case final width?) {
      return BoardToolbarButton(
        icon: Icons.videocam_outlined,
        tooltip: 'Show video',
        onTap: show,
        width: width,
      );
    }
    return DesktopHeaderIconButton(
      icon: Icons.videocam_outlined,
      message: 'Show video',
      unboxed: true,
      onPress: show,
    );
  }
}

/// A game's moves on a single line that scrolls sideways. The current move
/// stays in view; variations stand in brackets where they branch off.
class MovesOnOneLine extends StatefulWidget {
  const MovesOnOneLine({
    super.key,
    required this.game,
    required this.pointer,
    required this.onJump,
    this.mainlineOnly = false,
  });

  final ChessGame game;
  final ChessMovePointer pointer;
  final ValueChanged<ChessMovePointer> onJump;
  final bool mainlineOnly;

  @override
  State<MovesOnOneLine> createState() => _MovesOnOneLineState();
}

typedef _MoveToken =
    ({String text, String? key, ChessMovePointer? pointer, bool variation});

class _MovesOnOneLineState extends State<MovesOnOneLine> {
  final _controller = DesktopScrollController();
  late final _currentKey = ValueNotifier<String>(_key(widget.pointer));
  final _edges = ValueNotifier<({bool before, bool after})>((
    before: false,
    after: true,
  ));
  final Map<String, BuildContext> _moveContexts = <String, BuildContext>{};
  late List<_MoveToken> _tokens = _tokensOf(
    widget.game,
    mainlineOnly: widget.mainlineOnly,
  );
  DateTime? _lastRevealAt;
  bool _revealScheduled = false;
  bool _pendingAnimate = false;

  // Cached moves row: stepping with arrow keys updates only [_currentKey],
  // so Flutter skips diffing all move widgets when the game has not changed.
  List<_MoveToken>? _cachedTokens;
  Color? _cachedSecondary;
  Widget? _cachedLine;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncEdges);
    _reveal(animate: false);
  }

  @override
  void didUpdateWidget(MovesOnOneLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed =
        !identical(oldWidget.game, widget.game) ||
        oldWidget.mainlineOnly != widget.mainlineOnly;
    if (changed) {
      _tokens = _tokensOf(widget.game, mainlineOnly: widget.mainlineOnly);
      _cachedLine = null;
    }
    final nextKey = _key(widget.pointer);
    final moved = _currentKey.value != nextKey;
    if (moved) _currentKey.value = nextKey;
    if (changed || moved) {
      final now = DateTime.now();
      // Held arrow keys step faster than the scroll easing lasts: jump so the
      // strip tracks the cursor immediately instead of running 120 Hz easing
      // across every step.
      final rapid =
          _lastRevealAt != null &&
          now.difference(_lastRevealAt!) < const Duration(milliseconds: 120);
      _lastRevealAt = now;
      _reveal(animate: !changed && !rapid);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_syncEdges);
    _controller.dispose();
    _currentKey.dispose();
    _edges.dispose();
    _moveContexts.clear();
    super.dispose();
  }

  static String _key(ChessMovePointer pointer) => pointer.join('.');

  void _handleJump(ChessMovePointer pointer) => widget.onJump(pointer);

  void _attachMove(String key, BuildContext moveContext) {
    _moveContexts[key] = moveContext;
  }

  void _detachMove(String key, BuildContext moveContext) {
    if (identical(_moveContexts[key], moveContext)) {
      _moveContexts.remove(key);
    }
  }

  void _syncEdges() {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    final known = position.hasContentDimensions;
    final next = (
      before: known && position.pixels > 1,
      after: !known || position.pixels < position.maxScrollExtent - 1,
    );
    if (_edges.value != next) _edges.value = next;
  }

  static List<_MoveToken> _tokensOf(
    ChessGame game, {
    required bool mainlineOnly,
  }) {
    final tokens = <_MoveToken>[];
    void walk(ChessLine line, ChessMovePointer prefix, int depth) {
      var numbered = false;
      for (var i = 0; i < line.length; i++) {
        final move = line[i];
        final white = move.turn == ChessColor.white;
        final number =
            white
                ? '${move.num}. '
                : numbered
                ? ''
                : '${move.num}... ';
        final pointer = <int>[...prefix, i];
        tokens.add((
          text: '$number${move.san}',
          key: _key(pointer),
          pointer: pointer,
          variation: depth > 0,
        ));
        numbered = true;
        final variations = move.variations;
        if (variations == null || mainlineOnly) continue;
        for (var v = 0; v < variations.length; v++) {
          if (variations[v].isEmpty) continue;
          tokens.add((text: '(', key: null, pointer: null, variation: true));
          walk(variations[v], <int>[...pointer, v], depth + 1);
          tokens.add((text: ')', key: null, pointer: null, variation: true));
          numbered = false;
        }
      }
    }

    walk(game.mainline, const <int>[], 0);
    return tokens;
  }

  void _reveal({bool animate = true}) {
    _pendingAnimate = animate;
    if (_revealScheduled) return;
    _revealScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _revealScheduled = false;
      if (!mounted || !_controller.hasClients) return;
      _syncEdges();
      final duration =
          _pendingAnimate ? const Duration(milliseconds: 140) : Duration.zero;
      final target = _moveContexts[_currentKey.value];
      if (target != null && target.mounted) {
        unawaited(
          Scrollable.ensureVisible(
            target,
            alignment: .5,
            duration: duration,
            curve: Curves.easeOutCubic,
          ),
        );
      } else if (widget.pointer.isEmpty) {
        _controller.jumpTo(0);
      }
    });
  }

  double? _width;

  bool _onMetrics(ScrollMetricsNotification notification) {
    _syncEdges();
    final width = notification.metrics.viewportDimension;
    if (_width != null && _width != width) _reveal(animate: false);
    _width = width;
    return false;
  }

  /// An ordinary mouse wheel moves the line too, not only a sideways swipe.
  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_controller.hasClients) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      final delta = (event as PointerScrollEvent).scrollDelta;
      final by = delta.dx.abs() > delta.dy.abs() ? delta.dx : delta.dy;
      final position = _controller.position;
      _controller.jumpTo(
        (position.pixels + by).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
    });
  }

  Widget _buildLine(Color secondary) {
    if (_cachedLine != null &&
        identical(_cachedTokens, _tokens) &&
        _cachedSecondary == secondary) {
      return _cachedLine!;
    }
    _cachedTokens = _tokens;
    _cachedSecondary = secondary;
    // A panel opening beside the board narrows the line: the current move
    // stays in view then too.
    return _cachedLine = NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetrics,
      child: SingleChildScrollView(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            for (final token in _tokens)
              if (token.pointer case final pointer?)
                _Move(
                  tokenKey: token.key!,
                  currentKey: _currentKey,
                  text: token.text,
                  variation: token.variation,
                  pointer: pointer,
                  onJump: _handleJump,
                  onAttach: _attachMove,
                  onDetach: _detachMove,
                )
              else
                Text(
                  token.text,
                  style: TextStyle(color: secondary, fontSize: 13),
                ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    if (_tokens.isEmpty) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Text(
            'No moves yet',
            style: TextStyle(color: colors.secondary, fontSize: 13),
          ),
        ),
      );
    }
    final panel = colors.panel;
    final clear = panel.withValues(alpha: 0);
    return RepaintBoundary(
      child: Listener(
        onPointerSignal: _onSignal,
        // Edge overlays fade the line into the panel colour without a
        // ShaderMask saveLayer or dstIn shader compile on scroll.
        child: Stack(
          fit: StackFit.expand,
          children: [
            _buildLine(colors.secondary),
            ValueListenableBuilder<({bool before, bool after})>(
              valueListenable: _edges,
              builder:
                  (context, edges, _) => Stack(
                    fit: StackFit.expand,
                    children: [
                      if (edges.before)
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: 28,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [panel, clear],
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (edges.after)
                        Positioned(
                          right: 0,
                          top: 0,
                          bottom: 0,
                          width: 28,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [clear, panel],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Move extends StatefulWidget {
  const _Move({
    required this.tokenKey,
    required this.currentKey,
    required this.text,
    required this.variation,
    required this.pointer,
    required this.onJump,
    required this.onAttach,
    required this.onDetach,
  });

  final String tokenKey;
  final ValueNotifier<String> currentKey;
  final String text;
  final bool variation;
  final ChessMovePointer pointer;
  final ValueChanged<ChessMovePointer> onJump;
  final void Function(String key, BuildContext context) onAttach;
  final void Function(String key, BuildContext context) onDetach;

  @override
  State<_Move> createState() => _MoveState();
}

class _MoveState extends State<_Move> {
  bool _hovered = false;
  late bool _current = widget.currentKey.value == widget.tokenKey;

  @override
  void initState() {
    super.initState();
    widget.currentKey.addListener(_onCurrentChanged);
    widget.onAttach(widget.tokenKey, context);
  }

  @override
  void didUpdateWidget(_Move oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.currentKey, widget.currentKey)) {
      oldWidget.currentKey.removeListener(_onCurrentChanged);
      widget.currentKey.addListener(_onCurrentChanged);
    }
    if (oldWidget.tokenKey != widget.tokenKey) {
      oldWidget.onDetach(oldWidget.tokenKey, context);
      widget.onAttach(widget.tokenKey, context);
    }
    _current = widget.currentKey.value == widget.tokenKey;
  }

  @override
  void dispose() {
    widget.currentKey.removeListener(_onCurrentChanged);
    widget.onDetach(widget.tokenKey, context);
    super.dispose();
  }

  void _onCurrentChanged() {
    final next = widget.currentKey.value == widget.tokenKey;
    if (next != _current) setState(() => _current = next);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onJump(widget.pointer),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color:
                _current
                    ? colors.accent.withValues(alpha: .28)
                    : _hovered
                    ? colors.hover
                    : null,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            widget.text,
            maxLines: 1,
            style: TextStyle(
              color:
                  widget.variation && !_current
                      ? colors.secondary
                      : colors.foreground,
              fontSize: 13.5,
              height: 1.2,
              fontWeight: widget.variation ? FontWeight.w500 : FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

/// Evaluation, the best line cut off at its end, and the engine's switch.
class _EngineOnOneLine extends ConsumerStatefulWidget {
  const _EngineOnOneLine({required this.fen, required this.allowed});

  final String fen;
  final bool allowed;

  @override
  ConsumerState<_EngineOnOneLine> createState() => _EngineOnOneLineState();
}

class _EngineOnOneLineState extends ConsumerState<_EngineOnOneLine> {
  final _display = EngineFormattedDisplay(
    formatSan: formatEnginePvSanForDisplay,
  );

  @override
  void dispose() {
    _display.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final on =
        !ref.watch(
          boardAnalysisPreferencesProvider.select((prefs) => prefs.paused),
        );
    final lines = ref.watch(
      boardAnalysisPreferencesProvider.select(
        (prefs) => prefs.stockfishAnalysis,
      ),
    );
    final active = on && lines && widget.allowed && widget.fen.isNotEmpty;
    final current =
        active
            ? ref.watch(boardEvalProvider(widget.fen))
            : const BoardEvalState(pvs: [], isEvaluating: false, depth: 0);
    return Padding(
      padding: const EdgeInsets.only(left: 14, right: 8),
      child: ListenableBuilder(
        listenable: _display,
        builder: (context, _) {
          final reading = _display.update(widget.fen, current, enabled: active);
          final line = _display.snapshot?.sanLines.firstOrNull;
          final text =
              !on
                  ? 'Engine is off'
                  : !lines
                  ? 'Engine lines are off'
                  : line != null
                  ? line.join(' ')
                  : reading.statusText ?? (active ? 'Searching…' : '');
          return Row(
            children: [
              if (on && line != null) ...[
                Text(
                  formatEngineScore(reading.evaluation, reading.mate),
                  style: TextStyle(
                    color: colors.accent,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  text,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.secondary,
                    fontSize: 13,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              EngineQuickToggle(enabled: on, master: true),
            ],
          );
        },
      ),
    );
  }
}
