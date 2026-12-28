import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderMetaData;
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_focus_mode.dart';
import 'package:chessever/desktop/shell/side_boards.dart';
import 'package:chessever/desktop/state/board_split_view.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/game_drag_source.dart';
import 'package:chessever/desktop/widgets/game_tab_drag_payload.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/persistent_tab_state.dart';

/// A Board tab pulled from the tab strip, or a card beside the active board
/// on its way back there.
@immutable
class BoardTabDragPayload {
  const BoardTabDragPayload({
    required this.tabId,
    required this.label,
    this.fromSide = false,
    this.cancelled,
  });

  final String tabId;
  final String label;
  final bool fromSide;

  /// Set when Escape gives the drag up; letting go then does nothing.
  final ValueListenable<bool>? cancelled;
  bool get isCancelled => cancelled?.value ?? false;
}

/// Drags an open Board tab by [child]. A drag starts only on deliberate
/// travel, so it never steals a click; on the tab strip ([pullDownOnly]) it
/// also leaves sideways travel to tab reordering.
class BoardTabDragSource extends Draggable<BoardTabDragPayload> {
  BoardTabDragSource({
    super.key,
    required BoardTabDragPayload payload,
    required super.child,
    this.pullDownOnly = false,
    this.canStart,
    this.pullDistance,
    super.onDragStarted,
    super.onDragEnd,
  }) : super(
         data: payload,
         maxSimultaneousDrags: 1,
         dragAnchorStrategy: pointerDragAnchorStrategy,
         feedback: GameDragChip(
           label: payload.label,
           cancelled: payload.cancelled,
         ),
       );

  /// Starts only on a downward pull (the tab strip sits at the top, the
  /// boards below it); otherwise any deliberate travel starts the drag.
  final bool pullDownOnly;

  /// Asked on each press; false leaves that press alone (no drag).
  final bool Function()? canStart;

  /// Asked on each press: how far down the pointer must travel before the
  /// pull starts. The tab strip passes the distance to the chip's bottom
  /// edge, so a wobbly click inside the chip never becomes a pull.
  final double Function()? pullDistance;

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) =>
      pullDownOnly
            ? _DownwardDragGestureRecognizer(
              debugOwner: this,
              canStart: canStart,
              pullDistance: pullDistance,
            )
            : DeliberateMultiDragGestureRecognizer(debugOwner: this)
        ..onStart = onStart;
}

class _DownwardDragGestureRecognizer extends MultiDragGestureRecognizer {
  _DownwardDragGestureRecognizer({
    super.debugOwner,
    this.canStart,
    this.pullDistance,
  });

  final bool Function()? canStart;
  final double Function()? pullDistance;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      (canStart?.call() ?? true) && super.isPointerAllowed(event);

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _DownwardPointerState(
        event.position,
        event.kind,
        gestureSettings,
        math.max(10, pullDistance?.call() ?? 10),
      );

  @override
  String get debugDescription => 'board tab pull into split';
}

class _DownwardPointerState extends MultiDragPointerState {
  _DownwardPointerState(
    super.initialPosition,
    super.kind,
    super.gestureSettings,
    this._distance,
  );

  final double _distance;
  GestureMultiDragStartCallback? _starter;

  bool get _pulledDown {
    final delta = pendingDelta!;
    return delta.dy > _distance && delta.dy > delta.dx.abs() * 1.2;
  }

  @override
  void checkForResolutionAfterMove() {
    final delta = pendingDelta!;
    // Sideways travel is a reorder; give the arena up to it.
    if (delta.dx.abs() > 10 && delta.dx.abs() > delta.dy.abs()) {
      resolve(GestureDisposition.rejected);
      return;
    }
    if (!_pulledDown) return;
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
    if (_pulledDown) {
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

/// One page of the workspace: a tab's content and the id its slot is laid
/// out under.
@immutable
class DesktopWorkspacePage {
  const DesktopWorkspacePage({
    required this.slotId,
    required this.tabId,
    required this.child,
    this.lazy = false,
  });

  final String slotId;
  final String tabId;
  final Widget child;

  /// Built only once it has been shown, then kept like every other slot.
  /// Home is lazy: a visit that starts on another page never builds Home's
  /// feed (its live games, evaluations and photos) behind it.
  final bool lazy;
}

/// One persistent slot per page. Only the active one paints; the other boards
/// on its screen stay mounted, keep their game state and follow their game.
class DesktopWorkspaceSlots extends ConsumerStatefulWidget {
  const DesktopWorkspaceSlots({
    super.key,
    required this.pages,
    required this.activeIndex,
    this.split,
  });

  final List<DesktopWorkspacePage> pages;
  final int activeIndex;

  /// The boards that share the active board's screen.
  final BoardSplitLayout? split;

  @override
  ConsumerState<DesktopWorkspaceSlots> createState() =>
      _DesktopWorkspaceSlotsState();
}

class _DesktopWorkspaceSlotsState extends ConsumerState<DesktopWorkspaceSlots> {
  /// The group whose boards were beside the active one last.
  String? _lastGroupId;

  @override
  Widget build(BuildContext context) {
    final pages = widget.pages;
    final activeIndex = widget.activeIndex;
    final group = widget.split;
    final active =
        activeIndex < 0 || activeIndex >= pages.length
            ? null
            : pages[activeIndex].tabId;
    final drop = ref.watch(
      boardDropPreviewProvider.select(
        (drop) => drop?.targetTabId == active ? drop : null,
      ),
    );
    if (group != null) _lastGroupId = group.id;
    // Behind another tab these boards wait out of sight, or the stream
    // beside them would start over: a press on a tab may become a pull that
    // brings them straight back, and a look at another page is often short.
    // A stream left for longer stops by itself.
    final last = ref.watch(
      boardSplitProvider.select(
        (state) =>
            state.groups.where((one) => one.id == _lastGroupId).firstOrNull,
      ),
    );
    final waiting =
        group != null || drop != null || (last?.contains(active ?? '') ?? true)
            ? null
            : last;
    final beside = group != null || drop != null || waiting != null;
    final railOpen = ref.watch(multiBoardRailOpenProvider);
    final toolsOpen = ref.watch(multiBoardToolsOpenProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final pane =
            beside
                ? multiBoardPaneWidth(
                  size,
                  hasRail: true,
                  railOpen: railOpen,
                  // Without a group there is no such panel yet.
                  toolsOpen: toolsOpen && (group ?? waiting) != null,
                )
                : size.width;
        return Stack(
          children: [
            for (var index = 0; index < pages.length; index++)
              Positioned(
                key: ValueKey<String>('workspace-slot-${pages[index].slotId}'),
                left: 0,
                top: 0,
                bottom: 0,
                width:
                    group != null && index == activeIndex ? pane : size.width,
                child: _slot(pages[index], visible: index == activeIndex),
              ),
            if (group != null)
              Positioned(
                // The board and its lines, not the games list beside it.
                key: const ValueKey<String>('workspace-main-drop'),
                left:
                    railOpen ? multiBoardRailWidth : multiBoardClosedRailWidth,
                top: 0,
                bottom: 0,
                right:
                    size.width - pane + (toolsOpen ? multiBoardToolsWidth : 0),
                child: const _MainBoardDrop(),
              ),
            // The first board on its way in covers the part of the screen
            // the boards will stand in; nothing moves until it is dropped.
            if (beside)
              Positioned(
                key: const ValueKey<String>('workspace-side-boards'),
                left: pane,
                top: 0,
                right: 0,
                bottom: 0,
                child: Offstage(
                  offstage: waiting != null,
                  child: TickerMode(
                    enabled: waiting == null,
                    child: SideBoards(group: group ?? waiting, drop: drop),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _slot(DesktopWorkspacePage page, {required bool visible}) =>
      TickerMode(
        enabled: visible,
        child: Offstage(
          offstage: !visible,
          child: FreezeLayoutWhenHidden(
            frozen: !visible,
            child: FreezeMediaQueryWhenHidden(
              frozen: !visible,
              child: ExcludeFocus(
                excluding: !visible,
                child: RepaintBoundary(
                  child:
                      page.lazy
                          ? _BuiltOnceShown(visible: visible, child: page.child)
                          : page.child,
                ),
              ),
            ),
          ),
        ),
      );
}

/// Takes a card pulled over from the side: its board becomes the main one, as
/// a click on the card makes it. It lies over the main board and lets every
/// other pointer through.
class _MainBoardDrop extends ConsumerWidget {
  const _MainBoardDrop();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      DragTarget<BoardTabDragPayload>(
        hitTestBehavior: HitTestBehavior.translucent,
        onWillAcceptWithDetails:
            (details) => details.data.fromSide && !details.data.isCancelled,
        onAcceptWithDetails: (details) {
          if (details.data.isCancelled) return;
          ref.read(desktopTabsProvider.notifier).pick(details.data.tabId);
        },
        builder: (context, over, _) {
          final cancelled = over.firstOrNull?.cancelled;
          final fill = ColoredBox(
            color: context.chessColors.accent.withValues(alpha: .14),
            child: const SizedBox.expand(),
          );
          return IgnorePointer(
            child:
                cancelled == null
                    ? const SizedBox.expand()
                    : ValueListenableBuilder(
                      valueListenable: cancelled,
                      builder:
                          (_, gone, _) => gone ? const SizedBox.expand() : fill,
                    ),
          );
        },
      );
}

/// Builds [child] the first time [visible] is true and keeps it from then on.
class _BuiltOnceShown extends StatefulWidget {
  const _BuiltOnceShown({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  State<_BuiltOnceShown> createState() => _BuiltOnceShownState();
}

class _BuiltOnceShownState extends State<_BuiltOnceShown> {
  late bool _shown = widget.visible;

  @override
  void didUpdateWidget(_BuiltOnceShown oldWidget) {
    super.didUpdateWidget(oldWidget);
    _shown = _shown || widget.visible;
  }

  @override
  Widget build(BuildContext context) =>
      _shown ? widget.child : const SizedBox.shrink();
}

/// What a drop over the workspace would do, shown before the user lets go.
@immutable
class _DropPlan {
  const _DropPlan({
    required this.targetTabId,
    required this.label,
    required this.layoutKey,
    required this.groupId,
    this.lit = false,
    this.busy = false,
  });

  final String targetTabId;
  final String label;

  /// Whether letting go here is taken. The place for the card shows from the
  /// start of the drag, so the reader sees where to go.
  final bool lit;

  /// The visible layout this plan was made against (see `_layoutKey`).
  final String layoutKey;

  /// The split the drop is aimed at, or the single board's own id.
  final String groupId;

  /// Shown while a dropped game is still opening: marks the workspace busy
  /// and is never acted on.
  final bool busy;

  /// [layoutKey] without the focused board: which boards are where.
  String get boardsKey => layoutKey.substring(layoutKey.indexOf('|') + 1);

  _DropPlan asBusy() => _DropPlan(
    targetTabId: targetTabId,
    label: 'Opening\u2026',
    layoutKey: layoutKey,
    groupId: groupId,
    busy: true,
  );

  @override
  bool operator ==(Object other) =>
      other is _DropPlan &&
      other.targetTabId == targetTabId &&
      other.lit == lit &&
      other.label == label &&
      other.layoutKey == layoutKey &&
      other.busy == busy;

  @override
  int get hashCode => Object.hash(targetTabId, lit, label, layoutKey, busy);
}

/// Accepts game rows and Board tabs dropped on the Board workspace and shows
/// them beside the active board. The card's place opens as soon as the drag
/// starts (see [boardDropPreviewProvider]).
///
/// Inactive unless a Board tab is the active tab (and focus mode is off).
class BoardSplitDropLayer extends ConsumerStatefulWidget {
  const BoardSplitDropLayer({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<BoardSplitDropLayer> createState() =>
      _BoardSplitDropLayerState();
}

class _BoardSplitDropLayerState extends ConsumerState<BoardSplitDropLayer> {
  _DropPlan? _plan;

  /// Where the drag came onto the workspace. A row dragged out of a board's
  /// own rail starts here already, so the drop arms only once the pointer
  /// has clearly moved on: a sloppy click released on the rail splits
  /// nothing.
  Offset? _entry;
  bool _armed = false;
  static const double _armDistance = 24;

  void _track(Offset globalPointer) {
    final entry = _entry ??= globalPointer;
    if (!_armed && (globalPointer - entry).distance >= _armDistance) {
      _armed = true;
    }
  }

  void _resetTracking() {
    _entry = null;
    _armed = false;
  }

  String? get _activeBoardTabId {
    final tabs = ref.read(desktopTabsProvider);
    final active = tabs.active;
    if (active == null || active.kind != TabKind.board) return null;
    if (!tabs.tabs.any((t) => t.id == active.id)) return null;
    if (ref.read(boardFocusModeProvider)) return null;
    return active.id;
  }

  bool _accepts(Object? data) =>
      data is GameTabDragPayload ||
      (data is BoardTabDragPayload && !data.fromSide);

  /// Which boards are shown where, and which one is focused.
  static String _layoutKey(String activeId, BoardSplitLayout layout) =>
      '$activeId|${layout.id}|${layout.tabIds.join(',')}';

  String? get _currentLayoutKey {
    final activeId = _activeBoardTabId;
    if (activeId == null) return null;
    return _layoutKey(
      activeId,
      ref.read(visibleBoardSplitProvider) ?? BoardSplitLayout.single(activeId),
    );
  }

  /// The drag hovering the workspace, kept so the preview can be planned
  /// again when the layout changes under a pointer that is not moving.
  Object? _hoverData;
  Offset? _hoverPointer;

  @override
  void initState() {
    super.initState();
    // After the frame: the cells have their new sizes by then, and the
    // provider change is not still being delivered.
    void replan() {
      if (_hoverData == null && _pendingPlan == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final data = _hoverData;
        final pointer = _hoverPointer;
        if (data != null && pointer != null) {
          _hover(data, pointer);
        } else {
          // Check the "Opening…" marker against the boards now shown.
          _publish();
        }
      });
    }

    ref.listenManual<BoardSplitLayout?>(
      visibleBoardSplitProvider,
      (_, __) => replan(),
    );
    ref.listenManual<String?>(
      desktopTabsProvider.select((s) => s.activeId),
      (_, __) => replan(),
    );
  }

  _DropPlan? _planFor(Object? data, Offset globalPointer) {
    final activeId = _activeBoardTabId;
    final box = context.findRenderObject();
    if (activeId == null || box is! RenderBox || !box.hasSize) return null;
    final layout =
        ref.read(visibleBoardSplitProvider) ??
        BoardSplitLayout.single(activeId);
    _DropPlan plan(String label, {bool lit = false}) => _DropPlan(
      targetTabId: activeId,
      label: label,
      lit: lit,
      layoutKey: _layoutKey(activeId, layout),
      groupId: layout.id,
    );
    if (data is BoardTabDragPayload && layout.contains(data.tabId)) return null;
    if (!layout.hasRoom) return plan('Ten boards is the most');
    if (data is GameTabDragPayload) {
      final args = ref.read(boardTabGameArgsByTabIdProvider);
      final duplicate = layout.tabIds.any((id) {
        final game = args[id];
        return game?.gameId == data.id || game?.gameListSelectedId == data.id;
      });
      if (duplicate) return plan('Already on this screen');
    }
    final premium =
        ref.read(boardSplitAccessProvider).outcome ==
        DesktopAccess.premiumRequired;
    return plan(
      premium
          ? 'Drop here to add this board · Premium'
          : 'Drop here to add this board',
      // A game let go over the list it came from was not meant to be added.
      lit: !_overGamesRail(globalPointer),
    );
  }

  bool _overGamesRail(Offset globalPointer) {
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      hit,
      globalPointer,
      View.of(context).viewId,
    );
    return hit.path.any((entry) {
      final target = entry.target;
      return target is RenderMetaData && target.metaData == boardGamesRailArea;
    });
  }

  /// Shows [plan], or the board that is still opening, on the active board.
  void _publish() {
    final plan = _plan ?? _visiblePending;
    ref.read(boardDropPreviewProvider.notifier).state =
        plan == null
            ? null
            : (targetTabId: plan.targetTabId, label: plan.label, lit: plan.lit);
  }

  void _setPlan(_DropPlan? plan) {
    if (plan == _plan) return;
    _plan = plan;
    _publish();
  }

  void _hover(Object? data, Offset globalPointer) {
    _hoverData = data;
    _hoverPointer = globalPointer;
    _track(globalPointer);
    // While a dropped game is opening, the workspace is busy: say so where
    // the pointer is, instead of offering a landing area a drop would not
    // honour.
    var plan = _armed ? _planFor(data, globalPointer) : null;
    if (plan != null && _pendingPlan != null) plan = plan.asBusy();
    _setPlan(plan);
  }

  void _endHover() {
    _hoverData = null;
    _hoverPointer = null;
    _resetTracking();
    _setPlan(null);
  }

  void _drop(Object? data) {
    final armed = _armed;
    // Act on the landing area the user saw, and only if the boards have not
    // moved since it was planned.
    final shown = _plan;
    _endHover();
    final split = ref.read(boardSplitProvider.notifier);
    final tabs = ref.read(desktopTabsProvider.notifier);
    if (!armed) {
      // A tab let go before the drop armed was a click on it.
      if (data is BoardTabDragPayload) tabs.pick(data.tabId);
      return;
    }
    if (shown == null ||
        !shown.lit ||
        shown.busy ||
        shown.layoutKey != _currentLayoutKey) {
      return;
    }
    if (data is BoardTabDragPayload) {
      bool open() => tabs.currentState.tabs.any(
        (t) => t.id == data.tabId && t.kind == TabKind.board,
      );
      void place() {
        if (open()) {
          split.watch(
            targetTabId: shown.targetTabId,
            incomingTabId: data.tabId,
          );
        }
      }

      if (open() && _admitSplit('board_split_tab_drop', shown, place)) place();
      return;
    }
    if (data is! GameTabDragPayload) return;
    void open() =>
        unawaited(_openInSplit(data, shown).catchError(_reportDropError));
    if (_admitSplit('board_split_game_drop', shown, open)) open();
  }

  /// Admission for a drop that splits the workspace. Allowed now: true.
  /// Otherwise the Premium prompt opens and the drop is not taken; a
  /// verified purchase replays it once, if the boards it was aimed at are
  /// still where they were.
  bool _admitSplit(String surface, _DropPlan shown, void Function() replay) =>
      admitBoardSplit(
        ProviderScope.containerOf(context, listen: false),
        surface: surface,
        resume: DesktopAccessResume(
          run: () {
            if (mounted) replay();
          },
          stillMatches: () => mounted && shown.layoutKey == _currentLayoutKey,
        ),
      );

  void _reportDropError(Object error, StackTrace stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'board split view',
        context: ErrorDescription('while opening a game dropped into a split'),
      ),
    );
  }

  /// The drop being opened. One at a time: until its board lands (or the
  /// marker gives up), the workspace takes no other split drop.
  _DropPlan? _pendingPlan;
  int _pendingToken = 0;

  Future<void> _openInSplit(GameTabDragPayload data, _DropPlan plan) async {
    if (!mounted) return;
    final tabs = ref.read(desktopTabsProvider.notifier);
    final token = ++_pendingToken;
    _pendingPlan = plan.asBusy();
    _publish();
    void settle() {
      if (mounted && token == _pendingToken && _pendingPlan != null) {
        _pendingPlan = null;
        _publish();
      }
    }

    final before = {for (final t in tabs.currentState.tabs) t.id};
    var finished = false;
    // A slow fetch must not hold the workspace hostage: after a few seconds
    // the marker lets go and drops are taken again. A board that opens
    // later still lands if its split is still there.
    final release = Timer(const Duration(seconds: 6), settle);
    try {
      await data
          .spawnAdmitted(ref, focus: false, surface: 'board_split_drop')
          .then<void>((_) {
            finished = true;
          });
    } finally {
      release.cancel();
      settle();
    }
    if (!mounted) return;
    final opened = _openedBoardFor(data, before, spawnFinished: finished);
    if (opened == null) return;
    final split = ref.read(boardSplitProvider.notifier);
    final targetIsBoard = ref
        .read(desktopTabsProvider)
        .tabs
        .any((tab) => tab.id == plan.targetTabId && tab.kind == TabKind.board);
    final originalSingle = BoardSplitLayout.single(plan.targetTabId).id;
    final group =
        split.current.groups
            .where((group) => group.id == plan.groupId)
            .firstOrNull;
    final target =
        group?.mainTabId ??
        (targetIsBoard && plan.groupId == originalSingle
            ? plan.targetTabId
            : null);
    if (target != null) {
      split.watch(targetTabId: target, incomingTabId: opened);
    }
  }

  /// The Board tab [payload] opened: a tab that appeared since [before]
  /// showing that game. When the spawn finished and exactly one Board tab
  /// appeared that names no other game, that one (some sources key their
  /// tabs differently). Anything else adopts nothing.
  String? _openedBoardFor(
    GameTabDragPayload payload,
    Set<String> before, {
    required bool spawnFinished,
  }) {
    final args = ref.read(boardTabGameArgsByTabIdProvider);
    final fresh = [
      for (final t in ref.read(desktopTabsProvider).tabs)
        if (t.kind == TabKind.board && !before.contains(t.id)) t.id,
    ];
    for (final id in fresh) {
      final a = args[id];
      if (a != null &&
          (a.gameId == payload.id || a.gameListSelectedId == payload.id)) {
        return id;
      }
    }
    if (!spawnFinished || fresh.length != 1) return null;
    // A tab the user opened and is looking at is theirs, not the drop's.
    if (fresh.single == ref.read(desktopTabsProvider).activeId) return null;
    final a = args[fresh.single];
    final namesOtherGame =
        a != null &&
        ((a.gameId != null && a.gameId != payload.id) ||
            (a.gameListSelectedId != null &&
                a.gameListSelectedId != payload.id));
    return namesOtherGame ? null : fresh.single;
  }

  /// The "Opening…" marker, drawn only while the board it waits on is on
  /// screen and the boards have not moved since.
  _DropPlan? get _visiblePending {
    final pending = _pendingPlan;
    final current = _currentLayoutKey;
    if (pending == null || current == null) return null;
    // Moving focus between the boards does not move them; only a change of
    // which boards are where hides the marker.
    final boards = current.substring(current.indexOf('|') + 1);
    return pending.boardsKey == boards ? pending : null;
  }

  @override
  Widget build(BuildContext context) {
    return DragTarget<Object>(
      // Accept on payload type alone. A target that rejects a drag on entry
      // never becomes its drop target, yet keeps receiving its moves; the
      // board state is checked while hovering and at the drop instead.
      onWillAcceptWithDetails: (details) {
        if (!_accepts(details.data)) return false;
        _hover(details.data, details.offset);
        return true;
      },
      onMove: (details) {
        if (!_accepts(details.data)) return;
        _hover(details.data, details.offset);
      },
      onLeave: (_) => _endHover(),
      onAcceptWithDetails: (details) => _drop(details.data),
      builder: (context, candidates, rejected) => widget.child,
    );
  }
}

/// Rebuilds the slots when a board joins the screen or becomes the active one.
class BoardSplitWorkspaceHost extends ConsumerWidget {
  const BoardSplitWorkspaceHost({super.key, required this.builder});

  final Widget Function(BuildContext context, BoardSplitLayout? split) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      builder(context, ref.watch(visibleBoardSplitProvider));
}
