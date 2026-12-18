import 'package:chessever/web/phone_image_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const iphone =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 '
      'Safari/604.1';
  const mac =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15';

  test('phones and iPads are touch-first; a Mac with a mouse is not', () {
    expect(
      isTouchFirstBrowser(
        coarsePrimaryPointer: false,
        userAgent: iphone,
        maxTouchPoints: 5,
      ),
      isTrue,
    );
    // iPadOS asks for the desktop site and reports a Mac user agent.
    expect(
      isTouchFirstBrowser(
        coarsePrimaryPointer: false,
        userAgent: mac,
        maxTouchPoints: 5,
      ),
      isTrue,
    );
    expect(
      isTouchFirstBrowser(
        coarsePrimaryPointer: true,
        userAgent: 'Mozilla/5.0 (Linux; Android 14)',
        maxTouchPoints: 5,
      ),
      isTrue,
    );
    expect(
      isTouchFirstBrowser(
        coarsePrimaryPointer: false,
        userAgent: mac,
        maxTouchPoints: 0,
      ),
      isFalse,
    );
  });

  test('the cap only ever lowers the budget, and only on touch', () {
    const flutterDefault = 100 << 20;
    expect(
      phoneImageCacheLimit(touchFirst: true, current: flutterDefault),
      kPhoneImageCacheBytes,
    );
    expect(
      phoneImageCacheLimit(touchFirst: false, current: flutterDefault),
      isNull,
    );
    expect(phoneImageCacheLimit(touchFirst: true, current: 8 << 20), isNull);
  });
}
