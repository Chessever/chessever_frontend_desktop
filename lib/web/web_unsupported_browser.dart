// Flutter's --wasm build also compiles a JavaScript entry point. Keep it
// dependency-free. web/flutter_bootstrap.js selects only dart2wasm and
// renders the unsupported-browser notice in HTML before Dart starts.
Future<void> runChessEverWeb() => Future<void>.value();
