import 'dart:js_interop';

@JS('chesseverWebEvent')
external JSFunction? get _event;

void sendWebEvent(String event, String placement) {
  try {
    _event?.callAsFunction(null, event.toJS, placement.toJS);
  } catch (_) {
    // Missing, disabled or blocked analytics must never interrupt the app.
  }
}
