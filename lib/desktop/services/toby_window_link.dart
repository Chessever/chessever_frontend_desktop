import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/state/toby_enabled.dart';

WindowMethodChannel _channel(String id) =>
    WindowMethodChannel('chessever/toby/$id', mode: ChannelMode.unidirectional);

/// Keeps the Toby switch the same in every open window. Each board window runs
/// in its own engine, so a flip in one is unknown to the others until told:
/// the main window tells every board window, and a board window tells the main
/// one, which passes it on.
Future<void> initializeWindowToby(
  ProviderContainer container, {
  required bool primary,
  WindowController? current,
}) async {
  final toby = container.read(tobyEnabledProvider.notifier);
  try {
    current ??= await WindowController.fromCurrentEngine();
    if (primary) {
      await _channel('main').setMethodCallHandler((call) async {
        // A flip in a board window counts as one made here, so it reaches the
        // account even if that window closes first.
        if (call.arguments case final bool value) toby.set(value);
        return container.read(tobyEnabledProvider);
      });
      container.listen(tobyEnabledProvider, (_, _) async {
        try {
          for (final window in await WindowController.getAll()) {
            if (window.windowId == current!.windowId) continue;
            try {
              await _channel(
                window.windowId,
              ).invokeMethod<void>('set', container.read(tobyEnabledProvider));
            } catch (_) {
              // A window can close while the list is being enumerated.
            }
          }
        } catch (_) {
          // Multi-window support is optional.
        }
      });
    } else {
      bool? fromMain;
      void mirror(bool value) {
        fromMain = value;
        toby.mirror(value);
      }

      var received = false;
      await _channel(current.windowId).setMethodCallHandler((call) async {
        received = true;
        if (call.arguments case final bool value) mirror(value);
      });
      container.listen(tobyEnabledProvider, (_, value) async {
        // A window left on a signed-out account keeps its flips to itself.
        if (value == fromMain ||
            container.read(desktopAccountIdentityProvider).staleSession) {
          return;
        }
        fromMain = value;
        try {
          await _channel('main').invokeMethod<bool>('set', value);
        } catch (_) {
          // The main window is gone. This window wrote the account itself.
        }
      });
      final value = await _channel('main').invokeMethod<bool>('get');
      if (!received && value != null) mirror(value);
    }
  } catch (_) {
    // If the other engine has exited, keep the local value.
  }
}
