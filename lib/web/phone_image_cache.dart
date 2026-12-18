/// Decoded-image budget for phones and tablets in the browser.
///
/// Flutter's [ImageCache] keeps up to 100 MB of decoded pixels by default.
/// On a desktop browser that is fine; in iOS Safari it is a large share of
/// what WebKit lets a tab hold before it throws the page away and reloads it
/// ("A problem repeatedly occurred"), and Android Chrome on a low-memory
/// phone behaves the same way. Safari also has no `ImageDecoder`, so every
/// network image is decoded with `createImageBitmap` at full size first.
library;

/// The cap used on touch-first browsers.
const int kPhoneImageCacheBytes = 48 * 1024 * 1024;

/// Whether this browser is a phone or tablet: its primary pointer is coarse
/// (a finger), or it is iOS/iPadOS (iPadOS Safari reports a Mac user agent
/// with touch points).
bool isTouchFirstBrowser({
  required bool coarsePrimaryPointer,
  required String userAgent,
  required int maxTouchPoints,
}) {
  if (coarsePrimaryPointer) return true;
  final ua = userAgent.toLowerCase();
  if (ua.contains('iphone') || ua.contains('ipad') || ua.contains('ipod')) {
    return true;
  }
  // iPadOS 13+ asks for the desktop site and says "Macintosh".
  return ua.contains('macintosh') && maxTouchPoints > 1;
}

/// The image cache byte limit to use, or null to keep [current].
int? phoneImageCacheLimit({required bool touchFirst, required int current}) {
  if (!touchFirst || current <= kPhoneImageCacheBytes) return null;
  return kPhoneImageCacheBytes;
}
