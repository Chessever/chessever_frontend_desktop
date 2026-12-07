import 'dart:collection';
import 'dart:ui' as ui;

import '../art/board_theme.dart';
import '../art/images.dart';
import '../art/paper.dart';
import '../art/piece_set.dart';
import '../core/position.dart';
import '../fx/shaders.dart';

/// Baked board surfaces, shared by every board of the same theme and size.
abstract final class SurfaceCache {
  static final LinkedHashMap<(String, double, int, int), ui.Image> _images =
      LinkedHashMap();

  // Large boards bake large textures (a 1600 px board is ~10 MB), so only a
  // handful are kept.
  static const int _limit = 8;

  /// For benchmarks only: false makes every board draw its squares live, to
  /// measure what baking saves (the README's ablation). Keep it true.
  static bool bakeSurfaces = true;

  /// The baked surface for [theme] at [sidePx] device pixels with corners
  /// rounded to [radiusPx], or null while a textured theme's shader is still
  /// loading (callers then draw flat squares live, for that moment only).
  ///
  /// Flat themes are baked too, without a shader: drawn live, a flat board
  /// costs more than twice the raster time of a baked one.
  static ui.Image? lookup(
    TesseraBoardTheme theme,
    double sidePx,
    double radiusPx,
  ) {
    if (!bakeSurfaces || !(sidePx > 0)) return null;
    // An image surface waits for its image; the board draws flat squares
    // until then, and repaints when it arrives.
    final source = theme.paintSurface == null ? theme.image : null;
    final picture = source == null ? null : TesseraImage.of(source);
    if (picture != null && picture.image == null) return null;
    // Flat, paper and image surfaces are drawn with the canvas; the others
    // need the surface shader.
    final canvasOnly =
        theme.paintSurface != null ||
        picture != null ||
        theme.surface == TesseraSurface.flat ||
        theme.surface == TesseraSurface.paper;
    final program = TesseraShaders.surface;
    if (!canvasOnly && program == null) {
      TesseraShaders.load();
      return null;
    }
    // Bake at the next atlas bucket so a window resize does not bake a new
    // texture on every frame. The corner radius is keyed as a share of the
    // side, in 1/1024 steps (under half a pixel on a 400 px board): a fixed
    // radius on a resizing board then stays one texture per bucket instead
    // of re-baking for every half-pixel of drift.
    //
    // Flat and image surfaces are baked at the board's own size instead:
    // they bake in a fraction of a millisecond, and drawn 1:1 their square
    // edges stay exactly where squares drawn one by one would put them.
    final exact = drawsAtOwnSize(theme);
    final side = exact ? sidePx : PieceAtlas.bucketFor(sidePx / 8) * 8;
    final ratio = (radiusPx.clamp(0.0, sidePx) / sidePx * 1024).round();
    final radius = ratio / 1024 * side;
    final key = (theme.id, side, ratio, picture?.revision ?? 0);
    final hit = _images.remove(key);
    if (hit != null) {
      _images[key] = hit;
      return hit;
    }
    final custom = theme.paintSurface;
    final decoded = picture?.image;
    final image = switch (theme.surface) {
      _ when custom != null => _bakeWith(theme, custom, side, radius),
      _ when decoded != null => _bakeWith(
        theme,
        (canvas, side) => _paintCover(canvas, decoded, side),
        side,
        radius,
      ),
      TesseraSurface.flat => _bakeFlat(theme, side, radius),
      TesseraSurface.paper => _bakePaper(theme, side, radius),
      _ => _bake(program!, theme, side, radius),
    };
    _images[key] = image;
    if (_images.length > _limit) _images.remove(_images.keys.first);
    return image;
  }

  /// Whether [theme]'s surface is baked at the board's own device size and
  /// drawn 1:1 (flat and image surfaces), rather than at a size bucket and
  /// scaled. A board of a fractional device size gets a texture one pixel
  /// wider whose last column is the board's partial pixel.
  static bool drawsAtOwnSize(TesseraBoardTheme theme) =>
      theme.paintSurface == null &&
      (theme.image != null || theme.surface == TesseraSurface.flat);

  /// Records [paint] into a texture `side` wide (rounded up to whole
  /// pixels) with the corners rounded to [radius] and the theme's color
  /// filter applied. The filter runs here, once per size, never per frame.
  static ui.Image _record(
    TesseraBoardTheme theme,
    double side,
    double radius,
    void Function(ui.Canvas canvas) paint,
  ) {
    final rect = ui.Rect.fromLTWH(0, 0, side, side);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    if (radius > 0) {
      canvas.clipRRect(
        ui.RRect.fromRectAndRadius(rect, ui.Radius.circular(radius)),
      );
    }
    final filter = theme.colorFilter;
    if (filter != null) canvas.saveLayer(rect, ui.Paint()..colorFilter = filter);
    paint(canvas);
    if (filter != null) canvas.restore();
    final picture = recorder.endRecording();
    final pixels = side.ceil();
    final image = picture.toImageSync(pixels, pixels);
    picture.dispose();
    return image;
  }

  static ui.Image _bakeFlat(
    TesseraBoardTheme theme,
    double side,
    double radius,
  ) {
    return _record(theme, side, radius, (canvas) {
      if (theme.seams) {
        final sq = side / 8;
        final paint = ui.Paint();
        for (var row = 0; row < 8; row++) {
          for (var col = 0; col < 8; col++) {
            paint.color = (row + col).isEven ? theme.light : theme.dark;
            canvas.drawRect(ui.Rect.fromLTWH(col * sq, row * sq, sq, sq), paint);
          }
        }
        return;
      }
      canvas
        ..drawRect(
          ui.Rect.fromLTWH(0, 0, side, side),
          ui.Paint()..color = theme.light,
        )
        ..drawPath(
          FlatBoardCache.darkSquares(side, 0),
          ui.Paint()..color = theme.dark,
        );
    });
  }

  static ui.Image _bakeWith(
    TesseraBoardTheme theme,
    void Function(ui.Canvas canvas, double side) paint,
    double side,
    double radius,
  ) {
    return _record(theme, side, radius, (canvas) => paint(canvas, side));
  }

  /// [image] scaled to cover the board and centered, like `BoxFit.cover`.
  static void _paintCover(ui.Canvas canvas, ui.Image image, double side) {
    final w = image.width.toDouble();
    final h = image.height.toDouble();
    final crop = w < h ? w : h;
    canvas.drawImageRect(
      image,
      ui.Rect.fromLTWH((w - crop) / 2, (h - crop) / 2, crop, crop),
      ui.Rect.fromLTWH(0, 0, side, side),
      // Mipmapped and not antialiased, as an Image widget paints a texture:
      // a partial last pixel is covered or not by its centre, never blended.
      ui.Paint()
        ..filterQuality = ui.FilterQuality.medium
        ..isAntiAlias = false,
    );
  }

  static ui.Image _bakePaper(
    TesseraBoardTheme theme,
    double side,
    double radius,
  ) {
    return _record(
      theme,
      side,
      radius,
      (canvas) => paintPaperSurface(canvas, side, PaperColors.of(theme)),
    );
  }

  static ui.Image _bake(
    ui.FragmentProgram program,
    TesseraBoardTheme theme,
    double side,
    double radius,
  ) {
    final shader = program.fragmentShader();
    var i = 0;
    // Index-based setters keep this working on Flutter < 3.51, which has
    // no by-name uniform API.
    // ignore: deprecated_member_use
    void f(double v) => shader.setFloat(i++, v);
    void c(ui.Color color) {
      f(color.r);
      f(color.g);
      f(color.b);
      f(color.a);
    }

    f(side);
    f(side);
    c(theme.light);
    c(theme.dark);
    c(theme.chips[0]);
    c(theme.chips[1]);
    c(theme.chips[2]);
    f(switch (theme.surface) {
      TesseraSurface.flat => 0,
      TesseraSurface.grain => 1,
      TesseraSurface.terrazzo => 2,
      TesseraSurface.ink => 3,
      TesseraSurface.paper => 0, // baked by _bakePaper
    });
    f(theme.seed);
    f(theme.grain);

    return _record(
      theme,
      side,
      radius,
      (canvas) => canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, side, side),
        ui.Paint()..shader = shader,
      ),
    );
  }
}

/// Cached geometry for flat boards: the dark squares as one path, so a flat
/// board is two draw calls (light rounded rect, dark path).
abstract final class FlatBoardCache {
  static final LinkedHashMap<(double, double), ui.Path> _paths =
      LinkedHashMap();

  static ui.Path darkSquares(double side, double radius) {
    final key = (side, radius);
    final hit = _paths.remove(key);
    if (hit != null) {
      _paths[key] = hit;
      return hit;
    }
    final sq = side / 8;
    final path = ui.Path();
    for (var row = 0; row < 8; row++) {
      for (var col = 0; col < 8; col++) {
        if ((row + col).isEven) continue; // light square
        final r = ui.Rect.fromLTWH(col * sq, row * sq, sq, sq);
        final bottomLeft = row == 7 && col == 0;
        final topRight = row == 0 && col == 7;
        if (radius > 0 && (bottomLeft || topRight)) {
          path.addRRect(
            ui.RRect.fromRectAndCorners(
              r,
              bottomLeft:
                  bottomLeft ? ui.Radius.circular(radius) : ui.Radius.zero,
              topRight: topRight ? ui.Radius.circular(radius) : ui.Radius.zero,
            ),
          );
        } else {
          path.addRect(r);
        }
      }
    }
    _paths[key] = path;
    if (_paths.length > 24) _paths.remove(_paths.keys.first);
    return path;
  }
}

/// Rank and file labels recorded once per board size step and orientation.
abstract final class CoordinateCache {
  static final LinkedHashMap<(double, TesseraSide, String), ui.Picture> _pics =
      LinkedHashMap();

  /// Labels for a board of [side], recorded at [side] rounded to 16 px and
  /// returned with that size for the caller to scale by. A resizing board
  /// reuses one picture per step instead of laying out sixteen paragraphs
  /// every frame; the scale is never more than a few percent.
  static (ui.Picture, double) of(
    double side,
    TesseraSide orientation,
    TesseraBoardTheme theme,
  ) {
    final style = theme.coordinateStyle;
    final fixed = style.fontSize != null;
    // Labels of a fixed size cannot be scaled into place: they are recorded
    // for the exact side. Feeds hold boards of one size, so this still
    // records once per size.
    final recorded = fixed
        ? side
        : (side / 16).roundToDouble().clamp(1.0, 4096.0) * 16;
    final key = (recorded, orientation, theme.id);
    final hit = _pics.remove(key);
    if (hit != null) {
      _pics[key] = hit;
      return (hit, recorded);
    }
    if (style.layout == TesseraCoordinateLayout.corners) {
      final picture = _corners(recorded, orientation, theme);
      _pics[key] = picture;
      if (_pics.length > 8) _pics.remove(_pics.keys.first);
      return (picture, recorded);
    }
    final sq = recorded / 8;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final fontSize = (sq * 0.19).clamp(7.0, 15.0);
    void label(
      String text,
      double x,
      double y,
      bool onDark, {
      required bool alignRight,
    }) {
      final builder =
          ui.ParagraphBuilder(
              ui.ParagraphStyle(
                fontSize: fontSize,
                fontWeight: ui.FontWeight.w600,
                textAlign: alignRight ? ui.TextAlign.right : ui.TextAlign.left,
              ),
            )
            ..pushStyle(
              ui.TextStyle(
                color: (onDark ? theme.light : theme.dark).withValues(
                  alpha: 0.82,
                ),
              ),
            )
            ..addText(text);
      final p =
          builder.build()..layout(ui.ParagraphConstraints(width: sq * 0.9));
      canvas.drawParagraph(p, ui.Offset(alignRight ? x - sq * 0.9 : x, y));
    }

    final white = orientation == TesseraSide.white;
    final inset = sq * 0.06;
    for (var row = 0; row < 8; row++) {
      final rank = white ? 8 - row : row + 1;
      label(
        '$rank',
        inset,
        row * sq + inset * 0.6,
        row.isOdd,
        alignRight: false,
      );
    }
    for (var col = 0; col < 8; col++) {
      final file = String.fromCharCode(0x61 + (white ? col : 7 - col));
      final onDark = (7 + col).isOdd;
      label(
        file,
        (col + 1) * sq - inset,
        8 * sq - fontSize * 1.32 - inset * 0.4,
        onDark,
        alignRight: true,
      );
    }
    final picture = recorder.endRecording();
    _pics[key] = picture;
    if (_pics.length > 8) _pics.remove(_pics.keys.first);
    return (picture, recorded);
  }

  /// The classic placement: ranks in the top-right corner of the right-hand
  /// file's squares, files in the bottom-left corner of the bottom rank's,
  /// each in the color of the other square. Laid out as a [TextPainter]
  /// with a 1.0 line height would, so the glyphs land on the same pixels.
  static ui.Picture _corners(
    double side,
    TesseraSide orientation,
    TesseraBoardTheme theme,
  ) {
    final style = theme.coordinateStyle;
    final sq = side / 8;
    final fontSize = style.fontSize ?? (sq * 0.19).clamp(7.0, 15.0);
    final inset = style.inset ?? sq * 0.06;
    final white = orientation == TesseraSide.white;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);

    ui.Paragraph label(String text, int row, int col) {
      // Squares are light where row + column is even, counted from the
      // top-left; a label takes the other square's color.
      final color = (row + col).isEven ? theme.dark : theme.light;
      final builder =
          ui.ParagraphBuilder(ui.ParagraphStyle(textDirection: ui.TextDirection.ltr))
            ..pushStyle(
              ui.TextStyle(
                color: style.opacity == 1
                    ? color
                    : color.withValues(alpha: color.a * style.opacity),
                fontSize: fontSize,
                fontWeight: style.fontWeight,
                fontFamily: style.fontFamily,
                height: 1.0,
              ),
            )
            ..addText(text);
      final paragraph = builder.build()
        ..layout(const ui.ParagraphConstraints(width: double.infinity));
      // TextPainter lays an unbounded paragraph out again at its own width.
      return paragraph
        ..layout(ui.ParagraphConstraints(width: paragraph.maxIntrinsicWidth));
    }

    for (var row = 0; row < 8; row++) {
      final p = label(white ? '${8 - row}' : '${row + 1}', row, 7);
      canvas.drawParagraph(
        p,
        ui.Offset(7 * sq + (sq - p.maxIntrinsicWidth) - inset, row * sq + inset),
      );
    }
    for (var col = 0; col < 8; col++) {
      final p = label(
        String.fromCharCode(0x61 + (white ? col : 7 - col)),
        7,
        col,
      );
      canvas.drawParagraph(
        p,
        ui.Offset(col * sq + inset, 7 * sq + (sq - p.height) - inset),
      );
    }
    return recorder.endRecording();
  }
}
