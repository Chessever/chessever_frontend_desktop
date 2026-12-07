import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Which shader effects an interactive board plays.
@immutable
final class TesseraEffects {
  const TesseraEffects({
    this.shockwave = true,
    this.tremor = true,
    this.dissolve = true,
    this.strength = 1,
  });

  /// A ring of displacement from every capture.
  final bool shockwave;

  /// Heat haze around a king that has just been checked.
  final bool tremor;

  /// The pawn burns away into its promoted piece.
  final bool dissolve;

  /// Multiplies every effect's displacement and glow.
  final double strength;

  static const TesseraEffects none = TesseraEffects(
    shockwave: false,
    tremor: false,
    dissolve: false,
  );

  static const TesseraEffects full = TesseraEffects();

  bool get any => shockwave || tremor || dissolve;

  @override
  bool operator ==(Object other) =>
      other is TesseraEffects &&
      other.shockwave == shockwave &&
      other.tremor == tremor &&
      other.dissolve == dissolve &&
      other.strength == strength;

  @override
  int get hashCode => Object.hash(shockwave, tremor, dissolve, strength);
}

/// Loads Tessera's fragment programs once and tells boards when they arrive.
abstract final class TesseraShaders {
  static ui.FragmentProgram? surface;
  static ui.FragmentProgram? fx;
  static Future<void>? _loading;

  /// Bumped when programs finish loading; boards repaint to pick them up.
  static final ValueNotifier<int> epoch = ValueNotifier(0);

  /// Starts loading (idempotent). Await it at startup to make the very
  /// first board frame use the textured surfaces.
  static Future<void> load() => _loading ??= _load();

  /// Whether textures made by `Picture.toImageSync` come out upside down when
  /// a shader samples them. Measured once at load (see [_probeFlip]) rather
  /// than assumed: Impeller's GLES backend changed this in late 2026, so a
  /// compile-time `#ifdef IMPELLER_TARGET_OPENGLES` is right on some engine
  /// versions and wrong on others.
  static bool fxFlipY = false;

  static Future<void> _load() async {
    // Boards keep drawing flat squares and skip effects if either fails.
    surface = await _program('tessera_surface.frag');
    final effects = await _program('tessera_fx.frag');
    if (effects != null) {
      try {
        fxFlipY = await _probeFlip(effects);
      } catch (error) {
        debugPrint(
          'tessera_chess: flip probe failed, assuming upright: $error',
        );
      }
    }
    fx = effects;
    epoch.value++;
  }

  /// Renders a two-row texture (red over blue) with `toImageSync`, samples it
  /// through the effect shader's identity mode, reads the result back, and
  /// reports whether red came out at the bottom.
  static Future<bool> _probeFlip(ui.FragmentProgram program) async {
    final source = ui.PictureRecorder();
    ui.Canvas(source)
      ..drawRect(
        const ui.Rect.fromLTWH(0, 0, 2, 1),
        ui.Paint()..color = const ui.Color(0xFFFF0000),
      )
      ..drawRect(
        const ui.Rect.fromLTWH(0, 1, 2, 1),
        ui.Paint()..color = const ui.Color(0xFF0000FF),
      );
    final sourcePicture = source.endRecording();
    final texture = sourcePicture.toImageSync(2, 2);
    sourcePicture.dispose();

    final shader = program.fragmentShader();
    var i = 0;
    // ignore: deprecated_member_use
    void f(double v) => shader.setFloat(i++, v);
    // Uniform order of tessera_fx.frag: size, center, t, mode, square,
    // strength, tint (4), flipY.
    for (final v in [
      2.0,
      2.0,
      0.0,
      0.0,
      0.0,
      0.0,
      1.0,
      1.0,
      0.0,
      0.0,
      0.0,
      0.0,
      0.0,
    ]) {
      f(v);
    }
    shader
      ..setImageSampler(0, texture)
      ..setImageSampler(1, texture);

    final target = ui.PictureRecorder();
    ui.Canvas(
      target,
    ).drawRect(const ui.Rect.fromLTWH(0, 0, 2, 2), ui.Paint()..shader = shader);
    final targetPicture = target.endRecording();
    final result = await targetPicture.toImage(2, 2);
    targetPicture.dispose();
    final bytes = await result.toByteData();
    result.dispose();
    texture.dispose();
    shader.dispose();
    if (bytes == null) return false;
    // Top-left pixel, RGBA: blue there means the texture was sampled flipped.
    return bytes.getUint8(2) > bytes.getUint8(0);
  }

  static Future<ui.FragmentProgram?> _program(String name) async {
    // An app sees the package's assets under packages/<name>/; the package's
    // own tests and example-free runs see them at the root.
    Object? lastError;
    for (final key in [
      'packages/tessera_chess/shaders/$name',
      'shaders/$name',
    ]) {
      try {
        return await ui.FragmentProgram.fromAsset(key);
      } catch (error) {
        lastError = error;
      }
    }
    debugPrint('tessera_chess: $name unavailable: $lastError');
    return null;
  }
}
