import 'package:local_notifier/local_notifier.dart';
// Runs on window_manager's nativeapi-backed legacy bridge.
// ignore_for_file: deprecated_member_use
import 'package:chessever/web/shims/window_manager.dart';

import 'package:chessever/utils/host_platform.dart';

bool _setUp = false;

Future<void> requestImportNotificationPermission() async {}

/// Contract 6.5: notify only when the window is not focused or minimized.
Future<bool> importAppHasFocus() async {
  try {
    if (await windowManager.isMinimized()) return false;
    return await windowManager.isFocused();
  } catch (_) {
    return false;
  }
}

Future<void> showImportNotification({
  required String id,
  required String title,
  required String body,
  required void Function() onClick,
}) async {
  if (!(hostIsMacOS || hostIsWindows || hostIsLinux)) return;
  if (!_setUp) {
    await localNotifier.setup(
      appName: 'ChessEver',
      shortcutPolicy: ShortcutPolicy.requireCreate,
    );
    _setUp = true;
  }
  final notification = LocalNotification(
    identifier: id,
    title: title,
    body: body,
  );
  notification.onClick = () async {
    try {
      await windowManager.show();
      await windowManager.focus();
    } catch (_) {}
    onClick();
  };
  await localNotifier.notify(notification);
}

bool importNotificationPermissionAskable() => false;

/// Browser only (contract 5.1): no tab title on desktop.
void setImportTitlePrefix(String? prefix) {}

/// Browser only (contract 6.6): desktop asks through the shutdown path.
void setImportUnloadGuard(bool active) {}
