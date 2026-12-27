import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Reloads the page. The browser revalidates every file against the server,
/// so the reloaded page runs whatever build is live.
void reloadPage() {
  web.window.location.reload();
}

/// Whether the browser tab is in the background.
bool get pageHidden => web.document.hidden;

/// Calls [callback] each time the browser tab comes to the front. Flutter's
/// own "resumed" stays silent for a tab that was opened in the background.
void onPageShown(void Function() callback) {
  web.document.addEventListener(
    'visibilitychange',
    ((web.Event _) {
      if (!web.document.hidden) callback();
    }).toJS,
  );
}
