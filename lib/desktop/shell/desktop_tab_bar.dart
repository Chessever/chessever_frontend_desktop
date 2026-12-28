import 'package:chessever/desktop/widgets/drag_escape.dart';
import 'package:chessever/web/web_analytics.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';
import 'package:chessever/web/shims/window_manager.dart';

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/services/board_unsaved_analysis_guard.dart';
import 'package:chessever/desktop/shell/desktop_chrome_metrics.dart';
import 'package:chessever/desktop/shell/desktop_nav_icons.dart';
import 'package:chessever/desktop/site_pages/site_page_state.dart';
import 'package:chessever/desktop/shell/desktop_sidebar.dart';
import 'package:chessever/desktop/services/desktop_board_window_service.dart';
import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/desktop/services/stream_sound.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/shell/board_split_workspace.dart';
import 'package:chessever/desktop/state/board_focus_mode.dart';
import 'package:chessever/desktop/state/board_split_view.dart';
import 'package:chessever/desktop/state/board_tab_fen.dart';
import 'package:chessever/desktop/state/board_tab_sound_mute.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/tab_stream_sound.dart';
import 'package:chessever/desktop/state/web_arrival.dart';
import 'package:chessever/desktop/state/consultation_pairs_provider.dart';
import 'package:chessever/desktop/widgets/consultation_pair_name.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/board_unsaved_analysis_dialog.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/desktop_update_chip.dart';
import 'package:chessever/desktop/widgets/desktop_window_frame.dart';
import 'package:chessever/desktop/widgets/game_tab_drag_payload.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/utils/consultation_pairs.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever/desktop/widgets/desktop_eval_midpoint.dart';
import 'package:chessever/screens/chessboard/widgets/player_first_row_detail_widget.dart'
    show PlayerView;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show GameStatus;
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';
import 'package:chessever/utils/host_platform.dart';
import '../widgets/motion_translate.dart';

/// Chrome-style tab bar that sits between the top bar and the content area.
///
/// Each open document/view is a [DesktopTab] in `desktopTabsProvider`.
///
/// Mouse semantics match Chrome:
///  - Left-click activates a tab
///  - Middle-click closes a closable tab
///  - Right-click opens a context menu (Close / Close others / Close right / Close all)
///  - Drag a tab horizontally to reorder it
///
/// The whole strip also accepts [GameTabDragPayload] drops — a user can
/// drag a game card off any pane and drop it here to spawn a Board tab
/// focused on that game. While a payload hovers the strip, the chrome
/// brightens and a chip-shaped placeholder is rendered at the tail to
/// telegraph the landing slot.
class DesktopTabBar extends ConsumerStatefulWidget {
  const DesktopTabBar({
    super.key,
    this.showSidebarToggle = false,
    this.sidebarAutoCollapsed = false,
    this.onToggleSidebar,
    this.readOnlyPresentation = false,
    this.showHistoryControls = !kIsWeb,
  });

  final bool showSidebarToggle;
  final bool sidebarAutoCollapsed;
  final VoidCallback? onToggleSidebar;
  final bool readOnlyPresentation;
  final bool showHistoryControls;

  @override
  ConsumerState<DesktopTabBar> createState() => _DesktopTabBarState();
}

class _DesktopTabBarState extends ConsumerState<DesktopTabBar>
    with DeferredPointerStateMixin<DesktopTabBar> {
  String? _hoverLabel;
  bool _closeConfirmationOpen = false;

  // Last built tab strip and the inputs it was built from.
  Widget? _tabStrip;
  List<DesktopTab>? _tabStripTabs;
  Object? _tabStripActiveId;
  double? _tabStripListWidth;
  bool? _tabStripFillsRest;
  bool? _tabStripReadOnly;
  Map<String, double>? _tabStripWidths;
  double? _tabStripReserve;

  /// Width the strip's tab list had at the last layout.
  double? _stripAvailableWidth;

  /// Whether the mouse is over the tab list.
  bool _pointerInStrip = false;

  /// Chip widths held after a tab is closed with the mouse over the strip,
  /// so the next tab's close button slides under the cursor and repeated
  /// clicks keep closing tabs. Let go once the mouse leaves the strip.
  _TabCloseHold? _closeHold;

  // Scrolls the strip when its tabs need more room than it has: the wheel
  // moves it sideways, and the active tab is kept in view.
  final ScrollController _tabScroll = DesktopScrollController();
  String? _revealedActiveId;

  @override
  void dispose() {
    _tabScroll.dispose();
    super.dispose();
  }

  /// Scrolls the strip so [activeId]'s chip is fully visible.
  void _revealActiveTab(
    List<DesktopTab> tabs,
    String? activeId,
    Map<String, double> widths,
  ) {
    if (activeId == null ||
        !_tabScroll.hasClients ||
        !tabs.any((tab) => tab.id == activeId)) {
      return;
    }
    var start = 6.0;
    for (final tab in tabs) {
      if (tab.id == activeId) break;
      start += widths[tab.id] ?? 0;
    }
    final end = start + (widths[activeId] ?? 0);
    final position = _tabScroll.position;
    final viewStart = position.pixels;
    final viewEnd = viewStart + position.viewportDimension;
    double? target;
    if (start < viewStart) {
      target = start - 6;
    } else if (end > viewEnd) {
      target = end + 6 - position.viewportDimension;
    }
    if (target == null) return;
    _tabScroll.jumpTo(
      target.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }

  void _onStripPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_tabScroll.hasClients) return;
    final delta = event.scrollDelta;
    // A trackpad's sideways swipe already scrolls the list; turn a plain
    // vertical wheel into the same sideways motion.
    if (delta.dy.abs() <= delta.dx.abs()) return;
    final position = _tabScroll.position;
    if (position.maxScrollExtent <= 0) return;
    final target = (position.pixels + delta.dy).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target == position.pixels) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      event.respond(allowPlatformDefault: false);
      position.pointerScroll(delta.dy);
    });
  }

  /// [keepHistory]: the close started from the close button of a tab its
  /// own press selected, so the tab history's pick stands (see
  /// [BoardSplitNotifier.keepHistoryOnClose]). Marked only once the close
  /// really happens, after any confirmation.
  Future<void> _closeTabWithUnsavedAnalysisGuard(
    String tabId, {
    bool keepHistory = false,
  }) async {
    if (boardTabHasUnsavedAnalysis(tabId: tabId, read: ref.read)) {
      if (_closeConfirmationOpen) return;
      _closeConfirmationOpen = true;
      final confirmed = await confirmDiscardBoardAnalysis(
        context,
      ).whenComplete(() => _closeConfirmationOpen = false);
      if (!mounted || !confirmed) return;
    }
    if (keepHistory) {
      ref.read(boardSplitProvider.notifier).keepHistoryOnClose(tabId);
    }
    _holdWidthsForClose(tabId);
    ref.read(desktopTabsProvider.notifier).close(tabId);
  }

  /// Before [tabId] closes with the mouse over the strip, fixes the widths
  /// of the tabs that stay so a close button lands where the closed tab's
  /// was: the tab sliding in from the right takes the closed tab's width;
  /// when the rightmost tab closes, the strip scrolls back or the tabs to
  /// its left widen until the new last tab ends where it ended.
  void _holdWidthsForClose(String tabId) {
    final tabs = _tabStripTabs;
    final widths = _tabStripWidths;
    final available = _stripAvailableWidth;
    final index = tabs?.indexWhere((tab) => tab.id == tabId) ?? -1;
    if (!_pointerInStrip ||
        tabs == null ||
        widths == null ||
        available == null ||
        index < 0 ||
        tabs.length < 2) {
      _closeHold = null;
      return;
    }
    final closedWidth = widths[tabId] ?? 0;
    final held = <String, double>{
      for (final tab in tabs)
        if (tab.id != tabId) tab.id: widths[tab.id] ?? 0,
    };
    var contentWidth =
        widths.values.fold<double>(0, (total, width) => total + width) +
        (_tabStripReserve ?? 0);
    if (index < tabs.length - 1) {
      held[tabs[index + 1].id] = closedWidth;
    } else {
      final scrolled = _tabScroll.hasClients ? _tabScroll.position.pixels : 0.0;
      final shift = math.min(closedWidth, math.max(0.0, scrolled));
      if (shift > 0) _tabScroll.jumpTo(scrolled - shift);
      final grow = (closedWidth - shift) / held.length;
      held.updateAll((_, width) => width + grow);
      contentWidth -= shift;
    }
    _closeHold = _TabCloseHold(
      widths: held,
      contentWidth: contentWidth,
      availableWidth: available,
    );
  }

  void _setPointerInStrip(bool inside) {
    _pointerInStrip = inside;
    if (!inside && _closeHold != null) {
      setStateAfterPointerEvent(() => _closeHold = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(desktopTabsProvider);
    // Tab widths only ask which tabs hold a game, so watch that set: a live
    // move rewrites the args map without changing it.
    final gameTabIds =
        widget.readOnlyPresentation
            ? const <String>{}
            : ref
                .watch(
                  boardTabGameArgsByTabIdProvider.select(
                    (argsByTabId) => _GameTabIds(argsByTabId.keys),
                  ),
                )
                .ids;
    final notifier = ref.read(desktopTabsProvider.notifier);

    final groupState =
        widget.readOnlyPresentation
            ? const BoardSplitState()
            : ref.watch(boardSplitProvider);
    final allTabs = {for (final tab in state.tabs) tab.id: tab};
    final stripTabs = <DesktopTab>[];
    for (final tab in state.tabs) {
      final group = groupState.groupOf(tab.id);
      if (group == null) {
        stripTabs.add(tab);
      } else if (group.anchorTabId == tab.id) {
        stripTabs.add(allTabs[group.mainTabId] ?? tab);
      }
    }
    // Home is not a tab, but a strip with no tabs reads as broken: show Home
    // as its one chip until a real tab opens. A browser load still routing
    // its address shows no page yet, and neither does the strip.
    if (stripTabs.isEmpty &&
        (widget.readOnlyPresentation ||
            !ref.watch(webArrivalPendingProvider))) {
      stripTabs.add(desktopHomeStripTab);
    }

    bool canReturn(BoardTabDragPayload payload) =>
        payload.fromSide &&
        !payload.isCancelled &&
        (ref.read(visibleBoardSplitProvider)?.isWatched(payload.tabId) ??
            false);

    return DragTarget<Object>(
      onWillAcceptWithDetails: (details) {
        if (widget.readOnlyPresentation) return false;
        final label = switch (details.data) {
          GameTabDragPayload(:final label) => label,
          BoardTabDragPayload payload when canReturn(payload) => payload.label,
          _ => null,
        };
        if (label == null) return false;
        setState(() => _hoverLabel = label);
        return true;
      },
      onLeave: (_) => setState(() => _hoverLabel = null),
      onAcceptWithDetails: (details) {
        if (widget.readOnlyPresentation) return;
        setState(() => _hoverLabel = null);
        switch (details.data) {
          case GameTabDragPayload payload:
            payload.spawnAdmitted(ref, focus: true, surface: 'tab_strip_drop');
          case BoardTabDragPayload payload when canReturn(payload):
            ref.read(boardSplitProvider.notifier).remove(payload.tabId);
            // The board keeps its id and position. Reveal the restored tab
            // while keeping the current wall on screen.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || _tabStripWidths == null) return;
              _revealActiveTab(
                _tabStripTabs ?? const [],
                payload.tabId,
                _tabStripWidths!,
              );
            });
        }
      },
      builder: (context, candidate, rejected) {
        final dragging = candidate.isNotEmpty;
        return SizedBox(
          // Tall enough that a 36-px chip can sit on a 6-px shoulder with the
          // bottom seam still visible below — same proportion Chrome uses.
          // Shared with the sidebar header band so both bottom borders land
          // on the same y and form one continuous horizontal seam.
          height: kDesktopChromeBarHeight,
          child: DecoratedBox(
            decoration: BoxDecoration(
              // Brighten the strip while a payload is hovering — same
              // visual cue Chrome uses when you drag a tab onto another
              // window. Drag fill is bumped past the inactive-tab fill
              // (`kBlack3Color`) so tabs don't dissolve into the strip
              // mid-drag.
              color:
                  dragging
                      ? context.chessColors.navigationEdge
                      : context.chessColors.navigationSurface,
              border: Border(
                bottom: BorderSide(color: context.chessColors.navigationEdge),
              ),
            ),
            child: Row(
              children: [
                if (widget.showSidebarToggle && widget.onToggleSidebar != null)
                  Padding(
                    padding: const EdgeInsets.only(
                      left: kDesktopSidebarStripToggleInset,
                    ),
                    child: DesktopSidebarToggleButton(
                      expanded: false,
                      autoCollapsed: widget.sidebarAutoCollapsed,
                      onTap: widget.onToggleSidebar!,
                    ),
                  ),
                if (widget.showHistoryControls) const _TabHistoryControls(),
                Expanded(
                  child: MouseRegion(
                    onEnter: (_) => _pointerInStrip = true,
                    onHover: (_) => _pointerInStrip = true,
                    onExit: (_) => _setPointerInStrip(false),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        _stripAvailableWidth = constraints.maxWidth;
                        final hold = _closeHold;
                        final holding =
                            hold != null &&
                            hold.availableWidth == constraints.maxWidth &&
                            stripTabs.every(
                              (tab) => hold.widths.containsKey(tab.id),
                            );
                        if (!holding) _closeHold = null;
                        final widths =
                            holding
                                ? <String, double>{
                                  for (final tab in stripTabs)
                                    tab.id: hold.widths[tab.id]!,
                                }
                                : _computeTabWidths(
                                  tabs: stripTabs,
                                  gameTabIds: gameTabIds,
                                  availableWidth: constraints.maxWidth,
                                );
                        final tabsWidth = widths.values.fold<double>(
                          0,
                          (total, width) => total + width,
                        );
                        // Empty room after the last tab while widths are held,
                        // so the list never gets shorter and its scroll never
                        // jumps under the cursor.
                        final reserve =
                            holding
                                ? math.max(0.0, hold.contentWidth - tabsWidth)
                                : 0.0;
                        final desiredListWidth =
                            _tabListHorizontalPadding + tabsWidth + reserve;
                        final listWidth = math.min(
                          constraints.maxWidth,
                          desiredListWidth,
                        );
                        final fillsRest = listWidth < constraints.maxWidth;
                        // While widths are held the strip stays put; the
                        // active tab is revealed once the mouse leaves.
                        if (!holding && _revealedActiveId != state.activeId) {
                          _revealedActiveId = state.activeId;
                          final tabs = stripTabs;
                          final activeId = state.activeId;
                          // A tab pulled into the split re-selects the board it
                          // is dropped on; scrolling the strip for that could
                          // unmount the pulled chip mid-drag.
                          if (_pullingChip == null) {
                            WidgetsBinding.instance.addPostFrameCallback(
                              (_) => _revealActiveTab(tabs, activeId, widths),
                            );
                          }
                        }
                        // Window-resize frames re-run this builder even when
                        // every chip keeps its width. Returning the identical
                        // strip lets Flutter skip rebuilding the list and every
                        // chip; any real input change builds a fresh one.
                        final cachedStrip = _tabStrip;
                        if (cachedStrip != null &&
                            const ListEquality<DesktopTab>().equals(
                              _tabStripTabs,
                              stripTabs,
                            ) &&
                            _tabStripActiveId == state.activeId &&
                            _tabStripListWidth == listWidth &&
                            _tabStripFillsRest == fillsRest &&
                            _tabStripReadOnly == widget.readOnlyPresentation &&
                            _tabStripReserve == reserve &&
                            const MapEquality<String, double>().equals(
                              _tabStripWidths,
                              widths,
                            )) {
                          return cachedStrip;
                        }
                        _tabStripTabs = stripTabs;
                        _tabStripActiveId = state.activeId;
                        _tabStripListWidth = listWidth;
                        _tabStripFillsRest = fillsRest;
                        _tabStripReadOnly = widget.readOnlyPresentation;
                        _tabStripWidths = widths;
                        _tabStripReserve = reserve;
                        return _tabStrip = Row(
                          children: [
                            SizedBox(
                              width: listWidth,
                              child: Listener(
                                onPointerSignal: _onStripPointerSignal,
                                child: ReorderableListView.builder(
                                  scrollController: _tabScroll,
                                  scrollDirection: Axis.horizontal,
                                  buildDefaultDragHandles: false,
                                  padding: EdgeInsets.only(
                                    left: 6,
                                    right: 6 + reserve,
                                  ),
                                  proxyDecorator: (child, index, animation) {
                                    // While being dragged, the proxy gets a slight scale +
                                    // raised shadow so the user feels the lift.
                                    return AnimatedBuilder(
                                      animation: animation,
                                      builder: (context, _) {
                                        final t = Curves.easeOut.transform(
                                          animation.value,
                                        );
                                        return Material(
                                          color: Colors.transparent,
                                          elevation: 6 * t,
                                          shadowColor: Colors.black.withValues(
                                            alpha: 0.4,
                                          ),
                                          child: MotionScale(
                                            scale: 1 + 0.03 * t,
                                            child: child,
                                          ),
                                        );
                                      },
                                    );
                                  },
                                  // Keep legacy callback here because desktopTabsProvider.reorder
                                  // still expects Flutter's pre-removal newIndex semantics.
                                  // ignore: deprecated_member_use
                                  onReorder: (oldIndex, newIndex) {
                                    final current =
                                        ref.read(desktopTabsProvider).tabs;
                                    final groups = ref.read(boardSplitProvider);
                                    int indexOf(DesktopTab tab) {
                                      final anchor =
                                          groups.groupOf(tab.id)?.anchorTabId ??
                                          tab.id;
                                      return current.indexWhere(
                                        (item) => item.id == anchor,
                                      );
                                    }

                                    final from = indexOf(stripTabs[oldIndex]);
                                    final to =
                                        newIndex == stripTabs.length
                                            ? current.length
                                            : indexOf(stripTabs[newIndex]);
                                    notifier.reorder(from, to);
                                  },
                                  itemCount: stripTabs.length,
                                  itemBuilder: (context, i) {
                                    final tab = stripTabs[i];
                                    if (tab.id == desktopHomeTabId) {
                                      return SizedBox(
                                        key: const ValueKey(desktopHomeTabId),
                                        width: widths[tab.id],
                                        child: _TabChip(
                                          // Home holds no board, game or
                                          // engine state for the chip to read.
                                          readOnlyPresentation: true,
                                          tab: tab,
                                          active: state.isHomeVisible,
                                          onActivate: notifier.showHome,
                                          onClose: null,
                                        ),
                                      );
                                    }
                                    // Select on press, but start reordering only after
                                    // deliberate horizontal travel, never click jitter.
                                    return SizedBox(
                                      key: ValueKey(tab.id),
                                      width: widths[tab.id],
                                      child: _TabReorderStartListener(
                                        index: i,
                                        child: _TabChip(
                                          readOnlyPresentation:
                                              widget.readOnlyPresentation,
                                          tab: tab,
                                          active: tab.id == state.activeId,
                                          onActivate: () {
                                            WebEvent.tabSelect.track(
                                              WebPlacement.tabs,
                                            );
                                            notifier.pick(tab.id);
                                          },
                                          onClose:
                                              tab.closable
                                                  ? () => unawaited(
                                                    _closeTabWithUnsavedAnalysisGuard(
                                                      tab.id,
                                                    ),
                                                  )
                                                  : null,
                                          onCloseKeepingHistory:
                                              tab.closable
                                                  ? () => unawaited(
                                                    _closeTabWithUnsavedAnalysisGuard(
                                                      tab.id,
                                                      keepHistory: true,
                                                    ),
                                                  )
                                                  : null,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                            if (fillsRest)
                              Expanded(
                                child: DragToMoveArea(
                                  child: const SizedBox.expand(),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                if (_hoverLabel != null)
                  _DropPlaceholderChip(label: _hoverLabel!),
                if (!widget.readOnlyPresentation) const DesktopUpdateChip(),
                const SizedBox(width: 8),
                if (hostIsWindows || hostIsLinux)
                  const SizedBox(width: kDesktopWindowControlsWidth),
              ],
            ),
          ),
        );
      },
    );
  }
}

// Flutter's immediate mouse drag starts after only precise-pointer slop.
// A normal click can cross it and briefly replace the tab with a lifted
// proxy. Require deliberate horizontal travel while preserving real drag,
// touch slop, middle-click close and the independent vertical tear-off path.
class _TabReorderStartListener extends ReorderableDragStartListener {
  const _TabReorderStartListener({required super.child, required super.index});

  @override
  MultiDragGestureRecognizer createRecognizer() =>
      _TabReorderGestureRecognizer(debugOwner: this);
}

class _TabReorderGestureRecognizer extends MultiDragGestureRecognizer {
  _TabReorderGestureRecognizer({super.debugOwner});

  @override
  set onStart(GestureMultiDragStartCallback? start) =>
      super.onStart = start == null ? null : escapable(start);

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _TabReorderPointerState(event.position, event.kind, gestureSettings);

  @override
  String get debugDescription => 'deliberate tab reorder';
}

class _TabReorderPointerState extends MultiDragPointerState {
  _TabReorderPointerState(
    super.initialPosition,
    super.kind,
    super.gestureSettings,
  );

  GestureMultiDragStartCallback? _starter;

  bool get _hasDeliberateHorizontalTravel {
    final delta = pendingDelta!;
    final slop = math.max(8.0, computeHitSlop(kind, gestureSettings));
    return delta.dx.abs() > slop && delta.dx.abs() > delta.dy.abs();
  }

  @override
  void checkForResolutionAfterMove() {
    if (!_hasDeliberateHorizontalTravel) return;
    final starter = _starter;
    if (starter != null) {
      _starter = null;
      starter(initialPosition);
    } else {
      resolve(GestureDisposition.accepted);
    }
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) {
    // With no competing mouse recognizer the arena can accept on pointer-down.
    // Winning the arena is not drag intent: keep the tab in place until travel.
    if (_hasDeliberateHorizontalTravel) {
      starter(initialPosition);
    } else {
      _starter = starter;
    }
  }

  @override
  void dispose() {
    _starter = null;
    super.dispose();
  }
}

class _TabHistoryControls extends ConsumerWidget {
  const _TabHistoryControls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canGoBack = ref.watch(desktopTabsProvider.select((s) => s.canGoBack));
    final canGoForward = ref.watch(
      desktopTabsProvider.select((s) => s.canGoForward),
    );
    final notifier = ref.read(desktopTabsProvider.notifier);

    return Padding(
      padding: const EdgeInsets.only(left: 6, right: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _TabHistoryButton(
            key: const ValueKey('desktop-tab-back-button'),
            icon: Icons.arrow_back_rounded,
            tooltip: canGoBack ? 'Back' : 'No route back',
            onPress: canGoBack ? notifier.goBack : null,
          ),
          const SizedBox(width: 2),
          _TabHistoryButton(
            key: const ValueKey('desktop-tab-forward-button'),
            icon: Icons.arrow_forward_rounded,
            tooltip: canGoForward ? 'Forward' : 'No route forward',
            onPress: canGoForward ? notifier.goForward : null,
          ),
        ],
      ),
    );
  }
}

class _TabHistoryButton extends StatelessWidget {
  const _TabHistoryButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPress,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) {
    return FTheme(
      data: context.chessColors.forui,
      child: DesktopTooltip(
        message: tooltip,
        child: SizedBox.square(
          dimension: 40,
          child: FButton.icon(
            style: _tabHistoryButtonStyle(context),
            onPress: onPress,
            child: Icon(icon),
          ),
        ),
      ),
    );
  }
}

FBaseButtonStyle Function(FButtonStyle style) _tabHistoryButtonStyle(
  BuildContext context,
) {
  return FButtonStyle.ghost(
    (style) => style.copyWith(
      decoration: FWidgetStateMap({
        WidgetState.disabled: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        WidgetState.hovered | WidgetState.pressed: BoxDecoration(
          color: context.chessColors.navigationHover,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: context.chessColors.navigationTitle.withValues(alpha: 0.08),
          ),
        ),
        WidgetState.any: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
      }),
      iconContentStyle: (content) {
        return content.copyWith(
          padding: EdgeInsets.zero,
          iconStyle: FWidgetStateMap({
            WidgetState.disabled: IconThemeData(
              color: context.chessColors.navigationTitle.withValues(
                alpha: 0.24,
              ),
              size: 18,
            ),
            WidgetState.hovered | WidgetState.pressed: IconThemeData(
              color: context.chessColors.navigationTitle,
              size: 18,
            ),
            WidgetState.any: IconThemeData(
              color: context.chessColors.navigationLabel,
              size: 18,
            ),
          }),
        );
      },
    ),
  );
}

const double _tabListHorizontalPadding = 12;

/// Tab icons match the sidebar rows' 18 px icons.
const double _tabIconSize = 18;

/// Gap between a chip's right edge and its close button, the same for every
/// kind of tab so the button sits at one spot whichever tab slides in.
const double _closeButtonEndInset = 8;
const double _regularTabPreferredWidth = 220;
const double _regularTabMinWidth = 96;
const double _gameTabPreferredWidth = 300;
const double _gameTabMinWidth = 132;

/// The ids of tabs that hold a game, compared by content so a selector over
/// the args map only fires when a game tab opens or closes.
@immutable
class _GameTabIds {
  _GameTabIds(Iterable<String> ids) : ids = Set<String>.unmodifiable(ids);

  final Set<String> ids;

  @override
  bool operator ==(Object other) =>
      other is _GameTabIds &&
      const SetEquality<String>().equals(ids, other.ids);

  @override
  int get hashCode => const SetEquality<String>().hash(ids);
}

Map<String, double> _computeTabWidths({
  required List<DesktopTab> tabs,
  required Set<String> gameTabIds,
  required double availableWidth,
}) {
  if (tabs.isEmpty) return const <String, double>{};
  if (!availableWidth.isFinite || availableWidth <= 0) {
    return <String, double>{
      for (final tab in tabs)
        tab.id: _preferredTabWidth(gameTabIds.contains(tab.id)),
    };
  }

  final usableWidth = math.max(0.0, availableWidth - _tabListHorizontalPadding);
  var preferredTotal = 0.0;
  var minTotal = 0.0;
  final specs = <String, ({double min, double preferred})>{};
  for (final tab in tabs) {
    final isGameTab = gameTabIds.contains(tab.id);
    final spec = (
      min: isGameTab ? _gameTabMinWidth : _regularTabMinWidth,
      preferred: isGameTab ? _gameTabPreferredWidth : _regularTabPreferredWidth,
    );
    specs[tab.id] = spec;
    minTotal += spec.min;
    preferredTotal += spec.preferred;
  }

  if (preferredTotal <= usableWidth) {
    return <String, double>{
      for (final entry in specs.entries) entry.key: entry.value.preferred,
    };
  }
  if (minTotal >= usableWidth) {
    return <String, double>{
      for (final entry in specs.entries) entry.key: entry.value.min,
    };
  }

  final shrinkRatio =
      (preferredTotal - usableWidth) / math.max(1.0, preferredTotal - minTotal);
  return <String, double>{
    for (final entry in specs.entries)
      entry.key: math.max(
        entry.value.min,
        entry.value.preferred -
            ((entry.value.preferred - entry.value.min) * shrinkRatio),
      ),
  };
}

double _preferredTabWidth(bool isGameTab) =>
    isGameTab ? _gameTabPreferredWidth : _regularTabPreferredWidth;

/// Tab widths held while the mouse stays on the strip after a close.
class _TabCloseHold {
  const _TabCloseHold({
    required this.widths,
    required this.contentWidth,
    required this.availableWidth,
  });

  final Map<String, double> widths;

  /// Width of the tabs plus the empty room after them.
  final double contentWidth;

  /// The strip width the hold was made for; a resize lets it go.
  final double availableWidth;
}

/// Chip-shaped placeholder rendered after the existing tabs while a
/// [GameTabDragPayload] is hovering the strip. Tells the user "drop here
/// → this becomes a tab" without committing to the spawn until release.
class _DropPlaceholderChip extends StatelessWidget {
  const _DropPlaceholderChip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, left: 4, right: 4),
      child: Container(
        constraints: const BoxConstraints(
          minWidth: 140,
          maxWidth: 220,
          minHeight: 40,
        ),
        decoration: BoxDecoration(
          color: context.chessColors.background.withValues(alpha: 0.6),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(10),
            topRight: Radius.circular(10),
          ),
          border: Border.all(
            color: context.chessColors.accent.withValues(alpha: 0.7),
            width: 1.5,
            style: BorderStyle.solid,
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            Icon(
              Icons.add_rounded,
              size: 16,
              color: context.chessColors.accent,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabChip extends ConsumerStatefulWidget {
  const _TabChip({
    required this.tab,
    this.readOnlyPresentation = false,
    required this.active,
    required this.onActivate,
    required this.onClose,
    this.onCloseKeepingHistory,
  });

  final DesktopTab tab;
  final bool readOnlyPresentation;
  final bool active;
  final VoidCallback onActivate;
  final VoidCallback? onClose;

  /// [onClose] for a close whose successor tab history should pick even if
  /// the tab sits in a split.
  final VoidCallback? onCloseKeepingHistory;

  @override
  ConsumerState<_TabChip> createState() => _TabChipState();
}

class _TabChipState extends ConsumerState<_TabChip>
    with DeferredPointerStateMixin<_TabChip> {
  static const double _detachDragThreshold = 72;

  bool _hovered = false;
  Offset? _primaryDragStart;
  bool _detachTriggered = false;

  /// Set on a press of this Board tab when pulling it down could drop it
  /// into a split: the board that was on screen before the press (which
  /// the press then switches away from), or this tab's own visible split.
  String? _pullTargetBoardId;
  bool _pullWithinSplit = false;
  bool _pulledIntoSplit = false;

  /// Downward travel from the press to just past the chip's bottom edge:
  /// the pull starts once the pointer leaves the chip, never on a wobble.
  double _pullDistance = 24;

  void _measurePullDistance(Offset globalPress) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
    _pullDistance = math.max(12, bottom - globalPress.dy + 4);
  }

  bool get _pullAllowed => _pullTargetBoardId != null || _pullWithinSplit;

  /// Records, before the press activates this tab, what a pull could drop
  /// beside.
  void _capturePullTarget() {
    _pullTargetBoardId = null;
    _pullWithinSplit = false;
    if (widget.readOnlyPresentation ||
        widget.tab.kind != TabKind.board ||
        ref.read(boardFocusModeProvider)) {
      return;
    }
    final visibleSplit = ref.read(visibleBoardSplitProvider);
    if (visibleSplit?.contains(widget.tab.id) ?? false) {
      _pullWithinSplit = true;
      return;
    }
    final tabs = ref.read(desktopTabsProvider);
    final active = tabs.active;
    if (active != null &&
        active.kind == TabKind.board &&
        active.id != widget.tab.id &&
        tabs.tabs.any((t) => t.id == active.id)) {
      _pullTargetBoardId = active.id;
    }
  }

  /// The board held on screen for the current press, and who holds it.
  String? _heldBoardId;
  StateController<String?>? _heldController;

  /// Keeps the board that was on screen "on screen" while this press lasts:
  /// the press switches to this tab at once, and a pull brings that board
  /// straight back. Without the hold the blip would hide its Game Report
  /// and drop its live subscriptions.
  void _holdBoardForPress() {
    final target = _pullTargetBoardId;
    if (target == null) return;
    final controller = ref.read(boardPressHeldTabProvider.notifier);
    controller.state = target;
    _heldBoardId = target;
    _heldController = controller;
  }

  void _releaseHeldBoard() {
    final controller = _heldController;
    final held = _heldBoardId;
    _heldController = null;
    _heldBoardId = null;
    if (controller != null && controller.state == held) {
      controller.state = null;
    }
  }

  /// How long the board's FEN must hold still, once it is stepping, before
  /// the eval strip reads it.
  static const Duration _evalFenSettle = Duration(milliseconds: 500);
  String? _liveEvalFen;
  String? _settledEvalFen;
  Timer? _evalFenTimer;

  /// The FEN the eval strip reads. The board writes its FEN on every ply
  /// step, and each new FEN starts a cache read that can fall through to a
  /// Gamebase request. A step after a pause shows at once; while the board
  /// keeps stepping (a held arrow key) the strip waits until it settles, so
  /// a run of steps costs one read instead of one per ply.
  String? _settleEvalFen(String? fen) {
    if (fen == _liveEvalFen) return _settledEvalFen;
    _liveEvalFen = fen;
    final stepping = _evalFenTimer != null;
    _evalFenTimer?.cancel();
    // A strip with nothing to show yet takes the FEN at once.
    final settled = _settledEvalFen;
    if (!stepping || settled == null || settled.isEmpty) {
      _settledEvalFen = fen;
    }
    _evalFenTimer = Timer(_evalFenSettle, () {
      _evalFenTimer = null;
      if (!mounted || _settledEvalFen == _liveEvalFen) return;
      setState(() => _settledEvalFen = _liveEvalFen);
    });
    return _settledEvalFen;
  }

  @override
  void dispose() {
    _evalFenTimer?.cancel();
    final controller = _heldController;
    final held = _heldBoardId;
    if (identical(_pullingChip, this)) _pullingChip = null;
    // Not while the tree is being torn down.
    if (controller != null) {
      scheduleMicrotask(() {
        if (controller.state == held) controller.state = null;
      });
    }
    super.dispose();
  }

  void _onPullStarted() {
    _pulledIntoSplit = true;
    _pullingChip = this;
    // The press showed this tab; bring back the board it is being pulled
    // onto, so the drop preview sits over the board the user was viewing.
    final target = _pullTargetBoardId;
    if (target != null) {
      ref.read(desktopTabsProvider.notifier).activate(target);
    }
  }

  void _openBesideActiveBoard() {
    final activeId = ref.read(desktopTabsProvider).activeId;
    if (activeId == null) return;
    final split = ref.read(boardSplitProvider.notifier);
    final layout = split.layoutFor(activeId);
    if (!layout.hasRoom || layout.contains(widget.tab.id)) return;
    void place() {
      split.watch(targetTabId: activeId, incomingTabId: widget.tab.id);
    }

    // Showing a board beside another is Premium; without it the Premium
    // prompt opens instead, and a verified purchase finishes the move.
    final admitted = admitBoardSplit(
      ProviderScope.containerOf(context, listen: false),
      surface: 'board_split_open_beside',
      resume: DesktopAccessResume(
        run: () {
          if (mounted) place();
        },
        stillMatches:
            () =>
                mounted &&
                ref.read(desktopTabsProvider).activeId == activeId &&
                split.layoutFor(activeId) == layout,
      ),
    );
    if (admitted) place();
  }

  void _onPullEnd(DraggableDetails details) {
    _pulledIntoSplit = false;
    if (identical(_pullingChip, this)) _pullingChip = null;
    _releaseHeldBoard();
    if (details.wasAccepted || !mounted) return;
    final view = View.of(context);
    final bounds = Offset.zero & (view.physicalSize / view.devicePixelRatio);
    if (!kIsWeb && !bounds.contains(details.offset)) {
      // Let go outside the window: tear the tab off into its own window,
      // the way pulling a tab out of the strip always did.
      unawaited(_moveToNewWindow());
      return;
    }
    // Let go somewhere that is not a board: it was a click on the tab.
    widget.onActivate();
  }

  /// Whether the current press selected this tab (it was in the
  /// background when the press began).
  bool _selectedByPress = false;

  void _closeFromButton() {
    final keepHistory = widget.onCloseKeepingHistory;
    if (_selectedByPress &&
        widget.tab.kind == TabKind.board &&
        keepHistory != null) {
      keepHistory();
      return;
    }
    widget.onClose?.call();
  }

  Future<void> _moveToNewWindow() async {
    final container = ProviderScope.containerOf(context, listen: false);
    await detachBoardTabToWindow(container, widget.tab.id);
  }

  Future<void> _showContextMenu(Offset globalPos) async {
    // The Home chip has nothing to close, move or mute.
    if (widget.tab.id == desktopHomeTabId) return;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final notifier = ref.read(desktopTabsProvider.notifier);
    final tabsState = ref.read(desktopTabsProvider);
    final hasOthers = tabsState.tabs.any(
      (t) => t.id != widget.tab.id && t.closable,
    );
    final myIdx = tabsState.tabs.indexWhere((t) => t.id == widget.tab.id);
    final hasRight =
        myIdx >= 0 &&
        myIdx < tabsState.tabs.length - 1 &&
        tabsState.tabs.skip(myIdx + 1).any((t) => t.closable);
    final isBoardTab = widget.tab.kind == TabKind.board;
    // In the browser a game moves to a new browser tab, which only works for
    // games with a public address.
    final webArgs =
        kIsWeb && isBoardTab
            ? ref.read(boardTabGameArgsByTabIdProvider)[widget.tab.id]
            : null;
    final canMoveToWindow =
        isBoardTab &&
        widget.tab.closable &&
        (!kIsWeb ||
            (webArgs != null &&
                buildDesktopGameShareUrl(
                      game: webArgs.sourceGame,
                      gameId: webArgs.gameId,
                      collectionContent:
                          webArgs.accessContext?.isCollectionContent ?? false,
                    ) !=
                    null));
    final isMuted = ref.read(boardTabSoundMuteProvider).contains(widget.tab.id);
    final activeTabId = tabsState.activeId;
    final activeIsBoard = tabsState.active?.kind == TabKind.board;
    final splitState = ref.read(boardSplitProvider);
    final inSplit = splitState.groupOf(widget.tab.id) != null;
    final canOpenBeside =
        isBoardTab &&
        activeIsBoard &&
        activeTabId != null &&
        activeTabId != widget.tab.id &&
        !(splitState.groupOf(activeTabId)?.contains(widget.tab.id) ?? false) &&
        ref.read(boardSplitProvider.notifier).layoutFor(activeTabId).hasRoom;

    final picked = await showMenu<_TabAction>(
      context: context,
      color: context.chessColors.panel,
      position: RelativeRect.fromLTRB(
        globalPos.dx,
        globalPos.dy,
        overlay.size.width - globalPos.dx,
        overlay.size.height - globalPos.dy,
      ),
      items: [
        if (isBoardTab)
          PopupMenuItem<_TabAction>(
            value: _TabAction.toggleMute,
            child: _MenuRow(
              icon:
                  isMuted ? Icons.volume_up_rounded : Icons.volume_off_rounded,
              label: isMuted ? 'Unmute tab' : 'Mute tab',
            ),
          ),
        if (canOpenBeside)
          const PopupMenuItem<_TabAction>(
            value: _TabAction.openBeside,
            child: _MenuRow(
              icon: Icons.vertical_split_rounded,
              label: 'Show beside this board',
            ),
          ),
        if (inSplit)
          const PopupMenuItem<_TabAction>(
            value: _TabAction.leaveSplit,
            child: _MenuRow(
              icon: Icons.open_in_full_rounded,
              label: 'Move each board to its own tab',
            ),
          ),
        if (canMoveToWindow)
          const PopupMenuItem<_TabAction>(
            value: _TabAction.moveToWindow,
            child: _MenuRow(
              icon: Icons.open_in_browser_rounded,
              label:
                  kIsWeb
                      ? 'Move tab to new browser tab'
                      : 'Move tab to new window',
            ),
          ),
        if (widget.onClose != null)
          const PopupMenuItem<_TabAction>(
            value: _TabAction.close,
            child: _MenuRow(icon: Icons.close_rounded, label: 'Close tab'),
          ),
        if (hasOthers)
          const PopupMenuItem<_TabAction>(
            value: _TabAction.closeOthers,
            child: _MenuRow(
              icon: Icons.tab_unselected_outlined,
              label: 'Close other tabs',
            ),
          ),
        if (hasRight)
          const PopupMenuItem<_TabAction>(
            value: _TabAction.closeRight,
            child: _MenuRow(
              icon: Icons.last_page_outlined,
              label: 'Close tabs to the right',
            ),
          ),
      ],
    );
    if (picked == null) return;
    switch (picked) {
      case _TabAction.toggleMute:
        ref.read(boardTabSoundMuteProvider.notifier).toggle(widget.tab.id);
      case _TabAction.openBeside:
        _openBesideActiveBoard();
      case _TabAction.leaveSplit:
        ref.read(boardSplitProvider.notifier).separate(widget.tab.id);
      case _TabAction.moveToWindow:
        await _moveToNewWindow();
      case _TabAction.close:
        widget.onClose?.call();
      case _TabAction.closeOthers:
        notifier.closeOthers(widget.tab.id);
      case _TabAction.closeRight:
        notifier.closeToTheRight(widget.tab.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Active tab merges into the content area below — same fill as the
    // pane background so there's no visible seam. Inactive tabs sit one
    // step *above* the strip (#1A) using `kBlack3Color` (#25) so each
    // chip is a discrete shape rather than dissolving into the strip;
    // hover lifts another step to `kDividerColor` (#2C).
    // A board shown in the visible split but not focused sits between the
    // two: on screen, so closer to the content fill than a background tab.
    final onScreenInSplit =
        !widget.readOnlyPresentation &&
        !widget.active &&
        widget.tab.kind == TabKind.board &&
        ref.watch(
          visibleBoardSplitProvider.select(
            (group) => group?.contains(widget.tab.id) ?? false,
          ),
        );
    final colors = context.chessColors;
    final Color color;
    if (widget.active) {
      color = colors.isLight ? colors.panel : colors.background;
    } else if (onScreenInSplit) {
      color =
          _hovered
              ? colors.navigationHover
              : colors.isLight
              ? const Color(0xFFF5FAFF)
              : _kSplitMemberTabColor;
    } else {
      color = _hovered ? colors.navigationEdge : colors.navigationHover;
    }
    final fg = colors.navigationTitle;
    final iconColor =
        widget.active && colors.isLight
            ? colors.navigationActiveInk
            : widget.active || _hovered
            ? fg
            : colors.navigationLabel;
    final sitePage =
        widget.tab.kind != TabKind.sitePage
            ? null
            : (widget.readOnlyPresentation
                    ? null
                    : ref.watch(
                      desktopSitePageByTabIdProvider.select(
                        (pages) => pages[widget.tab.id],
                      ),
                    )) ??
                sitePageForTab(widget.tab, const {});
    final siteLocation =
        widget.tab.kind != TabKind.sitePage || widget.readOnlyPresentation
            ? null
            : ref.watch(
              desktopSitePageLocationByTabIdProvider.select(
                (locations) => locations[widget.tab.id],
              ),
            );
    final icon = desktopTabIcon(
      widget.tab.kind,
      page: sitePage,
      location: siteLocation,
    );

    // Game-bearing Board tabs carry a `BoardTabGameArgs` (white/black
    // names, federations, ELOs) we can render in the chip in place of
    // the plain icon + title. The default scratch Board tab has no args
    // — falls through to the regular chip layout.
    final gameArgs =
        !widget.readOnlyPresentation && widget.tab.kind == TabKind.board
            ? ref.watch(
              boardTabGameArgsByTabIdProvider.select((m) => m[widget.tab.id]),
            )
            : null;
    final boardFen =
        !widget.readOnlyPresentation && widget.tab.kind == TabKind.board
            ? ref.watch(boardTabFenProvider.select((m) => m[widget.tab.id]))
            : null;
    final playerProfileArgs =
        !widget.readOnlyPresentation && widget.tab.kind == TabKind.playerProfile
            ? ref.watch(
              playerProfileByTabIdProvider.select((m) => m[widget.tab.id]),
            )
            : null;
    final hasGameFen =
        boardFen != null && boardFen.isNotEmpty && boardFen != _initialFen;
    final evalFen = _settleEvalFen(boardFen);
    final showGameCardEvalBar =
        !widget.readOnlyPresentation &&
        shouldShowGameCardEvalBarFromSettings(
          ref.watch(engineSettingsProviderNew),
        );
    final soundMuted =
        !widget.readOnlyPresentation &&
        widget.tab.kind == TabKind.board &&
        ref.watch(isBoardTabSoundMutedProvider(widget.tab.id));
    final stream =
        widget.readOnlyPresentation
            ? null
            : ref.watch(
              tabStreamSoundProvider.select((tabs) => tabs[widget.tab.id]),
            );
    // One speaker per tab: a playing stream's, else the muted board's.
    final Widget? speaker =
        stream != null
            ? _TabSpeaker(sound: stream.sound, onToggle: stream.toggle)
            : soundMuted && gameArgs != null
            ? const _TabSpeaker(sound: StreamSound.muted)
            : null;

    // Layout proportions:
    //   strip height: 46 px (set by DesktopTabBar)
    //   chip top shoulder: 6 px → chip itself is 40 px tall
    //   chip horizontal gap: 4 px on each side → real 8 px gap between chips
    //   inner padding: 14 px h / 8 px v so the icon + label + close button
    //   are not glued to the chip edges.
    // Tab buttons stay fixed on hover and activation; selection uses color only.
    final chip = Padding(
      padding: const EdgeInsets.only(top: 6, left: 4, right: 4),
      // Selecting happens on the raw press below, which screen readers never
      // send. Without a tap of its own the tab would answer with the only one
      // inside it: the close button's.
      child: Semantics(
        container: true,
        button: true,
        selected: widget.active,
        onTap: widget.onActivate,
        child: ClickCursor(
          child: MouseRegion(
            onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
            onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (event) {
                final btn = event.buttons;
                if (btn & kPrimaryMouseButton != 0 &&
                    _TabButtonPress.claims(event.pointer)) {
                  // A press on the close button closes the tab on release, and
                  // one on the speaker mutes it: neither may select it first,
                  // not even for a frame.
                  _primaryDragStart = null;
                  _selectedByPress = false;
                  _pullTargetBoardId = null;
                  _pullWithinSplit = false;
                } else if (btn & kPrimaryMouseButton != 0) {
                  _primaryDragStart = event.position;
                  _detachTriggered = false;
                  _pulledIntoSplit = false;
                  _selectedByPress = !widget.active;
                  _capturePullTarget();
                  _holdBoardForPress();
                  _measurePullDistance(event.position);
                  widget.onActivate();
                } else if (btn & kTertiaryButton != 0) {
                  // Middle-click — Chrome closes the tab.
                  widget.onClose?.call();
                } else if (btn & kSecondaryMouseButton != 0) {
                  _showContextMenu(event.position);
                }
              },
              onPointerMove: (event) {
                // Tearing a tab off into its own window is a desktop gesture;
                // in a browser it would only surprise.
                if (kIsWeb ||
                    _detachTriggered ||
                    _pulledIntoSplit ||
                    _pullAllowed ||
                    widget.tab.kind != TabKind.board ||
                    (event.buttons & kPrimaryMouseButton) == 0) {
                  return;
                }
                final start = _primaryDragStart;
                if (start == null) return;
                final delta = event.position - start;
                if (delta.dy < _detachDragThreshold ||
                    delta.dy.abs() <= delta.dx.abs()) {
                  return;
                }
                _detachTriggered = true;
                // A background tab torn off by its own press: the window it
                // leaves keeps the tab history's pick.
                if (_selectedByPress) {
                  ref
                      .read(boardSplitProvider.notifier)
                      .keepHistoryOnClose(widget.tab.id);
                }
                unawaited(_moveToNewWindow());
              },
              onPointerUp: (_) {
                _primaryDragStart = null;
                _releaseHeldBoard();
              },
              onPointerCancel: (_) {
                _primaryDragStart = null;
                _releaseHeldBoard();
              },
              child: Container(
                constraints: const BoxConstraints(minHeight: 40),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(10),
                    topRight: Radius.circular(10),
                  ),
                ),
                // Chip body. Game tabs stack a title row + flush-bottom
                // eval strip; everything else is a single padded row.
                // The selection mark overlays the top shoulder. It leaves the
                // title, close button and bottom evaluation strip in place.
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(10),
                        topRight: Radius.circular(10),
                      ),
                      child:
                          gameArgs != null
                              ? Column(
                                mainAxisSize: MainAxisSize.max,
                                children: [
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        12,
                                        6,
                                        _closeButtonEndInset,
                                        4,
                                      ),
                                      child: _GameTabChipContent(
                                        args: gameArgs,
                                        fg: fg,
                                        iconColor: iconColor,
                                        speaker: speaker,
                                        hasClose: widget.onClose != null,
                                      ),
                                    ),
                                  ),
                                  if (showGameCardEvalBar)
                                    // Eval strip pinned to the chip's bottom edge —
                                    // full bleed, Chrome-style indicator under the
                                    // tab title.
                                    SizedBox(
                                      height: 3,
                                      child: _HorizontalEvalBar(
                                        fen:
                                            (evalFen != null &&
                                                    evalFen.isNotEmpty)
                                                ? evalFen
                                                : (gameArgs.fenSeed ?? ''),
                                      ),
                                    ),
                                ],
                              )
                              : _RegularTabChipContent(
                                tab: widget.tab,
                                icon: icon,
                                iconColor: iconColor,
                                fg: fg,
                                boardFen: evalFen,
                                hasGameFen: hasGameFen,
                                showGameCardEvalBar: showGameCardEvalBar,
                                playerProfileArgs: playerProfileArgs,
                                speaker: speaker,
                                hasClose: widget.onClose != null,
                              ),
                    ),
                    if (widget.active)
                      Positioned(
                        top: 0,
                        left: 12,
                        right: 12,
                        height: 2,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            key: ValueKey('desktop-active-tab-accent'),
                            decoration: BoxDecoration(
                              color: context.chessColors.accent,
                              borderRadius: BorderRadius.all(
                                Radius.circular(2),
                              ),
                            ),
                          ),
                        ),
                      ),
                    // One spot for the close button on every kind of tab,
                    // centered on the whole chip, so closing tab after tab
                    // never asks the cursor to move.
                    if (widget.onClose != null)
                      Positioned(
                        right: _closeButtonEndInset,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: _CloseButton(
                            label: 'Close ${widget.tab.title}',
                            onTap: _closeFromButton,
                          ),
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
    if (widget.readOnlyPresentation || widget.tab.kind != TabKind.board) {
      return chip;
    }
    // Pulling a Board tab down drops it beside the board being viewed. The
    // press decides whether there is such a board; without one the pull
    // keeps tearing the tab off into its own window.
    return BoardTabDragSource(
      payload: BoardTabDragPayload(
        tabId: widget.tab.id,
        label: widget.tab.title,
      ),
      pullDownOnly: true,
      canStart: () => _pullAllowed,
      pullDistance: () => _pullDistance,
      onDragStarted: _onPullStarted,
      onDragEnd: _onPullEnd,
      child: chip,
    );
  }
}

/// Title row for a Board tab bound to a specific game. Both sides read
/// flag, title, name, with equal gaps around the score between them; the
/// names ellipsize and the close button pins to the far right. The
/// eval indicator lives on the chip's bottom edge (rendered by the
/// parent), not in this row, so the names get the full title width.
///
/// ┌──── 🇳🇴 GM Carlsen – 🇺🇸 GM Nakamura   × ──┐
/// │ ████████████░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░ │  ← parent renders eval strip
/// └────────────────────────────────────────────┘
class _GameTabChipContent extends StatelessWidget {
  const _GameTabChipContent({
    required this.args,
    required this.fg,
    required this.iconColor,
    required this.speaker,
    required this.hasClose,
  });

  final BoardTabGameArgs args;
  final Color fg;
  final Color iconColor;
  final Widget? speaker;

  /// Keeps room on the right for the chip's close button.
  final bool hasClose;

  /// The surname a narrow tab shows ([desktopPlayerSurname]): "Carlsen,
  /// Magnus", "Gukesh D" and "Pranesh M" give Carlsen, Gukesh and Pranesh.
  static String _lastName(String name) => desktopPlayerSurname(name);

  /// Normalise "Last, First" to "First Last" for wide-tab display.
  /// PGN names use either convention; show the natural form when room.
  static String _fullName(String name) {
    final n = name.trim();
    if (n.isEmpty) return '';
    if (n.contains(',')) {
      final parts = n.split(',');
      if (parts.length >= 2) {
        final last = parts[0].trim();
        final first = parts.sublist(1).join(',').trim();
        if (first.isEmpty) return last;
        return '$first $last';
      }
    }
    return n;
  }

  @override
  Widget build(BuildContext context) {
    // Only a ChessEver broadcast game can have consultation pairs; every
    // other tab builds exactly as before, with no provider read.
    final tourId = consultationPairsTourIdFor(args.sourceGame);
    if (tourId == null) return _content(context, null, null);
    return Consumer(
      builder: (context, ref, _) {
        final pairs = watchConsultationPairs(ref, tourId);
        return _content(
          context,
          pairs.lookup(args.whiteName),
          pairs.lookup(args.blackName),
        );
      },
    );
  }

  /// A side that is a consultation pair shows each member in the plain
  /// side's place: short names ("Sarin & Ilfeld") on a narrow tab, and from
  /// the same widths a plain side gains them, each member's own flag, title
  /// and full name.
  Widget _content(
    BuildContext context,
    ConsultationPair? whitePair,
    ConsultationPair? blackPair,
  ) {
    final result = args.sourceGame?.gameStatus;
    final hasResult =
        result != null &&
        result != GameStatus.ongoing &&
        result != GameStatus.unknown;
    bool pairHasTitle(ConsultationPair pair) =>
        pair.members.any((member) => member.title != null);
    bool pairHasFlag(ConsultationPair pair) => pair.members.any(
      (member) => member.fed != null || (member.fideId ?? 0) > 0,
    );
    final whiteHasTitle =
        whitePair == null
            ? args.whiteTitle.trim().isNotEmpty
            : pairHasTitle(whitePair);
    final blackHasTitle =
        blackPair == null
            ? args.blackTitle.trim().isNotEmpty
            : pairHasTitle(blackPair);
    final whiteHasFlag =
        whitePair == null
            ? (args.whiteFederation.isNotEmpty || (args.whiteFideId ?? 0) > 0)
            : pairHasFlag(whitePair);
    final blackHasFlag =
        blackPair == null
            ? (args.blackFederation.isNotEmpty || (args.blackFideId ?? 0) > 0)
            : pairHasFlag(blackPair);

    final nameStyle = TextStyle(
      color: fg,
      fontSize: 13,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.1,
      height: 1.2,
    );
    final dividerStyle = TextStyle(
      color: fg.withValues(alpha: 0.45),
      fontSize: 11,
      fontWeight: FontWeight.w500,
      height: 1.2,
    );
    final titleStyle = TextStyle(
      color: context.chessColors.accent,
      fontSize: 10.5,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.3,
      height: 1.2,
    );
    final resultStyle = TextStyle(
      color: fg,
      fontSize: 11,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.3,
      height: 1.2,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final hasNamedSides =
            args.whiteName.trim().isNotEmpty ||
            args.blackName.trim().isNotEmpty;
        // Width tiers — each gate unlocks more metadata so the chip
        // packs tightly at any size and uses extra room when given it.
        final showFlags = w >= 150 && (whiteHasFlag || blackHasFlag);
        final showResult = hasResult && w >= 170;
        final showTitles = w >= 210 && (whiteHasTitle || blackHasTitle);
        final useFullNames = w >= 280;
        final rightInset = hasClose ? 22.0 : 0.0;

        if (!hasNamedSides || args.eventPlayerScope != null) {
          final label = args.label.trim().isEmpty ? 'Board' : args.label.trim();
          final content = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (w >= 100) ...[
                Icon(
                  desktopTabIcon(TabKind.board),
                  size: _tabIconSize,
                  color: iconColor,
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: nameStyle,
                ),
              ),
            ],
          );

          return _TabTitleWithSpeaker(
            speaker: speaker,
            endInset: rightInset,
            child: content,
          );
        }

        final whiteText =
            whitePair?.shortLabel ??
            (useFullNames
                ? _fullName(args.whiteName)
                : _lastName(args.whiteName));
        final blackText =
            blackPair?.shortLabel ??
            (useFullNames
                ? _fullName(args.blackName)
                : _lastName(args.blackName));

        final centerSeparator =
            showResult
                ? _ResultChip(text: result.displayText, style: resultStyle)
                : (w >= 130
                    ? Text('–', style: dividerStyle)
                    : const SizedBox(width: 4));

        // A pair side: its members, each with the flag and title a plain
        // side shows at this width. Where both members' short names would
        // not stay whole, the flags go first, then the titles; with
        // neither, the bare short label a narrow tab has always shown.
        Widget pairSide(ConsultationPair pair, {required bool alignEnd}) {
          final withFlags = showFlags && pairHasFlag(pair);
          final withTitles = showTitles && pairHasTitle(pair);
          const flagSize = ConsultationPairFlagSize(width: 18, height: 12);
          return LayoutBuilder(
            builder: (context, constraints) {
              var flags = withFlags;
              var titles = withTitles;
              for (final (tryFlags, tryTitles) in <(bool, bool)>[
                (withFlags, withTitles),
                (false, withTitles),
                (false, false),
              ]) {
                flags = tryFlags;
                titles = tryTitles;
                if (DesktopConsultationPairName.fitsShortNames(
                  context,
                  pair: pair,
                  style: nameStyle,
                  titleStyle: titles ? titleStyle : null,
                  flag: flags ? flagSize : null,
                  maxWidth: constraints.maxWidth,
                )) {
                  break;
                }
              }
              if (!flags && !titles && !useFullNames) {
                return Text(
                  pair.shortLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: nameStyle,
                );
              }
              return DesktopConsultationPairName(
                pair: pair,
                style: nameStyle,
                titleStyle: titles ? titleStyle : null,
                flag: flags ? flagSize : null,
                full: useFullNames,
                alignEnd: alignEnd,
              );
            },
          );
        }

        final whiteSide = <Widget>[
          if (whitePair != null)
            Flexible(child: pairSide(whitePair, alignEnd: true))
          else ...[
            if (showFlags && whiteHasFlag)
              BackfilledFederationFlag(
                federation: args.whiteFederation,
                fideId: args.whiteFideId,
                width: 18,
                height: 12,
                borderRadius: BorderRadius.circular(2),
                gapAfter: 6,
              ),
            if (showTitles && whiteHasTitle) ...[
              Text(args.whiteTitle, style: titleStyle),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                whiteText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: nameStyle,
              ),
            ),
          ],
        ];

        final blackSide = <Widget>[
          if (blackPair != null)
            Flexible(child: pairSide(blackPair, alignEnd: false))
          else ...[
            if (showFlags && blackHasFlag)
              BackfilledFederationFlag(
                federation: args.blackFederation,
                fideId: args.blackFideId,
                width: 18,
                height: 12,
                borderRadius: BorderRadius.circular(2),
                gapAfter: 6,
              ),
            if (showTitles && blackHasTitle) ...[
              Text(args.blackTitle, style: titleStyle),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                blackText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: nameStyle,
              ),
            ),
          ],
        ];

        final content = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ...whiteSide,
            const SizedBox(width: 6),
            centerSeparator,
            const SizedBox(width: 6),
            ...blackSide,
          ],
        );

        return _TabTitleWithSpeaker(
          speaker: speaker,
          endInset: rightInset,
          child: content,
        );
      },
    );
  }
}

/// A game tab's title with room for its speaker at the start. The title stays
/// centered where it is without one; only a title too long for that moves
/// over or shortens.
class _TabTitleWithSpeaker extends StatelessWidget {
  const _TabTitleWithSpeaker({
    required this.speaker,
    required this.endInset,
    required this.child,
  });

  final Widget? speaker;
  final double endInset;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // The speaker reaches into the tab's own margin: a little, and nearly
      // all the way on a narrow tab, whose names need the room.
      final narrow = constraints.maxWidth < 150;
      final overhang = narrow ? 10.0 : 6.0;
      final room = _TabSpeaker.width - overhang + (narrow ? 1 : 4);
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: ClipRect(
              child: CustomSingleChildLayout(
                delegate: _CenteredTitle(
                  start: speaker == null ? 0 : room,
                  end: endInset,
                ),
                child: child,
              ),
            ),
          ),
          if (speaker case final speaker?)
            Positioned(left: -overhang, top: 0, bottom: 0, child: speaker),
        ],
      );
    },
  );
}

class _CenteredTitle extends SingleChildLayoutDelegate {
  const _CenteredTitle({required this.start, required this.end});

  final double start;
  final double end;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.max(0, constraints.maxWidth - start - end),
        maxHeight: constraints.maxHeight,
      );

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
    math.max(start, (size.width - end - child.width) / 2),
    (size.height - child.height) / 2,
  );

  @override
  bool shouldRelayout(_CenteredTitle old) =>
      start != old.start || end != old.end;
}

/// Small badge for finished game results (1-0 / ½-½ / 0-1). Sits in the
/// chip's center as a fixed-width anchor so the white/black name halves
/// pack symmetrically around it instead of hugging the chip edges.
class _ResultChip extends StatelessWidget {
  const _ResultChip({required this.text, required this.style});
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: context.chessColors.hover.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: style),
    );
  }
}

/// Title row for a regular (non-game) tab. Centers icon + title (and
/// optional vertical eval bar for scratch boards holding a position),
/// overlays the close button on the right. Centering avoids the void
/// gap between a short title and a right-anchored close button on wide
/// chips while still ellipsizing cleanly under pressure.
class _RegularTabChipContent extends StatelessWidget {
  const _RegularTabChipContent({
    required this.tab,
    required this.icon,
    required this.iconColor,
    required this.fg,
    required this.boardFen,
    required this.hasGameFen,
    required this.showGameCardEvalBar,
    required this.playerProfileArgs,
    required this.speaker,
    required this.hasClose,
  });

  final DesktopTab tab;
  final IconData icon;
  final Color iconColor;
  final Color fg;
  final String? boardFen;
  final bool hasGameFen;
  final bool showGameCardEvalBar;
  final PlayerProfileArgs? playerProfileArgs;

  /// Stands in for the tab's icon, so the title stays where it is.
  final Widget? speaker;

  /// Keeps room on the right for the chip's close button.
  final bool hasClose;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final closeInset = hasClose ? 30.0 : 12.0;

        final titleStyle = TextStyle(
          color: fg,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          height: 1.2,
        );
        final profileArgs = playerProfileArgs;
        if (profileArgs != null) {
          final playerTitle = profileArgs.title?.trim() ?? '';
          final federation = profileArgs.federation?.trim() ?? '';
          final hasFideId =
              profileArgs.fideId != null && profileArgs.fideId! > 0;
          final lastName = _GameTabChipContent._lastName(
            profileArgs.playerName,
          );
          final profileContent = Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.max,
            children: [
              if (federation.isNotEmpty || hasFideId) ...[
                BackfilledFederationFlag(
                  federation: federation,
                  fideId: profileArgs.fideId,
                  width: 18,
                  height: 12,
                  borderRadius: BorderRadius.circular(2),
                ),
                const SizedBox(width: 6),
              ],
              if (playerTitle.isNotEmpty) ...[
                Text(
                  playerTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: titleStyle.copyWith(
                    color: context.chessColors.accent,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                  ),
                ),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  lastName.isEmpty ? tab.title : lastName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: titleStyle,
                ),
              ),
            ],
          );

          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(12, 6, closeInset, 6),
                  child: profileContent,
                ),
              ),
            ],
          );
        }

        final content = Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.max,
          children: [
            if (showGameCardEvalBar && hasGameFen && w >= 110) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: SizedBox(
                  width: 5,
                  height: 22,
                  child: DesktopEvalMidpoint(
                    child: EvaluationBarWidgetForGames(
                      width: 5,
                      height: 22,
                      fen: boardFen!,
                      playerView: PlayerView.gridView,
                      allowStockfishFallback: false,
                      showText: false,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            if (speaker case final speaker?) ...[
              speaker,
              SizedBox(width: w >= 100 ? 8 : 1),
            ] else if (w >= 100) ...[
              Icon(icon, size: _tabIconSize, color: iconColor),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                tab.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: titleStyle,
              ),
            ),
          ],
        );

        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  // A narrow tab has no icon for the speaker to stand in for.
                  speaker != null && w < 100 ? 2 : 12,
                  6,
                  closeInset,
                  6,
                ),
                child: content,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Thin horizontal eval bar — white wins more length on the LEFT, black on the
/// RIGHT. Tab chips can render dozens of inactive games, so this deliberately
/// uses cache/server-only evals and never starts local Stockfish work.
class _HorizontalEvalBar extends ConsumerWidget {
  const _HorizontalEvalBar({required this.fen});
  final String fen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (fen.isEmpty) {
      return const _HorizontalSplit(whiteRatio: 0.5);
    }
    return ref
        .watch(gameCardEvalCacheOnlyProvider(fen))
        .when(
          loading: () => const _HorizontalSplit(whiteRatio: 0.5),
          error: (_, __) => const _HorizontalSplit(whiteRatio: 0.5),
          data: (cloud) {
            final pv = cloud.pvs.firstOrNull;
            if (pv == null) return const _HorizontalSplit(whiteRatio: 0.5);
            // Normalise to white-perspective: positive cp = white better.
            final sign = pv.whitePerspective ? 1 : -1;
            final mate = pv.isMate ? (pv.mate ?? 0) * sign : 0;
            final eval =
                mate != 0 ? (mate > 0 ? 10.0 : -10.0) : (pv.cp * sign) / 100.0;
            return _HorizontalSplit(whiteRatio: _whiteRatio(eval));
          },
        );
  }

  static double _whiteRatio(double eval) {
    // Same logistic curve mobile uses for the vertical bar — keeps the
    // tab and the in-board bar in lock-step on the same FEN.
    const double scale = 3.0;
    const double minRatio = 0.04;
    const double maxRatio = 0.96;
    final clamped = eval.clamp(-20.0, 20.0);
    final logistic = 1.0 / (1.0 + math.exp(-clamped / scale));
    return logistic.clamp(minRatio, maxRatio);
  }
}

class _HorizontalSplit extends StatelessWidget {
  const _HorizontalSplit({required this.whiteRatio});
  final double whiteRatio;

  // Track color picked to read against both the inactive chip
  // (`kBlack2Color` #1A) and the active chip / pane background
  // (`kBackgroundColor` #0C). `kPopUpColor` #11 was too dark to see.
  static const Color _trackColor = Color(0xFF3A3A3D);

  @override
  Widget build(BuildContext context) {
    final w = whiteRatio.clamp(0.04, 0.96);
    // No midpoint tick: on a 3px strip it reads as a stray dot under the
    // tab title, not as a reference line.
    return Row(
      children: [
        Expanded(
          flex: (w * 1000).round(),
          child: ColoredBox(color: context.chessColors.foreground),
        ),
        Expanded(
          flex: ((1.0 - w) * 1000).round(),
          child: const ColoredBox(color: _trackColor),
        ),
      ],
    );
  }
}

/// A Board tab on screen in the split but not focused: sunk toward the
/// content fill (the focused tab merges into it), clearly below the strip.
const Color _kSplitMemberTabColor = Color(0xFF131316);

/// The chip whose tab is being pulled into the split, if any.
State<_TabChip>? _pullingChip;

enum _TabAction {
  toggleMute,
  openBeside,
  leaveSplit,
  moveToWindow,
  close,
  closeOthers,
  closeRight,
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: context.chessColors.secondary),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 13,
            ),
          ),
        ),
      ],
    );
  }
}

/// Standard chess starting position. Used to detect "fresh Board tab — no
/// game yet" so we don't draw an eval bar on every empty Board tab chip.
const String _initialFen =
    'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

/// Keeps a primary press on a button inside a tab from selecting the tab.
class _TabButtonPress extends StatelessWidget {
  const _TabButtonPress({required this.child});

  final Widget child;

  /// The primary press currently held on such a button. Pointer events reach
  /// the deepest listener first, so the button records the press before the
  /// owning chip's listener sees it and skips activation.
  static int? _claimedPointer;

  static bool claims(int pointer) => _claimedPointer == pointer;

  static void _release(int pointer) {
    if (_claimedPointer == pointer) _claimedPointer = null;
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      if (event.buttons & kPrimaryMouseButton != 0) {
        _claimedPointer = event.pointer;
      }
    },
    onPointerUp: (event) => _release(event.pointer),
    onPointerCancel: (event) => _release(event.pointer),
    child: child,
  );
}

/// The speaker on a tab: where the sound comes from, at a glance. With
/// [onToggle] a click mutes or unmutes the tab's stream without opening the
/// tab; without it the icon only says that the board's moves are muted.
class _TabSpeaker extends StatefulWidget {
  const _TabSpeaker({required this.sound, this.onToggle});

  final StreamSound sound;
  final VoidCallback? onToggle;

  /// The tab icon's own width, which it stands in for.
  static const double width = _tabIconSize;

  @override
  State<_TabSpeaker> createState() => _TabSpeakerState();
}

class _TabSpeakerState extends State<_TabSpeaker>
    with DeferredPointerStateMixin<_TabSpeaker> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final audible = widget.sound == StreamSound.audible;
    final toggle = widget.onToggle;
    final label =
        toggle == null
            ? 'Move sounds muted'
            : audible
            ? 'Mute stream'
            : 'Unmute stream';
    final icon = SizedBox(
      width: _TabSpeaker.width,
      height: 28,
      child: Icon(
        audible ? Icons.volume_up_rounded : Icons.volume_off_rounded,
        size: audible ? 17 : 15,
        color:
            audible || _hovered
                ? colors.navigationTitle
                : colors.navigationLabel.withValues(alpha: 0.75),
      ),
    );
    return Semantics(
      container: true,
      label: label,
      button: toggle != null,
      onTap: toggle,
      excludeSemantics: true,
      child: FTheme(
        data: colors.forui,
        child: DesktopTooltip(
          message: label,
          tipAnchor: Alignment.topCenter,
          childAnchor: Alignment.bottomCenter,
          child:
              toggle == null
                  ? Center(widthFactor: 1, child: icon)
                  : _TabButtonPress(
                    child: ClickCursor(
                      child: MouseRegion(
                        onEnter:
                            (_) => setStateAfterPointerEvent(
                              () => _hovered = true,
                            ),
                        onExit:
                            (_) => setStateAfterPointerEvent(
                              () => _hovered = false,
                            ),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: toggle,
                          child: Center(widthFactor: 1, child: icon),
                        ),
                      ),
                    ),
                  ),
        ),
      ),
    );
  }
}

class _CloseButton extends StatefulWidget {
  const _CloseButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  State<_CloseButton> createState() => _CloseButtonState();
}

class _CloseButtonState extends State<_CloseButton>
    with DeferredPointerStateMixin<_CloseButton> {
  bool _hovered = false;
  bool _pressed = false;

  // Translucent white pad so the hover affordance reads on any underlying
  // chip fill — `kBlack3Color` was fine on the active tab (#0C) but matched
  // the inactive chip fill exactly, making the hover invisible. Fades from
  // the same white at zero alpha so the blend never passes through grey.
  static const Color _padRest = Color(0x00FFFFFF);
  static const Color _padHover = Color(0x33FFFFFF);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: widget.label,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: _TabButtonPress(
        child: ClickCursor(
          child: MouseRegion(
            onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
            onExit:
                (_) => setStateAfterPointerEvent(() {
                  _hovered = false;
                  _pressed = false;
                }),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              onTapDown:
                  (_) => setStateAfterPointerEvent(() => _pressed = true),
              onTapUp: (_) => setStateAfterPointerEvent(() => _pressed = false),
              onTapCancel:
                  () => setStateAfterPointerEvent(() => _pressed = false),
              // Pad fill and glyph colour ride one hover spring; the scale
              // nudge rides its own (tap while pressed) inside it.
              child: SingleMotionBuilder(
                value: _hovered ? 1.0 : 0.0,
                motion: DesktopMotion.hover,
                builder: (context, h, _) {
                  final t = h.clamp(0.0, 1.0);
                  return SingleMotionBuilder(
                    value: _pressed ? 0.97 : (_hovered ? 1.02 : 1.0),
                    motion: _pressed ? DesktopMotion.tap : DesktopMotion.hover,
                    builder:
                        (context, scale, child) =>
                            MotionScale(scale: scale, child: child),
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: Color.lerp(
                          _padRest,
                          context.chessColors.isLight
                              ? context.chessColors.accent.withValues(
                                alpha: 0.14,
                              )
                              : _padHover,
                          t,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.close_rounded,
                        size: 14,
                        color: Color.lerp(
                          context.chessColors.navigationLabel,
                          context.chessColors.navigationTitle,
                          t,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Single icon family across every tab kind — all `_outlined` so the strip
// reads as a coherent set rather than a Frankenstein of rounded + outlined
// + filled glyphs.
