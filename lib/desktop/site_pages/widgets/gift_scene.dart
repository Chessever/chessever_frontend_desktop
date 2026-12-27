import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/widgets.dart';

/// New Year's night over the chess square, the gift page's first screen.
///
/// The square is one still picture (480x216 art pixels, drawn by our own
/// pixel scene). Everything that moves is painted over it in the same
/// pixels, 15 times a second, so the page never waits for a video and the
/// scene stays sharp at any size. It holds still while the page scrolls,
/// off screen, in a hidden tab and under reduced motion.
class GiftScene extends StatelessWidget {
  const GiftScene({
    super.key,
    required this.skyHeight,
    required this.page,
    required this.fireworks,
    required this.words,
  });

  /// Night above the art, where the page's title sits.
  final double skyHeight;

  /// The page's colour. The last rows of snow break up into it.
  final Color page;

  /// New Year's fireworks; without them only the snow falls.
  final bool fireworks;

  /// Where the title is written. No star or flake is drawn there, where it
  /// would read as punctuation.
  final Rect words;

  static const sky = Color(0xFF0E171D);
  static const _artWidth = 480;
  static const _artHeight = 216;

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final frame = _Frame.of(box.maxWidth, skyHeight, ratio);
        return SizedBox(
          height: frame.height,
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _StarsPainter(frame, words),
                    foregroundPainter: _EdgePainter(frame, page),
                    child: Stack(
                      children: [
                        Positioned(
                          left: frame.left,
                          top: frame.top,
                          width: _artWidth * frame.scale,
                          height: _artHeight * frame.scale,
                          child: Image.asset(
                            'assets/site_pages/gift-square.png',
                            filterQuality: FilterQuality.none,
                            fit: BoxFit.fill,
                            gaplessPlayback: true,
                            semanticLabel:
                                'New Year’s night in a snowy chess square. '
                                'Under a street lamp, one friend hands '
                                'another a present.',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SquareNight(
                  scale: frame.scale,
                  left: frame.left,
                  top: frame.top,
                  fireworks: fireworks,
                  words: words,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Where the art lands: whole device pixels, always wide enough for the
/// pane, and never without the two people handing over the gift.
@immutable
class _Frame {
  const _Frame(this.scale, this.left, this.top, this.height);

  factory _Frame.of(double width, double skyHeight, double ratio) {
    final phone = width < 560;
    double snap(double value) => (value * ratio).round() / ratio;
    final device = (phone ? width / 262 : width / GiftScene._artWidth) * ratio;
    final scale =
        math.max(1, phone ? device.round() : (device - .02).ceil()) / ratio;
    final spare = GiftScene._artWidth * scale - width;
    final cut =
        spare <= 44 * scale ? spare / 2 : math.max(0.0, spare - 30 * scale);
    final top = (skyHeight / scale).ceil() * scale;
    return _Frame(scale, -snap(cut), top, top + GiftScene._artHeight * scale);
  }

  final double scale;
  final double left;
  final double top;
  final double height;

  @override
  bool operator ==(Object other) =>
      other is _Frame &&
      other.scale == scale &&
      other.left == left &&
      other.top == top;

  @override
  int get hashCode => Object.hash(scale, left, top);
}

/// What moves on the square: snow, the lights, the tree and, at New Year,
/// fireworks. It lies over a picture of the square whose first art pixel is
/// at [left], [top], each [scale] wide, and is the first thing on its page.
class SquareNight extends StatefulWidget {
  const SquareNight({
    super.key,
    required this.scale,
    required this.left,
    required this.top,
    required this.fireworks,
    required this.words,
    this.square = true,
  });

  final double scale;
  final double left;
  final double top;
  final bool fireworks;

  /// Where the title is written, kept clear of flakes.
  final Rect words;

  /// Whether the picture below is the square. Without it only the air moves:
  /// snow and fireworks.
  final bool square;

  @override
  State<SquareNight> createState() => _SquareNightState();
}

class _SquareNightState extends State<SquareNight> with WidgetsBindingObserver {
  static const _tick = Duration(milliseconds: 66);

  /// The still frame shows two bursts open.
  final ValueNotifier<int> _step = ValueNotifier(26);
  final List<_Shell> _launched = [];
  ScrollPosition? _scroll;
  Timer? _timer;
  bool _still = false;
  bool _hidden = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still =
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    _scroll = Scrollable.maybeOf(context)?.position;
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _hidden =
        state == AppLifecycleState.hidden || state == AppLifecycleState.paused;
    _sync();
  }

  void _sync() {
    if (_still || _hidden) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(_tick, (_) => _advance());
    }
  }

  void _advance() {
    final scroll = _scroll;
    if (scroll != null) {
      if (scroll.isScrollingNotifier.value) return;
      // The scene is the first thing on its page.
      final height = context.size?.height ?? 0;
      if (scroll.hasPixels && scroll.pixels > height) return;
    }
    _launched.removeWhere((shell) => _step.value > shell.start + _Shell.life);
    _step.value++;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _step.dispose();
    super.dispose();
  }

  /// A click in the open sky sends one up there.
  void _launch(Offset at, _Frame frame) {
    if (!widget.fireworks || _still || _launched.length >= 4) return;
    final x = (at.dx - frame.left) / frame.scale;
    final y = (at.dy - frame.top) / frame.scale;
    if (y > 58) return;
    final gold = _launched.length.isEven;
    _launched.add(
      _Shell(
        _step.value + 1,
        x,
        y,
        18,
        gold ? _gold : _red,
        gold ? _amber : _gold,
        16,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final frame = _Frame(
      widget.scale,
      widget.left,
      widget.top,
      widget.top + GiftScene._artHeight * widget.scale,
    );
    return GestureDetector(
      excludeFromSemantics: true,
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) => _launch(details.localPosition, frame),
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _NightPainter(
            frame,
            _step,
            _launched,
            fireworks: widget.fireworks,
            words: widget.words,
            square: widget.square,
          ),
        ),
      ),
    );
  }
}

const _gold = Color(0xFFFFD08A);
const _amber = Color(0xFFF2B65C);
const _red = Color(0xFFD63A3E);
const _snow = Color(0xFFF4F5F7);
const _ice = Color(0xFFA8C4D6);

/// One firework: it climbs for [_climb] steps, opens and falls.
class _Shell {
  const _Shell(
    this.start,
    this.x,
    this.y,
    this.radius,
    this.color,
    this.heart,
    this.arms,
  );

  static const _climb = 10;
  static const _open = 36;
  static const life = _climb + _open;

  final int start;
  final double x;
  final double y;
  final double radius;
  final Color color;
  final Color heart;
  final int arms;
}

/// The show repeats every [_showLength] steps (about 15 seconds), and one
/// shell is always open while the next climbs. They stay between the roofs,
/// clear of the title on the left.
const _showLength = 226;
const _show = [
  _Shell(0, 330, 12, 31, _gold, _amber, 22),
  _Shell(7, 250, 32, 18, _red, _gold, 16),
  _Shell(36, 378, 6, 22, _ice, _snow, 18),
  _Shell(62, 268, 6, 30, _amber, _snow, 22),
  _Shell(72, 348, 30, 19, _red, _gold, 16),
  _Shell(104, 306, 16, 26, _snow, _ice, 20),
  _Shell(128, 384, 8, 21, _gold, _red, 18),
  _Shell(138, 244, 20, 23, _ice, _snow, 18),
  _Shell(166, 338, 8, 30, _red, _gold, 22),
  _Shell(192, 276, 26, 22, _gold, _amber, 18),
];

const _bulbs = [
  (214, 65),
  (227, 69),
  (241, 73),
  (254, 76),
  (267, 79),
  (280, 81),
  (293, 83),
  (306, 84),
  (319, 85),
  (333, 85),
  (346, 85),
  (359, 85),
];
const _treeLights = [(52, 87), (50, 95), (55, 100), (47, 106), (59, 108)];

class _StarsPainter extends CustomPainter {
  const _StarsPainter(this.frame, this.words);
  final _Frame frame;
  final Rect words;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = GiftScene.sky);
    final s = frame.scale;
    final random = math.Random(27);
    final star = Paint()..color = const Color(0x99C9D6DD);
    // The art brings its own stars; these fill the night above it.
    for (var i = 0; i < size.width * frame.top / (s * s * 420); i++) {
      final x = random.nextInt((size.width / s).ceil()) * s;
      final y = random.nextInt((frame.top / s).ceil()) * s;
      if (words.contains(Offset(x, y))) continue;
      canvas.drawRect(Rect.fromLTWH(x, y, s, s), star);
    }
  }

  @override
  bool shouldRepaint(_StarsPainter old) =>
      old.frame != frame || old.words != words;
}

/// Breaks the last rows of snow into the page, pixel by pixel.
class _EdgePainter extends CustomPainter {
  const _EdgePainter(this.frame, this.page);
  final _Frame frame;
  final Color page;

  static const _bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];

  @override
  void paint(Canvas canvas, Size size) {
    const rows = 9;
    final s = frame.scale;
    final points = <Offset>[];
    for (var row = 0; row < rows; row++) {
      final y = size.height - (rows - row - .5) * s;
      for (var x = 0; x * s < size.width; x++) {
        if (_bayer[(row % 4) * 4 + x % 4] < (row + 1) * 16 / rows) {
          points.add(Offset((x + .5) * s, y));
        }
      }
    }
    _dots(canvas, points, page, s);
  }

  @override
  bool shouldRepaint(_EdgePainter old) =>
      old.frame != frame || old.page != page;
}

void _dots(Canvas canvas, List<Offset> points, Color color, double size) {
  if (points.isEmpty) return;
  canvas.drawPoints(
    PointMode.points,
    points,
    Paint()
      ..color = color
      ..strokeWidth = size
      ..strokeCap = StrokeCap.square
      ..isAntiAlias = false,
  );
}

class _NightPainter extends CustomPainter {
  _NightPainter(
    this.frame,
    this.step,
    this.launched, {
    required this.fireworks,
    required this.words,
    required this.square,
  }) : super(repaint: step);

  final _Frame frame;
  final ValueNotifier<int> step;
  final List<_Shell> launched;
  final bool fireworks;
  final Rect words;
  final bool square;

  Offset _at(num x, num y) => Offset(
    frame.left + (x.floor() + .5) * frame.scale,
    frame.top + (y.floor() + .5) * frame.scale,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final now = step.value;
    final s = frame.scale;

    if (square) {
      final dim = <Offset>[];
      for (final (i, (x, y)) in _bulbs.indexed) {
        if ((now ~/ 9 + i * 3) % 5 == 0) dim.add(_at(x, y));
      }
      _dots(canvas, dim, const Color(0xB31A2126), s * 4);

      for (final (i, (x, y)) in _treeLights.indexed) {
        final lit = (now ~/ 7 + i) % 3;
        if (lit == 0) continue;
        _dots(canvas, [_at(x, y)], lit == 1 ? _gold : _red, s);
      }
    }

    if (fireworks) {
      for (final shell in _show) {
        _burst(canvas, size, shell, (now - shell.start) % _showLength);
      }
      for (final shell in launched) {
        _burst(canvas, size, shell, now - shell.start);
      }
    }
    _snowfall(canvas, size, now);
  }

  void _burst(Canvas canvas, Size size, _Shell shell, int age) {
    if (age < 0 || age >= _Shell.life) return;
    final s = frame.scale;
    // A phone's sky is lower: its bursts are smaller, and open under the
    // words that run across it.
    final phone = size.width < 560;
    final radius = shell.radius * (phone ? .72 : 1);
    final top =
        phone
            ? math.max(shell.y, (words.bottom - frame.top) / s + radius)
            : shell.y;
    if (age < _Shell._climb) {
      final up = 1 - math.pow(1 - age / _Shell._climb, 2);
      final y = 66 - (66 - top) * up;
      _dots(canvas, [_at(shell.x, y)], shell.heart, s);
      _dots(
        canvas,
        [_at(shell.x, y + 2), _at(shell.x, y + 4)],
        shell.heart.withValues(alpha: .4),
        s,
      );
      return;
    }
    final t = (age - _Shell._climb) / _Shell._open;
    final spread = radius * (1 - math.pow(1 - t, 3));
    final fall = radius * .4 * t * t;
    final fade = t < .6 ? 1.0 : 1 - (t - .6) / .4;

    // The snow catches the first light of a burst.
    if (square && t < .3) {
      canvas.drawRect(
        Rect.fromLTRB(0, frame.top + 138 * s, size.width, size.height - 9 * s),
        Paint()..color = shell.color.withValues(alpha: .09 * (1 - t / .3)),
      );
    }
    Offset spark(int arm, int arms, double reach, double drop) {
      final angle = 2 * math.pi * arm / arms;
      return _at(
        shell.x + math.cos(angle) * spread * reach,
        top + math.sin(angle) * spread * reach * .92 + fall * drop,
      );
    }

    for (final (ring, alpha) in const [
      (1.0, 1.0),
      (.88, .8),
      (.76, .5),
      (.62, .28),
    ]) {
      _dots(
        canvas,
        [
          for (var arm = 0; arm < shell.arms; arm++)
            // Late sparks go out one by one.
            if (t <= .7 || (arm * 7 + age) % 3 != 0)
              spark(arm, shell.arms, ring, ring),
        ],
        shell.color.withValues(alpha: alpha * fade),
        s,
      );
    }
    _dots(
      canvas,
      [
        for (var arm = 0; arm < shell.arms ~/ 2; arm++)
          spark(arm * 2 + 1, shell.arms, .5, .6),
      ],
      shell.heart.withValues(alpha: fade * .9),
      s,
    );
  }

  void _snowfall(Canvas canvas, Size size, int now) {
    final s = frame.scale;
    final columns = (size.width / s).ceil();
    final rows = (size.height / s).floor() - 9;
    final random = math.Random(11);
    final near = <Offset>[], far = <Offset>[];
    for (var i = 0; i < columns * rows ~/ 1100; i++) {
      final speed = .35 + random.nextDouble() * .55;
      final sway = random.nextDouble() * 6.3;
      final x = random.nextDouble() * columns + math.sin(now * .03 + sway) * 3;
      final y = (random.nextDouble() * rows + now * speed) % rows;
      final at = Offset((x.floor() + .5) * s, (y.floor() + .5) * s);
      if (!words.contains(at)) (speed > .62 ? near : far).add(at);
    }
    _dots(canvas, far, _snow.withValues(alpha: .5), s);
    _dots(canvas, near, _snow.withValues(alpha: .9), s);
  }

  @override
  bool shouldRepaint(_NightPainter old) =>
      old.frame != frame || old.fireworks != fireworks || old.words != words;
}
