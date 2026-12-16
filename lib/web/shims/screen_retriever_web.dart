// The browser build's screen_retriever (see screen_retriever.dart beside this
// file): the legacy API the shared shell calls. A browser tab sees one
// display, the viewport it is drawn in.
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

class Display {
  const Display({
    required this.id,
    this.name,
    required this.size,
    this.visiblePosition,
    this.visibleSize,
    this.scaleFactor,
  });

  final String id;
  final String? name;
  final Size size;
  final Offset? visiblePosition;
  final Size? visibleSize;
  final num? scaleFactor;
}

abstract mixin class ScreenListener {
  void onScreenEvent(String eventName) {}
}

class ScreenRetriever {
  ScreenRetriever._();

  static final ScreenRetriever instance = ScreenRetriever._();

  final List<ScreenListener> _listeners = [];

  void addListener(ScreenListener listener) => _listeners.add(listener);
  void removeListener(ScreenListener listener) => _listeners.remove(listener);

  Future<Offset> getCursorScreenPoint() async => Offset.zero;

  Future<Display> getPrimaryDisplay() async {
    final views = ui.PlatformDispatcher.instance.views;
    if (views.isEmpty) return const Display(id: 'browser', size: Size.zero);
    final view = views.first;
    final size = view.physicalSize / view.devicePixelRatio;
    return Display(
      id: 'browser',
      name: 'Browser',
      size: size,
      visiblePosition: Offset.zero,
      visibleSize: size,
      scaleFactor: view.devicePixelRatio,
    );
  }

  Future<List<Display>> getAllDisplays() async => [await getPrimaryDisplay()];
}

final ScreenRetriever screenRetriever = ScreenRetriever.instance;
