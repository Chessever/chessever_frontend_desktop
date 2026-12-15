import 'package:web/web.dart' as web;

const _key = 'chessever.premium.plan.v1';
const _intervals = {'month', 'year', 'lifetime'};
const _ttl = Duration(minutes: 15);

void rememberPendingPremiumPlan(String interval) {
  if (!_intervals.contains(interval)) {
    clearPendingPremiumPlan();
    return;
  }
  try {
    web.window.sessionStorage.setItem(
      _key,
      '${DateTime.now().millisecondsSinceEpoch}:$interval',
    );
  } catch (_) {
    // Storage restrictions must never block sign-in.
  }
}

String? takePendingPremiumPlan() {
  try {
    final storage = web.window.sessionStorage;
    final raw = storage.getItem(_key);
    if (raw == null) return null;
    storage.removeItem(_key);
    if (raw.length > 32) return null;
    if (raw.split(':') case [final timestamp, final interval]) {
      final created = int.tryParse(timestamp, radix: 10);
      if (created == null || !_intervals.contains(interval)) return null;
      final age = DateTime.now().millisecondsSinceEpoch - created;
      if (age >= 0 && age < _ttl.inMilliseconds) return interval;
    }
  } catch (_) {
    // If a hint cannot be consumed once, use the default selection.
  }
  return null;
}

void clearPendingPremiumPlan() {
  try {
    web.window.sessionStorage.removeItem(_key);
  } catch (_) {
    // Private browsing can restrict session storage.
  }
}
