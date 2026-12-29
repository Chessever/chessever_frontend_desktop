import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

const _key = 'chessever-live-ws';

/// `?live_ws=` of the address, kept for the reloads of this browser tab.
String? liveWsPageParameter() {
  final given = Uri.base.queryParameters['live_ws'];
  try {
    if (given == null) return web.window.sessionStorage.getItem(_key);
    web.window.sessionStorage.setItem(_key, given);
  } catch (_) {
    // Storage can be blocked; the address still counts.
  }
  return given;
}

/// `chesseverLive()` in the browser console.
void showLiveWsReport(String Function() report) {
  globalContext['chesseverLive'] =
      (() => (globalContext['JSON']! as JSObject).callMethod<JSAny?>(
            'parse'.toJS,
            report().toJS,
          ))
          .toJS;
}
