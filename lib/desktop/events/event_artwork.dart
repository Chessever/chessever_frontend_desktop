import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart'
    show ImageRenderMethodForWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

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

class EventHeroArtwork extends HookWidget {
  const EventHeroArtwork({
    super.key,
    required this.image,
    required this.width,
    this.tourImage,
  });

  final String? image;
  final String? tourImage;
  final double width;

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
    Widget artwork() {
      if (url == null) return logo;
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
              : Image(
                image: interim,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => logo,
              );
      return Image(
        image: source,
        fit: BoxFit.cover,
        frameBuilder: (_, child, frame, _) => frame == null ? fallback : child,
        errorBuilder: (_, _, _) => fallback,
      );
    }

    return SizedBox(
      width: width,
      height: width * 9 / 16,
      child: ExcludeSemantics(child: artwork()),
    );
  }
}
