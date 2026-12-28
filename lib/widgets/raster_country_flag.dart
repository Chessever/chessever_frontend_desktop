import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:country_flags/country_flags.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:jovial_svg/jovial_svg.dart';

/// The existing flag artwork, cached at its displayed pixel size.
///
/// A scrolling grid can contain hundreds of flags. Replaying their vector paths
/// on each frame costs far more than drawing the small images. ImageCache shares
/// both pending loads and finished images, bounds retained memory, and owns image
/// disposal. Changing the display scale or slot size gets a new cache entry.
///
/// [borderRadius] rounds the corners inside the cached image, so a rounded flag
/// draws as one plain image instead of an image under an anti-aliased clip on
/// every frame (two per game card).
class RasterCountryFlag extends StatelessWidget {
  const RasterCountryFlag(
    this.countryCode, {
    super.key,
    this.width = 60,
    this.height = 40,
    this.borderRadius,
  });

  final String countryCode;
  final double width;
  final double height;
  final BorderRadius? borderRadius;

  static final Map<String, String?> _flagCodeCache = <String, String?>{};

  static String? _flagCode(String countryCode) => _flagCodeCache.putIfAbsent(
    countryCode,
    () => FlagCode.fromCountryCode(countryCode),
  );

  /// Whether there is a flag to draw for [countryCode]. Without one, as for
  /// XX (no country), the widget takes no space: the package would draw a white
  /// box larger than a flag.
  static bool exists(String countryCode) => _flagCode(countryCode) != null;

  @override
  Widget build(BuildContext context) {
    final flagCode = _flagCode(countryCode);
    if (flagCode == null) return const SizedBox.shrink();
    return SizedBox(
      width: width,
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.constrain(Size(width, height));
          if (size.isEmpty) return const SizedBox.shrink();
          return Image(
            image: _FlagImage(flagCode, size, borderRadius),
            width: size.width,
            height: size.height,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.low,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          );
        },
      ),
    );
  }
}

class _FlagImage extends ImageProvider<_FlagImageKey> {
  const _FlagImage(this.flagCode, this.size, this.borderRadius);

  /// Shared `.si` asset byte cache per [AssetBundle].
  ///
  /// `PlatformAssetBundle.load` does not cache binary bytes on Flutter Web, so
  /// rendering one country at multiple display sizes (rail 16x11, board header
  /// 24x17, video toolbar 33x22) previously made separate HTTP requests for the
  /// exact same `.si` file. Failed loads are evicted immediately so a transient
  /// glitch never leaves flags blank permanently.
  static final Expando<Map<String, Future<ByteData>>> _siBytesByBundle =
      Expando<Map<String, Future<ByteData>>>('raster-country-flag-si-bytes');

  final String flagCode;
  final Size size;
  final BorderRadius? borderRadius;

  @override
  Future<_FlagImageKey> obtainKey(ImageConfiguration configuration) {
    // Keep even very large event artwork bounded, without changing its aspect.
    final scale = math.min(
      configuration.devicePixelRatio ?? 1,
      1024 / math.max(size.width, size.height),
    );
    final width = math.max(1, (size.width * scale).ceil());
    final height = math.max(1, (size.height * scale).ceil());
    return SynchronousFuture(
      _FlagImageKey(
        flagCode,
        configuration.bundle ?? rootBundle,
        width,
        height,
        // In image pixels: the image is drawn back over exactly [size]
        // (BoxFit.fill), so these land on the logical radii of the slot.
        _scaledRadius(borderRadius, width / size.width, height / size.height),
      ),
    );
  }

  static BorderRadius? _scaledRadius(BorderRadius? radius, double x, double y) {
    if (radius == null || radius == BorderRadius.zero) return null;
    Radius scaled(Radius r) => Radius.elliptical(r.x * x, r.y * y);
    return BorderRadius.only(
      topLeft: scaled(radius.topLeft),
      topRight: scaled(radius.topRight),
      bottomLeft: scaled(radius.bottomLeft),
      bottomRight: scaled(radius.bottomRight),
    );
  }

  @override
  ImageStreamCompleter loadImage(
    _FlagImageKey key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(_rasterize(key));
  }

  static Future<String> _resolveWebAssetKey(
    AssetBundle bundle,
    String logicalKey,
  ) async {
    if (!kIsWeb) return logicalKey;
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(bundle);
      final variants = manifest.getAssetVariants(logicalKey);
      if (variants != null && variants.isNotEmpty) {
        return variants.first.key;
      }
    } catch (_) {
      // Fall back to the logical key when a custom/test bundle lacks a manifest.
    }
    return logicalKey;
  }

  static Future<ByteData> _loadSiBytes(AssetBundle bundle, String flagCode) {
    final cache = _siBytesByBundle[bundle] ??= <String, Future<ByteData>>{};
    final existing = cache[flagCode];
    if (existing != null) return existing;

    final logicalKey = 'packages/country_flags/res/si/$flagCode.si';
    Future<ByteData> fetchOnce() async {
      final resolvedKey = await _resolveWebAssetKey(bundle, logicalKey);
      try {
        return await bundle.load(resolvedKey);
      } catch (_) {
        if (resolvedKey == logicalKey) rethrow;
        return bundle.load(logicalKey);
      }
    }

    late final Future<ByteData> future;
    future = () async {
      try {
        return await fetchOnce();
      } catch (_) {
        if (!kIsWeb) rethrow;
        // One short retry absorbs transient browser/edge hiccups without
        // leaving a flag blank for the rest of the session.
        await Future<void>.delayed(const Duration(milliseconds: 350));
        return fetchOnce();
      }
    }().catchError((Object error, StackTrace stackTrace) {
      if (identical(cache[flagCode], future)) {
        cache.remove(flagCode);
      }
      Error.throwWithStackTrace(error, stackTrace);
    });
    cache[flagCode] = future;
    return future;
  }

  Future<ImageInfo> _rasterize(_FlagImageKey key) async {
    final data = await _loadSiBytes(key.bundle, key.flagCode);
    final scalable = ScalableImage.fromSIBytes(Uint8List.sublistView(data));
    await scalable.prepareImages();
    ui.Picture? picture;
    try {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final viewport = scalable.viewport;
      final scale = math.max(
        key.width / viewport.width,
        key.height / viewport.height,
      );
      final bounds = Rect.fromLTWH(
        0,
        0,
        key.width.toDouble(),
        key.height.toDouble(),
      );
      canvas.clipRect(bounds);
      if (key.borderRadius case final radius?) {
        canvas.clipRRect(radius.toRRect(bounds));
      }
      canvas.translate(
        (key.width - viewport.width * scale) / 2,
        (key.height - viewport.height * scale) / 2,
      );
      canvas.scale(scale);
      scalable.paint(canvas);
      picture = recorder.endRecording();
      return ImageInfo(image: await picture.toImage(key.width, key.height));
    } finally {
      picture?.dispose();
      scalable.unprepareImages();
    }
  }
}

@immutable
class _FlagImageKey {
  const _FlagImageKey(
    this.flagCode,
    this.bundle,
    this.width,
    this.height,
    this.borderRadius,
  );

  final String flagCode;
  final AssetBundle bundle;
  final int width;
  final int height;

  /// Corner radii in image pixels; null for square corners.
  final BorderRadius? borderRadius;

  @override
  bool operator ==(Object other) =>
      other is _FlagImageKey &&
      flagCode == other.flagCode &&
      bundle == other.bundle &&
      width == other.width &&
      height == other.height &&
      borderRadius == other.borderRadius;

  @override
  int get hashCode =>
      Object.hash(flagCode, bundle, width, height, borderRadius);
}
