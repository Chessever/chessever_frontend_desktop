// The live stream's switch in the website's address, and its report in the
// browser console. Native builds have neither.
export 'package:chessever/web/live_ws_page_stub.dart'
    if (dart.library.js_interop) 'package:chessever/web/live_ws_page_web.dart';
