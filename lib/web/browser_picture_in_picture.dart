// The browser's always-on-top window for the web build's picture in
// picture: a Document Picture-in-Picture window holding a second Flutter
// view of this page. Native builds use their own PiP window instead.
export 'package:chessever/web/browser_picture_in_picture_stub.dart'
    if (dart.library.js_interop) 'package:chessever/web/browser_picture_in_picture_web.dart';
