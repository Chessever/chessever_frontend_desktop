import 'game_view_storage_stub.dart'
    if (dart.library.js_interop) 'game_view_storage_web.dart'
    as platform;
import 'dart:convert';

/// A local viewing allowance, never an identity or an authorization token.
class GameViewAllowance {
  GameViewAllowance({this.read = platform.read, this.write = platform.write});
  static const limit = 100;
  static const dwell = Duration(seconds: 10);
  final String? Function(String) read;
  final void Function(String, String) write;
  static const key = 'chessever:guest-game-views:v1';
  final _seen = <String>{};
  static bool _valid(Object? id) =>
      id is String &&
      id.isNotEmpty &&
      id.length <= 180 &&
      !RegExp(r'[^A-Za-z0-9_.:-]').hasMatch(id);

  bool canOpen() {
    try {
      final raw = read(key);
      if (raw != null && raw.length <= 20000) {
        final saved = jsonDecode(raw);
        if (saved is List) {
          for (final id in saved.take(limit)) {
            if (_seen.length == limit) break;
            if (_valid(id)) _seen.add(id as String);
          }
        }
      }
    } catch (_) {
      // Invalid or denied storage leaves this document's counter intact.
    }
    return _seen.length < limit;
  }

  /// How many distinct games this visitor has watched so far. Read only.
  int get viewed {
    canOpen();
    return _seen.length;
  }

  void record(String id) {
    if (!_valid(id) || !canOpen() || !_seen.add(id)) return;
    try {
      write(key, jsonEncode(_seen.toList()));
    } catch (_) {
      // Continue in memory when the browser denies persistence.
    }
  }
}
