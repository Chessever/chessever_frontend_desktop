/// Remembers which visitor gate started a redirect sign-in, so the page that
/// comes back can offer the same action again. Browser only.
library;

export 'visitor_gate_memory_stub.dart'
    if (dart.library.js_interop) 'visitor_gate_memory_web.dart';
