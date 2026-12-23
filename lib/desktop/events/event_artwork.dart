import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart'
    show ImageRenderMethodForWeb;
import 'package:country_flags/country_flags.dart' show FlagCode;
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/location_service_provider.dart';
import 'package:chessever/widgets/event_card/event_image_provider.dart'
    show extractCountryFromLocation;
import 'package:chessever/widgets/raster_country_flag.dart';

const _bucket = 128;
const _maxWidth = 900;

/// Home, Events and the open event share the same width-only decode keys.
int desktopEventBannerDecodeWidth(double physicalWidth) {
  final bucketed = (physicalWidth / _bucket).ceil() * _bucket;
  return bucketed.clamp(96, _maxWidth).toInt();
}

String? eventArtworkUrl(String? raw) {
  final value = raw?.trim();
  if (value == null || value.isEmpty) return null;
  final image = Uri.tryParse(value);
  if (image == null) return null;
  final url = Uri.https('chessever.com').resolveUri(image);
  if (url.scheme != 'https' || url.host.isEmpty || url.userInfo.isNotEmpty) {
    return null;
  }
  return url.toString();
}

// Online broadcasts can carry a PGN Site URL in the venue field.
String eventLocationLabel(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty || value == '?') return '';
  final locations = LocationService();
  if (!locations.isOnlinePlatform(value)) return value;
  final label = locations.prettifyPlatformName(value);
  return label.contains('.') && label != 'Chess.com' ? 'Online' : label;
}

/// Stands in for an event without a picture, or with one that fails to load:
/// the host country's flag, else the app's own Events drawing. The Events list
/// and the open event share it.
class EventFallbackArtwork extends StatelessWidget {
  const EventFallbackArtwork({
    super.key,
    required this.location,
    required this.width,
    required this.height,
  });

  final String? location;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final country = extractCountryFromLocation(eventLocationLabel(location));
    if (country != null && FlagCode.fromCountryCode(country) != null) {
      return RasterCountryFlag(country, width: width, height: height);
    }
    return Image.asset(
      'assets/pngs/hub_events_simple.webp',
      width: width,
      height: height,
      fit: BoxFit.cover,
      // The clock stands high on the right of the drawing.
      alignment: const Alignment(1, -.7),
      // Drawn for dark pages; Home turns its own tiles light the same way.
      color: context.chessColors.isLight ? const Color(0xFFE0FAFF) : null,
      colorBlendMode: BlendMode.difference,
    );
  }
}

ResizeImage eventBannerImage(String url, int width) => ResizeImage(
  CachedNetworkImageProvider(
    url,
    imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
  ),
  width: width,
);

/// A Home card may be wider than the hero. Reuse its exact in-memory stream,
/// even while the first decode is pending. Looking up a key never loads it.
ResizeImage? _warmBanner(String url) {
  ResizeImage? pending;
  for (
    var width = _maxWidth;
    width > 0;
    width = (width - 1) ~/ _bucket * _bucket
  ) {
    final candidate = eventBannerImage(url, width);
    ImageCacheStatus? status;
    // Both ResizeImage and CachedNetworkImageProvider return synchronous keys.
    // An asynchronous key is a cache miss for this frame.
    unawaited(
      candidate.obtainKey(ImageConfiguration.empty).then((key) {
        status = imageCache.statusForKey(key);
      }),
    );
    if (status?.tracked != true) continue;
    if (!status!.pending) return candidate;
    pending ??= candidate;
  }
  return pending;
}

/// An event's picture in the wide box of a card: a wide picture fills it, and a
/// square logo or tall poster is shown whole ([_WholeNarrowPicture]).
class EventPicture extends StatelessWidget {
  const EventPicture({super.key, required this.image, this.fit = BoxFit.cover});

  final ImageProvider image;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) => _WholeNarrowPicture(
    image: image,
    maxAspect: _WholeNarrowPicture.poster,
    child: Image(
      image: image,
      fit: fit,
      width: double.infinity,
      height: double.infinity,
    ),
  );
}

class EventHeroArtwork extends HookWidget {
  const EventHeroArtwork({
    super.key,
    required this.image,
    required this.width,
    required this.location,
    this.tourImage,
    this.aspect = 16 / 9,
  });

  final String? location;
  final String? image;
  final String? tourImage;
  final double width;

  /// Width over height of the box the picture fills. Broadcast pictures are
  /// made twice as wide as high.
  final double aspect;

  @override
  Widget build(BuildContext context) {
    final tour = eventArtworkUrl(tourImage);
    final url = eventArtworkUrl(image) ?? tour;
    final cached = useMemoized(() => url == null ? null : _warmBanner(url), [
      url,
    ]);
    final preview = useMemoized(
      () => tour == null || tour == url ? null : _warmBanner(tour),
      [tour, url],
    );
    final pixels = width * MediaQuery.devicePixelRatioOf(context);
    final target = desktopEventBannerDecodeWidth(pixels);
    final logo = Center(
      child: Image.asset(
        'assets/pngs/chessever-logo-mark.png',
        width: width * .28,
        cacheWidth: 128,
        cacheHeight: 128,
      ),
    );
    final missing = EventFallbackArtwork(
      location: location,
      width: width,
      height: width / aspect,
    );
    // The same picture stands on Home, in the Events list and here.
    final wholeBelow =
        aspect < 2
            ? _WholeNarrowPicture.photograph
            : _WholeNarrowPicture.poster;
    Widget artwork() {
      if (url == null) return missing;
      final source =
          cached != null && cached.width! >= target
              ? cached
              : eventBannerImage(url, target);
      // Only a smaller decode of the same picture or the matching tour can
      // bridge a catalog update. A previous event's picture must never linger.
      final interim = cached != source ? cached ?? preview : preview;
      final fallback =
          interim == null
              ? logo
              : eventBanner(interim, wholeBelow: wholeBelow, failed: logo);
      return eventBanner(
        source,
        wholeBelow: wholeBelow,
        loading: fallback,
        failed:
            tour == null || tour == url
                ? missing
                : eventBanner(
                  eventBannerImage(tour, target),
                  wholeBelow: wholeBelow,
                  failed: missing,
                ),
      );
    }

    return SizedBox(
      width: width,
      height: width / aspect,
      child: ExcludeSemantics(child: artwork()),
    );
  }
}

/// [image] filling its box, or whole when it is narrower than [wholeBelow]
/// (width over height) and a crop would cut its name. With [fadeIn], a picture
/// that was not in memory yet eases in instead of popping onto the page.
Widget eventBanner(
  ImageProvider image, {
  Widget? loading,
  required Widget failed,
  double wholeBelow = _WholeNarrowPicture.photograph,
  bool fadeIn = false,
}) => Image(
  image: image,
  fit: BoxFit.cover,
  frameBuilder: (context, child, frame, inMemory) {
    if (frame == null) return loading ?? child;
    final picture = _WholeNarrowPicture(
      image: image,
      maxAspect: wholeBelow,
      child: child,
    );
    if (!fadeIn || inMemory || MediaQuery.disableAnimationsOf(context)) {
      return picture;
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
      child: picture,
    );
  },
  errorBuilder: (_, _, _) => failed,
);

/// An event's box is wide. Filling it with a square logo or a tall poster cuts
/// off its name, so a picture clearly less wide than the box is shown whole,
/// with each side continued in the color of the picture's own top corner.
/// Any other picture stays [child], the plain cropped image.
///
/// Built once [image] has decoded, so its size is known in the first frame.
class _WholeNarrowPicture extends StatefulWidget {
  const _WholeNarrowPicture({
    required this.image,
    required this.maxAspect,
    required this.child,
  });

  /// Below a 4:3 photograph, which looks better filling the box.
  static const photograph = 1.3;

  /// In a box twice as wide as high, where only a 3:2 flag or photograph and
  /// anything wider still fills it.
  static const poster = 1.45;

  final ImageProvider image;
  final double maxAspect;
  final Widget child;

  @override
  State<_WholeNarrowPicture> createState() => _WholeNarrowPictureState();
}

class _WholeNarrowPictureState extends State<_WholeNarrowPicture> {
  late final _listener = ImageStreamListener(_decoded, onError: (_, _) {});
  ImageStream? _stream;
  ImageInfo? _info;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listen();
  }

  @override
  void didUpdateWidget(_WholeNarrowPicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) _listen();
  }

  void _listen() {
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  void _decoded(ImageInfo info, bool synchronous) {
    _info?.dispose();
    _info = info;
    if (!synchronous) setState(() {});
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _info?.image;
    if (image == null || image.width >= image.height * widget.maxAspect) {
      return widget.child;
    }
    return CustomPaint(
      size: Size.infinite,
      painter: _WholePicturePainter(image),
    );
  }
}

class _WholePicturePainter extends CustomPainter {
  const _WholePicturePainter(this.image);

  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    final width = image.width.toDouble();
    final height = image.height.toDouble();
    final shown = size.height * width / height;
    final left = (size.width - shown) / 2;
    final paint = Paint()..filterQuality = FilterQuality.none;
    // One pixel in from the corner, past a soft or antialiased edge. Each side
    // runs a little under the picture so no seam shows between them.
    canvas.drawImageRect(
      image,
      const Rect.fromLTWH(1, 1, 1, 1),
      Rect.fromLTRB(0, 0, left + 1, size.height),
      paint,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(width - 2, 1, 1, 1),
      Rect.fromLTRB(left + shown - 1, 0, size.width, size.height),
      paint,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, width, height),
      Rect.fromLTWH(left, 0, shown, size.height),
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_WholePicturePainter oldDelegate) =>
      oldDelegate.image != image;
}
