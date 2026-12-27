import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/events/event_artwork.dart';
import 'package:chessever/theme/app_theme.dart';

/// The colour an event's own picture is mostly made of.
///
/// Every event wears it from its card on Home to its page, so the events are
/// told apart by colour before a title is read. It is taken from the decode
/// the page already shows: nothing is fetched or decoded twice, and a picture
/// that is grey, black or white has no colour and leaves the plain surfaces.
@immutable
class EventTint {
  const EventTint._(this.hue, this.saturation);

  final double hue;

  /// How colourful the picture is, 0 to 1.
  final double saturation;

  /// A card's or header's fill. Dark enough for white and accent text on a
  /// dark theme, light enough for dark text on a light one.
  Color surface(ChessColors colors) =>
      colors.isLight ? _shade(.3, .55, .925) : _shade(.24, .5, .155);

  /// The same colour a step stronger, where a header meets its picture.
  Color glow(ChessColors colors) =>
      colors.isLight ? _shade(.35, .7, .86) : _shade(.3, .62, .235);

  Color _shade(double low, double high, double lightness) =>
      HSLColor.fromAHSL(
        1,
        hue,
        ui.lerpDouble(low, high, saturation)!,
        lightness,
      ).toColor();

  static const _hues = 24;

  /// Reads the tint of [pixels] (RGBA rows). Hues are counted by how strong
  /// each pixel's colour is, so a small bright logo on white still counts and
  /// a large pale background does not drown it.
  static EventTint? _fromPixels(Uint8List pixels) {
    final weights = Float64List(_hues);
    final chroma = Float64List(_hues);
    final turns = Float64List(_hues);
    var seen = 0;
    // A few thousand samples settle the colour of any picture.
    final step = (pixels.length ~/ 4 ~/ 4096).clamp(1, 64) * 4;
    for (var i = 0; i + 3 < pixels.length; i += step) {
      if (pixels[i + 3] < 128) continue;
      seen++;
      final r = pixels[i], g = pixels[i + 1], b = pixels[i + 2];
      final high = r > g ? (r > b ? r : b) : (g > b ? g : b);
      final low = r < g ? (r < b ? r : b) : (g < b ? g : b);
      final spread = high - low;
      // Compression leaves faint colour in greys.
      if (spread < 22) continue;
      final double turn;
      if (high == r) {
        turn = ((g - b) / spread) % 6;
      } else if (high == g) {
        turn = (b - r) / spread + 2;
      } else {
        turn = (r - g) / spread + 4;
      }
      final slot = (turn / 6 * _hues).floor() % _hues;
      final weight = spread / 255;
      weights[slot] += weight;
      chroma[slot] += weight * (spread / high);
      turns[slot] += weight * turn;
    }
    if (seen == 0) return null;
    var best = 0;
    var bestWeight = 0.0;
    for (var slot = 0; slot < _hues; slot++) {
      // A colour on the edge of two slots is still one colour.
      final around =
          weights[slot] +
          .5 * weights[(slot + 1) % _hues] +
          .5 * weights[(slot - 1) % _hues];
      if (around > bestWeight) {
        bestWeight = around;
        best = slot;
      }
    }
    // Less than a trace of colour: a black and white picture.
    if (weights[best] == 0 || bestWeight / seen < .006) return null;
    return EventTint._(
      turns[best] / weights[best] * 60 % 360,
      (chroma[best] / weights[best]).clamp(0.0, 1.0),
    );
  }
}

/// Tints by picture address, shared by every page that shows the event.
final Map<String, EventTint?> _tints = <String, EventTint?>{};
const _tintsLimit = 256;

/// Builds with the [EventTint] of the event picture at [url], drawn [width]
/// logical pixels wide on this page, so the decode the page shows is reused.
///
/// Null while the picture loads, for one without colour, and for an event
/// without a picture.
class EventTintBuilder extends StatefulWidget {
  const EventTintBuilder({
    super.key,
    required this.url,
    required this.width,
    required this.builder,
  });

  final String? url;
  final double width;
  final Widget Function(BuildContext context, EventTint? tint) builder;

  @override
  State<EventTintBuilder> createState() => _EventTintBuilderState();
}

class _EventTintBuilderState extends State<EventTintBuilder> {
  late final _listener = ImageStreamListener(
    _decoded,
    // The picture itself says when it cannot load.
    onError: (_, _) {},
  );
  ImageStream? _stream;
  String? _url;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(EventTintBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _follow();
  }

  void _follow() {
    final url = eventArtworkUrl(widget.url);
    if (url == _url) return;
    _url = url;
    _stream?.removeListener(_listener);
    _stream = null;
    if (url == null || _tints.containsKey(url)) return;
    _stream = eventBannerImage(
      url,
      desktopEventBannerDecodeWidth(
        widget.width * MediaQuery.devicePixelRatioOf(context),
      ),
    ).resolve(createLocalImageConfiguration(context))..addListener(_listener);
  }

  Future<void> _decoded(ImageInfo info, bool synchronous) async {
    final url = _url;
    final ByteData? data;
    try {
      data = await info.image.toByteData();
    } on Object {
      return;
    } finally {
      info.dispose();
    }
    if (url == null || data == null) return;
    if (_tints.length >= _tintsLimit) _tints.remove(_tints.keys.first);
    _tints[url] = EventTint._fromPixels(data.buffer.asUint8List());
    if (!mounted || url != _url) return;
    _stream?.removeListener(_listener);
    _stream = null;
    setState(() {});
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _tints[_url]);
}
