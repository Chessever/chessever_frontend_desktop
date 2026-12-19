import 'package:web/web.dart' as web;

const _key = 'chessever.visitor.gate.v1';
const _ttl = Duration(minutes: 15);

/// Only a catalog name from [allowed] and its creation time are stored.
void rememberPendingVisitorGate(String name, Set<String> allowed) {
  try {
    final storage = web.window.sessionStorage;
    if (!allowed.contains(name)) {
      storage.removeItem(_key);
      return;
    }
    storage.setItem(_key, '${DateTime.now().millisecondsSinceEpoch}:$name');
  } catch (_) {
    // Storage restrictions must never block sign-in.
  }
}

String? takePendingVisitorGate() {
  try {
    final storage = web.window.sessionStorage;
    final raw = storage.getItem(_key);
    if (raw == null) return null;
    storage.removeItem(_key);
    if (raw.length > 64) return null;
    if (raw.split(':') case [final timestamp, final name]) {
      final created = int.tryParse(timestamp, radix: 10);
      if (created == null) return null;
      final age = DateTime.now().millisecondsSinceEpoch - created;
      if (age >= 0 && age < _ttl.inMilliseconds) return name;
    }
  } catch (_) {
    // A hint that cannot be read once is simply dropped.
  }
  return null;
}
