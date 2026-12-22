import 'package:desktop_multi_window/desktop_multi_window.dart';

/// How a detached board window, which runs in its own engine, tells the main
/// window that its reader flipped Raw PGN mode. The main window takes the flip
/// as its own, so it reaches the account even when the board window closes or
/// is offline. The message names the reader: a flip never crosses accounts.
const _channel = WindowMethodChannel(
  'chessever/raw_pgn_mode',
  mode: ChannelMode.unidirectional,
);

/// Main window only.
Future<void> listenForRawPgnModeFlips(
  bool Function(String? reader, bool value) onFlip,
) async {
  try {
    await _channel.setMethodCallHandler((call) async {
      if (call.arguments case {
        'reader': final String? reader,
        'value': final bool value,
      }) {
        return onFlip(reader, value);
      }
      return false;
    });
  } catch (_) {
    // Multi-window support is optional.
  }
}

/// Detached windows only. Whether the main window took the flip as its own.
Future<bool> announceRawPgnModeFlip(String? reader, bool value) async {
  try {
    return await _channel.invokeMethod<bool>('flipped', {
          'reader': reader,
          'value': value,
        }) ??
        false;
  } catch (_) {
    // The main window is gone. This window writes to the account itself.
    return false;
  }
}
