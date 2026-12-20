import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

/// JavaScript fallback for browsers without WebAssembly GC. It must not import
/// the app: dartchess does not compile to JavaScript.
Future<void> runChessEverWeb() async {
  // Reuse the preference resolved by the page before Flutter starts.
  final light =
      web.document.documentElement?.getAttribute('data-theme') == 'light';
  runApp(_UnsupportedBrowserApp(light: light));
}

class _UnsupportedBrowserApp extends StatelessWidget {
  const _UnsupportedBrowserApp({required this.light});
  final bool light;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'ChessEver',
      home: Scaffold(
        backgroundColor:
            light ? const Color(0xFFF5F5F7) : const Color(0xFF141416),
        body: Center(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'This browser cannot run ChessEver.',
                      style: TextStyle(
                        color:
                            light
                                ? const Color(0xFF18181B)
                                : const Color(0xFFF2F2F2),
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Update your browser, or open chessever.com in a '
                      'current version of Chrome, Edge, Firefox or Safari.',
                      style: TextStyle(
                        color:
                            light
                                ? const Color(0xFF52525B)
                                : const Color(0xFFA6A6A6),
                        fontSize: 15,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
