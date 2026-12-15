import 'dart:js_interop';

import 'package:web/web.dart' as web;

const _until = 'chessever:app-offer:next';
const _lastMessage = 'chessever:app-offer:last-message';
DateTime? _memoryUntil;
String? _memoryMessage;

String? lastAppMessage() {
  try {
    return web.window.localStorage.getItem(_lastMessage) ?? _memoryMessage;
  } catch (_) {
    return _memoryMessage;
  }
}

void rememberAppMessage(String variant) {
  _memoryMessage = variant;
  try {
    web.window.localStorage.setItem(_lastMessage, variant);
  } catch (_) {
    // Private browsing can restrict persistent storage.
  }
}

@JS('chesseverAppOffer')
external JSFunction? get _offerEvent;

void trackAppOffer(String event, String variant, String platform) {
  try {
    // Only installed if the existing browser analytics policy allows it.
    _offerEvent?.callAsFunction(null, event.toJS, variant.toJS, platform.toJS);
  } catch (_) {
    // Analytics must never block dismissal or the user-initiated store link.
  }
}

bool canOfferApp(DateTime now) {
  if (_memoryUntil?.isAfter(now) ?? false) return false;
  final window = web.window;
  if (window.matchMedia('(display-mode: standalone)').matches) return false;
  try {
    // The website may already have invited this visitor on the same origin.
    for (final key in const [
      'chessever:game-app-prompt:v1',
      'chessever:event-app-prompt:v1',
    ]) {
      if (window.sessionStorage.getItem(key) != null) return false;
    }
    final until = int.tryParse(window.localStorage.getItem(_until) ?? '');
    return until == null || until <= now.millisecondsSinceEpoch;
  } catch (_) {
    return true;
  }
}

void snoozeAppOffer(DateTime until) {
  _memoryUntil = until;
  try {
    web.window.localStorage.setItem(
      _until,
      until.millisecondsSinceEpoch.toString(),
    );
  } catch (_) {
    // The in-memory deadline still applies when storage is restricted.
  }
}
