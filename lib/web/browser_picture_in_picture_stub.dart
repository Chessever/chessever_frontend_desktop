import 'package:chessever/web/browser_picture_in_picture_window.dart';

export 'package:chessever/web/browser_picture_in_picture_window.dart';

/// Native builds float their own PiP window; there is no browser one.
bool get browserPictureInPictureSupported => false;

Future<BrowserPictureInPictureWindow> openBrowserPictureInPictureWindow({
  required double width,
  required double height,
  required String title,
  void Function()? onClosed,
}) {
  throw UnsupportedError('Browser picture in picture needs a browser');
}
