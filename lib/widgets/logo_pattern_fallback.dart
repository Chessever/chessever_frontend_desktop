import 'dart:ui' as ui;

import 'package:chessever/utils/png_asset.dart';
import 'package:flutter/material.dart';

/// A fallback widget that displays the app logo in a beautiful repeating pattern.
/// Use this instead of placeholder icons when no image is available.
class LogoPatternFallback extends StatelessWidget {
  const LogoPatternFallback({
    super.key,
    this.logoSize = 32.0,
    this.opacity = 1.0,
    this.borderRadius,
    this.batchTiles = false,
  });

  /// Size of each logo in the pattern
  final double logoSize;

  /// Opacity of the logos (0.0 to 1.0)
  final double opacity;

  /// Optional border radius for clipping
  final BorderRadius? borderRadius;

  /// Opt in for dense event artwork that scrolls with the feed.
  final bool batchTiles;

  @override
  Widget build(BuildContext context) {
    final divisor = logoSize / 32.0;
    final scale = divisor > 0 && divisor.isFinite ? 4.0 / divisor : 4.0;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheExtent = (logoSize * dpr).round().clamp(16, 160).toInt();

    final pattern = Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1A1A1A), Color(0xFF252525)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: borderRadius,
      ),
      child: Opacity(
        opacity: opacity,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth;
            final h = constraints.maxHeight;
            if (!w.isFinite || !h.isFinite || w <= 0 || h <= 0) {
              return const SizedBox.expand();
            }
            final asset = ResizeImage.resizeIfNeeded(
              cacheExtent,
              cacheExtent,
              const AssetImage(PngAsset.premium2Icon),
            );
            // Keep DecorationImage's scaleDown, rounded clipping and
            // fractional-DPR filtering where sampling can differ.
            final batch =
                batchTiles &&
                logoSize == 32 &&
                borderRadius == null &&
                (dpr == 1 || dpr == 2) &&
                w >= cacheExtent / scale &&
                h >= cacheExtent / scale;
            return DecoratedBox(
              decoration:
                  batch
                      ? _LogoTiles(asset, scale)
                      : BoxDecoration(
                        borderRadius: borderRadius,
                        image: DecorationImage(
                          image: asset,
                          repeat: ImageRepeat.repeat,
                          scale: scale,
                        ),
                      ),
              child: const SizedBox.expand(),
            );
          },
        ),
      ),
    );

    if (borderRadius != null) {
      return ClipRRect(borderRadius: borderRadius!, child: pattern);
    }

    return pattern;
  }
}

// A tiled DecorationImage records one drawImageRect per tile. Resolve the
// same asset via Flutter's image cache and repeat horizontally per row.
// Put each row's original Y in the shader transform. Repeating both axes
// or translating the canvas changes sampling at fractional scroll offsets.
class _LogoTiles extends Decoration {
  const _LogoTiles(this.provider, this.scale);

  final ImageProvider provider;
  final double scale;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _LogoPainter(this, onChanged);
}

class _LogoPainter extends BoxPainter {
  _LogoPainter(this.tiles, super.onChanged);

  final _LogoTiles tiles;
  ImageStream? _stream;
  ImageInfo? _info;
  late final _listener = ImageStreamListener((info, synchronous) {
    _info?.dispose();
    _info = info;
    if (!synchronous) onChanged?.call();
  });

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final stream = tiles.provider.resolve(configuration);
    if (_stream?.key != stream.key) {
      _stream?.removeListener(_listener);
      _stream = stream..addListener(_listener);
    }
    final info = _info;
    if (info == null) return;
    final image = info.image;
    final rect = offset & configuration.size!;
    final scale = 1 / (info.scale * tiles.scale);
    final width = image.width * scale;
    final height = image.height * scale;
    final start = rect.topLeft.translate(
      (rect.width - width) / 2,
      (rect.height - height) / 2,
    );
    canvas.save();
    canvas.clipRect(rect);
    final top = start.dy + ((rect.top - start.dy) / height).floor() * height;
    // Shift by whole tiles so the sampler uses positive X throughout.
    final origin = start.dx - (rect.width / width).ceil() * width;
    final paint =
        Paint()
          ..filterQuality = FilterQuality.medium
          ..isAntiAlias = false;
    for (var y = top; y < rect.bottom; y += height) {
      final matrix = Matrix4.translationValues(origin, y, 0)
        ..scaleByDouble(scale, scale, 1, 1);
      final shader = ui.ImageShader(
        image,
        TileMode.repeated,
        TileMode.clamp,
        matrix.storage,
        filterQuality: FilterQuality.medium,
      );
      paint.shader = shader;
      canvas.drawRect(
        Rect.fromLTWH(rect.left - width, y, rect.width + 2 * width, height),
        paint,
      );
      shader.dispose();
    }
    canvas.restore();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }
}
