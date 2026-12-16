/// `package:window_manager/legacy.dart` for the shared shell.
///
/// window_manager 0.7 runs on nativeapi and imports `dart:ffi`, which cannot
/// be compiled to Wasm, so the browser build (lib/web/web_main.dart) gets a
/// stand-in with the same API that does nothing: a browser tab has no native
/// window to size, move or close. Desktop builds get the real package.
///
/// Import this, never `package:window_manager/...`, from code the browser
/// build reaches.
library;

export 'package:window_manager/legacy.dart'
    if (dart.library.js_interop) 'window_manager_web.dart';
