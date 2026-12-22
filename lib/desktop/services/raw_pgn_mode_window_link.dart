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
  void Function(String? reader, bool value) onFlip,
) async {
  try {
    await _channel.setMethodCallHandler((call) async {
      if (call.arguments case {
        'reader': final String? reader,
        'value': final bool value,
      }) {
        onFlip(reader, value);
      }
    });
  } catch (_) {
    // Multi-window support is optional.
  }
}

/// Detached windows only.
Future<void> announceRawPgnModeFlip(String? reader, bool value) async {
  try {
    await _channel.invokeMethod<void>('flipped', {
      'reader': reader,
      'value': value,
    });
  } catch (_) {
    // The main window is gone. This window writes to the account itself.
  }
}
