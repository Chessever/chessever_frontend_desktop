import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:chessever/utils/svg_asset.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/botvinnik_dock.dart'
    show botvinnikDockProvider;
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_dock.dart'
    show botvinnikDockVisibleProvider;
import 'package:chessever/desktop/widgets/broadcast_video_frame_cover.dart';
import 'package:chessever/desktop/widgets/compact_board_workspace.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/web_url_sync_lifecycle.dart'
    show goBackFromWebWorkspace;

/// Height of the phone game's app bar and of its bottom bar's buttons.
const double kPhoneGameBarHeight = 48;

/// The least height kept under the board with the engine on: its header
/// and one whole line (the rest scroll inside the strip), and two notation
/// rows. Report and Like scroll with the moves, so nothing else is held
/// back from the board. Below it the game scrolls as one page instead.
const double kPhoneGameMinAnalysisHeight = 138;

/// With analysis off the moves take the full area below the player.
const double kPhoneGameMinAnalysisHeightEngineOff = 92;

/// The board may shrink to this share of the phone's width to keep the
/// whole game on one screen, as the phone app does; only a phone too short
/// even for that scrolls the game as one page.
const double kPhoneGameMinBoardShare = .79;

// The live board and the neighbouring still share the same measurements.
const double kPhoneBoardPadding = 4;
const double kPhoneBoardPlayerHeight = 36;
const double kPhoneBoardPlayerGap = 2;
const double kPhoneGaugeWidth = 20;
const double kPhoneGaugeGap = 2;
const double kPhoneBoardChrome =
    2 * (kPhoneBoardPadding + kPhoneBoardPlayerHeight + kPhoneBoardPlayerGap);

/// Clamp continuously as the browser's bars slide in and out. At the
/// minimum size the moves can scroll, without the board jumping in size.
@visibleForTesting
double phoneGameBoardMaxHeight({
  required double width,
  required double viewport,
  bool engineOn = true,
}) {
  final withMoves = viewport - phoneGameMinAnalysisHeight(engineOn: engineOn);
  final smallestBoard = width * kPhoneGameMinBoardShare + kPhoneBoardChrome;
  return math.max(0, math.min(viewport, math.max(smallestBoard, withMoves)));
}

/// The least height under a portrait phone's board.
double phoneGameMinAnalysisHeight({required bool engineOn}) =>
    engineOn
        ? kPhoneGameMinAnalysisHeight
        : kPhoneGameMinAnalysisHeightEngineOff;

/// Shows and hides the notation panel's Explorer from elsewhere on the board:
/// the Explorer key, and the phone layout's button.
///
/// As in the phone app, a sideways swipe on the notation brings the
/// Explorer in its place. A first-time visitor will not guess that, so the
/// web keeps a button for it in the bottom bar: the panel listens for
/// [toggle] and reports back through [open].
class BoardExplorerLink extends ChangeNotifier {
  bool _open = false;
  int _requests = 0;

  /// Whether the panel currently shows the Explorer.
  bool get open => _open;

  /// Bumped by [toggle]; the panel acts on each change.
  int get requests => _requests;

  void toggle() {
    _requests++;
    notifyListeners();
  }

  /// Called by the panel after it shows or hides the Explorer.
  void report(bool open) {
    if (_open == open) return;
    _open = open;
    notifyListeners();
  }
}

/// Everything the phone game layout's bars show and do. The board pane
/// builds it from its own state, so the bars reuse the board's actions.
@immutable
class PhoneGameChrome {
  const PhoneGameChrome({
    required this.title,
    required this.onBack,
    required this.onMore,
    required this.canGoBack,
    required this.canGoForward,
    required this.onPrevious,
    required this.onNext,
    required this.onFirst,
    required this.onLast,
    required this.onFlip,
    required this.engineOn,
    required this.onToggleEngine,
    this.eventInfo,
    this.onCloseReport,
    this.hasUnseenLiveMove = false,
    this.explorer,
    this.onAddVideo,
    this.onPreviousGame,
    this.onNextGame,
    this.peekGame,
  });

  /// "Carlsen vs Nakamura", as the phone app's title chip reads.
  final String title;
  final VoidCallback onBack;

  /// Opens the board menu at the given global position.
  final ValueChanged<Offset> onMore;
  final Widget? eventInfo;
  final VoidCallback? onCloseReport;

  final bool canGoBack;
  final bool canGoForward;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onFirst;
  final VoidCallback onLast;
  final bool hasUnseenLiveMove;
  final VoidCallback onFlip;
  final bool engineOn;
  final VoidCallback onToggleEngine;

  /// Null when this board has no Explorer.
  final BoardExplorerLink? explorer;

  /// When non-null and no stream is attached yet, takes the camera slot in the
  /// bottom bar so phone browsers can attach a video directly like the phone
  /// app (Flip stays in the More menu).
  final VoidCallback? onAddVideo;

  /// Null when the board has no games list to move through. A swipe
  /// waits for a returned future before deciding whether the step opened
  /// anything.
  final FutureOr<void> Function()? onPreviousGame;
  final FutureOr<void> Function()? onNextGame;

  /// What a swipe over the board brings in beside it: the game a step of
  /// -1 (previous) or 1 (next) would open. Null result: no game that way.
  /// Called once per direction when a swipe starts, never while building.
  /// Without it, a placeholder slides in.
  final PhoneGamePeek? Function(int direction)? peekGame;
}

/// What slides in beside the board while a swipe follows the finger.
@immutable
class PhoneGamePeek {
  const PhoneGamePeek({this.preview, this.open, this.title, this.subtitle});

  /// Commit the neighbour that is on screen, or decline if the list changed.
  final Future<void> Function()? open;
  final String? title;
  final String? subtitle;

  /// A still picture of the adjacent game (no live updates, no engine), or
  /// null for a neutral placeholder: a game not loaded yet, or one whose
  /// position is not free to show before it opens.
  final Widget? preview;
}

/// The phone game's Back: closes Botvinnik when it is open, else returns
/// to the page before the game in one step (the moves played on the board
/// are skipped, as the shell's Back does), else to Home.
void goBackFromPhoneGame(WidgetRef ref) {
  if (ref.read(botvinnikDockVisibleProvider)) {
    ref.read(botvinnikDockProvider.notifier).close();
    return;
  }
  if (!goBackFromWebWorkspace()) {
    ref.read(desktopTabsProvider.notifier).showHome();
  }
}

/// A game that cannot show its board yet (opening, locked) keeps the phone
/// game's app bar, so Back is always one tap away.
class PhoneGameBackFrame extends ConsumerWidget {
  const PhoneGameBackFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ColoredBox(
    color: context.chessColors.background,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PhoneGameAppBar(title: '', onBack: () => goBackFromPhoneGame(ref)),
        Expanded(child: child),
      ],
    ),
  );
}

/// Whether a released board drag of [offset] (negative: the board went
/// left) and fling [velocity] moves to the adjacent game, [width] wide.
/// A drag carried back, or flung back, the way it came does not.
@visibleForTesting
bool phoneGameSwipeCommits({
  required double offset,
  required double velocity,
  required double width,
}) {
  if (offset == 0 || width <= 0) return false;
  const flingVelocity = 350.0;
  final flungBack =
      velocity.abs() >= flingVelocity && velocity.sign != offset.sign;
  if (flungBack) return false;
  final flung = velocity.abs() >= flingVelocity && offset.abs() >= 12;
  return flung || offset.abs() >= width * .3;
}

/// Pointers starting this close to a screen edge belong to the browser
/// (Safari and Chrome go back and forward with an edge swipe).
const double kPhoneGameSwipeEdge = 24;

/// The game view on a phone browser, after the phone app's board screen:
/// an app bar, the players and board, the engine and notation under them on
/// the same screen, and a bar of controls at the bottom.
///
/// The round's games drop down from the title, and a stream, when the game
/// has one, sits above the board while it plays. A horizontal swipe over the
/// board moves through the round's games; the title list is the tappable way.
class PhoneGameLayout extends StatefulWidget {
  const PhoneGameLayout({
    super.key,
    required this.chrome,
    required this.board,
    required this.analysis,
    this.gameId,
    this.games,
    this.buildVideo,
    this.watchTrigger,
  });

  final PhoneGameChrome chrome;
  final Widget board;
  final Widget analysis;
  final String? gameId;
  final Widget? games;
  final CompactBoardVideoBuilder? buildVideo;

  /// Incremented when the reader adds a local video so the video area opens
  /// automatically and plays it right away.
  final ValueListenable<int>? watchTrigger;

  static void dismissPicker(BuildContext context) {
    final state = context.findAncestorStateOfType<_PhoneGameLayoutState>();
    if (state != null && state._gamesOpen) state._toggleGames();
  }

  @override
  State<PhoneGameLayout> createState() => _PhoneGameLayoutState();
}

class _PhoneGameLayoutState extends State<PhoneGameLayout>
    with SingleTickerProviderStateMixin {
  bool _gamesOpen = false;
  bool _openedGames = false;
  bool _videoAvailable = false;
  bool _watching = false;

  /// The board's sideways offset while a swipe follows the finger, and
  /// while it settles or carries on to the adjacent game.
  late final AnimationController _slide = AnimationController.unbounded(
    vsync: this,
  );

  /// The board area's width, from the last layout.
  double _boardWidth = 0;

  /// The swipe's raw travel; [_slide] follows it (held back where there is
  /// no game to go to).
  double _dragTravel = 0;
  bool _dragging = false;

  /// Set when a drag must not move the board: it began at a screen edge
  /// (the browser's), or a second finger came down (a pinch).
  bool _dragBlocked = false;
  int _pointers = 0;

  /// The direction being committed to, until the new game arrives.
  int _committing = 0;
  int _request = 0;
  bool _opening = false;
  Timer? _commitFallback;

  final Map<int, PhoneGamePeek?> _peeks = {};

  @override
  void initState() {
    super.initState();
    widget.watchTrigger?.addListener(_onWatchTriggered);
  }

  void _onWatchTriggered() {
    if (!mounted) return;
    _setWatching(true);
  }

  @override
  void didUpdateWidget(covariant PhoneGameLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.watchTrigger != widget.watchTrigger) {
      oldWidget.watchTrigger?.removeListener(_onWatchTriggered);
      widget.watchTrigger?.addListener(_onWatchTriggered);
    }
    // Picking a game in the list brings its board into view.
    if (_gamesOpen &&
        (widget.games == null || widget.gameId != oldWidget.gameId)) {
      _gamesOpen = false;
    }
    if (widget.gameId != oldWidget.gameId) {
      // The new game's board takes the place of the preview that slid in.
      _commitFallback?.cancel();
      _committing = 0;
      _opening = false;
      _dragging = false;
      _peeks.clear();
      _slide.stop();
      _slide.value = 0;
    }
  }

  @override
  void dispose() {
    widget.watchTrigger?.removeListener(_onWatchTriggered);
    _commitFallback?.cancel();
    _committing = 0;
    _slide.dispose();
    super.dispose();
  }

  void _toggleGames() {
    if (widget.games == null) return;
    setState(() {
      _gamesOpen = !_gamesOpen;
      if (_gamesOpen) _openedGames = true;
    });
  }

  void _setVideoAvailable(bool available) {
    if (!mounted || _videoAvailable == available) return;
    setState(() {
      _videoAvailable = available;
      if (!available) _watching = false;
    });
  }

  void _setWatching(bool watching) {
    if (_watching == watching) return;
    setState(() => _watching = watching);
  }

  FutureOr<void> Function()? _stepFor(int direction) =>
      direction < 0
          ? widget.chrome.onPreviousGame
          : direction > 0
          ? widget.chrome.onNextGame
          : null;

  /// What lies [direction] of this game; null when nothing does.
  PhoneGamePeek? _peek(int direction) {
    if (_stepFor(direction) == null) return null;
    if (_peeks.containsKey(direction)) return _peeks[direction];
    final peekGame = widget.chrome.peekGame;
    final peek = peekGame == null ? const PhoneGamePeek() : peekGame(direction);
    _peeks[direction] = peek;
    return peek;
  }

  Duration _duration(int milliseconds) =>
      MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : Duration(milliseconds: milliseconds);

  void _settle() {
    _dragging = false;
    if (_slide.value == 0) return;
    unawaited(
      _slide.animateTo(0, duration: _duration(220), curve: Curves.easeOutCubic),
    );
  }

  void _onDragStart(DragStartDetails details) {
    if (_committing != 0 || _gamesOpen) return;
    final screen = MediaQuery.sizeOf(context).width;
    final x = details.globalPosition.dx;
    _dragBlocked =
        _pointers > 1 ||
        x < kPhoneGameSwipeEdge ||
        x > screen - kPhoneGameSwipeEdge;
    if (_dragBlocked) return;
    _slide.stop();
    _peeks.clear();
    // A board still settling from the last swipe is picked up where it is.
    _dragTravel = _slide.value;
    _dragging = true;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_dragging || _dragBlocked) return;
    _dragTravel += details.primaryDelta ?? 0;
    final width = _boardWidth;
    // Dragging left brings the next game in from the right.
    final direction = _dragTravel < 0 ? 1 : -1;
    _slide.value =
        _peek(direction) != null
            ? _dragTravel.clamp(-width, width)
            // Nothing that way: the board gives a little and holds.
            : (_dragTravel * .2).clamp(-40.0, 40.0);
  }

  void _onDragEnd(DragEndDetails details) {
    if (!_dragging || _dragBlocked) {
      _dragging = false;
      return;
    }
    _dragging = false;
    final offset = _slide.value;
    final direction = offset < 0 ? 1 : -1;
    final velocity = details.primaryVelocity ?? 0;
    final step = _peek(direction)?.open ?? _stepFor(direction);
    if (step == null ||
        _peek(direction) == null ||
        !phoneGameSwipeCommits(
          offset: offset,
          velocity: velocity,
          width: _boardWidth,
        )) {
      _settle();
      return;
    }
    _committing = direction;
    final request = ++_request;
    bool stillOpening() =>
        mounted && _committing == direction && _request == request;
    final target = -direction * _boardWidth;
    final remaining = (target - offset).abs();
    final speed = math.max(velocity.abs(), 1400.0);
    final millis = (remaining / speed * 1000).clamp(90.0, 240.0).round();
    _slide
        .animateTo(
          target,
          duration: _duration(millis),
          curve: Curves.easeOutCubic,
        )
        .whenCompleteOrCancel(() async {
          if (!stillOpening()) return;
          // The preview has filled the screen. Only Back is live while
          // the real game is loading. The moves still belong to the
          // previous game until the workspace updates.
          setState(() => _opening = true);
          // A step that opens nothing (the list's end, a declined
          // membership) brings this board back once it is done; a new game
          // resets the board in [didUpdateWidget] instead.
          void returnIfUnchanged() {
            if (!stillOpening()) return;
            _committing = 0;
            setState(() => _opening = false);
            _settle();
          }

          _commitFallback?.cancel();
          try {
            final result = step();
            if (result is! Future<void>) {
              if (stillOpening()) {
                _commitFallback = Timer(
                  const Duration(seconds: 2),
                  returnIfUnchanged,
                );
              }
              return;
            }
            await result;
          } catch (_) {
            // Opening can fail or be declined. Keep the current game.
          }
          if (!stillOpening()) return;
          await WidgetsBinding.instance.endOfFrame;
          returnIfUnchanged();
        });
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointers++;
    if (_pointers > 1 && _dragging) {
      // A second finger: a pinch, not a swipe.
      _dragBlocked = true;
      _settle();
    }
  }

  void _onPointerUp(PointerEvent event) {
    _pointers = math.max(0, _pointers - 1);
  }

  Widget _swipeable(
    Widget child,
    Widget Function(PhoneGamePeek peek, int direction) buildPeek,
  ) {
    final chrome = widget.chrome;
    if (chrome.onPreviousGame == null && chrome.onNextGame == null) {
      return child;
    }
    // Pieces move by taps on a phone, so a sideways drag over the board is
    // free to mean "another game", as in the phone app. The board follows
    // the finger with the adjacent game beside it, and moves on only when
    // let go far or fast enough. Vertical drags still scroll the page.
    return Listener(
      onPointerDown: _onPointerDown,
      onPointerUp: _onPointerUp,
      onPointerCancel: (event) {
        _onPointerUp(event);
        // Once a recognizer has accepted a drag, a browser cancellation
        // can still dispatch onEnd. A cancelled pointer never changes games.
        if (_dragging) {
          _dragBlocked = true;
          _settle();
        }
      },
      child: GestureDetector(
        key: const ValueKey('phone-game-swipe'),
        behavior: HitTestBehavior.translucent,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: _onDragStart,
        onHorizontalDragUpdate: _onDragUpdate,
        onHorizontalDragEnd: _onDragEnd,
        onHorizontalDragCancel: () {
          if (_dragging) _settle();
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            _boardWidth = constraints.maxWidth;
            PhoneGamePeek? lastPeek;
            Widget? lastPage;
            return ClipRect(
              child: AnimatedBuilder(
                animation: _slide,
                child: ExcludeSemantics(
                  excluding: _opening,
                  child: RepaintBoundary(child: child),
                ),
                builder: (context, board) {
                  final offset =
                      _opening
                          ? -_committing * constraints.maxWidth
                          : _slide.value;
                  final direction = offset < 0 ? 1 : -1;
                  final peek = offset == 0 ? null : _peeks[direction];
                  if (lastPeek != peek) {
                    lastPeek = peek;
                    lastPage =
                        peek == null
                            ? null
                            : RepaintBoundary(
                              child: buildPeek(peek, direction),
                            );
                  }
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Transform.translate(
                        offset: Offset(offset, 0),
                        child: board,
                      ),
                      if (peek != null)
                        Positioned.fill(
                          child: Transform.translate(
                            offset: Offset(
                              offset + direction * constraints.maxWidth,
                              0,
                            ),
                            child: IgnorePointer(
                              ignoring: !_opening,
                              child: KeyedSubtree(
                                key: ValueKey('phone-game-peek-$direction'),
                                child: lastPage!,
                              ),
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

  Widget? _video() {
    final buildVideo = widget.buildVideo;
    if (buildVideo == null) return null;
    // Mounted while hidden, so the panel can say whether the game has a
    // stream at all; it plays only while shown.
    return Offstage(
      key: const ValueKey('phone-game-video'),
      offstage: !_watching,
      child: TickerMode(
        enabled: _watching,
        child: ExcludeFocus(
          excluding: !_watching,
          // In the browser the player is an <iframe> that takes every
          // pointer over it, even under Flutter paint. The games panel
          // drops down over it, so it lets the panel's swipes and taps
          // through while open.
          child: BroadcastVideoFrameCover(
            covered: _gamesOpen,
            child: buildVideo(
              _watching,
              () => _setWatching(false),
              _setVideoAvailable,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWideCompactBoardLayout(context);
    final chrome = widget.chrome;
    final video = _video();
    final board = widget.board;

    final appBar = PhoneGameAppBar(
      title: chrome.title,
      onBack: _gamesOpen ? _toggleGames : chrome.onCloseReport ?? chrome.onBack,
      onMore: chrome.onMore,
      eventInfo: chrome.eventInfo,
      gamesOpen: _gamesOpen,
      onToggleGames: widget.games == null ? null : _toggleGames,
    );
    final bottomBar = PhoneGameBottomBar(
      chrome: chrome,
      videoAvailable: _videoAvailable,
      watching: _watching,
      onToggleVideo: () => _setWatching(!_watching),
    );
    Widget withGames(Widget content) => Stack(
      children: [
        Positioned.fill(
          child: ExcludeFocus(excluding: _gamesOpen, child: content),
        ),
        if (_openedGames && widget.games != null)
          Positioned.fill(
            child: _PhoneGamesPanel(
              open: _gamesOpen,
              onDismiss: _toggleGames,
              child: widget.games!,
            ),
          ),
      ],
    );

    // Only the active game owns a live board, engine and report. Move the
    // entire workspace under the finger so the title and moves travel with
    // the board. The notation's own PageView wins drags starting there.
    Widget page({PhoneGamePeek? peek, int direction = 0}) {
      final preview = peek != null;
      final heading =
          !preview
              ? appBar
              : PhoneGameAppBar(
                title:
                    peek.title ??
                    (direction > 0 ? 'Next game' : 'Previous game'),
                onBack: chrome.onBack,
                onToggleGames: _opening ? null : () {},
                onMore: _opening ? null : (_) {},
              );
      final position =
          !preview
              ? board
              : peek.preview ?? _PhoneGamePeekPlaceholder(direction: direction);
      final moves =
          !preview
              ? widget.analysis
              : ColoredBox(
                color: context.chessColors.panel,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    _opening ? 'Opening game…' : peek.subtitle ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: context.chessColors.secondary,
                    ),
                  ),
                ),
              );
      Widget overlay(Widget child) =>
          !preview ? withGames(child) : IgnorePointer(child: child);
      if (wide) {
        return ColoredBox(
          color: context.chessColors.background,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = math.min(
                constraints.maxWidth * .52,
                constraints.maxHeight - 40,
              );
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: math.max(0, width), child: position),
                  SizedBox(
                    width: 1,
                    child: ColoredBox(color: context.chessColors.divider),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        heading,
                        Expanded(
                          child: overlay(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (video != null && !preview)
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxHeight: 180,
                                    ),
                                    child: SingleChildScrollView(
                                      primary: false,
                                      child: video,
                                    ),
                                  ),
                                Expanded(child: moves),
                              ],
                            ),
                          ),
                        ),
                        IgnorePointer(
                          ignoring: preview || _opening,
                          child: bottomBar,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        );
      }
      return ColoredBox(
        color: context.chessColors.background,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading,
            Expanded(
              child: overlay(
                _PhoneGamePortraitBody(
                  video: preview ? null : video,
                  board: position,
                  analysis: moves,
                  engineOn: chrome.engineOn,
                  reportOpen: !preview && chrome.onCloseReport != null,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final pages = _swipeable(
      page(),
      (peek, direction) => ExcludeSemantics(
        excluding: !_opening,
        child: page(peek: peek, direction: direction),
      ),
    );
    if (wide) return pages;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: pages),
        IgnorePointer(ignoring: _opening, child: bottomBar),
      ],
    );
  }
}

/// Portrait: the board stays put while the notation scrolls under it. When
/// the browser leaves too little height for both, even with a slightly
/// smaller board, the whole game scrolls as one page, so the notation always
/// has a usable height.
class _PhoneGamePortraitBody extends StatefulWidget {
  const _PhoneGamePortraitBody({
    required this.video,
    required this.board,
    required this.analysis,
    required this.engineOn,
    required this.reportOpen,
  });

  final Widget? video;
  final Widget board;
  final Widget analysis;
  final bool engineOn;
  final bool reportOpen;

  @override
  State<_PhoneGamePortraitBody> createState() => _PhoneGamePortraitBodyState();
}

class _PhoneGamePortraitBodyState extends State<_PhoneGamePortraitBody> {
  final _page = _PhoneGamePageController();

  @override
  void initState() {
    super.initState();
    if (widget.reportOpen) _showReport();
  }

  @override
  void didUpdateWidget(_PhoneGamePortraitBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reportOpen == widget.reportOpen) return;
    if (widget.reportOpen) {
      _showReport();
    } else if (_page.hasClients) {
      _page.jumpTo(0);
    }
  }

  // The report is taller than the notation it replaces. Bring it into
  // view once, after the slivers have their new sizes. Progress updates
  // and moves made while reading the report must not move the page.
  void _showReport() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.reportOpen || !_page.hasClients) return;
      final position = _page.position;
      final excess = math.max(0.0, 270.0 - position.viewportDimension);
      final target = math.max(0.0, position.maxScrollExtent - excess);
      if (MediaQuery.disableAnimationsOf(context)) {
        position.jumpTo(target);
      } else {
        unawaited(
          position.animateTo(
            target,
            duration: const Duration(milliseconds: 230),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final video = widget.video;
      final viewport = constraints.maxHeight;
      final boardMaxHeight = phoneGameBoardMaxHeight(
        width: constraints.maxWidth,
        viewport: viewport,
        engineOn: widget.engineOn,
      );
      // A browser with its address bar expanded may cost a row. Preserve
      // that space for the board and let only the notation scroll.
      final minAnalysis =
          widget.reportOpen
              ? math.max(270.0, viewport * .72)
              : widget.engineOn
              ? 108.0
              : 72.0;
      return CustomScrollView(
        key: const ValueKey('phone-game-scroll'),
        controller: _page,
        slivers: [
          if (video != null) SliverToBoxAdapter(child: video),
          SliverToBoxAdapter(
            // Bounded, so the board's own layout has a height to fit (it
            // sizes to its content), and short enough, where a phone allows,
            // to leave the moves on screen under it.
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: boardMaxHeight),
              child: widget.board,
            ),
          ),
          SliverLayoutBuilder(
            builder: (context, sliver) {
              final room =
                  sliver.viewportMainAxisExtent - sliver.precedingScrollExtent;
              final height = math.max(minAnalysis, room);
              return SliverToBoxAdapter(
                child: SizedBox(
                  key: const ValueKey('phone-game-analysis'),
                  height: height,
                  child: widget.analysis,
                ),
              );
            },
          ),
        ],
      );
    },
  );
}

/// Slides in beside the board when the adjacent game cannot be pictured
/// yet: the same dark page, an empty board and which way it goes.
class _PhoneGamePeekPlaceholder extends StatelessWidget {
  const _PhoneGamePeekPlaceholder({required this.direction});

  final int direction;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.chessColors.background,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final side = math.max(
          0.0,
          math.min(constraints.maxWidth - 48, constraints.maxHeight - 96),
        );
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: side,
                height: side,
                decoration: BoxDecoration(
                  color: context.chessColors.panel,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                direction > 0 ? 'Next game' : 'Previous game',
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// The page scroll of a phone too short for the whole game: the reader
/// scrolls it, but the notation keeping its current move in view never
/// scrolls the board away with it.
class _PhoneGamePageController extends ScrollController {
  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _NoRevealScrollPosition(
    physics: physics,
    context: context,
    initialPixels: initialScrollOffset,
    keepScrollOffset: keepScrollOffset,
    oldPosition: oldPosition,
    debugLabel: debugLabel,
  );
}

class _NoRevealScrollPosition extends ScrollPositionWithSingleContext {
  _NoRevealScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
  });

  @override
  Future<void> ensureVisible(
    RenderObject object, {
    double alignment = 0.0,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
    ScrollPositionAlignmentPolicy alignmentPolicy =
        ScrollPositionAlignmentPolicy.explicit,
    RenderObject? targetRenderObject,
  }) async {}
}

/// The round's games, dropped down from the title like the phone app's
/// game switcher. Tapping outside the list closes it.
class _PhoneGamesPanel extends StatelessWidget {
  const _PhoneGamesPanel({
    required this.open,
    required this.onDismiss,
    required this.child,
  });

  final bool open;
  final VoidCallback onDismiss;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration =
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180);
    return IgnorePointer(
      ignoring: !open,
      child: AnimatedOpacity(
        opacity: open ? 1 : 0,
        duration: duration,
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                key: const ValueKey('phone-game-games-barrier'),
                behavior: HitTestBehavior.opaque,
                onTap: onDismiss,
                child: const ColoredBox(color: Color(0x99000000)),
              ),
            ),
            Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: double.infinity,
                height: 276,
                child: AnimatedSlide(
                  offset: open ? Offset.zero : const Offset(0, -.04),
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  child: DecoratedBox(
                    key: const ValueKey('phone-game-games'),
                    decoration: BoxDecoration(
                      color: context.chessColors.panel,
                      border: Border(
                        bottom: BorderSide(color: context.chessColors.divider),
                      ),
                      borderRadius: BorderRadius.vertical(
                        bottom: Radius.circular(12),
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(12),
                      ),
                      child: TickerMode(
                        enabled: open,
                        child: ExcludeFocus(excluding: !open, child: child),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Back, the game's title (which opens the round's games), event info and
/// the board menu: the phone app's board app bar. Like and the Game Report
/// sit under the notation, as in the phone app.
class PhoneGameAppBar extends StatelessWidget {
  const PhoneGameAppBar({
    super.key,
    required this.title,
    required this.onBack,
    this.onMore,
    this.eventInfo,
    this.gamesOpen = false,
    this.onToggleGames,
  });

  final String title;
  final VoidCallback onBack;
  final ValueChanged<Offset>? onMore;
  final Widget? eventInfo;
  final bool gamesOpen;
  final VoidCallback? onToggleGames;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.chessColors.background,
      border: Border(bottom: BorderSide(color: context.chessColors.divider)),
    ),
    child: SizedBox(
      height: kPhoneGameBarHeight,
      child: Row(
        children: [
          PhoneGameIconButton(
            key: const ValueKey('phone-game-back'),
            icon: FIcons.chevronLeft,
            label: 'Back',
            onPress: onBack,
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: _PhoneGameTitleChip(
                title: title,
                open: gamesOpen,
                onPress: onToggleGames,
              ),
            ),
          ),
          if (eventInfo != null)
            SizedBox.square(
              key: const ValueKey('phone-game-event-info'),
              dimension: 44,
              child: Center(child: eventInfo),
            ),
          if (onMore case final more?)
            Builder(
              builder:
                  (buttonContext) => PhoneGameIconButton(
                    key: const ValueKey('phone-game-more'),
                    icon: FIcons.ellipsisVertical,
                    label: 'More',
                    onPress: () {
                      final box =
                          buttonContext.findRenderObject() as RenderBox?;
                      more(
                        box == null
                            ? Offset.zero
                            : box.localToGlobal(
                              box.size.bottomRight(Offset.zero),
                            ),
                      );
                    },
                  ),
            ),
          const SizedBox(width: 4),
        ],
      ),
    ),
  );
}

class _PhoneGameTitleChip extends StatelessWidget {
  const _PhoneGameTitleChip({
    required this.title,
    required this.open,
    required this.onPress,
  });

  final String title;
  final bool open;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.chessColors.foreground,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
    );
    final press = onPress;
    if (press == null) {
      return Semantics(
        header: true,
        child: Padding(padding: const EdgeInsets.only(left: 4), child: text),
      );
    }
    return Semantics(
      button: true,
      expanded: open,
      label: open ? 'Hide round games' : 'Show round games',
      child: _PhoneTappable(
        key: const ValueKey('phone-game-title'),
        onPress: press,
        builder:
            (active) => Container(
              height: 36,
              padding: const EdgeInsets.only(left: 10, right: 6),
              decoration: BoxDecoration(
                color:
                    open
                        ? context.chessColors.accent.withValues(alpha: .10)
                        : active
                        ? context.chessColors.hover
                        : context.chessColors.panel,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color:
                      open
                          ? context.chessColors.accent.withValues(alpha: .35)
                          : context.chessColors.divider,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: ExcludeSemantics(child: text)),
                  const SizedBox(width: 2),
                  AnimatedRotation(
                    turns: open ? .5 : 0,
                    duration:
                        MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                    child: Icon(
                      FIcons.chevronDown,
                      size: 20,
                      color:
                          open
                              ? context.chessColors.accent
                              : context.chessColors.secondary,
                    ),
                  ),
                ],
              ),
            ),
      ),
    );
  }
}

/// Explorer, engine, stream or flip, and the move arrows: the phone app's
/// board bar. Holding an arrow jumps to the start or the end. The Explorer is
/// also a sideways swipe on the notation away, as in the phone app; the
/// button is there because a first-time visitor would not find the swipe.
class PhoneGameBottomBar extends StatelessWidget {
  const PhoneGameBottomBar({
    super.key,
    required this.chrome,
    required this.videoAvailable,
    required this.watching,
    required this.onToggleVideo,
  });

  final PhoneGameChrome chrome;
  final bool videoAvailable;
  final bool watching;
  final VoidCallback onToggleVideo;

  @override
  Widget build(BuildContext context) {
    final explorer = chrome.explorer;
    Widget slot(Widget child) => Expanded(child: Center(child: child));
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.background,
        border: Border(top: BorderSide(color: context.chessColors.divider)),
      ),
      child: SizedBox(
        height: kPhoneGameBarHeight + 4,
        child: Row(
          children: [
            if (explorer != null)
              slot(
                ListenableBuilder(
                  listenable: explorer,
                  builder:
                      (context, _) => PhoneGameIconButton(
                        key: const ValueKey('phone-game-explorer'),
                        svg: 'assets/svgs/phone_library_nav.svg',
                        label:
                            explorer.open ? 'Hide Explorer' : 'Open Explorer',
                        selected: explorer.open,
                        onPress: explorer.toggle,
                      ),
                ),
              ),
            slot(
              PhoneGameIconButton(
                key: const ValueKey('phone-game-engine'),
                svg: SvgAsset.laptop,
                label: chrome.engineOn ? 'Pause engine' : 'Resume engine',
                selected: chrome.engineOn,
                onPress: chrome.onToggleEngine,
              ),
            ),
            slot(
              videoAvailable
                  ? PhoneGameIconButton(
                    key: const ValueKey('phone-game-video-toggle'),
                    icon: watching ? FIcons.videoOff : FIcons.video,
                    label:
                        watching
                            ? 'Turn off the live stream'
                            : 'Turn on the live stream',
                    selected: watching,
                    onPress: onToggleVideo,
                  )
                  : chrome.onAddVideo != null
                  ? PhoneGameIconButton(
                    key: const ValueKey('phone-game-add-video'),
                    icon: FIcons.video,
                    addBadge: true,
                    label: 'Add stream or analysis video',
                    onPress: chrome.onAddVideo,
                  )
                  : PhoneGameIconButton(
                    key: const ValueKey('phone-game-flip'),
                    svg: SvgAsset.refresh,
                    label: 'Flip board',
                    onPress: chrome.onFlip,
                  ),
            ),
            slot(
              PhoneGameIconButton(
                key: const ValueKey('phone-game-previous'),
                svg: SvgAsset.left_arrow,
                label: 'Previous move',
                onPress: chrome.canGoBack ? chrome.onPrevious : null,
                onLongPress: chrome.canGoBack ? chrome.onFirst : null,
              ),
            ),
            slot(
              PhoneGameIconButton(
                key: const ValueKey('phone-game-next'),
                svg: SvgAsset.right_arrow,
                label: 'Next move',
                onPress: chrome.canGoForward ? chrome.onNext : null,
                onLongPress: chrome.canGoForward ? chrome.onLast : null,
                badge: chrome.hasUnseenLiveMove,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A 44 px icon target in the phone game's bars.
class PhoneGameIconButton extends StatelessWidget {
  const PhoneGameIconButton({
    super.key,
    this.icon,
    this.svg,
    required this.label,
    required this.onPress,
    this.onLongPress,
    this.selected = false,
    this.badge = false,
    this.addBadge = false,
    this.iconSize = 22,
  }) : assert((icon == null) != (svg == null));

  final IconData? icon;
  final String? svg;
  final String label;
  final VoidCallback? onPress;
  final VoidCallback? onLongPress;
  final bool selected;
  final bool badge;
  final bool addBadge;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final enabled = onPress != null;
    return Semantics(
      button: true,
      enabled: enabled,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onPress,
      onLongPress: onLongPress,
      child: _PhoneTappable(
        onPress: onPress,
        onLongPress: onLongPress,
        builder: (active) {
          final ink =
              !enabled
                  ? context.chessColors.foreground.withValues(alpha: .28)
                  : selected
                  ? context.chessColors.accent
                  : active
                  ? context.chessColors.foreground
                  : context.chessColors.secondary;
          return SizedBox(
            width: 48,
            height: 44,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color:
                    selected
                        ? context.chessColors.accent.withValues(
                          alpha: active ? .16 : .10,
                        )
                        : active && enabled
                        ? context.chessColors.hover
                        : const Color(0x00000000),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (svg case final path?)
                    SvgPicture.asset(
                      path,
                      width: 24,
                      height: 24,
                      colorFilter: ColorFilter.mode(ink, BlendMode.srcIn),
                    )
                  else
                    Icon(icon, size: iconSize, color: ink),
                  if (badge)
                    Positioned(
                      top: 9,
                      right: 11,
                      child: SizedBox.square(
                        key: ValueKey('phone-game-live-dot'),
                        dimension: 7,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: context.chessColors.error,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                  if (addBadge)
                    Positioned(
                      top: 7,
                      right: 8,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: context.chessColors.background,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(FIcons.plus, size: 11, color: ink),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PhoneTappable extends StatelessWidget {
  const _PhoneTappable({
    super.key,
    required this.onPress,
    required this.builder,
    this.onLongPress,
  });

  final VoidCallback? onPress;
  final VoidCallback? onLongPress;
  final Widget Function(bool active) builder;

  @override
  Widget build(BuildContext context) => FTheme(
    data: context.chessColors.forui,
    child: FTappable(
      onPress: onPress,
      onLongPress: onLongPress,
      style: (style) => style.copyWith(motion: (_) => FTappableMotion.none),
      builder: (context, states, _) {
        final active =
            states.contains(WidgetState.focused) ||
            states.contains(WidgetState.pressed);
        return builder(active);
      },
    ),
  );
}

/// A player's surname as the phone app's title chip shows it: the part
/// before the comma of "Surname, Given", else the last word that is not a
/// suffix ("Jr.", "III").
@visibleForTesting
String phoneGameLastName(String fullName) {
  final name = fullName.trim();
  if (name.isEmpty) return '';
  if (name.contains(',')) {
    final last = name.split(',').first.trim();
    if (last.isNotEmpty) return last;
  }
  const suffixes = {
    'jr',
    'jr.',
    'sr',
    'sr.',
    'ii',
    'iii',
    'iv',
    'v',
    '2nd',
    '3rd',
    '4th',
    '5th',
  };
  final parts = name.split(' ').where((part) => part.isNotEmpty).toList();
  for (var i = parts.length - 1; i >= 0; i--) {
    if (!suffixes.contains(parts[i].toLowerCase())) return parts[i];
  }
  return parts.last;
}

/// "Carlsen vs Nakamura", the phone app's game title; [fallback] when the
/// game names neither player.
String phoneGameTitle({
  required String white,
  required String black,
  required String fallback,
}) {
  String side(String name) {
    final trimmed = name.trim();
    return trimmed.isEmpty || trimmed == '?' ? '' : phoneGameLastName(trimmed);
  }

  final whiteName = side(white);
  final blackName = side(black);
  if (whiteName.isEmpty && blackName.isEmpty) return fallback;
  return '${whiteName.isEmpty ? 'White' : whiteName} vs '
      '${blackName.isEmpty ? 'Black' : blackName}';
}
