/// The browser's localStorage for the visitor value nudge. Native builds
/// never persist it (the nudge is browser only).
library;

export 'visitor_nudge_storage_stub.dart'
    if (dart.library.js_interop) 'visitor_nudge_storage_web.dart';
