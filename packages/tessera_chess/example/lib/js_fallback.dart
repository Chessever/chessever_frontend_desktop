import 'package:flutter/widgets.dart';

/// Shown by the JavaScript build, which browsers only pick when they cannot
/// run the WebAssembly one.
Future<void> runTesseraExample() async {
  runApp(
    const Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: Color(0xFF0C0C0E),
        child: Center(
          child: Text(
            'This demo needs a browser with WebAssembly GC: Chrome 119+, '
            'Firefox 120+ or Safari 18.2+.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xEBFFFFFF), fontSize: 15),
          ),
        ),
      ),
    ),
  );
}
