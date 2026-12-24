import 'package:chessever/web/phone_image_cache.dart';
import 'package:web/web.dart' as web;

({String userAgent, bool touchFirst})? visitorBrowser() {
  try {
    final navigator = web.window.navigator;
    return (
      userAgent: navigator.userAgent,
      touchFirst: isTouchFirstBrowser(
        coarsePrimaryPointer:
            web.window.matchMedia('(pointer: coarse)').matches,
        userAgent: navigator.userAgent,
        maxTouchPoints: navigator.maxTouchPoints,
      ),
    );
  } catch (_) {
    return null;
  }
}
