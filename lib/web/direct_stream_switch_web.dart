import 'package:web/web.dart' as web;

/// Reads the zero-deploy off switch injected by `web_worker/index.js`.
bool directStreamMetaEnabled() {
  try {
    return web.document
            .querySelector('meta[name="chessever-direct-stream"]')
            ?.getAttribute('content') !=
        'off';
  } catch (_) {
    return true;
  }
}
