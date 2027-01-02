import 'dart:async';
import 'dart:convert';

import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
// Runs on window_manager's nativeapi-backed legacy bridge.
// ignore_for_file: deprecated_member_use
import 'package:chessever/web/shims/window_manager.dart';

import 'package:chessever/desktop/services/desktop_global_search_intent.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/services/microsoft_store.dart';
import 'package:chessever/desktop/state/board_annotations.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/web/holiday_strip.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/host_platform.dart';

import 'board_3d_frame.dart';
import 'board_3d_moves.dart';
import 'board_3d_settings.dart';
import 'board_3d_studio_controls.dart';

enum BoardPresentation { flat, threeD }

/// Whether the board may follow the reader's head through the camera. The Mac
/// App Store edition has no camera entitlement and the Microsoft Store edition
/// declares no camera, so neither offers this.
bool get board3DUsesCamera => kIsWeb || !(isMacAppStore || isMicrosoftStore);

enum _BoardViewOption { flat, threeD, immersive }

enum _StudioPanel { theme, lighting, camera }

typedef Board3DPlayer = ({String name, String detail, String clock});
typedef Board3DPlayers = ({Board3DPlayer white, Board3DPlayer black});
typedef BoardPictureInPictureControl = ({VoidCallback onPress, bool selected});

final _viewControlPointers = Expando<bool>();

/// The board's parent uses a raw pointer listener to clear annotations. UI
/// controls mark the original event before it bubbles to that listener.
bool boardViewControlHandled(PointerDownEvent event) =>
    _viewControlPointers[event.original ?? event] == true;

Widget boardViewControlRegion(Widget child) => Listener(
  behavior: HitTestBehavior.opaque,
  onPointerDown:
      (event) => _viewControlPointers[event.original ?? event] = true,
  child: child,
);

String? board3DMoveGlyph(String? classification) => switch (classification) {
  'brilliant' => '‼',
  'goodMove' => '!',
  'bestMove' => '★',
  'missedWin' => '×',
  'mistake' => '?',
  'blunder' => '⁇',
  'inaccuracy' => '?!',
  'bookMove' => '▤',
  'forced' => '□',
  _ => null,
};

final board3DExportingProvider = StateProvider.autoDispose.family<bool, String>(
  (ref, workspace) => false,
);

final boardPresentationProvider = StateProvider.autoDispose
    .family<BoardPresentation, String>(
      (ref, workspace) => BoardPresentation.flat,
    );

// A fresh token lets the selector request 3D again after a renderer failure.
final _boardViewRequests = StateProvider.autoDispose
    .family<({_BoardViewOption view, Object token})?, String>((ref, _) => null);
final _boardViewFailed = StateProvider.autoDispose.family<bool, String>(
  (ref, _) => false,
);

/// A compact toolbar menu for game tabs, or a full selector on embedded boards.
class DesktopBoardViewSelector extends ConsumerWidget {
  const DesktopBoardViewSelector({
    super.key,
    required this.workspace,
    this.toolbar = false,
  });

  final String workspace;
  final bool toolbar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!board3DFrameSupported) return const SizedBox.shrink();
    final threeD =
        ref.watch(boardPresentationProvider(workspace)) ==
        BoardPresentation.threeD;
    final failed = ref.watch(_boardViewFailed(workspace));
    final view = threeD ? _BoardViewOption.threeD : _BoardViewOption.flat;
    const labels = {
      _BoardViewOption.flat: '2D',
      _BoardViewOption.threeD: '3D',
      _BoardViewOption.immersive: 'Immersive',
    };
    void request(_BoardViewOption option) {
      ref.read(_boardViewRequests(workspace).notifier).state = (
        view: option,
        token: Object(),
      );
    }

    if (toolbar) {
      return _BoardViewMenu(
        view: view,
        failed: failed,
        labels: labels,
        onSelect: request,
      );
    }
    return Semantics(
      label: failed ? 'Retry 3D' : 'Board view',
      child: FTheme(
        data: context.chessColors.forui,
        child: SizedBox(
          width: 128,
          child: FSelect<_BoardViewOption>.rich(
            key: ValueKey(view),
            initialValue: view,
            autoHide: true,
            label: Text(failed ? 'Retry 3D' : 'View'),
            format: (option) => labels[option]!,
            children: [
              for (final MapEntry(:key, :value) in labels.entries)
                FSelectItem<_BoardViewOption>.raw(
                  value: key,
                  child: _viewMenuItem(value, key == view),
                ),
            ],
            onChange: (next) {
              if (next != null && context.mounted) {
                request(next);
              }
            },
          ),
        ),
      ),
    );
  }

  Widget _viewMenuItem(String label, bool selected) {
    final item = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(child: Text(label, maxLines: 1)),
        if (selected) const Icon(Icons.check, size: 14),
      ],
    );
    return board3DControlShield(boardViewControlRegion(item));
  }
}

// The field is intentionally small. A separate popover keeps longer options
// such as Immersive readable even on a narrow analysis rail.
class _BoardViewMenu extends StatefulWidget {
  const _BoardViewMenu({
    required this.view,
    required this.failed,
    required this.labels,
    required this.onSelect,
  });

  final _BoardViewOption view;
  final bool failed;
  final Map<_BoardViewOption, String> labels;
  final ValueChanged<_BoardViewOption> onSelect;

  @override
  State<_BoardViewMenu> createState() => _BoardViewMenuState();
}

class _BoardViewMenuState extends State<_BoardViewMenu>
    with SingleTickerProviderStateMixin {
  late final _controller = FPopoverController(vsync: this);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.view == _BoardViewOption.threeD;
    final ink =
        active ? context.chessColors.accent : context.chessColors.secondary;
    return FTheme(
      data: context.chessColors.forui,
      child: FPopover(
        controller: _controller,
        childAnchor: Alignment.topCenter,
        popoverAnchor: Alignment.bottomCenter,
        spacing: const FPortalSpacing(6),
        popoverBuilder:
            (context, _) => board3DControlShield(
              boardViewControlRegion(
                SizedBox(
                  width: 190,
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final entry in widget.labels.entries)
                          FButton.raw(
                            style: FButtonStyle.ghost(),
                            onPress: () {
                              _controller.hide();
                              widget.onSelect(entry.key);
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      widget.failed &&
                                              entry.key ==
                                                  _BoardViewOption.threeD
                                          ? 'Retry 3D'
                                          : entry.value,
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: context.chessColors.foreground,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  if (widget.view == entry.key)
                                    Icon(
                                      Icons.check,
                                      size: 15,
                                      color: context.chessColors.accent,
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        child: DesktopTooltip(
          message:
              widget.failed ? 'Retry 3D' : 'Board view · 2D, 3D or immersive',
          child: Semantics(
            button: true,
            label: 'Board view',
            value: widget.labels[widget.view],
            child: SizedBox(
              width: 58,
              height: 36,
              child: Material(
                color:
                    active
                        ? context.chessColors.accent.withValues(alpha: .10)
                        : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  hoverColor: context.chessColors.hover,
                  onTap: _controller.toggle,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        widget.failed
                            ? Icons.refresh
                            : Icons.view_in_ar_outlined,
                        color: ink,
                        size: 17,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '3D',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                      Icon(Icons.expand_more, color: ink, size: 13),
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

typedef Board3DFrameBuilder =
    Widget Function(
      String stateMessage,
      Stream<String> commands,
      ValueChanged<String> onMessage,
      bool interactive,
    );

final board3DFrameBuilderProvider = Provider<Board3DFrameBuilder>(
  (ref) =>
      (stateMessage, commands, onMessage, interactive) => Board3DFrame(
        stateMessage: stateMessage,
        commands: commands,
        onMessage: onMessage,
        interactive: interactive,
      ),
);

typedef Board3DAnnotation =
    void Function(Square from, Square to, AnnotationColor color);

class DesktopBoardPresentation extends ConsumerStatefulWidget {
  const DesktopBoardPresentation({
    super.key,
    required this.workspace,
    required this.game,
    required this.pieces,
    required this.orientation,
    required this.premove,
    required this.premovesEnabled,
    required this.shapes,
    required this.highlights,
    required this.onMove,
    required this.onPremove,
    required this.flatBoard,
    this.showInlineViewSelector = true,
    this.onAnnotation,
    this.onPrimaryInput,
    this.onStep,
    this.onJump,
    this.onPreviousBoard,
    this.onNextBoard,
    this.onFlip,
    this.onPlayPause,
    this.pictureInPictureControl,
    this.badge,
    this.badgeSquare,
    this.players,
    this.loserKing,
    this.drawKings = const [],
  });

  final String workspace;
  final bool showInlineViewSelector;
  final cg.GameData game;
  final cg.Pieces pieces;
  final Side orientation;
  final Move? premove;
  final bool premovesEnabled;
  final Iterable<cg.Shape> shapes;
  final Map<Square, cg.SquareHighlight> highlights;
  final void Function(Move, {bool? viaDragAndDrop}) onMove;
  final ValueChanged<Move?> onPremove;
  final Widget flatBoard;
  final Board3DAnnotation? onAnnotation;
  final VoidCallback? onPrimaryInput;
  final ValueChanged<int>? onStep;
  final ValueChanged<int>? onJump;
  final VoidCallback? onPreviousBoard;
  final VoidCallback? onNextBoard;
  final VoidCallback? onFlip;
  final VoidCallback? onPlayPause;
  final BoardPictureInPictureControl? pictureInPictureControl;
  final String? badge;
  final Square? badgeSquare;
  final Board3DPlayers? players;
  final Square? loserKing;
  final List<Square> drawKings;

  @override
  ConsumerState<DesktopBoardPresentation> createState() =>
      _DesktopBoardPresentationState();
}

class _DesktopBoardPresentationState
    extends ConsumerState<DesktopBoardPresentation>
    with
        WidgetsBindingObserver,
        WindowListener,
        SingleTickerProviderStateMixin {
  final _settings = Board3DSettings.instance;
  final _commands = StreamController<String>.broadcast();
  final _overlay = OverlayPortalController();
  final _focus = FocusNode(debugLabel: '3D chessboard');
  final _frameKey = GlobalKey();
  final _studioFooterKey = GlobalKey();
  final _cameraStatus = ValueNotifier<String>('');
  final _cameraDistance = ValueNotifier<double?>(null);
  final _diagnosticsText = ValueNotifier<String>('');
  final _matchableEdge = ValueNotifier<String?>(null);
  late final _studioPopover = FPopoverController(vsync: this);
  _StudioPanel? _studioPanel;
  String _cameraPhase = 'off';
  double? _calibratedHeadRange;
  String? _calibrationSource;
  bool _showStudioSettings = false;
  String _studioCopyStatus = '';
  bool _immersive = false;
  bool _ownsFullScreen = false;
  bool _enteringFullScreen = false;
  late final VoidCallback _removeFullscreenListener;
  late final VoidCallback _removePageFocusListener;
  bool _foreground = true;
  bool _windowFocused = true;
  bool _ready = false;
  bool _camera = false;
  bool _diagnostics = false;
  bool _modal = false;
  bool _autoRotate = false;
  bool _shadows = true;
  String _themeStatus = 'classic';
  bool _immersiveUsesClassic = false;

  String get _theme =>
      _immersive && _immersiveUsesClassic ? 'classic' : _settings.theme;
  String _cameraPreset = 'white';
  String _lighting = 'studio';
  double _brightness = 1;
  double _direction = 145;
  double _softness = 60;
  double _fov = 36;
  double _zoomFactor = 1;
  int _viewKey = 0;
  int _zoomKey = 0;
  int _resetKey = 0;
  int _revision = 0;
  Square? _selected;
  Timer? _loading;
  bool _promoting = false;

  bool get _nativeWindow => hostIsMacOS || hostIsWindows || hostIsLinux;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_nativeWindow) windowManager.addListener(this);
    _removeFullscreenListener = listenForBoard3DFullScreenExit(
      onWindowLeaveFullScreen,
    );
    _removePageFocusListener = listenForBoard3DPageFocus(_setForeground);
    _settings.addListener(_settingsChanged);
    _studioPopover.addListener(_studioPopoverChanged);
    unawaited(_settings.load());
    if (_isThreeD) _startTimer();
  }

  bool get _isThreeD =>
      ref.read(boardPresentationProvider(widget.workspace)) ==
      BoardPresentation.threeD;

  void _settingsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // On the website a press on the 3D board moves the focus into its frame,
    // which Flutter reports as inactive although the visitor is still here.
    _setForeground(
      state == AppLifecycleState.resumed ||
          (state == AppLifecycleState.inactive && board3DPageHasFocus()),
    );
  }

  void _setForeground(bool foreground) {
    if (!mounted || _foreground == foreground) return;
    setState(() => _foreground = foreground);
    if (!foreground) _stopCamera();
  }

  @override
  void onWindowBlur() {
    if (!_windowFocused) return;
    setState(() => _windowFocused = false);
    _stopCamera();
  }

  @override
  void onWindowFocus() {
    if (!_windowFocused) setState(() => _windowFocused = true);
  }

  @override
  void didUpdateWidget(DesktopBoardPresentation oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.game;
    final current = widget.game;
    if (previous.fen != current.fen ||
        previous.playerSide != current.playerSide ||
        previous.sideToMove != current.sideToMove ||
        oldWidget.orientation != widget.orientation ||
        oldWidget.workspace != widget.workspace) {
      _revision++;
      // A live opponent move may arrive while a square is selected. Keep an
      // owned selection only if it still has destinations in the new position.
      if (_selected case final selected?) {
        if (_moves.destinations(selected).isEmpty) _selected = null;
      }
    }
  }

  Board3DMoves get _moves => Board3DMoves(
    widget.game,
    widget.pieces,
    premovesEnabled: widget.premovesEnabled,
  );

  void _command(String command) {
    _commands.add(jsonEncode({'type': command}));
  }

  void _startTimer() {
    _loading?.cancel();
    _loading = Timer(const Duration(seconds: 15), () {
      if (mounted && !_ready) _fallback();
    });
  }

  void _fallback() {
    if (!_isThreeD) return;
    _loading?.cancel();
    _stopCamera();
    _closeStudio();
    if (_immersive) _overlay.hide();
    _leaveFullScreen();
    setState(() {
      _ready = false;
      _immersive = false;
      _selected = null;
    });
    ref.read(_boardViewFailed(widget.workspace).notifier).state = true;
    ref.read(boardPresentationProvider(widget.workspace).notifier).state =
        BoardPresentation.flat;
  }

  void _choose(BoardPresentation view, {bool immersive = false}) {
    final already3D = _isThreeD;
    _closeStudio();
    if (view == BoardPresentation.flat) {
      _stopCamera();
      if (_immersive) _overlay.hide();
      _loading?.cancel();
      setState(() {
        _selected = null;
        _ready = false;
        _immersive = false;
        _revision++;
      });
    } else {
      if (_immersive != immersive) {
        _stopCamera();
        if (immersive) {
          _overlay.show();
        } else {
          _overlay.hide();
        }
      }
      setState(() {
        if (immersive && !_immersive) _immersiveUsesClassic = true;
        _immersive = immersive;
        if (!already3D) _ready = false;
      });
      ref.read(_boardViewFailed(widget.workspace).notifier).state = false;
      if (!already3D) _startTimer();
    }
    ref.read(boardPresentationProvider(widget.workspace).notifier).state = view;
    if (immersive) {
      unawaited(_enterFullScreen());
    } else {
      _leaveFullScreen();
    }
    _focus.requestFocus();
  }

  Future<void> _enterFullScreen() async {
    if (_enteringFullScreen || _ownsFullScreen) return;
    _enteringFullScreen = true;
    final entered = await enterBoard3DFullScreen();
    _enteringFullScreen = false;
    if (!entered) return;
    if (!mounted || !_immersive) {
      await leaveBoard3DFullScreen();
      return;
    }
    _ownsFullScreen = true;
  }

  void _leaveFullScreen() {
    if (!_ownsFullScreen) return;
    _ownsFullScreen = false;
    unawaited(leaveBoard3DFullScreen());
  }

  @override
  void onWindowLeaveFullScreen() {
    if (!_ownsFullScreen) return;
    _ownsFullScreen = false;
    // A camera permission prompt can close browser fullscreen while the
    // immersive board remains mounted and useful in the viewport.
    if (mounted && _immersive && !_camera) _choose(BoardPresentation.threeD);
  }

  void _stopCamera() {
    if (!_camera) return;
    _command('stopCamera');
    _camera = false;
    _cameraPhase = 'off';
    _calibratedHeadRange = null;
    _calibrationSource = null;
    _cameraDistance.value = null;
    _cameraStatus.value = '';
    _diagnosticsText.value = '';
    _matchableEdge.value = null;
  }

  void _startCamera() {
    if (!board3DUsesCamera ||
        !_ready ||
        _camera ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    final workspace = widget.workspace;
    unawaited(
      _withModal(
        () => showDesktopDialog<void>(
          context,
          builder:
              (dialogContext) => Center(
                child: board3DControlShield(
                  FDialog.raw(
                    constraints: const BoxConstraints(maxWidth: 440),
                    semanticsLabel: 'Your camera stays private',
                    style:
                        (style) => style.copyWith(
                          decoration: BoxDecoration(
                            color: dialogContext.chessColors.studioSurface,
                            border: Border.all(
                              color: dialogContext.chessColors.studioOutline,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x88000000),
                                blurRadius: 50,
                              ),
                            ],
                          ),
                        ),
                    builder:
                        (_, _) => SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Your camera stays private',
                                style: TextStyle(
                                  color:
                                      dialogContext.chessColors.studioHeading,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Hologram uses your camera to adjust the board as you move your head. Video and face tracking are processed locally on your device. Nothing is recorded or transmitted to a server.',
                                style: TextStyle(
                                  color: dialogContext.chessColors.studioText,
                                  fontSize: 14,
                                  height: 1.6,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                '$board3DCameraPermissionPrompt You can stop the camera at any time using the Depth View switch.',
                                style: TextStyle(
                                  color: dialogContext.chessColors.studioText,
                                  fontSize: 14,
                                  height: 1.6,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Align(
                                alignment: Alignment.centerRight,
                                child: Wrap(
                                  alignment: WrapAlignment.end,
                                  spacing: 12,
                                  runSpacing: 8,
                                  children: [
                                    _studioButton(
                                      'Cancel',
                                      () => Navigator.pop(dialogContext),
                                      outlined: true,
                                    ),
                                    _studioButton(
                                      'Continue to camera',
                                      () {
                                        Navigator.pop(dialogContext);
                                        if (!mounted ||
                                            !_ready ||
                                            workspace != widget.workspace ||
                                            !_foreground ||
                                            !_windowFocused ||
                                            !TickerMode.valuesOf(
                                              context,
                                            ).enabled ||
                                            !_isThreeD) {
                                          return;
                                        }
                                        setState(() {
                                          _camera = true;
                                          _cameraPhase = 'starting';
                                          _autoRotate = false;
                                        });
                                        _cameraStatus.value =
                                            'Starting camera…';
                                        _command('startCamera');
                                      },
                                      emphasized: true,
                                      outlined: true,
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
      ),
    );
  }

  Future<T?> _withModal<T>(Future<T?> Function() show) async {
    setState(() => _modal = true);
    try {
      return await show();
    } finally {
      if (mounted) {
        setState(() => _modal = false);
      }
    }
  }

  void _onMessage(String wire) {
    if (!mounted || !_isThreeD || wire.length > 16384) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(wire);
    } on FormatException {
      return;
    }
    if (decoded is! Map<String, dynamic>) return;
    if (decoded['type'] == 'error') {
      _fallback();
    } else if (decoded['type'] == 'ready') {
      _loading?.cancel();
      setState(() => _ready = true);
    } else if (decoded['type'] == 'camera') {
      final message = decoded['message'];
      if (message is String) _cameraStatus.value = message;
      final phase = decoded['phase'];
      if (phase is String && phase != _cameraPhase) {
        setState(() => _cameraPhase = phase);
      }
      final distance = decoded['distance'];
      _cameraDistance.value = distance is num ? distance.toDouble() : null;
    } else if (decoded['type'] == 'cameraStopped') {
      setState(() {
        _camera = false;
        _calibratedHeadRange = null;
        _calibrationSource = null;
      });
      _cameraDistance.value = null;
      _diagnosticsText.value = '';
      _matchableEdge.value = null;
    } else if (decoded['type'] == 'edgeMatched') {
      unawaited(
        _settings.change(() {
          _settings.tuning['headRange'] = 0;
          _settings.tuning['horizontal'] = 1;
          _settings.strength = 1;
        }),
      );
    } else if (decoded['type'] == 'diagnostics') {
      final range = decoded['headRange'];
      final source = decoded['calibrationSource'];
      final halfRange =
          range is num && range.isFinite ? range.toDouble() : null;
      final calibration =
          source == 'edge' || source == 'camera' ? source as String : null;
      if (_calibratedHeadRange != halfRange ||
          _calibrationSource != calibration) {
        setState(() {
          _calibratedHeadRange = halfRange;
          _calibrationSource = calibration;
        });
      }
      final edge = decoded['edge'];
      _matchableEdge.value =
          edge == 'left' || edge == 'right' ? edge as String : null;
      final fps = decoded['fps'];
      final inference = decoded['inferenceMs'];
      final latency = decoded['latencyMs'];
      final samples = decoded['calibrationSamples'];
      final view = decoded['view'];
      final travel = view is Map<String, dynamic> ? view['travelPixels'] : null;
      if (fps is num &&
          inference is num &&
          latency is num &&
          samples is num &&
          travel is num) {
        _diagnosticsText.value =
            '${fps.round()} fps · ${inference.round()} ms inference · '
            '${latency.round()} ms latency · $samples/12 samples · '
            '${travel.round()} px projection travel';
      }
    } else if (decoded['type'] == 'theme') {
      final status = decoded['status'];
      if (status is String) setState(() => _themeStatus = status);
    } else if (_ready &&
        !_modal &&
        _foreground &&
        _windowFocused &&
        !ref.read(board3DExportingProvider(widget.workspace)) &&
        TickerMode.valuesOf(context).enabled) {
      final type = decoded['type'];
      if (type == 'key') {
        _key(decoded);
      } else if (decoded['revision'] == _revision) {
        if (type == 'primaryDown') {
          widget.onPrimaryInput?.call();
          return;
        }
        final from = _square(decoded['from']);
        final to = _square(decoded['to']);
        if (from == null) return;
        if (type == 'square') {
          // A fast flick on the web can coalesce pointermove away so the 3D
          // frame reports drag: false even though pointerdown and pointerup
          // landed on different squares. Treat cross-square releases from a
          // movable origin as a drag so quick flicks land reliably.
          final isDrag = decoded['drag'] == true || (to != null && to != from);
          unawaited(_pick(from, to, drag: isDrag));
        } else if (type == 'annotation' && to != null) {
          widget.onAnnotation?.call(
            from,
            to,
            pickAnnotationColor(
              shiftOrControl:
                  decoded['shift'] == true || decoded['control'] == true,
              altOrMeta: decoded['alt'] == true || decoded['meta'] == true,
            ),
          );
        }
      }
    }
  }

  static Square? _square(Object? raw) {
    if (raw is! String || !RegExp(r'^[a-h][1-8]$').hasMatch(raw)) return null;
    return Square.fromName(raw);
  }

  Future<void> _pick(Square from, Square? to, {required bool drag}) async {
    if (_promoting) return;
    final orig = drag ? from : _selected;
    final move = orig == null || to == null ? null : _moves.resolve(orig, to);
    if (move == null) {
      setState(() {
        _selected =
            !drag &&
                    to != null &&
                    to != orig &&
                    _moves.destinations(to).isNotEmpty
                ? to
                : null;
      });
      if (!drag && _selected == null && widget.premove != null) {
        widget.onPremove(null);
      }
      return;
    }
    setState(() => _selected = null);
    switch (move.kind) {
      case Board3DMoveKind.move:
        widget.onMove(move.move, viaDragAndDrop: drag);
      case Board3DMoveKind.premove:
        widget.onPremove(move.move);
      case Board3DMoveKind.promotion:
        final revision = _revision;
        _promoting = true;
        final role = await _withModal(
          () => showDesktopDialog<Role>(
            context,
            width: 320,
            builder:
                (dialogContext) => Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Promote pawn'),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final role in [
                            Role.queen,
                            Role.rook,
                            Role.bishop,
                            Role.knight,
                          ])
                            DesktopDialogButton(
                              label: _title(role.name),
                              onPress: () => Navigator.pop(dialogContext, role),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
          ),
        );
        _promoting = false;
        if (mounted && revision == _revision && role != null) {
          widget.onMove(move.move.withPromotion(role), viaDragAndDrop: drag);
        }
    }
  }

  void _key(Map<String, dynamic> key) {
    final code = key['code'];
    if (code == 'KeyF' && (key['meta'] == true || key['control'] == true)) {
      Actions.maybeInvoke(context, const DesktopGlobalSearchIntent());
      return;
    }
    if (key['meta'] == true ||
        key['control'] == true ||
        key['alt'] == true ||
        key['shift'] == true) {
      return;
    }
    switch (code) {
      case 'Escape':
        if (_studioPanel != null) {
          _closeStudio();
        } else if (_immersive) {
          _choose(BoardPresentation.threeD);
        }
      case 'ArrowLeft':
        widget.onStep?.call(-1);
      case 'ArrowRight':
        widget.onStep?.call(1);
      case 'ArrowUp' || 'Home':
        widget.onJump?.call(-1);
      case 'ArrowDown' || 'End':
        widget.onJump?.call(1);
      case 'KeyF':
        widget.onFlip?.call();
      case 'Space':
        widget.onPlayPause?.call();
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    if (_studioPanel != null) {
      _closeStudio();
    } else if (_immersive) {
      _choose(BoardPresentation.threeD);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  static Map<String, int> _projectedSquare(Square square) => {
    'file': square.file,
    'rank': 7 - square.rank,
  };

  static String _color(Color color) =>
      '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';

  static Map<String, Object> _shape(cg.Shape shape) {
    final (from, to, color) = switch (shape) {
      cg.Arrow(:final orig, :final dest, :final color) => (orig, dest, color),
      cg.Circle(:final orig, :final color) => (orig, orig, color),
      cg.PieceShape(:final orig, :final color, :final opacity) => (
        orig,
        orig,
        (color ?? const Color(0xff9ab5be)).withValues(alpha: opacity),
      ),
    };
    return {
      'from': from.name,
      'to': to.name,
      'color': _color(color),
      'alpha': color.a,
      'scale': shape.scale,
    };
  }

  Iterable<cg.Shape> _shapes() sync* {
    yield* widget.shapes;
    if (widget.premove case final NormalMove move) {
      const color = Color(0xD89670EA);
      if (move.from != move.to) {
        yield cg.Arrow(orig: move.from, dest: move.to, color: color);
      }
    }
  }

  String _stateMessage(BuildContext context) {
    final game = widget.game;
    final moves = _moves;
    final selected = _selected;
    return jsonEncode({
      'type': 'state',
      'value': {
        'active':
            _foreground &&
            _windowFocused &&
            !ref.read(board3DExportingProvider(widget.workspace)) &&
            TickerMode.valuesOf(context).enabled,
        'revision': _revision,
        'cutKey': widget.workspace,
        'fen': game.fen,
        'flipped': widget.orientation == Side.black,
        'coordinates': true,
        'animMs': MediaQuery.disableAnimationsOf(context) ? 0 : 180,
        'lastMove': game.lastMove?.uci,
        'checkSquare': game.kingSquareInCheck?.name,
        'selected': selected?.name,
        'destinations':
            selected == null
                ? const []
                : moves
                    .destinations(selected)
                    .map((square) => square.name)
                    .toList(),
        'hasPremove': widget.premove != null,
        'movable': [
          for (final square in widget.pieces.keys)
            if (moves.destinations(square).isNotEmpty) square.name,
        ],
        'shapes': _shapes().map(_shape).toList(),
        'highlights': [
          for (final entry in widget.highlights.entries)
            if (entry.value.details.solidColor case final color?)
              {
                'square': entry.key.name,
                'color': _color(color),
                'alpha': color.a,
              },
        ],
        'canAnnotate': widget.onAnnotation != null,
        'badge': widget.badge,
        'badgeSquare': widget.badgeSquare?.name,
        if (widget.loserKing case final loser?)
          'ending': {'kind': 'win', 'loser': _projectedSquare(loser)}
        else if (widget.drawKings.isNotEmpty)
          'ending': {
            'kind': 'draw',
            'kings': widget.drawKings.map(_projectedSquare).toList(),
          },
        'immersive': _immersive,
        if (widget.players case final players?)
          'players': {
            'white': _bezelPlayer(players.white, Side.white),
            'black': _bezelPlayer(players.black, Side.black),
          },
        'resetKey': _resetKey,
        'studio': {
          'theme': _theme,
          'fov': _fov,
          'autoRotate': _autoRotate,
          'view': {'preset': _cameraPreset, 'key': _viewKey},
          'zoom': {'factor': _zoomFactor, 'key': _zoomKey},
          'lighting': {
            'preset': _lighting,
            'brightness': _brightness,
            'direction': _direction,
            'shadows': _shadows,
            'softness': _softness,
          },
        },
        'diagnostics': _diagnostics,
        'projection': _settings.projection,
        'screen': {
          'recess': _settings.recess,
          'background': _settings.background,
        },
        'strength': _settings.strength,
        'tuning': _settings.tuning,
      },
    });
  }

  Map<String, Object> _bezelPlayer(Board3DPlayer player, Side side) => {
    'name': player.name,
    'detail': player.detail,
    'clock': player.clock,
    'active': player.clock.isNotEmpty && widget.game.sideToMove == side,
  };

  static String _title(String value) =>
      value[0].toUpperCase() + value.substring(1);

  Widget _button(
    String label,
    VoidCallback? onPress, {
    bool active = false,
    bool fillWidth = false,
  }) => DesktopDialogButton(
    label: label,
    onPress: onPress,
    fillWidth: fillWidth,
    tone:
        active
            ? DesktopDialogButtonTone.primary
            : DesktopDialogButtonTone.secondary,
  );

  void _studioPopoverChanged() {
    if (_studioPopover.status.isDismissed && _studioPanel != null) {
      setState(() {
        _studioPanel = null;
        _showStudioSettings = false;
        _studioCopyStatus = '';
      });
    }
  }

  void _toggleStudio(_StudioPanel panel) {
    if (_studioPanel == panel &&
        _studioPopover.status != AnimationStatus.reverse) {
      _closeStudio();
      return;
    }
    setState(() => _studioPanel = panel);
    unawaited(_studioPopover.show());
  }

  void _closeStudio() {
    if (_studioPanel != null) unawaited(_studioPopover.hide());
  }

  VoidCallback? get _depthAction =>
      !_ready || MediaQuery.disableAnimationsOf(context)
          ? null
          : _camera
          ? () => setState(_stopCamera)
          : _startCamera;

  Widget _studioOptions(_StudioPanel panel, double maxHeight) {
    final camera = panel == _StudioPanel.camera;
    return SizedBox(
      width: 310,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: DefaultTextStyle.merge(
          style: TextStyle(
            color: context.chessColors.studioText,
            fontSize: 12,
            height: 1.35,
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      camera
                          ? (board3DUsesCamera ? 'Camera' : 'View')
                          : 'Lighting',
                      style: TextStyle(
                        color: context.chessColors.studioHeading,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Semantics(
                      label:
                          camera
                              ? (board3DUsesCamera
                                  ? 'Close camera options'
                                  : 'Close view options')
                              : 'Close lighting options',
                      button: true,
                      onTap: _closeStudio,
                      excludeSemantics: true,
                      child: _studioButton(
                        '',
                        _closeStudio,
                        icon: FIcons.x,
                        height: 32,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView(
                    key: ValueKey(panel),
                    primary: false,
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    children: camera ? _cameraOptions() : _lightingOptions(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _lightingOptions() => [
    _presets(
      const {'studio': 'Studio', 'dramatic': 'Dramatic', 'soft': 'Soft'},
      _lighting,
      (choice) => setState(() => _lighting = choice),
    ),
    const SizedBox(height: 10),
    Board3DStudioRange(
      label: 'Brightness',
      value: _brightness,
      min: .3,
      max: 2,
      unit: '×',
      divisions: 17,
      precision: 1,
      onChanged: (value) => setState(() => _brightness = value),
    ),
    Board3DStudioRange(
      label: 'Light direction',
      value: _direction,
      min: 0,
      max: 360,
      unit: '°',
      divisions: 360,
      precision: 0,
      onChanged: (value) => setState(() => _direction = value),
    ),
    _check(
      'Cast shadows',
      _shadows,
      (value) => setState(() => _shadows = value),
    ),
    Board3DStudioRange(
      label: 'Shadow softness',
      value: _softness,
      min: 0,
      max: 100,
      unit: '%',
      divisions: 100,
      precision: 0,
      onChanged: _shadows ? (value) => setState(() => _softness = value) : null,
    ),
    Align(
      alignment: Alignment.centerLeft,
      child: _studioButton(
        'Reset lighting',
        () => setState(() {
          _lighting = 'studio';
          _brightness = 1;
          _direction = 145;
          _shadows = true;
          _softness = 60;
        }),
      ),
    ),
  ];

  List<Widget> _cameraOptions() => [
    if (board3DUsesCamera) ..._hologramOptions(),
    _presets(
      _cameraLabels,
      _cameraPreset,
      (choice) => setState(() => _setCameraPreset(choice)),
    ),
    if (board3DUsesCamera) ..._trackingOptions(),
    Board3DStudioRange(
      label: 'Perspective',
      value: _fov,
      min: 25,
      max: 65,
      divisions: 40,
      unit: '°',
      precision: 0,
      onChanged: (value) => setState(() => _fov = value),
    ),
    _check(
      'Auto-rotate',
      _autoRotate,
      _camera || MediaQuery.disableAnimationsOf(context)
          ? null
          : (value) => setState(() => _autoRotate = value),
    ),
    _help(
      'Drag pieces to move. Drag empty space or hold Alt to rotate. Scroll or pinch to zoom.',
    ),
  ];

  List<Widget> _hologramOptions() => [
    Text(
      'Virtual Hologram',
      style: TextStyle(
        color: context.chessColors.studioHeading,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    ),
    _help(
      'Use your camera to look around the pieces. Video is processed on this device and is not uploaded.',
    ),
    Align(
      alignment: Alignment.centerLeft,
      child: _studioButton(
        _camera ? 'Stop camera' : 'Enable camera hologram',
        _depthAction,
        icon: FIcons.scanFace,
        selected: _camera,
      ),
    ),
    ValueListenableBuilder(
      valueListenable: _cameraStatus,
      builder:
          (_, status, _) => _help(
            MediaQuery.disableAnimationsOf(context)
                ? 'Turn off reduced motion to enable head tracking.'
                : status.isEmpty
                ? 'Move your head to look around the pieces.'
                : status,
          ),
    ),
    if (_camera && _cameraPhase != 'starting')
      _studioButton(
        'Recenter my position',
        () => _command('recenter'),
        icon: FIcons.scanFace,
        selected: true,
        outlined: true,
      ),
    ValueListenableBuilder(
      valueListenable: _cameraDistance,
      builder:
          (_, distance, _) =>
              distance == null
                  ? const SizedBox.shrink()
                  : _help('Relative distance: ${distance.toStringAsFixed(2)}×'),
    ),
  ];

  List<Widget> _trackingOptions() => [
    _depthTuning(),
    _check(
      'Show camera & diagnostics',
      _diagnostics,
      (value) => setState(() => _diagnostics = value),
    ),
    if (_diagnostics)
      ValueListenableBuilder(
        valueListenable: _diagnosticsText,
        builder:
            (_, info, _) => Container(
              decoration: BoxDecoration(
                color:
                    context.chessColors.isLight
                        ? context.chessColors.background
                        : const Color(0xff1b201f),
                border: Border.all(
                  color:
                      context.chessColors.isLight
                          ? context.chessColors.edge
                          : const Color(0xff455148),
                ),
              ),
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Tracking diagnostics',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Text(info.isEmpty ? 'Waiting for camera frames' : info),
                ],
              ),
            ),
      ),
  ];

  Widget _depthTuning() {
    final window = _settings.projection == 'window';
    final automatic = _settings.tuning['headRange'] == 0;
    final boundary = window ? 'window' : 'board';
    void save(VoidCallback apply) => unawaited(_settings.change(apply));

    Widget tuning(String key, String unit, {String? label}) {
      final range = board3DTrackingRanges.firstWhere(
        (range) => range.key == key,
      );
      return Board3DStudioRange(
        label: label ?? range.label,
        value: _settings.tuning[key]!,
        min: range.min,
        max: range.max,
        divisions: range.divisions,
        unit: unit,
        editable: true,
        onChanged: (value) => save(() => _settings.tuning[key] = value),
      );
    }

    final strength = Board3DStudioRange(
      label: window ? 'Tracking scale' : 'Depth strength',
      value: _settings.strength,
      min: .25,
      max: 1.5,
      divisions: 25,
      unit: '×',
      editable: true,
      onChanged: (value) => save(() => _settings.strength = value),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Depth tuning',
            style: TextStyle(
              color: context.chessColors.studioAccent,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
          _help('Changes apply live and are saved on this device.'),
          Wrap(
            spacing: 4,
            children: [
              if (!window)
                _studioButton(
                  'Try steady framing',
                  () => save(() {
                    _settings.tuning['positionLock'] = 100;
                    _settings.tuning['sizeLock'] = 100;
                    _settings.tuning['distanceGain'] = 0;
                  }),
                  outlined: true,
                  height: 32,
                ),
              _studioButton(
                'Reset tuning',
                () {
                  save(() {
                    for (final range in board3DTrackingRanges) {
                      if (!window ||
                          const {
                            'smoothingMs',
                            'lateralDeadzone',
                            'distanceDeadzone',
                            'headRange',
                          }.contains(range.key)) {
                        _settings.tuning[range.key] = range.initial;
                      }
                    }
                    if (window) _settings.recess = 5;
                    _settings.strength = 1;
                  });
                  _command('resetHeadMapping');
                },
                outlined: true,
                height: 32,
              ),
            ],
          ),
          FAccordion(
            children: [
              if (window)
                _tuningGroup(
                  'Screen window',
                  initiallyExpanded: true,
                  children: [
                    strength,
                    Board3DStudioRange(
                      label: 'Recess behind glass',
                      value: _settings.recess,
                      min: 2,
                      max: 30,
                      divisions: 28,
                      unit: '%',
                      editable: true,
                      onChanged:
                          (value) => save(() => _settings.recess = value),
                    ),
                    _help(
                      'Tracking scale adjusts all three directions. Recess sets the space from the glass to the nearest piece.',
                    ),
                  ],
                )
              else ...[
                _tuningGroup(
                  'Board stability',
                  initiallyExpanded: true,
                  children: [
                    tuning('positionLock', '%'),
                    tuning('sizeLock', '%'),
                    tuning('distanceGain', '×'),
                    _help(
                      'Position lock steadies the frame’s center. Size lock holds its width. Distance response 0 ignores forward and back motion.',
                    ),
                  ],
                ),
                _tuningGroup(
                  'Perspective response',
                  children: [
                    strength,
                    tuning('horizontal', '×'),
                    tuning('vertical', '×'),
                    tuning('anchorDepth', '%'),
                    tuning('closerLimit', '%'),
                    tuning('fartherLimit', '%'),
                    _help(
                      'Anchor depth moves the fixed window plane. Travel limits cap distance movement as a percentage of the original camera distance.',
                    ),
                  ],
                ),
              ],
              _tuningGroup(
                'Tracking & alignment',
                children: [
                  tuning('smoothingMs', ' ms', label: 'Smoothing'),
                  tuning('lateralDeadzone', ' eyes'),
                  tuning('distanceDeadzone', '×'),
                  _help(
                    'Higher smoothing feels steadier but follows more slowly. Set a jitter filter to 0 to disable it.',
                  ),
                  _check(
                    'Use calibrated head range',
                    automatic,
                    (value) => save(
                      () =>
                          _settings.tuning['headRange'] =
                              value ? 0 : _calibratedHeadRange ?? 1,
                    ),
                  ),
                  if (automatic)
                    _help(
                      _calibratedHeadRange == null
                          ? 'Detected when the camera calibrates.'
                          : '${_calibratedHeadRange!.toStringAsFixed(2)} eye separations to edge',
                    )
                  else
                    tuning(
                      'headRange',
                      ' eyes',
                      label: 'Head travel to $boundary edge',
                    ),
                  _help(
                    'Recenter facing the $boundary center. Align your head with an edge, then match it.',
                  ),
                  ValueListenableBuilder(
                    valueListenable: _matchableEdge,
                    builder:
                        (_, edge, _) => Wrap(
                          spacing: 4,
                          children: [
                            _studioButton(
                              window ? 'Match window left' : 'Match left edge',
                              edge == 'left'
                                  ? () => _command('matchLeft')
                                  : null,
                              outlined: true,
                              height: 32,
                            ),
                            _studioButton(
                              window
                                  ? 'Match window right'
                                  : 'Match right edge',
                              edge == 'right'
                                  ? () => _command('matchRight')
                                  : null,
                              outlined: true,
                              height: 32,
                            ),
                          ],
                        ),
                  ),
                ],
              ),
              _tuningGroup(
                'Projection mode',
                children: [
                  _presets(
                    const {'gallery': 'Gallery', 'window': 'Screen window'},
                    _settings.projection,
                    (choice) => save(() => _settings.projection = choice),
                  ),
                  if (window)
                    _presets(
                      const {
                        'studio': 'Studio',
                        'lines': 'Lines',
                        'cabinet': 'Cabinet',
                      },
                      _settings.background,
                      (choice) => save(() => _settings.background = choice),
                    ),
                ],
              ),
            ],
          ),
          Wrap(
            spacing: 4,
            children: [
              _studioButton(
                _showStudioSettings ? 'Hide settings' : 'Show settings',
                () =>
                    setState(() => _showStudioSettings = !_showStudioSettings),
                height: 32,
              ),
              _studioButton('Copy settings', _copyStudioSettings, height: 32),
            ],
          ),
          if (_studioCopyStatus.isNotEmpty) _help(_studioCopyStatus),
          if (_showStudioSettings)
            SelectableText(
              _studioSettingsJson,
              style: TextStyle(
                fontSize: 10,
                fontFamily: 'monospace',
                color: context.chessColors.studioAccent,
              ),
            ),
        ],
      ),
    );
  }

  String get _studioSettingsJson => const JsonEncoder.withIndent('  ').convert({
    'mode': _settings.projection,
    'screenWindow': {
      'recess': _settings.recess,
      'background': _settings.background,
    },
    'strength': _settings.strength,
    'tuning': _settings.tuning,
    'calibratedHeadRange': _calibratedHeadRange,
    'calibrationSource': _calibrationSource ?? 'awaiting camera',
  });

  Future<void> _copyStudioSettings() async {
    try {
      await Clipboard.setData(ClipboardData(text: _studioSettingsJson));
      if (mounted) setState(() => _studioCopyStatus = 'Settings copied.');
    } catch (_) {
      if (mounted) {
        setState(() {
          _showStudioSettings = true;
          _studioCopyStatus = 'Select and copy the settings below.';
        });
      }
    }
  }

  FAccordionItem _tuningGroup(
    String title, {
    bool initiallyExpanded = false,
    required List<Widget> children,
  }) => FAccordionItem(
    key: ValueKey(title),
    title: Text(
      title,
      style: TextStyle(color: context.chessColors.studioAccent, fontSize: 13),
    ),
    initiallyExpanded: initiallyExpanded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  Widget _help(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Text(
      text,
      style: TextStyle(
        color: context.chessColors.studioMuted,
        fontSize: 12,
        height: 1.6,
      ),
    ),
  );

  Widget _check(String label, bool value, ValueChanged<bool>? onChange) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            FCheckbox(
              style:
                  (style) => style.copyWith(
                    size: 14,
                    decoration: FWidgetStateMap({
                      WidgetState.selected: BoxDecoration(
                        color: context.chessColors.studioRangeAccent,
                      ),
                      WidgetState.any: BoxDecoration(
                        color: context.chessColors.studioPreset,
                        border: Border.all(
                          color: context.chessColors.studioMuted,
                        ),
                      ),
                    }),
                    iconStyle: FWidgetStateMap({
                      WidgetState.any: IconThemeData(
                        size: 11,
                        color: context.chessColors.studioSurface,
                      ),
                    }),
                  ),
              semanticsLabel: label,
              value: value,
              enabled: onChange != null,
              onChange: onChange,
            ),
          ],
        ),
      );

  Widget _presets(
    Map<String, String> options,
    String current,
    ValueChanged<String> select,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final MapEntry(:key, :value) in options.entries)
          _studioButton(
            value,
            () => select(key),
            selected: current == key,
            preset: true,
          ),
      ],
    ),
  );

  Widget _studioButton(
    String label,
    VoidCallback? action, {
    IconData? icon,
    bool selected = false,
    bool preset = false,
    bool outlined = false,
    bool emphasized = false,
    double height = 42,
  }) => FButton(
    onPress: action,
    selected: selected,
    style:
        (style) => studioButtonStyle(
          style,
          context.chessColors,
          selected: selected,
          preset: preset,
          outlined: outlined,
          emphasized: emphasized,
        ),
    mainAxisSize: MainAxisSize.min,
    child: Flexible(
      child: SizedBox(
        height: height,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) Icon(icon, size: 15),
            if (icon != null && label.isNotEmpty) const SizedBox(width: 7),
            if (label.isNotEmpty) Flexible(child: Text(label, maxLines: 1)),
          ],
        ),
      ),
    ),
  );

  void _zoom(double factor) => setState(() {
    _zoomFactor = factor;
    _zoomKey++;
  });

  void _resetView() => setState(() {
    _resetKey++;
    _viewKey++;
    _cameraPreset = 'white';
    _fov = 36;
    _autoRotate = false;
  });

  static const _cameraOrder = ['overhead', 'studio', 'white', 'black'];
  static const _cameraLabels = {
    'studio': 'Studio',
    'white': 'White side',
    'black': 'Black side',
    'overhead': 'Top View',
  };

  String get _nextCamera =>
      _viewKey == 0
          ? _cameraOrder.first
          : _cameraOrder[(_cameraOrder.indexOf(_cameraPreset) + 1) %
              _cameraOrder.length];

  void _setCameraPreset(String preset) {
    _cameraPreset = preset;
    _autoRotate = false;
    _viewKey++;
  }

  Widget _themeOptions() => SizedBox(
    width: 112,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final theme in board3DThemes)
          _studioButton(
            _title(theme),
            () {
              _closeStudio();
              setState(() => _immersiveUsesClassic = false);
              unawaited(_settings.change(() => _settings.theme = theme));
            },
            selected: theme == _theme,
            height: 32,
          ),
      ],
    ),
  );

  Widget _iconAction(IconData icon, String label, VoidCallback? action) =>
      Semantics(
        label: label,
        button: true,
        enabled: action != null,
        onTap: action,
        excludeSemantics: true,
        child: DesktopDialogIconButton(
          icon: icon,
          tooltip: label,
          onPress: action,
        ),
      );

  BoxDecoration get _studioDecoration => BoxDecoration(
    color: context.chessColors.studioSurface,
    border: Border.all(color: context.chessColors.studioBorder),
    boxShadow: const [
      BoxShadow(color: Color(0x33000000), blurRadius: 20, offset: Offset(0, 4)),
    ],
  );

  Widget _toolbarAction(
    IconData icon,
    String label,
    VoidCallback? action, {
    bool showLabel = false,
    bool selected = false,
    bool depthSwitch = false,
    bool iconAfterLabel = false,
  }) {
    final button = FButton(
      onPress: action,
      style:
          (style) => studioButtonStyle(
            style,
            context.chessColors,
            selected: selected,
            outlined: iconAfterLabel,
          ),
      mainAxisSize: MainAxisSize.min,
      child: SizedBox(
        height: 42,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!iconAfterLabel) Icon(icon, size: 15),
            if (showLabel && !iconAfterLabel) const SizedBox(width: 6),
            if (showLabel) ...[
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            if (iconAfterLabel) ...[
              const SizedBox(width: 6),
              Icon(icon, size: 15),
            ],
            if (depthSwitch) ...[
              const SizedBox(width: 7),
              Container(
                width: 22,
                height: 12,
                padding: const EdgeInsets.symmetric(horizontal: 2),
                color:
                    selected
                        ? (context.chessColors.isLight
                            ? context.chessColors.accent
                            : const Color(0xffae9160))
                        : context.chessColors.studioTrack,
                alignment:
                    selected ? Alignment.centerRight : Alignment.centerLeft,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: SizedBox.square(dimension: 8),
                ),
              ),
            ],
          ],
        ),
      ),
    );
    return Semantics(
      label: label,
      button: !depthSwitch,
      toggled: depthSwitch ? selected : null,
      enabled: action != null,
      onTap: action,
      excludeSemantics: true,
      child: showLabel ? button : DesktopTooltip(message: label, child: button),
    );
  }

  Widget _studioFooter(double height) {
    final themeOpen = _studioPanel == _StudioPanel.theme;
    final anchor = themeOpen ? Alignment.bottomLeft : Alignment.bottomRight;
    return FTheme(
      key: _studioFooterKey,
      data: context.chessColors.forui,
      child: FPopover(
        controller: _studioPopover,
        style:
            (_) => FPopoverStyle(
              decoration:
                  themeOpen
                      ? BoxDecoration(
                        color:
                            context.chessColors.isLight
                                ? context.chessColors.popup
                                : const Color(0xff201e26),
                        border: Border.all(
                          color:
                              context.chessColors.isLight
                                  ? context.chessColors.edge
                                  : const Color(0xff625b68),
                        ),
                        borderRadius: BorderRadius.circular(4),
                      )
                      : _studioDecoration,
            ),
        popoverAnchor: anchor,
        childAnchor: themeOpen ? Alignment.topLeft : Alignment.topRight,
        spacing: themeOpen ? const FPortalSpacing(4) : const FPortalSpacing(12),
        offset: themeOpen ? const Offset(48, 0) : Offset.zero,
        autofocus: false,
        shortcuts: {
          const SingleActivator(LogicalKeyboardKey.escape): _closeStudio,
        },
        popoverBuilder: (_, _) {
          final panel = _studioPanel;
          if (panel == null) return const SizedBox.shrink();
          return board3DControlShield(
            boardViewControlRegion(
              panel == _StudioPanel.theme
                  ? _themeOptions()
                  : _studioOptions(panel, (height - 88).clamp(100.0, 720.0)),
            ),
          );
        },
        child: board3DControlShield(_toolbar()),
      ),
    );
  }

  Widget _toolbar() {
    final divider = SizedBox(
      width: 1,
      height: 18,
      child: ColoredBox(color: context.chessColors.divider),
    );
    final jump = widget.onJump;
    final step = widget.onStep;
    final previous = widget.onPreviousBoard;
    final next = widget.onNextBoard;
    final pictureInPicture = widget.pictureInPictureControl;
    return boardViewControlRegion(
      DecoratedBox(
        decoration: _studioDecoration,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Wrap(
            spacing: 3,
            runSpacing: 3,
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: EdgeInsets.only(left: 6, right: 4),
                    child: Text(
                      'Theme',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.chessColors.secondary,
                      ),
                    ),
                  ),
                  _toolbarAction(
                    FIcons.chevronDown,
                    _title(_theme),
                    _ready ? () => _toggleStudio(_StudioPanel.theme) : null,
                    showLabel: true,
                    selected: _studioPanel == _StudioPanel.theme,
                    iconAfterLabel: true,
                  ),
                  if (_theme == 'classic' && seasonLookOn(DateTime.now()))
                    _toolbarAction(
                      FIcons.snowflake,
                      'Holiday pieces',
                      _ready
                          ? () {
                            _closeStudio();
                            setState(() => _immersiveUsesClassic = false);
                            unawaited(
                              _settings.change(
                                () => _settings.theme = 'christmas',
                              ),
                            );
                          }
                          : null,
                      showLabel: true,
                    ),
                ],
              ),
              if (_immersive)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (previous != null)
                      _toolbarAction(
                        FIcons.chevronsLeft,
                        'Previous board',
                        previous,
                      ),
                    if (jump != null)
                      _toolbarAction(
                        FIcons.skipBack,
                        'First position',
                        () => jump(-1),
                      ),
                    if (step != null)
                      _toolbarAction(
                        FIcons.chevronLeft,
                        'Previous move',
                        () => step(-1),
                      ),
                    if (step != null)
                      _toolbarAction(
                        FIcons.chevronRight,
                        'Next move',
                        () => step(1),
                      ),
                    if (jump != null)
                      _toolbarAction(
                        FIcons.skipForward,
                        'Latest position',
                        () => jump(1),
                      ),
                    if (next != null)
                      _toolbarAction(FIcons.chevronsRight, 'Next board', next),
                    if (widget.onFlip != null)
                      _toolbarAction(
                        FIcons.arrowDownUp,
                        'Flip board',
                        widget.onFlip,
                      ),
                  ],
                ),
              _toolbarAction(
                FIcons.grid2x2,
                _cameraLabels[_nextCamera]!,
                _ready
                    ? () => setState(() => _setCameraPreset(_nextCamera))
                    : null,
                showLabel: true,
              ),
              if (_immersive) divider,
              _toolbarAction(
                FIcons.rotateCcw,
                'Reset view',
                _ready ? _resetView : null,
                showLabel: true,
              ),
              if (_immersive) divider,
              _toolbarAction(
                FIcons.sun,
                'Lighting',
                _ready ? () => _toggleStudio(_StudioPanel.lighting) : null,
                showLabel: true,
                selected: _studioPanel == _StudioPanel.lighting,
              ),
              _toolbarAction(
                board3DUsesCamera ? FIcons.camera : FIcons.eye,
                board3DUsesCamera ? (_camera ? 'Camera ●' : 'Camera') : 'View',
                _ready ? () => _toggleStudio(_StudioPanel.camera) : null,
                showLabel: true,
                selected: _studioPanel == _StudioPanel.camera,
              ),
              if (board3DUsesCamera)
                _toolbarAction(
                  FIcons.scanFace,
                  'Depth View',
                  _depthAction,
                  showLabel: true,
                  selected: _camera,
                  depthSwitch: true,
                ),
              if (_immersive) divider,
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _toolbarAction(
                    FIcons.minus,
                    'Zoom out',
                    _ready ? () => _zoom(1.15) : null,
                  ),
                  _toolbarAction(
                    FIcons.plus,
                    'Zoom in',
                    _ready ? () => _zoom(1 / 1.15) : null,
                  ),
                  _toolbarAction(
                    _immersive ? FIcons.minimize : FIcons.maximize,
                    _immersive ? 'Exit full screen' : 'Enter full screen',
                    () => _choose(
                      BoardPresentation.threeD,
                      immersive: !_immersive,
                    ),
                  ),
                  if (_immersive && pictureInPicture != null)
                    _toolbarAction(
                      Icons.picture_in_picture_alt_rounded,
                      pictureInPicture.selected
                          ? 'Close picture in picture'
                          : 'Open picture in picture',
                      pictureInPicture.onPress,
                      selected: pictureInPicture.selected,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _scene() => LayoutBuilder(
    builder:
        (_, constraints) => Stack(
          fit: StackFit.expand,
          children: [
            KeyedSubtree(
              key: _frameKey,
              child: ref.watch(board3DFrameBuilderProvider)(
                _stateMessage(context),
                _commands.stream,
                _onMessage,
                !_modal && _studioPanel == null,
              ),
            ),
            // An iframe owns its pointer events, so taps on the canvas would never
            // reach the popover's outside-tap handler while the frame is interactive.
            if (_studioPanel != null)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _closeStudio,
                ),
              ),
            if (_modal) const Positioned.fill(child: AbsorbPointer()),
            if (!_ready) const Center(child: Text('Loading 3D board…')),
            if (_immersive || widget.showInlineViewSelector)
              Positioned(
                top: 8,
                right: 8,
                child: board3DControlShield(
                  _immersive
                      ? _iconAction(
                        Icons.close,
                        'Close Immersive',
                        () => _choose(BoardPresentation.threeD),
                      )
                      : boardViewControlRegion(
                        DesktopBoardViewSelector(workspace: widget.workspace),
                      ),
                ),
              ),
            Positioned(
              bottom: 12,
              left: 8,
              right: 8,
              child: Center(child: _studioFooter(constraints.maxHeight)),
            ),
            if (_themeStatus == 'loading' || _themeStatus == 'error')
              Positioned(
                left: 8,
                top: 8,
                child:
                    _themeStatus == 'loading'
                        ? Text('Loading ${_title(_theme)}…')
                        : board3DControlShield(
                          _button(
                            'Retry ${_title(_theme)}',
                            () => _command('retryTheme'),
                          ),
                        ),
              ),
            Positioned(
              right: 8,
              top: 66,
              left: 8,
              child: IgnorePointer(
                child: ValueListenableBuilder(
                  valueListenable: _cameraStatus,
                  builder:
                      (context, status, _) => ValueListenableBuilder(
                        valueListenable: _diagnosticsText,
                        builder:
                            (context, info, _) =>
                                status.isEmpty && info.isEmpty
                                    ? const SizedBox.shrink()
                                    : Align(
                                      alignment: Alignment.bottomRight,
                                      child: ColoredBox(
                                        color: context.chessColors.background,
                                        child: Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Text(
                                            [
                                              status,
                                              if (_diagnostics &&
                                                  info.isNotEmpty)
                                                info,
                                            ].join('\n'),
                                          ),
                                        ),
                                      ),
                                    ),
                      ),
                ),
              ),
            ),
          ],
        ),
  );

  @override
  Widget build(BuildContext context) {
    if (!board3DFrameSupported) return widget.flatBoard;
    ref.listen(_boardViewRequests(widget.workspace), (_, request) {
      switch (request?.view) {
        case _BoardViewOption.flat:
          _choose(BoardPresentation.flat);
        case _BoardViewOption.threeD:
          _choose(BoardPresentation.threeD);
        case _BoardViewOption.immersive:
          _choose(BoardPresentation.threeD, immersive: true);
        case null:
          break;
      }
    });
    final exporting = ref.watch(board3DExportingProvider(widget.workspace));
    final threeD =
        ref.watch(boardPresentationProvider(widget.workspace)) ==
        BoardPresentation.threeD;
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: OverlayPortal(
        overlayLocation: OverlayChildLocation.rootOverlay,
        controller: _overlay,
        overlayChildBuilder:
            (overlayContext) => ColoredBox(
              color: overlayContext.chessColors.background,
              child: FTheme(
                data: overlayContext.chessColors.forui,
                child: _scene(),
              ),
            ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!threeD || _immersive || exporting) widget.flatBoard,
            if (threeD && !_immersive)
              Offstage(offstage: exporting, child: _scene()),
            if (!threeD && !exporting && widget.showInlineViewSelector)
              Positioned(
                top: 6,
                right: 6,
                child: boardViewControlRegion(
                  DesktopBoardViewSelector(workspace: widget.workspace),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _loading?.cancel();
    _stopCamera();
    _removeFullscreenListener();
    _removePageFocusListener();
    _leaveFullScreen();
    unawaited(_commands.close());
    _focus.dispose();
    _studioPopover.dispose();
    _cameraStatus.dispose();
    _cameraDistance.dispose();
    _diagnosticsText.dispose();
    _matchableEdge.dispose();
    _settings.removeListener(_settingsChanged);
    WidgetsBinding.instance.removeObserver(this);
    if (_nativeWindow) windowManager.removeListener(this);
    super.dispose();
  }
}
