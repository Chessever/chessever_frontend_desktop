import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// An image a board paints from: a piece of an image set, a board texture or
/// a highlight.
///
/// Each provider is decoded once and shared by every board that names it,
/// so a feed of hundreds of boards decodes a piece set's twelve images once.
/// Boards draw nothing from an image until it has loaded, and repaint when
/// it does ([addListener]).
final class TesseraImage extends ChangeNotifier {
  TesseraImage._(this.provider, this.resolution);

  /// The shared image for [provider], starting its load on first use.
  ///
  /// [resolution] is the device pixel ratio asked of resolution-aware
  /// assets (`2.0x/`, `3.0x/`... variants); [resolutionScale] when null.
  factory TesseraImage.of(ImageProvider provider, {double? resolution}) {
    final scale = resolution ?? resolutionScale;
    return _cache.putIfAbsent(
      (provider, scale),
      () => TesseraImage._(provider, scale),
    );
  }

  static final Map<(ImageProvider, double), TesseraImage> _cache = {};

  /// Bumped whenever any image arrives or fails. One listener (the board
  /// registry) repaints the boards that paint from images; boards never
  /// listen one by one, which would make every scroll detach a linear scan.
  static final ValueNotifier<int> arrivals = ValueNotifier(0);

  /// The scale asked of resolution-aware assets (`2.0x/`, `3.0x/`...
  /// variants) when an image names none. Boards draw from the decoded image
  /// at their own size, so the sharpest variant serves every board.
  static double resolutionScale = 4;

  final ImageProvider provider;

  /// The device pixel ratio this image was asked for at.
  final double resolution;

  ui.Image? _image;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  Object? _error;

  /// Bumped each time a new image arrives. Caches that rasterized the
  /// previous one key on it.
  int get revision => _revision;
  int _revision = 0;

  /// The decoded image, or null while it loads or when it failed.
  ui.Image? get image {
    _resolve();
    return _image;
  }

  /// Why the image could not be loaded, if it could not.
  Object? get error => _error;

  /// Starts loading the image if it has not started. Safe to call often.
  void preload() => _resolve();

  /// Loads the image, completing once it has arrived or failed. Await it
  /// before drawing a board offscreen (a share image, say), which gets no
  /// second frame to show pieces that arrive late.
  Future<void> load() {
    _resolve();
    if (_image != null || _error != null) return Future.value();
    final done = Completer<void>();
    void arrived() {
      if (_image == null && _error == null) return;
      removeListener(arrived);
      if (!done.isCompleted) done.complete();
    }

    addListener(arrived);
    return done.future;
  }

  void _resolve() {
    if (_stream != null) return;
    final stream = provider.resolve(
      ImageConfiguration(devicePixelRatio: resolution),
    );
    final listener = ImageStreamListener(
      (info, _) {
        _image?.dispose();
        _image = info.image.clone();
        info.dispose();
        _error = null;
        _revision++;
        notifyListeners();
        arrivals.value++;
      },
      onError: (error, stack) {
        _error = error;
        if (kDebugMode) {
          debugPrint('tessera_chess: could not load $provider: $error');
        }
        notifyListeners();
        arrivals.value++;
      },
    );
    stream.addListener(listener);
    _stream = stream;
    _listener = listener;
  }

  /// Drops every shared image. Tests only.
  @visibleForTesting
  static void clearCache() {
    for (final entry in _cache.values) {
      final stream = entry._stream;
      final listener = entry._listener;
      if (stream != null && listener != null) stream.removeListener(listener);
      entry._image?.dispose();
    }
    _cache.clear();
  }
}
