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
