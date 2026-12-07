// dartchess (and chessground on top of it) needs 64-bit integers, which
// dart2js cannot represent. `flutter build web --wasm` still compiles a
// JavaScript fallback, so that build gets a notice instead of the app; the
// Wasm build and native builds get the real thing. `dart.library.html` only
// exists under dart2js.
import 'app.dart' if (dart.library.html) 'js_fallback.dart';

Future<void> main() => runTesseraExample();
