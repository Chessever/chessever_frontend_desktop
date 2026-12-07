import 'package:flutter/material.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';

/// Compact move-navigation cluster shown directly under the chessboard.
///
/// The buttons intentionally share one quiet visual treatment: game jumps,
/// move jumps, autoplay, and flip-board should read as one native Chess Ever
/// control strip rather than a copied media-player row with a special primary
/// play button.
///
/// Keyboard controls (← → / Home End / F) are wired at the pane root via
/// `Shortcuts`/`Actions`, not on this widget — the bar is purely visual.
class MoveNavigationBar extends StatelessWidget {
  const MoveNavigationBar({
    super.key,
    required this.canGoBack,
    required this.canGoForward,
    this.canStepForward,
    required this.onFirst,
    required this.onPrevious,
    required this.onNext,
    required this.onLast,
    this.onFlipBoard,
    this.showFlipBoard = true,
    this.onPlayPause,
    this.onPreviousGame,
    this.onNextGame,
    this.isPlaying = false,
    this.moveLabel,
    this.hasUnseenLiveMove = false,
    this.firstMoveShortcutLabel,
    this.previousMoveShortcutLabel,
    this.nextMoveShortcutLabel,
    this.lastMoveShortcutLabel,
    this.autoReplayShortcutLabel,
    this.flipBoardShortcutLabel,
    this.previousGameShortcutLabel,
    this.nextGameShortcutLabel,
    this.compact = false,
  });

  final bool canGoBack;
  final bool canGoForward;

  /// Manual-next capability only. Last move and autoplay retain [canGoForward].
  final bool? canStepForward;
  final VoidCallback onFirst;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onLast;
  final VoidCallback? onFlipBoard;
  final bool showFlipBoard;
  final VoidCallback? onPlayPause;
  final VoidCallback? onPreviousGame;
  final VoidCallback? onNextGame;
  final bool isPlaying;

  /// Optional label shown above the cluster — typically "23. Nf3" or
  /// "12 / 47" so the user can see where they are in the game.
  final String? moveLabel;

  /// When true, draws a small blinking red dot on the top-right corner
  /// of the "Last move" button — used during live broadcasts to signal
  /// a fresh tick landed while the user is exploring an earlier ply.
  /// Rendered as an overlay so showing/hiding the dot does not change
  /// the bar's bounds and the board height stays fixed.
  final bool hasUnseenLiveMove;

  final String? firstMoveShortcutLabel;
  final String? previousMoveShortcutLabel;
  final String? nextMoveShortcutLabel;
  final String? lastMoveShortcutLabel;
  final String? autoReplayShortcutLabel;
  final String? flipBoardShortcutLabel;
  final String? previousGameShortcutLabel;
  final String? nextGameShortcutLabel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 44.0 : _kButtonSize;
    Widget button(
      IconData icon,
      String label,
      String? shortcut,
      bool enabled,
      VoidCallback onTap,
    ) => _NavButton(
      icon: icon,
      tooltip: _tooltipWithShortcut(label, compact ? null : shortcut),
      enabled: enabled,
      onTap: onTap,
      size: size,
      compact: compact,
    );

    final first = button(
      Icons.first_page_rounded,
      'First move',
      firstMoveShortcutLabel,
      canGoBack,
      onFirst,
    );
    final previous = button(
      Icons.chevron_left_rounded,
      'Previous move',
      previousMoveShortcutLabel,
      canGoBack,
      onPrevious,
    );
    final playPause = onPlayPause;
    final autoplay =
        playPause == null
            ? null
            : button(
              isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              isPlaying ? 'Pause autoplay' : 'Autoplay',
              autoReplayShortcutLabel,
              canGoForward || isPlaying,
              playPause,
            );
    final next = button(
      Icons.chevron_right_rounded,
      'Next move',
      nextMoveShortcutLabel,
      canStepForward ?? canGoForward,
      onNext,
    );
    final last = _LastMoveButton(
      enabled: canGoForward,
      onTap: onLast,
      showLiveDot: hasUnseenLiveMove,
      shortcutLabel: compact ? null : lastMoveShortcutLabel,
      size: size,
      compact: compact,
    );
    final flipBoard = onFlipBoard;
    final flip =
        !showFlipBoard || flipBoard == null
            ? null
            : button(
              Icons.flip_camera_android_rounded,
              'Flip board',
              flipBoardShortcutLabel,
              true,
              flipBoard,
            );

    return Container(
      padding:
          compact
              ? const EdgeInsets.fromLTRB(8, 0, 8, 8)
              : const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: const BoxDecoration(color: kBackgroundColor),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (moveLabel != null && moveLabel!.isNotEmpty) ...[
            Text(
              moveLabel!,
              style: const TextStyle(
                color: kWhiteColor70,
                fontSize: 12,
                fontWeight: FontWeight.w500,
                fontFeatures: [FontFeature.tabularFigures()],
                letterSpacing: 0.2,
              ),
            ),
            SizedBox(height: compact ? 4 : 8),
          ],
          if (compact)
            LayoutBuilder(
              builder: (context, constraints) {
                final controls = [
                  first,
                  previous,
                  if (autoplay != null) autoplay,
                  next,
                  last,
                  if (flip != null) flip,
                ];
                if (constraints.maxWidth < controls.length * size) {
                  return Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: controls,
                  );
                }
                return Row(
                  children: [
                    for (final control in controls)
                      Expanded(child: Center(child: control)),
                  ],
                );
              },
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 8,
              children: [
                if (onPreviousGame case final previousGame?)
                  button(
                    Icons.keyboard_double_arrow_left_rounded,
                    'Previous game',
                    previousGameShortcutLabel,
                    true,
                    previousGame,
                  ),
                first,
                previous,
                if (autoplay != null) autoplay,
                next,
                last,
                if (onNextGame case final nextGame?)
                  button(
                    Icons.keyboard_double_arrow_right_rounded,
                    'Next game',
                    nextGameShortcutLabel,
                    true,
                    nextGame,
                  ),
                if (flip != null)
                  Padding(padding: const EdgeInsets.only(left: 8), child: flip),
              ],
            ),
        ],
      ),
    );
  }
}

const double _kButtonSize = 40;

/// Last-move nav button with an optional blinking red dot overlay used to
/// announce a new broadcast tick. The dot is positioned absolutely on the
/// button's top-right corner so toggling [showLiveDot] never changes the
/// surrounding layout.
class _LastMoveButton extends StatefulWidget {
  const _LastMoveButton({
    required this.enabled,
    required this.onTap,
    required this.showLiveDot,
    this.shortcutLabel,
    required this.size,
    required this.compact,
  });

  final bool enabled;
  final VoidCallback onTap;
  final bool showLiveDot;
  final String? shortcutLabel;
  final double size;
  final bool compact;

  @override
  State<_LastMoveButton> createState() => _LastMoveButtonState();
}

class _LastMoveButtonState extends State<_LastMoveButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _blink;

  @override
  void initState() {
    super.initState();
    _blink = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    if (widget.showLiveDot) _blink.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _LastMoveButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showLiveDot == widget.showLiveDot) return;
    if (widget.showLiveDot) {
      _blink.repeat(reverse: true);
    } else {
      _blink
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: _NavButton(
              icon: Icons.last_page_rounded,
              tooltip: _tooltipWithShortcut(
                widget.showLiveDot ? 'New move — jump to live' : 'Last move',
                widget.shortcutLabel,
              ),
              enabled: widget.enabled,
              onTap: widget.onTap,
              size: widget.size,
              compact: widget.compact,
            ),
          ),
          if (widget.showLiveDot)
            Positioned(
              top: -2,
              right: -2,
              // Own layer: the endless blink repaints only this dot, not
              // the whole navigation bar around it, every frame.
              child: RepaintBoundary(
                child: IgnorePointer(
                  child: FadeTransition(
                    opacity: Tween<double>(begin: 0.35, end: 1.0).animate(
                      CurvedAnimation(parent: _blink, curve: Curves.easeInOut),
                    ),
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5484D),
                        shape: BoxShape.circle,
                        border: Border.all(color: kBackgroundColor, width: 1.5),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(
                              0xFFE5484D,
                            ).withValues(alpha: 0.6),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NavButton extends StatefulWidget {
  const _NavButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
    required this.size,
    required this.compact,
  });

  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;
  final double size;
  final bool compact;

  @override
  State<_NavButton> createState() => _NavButtonState();
}

class _NavButtonState extends State<_NavButton> {
  bool _hovered = false;
  bool _pressed = false;

  // Fills fade from the same hue at zero alpha so the blend never passes
  // through a darker grey.
  static final Color _fillRest = kBlack2Color.withValues(alpha: 0);
  static final Color _borderHover = kPrimaryColor.withValues(alpha: 0.4);

  @override
  Widget build(BuildContext context) {
    final disabled = !widget.enabled;
    final iconSize = widget.size * 0.50;

    final button = DesktopTooltip(
      message: widget.tooltip,
      child: ClickCursor(
        enabled: !disabled,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit:
              (_) => setState(() {
                _hovered = false;
                _pressed = false;
              }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: disabled ? null : (_) => setState(() => _pressed = true),
            onTapUp: disabled ? null : (_) => setState(() => _pressed = false),
            onTapCancel:
                disabled ? null : () => setState(() => _pressed = false),
            onTap: disabled ? null : widget.onTap,
            // One quiet button language for every control, including
            // Play/Pause. Fill, border, icon colour and the scale nudge all
            // derive from two springs (hover h, press p) instead of a 90 ms
            // linear fill fade beside an instant icon swap and a separate
            // 240 ms scale spring, which read as flicker.
            child: SingleMotionBuilder(
              value: (!disabled && _hovered) ? 1.0 : 0.0,
              motion: DesktopMotion.hover,
              builder: (context, hv, _) {
                return SingleMotionBuilder(
                  value: (!disabled && _pressed) ? 1.0 : 0.0,
                  motion: DesktopMotion.tap,
                  builder: (context, pv, _) {
                    final h = hv.clamp(0.0, 1.0);
                    final p = pv.clamp(0.0, 1.0);
                    final Color bg;
                    final Color border;
                    final Color iconColor;
                    final double scale;
                    if (disabled) {
                      bg = Colors.transparent;
                      border = Colors.transparent;
                      iconColor = kLightGreyColor;
                      scale = 1.0;
                    } else {
                      bg =
                          Color.lerp(
                            Color.lerp(_fillRest, kBlack2Color, h),
                            kBlack3Color,
                            p,
                          )!;
                      border = Color.lerp(kDividerColor, _borderHover, h)!;
                      iconColor = Color.lerp(kWhiteColor70, kWhiteColor, h)!;
                      // Rest 1.0, hover 1.012, pressed 0.97.
                      scale =
                          widget.compact
                              ? 1 - 0.03 * pv
                              : 1 + 0.012 * hv - 0.042 * pv;
                    }
                    return MotionScale(
                      scale: scale,
                      alignment: Alignment.center,
                      child: Container(
                        width: widget.size,
                        height: widget.size,
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: border),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          widget.icon,
                          size: iconSize,
                          color: iconColor,
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
    return Semantics(
      label: widget.tooltip,
      button: true,
      enabled: !disabled,
      child: button,
    );
  }
}

String _tooltipWithShortcut(String label, String? shortcutLabel) {
  final shortcut = shortcutLabel?.trim();
  if (shortcut == null || shortcut.isEmpty) return label;
  return '$label ($shortcut)';
}
