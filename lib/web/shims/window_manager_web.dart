// The browser build's window_manager (see window_manager.dart beside this
// file): the legacy API the shared shell calls, with nothing to do. A browser
// tab has no native window, so every action resolves at once and every query
// answers for a normal, focused, unmaximized window the size of the viewport.
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

enum TitleBarStyle {
  normal(0),
  hidden(1);

  const TitleBarStyle(this.value);
  final int value;
}

enum ResizeEdge {
  top(0),
  left(1),
  right(2),
  bottom(3),
  topLeft(4),
  topRight(5),
  bottomLeft(6),
  bottomRight(7);

  const ResizeEdge(this.value);
  final int value;
}

class WindowOptions {
  const WindowOptions({
    this.size,
    this.center,
    this.minimumSize,
    this.maximumSize,
    this.alwaysOnTop,
    this.fullScreen,
    this.backgroundColor,
    this.skipTaskbar,
    this.title,
    this.titleBarStyle,
    this.windowButtonVisibility,
  });

  final Size? size;
  final bool? center;
  final Size? minimumSize;
  final Size? maximumSize;
  final bool? alwaysOnTop;
  final bool? fullScreen;
  final Color? backgroundColor;
  final bool? skipTaskbar;
  final String? title;
  final TitleBarStyle? titleBarStyle;
  final bool? windowButtonVisibility;
}

abstract mixin class WindowListener {
  void onWindowClose() {}
  void onWindowFocus() {}
  void onWindowBlur() {}
  void onWindowMaximize() {}
  void onWindowUnmaximize() {}
  void onWindowMinimize() {}
  void onWindowRestore() {}
  void onWindowResize() {}
  void onWindowResized() {}
  void onWindowMove() {}
  void onWindowMoved() {}
  void onWindowEnterFullScreen() {}
  void onWindowLeaveFullScreen() {}
  void onWindowDocked() {}
  void onWindowUndocked() {}
  void onWindowEvent(String eventName) {}
}

class WindowManager {
  WindowManager._();

  static final WindowManager instance = WindowManager._();

  final List<WindowListener> _listeners = [];

  ui.FlutterView? get _view =>
      ui.PlatformDispatcher.instance.views.isEmpty
          ? null
          : ui.PlatformDispatcher.instance.views.first;

  Size get _logicalSize {
    final view = _view;
    if (view == null) return Size.zero;
    return view.physicalSize / view.devicePixelRatio;
  }

  void addListener(WindowListener listener) => _listeners.add(listener);
  void removeListener(WindowListener listener) => _listeners.remove(listener);

  double getDevicePixelRatio() => _view?.devicePixelRatio ?? 1;

  Future<void> ensureInitialized() async {}
  Future<void> waitUntilReadyToShow([
    WindowOptions? options,
    VoidCallback? callback,
  ]) async {
    callback?.call();
  }

  Future<void> setAsFrameless() async {}
  Future<void> destroy() async {}
  Future<void> close() async {}
  Future<void> setPreventClose(bool isPreventClose) async {}
  Future<void> focus() async {}
  Future<bool> isFocused() async => true;
  Future<void> show({bool inactive = false}) async {}
  Future<bool> isMaximized() async => false;
  Future<void> maximize({bool vertically = false}) async {}
  Future<void> unmaximize() async {}
  Future<bool> isMinimized() async => false;
  Future<void> minimize() async {}
  Future<void> restore() async {}
  Future<bool> isFullScreen() async => false;
  Future<void> setFullScreen(bool isFullScreen) async {}
  Future<void> setAlignment(
    Alignment alignment, {
    bool animate = false,
  }) async {}
  Future<Rect> getBounds() async => Offset.zero & _logicalSize;
  Future<void> setBounds(
    Rect? bounds, {
    Offset? position,
    Size? size,
    bool animate = false,
  }) async {}
  Future<Size> getSize() async => _logicalSize;
  Future<Offset> getPosition() async => Offset.zero;
  Future<void> setMinimumSize(Size size) async {}
  Future<void> setMaximizable(bool isMaximizable) async {}
  Future<void> setTitle(String title) async {}
  Future<void> setProgressBar(double progress) async {}
}

final WindowManager windowManager = WindowManager.instance;

/// Moves the native window when dragged; in a browser tab, just [child].
class DragToMoveArea extends StatelessWidget {
  const DragToMoveArea({super.key, required this.child, this.window});

  final Widget child;
  final Object? window;

  @override
  Widget build(BuildContext context) => child;
}

/// Resizes the native window from its edges; in a browser tab, just [child].
class DragToResizeArea extends StatelessWidget {
  const DragToResizeArea({
    super.key,
    required this.child,
    this.window,
    this.resizeEdgeSize = 8,
    this.resizeEdgeColor = const Color(0x00000000),
    this.resizeEdgeMargin = EdgeInsets.zero,
    this.enableResizeEdges,
  });

  final Widget child;
  final Object? window;
  final double resizeEdgeSize;
  final Color resizeEdgeColor;
  final EdgeInsets resizeEdgeMargin;
  final List<ResizeEdge>? enableResizeEdges;

  @override
  Widget build(BuildContext context) => child;
}

/// The frameless window's border; in a browser tab, just [child].
class VirtualWindowFrame extends StatelessWidget {
  const VirtualWindowFrame({
    super.key,
    required this.child,
    this.window,
    this.borderColor,
  });

  final Widget child;
  final Object? window;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) => child;
}
