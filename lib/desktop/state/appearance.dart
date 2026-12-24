import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

export 'package:flutter/material.dart' show ThemeMode;

/// Also read before Flutter starts in web/index.html.
const themeModeKey = 'appearance.mode.v1';
const lightModeKey = 'appearance.light.v1';

extension ThemeChoice on ThemeMode {
  String get label => switch (this) {
    ThemeMode.system => 'System settings',
    ThemeMode.light => 'Light',
    ThemeMode.dark => 'Dark',
  };

  IconData get icon => switch (this) {
    ThemeMode.system => Icons.brightness_auto_outlined,
    ThemeMode.light => Icons.light_mode_outlined,
    ThemeMode.dark => Icons.dark_mode_outlined,
  };

  bool get resolvesToLight =>
      this == ThemeMode.light ||
      (this == ThemeMode.system &&
          WidgetsBinding.instance.platformDispatcher.platformBrightness ==
              Brightness.light);
}

ThemeMode decodeThemeMode(Object? value) => switch (value) {
  'dark' => ThemeMode.dark,
  'light' => ThemeMode.light,
  _ => ThemeMode.system,
};

final themeModeProvider = NotifierProvider<ThemePreference, ThemeMode>(
  ThemePreference.new,
);

class ThemePreference extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.system;

  Future<void> restore() async {
    state = await readThemeMode();
  }

  /// Secondary windows mirror the primary window without writing back.
  void mirror(ThemeMode mode) => state = mode;

  Future<void> select(ThemeMode mode) async {
    state = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(themeModeKey, mode.name);
    } catch (_) {
      // Keep the user's choice for this session even if storage is blocked.
    }
  }
}

Future<ThemeMode> readThemeMode({bool installed = !kIsWeb}) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(themeModeKey)) {
      return decodeThemeMode(prefs.get(themeModeKey));
    }
    final legacy = prefs.get(lightModeKey);
    if (legacy is bool) return legacy ? ThemeMode.light : ThemeMode.dark;
    if (!installed) return ThemeMode.system;
    // Installed apps were always dark before 24.0. Someone who already used
    // one keeps that, signed in or not; a new install follows the computer.
    // Startup reads this before a new install saves anything, while an older
    // one always has saved settings (its last Premium check outlives a
    // sign-out). The answer is kept, so later starts do not ask again.
    final usedBefore = prefs.getKeys().isNotEmpty;
    final first = usedBefore ? ThemeMode.dark : ThemeMode.system;
    await prefs.setString(themeModeKey, first.name);
    return first;
  } catch (_) {
    return ThemeMode.system;
  }
}

/// Browser chrome needs the resolved brightness even outside the widget tree.
final lightModeProvider = Provider<bool>((ref) {
  final mode = ref.watch(themeModeProvider);
  if (mode == ThemeMode.system) {
    final binding = WidgetsBinding.instance;
    final observer = _BrightnessObserver(ref.invalidateSelf);
    binding.addObserver(observer);
    ref.onDispose(() => binding.removeObserver(observer));
  }
  return mode.resolvesToLight;
});

class _BrightnessObserver extends WidgetsBindingObserver {
  _BrightnessObserver(this.changed);
  final VoidCallback changed;

  @override
  void didChangePlatformBrightness() => changed();
}
