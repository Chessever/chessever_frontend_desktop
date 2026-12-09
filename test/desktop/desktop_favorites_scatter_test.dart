import 'package:chessever/desktop/widgets/desktop_favorites_scatter.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const size = Size(242, 212);
  final label = Rect.fromLTWH(0, size.height - 50, 148, 50);

  List<ScatterSlot> layout(int seed) => layoutScatter(
    size: size,
    count: 14,
    seed: seed,
    keepClear: label,
    minDiameter: size.shortestSide * 0.15,
    maxDiameter: size.shortestSide * 0.3,
  );

  test('the scatter is the same for the same faces', () {
    final a = layout(7);
    final b = layout(7);
    expect(a.map((s) => s.center), b.map((s) => s.center));
    expect(a.map((s) => s.diameter), b.map((s) => s.diameter));
  });

  test('circles never touch, even at the far ends of their drift', () {
    for (var seed = 0; seed < 40; seed++) {
      final slots = layout(seed);
      expect(slots.length, greaterThanOrEqualTo(8), reason: 'seed $seed');
      for (var i = 0; i < slots.length; i++) {
        for (var j = i + 1; j < slots.length; j++) {
          final a = slots[i];
          final b = slots[j];
          final reach =
              a.amplitude.distance + b.amplitude.distance; // worst case
          final apart =
              (a.center - b.center).distance - a.diameter / 2 - b.diameter / 2;
          expect(apart, greaterThan(reach), reason: 'seed $seed: $i and $j');
        }
      }
    }
  });

  test('no circle enters the label corner', () {
    for (var seed = 0; seed < 40; seed++) {
      for (final slot in layout(seed)) {
        final nearest = Offset(
          slot.center.dx.clamp(label.left, label.right),
          slot.center.dy.clamp(label.top, label.bottom),
        );
        final drift = slot.amplitude.distance;
        expect(
          (slot.center - nearest).distance,
          greaterThan(slot.diameter / 2 + drift),
          reason: 'seed $seed',
        );
      }
    }
  });

  test('sizes vary from large to small', () {
    final diameters = layout(3).map((s) => s.diameter).toList();
    expect(diameters.first, greaterThan(diameters.last * 1.5));
  });
}
