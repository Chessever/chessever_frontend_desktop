import 'dart:math' as math;

import 'package:chessever/desktop/widgets/smart_event/smart_event_board_window.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/screens/group_event/smart_event/smart_event_tiers.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/png_asset.dart';
import 'package:chessground/chessground.dart' show PieceAssets;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The time controls a smart event can hold, slow to fast, with the token
/// its criteria store and the mark the plate draws for it.
const List<({String token, String asset})> _kPlateFormats = [
  (token: 'standard', asset: PngAsset.classicalIcon),
  (token: 'rapid', asset: PngAsset.rapidIcon),
  (token: 'blitz', asset: PngAsset.blitzIcon),
];

/// The plate's own board: quiet squares a step or two off the plate's ink,
/// never the reader's board theme, so every plate reads as one family beside
/// the event covers. [mark] is its one colour, a tonal step of the accent.
@immutable
class SmartPlatePalette {
  const SmartPlatePalette._({
    required this.ink,
    required this.lightSquare,
    required this.darkSquare,
    required this.mark,
    required this.edge,
    required this.label,
  });

  /// The plate's ground, under the band.
  final Color ink;
  final Color lightSquare;
  final Color darkSquare;

  /// The defining move's squares, or a tier's home square.
  final Color mark;

  /// The plate's hairline.
  final Color edge;

  /// The band's figures and the deck's strokes.
  final Color label;

  static SmartPlatePalette of(BuildContext context) =>
      context.chessColors.isLight ? _light : _dark;

  // Dark: the phone's plate. Grey squares on near-black, light enough that
  // a black piece keeps its edge; the mark is the brand cyan at a third.
  static const _dark = SmartPlatePalette._(
    ink: Color(0xFF0C0C0E),
    lightSquare: Color(0xFF4C4C52),
    darkSquare: Color(0xFF39393E),
    mark: Color(0x520FB4E5),
    edge: Color(0x0FFFFFFF),
    label: kWhiteColor70,
  );

  // Light: two zinc steps on the app's hairline grey, the mark the light
  // theme's accent at a third.
  static const _light = SmartPlatePalette._(
    ink: Color(0xFFD9D9DE),
    lightSquare: Color(0xFFF1F1F4),
    darkSquare: Color(0xFFC6C6CE),
    mark: Color(0x52005F7F),
    edge: Color(0x14000000),
    label: Color(0xFF52525B),
  );
}

/// A smart event's plate, where an event card keeps its cover: a window
/// onto a real board, cut on square lines. What it shows, first that
/// applies (the phone's rule):
///
/// 1. an opening ([opening]): the position its line reaches, the move that
///    defines it marked on both squares, framed where the line played;
/// 2. a level ([minElo]): its piece of the title ladder (Super GM the king,
///    GM the queen, IM the rook, FM the bishop, CM the knight) alone on its
///    home square, the square marked;
/// 3. else the stacked-boards deck, the fastest time control's mark on its
///    front board.
///
/// A window with a level or time controls to state ends in a band one square
/// tall: the floor ("2700+") on the left, the time controls on the right.
class SmartEventPlate extends ConsumerWidget {
  const SmartEventPlate({
    super.key,
    required this.width,
    required this.height,
    required this.minElo,
    this.formatsAndStates = const <String>{},
    this.events = 2,
    this.seed = 0,
    this.opening,
    this.radius = 6,
  });

  final double width;
  final double height;

  /// The game-average floor; 0 with no level picked.
  final int minElo;
  final Set<String> formatsAndStates;

  /// How many events the smart event gathers: the deck's thickness.
  final int events;

  /// Deals the deck (see [smartDeckSeed]).
  final int seed;

  /// The opening the plate shows, when the smart event is built on one.
  final SmartPlateLine? opening;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = SmartPlatePalette.of(context);
    final glyphs = [
      for (final format in _kPlateFormats)
        if (formatsAndStates.contains(format.token)) format.asset,
    ];
    final level = minElo > 0;
    final band = level || glyphs.isNotEmpty;
    final square = math.min(
      width / kSmartPlateFiles,
      height / kSmartPlateRanks,
    );
    final windowRanks = band ? kSmartPlateRanks - 1 : kSmartPlateRanks;

    Widget board(String fen, SmartBoardWindow window, Set<Square> marks) {
      final pieces =
          ref.watch(
            boardSettingsProviderNew.select((s) => s.valueOrNull?.pieceAssets),
          ) ??
          const BoardSettingsNew().pieceAssets;
      return SizedBox(
        width: width,
        height: height,
        child: Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: ColoredBox(
              color: palette.ink,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SmartEventBoardWindow(
                    square: square,
                    fen: fen,
                    window: window,
                    marks: marks,
                    pieces: pieces,
                  ),
                  if (band)
                    SmartPlateBand(
                      square: square,
                      width: square * kSmartPlateFiles,
                      floor: level ? minElo : null,
                      glyphs: glyphs,
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (opening case final line?) {
      if (resolveSmartPlateLine(line) case final position?) {
        return board(position.fen, position.window(ranks: windowRanks), {
          position.from,
          position.to,
        });
      }
    }
    if (level) {
      final tier = smartTierAtOrBelow(minElo);
      if (tier != null) {
        return board(
          smartTierPlateFen(tier),
          smartBoardWindowAround(tier.home, ranks: windowRanks),
          {tier.home},
        );
      }
      // A floor under every tier: an empty crop of the board, its floor in
      // the band.
      return board(
        '8/8/8/8/8/8/8/8 w - - 0 1',
        smartBoardWindowAround(Square.d1, ranks: windowRanks),
        const {},
      );
    }

    final side = math.min(width * 0.86, height * 0.84);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: palette.ink,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: palette.edge),
      ),
      child: Center(
        child: SmartEventDeck(
          size: side,
          ink: palette.label,
          background: palette.ink,
          seed: seed,
          behind: events.clamp(1, 3),
          pace: smartDeckPace(formatsAndStates),
          glyph: smartDeckGlyph(formatsAndStates),
        ),
      ),
    );
  }
}

/// [window] of the board in [fen], [square] points a square, with [marks]
/// in the palette's mark. Exactly [SmartBoardWindow.files] x
/// [SmartBoardWindow.ranks] whole squares, White at the bottom.
class SmartEventBoardWindow extends StatelessWidget {
  const SmartEventBoardWindow({
    super.key,
    required this.square,
    required this.fen,
    required this.window,
    required this.pieces,
    this.marks = const {},
  });

  final double square;
  final String fen;
  final SmartBoardWindow window;
  final PieceAssets pieces;
  final Set<Square> marks;

  @override
  Widget build(BuildContext context) {
    final palette = SmartPlatePalette.of(context);
    Board board;
    try {
      board = Setup.parseFen(fen).board;
    } on FenException {
      board = Board.empty;
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cache = (square * dpr).round().clamp(1, 512);
    return RepaintBoundary(
      child: ExcludeSemantics(
        child: SizedBox(
          width: square * window.files,
          height: square * window.ranks,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _WindowSquaresPainter(
                    window: window,
                    marks: marks,
                    palette: palette,
                  ),
                ),
              ),
              for (final (at, piece) in board.pieces)
                if (window.contains(at))
                  if (pieces[piece.kind] case final image?)
                    Positioned(
                      left: (at.file - window.file) * square,
                      top: (window.rank + window.ranks - 1 - at.rank) * square,
                      width: square,
                      height: square,
                      child: Image(
                        image: ResizeImage.resizeIfNeeded(cache, cache, image),
                        filterQuality: FilterQuality.medium,
                        gaplessPlayback: true,
                        excludeFromSemantics: true,
                      ),
                    ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WindowSquaresPainter extends CustomPainter {
  const _WindowSquaresPainter({
    required this.window,
    required this.marks,
    required this.palette,
  });

  final SmartBoardWindow window;
  final Set<Square> marks;
  final SmartPlatePalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final square = size.width / window.files;
    final paint = Paint();
    for (var f = 0; f < window.files; f++) {
      for (var r = 0; r < window.ranks; r++) {
        final file = window.file + f;
        final rank = window.rank + r;
        final rect = Rect.fromLTWH(
          f * square,
          (window.ranks - 1 - r) * square,
          square,
          square,
        );
        // a1 is a dark square.
        final dark = (file + rank).isEven;
        canvas.drawRect(
          rect,
          paint..color = dark ? palette.darkSquare : palette.lightSquare,
        );
        final marked = marks.any((s) => s.file == file && s.rank == rank);
        if (marked) canvas.drawRect(rect, paint..color = palette.mark);
      }
    }
  }

  @override
  bool shouldRepaint(_WindowSquaresPainter old) =>
      old.window != window ||
      old.palette != palette ||
      old.marks.length != marks.length ||
      !old.marks.containsAll(marks);
}

/// The plate's margin under a window, one square tall: what a real board's
/// coordinate margin would hold, here the level's floor ("2700+") on the
/// left and the time controls' marks on the right, in the plate's ink.
class SmartPlateBand extends StatelessWidget {
  const SmartPlateBand({
    super.key,
    required this.square,
    required this.width,
    this.floor,
    this.glyphs = const [],
  });

  final double square;
  final double width;

  /// The level's floor, printed "2700+"; null prints none.
  final int? floor;

  /// Time-control mark assets, slow to fast.
  final List<String> glyphs;

  @override
  Widget build(BuildContext context) {
    final ink = SmartPlatePalette.of(context).label;
    final inset = square * 0.32;
    final glyph = math.min(square * 0.56, 14.0);
    return SizedBox(
      width: width,
      height: square,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: inset),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (floor != null)
              // The floor takes the room the marks leave: on a small plate
              // an even split would cut "2500+" short.
              Expanded(
                child: Text(
                  '$floor+',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.fade,
                  // Its line box is its glyphs' box, so the Row centres the
                  // figures, not a line with room for descenders.
                  textHeightBehavior: const TextHeightBehavior(
                    applyHeightToFirstAscent: false,
                    applyHeightToLastDescent: false,
                    leadingDistribution: TextLeadingDistribution.even,
                  ),
                  style: TextStyle(
                    fontSize: (square * 0.5).clamp(10.5, 13.0),
                    height: 1,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                    color: ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              )
            else
              const Spacer(),
            for (final (i, asset) in glyphs.indexed) ...[
              if (i > 0) SizedBox(width: glyph * 0.4),
              SmartPlateGlyph(asset, size: glyph, ink: ink),
            ],
          ],
        ),
      ),
    );
  }
}

/// A time-control mark as a flat silhouette in [ink], so a plate's one
/// colour stays its board mark (the bolt's blue never comes along). The bolt
/// and the rabbit coin are silhouettes already; the owl is drawn into its
/// coin, so the coin is kept in [ink] and the owl cut out of it by
/// brightness.
class SmartPlateGlyph extends StatelessWidget {
  const SmartPlateGlyph(
    this.asset, {
    super.key,
    required this.size,
    required this.ink,
  });

  /// [PngAsset.classicalIcon], [PngAsset.rapidIcon] or [PngAsset.blitzIcon].
  final String asset;
  final double size;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cache = (size * dpr).round().clamp(1, 256);
    if (asset != PngAsset.classicalIcon) {
      return Image.asset(
        asset,
        width: size,
        height: size,
        fit: BoxFit.contain,
        color: ink,
        colorBlendMode: BlendMode.srcIn,
        cacheWidth: cache,
        cacheHeight: cache,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        excludeFromSemantics: true,
      );
    }
    // Colour: the ink, flat. Alpha: brightness plus coverage less one, so
    // the white coin stays, the black owl and the clear corners go, and the
    // anti-aliased edges keep their softness.
    final r = (ink.r * 255).roundToDouble();
    final g = (ink.g * 255).roundToDouble();
    final b = (ink.b * 255).roundToDouble();
    final a = ink.a;
    return ColorFiltered(
      colorFilter: ColorFilter.matrix(<double>[
        0, 0, 0, 0, r, //
        0, 0, 0, 0, g, //
        0, 0, 0, 0, b, //
        0.299 * a, 0.587 * a, 0.114 * a, a, -255 * a,
      ]),
      child: Image.asset(
        PngAsset.classicalIcon,
        width: size,
        height: size,
        fit: BoxFit.contain,
        cacheWidth: cache,
        cacheHeight: cache,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        excludeFromSemantics: true,
      ),
    );
  }
}

/// How fast the smart event's games are: the deck fans wider the faster
/// they go.
enum SmartDeckPace { calm, classical, rapid, blitz }

/// The smart event's mark with no opening and no level to show (a time
/// control, a status): stacked boards.
///
/// - The boards behind the front one count the events it gathers (one to
///   three), so a busy smart event reads as a thicker deck.
/// - The fan opens with the pace: classical sits nearly square, rapid
///   spreads, blitz splays wide.
/// - The front board carries the fastest time control's mark ([glyph]), or
///   nothing: never squares that stand for nothing.
class SmartEventDeck extends StatelessWidget {
  const SmartEventDeck({
    super.key,
    required this.size,
    required this.ink,
    required this.background,
    required this.seed,
    this.behind = 2,
    this.pace = SmartDeckPace.calm,
    this.glyph,
  });

  /// The side of the square the deck is drawn in.
  final double size;
  final Color ink;
  final Color background;

  /// Nudges the fan, so equal counts and paces still sit differently.
  /// Stable across launches (see [smartDeckSeed]).
  final int seed;

  /// Boards behind the front one, clamped to 1..3.
  final int behind;
  final SmartDeckPace pace;

  /// A time-control mark drawn on the front board as a flat silhouette in
  /// [ink]; null leaves the face bare.
  final String? glyph;

  @override
  Widget build(BuildContext context) {
    final unit = size / 24;
    final face = _SmartDeckPainter.frontRect(unit);
    final mark = glyph;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _SmartDeckPainter(
                ink: ink,
                background: background,
                seed: seed,
                behind: behind.clamp(1, 3),
                pace: pace,
              ),
            ),
          ),
          if (mark != null)
            Positioned.fromRect(
              rect: face.deflate(unit * 2.4),
              child: Center(
                child: SmartPlateGlyph(
                  mark,
                  size: face.width - unit * 4.8,
                  ink: ink,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A stable seed for a smart event's deck, from the parts that make its
/// combination (String.hashCode is not promised to hold across launches).
int smartDeckSeed(Iterable<Object?> parts) {
  var h = 0x811C9DC5;
  for (final unit in parts.join('|').codeUnits) {
    h = ((h ^ unit) * 0x01000193) & 0xFFFFFFFF;
  }
  return h;
}

/// The fastest of a smart event's time controls as its mark, or null with
/// none picked: what the deck's front board carries.
String? smartDeckGlyph(Set<String> formatsAndStates) {
  if (formatsAndStates.contains('blitz')) return PngAsset.blitzIcon;
  if (formatsAndStates.contains('rapid')) return PngAsset.rapidIcon;
  if (formatsAndStates.contains('standard')) return PngAsset.classicalIcon;
  return null;
}

/// The deck's pace for a smart event's time controls: the fastest wins.
SmartDeckPace smartDeckPace(Set<String> formatsAndStates) {
  if (formatsAndStates.contains('blitz')) return SmartDeckPace.blitz;
  if (formatsAndStates.contains('rapid')) return SmartDeckPace.rapid;
  if (formatsAndStates.contains('standard')) return SmartDeckPace.classical;
  return SmartDeckPace.calm;
}

class _SmartDeckPainter extends CustomPainter {
  const _SmartDeckPainter({
    required this.ink,
    required this.background,
    required this.seed,
    required this.behind,
    required this.pace,
  });

  final Color ink;
  final Color background;
  final int seed;
  final int behind;
  final SmartDeckPace pace;

  /// The front board, on the 24-unit grid the boards glyph is drawn on.
  static Rect frontRect(double unit) =>
      Rect.fromLTWH(6.5 * unit, 5.5 * unit, 11 * unit, 11 * unit);

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / 24;
    // The fan, in degrees, by pace, with a seeded lean of a degree or two
    // so two decks of the same pace still sit differently.
    final spread = switch (pace) {
      SmartDeckPace.calm => 7.0,
      SmartDeckPace.classical => 4.0,
      SmartDeckPace.rapid => 9.0,
      SmartDeckPace.blitz => 15.0,
    };
    final lean = ((seed >> 3) % 5 - 2) * 0.6;

    final back = <({Offset centre, double side, double degrees, double reach})>[
      (
        centre: const Offset(6.6, 12.9),
        side: 8.6,
        degrees: -spread + lean,
        reach: 1,
      ),
      if (behind >= 2)
        (
          centre: const Offset(17.4, 12.9),
          side: 8.6,
          degrees: spread + lean,
          reach: 1,
        ),
      if (behind >= 3)
        (
          centre: const Offset(12, 7.6),
          side: 9.2,
          degrees: spread / 3 + lean,
          reach: 0.8,
        ),
    ];
    // With a single board behind, it leans out on the side the seed picks.
    if (behind == 1 && seed.isOdd) {
      back[0] = (
        centre: const Offset(17.4, 12.9),
        side: 8.6,
        degrees: spread + lean,
        reach: 1,
      );
    }

    final knock = Paint()..color = background;
    final edge =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2 * unit
          ..strokeJoin = StrokeJoin.round;
    // The furthest board first, so each nearer one knocks it out.
    for (final b in back.reversed) {
      canvas.save();
      canvas.translate(b.centre.dx * unit, b.centre.dy * unit);
      canvas.rotate(b.degrees * math.pi / 180);
      final r = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset.zero,
          width: b.side * unit,
          height: b.side * unit,
        ),
        Radius.circular(1.2 * unit),
      );
      canvas.drawRRect(r, knock);
      canvas.drawRRect(r, edge..color = ink.withValues(alpha: 0.55 * b.reach));
      canvas.restore();
    }

    final face = frontRect(unit);
    final front = RRect.fromRectAndRadius(face, Radius.circular(1.3 * unit));
    canvas.drawRRect(front, knock);
    canvas.drawRRect(front, Paint()..color = ink.withValues(alpha: 0.14));
    canvas.drawRRect(
      front,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3 * unit
        ..color = ink,
    );
  }

  @override
  bool shouldRepaint(_SmartDeckPainter old) =>
      old.ink != ink ||
      old.background != background ||
      old.seed != seed ||
      old.behind != behind ||
      old.pace != pace;
}
