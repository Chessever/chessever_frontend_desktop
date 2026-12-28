import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:local_notifier/local_notifier.dart';
// Runs on window_manager's nativeapi-backed legacy bridge.
// ignore_for_file: deprecated_member_use
import 'package:chessever/web/shims/window_manager.dart';

import 'package:chessever/desktop/services/microsoft_store.dart';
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
    // A packaged app already has its id and Start menu entry; Windows refuses
    // any other id for it.
    final packagedId = isMicrosoftStore ? _packagedAppUserModelId() : null;
    await localNotifier.setup(
      appName: packagedId ?? 'ChessEver',
      shortcutPolicy:
          packagedId == null
              ? ShortcutPolicy.requireCreate
              : ShortcutPolicy.ignore,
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

/// The id Windows gave this package (`<family name>!<app>`), or null outside a
/// package. A packaged app may show notifications under no other id.
String? _packagedAppUserModelId() {
  final getId = DynamicLibrary.open('kernel32.dll').lookupFunction<
    Int32 Function(Pointer<Uint32>, Pointer<Utf16>),
    int Function(Pointer<Uint32>, Pointer<Utf16>)
  >('GetCurrentApplicationUserModelId');
  // APPLICATION_USER_MODEL_ID_MAX_LENGTH, with the closing zero.
  const capacity = 131;
  final length = calloc<Uint32>()..value = capacity;
  final buffer = calloc<Uint16>(capacity).cast<Utf16>();
  try {
    return getId(length, buffer) == 0 ? buffer.toDartString() : null;
  } finally {
    calloc
      ..free(length)
      ..free(buffer);
  }
}

bool importNotificationPermissionAskable() => false;

/// Browser only (contract 5.1): no tab title on desktop.
void setImportTitlePrefix(String? prefix) {}

/// Browser only (contract 6.6): desktop asks through the shutdown path.
void setImportUnloadGuard(bool active) {}
