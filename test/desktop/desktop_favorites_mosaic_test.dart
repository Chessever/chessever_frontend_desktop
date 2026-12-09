import 'dart:math' as math;

import 'package:chessever/desktop/widgets/desktop_favorites_mosaic.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The Favorites tile's art box: 64% of a two-row tile.
  const size = Size(170, 212);

  test('rows are staggered by half a step on one lattice', () {
    final layout = layoutMosaic(size: size, faceCount: 9, tilt: kMosaicTilt);
    expect(layout.rows, greaterThanOrEqualTo(3));
    double firstX(int row) => layout.cells
        .where((c) => c.row == row)
        .map((c) => c.offset.dx + c.diameter / 2)
        .reduce(math.min);
    expect(firstX(1) - firstX(0), closeTo(layout.step / 2, 0.01));
    expect(firstX(2), closeTo(firstX(0), 0.01));
  });

  test('every row loops seamlessly over one pattern width', () {
    final layout = layoutMosaic(size: size, faceCount: 7, tilt: kMosaicTilt);
    final perRow = layout.cells.where((c) => c.row == 0).toList();
    for (var i = 0; i + 7 < perRow.length; i++) {
      expect(perRow[i + 7].faceIndex, perRow[i].faceIndex);
      expect(perRow[i + 7].diameter, perRow[i].diameter);
      expect(
        perRow[i + 7].offset.dx - perRow[i].offset.dx,
        closeTo(layout.patternWidth, 0.01),
      );
    }
  });

  test('the strip covers the box through a whole drift loop', () {
    final layout = layoutMosaic(size: size, faceCount: 5, tilt: kMosaicTilt);
    final rowEnd = layout.cells
        .where((c) => c.row == 0)
        .map((c) => c.offset.dx + c.diameter)
        .reduce(math.max);
    expect(
      rowEnd - layout.step / 2 - layout.patternWidth,
      greaterThan(size.width),
    );
  });

  test('the tilted strip stays inside the box height', () {
    for (final faces in [1, 3, 6, 14]) {
      final layout = layoutMosaic(
        size: size,
        faceCount: faces,
        tilt: kMosaicTilt,
      );
      final standing =
          layout.stripHeight * math.cos(kMosaicTilt) +
          size.width * math.sin(kMosaicTilt.abs());
      expect(standing, lessThanOrEqualTo(size.height), reason: '$faces');
    }
  });

  test('a face never sits straight above itself in the next row', () {
    final layout = layoutMosaic(size: size, faceCount: 10, tilt: kMosaicTilt);
    final row0 = layout.cells.where((c) => c.row == 0).toList();
    final row1 = layout.cells.where((c) => c.row == 1).toList();
    for (var i = 0; i < math.min(row0.length, row1.length); i++) {
      expect(row1[i].faceIndex, isNot(row0[i].faceIndex));
    }
  });

  test('the dock chip fits two rows of small circles', () {
    final layout = layoutMosaic(
      size: const Size(34, 34),
      faceCount: 6,
      targetCell: 14,
    );
    expect(layout.rows, 2);
    expect(layout.stripHeight, lessThanOrEqualTo(34));
  });
}
