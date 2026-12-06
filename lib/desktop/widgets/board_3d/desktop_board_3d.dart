import 'dart:async';
import 'dart:convert';

import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import 'package:chessever/desktop/services/desktop_global_search_intent.dart';
import 'package:chessever/desktop/state/board_annotations.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/desktop_value_slider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/host_platform.dart';

import 'board_3d_frame.dart';
import 'board_3d_moves.dart';
import 'board_3d_settings.dart';

enum BoardPresentation { flat, threeD }

enum _BoardViewOption { flat, threeD, immersive }

enum _StudioPanel { theme, lighting, camera }

typedef Board3DPlayer = ({String name, String detail, String clock});
typedef Board3DPlayers = ({Board3DPlayer white, Board3DPlayer black});

final _viewControlPointers = Expando<bool>();

/// The board's parent uses a raw pointer listener to clear annotations. UI
/// controls mark the original event before it bubbles to that listener.
bool boardViewControlHandled(PointerDownEvent event) =>
    _viewControlPointers[event.original ?? event] == true;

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
    this.onAnnotation,
    this.onPrimaryInput,
    this.onStep,
    this.onJump,
    this.onPreviousBoard,
    this.onNextBoard,
    this.onFlip,
    this.onPlayPause,
    this.badge,
    this.badgeSquare,
    this.players,
    this.loserKing,
    this.drawKings = const [],
  });

  final String workspace;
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
  final _diagnosticsText = ValueNotifier<String>('');
  final _matchableEdge = ValueNotifier<String?>(null);
  late final _studioPopover = FPopoverController(vsync: this);
  _StudioPanel? _studioPanel;
  bool _immersive = false;
  bool _ownsFullScreen = false;
  bool _enteringFullScreen = false;
  late final VoidCallback _removeFullscreenListener;
  bool _foreground = true;
  bool _windowFocused = true;
  bool _ready = false;
  bool _failed = false;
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
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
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
      _failed = true;
      _ready = false;
      _immersive = false;
      _selected = null;
    });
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
        _failed = false;
        if (!already3D) _ready = false;
      });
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
    _cameraStatus.value = '';
    _diagnosticsText.value = '';
    _matchableEdge.value = null;
  }

  void _startCamera() {
    if (!_ready || _camera || MediaQuery.disableAnimationsOf(context)) return;
    final workspace = widget.workspace;
    unawaited(
      _withModal(
        () => showDesktopDialog<void>(
          context,
          builder:
              (dialogContext) => Center(
                child: board3DControlShield(
                  FDialog(
                    constraints: const BoxConstraints(maxWidth: 400),
                    title: const Text('Enable Depth View'),
                    body: const Text(
                      'The board follows your head as you move. Camera video is processed on this device.',
                    ),
                    actions: [
                      _button('Cancel', () => Navigator.pop(dialogContext)),
                      _button('Enable camera', () {
                        Navigator.pop(dialogContext);
                        if (!mounted ||
                            !_ready ||
                            workspace != widget.workspace ||
                            !_foreground ||
                            !_windowFocused ||
                            !TickerMode.valuesOf(context).enabled ||
                            !_isThreeD) {
                          return;
                        }
                        setState(() {
                          _camera = true;
                          _autoRotate = false;
                        });
                        _cameraStatus.value = 'Starting camera…';
                        _command('startCamera');
                      }, active: true),
                    ],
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
    } else if (decoded['type'] == 'cameraStopped') {
      setState(() => _camera = false);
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
          unawaited(_pick(from, to, drag: decoded['drag'] == true));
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
      setState(() => _studioPanel = null);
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

  Widget _studioOptions(_StudioPanel panel) {
    void save(VoidCallback apply) => unawaited(_settings.change(apply));

    return SizedBox(
      width: 310,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: (MediaQuery.sizeOf(context).height * .72).clamp(
            100.0,
            720.0,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    panel == _StudioPanel.camera ? 'Camera' : 'Lighting',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  _toolbarAction(
                    FIcons.x,
                    panel == _StudioPanel.camera
                        ? 'Close camera options'
                        : 'Close lighting options',
                    _closeStudio,
                  ),
                ],
              ),
              Flexible(
                child: ListView(
                  key: ValueKey(panel),
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 6),
                  children: [
                    if (panel == _StudioPanel.camera) ...[
                      const Text(
                        'Virtual Hologram',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Use your camera to look around the pieces. Video is processed on this device.',
                      ),
                      const SizedBox(height: 8),
                      _button(
                        _camera ? 'Stop camera' : 'Enable camera hologram',
                        _depthAction,
                        active: _camera,
                        fillWidth: true,
                      ),
                      ValueListenableBuilder(
                        valueListenable: _cameraStatus,
                        builder:
                            (_, status, _) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Text(
                                status.isEmpty
                                    ? 'Move your head to look around the pieces.'
                                    : status,
                              ),
                            ),
                      ),
                      if (_camera)
                        _button(
                          'Recenter my position',
                          () => _command('recenter'),
                        ),
                      _choices(
                        'Camera angle',
                        _cameraOrder,
                        _cameraPreset,
                        (choice) => setState(() {
                          _setCameraPreset(choice);
                        }),
                      ),
                      _slider(
                        'Perspective',
                        _fov,
                        25,
                        65,
                        (value) => setState(() => _fov = value),
                        divisions: 40,
                      ),
                      _switch(
                        'Auto-rotate',
                        _autoRotate,
                        _camera || MediaQuery.disableAnimationsOf(context)
                            ? null
                            : (value) => setState(() => _autoRotate = value),
                      ),
                    ],
                    if (panel == _StudioPanel.lighting) ...[
                      _choices(
                        'Lighting',
                        const ['studio', 'dramatic', 'soft'],
                        _lighting,
                        (choice) => setState(() => _lighting = choice),
                      ),
                      _slider(
                        'Brightness',
                        _brightness,
                        .3,
                        2,
                        (value) => setState(() => _brightness = value),
                      ),
                      _slider(
                        'Light direction',
                        _direction,
                        0,
                        360,
                        (value) => setState(() => _direction = value),
                      ),
                      _switch(
                        'Cast shadows',
                        _shadows,
                        (value) => setState(() => _shadows = value),
                      ),
                      if (_shadows)
                        _slider(
                          'Shadow softness',
                          _softness,
                          0,
                          100,
                          (value) => setState(() => _softness = value),
                        ),
                      _button(
                        'Reset lighting',
                        () => setState(() {
                          _lighting = 'studio';
                          _brightness = 1;
                          _direction = 145;
                          _shadows = true;
                          _softness = 60;
                        }),
                      ),
                    ],
                    if (panel == _StudioPanel.camera) ...[
                      _choices(
                        'Depth projection',
                        board3DProjections,
                        _settings.projection,
                        (choice) => save(() => _settings.projection = choice),
                      ),
                      if (_settings.projection == 'window') ...[
                        _choices(
                          'Room background',
                          board3DBackgrounds,
                          _settings.background,
                          (choice) => save(() => _settings.background = choice),
                        ),
                        _slider(
                          'Screen recess',
                          _settings.recess,
                          2,
                          30,
                          (value) => save(() => _settings.recess = value),
                        ),
                      ],
                      _slider(
                        'Depth strength',
                        _settings.strength,
                        .25,
                        1.5,
                        (value) => save(() => _settings.strength = value),
                      ),
                      if (_settings.projection == 'gallery')
                        _button(
                          'Steady framing',
                          () => save(() {
                            _settings.tuning['positionLock'] = 100;
                            _settings.tuning['sizeLock'] = 100;
                            _settings.tuning['distanceGain'] = 0;
                          }),
                        ),
                      if (_camera)
                        ValueListenableBuilder(
                          valueListenable: _matchableEdge,
                          builder:
                              (context, edge, _) => Wrap(
                                spacing: 8,
                                children: [
                                  _button(
                                    'Match left edge',
                                    edge == 'left'
                                        ? () => _command('matchLeft')
                                        : null,
                                  ),
                                  _button(
                                    'Match right edge',
                                    edge == 'right'
                                        ? () => _command('matchRight')
                                        : null,
                                  ),
                                ],
                              ),
                        ),
                      for (final range in board3DTrackingRanges)
                        _slider(
                          range.label,
                          _settings.tuning[range.key]!,
                          range.min,
                          range.max,
                          (value) =>
                              save(() => _settings.tuning[range.key] = value),
                          divisions: range.divisions,
                        ),
                      _switch(
                        'Show camera preview and diagnostics',
                        _diagnostics,
                        (value) => setState(() => _diagnostics = value),
                      ),
                      _button(
                        'Reset depth tuning',
                        () => save(() {
                          _settings.tuning.addEntries(
                            board3DTrackingRanges.map(
                              (range) => MapEntry(range.key, range.initial),
                            ),
                          );
                          _settings.projection = 'gallery';
                          _settings.background = 'studio';
                          _settings.recess = 5;
                          _settings.strength = 1;
                        }),
                      ),
                    ],

                    if (panel == _StudioPanel.camera)
                      const Text(
                        'Drag empty space or hold Alt to rotate. Scroll or pinch to zoom.',
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _choices(
    String label,
    List<String> options,
    String current,
    ValueChanged<String> change,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final option in options)
              _button(
                label == 'Camera angle'
                    ? _cameraLabels[option]!
                    : _title(option),
                () => change(option),
                active: option == current,
              ),
          ],
        ),
      ],
    ),
  );

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged, {
    int? divisions,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$label  ${value.toStringAsFixed(value.abs() < 1 ? 3 : 1)}'),
        DesktopValueSlider(
          min: min,
          max: max,
          value: value,
          onChanged: onChanged,
          divisions: divisions,
          tooltipFormatter: (value) => value.toStringAsFixed(2),
        ),
      ],
    ),
  );

  Widget _switch(String label, bool value, ValueChanged<bool>? onChange) =>
      FSwitch(
        label: Text(label),
        value: value,
        enabled: onChange != null,
        onChange: onChange,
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
    'overhead': 'Top View',
    'studio': 'Studio',
    'white': 'White side',
    'black': 'Black side',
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

  Widget _boardControls(Widget child) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown:
        (event) => _viewControlPointers[event.original ?? event] = true,
    child: child,
  );

  FSelectItem<T> _selectItem<T>(String label, T value, T selected) =>
      FSelectItem<T>.raw(
        value: value,
        child: board3DControlShield(
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(child: Text(label, maxLines: 1)),
              if (value == selected) const Icon(Icons.check, size: 14),
            ],
          ),
        ),
      );

  Widget _viewSelector({required bool threeD}) {
    final view = threeD ? _BoardViewOption.threeD : _BoardViewOption.flat;
    return _boardControls(
      FTheme(
        data: FThemes.zinc.dark,
        child: SizedBox(
          width: 128,
          child: FSelect<_BoardViewOption>.rich(
            key: ValueKey(view),
            initialValue: view,
            autoHide: true,
            label: Text(_failed ? 'Retry 3D' : 'View'),
            format:
                (option) => switch (option) {
                  _BoardViewOption.flat => '2D',
                  _BoardViewOption.threeD => '3D',
                  _BoardViewOption.immersive => 'Immersive',
                },
            children: [
              _selectItem('2D', _BoardViewOption.flat, view),
              _selectItem('3D', _BoardViewOption.threeD, view),
              _selectItem('Immersive', _BoardViewOption.immersive, view),
            ],
            onChange: (next) {
              switch (next) {
                case _BoardViewOption.flat:
                  _choose(BoardPresentation.flat);
                case _BoardViewOption.threeD:
                  _choose(BoardPresentation.threeD);
                case _BoardViewOption.immersive:
                  _choose(BoardPresentation.threeD, immersive: true);
                case null:
                  break;
              }
            },
          ),
        ),
      ),
    );
  }

  Widget _themeOptions() => SizedBox(
    width: 144,
    child: FItemGroup(
      semanticsLabel: '3D board theme',
      children: [
        for (final theme in board3DThemes)
          FItem(
            title: Text(_title(theme)),
            selected: theme == _theme,
            suffix: theme == _theme ? const Icon(FIcons.check, size: 14) : null,
            onPress: () {
              _closeStudio();
              setState(() => _immersiveUsesClassic = false);
              unawaited(_settings.change(() => _settings.theme = theme));
            },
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

  static final _studioDecoration = BoxDecoration(
    color: kBlack3Color,
    border: Border.all(color: kDividerColor),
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
      style: desktopDialogButtonStyle(
        tone:
            selected
                ? DesktopDialogButtonTone.primary
                : DesktopDialogButtonTone.ghost,
        padding: EdgeInsets.symmetric(horizontal: showLabel ? 10 : 8),
        radius: 0,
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
                        ? kPrimaryColor
                        : kWhiteColor.withValues(alpha: .28),
                alignment:
                    selected ? Alignment.centerRight : Alignment.centerLeft,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    color: kWhiteColor,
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

  Widget _studioFooter() {
    final themeOpen = _studioPanel == _StudioPanel.theme;
    final anchor = themeOpen ? Alignment.bottomLeft : Alignment.bottomRight;
    return FTheme(
      key: _studioFooterKey,
      data: FThemes.zinc.dark,
      child: FPopover(
        controller: _studioPopover,
        style: (_) => FPopoverStyle(decoration: _studioDecoration),
        popoverAnchor: anchor,
        childAnchor: themeOpen ? Alignment.topLeft : Alignment.topRight,
        spacing: const FPortalSpacing(12),
        autofocus: false,
        shortcuts: {
          const SingleActivator(LogicalKeyboardKey.escape): _closeStudio,
        },
        popoverBuilder: (_, _) {
          final panel = _studioPanel;
          if (panel == null) return const SizedBox.shrink();
          return board3DControlShield(
            _boardControls(
              panel == _StudioPanel.theme
                  ? _themeOptions()
                  : _studioOptions(panel),
            ),
          );
        },
        child: board3DControlShield(_toolbar()),
      ),
    );
  }

  Widget _toolbar() {
    const divider = SizedBox(
      width: 1,
      height: 18,
      child: ColoredBox(color: kDividerColor),
    );
    final jump = widget.onJump;
    final step = widget.onStep;
    final previous = widget.onPreviousBoard;
    final next = widget.onNextBoard;
    return _boardControls(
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
                  const Padding(
                    padding: EdgeInsets.only(left: 6, right: 4),
                    child: Text(
                      'Theme',
                      style: TextStyle(fontSize: 12, color: kWhiteColor70),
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
                FIcons.camera,
                'Camera',
                _ready ? () => _toggleStudio(_StudioPanel.camera) : null,
                showLabel: true,
                selected: _studioPanel == _StudioPanel.camera,
              ),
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
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _scene() => Stack(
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
              : _viewSelector(threeD: true),
        ),
      ),
      Positioned(
        bottom: 12,
        left: 8,
        right: 8,
        child: Center(child: _studioFooter()),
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
                                  color: kBackgroundColor,
                                  child: Padding(
                                    padding: const EdgeInsets.all(6),
                                    child: Text(
                                      [
                                        status,
                                        if (_diagnostics && info.isNotEmpty)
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
  );

  @override
  Widget build(BuildContext context) {
    if (!board3DFrameSupported) return widget.flatBoard;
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
            (_) => ColoredBox(
              color: kBackgroundColor,
              child: FTheme(data: FThemes.zinc.dark, child: _scene()),
            ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!threeD || _immersive || exporting) widget.flatBoard,
            if (threeD && !_immersive)
              Offstage(offstage: exporting, child: _scene()),
            if (!threeD && !exporting)
              Positioned(top: 6, right: 6, child: _viewSelector(threeD: false)),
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
    _leaveFullScreen();
    unawaited(_commands.close());
    _focus.dispose();
    _studioPopover.dispose();
    _cameraStatus.dispose();
    _diagnosticsText.dispose();
    _matchableEdge.dispose();
    _settings.removeListener(_settingsChanged);
    WidgetsBinding.instance.removeObserver(this);
    if (_nativeWindow) windowManager.removeListener(this);
    super.dispose();
  }
}
