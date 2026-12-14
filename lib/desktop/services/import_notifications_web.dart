import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

bool get _supported {
  try {
    return (web.window as JSObject).has('Notification');
  } catch (_) {
    return false;
  }
}

Future<void> requestImportNotificationPermission() async {
  if (!importNotificationPermissionAskable()) return;
  await web.Notification.requestPermission().toDart;
}

Future<bool> importAppHasFocus() async {
  try {
    // Contract 6.6: a browser notification only while the tab is hidden.
    return !web.document.hidden;
  } catch (_) {
    return true;
  }
}

Future<void> showImportNotification({
  required String id,
  required String title,
  required String body,
  required void Function() onClick,
}) async {
  if (!_supported || web.Notification.permission != 'granted') return;
  final notification = web.Notification(
    title,
    web.NotificationOptions(body: body, tag: id),
  );
  notification.onclick =
      ((web.Event _) {
        web.window.focus();
        notification.close();
        onClick();
      }).toJS;
}

bool importNotificationPermissionAskable() {
  try {
    return _supported && web.Notification.permission == 'default';
  } catch (_) {
    return false;
  }
}

String? _titlePrefix;

/// Prefixes the tab title while the tab is hidden (contract 5.1): `(62%) `
/// for a determinate single phase, `Downloading · ` otherwise. Null clears.
void setImportTitlePrefix(String? prefix) {
  try {
    final document = web.document;
    var base = document.title;
    final current = _titlePrefix;
    if (current != null && base.startsWith(current)) {
      base = base.substring(current.length);
    }
    final next = prefix != null && document.hidden ? prefix : null;
    _titlePrefix = next;
    document.title = next == null ? base : '$next$base';
  } catch (_) {}
}

JSFunction? _unloadListener;

/// Warns before the tab closes while games are being received or saved
/// (contract 6.6). Browsers show their own text; the job resumes on the
/// next visit either way.
void setImportUnloadGuard(bool active) {
  try {
    if (active && _unloadListener == null) {
      final listener =
          ((web.Event event) {
            event.preventDefault();
          }).toJS;
      _unloadListener = listener;
      web.window.addEventListener('beforeunload', listener);
    } else if (!active && _unloadListener != null) {
      web.window.removeEventListener('beforeunload', _unloadListener);
      _unloadListener = null;
    }
  } catch (_) {}
}
