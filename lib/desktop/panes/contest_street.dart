import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:chessever/desktop/site_pages/widgets/gift_scene.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/holiday_strip.dart';

/// One of the five houses: a prize, and who holds it.
@immutable
class StreetHouse {
  const StreetHouse({
    required this.place,
    required this.prize,
    required this.name,
    this.detail,
    this.lit = true,
    this.mine = false,
  });

  /// "1st"
  final String place;

  /// "9 months"
  final String prize;
  final String name;
  final String? detail;
  final bool lit;
  final bool mine;
}

/// The contest's first screen: five houses in the snow for the five prizes.
/// A taken place has its windows lit. Whoever is not in the top five stands
/// under the lamp at the end of the street.
///
/// The art is ours, in the pixels and colours of the winter square
/// ([GiftScene]), and every art pixel covers whole device pixels.
class ContestStreet extends StatelessWidget {
  const ContestStreet({
    super.key,
    required this.width,
    required this.houses,
    required this.outside,
    required this.fireworks,
    required this.words,
    this.ground,
  });

  final double width;
  final List<StreetHouse> houses;

  /// What is written under the visitor, or null when they have a house.
  final String? outside;
  final bool fireworks;

  /// The headline and the link, above the roofs.
  final Widget words;

  /// What the snow ends on. The page's own background when null.
  final Color? ground;

  /// Under this the words stack above the street and the houses close up.
  static const wideFrom = 880.0;

  static const _snow = Color(0xFFA4B6C3);
  static const _ink = Color(0xFF14212A);
  static const _mine = Color(0xFF003E58);
  static const _quiet = Color(0xFF1F2D37);

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final page = this.ground ?? context.chessColors.background;
    final wide = width >= wideFrom;
    double snap(double value) => (value * ratio).round() / ratio;
    final pixels =
        wide
            ? (width / 436 * ratio).floor().clamp(1, (4 * ratio).ceil())
            : math.max(
              (width / 372 * ratio).floor(),
              math.max(1, (ratio * .95).ceil()),
            );
    final k = pixels / ratio;
    final ground = snap(wide ? math.max(55 * k, 132) : math.max(60 * k, 94));
    final step = wide ? 76 * k : 64 * k;
    // On a phone the houses stand closer than their pictures are wide.
    final tuck = wide ? 0.0 : 4 * k;
    final row = 5 * step - (wide ? 4 * k : 0) + (outside == null ? 0 : 52 * k);
    final left = snap((width - row) / 2);

    Widget art(
      String name, {
      Alignment alignment = Alignment.topLeft,
      ImageRepeat repeat = ImageRepeat.repeatX,
    }) => DecoratedBox(
      decoration: BoxDecoration(
        image: DecorationImage(
          image: AssetImage('assets/site_pages/contest-$name.png'),
          alignment: alignment,
          scale: 1 / k,
          fit: BoxFit.none,
          repeat: repeat,
          filterQuality: FilterQuality.none,
        ),
      ),
    );

    final street = SizedBox(
      height: 96 * k + ground,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: ground,
            height: 72 * k,
            child: art('hills'),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 15 * k,
            height: ground - 15 * k,
            child: const ColoredBox(color: _snow),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 15 * k,
            child: ColoredBox(color: page),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: math.min(60 * k, ground),
            child: art('snow', alignment: Alignment.bottomLeft),
          ),
          for (final (i, house) in houses.indexed) ...[
            Positioned(
              left: left + i * step - tuck,
              bottom: ground - 8 * k,
              child: _House(i, lit: house.lit, scale: k),
            ),
            if (house.lit)
              Positioned(
                left: left + i * step - tuck,
                bottom: ground - 14 * k,
                width: 72 * k,
                height: 14 * k,
                child: art('light', repeat: ImageRepeat.noRepeat),
              ),
            Positioned(
              left: left + i * step - tuck,
              top: 96 * k + (wide ? 11 * k : 11),
              width: 72 * k,
              child: _plate(house, wide),
            ),
          ],
          if (outside case final outside?) ...[
            Positioned(
              left: left + 5 * step - (wide ? 0 : 13 * k),
              bottom: ground - 4 * k,
              width: 56 * k,
              height: 66 * k,
              child: art('you', repeat: ImageRepeat.noRepeat),
            ),
            Positioned(
              left: left + 5 * step - (wide ? 16 : 14 * k),
              top: 96 * k + (wide ? 11 * k + 31 : 14),
              width: 56 * k + (wide ? 32 : 0),
              child: Semantics(
                label: 'You: $outside',
                excludeSemantics: true,
                child: Column(
                  children: [
                    const Text(
                      'You',
                      style: TextStyle(
                        color: _mine,
                        fontSize: 17,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (wide) _small(outside),
                  ],
                ),
              ),
            ),
          ],
          if (!wide)
            Positioned(
              left: 0,
              right: 0,
              bottom: math.max(21, 18 * k),
              child: _small('Free Premium for the top five', size: 14),
            ),
        ],
      ),
    );

    // Snow falls in front of the houses, fireworks open behind the words.
    final air = Positioned.fill(
      bottom: ground,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: LayoutBuilder(
            builder:
                (context, box) => SquareNight(
                  square: false,
                  scale: k,
                  // The show is centred on its art column 314.
                  left: snap(width * (wide ? .56 : .5) - 314 * k),
                  top: box.maxHeight - 138 * k,
                  fireworks: fireworks,
                  words: Rect.fromLTWH(0, 0, width, box.maxHeight - 88 * k),
                ),
          ),
        ),
      ),
    );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: ColoredBox(
        color: GiftScene.sky,
        child: Stack(
          children: [
            Positioned.fill(
              bottom: ground,
              child: CustomPaint(painter: _Stars(math.max(k, 2), 96 * k)),
            ),
            if (fireworks) air,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [words, street],
            ),
            if (!fireworks && seasonLookOn(DateTime.now())) air,
          ],
        ),
      ),
    );
  }

  static Widget _small(String text, {double size = 15}) => Text(
    text,
    textAlign: TextAlign.center,
    maxLines: 1,
    style: TextStyle(
      color: _quiet,
      fontSize: size,
      height: 1.25,
      fontWeight: FontWeight.w500,
    ),
  );

  Widget _plate(StreetHouse house, bool wide) {
    final ink = house.mine ? _mine : _ink;
    final [amount, unit] = house.prize.split(' ');
    return Semantics(
      label:
          '${house.place} place, ${house.prize} of Premium: ${house.name}'
          '${house.detail == null ? '' : ', ${house.detail}'}',
      excludeSemantics: true,
      child: Column(
        children:
            wide
                ? [
                  Container(
                    margin: const EdgeInsets.only(bottom: 5),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: GiftScene.sky,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      house.prize,
                      style: const TextStyle(
                        color: Color(0xFFFFD9A0),
                        fontSize: 15,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    house.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: ink,
                      fontSize: 17,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (house.detail case final detail?) _small(detail),
                ]
                : [
                  Text(
                    amount,
                    style: TextStyle(
                      color: ink,
                      fontSize: 21,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    unit,
                    style: TextStyle(
                      color: ink,
                      fontSize: 13,
                      height: 1.1,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
      ),
    );
  }
}

/// One house cut from the sheet: five across, lit above dark.
class _House extends StatelessWidget {
  const _House(this.index, {required this.lit, required this.scale});
  final int index;
  final bool lit;
  final double scale;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 72 * scale,
    height: 104 * scale,
    child: ClipRect(
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: 360 * scale,
        maxWidth: 360 * scale,
        minHeight: 208 * scale,
        maxHeight: 208 * scale,
        child: Transform.translate(
          offset: Offset(-72 * scale * index, lit ? 0 : -104 * scale),
          child: Image.asset(
            'assets/site_pages/contest-houses.png',
            excludeFromSemantics: true,
            filterQuality: FilterQuality.none,
            fit: BoxFit.fill,
            gaplessPlayback: true,
          ),
        ),
      ),
    ),
  );
}

/// Dim stars. None lies behind the words, where it would read as punctuation.
class _Stars extends CustomPainter {
  const _Stars(this.dot, this.street);
  final double dot;

  /// How much of the height belongs to the houses, under the words.
  final double street;

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(8);
    final star = Paint();
    for (var i = 0; i < size.width * size.height / 9000; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height;
      star.color = switch (random.nextInt(3)) {
        0 => const Color(0xFF30404A),
        1 => const Color(0xFF42545F),
        _ => const Color(0xFF283640),
      };
      if (y < 16 || y > size.height - street) {
        canvas.drawRect(Rect.fromLTWH(x, y, dot, dot), star);
      }
    }
  }

  @override
  bool shouldRepaint(_Stars old) => old.dot != dot || old.street != street;
}
