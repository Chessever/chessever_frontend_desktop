import 'dart:js_interop';

import 'web_analytics_identity.dart';

@JS('chesseverWebEvent')
external JSFunction? get _event;

void sendWebEvent(String event, String placement, {String? federation}) {
  try {
    _event?.callAsFunction(null, event.toJS, placement.toJS, federation?.toJS);
  } catch (_) {
    // Missing, disabled or blocked analytics must never interrupt the app.
  }
}

@JS('chesseverWebAccount')
external JSFunction? get _account;

@JS('chesseverEventBoard')
external JSFunction? get _boardTiming;

bool signalEventBoard(String signal) {
  try {
    final result = _boardTiming?.callAsFunction(null, signal.toJS);
    return (result as JSBoolean?)?.toDart ?? false;
  } catch (_) {
    return false;
  }
}

void syncWebAccount(String? id, {required bool anonymous}) {
  try {
    _account?.callAsFunction(
      null,
      webAnalyticsId(id, anonymous: anonymous)?.toJS,
    );
  } catch (_) {
    // An unavailable tag must never affect authentication.
  }
}
