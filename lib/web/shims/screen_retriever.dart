/// `package:screen_retriever/legacy.dart` for the shared shell.
///
/// screen_retriever 0.4 runs on nativeapi, which the browser build cannot
/// compile, so lib/web/web_main.dart gets a stand-in with the same API that
/// reports the browser viewport as its one display. Desktop builds get the
/// real package.
///
/// Import this, never `package:screen_retriever/...`, from code the browser
/// build reaches.
library;

export 'package:screen_retriever/legacy.dart'
    if (dart.library.js_interop) 'screen_retriever_web.dart';
