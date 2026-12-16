import 'package:flutter/services.dart';
// Runs on window_manager's nativeapi-backed legacy bridge.
// ignore_for_file: deprecated_member_use
import 'package:chessever/web/shims/window_manager.dart';

import 'package:chessever/utils/host_platform.dart';

const MethodChannel _badgeChannel = MethodChannel(
  'chessever.desktop/dock_badge',
);

double? _shown;
bool _shownRunning = false;
int _badge = 0;
bool _listening = false;

class _FocusClearsBadge with WindowListener {
  @override
  void onWindowFocus() {
    if (_badge == 0) return;
    _badge = 0;
    _setBadge(null);
  }
}

void reflectImportDockProgress(double? fraction, {required bool running}) {
  if (!(hostIsMacOS || hostIsWindows)) return;
  // Only real changes reach the native side (rounded to 1%).
  final rounded = fraction == null ? null : (fraction * 100).round() / 100;
  if (rounded == _shown && running == _shownRunning) return;
  _shown = rounded;
  _shownRunning = running;
  final double value;
  if (!running) {
    value = -1;
  } else if (rounded != null) {
    value = rounded.clamp(0.0, 1.0);
  } else {
    // Windows shows a moving bar above 1; macOS cannot undo that, so it
    // hides the bar instead.
    value = hostIsWindows ? 2 : -1;
  }
  windowManager.setProgressBar(value).catchError((_) {});
}

void importDockBadgeFinished() {
  if (!hostIsMacOS) return;
  if (!_listening) {
    _listening = true;
    windowManager.addListener(_FocusClearsBadge());
  }
  _badge++;
  _setBadge('$_badge');
}

void _setBadge(String? label) {
  _badgeChannel.invokeMethod<void>('setBadge', label).catchError((_) {});
}
