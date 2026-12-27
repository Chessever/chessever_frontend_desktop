import 'package:web/web.dart' as web;

// Keep the browser surfaces in sync with ChessColors and the first paint
// in web/index.html. Flutter owns the preference once it starts.
String _background(bool light) => light ? '#f5f5f7' : '#141416';

void applyWebAppearance(web.Document document, bool light) {
  final scheme = light ? 'light' : 'dark';
  document.documentElement?.setAttribute('data-theme', scheme);
  void meta(String name, String value) => document
      .querySelector('meta[name="$name"]')
      ?.setAttribute('content', value);
  meta('theme-color', _background(light));
  meta('color-scheme', scheme);
  meta('apple-mobile-web-app-status-bar-style', light ? 'default' : 'black');
}

/// The document provided by the browser for PiP has no page styles.
void applyPictureInPictureAppearance(web.Document document, bool light) {
  final root = document.documentElement as web.HTMLElement?;
  if (root == null) return;
  root.style
    ..height = '100%'
    ..backgroundColor = _background(light)
    ..setProperty('color-scheme', light ? 'light' : 'dark');
}
