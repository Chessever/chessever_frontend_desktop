import 'dart:async';

import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart' as dc;
import 'package:flutter/widgets.dart';
import 'package:tessera_chess/tessera_chess.dart';
// Benchmark-only switch for the baked-surface ablation; not public API.
// ignore: implementation_imports
import 'package:tessera_chess/src/render/surface.dart' show SurfaceCache;

import 'frame_stats.dart';
import 'games.dart';
import 'ui.dart';

enum Renderer {
  /// Tessera with its own art.
  tessera,

  /// Tessera drawing chessground's own board, piece images, highlight and
  /// motion: pixel for pixel the chessground board below (the app's parity
  /// test holds the two to within 1/255 per channel). Only the renderer
  /// differs, so this is the comparison that says what switching costs.
  parity,
  chessground,
}

/// Settings readable from the page URL, so a headless browser can run the
/// benchmark: `?renderer=chessground&boards=600&live=1&scroll=1`.
class BenchConfig {
  BenchConfig.fromUri(Uri uri)
    : renderer = switch (uri.queryParameters['renderer']) {
        'chessground' => Renderer.chessground,
        'parity' => Renderer.parity,
        _ => Renderer.tessera,
      },
      // Defaults are the busy feed the numbers in the README come from; a
      // quiet page draws so few frames that both renderers look the same.
      boards = int.tryParse(uri.queryParameters['boards'] ?? '') ?? 600,
      live = uri.queryParameters['live'] != '0',
      scroll = uri.queryParameters['scroll'] != '0',
      speed = double.tryParse(uri.queryParameters['speed'] ?? '') ?? 1400,
      cell = double.tryParse(uri.queryParameters['cell'] ?? '') ?? 176,
      page = uri.queryParameters['page'] ?? 'feed',
      flatSurface = uri.queryParameters['surface'] == 'flat',
      liveSurface = uri.queryParameters['surface'] == 'live',
      clip = uri.queryParameters['clip'] == '1';

  final Renderer renderer;
  final int boards;
  final bool live;
  final bool scroll;
  final double speed;
  final double cell;
  final String page;

  /// `surface=flat`: Tessera's flat theme (baked, no shader).
  final bool flatSurface;

  // Ablations, Tessera only: turn one of its savings off to measure what it
  // buys. `surface=live` draws every board's squares live instead of from a
  // baked texture; `clip=1` rounds the corners with a hard-edged clip per
  // board, as chessground does, instead of baking them in.
  final bool liveSurface;
  final bool clip;
}

class FeedBench extends StatefulWidget {
  const FeedBench({super.key, required this.config, required this.stats});

  final BenchConfig config;
  final FrameStats stats;

  @override
  State<FeedBench> createState() => _FeedBenchState();
}

class _FeedBenchState extends State<FeedBench> {
  final GameBank _bank = GameBank();
  final ScrollController _scroll = ScrollController();
  late Renderer _renderer = widget.config.renderer;
  late int _count = widget.config.boards;
  late bool _live = widget.config.live;
  late bool _autoScroll = widget.config.scroll;
  late double _cell = widget.config.cell;
  List<ValueNotifier<int>> _ply = [];
  Timer? _liveTimer;
  Timer? _reportTimer;
  int _tick = 0;

  @override
  void initState() {
    super.initState();
    if (widget.config.liveSurface) SurfaceCache.bakeSurfaces = false;
    _resize();
    _syncLive();
    _reportTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => widget.stats.report(),
    );
    _label();
    if (_autoScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _runScroll());
    }
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    _reportTimer?.cancel();
    _scroll.dispose();
    for (final p in _ply) {
      p.dispose();
    }
    super.dispose();
  }

  void _label() {
    widget.stats
      ..label =
          '${_renderer.name} boards=$_count cell=${_cell.round()} '
          'live=$_live scroll=$_autoScroll'
      ..reset();
  }

  void _resize() {
    for (final p in _ply) {
      p.dispose();
    }
    // Every board starts somewhere in its game, like a live round.
    _ply = List.generate(_count, (i) => ValueNotifier(8 + (i * 7) % 30));
  }

  void _syncLive() {
    _liveTimer?.cancel();
    if (!_live) return;
    // Every 400 ms about 4% of the boards receive a move: a busy live round.
    _liveTimer = Timer.periodic(const Duration(milliseconds: 400), (_) {
      _tick++;
      for (var i = _tick % 25; i < _ply.length; i += 25) {
        final game = _bank.game(i);
        final next = _ply[i].value + 1;
        _ply[i].value = next >= game.length ? 4 : next;
      }
    });
  }

  Future<void> _runScroll() async {
    while (mounted && _autoScroll) {
      if (!_scroll.hasClients) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        continue;
      }
      final max = _scroll.position.maxScrollExtent;
      final target = _scroll.offset < max / 2 ? max : 0.0;
      final distance = (target - _scroll.offset).abs();
      if (distance < 1) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        continue;
      }
      await _scroll.animateTo(
        target,
        duration: Duration(
          milliseconds: (distance / widget.config.speed * 1000).round(),
        ),
        curve: Curves.linear,
      );
    }
  }

  void _set(VoidCallback change) {
    setState(change);
    _label();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 4, 28, 16),
          child: Wrap(
            spacing: 28,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Choice<Renderer>(
                value: _renderer,
                options: const {
                  Renderer.tessera: 'Tessera',
                  Renderer.parity: 'Tessera, chessground look',
                  Renderer.chessground: 'chessground',
                },
                onChanged: (v) => _set(() => _renderer = v),
              ),
              Choice<double>(
                value: _cell,
                // Dense boards have ~15 px squares, where chessground stops
                // batching its pieces (README, "Benchmarks").
                options: {176.0: 'Cards', 120.0: 'Dense'},
                onChanged: (v) => _set(() => _cell = v),
              ),
              Choice<int>(
                value: _count,
                options: const {60: '60', 240: '240', 600: '600'},
                onChanged:
                    (v) => _set(() {
                      _count = v;
                      _resize();
                    }),
              ),
              Toggle(
                label: 'Live moves',
                value: _live,
                onChanged:
                    (v) => _set(() {
                      _live = v;
                      _syncLive();
                    }),
              ),
              Toggle(
                label: 'Auto-scroll',
                value: _autoScroll,
                onChanged: (v) {
                  _set(() => _autoScroll = v);
                  if (v) _runScroll();
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(28, 0, 28, 28),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: _cell,
                    mainAxisSpacing: 18,
                    crossAxisSpacing: 14,
                    childAspectRatio: 0.86,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => _Cell(
                      index: i,
                      ply: _ply[i],
                      bank: _bank,
                      renderer: _renderer,
                      config: widget.config,
                    ),
                    childCount: _ply.length,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.index,
    required this.ply,
    required this.bank,
    required this.renderer,
    required this.config,
  });

  final int index;
  final ValueNotifier<int> ply;
  final GameBank bank;
  final Renderer renderer;
  final BenchConfig config;

  static final TesseraTheme _flat = TesseraTheme.tide.copyWith(
    board: TesseraBoardTheme.tideFlat,
  );

  /// chessground's settings for every chessground cell.
  static const cg.StaticChessboardSettings _cgSettings =
      cg.StaticChessboardSettings(
        colorScheme: cg.ChessboardColorScheme.blue,
        borderRadius: BorderRadius.all(Radius.circular(4)),
      );

  static final Map<double, TesseraTheme> _parityThemes = {};

  /// [_cgSettings] as Tessera draws them: chessground's squares, its
  /// cburnett images decoded at the device ratio as chessground decodes
  /// them, its last-move colour on both squares and its eased slide. The
  /// app's mapping is `TesseraChessgroundBridge` in
  /// `lib/desktop/widgets/app_static_chessboard.dart`.
  static TesseraTheme _parityTheme(double dpr) => _parityThemes[dpr] ??= () {
    final scheme = _cgSettings.colorScheme;
    final lastMove = scheme.lastMove.solidColor!;
    final assets = _cgSettings.pieceAssets;
    const kinds = dc.PieceKind.values;
    return TesseraTheme(
      board: TesseraBoardTheme(
        id: 'bench-chessground-blue',
        light: scheme.lightSquare,
        dark: scheme.darkSquare,
        lastMove: lastMove,
        lastMoveOrigin: lastMove,
        coordinateStyle: TesseraCoordinateStyle.classic,
        seams: true,
      ),
      pieces: TesseraPieceSet.images(
        id: 'bench-cburnett@$dpr',
        resolution: dpr,
        // Tessera kinds run pawn (1) .. king (6); chessground's PieceKind
        // lists white pawn .. king, then black.
        image: (kind, {required black}) =>
            assets[kinds[kind - 1 + (black ? 6 : 0)]]!,
        motion: TesseraMotion(
          flight: TesseraFlight.straight,
          capture: TesseraCapture.fadeAway,
          promotion: TesseraPromotion.swap,
          duration: _cgSettings.animationDuration,
        ),
      ),
    );
  }();

  Widget _tessera(Ply p) {
    final board = TesseraBoard(
      fen: p.fen,
      lastMove: TesseraMove.tryUci(p.uci),
      theme: config.flatSurface ? _flat : null,
      borderRadius: config.clip ? 0 : 4,
    );
    return config.clip
        ? ClipRRect(
          // Hard-edged, like the Container clip chessground uses.
          clipBehavior: Clip.hardEdge,
          borderRadius: const BorderRadius.all(Radius.circular(4)),
          child: board,
        )
        : board;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: ply,
      builder: (context, k, _) {
        // A game can end (mate, stalemate) before the ply a cell starts at.
        final game = bank.game(index);
        final p = game[k.clamp(0, game.length - 1)];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) {
                  final side = c.biggest.shortestSide;
                  return Center(
                    child: SizedBox.square(
                      dimension: side,
                      child: switch (renderer) {
                        Renderer.tessera => _tessera(p),
                        Renderer.parity => TesseraBoard(
                          fen: p.fen,
                          lastMove: TesseraMove.tryUci(p.uci),
                          theme: _parityTheme(
                            MediaQuery.devicePixelRatioOf(context),
                          ),
                          borderRadius: 4,
                        ),
                        Renderer.chessground => cg.StaticChessboard(
                          size: side,
                          orientation: dc.Side.white,
                          fen: p.fen,
                          lastMove:
                              p.uci == null ? null : dc.Move.parse(p.uci!),
                          settings: _cgSettings,
                        ),
                      },
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Game ${index + 1}   ·   ply $k',
              style: const TextStyle(fontSize: 12, color: Ink.dim),
              maxLines: 1,
            ),
          ],
        );
      },
    );
  }
}
