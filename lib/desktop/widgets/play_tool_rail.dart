import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/state/play_help_modules.dart';
import 'package:chessever/desktop/state/play_help_style.dart';
import 'package:chessever/desktop/state/toby_enabled.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/play_help_trigger.dart';
import 'package:chessever/desktop/widgets/scroll_edge_arrows.dart';
import 'package:chessever/theme/app_theme.dart';

/// Width of the tool rail beside the play board, its padding included.
const double kPlayToolRailWidth = 48;

const double _buttonSize = 40;

/// An off tool: quiet, but clear of the rail's fill.
const Color _offColor = Color(0xFF85858A);
const double _groupGap = 14;

final _playThreatButtonPointers = Expando<bool>();

/// Whether [event] went down on the Play rail's Show Threat toggle itself.
/// The Play page dismisses threats on any other left click, so the toggle
/// button keeps its own press handling.
bool playThreatButtonHandled(PointerDownEvent event) =>
    _playThreatButtonPointers[event.original ?? event] == true;

void _markPlayThreatButtonPointer(PointerDownEvent event) {
  _playThreatButtonPointers[event.original ?? event] = true;
}

/// One help toggle in the rail: its label, its key and how it reads and
/// writes the saved choice.
@immutable
class _HelpToggle {
  const _HelpToggle({
    required this.label,
    required this.icon,
    required this.action,
    required this.isOn,
    required this.turn,
  });

  final String label;
  final IconData icon;
  final BoardActionKey action;
  final bool Function(PlayHelpModules modules) isOn;
  final PlayHelpModules Function(PlayHelpModules modules, bool on) turn;
}

List<_HelpToggle> _helpToggles({required bool tobyOn}) => [
  _HelpToggle(
    label: 'Engine lines',
    icon: Icons.subject_rounded,
    action: BoardActionKey.playHelpEngineLines,
    isOn: (m) => m.engineLines,
    turn: (m, on) => m.copyWith(engineLines: on),
  ),
  _HelpToggle(
    label: 'Eval bar',
    icon: Icons.align_vertical_bottom_rounded,
    action: BoardActionKey.playHelpEvalBar,
    isOn: (m) => m.evalBar,
    turn: (m, on) => m.copyWith(evalBar: on),
  ),
  _HelpToggle(
    label: 'Stockfish arrows',
    icon: Icons.north_east_rounded,
    action: BoardActionKey.playHelpArrows,
    isOn: (m) => m.arrows == PlayHelpArrows.stockfish,
    turn:
        (m, on) => m.copyWith(
          arrows: on ? PlayHelpArrows.stockfish : PlayHelpArrows.off,
        ),
  ),
  if (tobyOn) ...[
    _HelpToggle(
      label: 'Toby Predicts',
      icon: Icons.psychology_alt_rounded,
      action: BoardActionKey.playHelpTobyPredictions,
      isOn: (m) => m.tobyPredictions,
      turn: (m, on) => m.copyWith(tobyPredictions: on),
    ),
    _HelpToggle(
      label: 'Toby bar',
      icon: Icons.stacked_bar_chart_rounded,
      action: BoardActionKey.playHelpTobyBar,
      isOn: (m) => m.tobyBar,
      turn: (m, on) => m.copyWith(tobyBar: on),
    ),
    _HelpToggle(
      label: 'Toby arrows',
      icon: Icons.moving_rounded,
      action: BoardActionKey.playHelpArrows,
      isOn: (m) => m.arrows == PlayHelpArrows.toby,
      turn:
          (m, on) =>
              m.copyWith(arrows: on ? PlayHelpArrows.toby : PlayHelpArrows.off),
    ),
  ],
  _HelpToggle(
    label: 'Move marks',
    icon: Icons.priority_high_rounded,
    action: BoardActionKey.playHelpMoveMarks,
    isOn: (m) => m.moveMarks,
    turn: (m, on) => m.copyWith(moveMarks: on),
  ),
  _HelpToggle(
    label: 'Opening explorer',
    icon: Icons.menu_book_rounded,
    action: BoardActionKey.playHelpExplorer,
    isOn: (m) => m.explorer,
    turn: (m, on) => m.copyWith(explorer: on),
  ),
  _HelpToggle(
    label: 'Eval on my arrows',
    icon: Icons.gesture_rounded,
    action: BoardActionKey.playHelpArrowEvals,
    isOn: (m) => m.arrowEvals,
    turn: (m, on) => m.copyWith(arrowEvals: on),
  ),
];

/// The game's tools in one column beside the board: every help module as
/// an icon that lights while it is on, the threat, the peek or hint control
/// when the help is held back, the help style, and [footer] (the game's
/// own actions) at the foot. Every choice is saved, so the next game starts
/// with the same tools on.
class PlayToolRail extends ConsumerWidget {
  const PlayToolRail({
    required this.tabId,
    required this.height,
    required this.showThreat,
    this.footer = const <Widget>[],
    super.key,
  }) : compact = false;

  const PlayToolRail.compact({
    required this.tabId,
    required this.showThreat,
    this.footer = const <Widget>[],
    super.key,
  }) : compact = true,
       height = null;

  final String tabId;
  final bool compact;

  /// The rail spans the board square.
  final double? height;

  /// The threat toggle, while the game is being played.
  final bool showThreat;

  /// Pinned to the foot of the rail.
  final List<Widget> footer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final modules = ref.watch(playHelpModulesProvider);
    final notifier = ref.read(playHelpModulesProvider.notifier);
    final tobyOn = ref.watch(tobyEnabledProvider);
    final shortcuts = watchPlayShortcuts(ref);
    final threat = ref.watch(playThreatShownProvider);
    final heldBack = showThreat && playHelpIsHeldBack(ref, tabId);

    String withKey(String text, BoardActionKey action) {
      final key = shortcuts.chordsFor(action).firstOrNull?.label;
      return key == null ? text : '$text ($key)';
    }

    final tools = <Widget>[
      for (final toggle in _helpToggles(tobyOn: tobyOn))
        PlayRailButton(
          icon: toggle.icon,
          label: compact ? toggle.label : null,
          active: toggle.isOn(modules),
          tooltip: withKey(
            toggle.isOn(modules)
                ? '${toggle.label}: on'
                : '${toggle.label}: off',
            toggle.action,
          ),
          onPress:
              () => notifier.set(toggle.turn(modules, !toggle.isOn(modules))),
        ),
    ];

    final game = <Widget>[
      if (showThreat)
        Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _markPlayThreatButtonPointer,
          child: PlayRailButton(
            icon: Icons.crisis_alert_rounded,
            label: compact ? 'Show threat' : null,
            active: threat,
            tooltip: withKey(
              threat
                  ? 'Threat shown on your turn'
                  : 'Show what your opponent threatens',
              BoardActionKey.showThreat,
            ),
            onPress: () => ref.read(playThreatShownProvider.notifier).toggle(),
          ),
        ),
      if (heldBack && !compact) PlayHelpTrigger(tabId: tabId, vertical: true),
      _HelpStyleButton(tabId: tabId, inGame: showThreat, compact: compact),
    ];

    if (compact) {
      return FTheme(
        data: context.chessColors.forui,
        child: SingleChildScrollView(
          primary: false,
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Wrap(spacing: 8, runSpacing: 6, children: [...footer, ...game]),
              Wrap(spacing: 8, runSpacing: 6, children: tools),
            ],
          ),
        ),
      );
    }

    List<Widget> spaced(List<Widget> items) => [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0) const SizedBox(height: 4),
        items[i],
      ],
    ];

    return FTheme(
      data: context.chessColors.forui,
      child: Container(
        width: kPlayToolRailWidth,
        height: height,
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.chessColors.divider),
        ),
        child: LayoutBuilder(
          builder:
              (context, constraints) => ScrollEdgeArrows(
                background: context.chessColors.panel,
                borderRadius: BorderRadius.circular(11),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight - 8,
                    ),
                    child: IntrinsicHeight(
                      child: Column(
                        children: [
                          ...spaced(tools),
                          const SizedBox(height: _groupGap),
                          ...spaced(game),
                          if (footer.isNotEmpty) ...[
                            const Spacer(),
                            const SizedBox(height: _groupGap),
                            ...spaced(footer),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
        ),
      ),
    );
  }
}

enum PlayRailTone { neutral, danger }

/// A square icon button in the tool rail. Lit (accent icon on a faint
/// accent fill) while [active]; grey otherwise. It never moves on hover:
/// the fill and the icon's colour change.
class PlayRailButton extends StatelessWidget {
  const PlayRailButton({
    required this.icon,
    required this.tooltip,
    required this.onPress,
    this.label,
    this.active = false,
    this.tone = PlayRailTone.neutral,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPress;
  final bool active;
  final PlayRailTone tone;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final danger = tone == PlayRailTone.danger;
    final label = this.label;
    return DesktopTooltip(
      message: tooltip,
      // Out to the right, into the gap: never over the pieces.
      tipAnchor: Alignment.centerLeft,
      childAnchor: Alignment.centerRight,
      child: ClickCursor(
        enabled: onPress != null,
        child: FTappable(
          style: (style) => style.copyWith(motion: (_) => FTappableMotion.none),
          semanticsLabel: tooltip,
          selected: active,
          onPress: onPress,
          builder: (context, states, _) {
            final hovered = states.contains(WidgetState.hovered);
            final focused = states.contains(WidgetState.focused);
            final pressed = states.contains(WidgetState.pressed);
            final Color fg;
            final Color fill;
            final Color edge;
            if (danger) {
              fg =
                  hovered
                      ? context.chessColors.error
                      : context.chessColors.error.withValues(alpha: 0.75);
              fill =
                  hovered
                      ? context.chessColors.error.withValues(
                        alpha: pressed ? 0.16 : 0.10,
                      )
                      : Colors.transparent;
              edge = Colors.transparent;
            } else if (active) {
              fg = context.chessColors.accent;
              fill = context.chessColors.accent.withValues(
                alpha: hovered ? 0.16 : 0.10,
              );
              edge = context.chessColors.accent.withValues(alpha: 0.35);
            } else {
              fg =
                  hovered
                      ? context.chessColors.foreground
                      : (label == null
                          ? _offColor
                          : context.chessColors.secondary);
              fill = hovered ? context.chessColors.hover : Colors.transparent;
              edge = Colors.transparent;
            }
            return AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              width: label == null ? _buttonSize : null,
              height: label == null ? _buttonSize : 44,
              alignment: label == null ? Alignment.center : null,
              padding:
                  label == null
                      ? null
                      : const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color:
                      focused
                          ? context.chessColors.accent.withValues(alpha: 0.55)
                          : edge,
                ),
              ),
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: fg),
                duration: const Duration(milliseconds: 140),
                builder: (context, color, _) {
                  final glyph = Icon(icon, size: 19, color: color);
                  if (label == null) return glyph;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      glyph,
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: color,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

/// How the help reaches the player (always, peek, hints), opened from the
/// rail. Lit while the help is held back (peek or hints).
class _HelpStyleButton extends ConsumerStatefulWidget {
  const _HelpStyleButton({
    required this.tabId,
    required this.inGame,
    required this.compact,
  });

  final String tabId;
  final bool compact;

  /// While a game is played, a style changed now says it starts next game.
  final bool inGame;

  @override
  ConsumerState<_HelpStyleButton> createState() => _HelpStyleButtonState();
}

class _HelpStyleButtonState extends ConsumerState<_HelpStyleButton>
    with SingleTickerProviderStateMixin {
  late final FPopoverController _controller = FPopoverController(vsync: this);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final level = ref.watch(playHelpStyleProvider.select((s) => s.level));
    final changedMidGame =
        widget.inGame &&
        ref.watch(playHelpUsageProvider(widget.tabId).select((u) => u.level)) !=
            level;
    return FPopover(
      controller: _controller,
      popoverAnchor: widget.compact ? Alignment.topCenter : Alignment.topLeft,
      childAnchor: widget.compact ? Alignment.bottomCenter : Alignment.topRight,
      popoverBuilder:
          (context, _) => Container(
            width:
                widget.compact
                    ? math.min(300, MediaQuery.sizeOf(context).width - 24)
                    : 300,
            padding: const EdgeInsets.all(16),
            color: context.chessColors.panel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (changedMidGame) ...[
                  Text(
                    'Your new help style starts with your next game.',
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                const PlayHelpStylePicker(),
              ],
            ),
          ),
      child: PlayRailButton(
        icon: Icons.tune_rounded,
        label: widget.compact ? 'Help style' : null,
        active: level != PlayHelpLevel.always,
        tooltip: 'Help style: ${level.label}',
        onPress: _controller.toggle,
      ),
    );
  }
}
