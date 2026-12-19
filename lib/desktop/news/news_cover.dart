import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart'
    show ImageRenderMethodForWeb;
import 'package:flutter/widgets.dart';

import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/png_asset.dart';

/// The Supabase Storage render address for a public object at [pixelWidth]
/// (height follows the aspect ratio), or null when [url] is not a public
/// Storage object. Ported from the phone's `newsResizedImageUri`.
///
/// News covers are often multi-megabyte PNGs; asking the render endpoint for
/// a copy the size it is drawn keeps a list of thumbnails cheap to download
/// and to decode. The width rounds up to a 100px step (capped at 2500) so
/// near-identical layouts share one cached download.
Uri? newsResizedImageUri(
  String url, {
  required int pixelWidth,
  int quality = 70,
}) {
  const objectPrefix = '/storage/v1/object/public/';
  const renderPrefix = '/storage/v1/render/image/public/';
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.hasAuthority) return null;
  if (uri.scheme != 'https' && uri.scheme != 'http') return null;
  if (!uri.path.startsWith(objectPrefix) ||
      uri.path.length == objectPrefix.length) {
    return null;
  }
  if (pixelWidth <= 0) return null;
  final width = ((pixelWidth / 100).ceil() * 100).clamp(100, 2500);
  return uri.replace(
    path: renderPrefix + uri.path.substring(objectPrefix.length),
    queryParameters: {
      ...uri.queryParameters,
      'width': '$width',
      'quality': '$quality',
    },
  );
}

/// An article cover drawn at a known logical size: requested (when the host
/// can resize) and decoded at exactly the pixels it covers, so scrolling a
/// long list never decodes a full-size photograph. The box keeps its size
/// while loading and when the picture fails, so nothing in a row shifts.
///
/// A missing or broken cover shows the ChessEver mark on the dark ground,
/// the phone's fallback.
class NewsCoverImage extends StatelessWidget {
  const NewsCoverImage({
    super.key,
    required this.url,
    required this.width,
    required this.height,
    this.alignment = Alignment.topCenter,
    this.fit = BoxFit.cover,
    this.sourceAspectRatio = 16 / 9,
  });

  final String? url;
  final double width;
  final double height;
  final Alignment alignment;
  final BoxFit fit;

  /// The shape the publisher's covers usually have (RookReview's are wide).
  /// A cover crop scales the picture until both axes fill the box, so the
  /// decode width must cover the box height at this shape too.
  final double sourceAspectRatio;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final boxWidth = (width * dpr).ceil();
    final boxHeight = (height * dpr).ceil();
    final pixelWidth = math
        .max(boxWidth, (boxHeight * sourceAspectRatio).ceil())
        .clamp(1, 2500);
    final source = url;
    final fallback = _NewsCoverFallback(width: width, height: height);
    if (source == null) return fallback;

    Widget picture(String address, {Widget Function()? onError}) => Image(
      image: ResizeImage(
        CachedNetworkImageProvider(
          address,
          imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
        ),
        // Width only: the height follows the picture's own shape.
        width: pixelWidth,
        allowUpscaling: false,
      ),
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
      gaplessPlayback: true,
      frameBuilder:
          (_, child, frame, synchronous) =>
              frame != null || synchronous
                  ? child
                  : SizedBox(
                    width: width,
                    height: height,
                    child: ColoredBox(color: context.chessColors.hover),
                  ),
      errorBuilder: (_, _, _) => onError?.call() ?? fallback,
    );

    final resized = newsResizedImageUri(source, pixelWidth: pixelWidth);
    if (resized == null) return picture(source);
    return picture(resized.toString(), onError: () => picture(source));
  }
}

class _NewsCoverFallback extends StatelessWidget {
  const _NewsCoverFallback({required this.width, required this.height});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final side = (height * 0.62).clamp(18.0, 160.0);
    final pixels = (side * MediaQuery.devicePixelRatioOf(context)).ceil();
    return SizedBox(
      width: width,
      height: height,
      child: ColoredBox(
        color: kBlackColor,
        child: Center(
          child: Image.asset(
            PngAsset.newAppLogo,
            width: side,
            height: side,
            // The logo is square, so both sides decode to the same size.
            cacheWidth: pixels,
            cacheHeight: pixels,
            fit: BoxFit.contain,
            excludeFromSemantics: true,
          ),
        ),
      ),
    );
  }
}
