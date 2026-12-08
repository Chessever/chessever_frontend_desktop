import 'package:web/web.dart' as web;

/// Opens a relative path or absolute URL in a new browser tab.
void openInBrowserTab(String path) {
  web.window.open(path, '_blank', 'noopener');
}
