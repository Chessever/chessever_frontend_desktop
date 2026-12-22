import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/state/toby_enabled.dart';

WindowMethodChannel _channel(String id) =>
    WindowMethodChannel('chessever/toby/$id', mode: ChannelMode.unidirectional);

/// Keeps the Toby switch the same in every open window. Each board window runs
/// in its own engine, so a change in one is unknown to the others until told:
/// the main window tells every board window, and a board window tells the main
/// one, which passes it on.
///
/// A flip in a board window counts as one made in the main window too, which
/// sends it to the account if the board window closes or is offline. Board
/// windows only follow and write nothing for it. Every message names its
/// reader, so a window still on another account ignores it. A new board window
/// needs no message: it reads the value the main window saved on the device.
Future<void> initializeWindowToby(
  ProviderContainer container, {
  required bool primary,
  WindowController? current,
}) async {
  final toby = container.read(tobyEnabledProvider.notifier);
  String? reader() =>
      accountSettingReader(container.read(desktopAccountIdentityProvider));

  bool stale() => container.read(desktopAccountIdentityProvider).staleSession;
  Map<String, Object?> message(bool value) => {
    'reader': reader(),
    'value': value,
  };
  bool receive(Object? arguments, void Function(bool value) follow) {
    if (stale()) return false;
    if (arguments case {
      'reader': final Object? from,
      'value': final bool value,
    } when from == reader()) {
      follow(value);
      return true;
    }
    return false;
  }

  try {
    current ??= await WindowController.fromCurrentEngine();
    if (primary) {
      await _channel('main').setMethodCallHandler(
        (call) async => receive(call.arguments, toby.take),
      );
      container.listen(tobyEnabledProvider, (_, _) async {
        try {
          for (final window in await WindowController.getAll()) {
            if (window.windowId == current!.windowId) continue;
            try {
              await _channel(window.windowId).invokeMethod<void>(
                'set',
                message(container.read(tobyEnabledProvider)),
              );
            } catch (_) {
              // A window can close while the list is being enumerated.
            }
          }
        } catch (_) {
          // Multi-window support is optional.
        }
      });
    } else {
      await _channel(current.windowId).setMethodCallHandler(
        (call) async => receive(call.arguments, toby.mirror),
      );
      toby.onFlip = (value) async {
        // A window left on a signed-out account keeps its flips to itself.
        if (stale()) return false;
        try {
          return await _channel(
                'main',
              ).invokeMethod<bool>('set', message(value)) ??
              false;
        } catch (_) {
          // The main window is gone. This window wrote the account itself.
          return false;
        }
      };
    }
  } catch (_) {
    // If the other engine has exited, keep the local value.
  }
}
