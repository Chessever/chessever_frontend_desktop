import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef Board3DRange =
    ({
      String key,
      String label,
      double initial,
      double min,
      double max,
      int divisions,
    });

const board3DTrackingRanges = <Board3DRange>[
  (
    key: 'horizontal',
    label: 'Horizontal response',
    initial: 1,
    min: 0,
    max: 2,
    divisions: 40,
  ),
  (
    key: 'vertical',
    label: 'Vertical response',
    initial: 1,
    min: 0,
    max: 2,
    divisions: 40,
  ),
  (
    key: 'distanceGain',
    label: 'Distance response',
    initial: .04,
    min: 0,
    max: .2,
    divisions: 40,
  ),
  (
    key: 'closerLimit',
    label: 'Closer travel limit',
    initial: 2,
    min: 0,
    max: 20,
    divisions: 40,
  ),
  (
    key: 'fartherLimit',
    label: 'Farther travel limit',
    initial: 2.5,
    min: 0,
    max: 20,
    divisions: 40,
  ),
  (
    key: 'positionLock',
    label: 'Board position lock',
    initial: 0,
    min: 0,
    max: 100,
    divisions: 20,
  ),
  (
    key: 'sizeLock',
    label: 'Board size lock',
    initial: 0,
    min: 0,
    max: 100,
    divisions: 20,
  ),
  (
    key: 'anchorDepth',
    label: 'Anchor depth offset',
    initial: 0,
    min: -25,
    max: 25,
    divisions: 50,
  ),
  (
    key: 'smoothingMs',
    label: 'Smoothing (ms)',
    initial: 75,
    min: 0,
    max: 300,
    divisions: 60,
  ),
  (
    key: 'lateralDeadzone',
    label: 'X/Y jitter filter',
    initial: .025,
    min: 0,
    max: .15,
    divisions: 30,
  ),
  (
    key: 'distanceDeadzone',
    label: 'Distance jitter filter',
    initial: .012,
    min: 0,
    max: .08,
    divisions: 40,
  ),
  (
    key: 'headRange',
    label: 'Head travel to board edge',
    initial: 0,
    min: 0,
    max: 20,
    divisions: 400,
  ),
];

const board3DThemes = ['classic', 'halloween', 'diwali', 'christmas'];
const board3DProjections = ['gallery', 'window'];
const board3DBackgrounds = ['studio', 'lines', 'cabinet'];

/// Local presentation choices are independent of chess settings and never
/// include camera state, calibration data, or frames.
class Board3DSettings extends ChangeNotifier {
  static final instance = Board3DSettings();
  static const _key = 'board_3d_settings.v1';

  String theme = 'classic';
  String projection = 'gallery';
  String background = 'studio';
  double recess = 5;
  double strength = 1;
  final tuning = <String, double>{
    for (final range in board3DTrackingRanges) range.key: range.initial,
  };

  Future<void> load() => _loaded ??= _load();
  Future<void>? _loaded;
  SharedPreferences? _preferences;

  Future<void> _load() async {
    try {
      _preferences = await SharedPreferences.getInstance();
      final saved = jsonDecode(_preferences!.getString(_key) ?? '{}');
      if (saved is! Map<String, dynamic>) return;
      if (board3DThemes.contains(saved['theme'])) {
        theme = saved['theme'] as String;
      }
      if (board3DProjections.contains(saved['projection'])) {
        projection = saved['projection'] as String;
      }
      if (board3DBackgrounds.contains(saved['background'])) {
        background = saved['background'] as String;
      }
      recess = _range(saved['recess'], 2, 30, recess);
      strength = _range(saved['strength'], .25, 1.5, strength);
      final values = saved['tuning'];
      if (values is Map<String, dynamic>) {
        for (final range in board3DTrackingRanges) {
          tuning[range.key] = _range(
            values[range.key],
            range.min,
            range.max,
            range.initial,
          );
        }
      }
      notifyListeners();
    } catch (_) {
      // Invalid settings or unavailable storage leave the studio defaults.
    }
  }

  static double _range(
    Object? value,
    double min,
    double max,
    double fallback,
  ) =>
      value is num && value.isFinite
          ? value.clamp(min, max).toDouble()
          : fallback;

  Future<void> change(VoidCallback apply) async {
    await load();
    apply();
    notifyListeners();
    try {
      await _preferences?.setString(
        _key,
        jsonEncode({
          'theme': theme,
          'projection': projection,
          'background': background,
          'recess': recess,
          'strength': strength,
          'tuning': tuning,
        }),
      );
    } catch (_) {
      // A storage failure still leaves the current studio usable.
    }
  }
}
