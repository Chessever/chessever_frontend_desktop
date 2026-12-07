import 'dart:collection';
import 'dart:ui' as ui;

import '../art/board_theme.dart';
import '../art/paper.dart';
import '../art/piece_set.dart';

/// The resting marks of a paper board, baked into one strip per theme and
/// square size: the last move's turned corner and crease, and a check's cut
/// tile, each for a light and a dark tile. A board then draws a mark as one
/// image, and paints it live only while it is folding.
final class PaperMarks {
  PaperMarks._(this.image, this.cell);

  final ui.Image image;

  /// Device pixels per square in this strip.
  final double cell;

  static const int dogEar = 0;
  static const int scar = 2;
  static const int cut = 4;

  static const double _pad = 1;

  /// Source rect of mark [kind] ([dogEar], [scar] or [cut]) for a light or
  /// dark tile.
  ui.Rect src(int kind, {required bool lightTile}) {
    final i = kind + (lightTile ? 0 : 1);
    return ui.Rect.fromLTWH(i * (cell + _pad * 2) + _pad, _pad, cell, cell);
  }

  static final LinkedHashMap<(String, double), PaperMarks> _cache =
      LinkedHashMap();
  static const int _limit = 8;

  /// The marks for [theme] at squares of [devicePixels].
  static PaperMarks of(TesseraBoardTheme theme, double devicePixels) {
    final cell = PieceAtlas.bucketFor(devicePixels);
    final key = (theme.id, cell);
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit;
      return hit;
    }
    final marks = _build(theme, cell);
    _cache[key] = marks;
    if (_cache.length > _limit) _cache.remove(_cache.keys.first);
    return marks;
  }

  static PaperMarks _build(TesseraBoardTheme theme, double cell) {
    final colors = PaperColors.of(theme);
    final stride = cell + _pad * 2;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    for (var i = 0; i < 6; i++) {
      final light = i.isEven;
      final r = ui.Rect.fromLTWH(i * stride + _pad, _pad, cell, cell);
      switch (i ~/ 2) {
        case 0:
          paintDogEar(canvas, r, colors, light, 1, 1);
        case 1:
          paintCreaseScar(canvas, r, colors, 1);
        case 2:
          paintCutTile(canvas, r, colors, light, paperCutRest, 1);
      }
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync((stride * 6).ceil(), stride.ceil());
    picture.dispose();
    return PaperMarks._(image, cell);
  }
}
