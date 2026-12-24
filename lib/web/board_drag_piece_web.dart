import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:chessground/chessground.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

const bool _enabled = true;

void installBoardDragPiece() {
  if (!_enabled) return;
  try {
    if (web.window.localStorage.getItem('chessever.drag-piece') == 'flutter') {
      return;
    }
  } catch (_) {
    // Storage is blocked: there is no per-browser choice to read.
  }
  DragPieceLayer.instance = _BrowserDragPieceLayer();
}

class _BrowserDragPieceLayer implements DragPieceLayer {
  final Map<AssetImage, web.HTMLImageElement> _ready = {};
  final Set<AssetImage> _asked = {};
  _BrowserDraggedPiece? _current;

  @override
  void prepare(PieceAssets assets, double devicePixelRatio) {
    for (final asset in assets.values) {
      if (_asked.add(asset)) unawaited(_load(asset, devicePixelRatio));
    }
  }

  Future<void> _load(AssetImage asset, double devicePixelRatio) async {
    try {
      // The same file and resolution the board draws with, already in memory.
      final key = await asset.obtainKey(
        ImageConfiguration(devicePixelRatio: devicePixelRatio),
      );
      final data = await (asset.bundle ?? rootBundle).load(key.name);
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final image =
          web.HTMLImageElement()
            ..draggable = false
            ..src = web.URL.createObjectURL(web.Blob([bytes.toJS].toJS));
      await image.decode().toDart;
      _ready[asset] = image;
    } catch (_) {
      // Flutter draws this piece, as before.
    }
  }

  @override
  DraggedPiece? pickUp({
    required AssetImage asset,
    required int viewId,
    required Offset pointer,
    required double size,
    required bool upsideDown,
  }) {
    final image = _ready[asset];
    final body = web.document.body;
    // A board in a second window lives in another document.
    final here = WidgetsBinding.instance.platformDispatcher.implicitView;
    if (image == null || body == null || here?.viewId != viewId) return null;
    _current?.remove();
    return _current = _BrowserDraggedPiece(
      image,
      body,
      pointer,
      size,
      upsideDown,
    );
  }
}

class _BrowserDraggedPiece implements DraggedPiece {
  _BrowserDraggedPiece(
    this._image,
    web.HTMLElement body,
    Offset pointer,
    this._size,
    this._upsideDown,
  ) {
    _image.style
      ..position = 'fixed'
      ..left = '0'
      ..top = '0'
      ..width = '${_size}px'
      ..height = '${_size}px'
      ..pointerEvents = 'none'
      ..userSelect = 'none'
      ..zIndex = '2147483000'
      ..willChange = 'transform';
    _place(pointer.dx, pointer.dy);
    body.append(_image);
    web.window.addEventListener('pointermove', _onMove, _capture);
  }

  final web.HTMLImageElement _image;
  final double _size;
  final bool _upsideDown;
  bool _removed = false;
  void Function()? _stopWaiting;

  static final JSAny _capture = true.toJS;

  late final JSFunction _onMove =
      ((web.PointerEvent event) {
        if (event.pointerType == 'mouse' && event.isPrimary) {
          final at = _PointerPosition(event);
          _place(at.clientX, at.clientY);
        }
      }).toJS;

  void _place(double x, double y) {
    final turn = _upsideDown ? ' rotate(180deg)' : '';
    _image.style.transform =
        'translate(${x - _size / 2}px, ${y - _size / 2}px)$turn';
  }

  @override
  void letGo() {
    if (_removed) return;
    web.window.removeEventListener('pointermove', _onMove, _capture);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_removed) return;
      _stopWaiting = _whenPictureShown(remove);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void remove() {
    if (_removed) return;
    _removed = true;
    _stopWaiting?.call();
    web.window.removeEventListener('pointermove', _onMove, _capture);
    _image.remove();
  }
}

/// package:web types these as int, but Chrome reports fractions of a pixel,
/// and reading one as an int throws.
extension type _PointerPosition(JSObject _) implements JSObject {
  external double get clientX;
  external double get clientY;
}

@JS('ImageBitmapRenderingContext')
external JSObject? get _bitmapContext;

/// Calls [done] in the task in which Flutter's next finished picture is put on
/// its canvas, so both changes reach the screen in one browser frame.
///
/// Flutter does not report that moment, so the call that does it is watched
/// for this one picture and then put back. After 250 ms [done] runs anyway.
/// Returns a function that ends the watch.
void Function() _whenPictureShown(void Function() done) {
  const name = 'transferFromImageBitmap';
  final prototype = _bitmapContext?.getProperty<JSObject?>('prototype'.toJS);
  final original = prototype?.getProperty<JSFunction?>(name.toJS);
  Timer? limit;
  JSFunction? watcher;
  var ended = false;

  void end() {
    if (ended) return;
    ended = true;
    limit?.cancel();
    // Someone may have wrapped it in the meantime; then leave it alone.
    if (prototype != null &&
        prototype.getProperty<JSAny?>(name.toJS) == watcher) {
      prototype.setProperty(name.toJS, original);
    }
  }

  void finish() {
    if (ended) return;
    end();
    done();
  }

  limit = Timer(const Duration(milliseconds: 250), finish);
  if (prototype != null && original != null) {
    watcher =
        ((JSObject context, JSAny? bitmap) {
          original.callAsFunction(context, bitmap);
          finish();
        }).toJSCaptureThis;
    prototype.setProperty(name.toJS, watcher);
  }
  return end;
}
