/// A FIDE player photo at the size it is shown.
///
/// `fetch-fide-photo-webp` answers with a Supabase image-render URL fixed at
/// 300x300 (about 170 KB each). Most places draw it as a 30-60 px circle, so
/// a card asks the same render endpoint for its own size instead: about a
/// tenth of the bytes, and no change to the edge function.
///
/// [pixels] is the drawn size in device pixels. It is rounded up to a few
/// steps so one photo has only a handful of variants to cache, and never
/// exceeds the 300 px source. Any other URL (a non-render URL, or none) is
/// returned unchanged.
String? fidePhotoRendition(String? url, int pixels) {
  if (url == null || url.isEmpty) return url;
  final uri = Uri.tryParse(url);
  if (uri == null ||
      !uri.path.contains('/storage/v1/render/image/public/player-photos/')) {
    return url;
  }
  final size = fidePhotoRenditionStep(pixels);
  if (size >= _kSourceSize) return url;
  final query =
      Map<String, String>.of(uri.queryParameters)
        ..['width'] = '$size'
        ..['height'] = '$size';
  return uri.replace(queryParameters: query).toString();
}

/// The rendition steps, in device pixels.
const List<int> _kSteps = [64, 96, 128, 192];
const int _kSourceSize = 300;

/// The smallest step at least [pixels] wide (the source size beyond them).
int fidePhotoRenditionStep(int pixels) {
  for (final step in _kSteps) {
    if (pixels <= step) return step;
  }
  return _kSourceSize;
}
