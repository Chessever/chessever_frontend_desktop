import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:chessground/chessground.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

/// Off switches: false draws the pieces in Flutter again.
const bool _drags = true;
const bool _slides = true;

/// The choice in this one browser, for trying both.
bool _chosenOff(String key) {
  try {
    return web.window.localStorage.getItem(key) == 'flutter';
  } catch (_) {
    return false; // Storage is blocked.
  }
}

void installBoardDragPiece() {
  final drags = _drags && !_chosenOff('chessever.drag-piece');
  final slides = _slides && !_chosenOff('chessever.sliding-piece');
  if (drags || slides) {
    DragPieceLayer.instance = _BrowserPieceLayer(drags: drags, slides: slides);
  }
}

class _BrowserPieceLayer implements DragPieceLayer {
  _BrowserPieceLayer({required this.drags, required this.slides});

  final bool drags;
  final bool slides;
  final Map<AssetImage, web.HTMLImageElement> _ready = {};
  final Set<AssetImage> _asked = {};
  _DraggedPiece? _dragged;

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
            ..decoding = 'sync'
            ..src = web.URL.createObjectURL(web.Blob([bytes.toJS].toJS));
      await image.decode().toDart;
      _ready[asset] = image;
    } catch (_) {
      // Flutter draws this piece, as before.
    }
  }

  /// A picture of [asset] that is not on the page, or null when the browser
  /// cannot show it above the board in [viewId].
  web.HTMLImageElement? _take(AssetImage asset, int viewId) {
    // A board in a second window lives in another document.
    final here = WidgetsBinding.instance.platformDispatcher.implicitView;
    if (web.document.body == null || here?.viewId != viewId) return null;
    final image = _ready[asset];
    if (image == null || !image.isConnected) return image;
    return image.cloneNode() as web.HTMLImageElement;
  }

  @override
  DraggedPiece? pickUp({
    required AssetImage asset,
    required int viewId,
    required Offset pointer,
    required double size,
    required bool upsideDown,
  }) {
    if (!drags) return null;
    _dragged?.remove();
    final image = _take(asset, viewId);
    if (image == null) return null;
    return _dragged = _DraggedPiece(image, pointer, size, upsideDown);
  }

  @override
  SlidingPiece? slide({
    required AssetImage asset,
    required int viewId,
    required Offset from,
    required Offset to,
    required double size,
    required Duration duration,
    required Cubic curve,
    required bool upsideDown,
  }) {
    if (!slides) return null;
    final image = _take(asset, viewId);
    if (image == null) return null;
    return _SlidingPiece(image, from, to, size, upsideDown, duration, curve);
  }
}

/// A piece picture above the page.
abstract class _ShownPiece {
  _ShownPiece(this._image, this._size, this._upsideDown, Offset topLeft) {
    _image.style
      ..position = 'fixed'
      ..left = '0'
      ..top = '0'
      ..width = '${_size}px'
      ..height = '${_size}px'
      ..pointerEvents = 'none'
      ..userSelect = 'none'
      ..zIndex = '2147483000'
      ..willChange = 'transform'
      ..transform = _transform(topLeft);
    web.document.body!.append(_image);
  }

  final web.HTMLImageElement _image;
  final double _size;
  final bool _upsideDown;
  bool _removed = false;

  String _transform(Offset topLeft) =>
      'translate(${topLeft.dx}px, ${topLeft.dy}px)'
      '${_upsideDown ? ' rotate(180deg)' : ''}';

  /// Stays until Flutter's next picture, which no longer needs it, is shown.
  void _stayUntilShown() {
    if (_removed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_removed) _whenPictureShown(remove);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void remove() {
    if (_removed) return;
    _removed = true;
    _image.remove();
  }
}

class _DraggedPiece extends _ShownPiece implements DraggedPiece {
  _DraggedPiece(
    web.HTMLImageElement image,
    Offset pointer,
    double size,
    bool upsideDown,
  ) : super(image, size, upsideDown, pointer - Offset(size / 2, size / 2)) {
    web.window.addEventListener('pointermove', _onMove, _capture);
  }

  static final JSAny _capture = true.toJS;

  late final JSFunction _onMove =
      ((web.PointerEvent event) {
        if (event.pointerType == 'mouse' && event.isPrimary) {
          final at = _PointerPosition(event);
          _image.style.transform = _transform(
            Offset(at.clientX - _size / 2, at.clientY - _size / 2),
          );
        }
      }).toJS;

  void _stopFollowing() =>
      web.window.removeEventListener('pointermove', _onMove, _capture);

  @override
  void letGo({Offset? topLeft}) {
    _stopFollowing();
    if (topLeft != null) _image.style.transform = _transform(topLeft);
    _stayUntilShown();
  }

  @override
  void remove() {
    _stopFollowing();
    super.remove();
  }
}

/// Moved by the browser's compositor, so a busy page does not hold it up.
class _SlidingPiece extends _ShownPiece implements SlidingPiece {
  _SlidingPiece(
    web.HTMLImageElement image,
    this._from,
    this._to,
    double size,
    bool upsideDown,
    Duration duration,
    Cubic curve,
  ) : super(image, size, upsideDown, _from) {
    _animation = _image.animate(
      [
            {'transform': _transform(_from)},
            {'transform': _transform(_to)},
          ].jsify()
          as JSObject?,
      {
        'duration': duration.inMicroseconds / 1000,
        'easing': 'cubic-bezier(${curve.a},${curve.b},${curve.c},${curve.d})',
        'fill': 'both',
      }.jsify()!,
    );
    // Whatever happens to the board, nothing stays behind on the page.
    _limit = Timer(duration + const Duration(milliseconds: 600), remove);
  }

  final Offset _from;
  final Offset _to;
  late final web.Animation _animation;
  late final Timer _limit;

  /// How far it is, with the curve applied: 0 at the start, 1 at the end.
  double get _progress {
    final timing = _animation.effect?.getComputedTiming() as JSObject?;
    final done = timing?.getProperty<JSNumber?>('progress'.toJS);
    return done?.toDartDouble ?? 1;
  }

  @override
  Offset get position => Offset.lerp(_from, _to, _progress)!;

  @override
  bool get hasArrived => _progress >= 1;

  @override
  void letGo() => _stayUntilShown();

  @override
  void remove() {
    if (_removed) return;
    _limit.cancel();
    super.remove();
    _animation.cancel();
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

/// Pieces waiting for Flutter's picture of the board without them, and how many
/// pictures each still has to see.
final Map<void Function(), int> _waiting = {};
void Function()? _stopWatching;

/// Calls [done] once Flutter's picture of the frame that just ended is on its
/// canvas, in the same task, so both changes reach the screen together.
///
/// Flutter does not report that moment, so the call that shows a picture is
/// watched meanwhile. On a busy page an older picture can still be on its way:
/// at most one is, so the second one is never too old. A frame is asked for to
/// have a second one. After 250 ms [done] runs anyway.
void _whenPictureShown(void Function() done) {
  _waiting[done] = 2;
  WidgetsBinding.instance.scheduleFrame();
  if (_stopWatching != null) return;
  const name = 'transferFromImageBitmap';
  final prototype = _bitmapContext?.getProperty<JSObject?>('prototype'.toJS);
  final original = prototype?.getProperty<JSFunction?>(name.toJS);
  Timer? limit;

  void finish(Iterable<void Function()> ready) {
    for (final done in ready) {
      _waiting.remove(done);
      done();
    }
    if (_waiting.isEmpty) {
      _stopWatching?.call();
      _stopWatching = null;
    }
  }

  // A page with videos has several canvases, all changed in one task.
  var counted = false;
  void shown() {
    if (counted) return;
    counted = true;
    scheduleMicrotask(() {
      counted = false;
      _waiting.updateAll((_, left) => left - 1);
      finish([
        for (final entry in _waiting.entries)
          if (entry.value <= 0) entry.key,
      ]);
      if (_stopWatching != null) WidgetsBinding.instance.scheduleFrame();
    });
  }

  limit = Timer.periodic(
    const Duration(milliseconds: 250),
    (_) => finish(List.of(_waiting.keys)),
  );
  if (prototype == null || original == null) {
    _stopWatching = limit.cancel;
    return;
  }
  prototype.setProperty(
    name.toJS,
    ((JSObject context, JSAny? bitmap) {
      original.callAsFunction(context, bitmap);
      shown();
    }).toJSCaptureThis,
  );
  _stopWatching = () {
    limit?.cancel();
    prototype.setProperty(name.toJS, original);
  };
}
