import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/appearance.dart';

/// Separate channels leave the board transfer and PiP handlers intact.
WindowMethodChannel _channel(String id) => WindowMethodChannel(
  'chessever/appearance/$id',
  mode: ChannelMode.unidirectional,
);

Future<void> initializeWindowAppearance(
  ProviderContainer container, {
  required bool primary,
  WindowController? current,
}) async {
  final mode = container.read(themeModeProvider.notifier);
  await mode.restore();
  try {
    current ??= await WindowController.fromCurrentEngine();
    if (primary) {
      await _channel('main').setMethodCallHandler(
        (_) async => container.read(themeModeProvider).name,
      );
      container.listen(themeModeProvider, (_, mode) async {
        try {
          final windows = await WindowController.getAll();
          for (final window in windows) {
            if (window.windowId == current!.windowId) continue;
            try {
              await _channel(window.windowId).invokeMethod<void>(
                'set',
                container.read(themeModeProvider).name,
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
      final channel = _channel(current.windowId);
      var received = false;
      await channel.setMethodCallHandler((call) async {
        received = true;
        mode.mirror(decodeThemeMode(call.arguments));
      });
      final name = await _channel('main').invokeMethod<String>('get');
      if (!received && name != null) mode.mirror(decodeThemeMode(name));
    }
  } catch (_) {
    // If the other engine has exited, keep the local preference.
  }
}
