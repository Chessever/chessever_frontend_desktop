import 'package:desktop_multi_window/desktop_multi_window.dart';

/// How a detached board window, which runs in its own engine, tells the main
/// window that it wrote Raw PGN mode to the account. Only the news travels:
/// the main window reads the value from its own account.
const _channel = WindowMethodChannel(
  'chessever/raw_pgn_mode',
  mode: ChannelMode.unidirectional,
);

/// Main window only.
Future<void> listenForRawPgnModeChanges(void Function() onChanged) async {
  try {
    await _channel.setMethodCallHandler((_) async => onChanged());
  } catch (_) {
    // Multi-window support is optional.
  }
}

/// Detached windows only.
Future<void> announceRawPgnModeChange() async {
  try {
    await _channel.invokeMethod<void>('changed');
  } catch (_) {
    // The main window is gone; it reads the account when it next starts.
  }
}
