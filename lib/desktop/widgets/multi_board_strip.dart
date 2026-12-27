import 'dart:async';
import 'dart:math' as math;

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
    this.more,
  });

  /// Raw PGN: the moves as played, without the lines branching off.
  final bool mainlineOnly;

  /// What the strip takes from the board above it.
  static const double height = 126;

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

  /// The board's own menu.
  final Widget? more;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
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
            SizedBox(height: 44, child: _controls()),
          ],
        ),
      ),
    ),
  );

  Widget _controls() {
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
                  if (more case final more?) more,
                ],
              ),
            ),
          ),
          Consumer(
            builder: (context, ref, _) {
              final open = ref.watch(multiBoardToolsOpenProvider);
              return button(
                Icons.menu_book_rounded,
                open ? 'Close full analysis' : 'Moves, engine and explorer',
                () =>
                    ref.read(multiBoardToolsOpenProvider.notifier).state =
                        !open,
                selected: open,
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Brings the stream back after it was closed. Not there while it shows, or
/// when the event has none.
class _ShowVideoButton extends ConsumerWidget {
  const _ShowVideoButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final show = ref.watch(sideVideoShowProvider);
    if (show == null) return const SizedBox.shrink();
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

typedef _MoveToken = ({String text, ChessMovePointer? pointer, bool variation});

class _MovesOnOneLineState extends State<MovesOnOneLine> {
  final _controller = DesktopScrollController();
  final _current = GlobalKey();
  late List<_MoveToken> _tokens = _tokensOf(
    widget.game,
    mainlineOnly: widget.mainlineOnly,
  );

  @override
  void initState() {
    super.initState();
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
    }
    if (changed || _key(oldWidget.pointer) != _key(widget.pointer)) _reveal();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static String _key(ChessMovePointer pointer) => pointer.join('.');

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
          pointer: pointer,
          variation: depth > 0,
        ));
        numbered = true;
        final variations = move.variations;
        if (variations == null || mainlineOnly) continue;
        for (var v = 0; v < variations.length; v++) {
          if (variations[v].isEmpty) continue;
          tokens.add((text: '(', pointer: null, variation: true));
          walk(variations[v], <int>[...pointer, v], depth + 1);
          tokens.add((text: ')', pointer: null, variation: true));
          numbered = false;
        }
      }
    }

    walk(game.mainline, const <int>[], 0);
    return tokens;
  }

  void _reveal({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final duration =
          animate ? const Duration(milliseconds: 140) : Duration.zero;
      final target = _current.currentContext;
      if (target != null) {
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
    final current = _key(widget.pointer);
    return Listener(
      onPointerSignal: _onSignal,
      // The line fades where it goes on, so no move is cut through a letter.
      child: ListenableBuilder(
        listenable: _controller,
        builder: (context, line) {
          final position = _controller.hasClients ? _controller.position : null;
          final known = position != null && position.hasContentDimensions;
          final before = known && position.pixels > 1;
          final after =
              !known || position.pixels < position.maxScrollExtent - 1;
          const solid = Color(0xFF000000);
          const clear = Color(0x00000000);
          return ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) {
              final edge = math.min(.5, 28 / math.max(1, bounds.width));
              return LinearGradient(
                stops: [0, edge, 1 - edge, 1],
                colors: [
                  before ? clear : solid,
                  solid,
                  solid,
                  after ? clear : solid,
                ],
              ).createShader(bounds);
            },
            child: line,
          );
        },
        // A panel opening beside the board narrows the line: the current move
        // stays in view then too.
        child: NotificationListener<ScrollMetricsNotification>(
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
                      key: _key(pointer) == current ? _current : null,
                      text: token.text,
                      variation: token.variation,
                      current: _key(pointer) == current,
                      onPress: () => widget.onJump(pointer),
                    )
                  else
                    Text(
                      token.text,
                      style: TextStyle(color: colors.secondary, fontSize: 13),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Move extends StatefulWidget {
  const _Move({
    super.key,
    required this.text,
    required this.variation,
    required this.current,
    required this.onPress,
  });

  final String text;
  final bool variation;
  final bool current;
  final VoidCallback onPress;

  @override
  State<_Move> createState() => _MoveState();
}

class _MoveState extends State<_Move> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPress,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color:
                widget.current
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
                  widget.variation && !widget.current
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
