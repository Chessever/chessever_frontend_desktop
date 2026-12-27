import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/chat/chat_api.dart';
import 'package:chessever/desktop/state/botvinnik_dock.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_dock.dart'
    show botvinnikDockVisibleProvider;
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_mark.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/theme/app_theme.dart';

/// Whether the bottom-right floating Botvinnik launcher should show.
///
/// Shown across scrollable desktop/web surfaces whenever Botvinnik is enabled
/// and its floating chat drawer is closed. Hidden on game board screens
/// ([TabKind.board] and active [TabKind.play] games), where the bottom-right
/// corner holds board controls and the page does not scroll.
bool shouldShowBotvinnikFloatingButton({
  required bool botvinnikEnabled,
  required bool dockOpen,
  required bool boardFocus,
  required TabKind? activeTabKind,
  required bool activeTabInPlayGame,
}) {
  if (!botvinnikEnabled || dockOpen || boardFocus) return false;
  if (activeTabKind == TabKind.board) return false;
  if (activeTabKind == TabKind.play && activeTabInPlayGame) return false;
  return true;
}

/// The tab whose page the reader is moving down through. The launcher steps
/// aside there, so it never stands on the scores, clocks and links that pass
/// under its corner, and returns as soon as they scroll back up.
final _launcherAsideForTabProvider = StateProvider<String?>((ref) => null);

/// Reports the page's scrolling to the launcher.
bool trackBotvinnikLauncherScroll(
  WidgetRef ref,
  ScrollUpdateNotification notification, {
  required String? tabId,
}) {
  final delta = notification.scrollDelta ?? 0;
  if (delta == 0 || notification.metrics.axis != Axis.vertical) return false;
  // A layout that moves the page itself may not change another widget.
  if (SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks) {
    return false;
  }
  final aside = delta > 0 ? tabId : null;
  if (ref.read(_launcherAsideForTabProvider) != aside) {
    ref.read(_launcherAsideForTabProvider.notifier).state = aside;
  }
  return false;
}

/// Hosts the bottom-right floating Botvinnik launcher inside the shell's
/// workspace [Stack].
class BotvinnikFloatingLauncherHost extends ConsumerWidget {
  const BotvinnikFloatingLauncherHost({
    super.key,
    required this.tabId,
    required this.activeTabKind,
    required this.activeTabInPlayGame,
    required this.boardFocus,
  });

  final String? tabId;
  final TabKind? activeTabKind;
  final bool activeTabInPlayGame;
  final bool boardFocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final botvinnikEnabled =
        ChatApi.buildEnabled &&
        (ref.watch(botvinnikEnabledProvider).valueOrNull ?? true);
    final dockOpen = ref.watch(botvinnikDockVisibleProvider);
    final visible = shouldShowBotvinnikFloatingButton(
      botvinnikEnabled: botvinnikEnabled,
      dockOpen: dockOpen,
      boardFocus: boardFocus,
      activeTabKind: activeTabKind,
      activeTabInPlayGame: activeTabInPlayGame,
    );
    if (!visible) return const SizedBox.shrink();
    final aside =
        tabId != null && ref.watch(_launcherAsideForTabProvider) == tabId;
    return IgnorePointer(
      ignoring: aside,
      child: AnimatedOpacity(
        opacity: aside ? 0 : 1,
        duration:
            MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : DesktopMotion.feedbackDuration,
        child: BotvinnikFloatingButton(onPress: () => toggleBotvinnikDock(ref)),
      ),
    );
  }
}

/// Circular bottom-right floating launcher for the Botvinnik chat drawer,
/// matching the website launcher's accent-ringed Botvinnik mark.
class BotvinnikFloatingButton extends StatefulWidget {
  const BotvinnikFloatingButton({
    super.key,
    required this.onPress,
    this.size = 48,
  });

  final VoidCallback onPress;
  final double size;

  static const Key buttonKey = ValueKey('botvinnik-floating-button');

  @override
  State<BotvinnikFloatingButton> createState() =>
      _BotvinnikFloatingButtonState();
}

class _BotvinnikFloatingButtonState extends State<BotvinnikFloatingButton>
    with DeferredPointerStateMixin<BotvinnikFloatingButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return DesktopTooltip(
      message: 'Ask Botvinnik',
      child: Semantics(
        button: true,
        label: 'Open Botvinnik chess assistant',
        child: CursorAware(
          mode: CursorMode.hover,
          child: MouseRegion(
            onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
            onExit:
                (_) => setStateAfterPointerEvent(() {
                  _hovered = false;
                  _pressed = false;
                }),
            child: GestureDetector(
              key: BotvinnikFloatingButton.buttonKey,
              behavior: HitTestBehavior.opaque,
              onTap: widget.onPress,
              onTapDown:
                  (_) => setStateAfterPointerEvent(() => _pressed = true),
              onTapUp: (_) => setStateAfterPointerEvent(() => _pressed = false),
              onTapCancel:
                  () => setStateAfterPointerEvent(() => _pressed = false),
              child: SingleMotionBuilder(
                value: _pressed ? -0.5 : (_hovered ? 1.0 : 0.0),
                motion: DesktopMotion.hover,
                builder: (context, value, child) {
                  final hoverT = value.clamp(0.0, 1.0);
                  final scale = _pressed ? 0.95 : (1.0 + hoverT * 0.04);
                  return Transform.scale(
                    scale: scale,
                    child: Container(
                      width: widget.size,
                      height: widget.size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color.lerp(
                          context.chessColors.panel.withValues(alpha: 0.94),
                          context.chessColors.hover,
                          hoverT,
                        ),
                        border: Border.all(
                          color:
                              Color.lerp(
                                context.chessColors.accent.withValues(
                                  alpha: 0.55,
                                ),
                                context.chessColors.accent,
                                hoverT,
                              )!,
                          width: 1.25,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: 0.38 + hoverT * 0.14,
                            ),
                            blurRadius: 18 + hoverT * 6,
                            offset: Offset(0, 6 + hoverT * 2),
                          ),
                        ],
                      ),
                      alignment: Alignment.center,
                      child: child,
                    ),
                  );
                },
                child: BotvinnikMark(size: widget.size * 0.68),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
