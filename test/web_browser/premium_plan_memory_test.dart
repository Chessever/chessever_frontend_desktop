@TestOn('browser')
library;

import 'package:chessever/web/premium_plan_memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

void main() {
  const key = 'chessever.premium.plan.v1';
  final storage = web.window.sessionStorage;
  setUp(() {
    final previous = storage.getItem(key);
    storage.removeItem(key);
    addTearDown(() {
      storage.removeItem(key);
      if (previous != null) storage.setItem(key, previous);
    });
  });

  test('OAuth return restores each selected plan at most once', () {
    for (final plan in ['month', 'year', 'lifetime']) {
      rememberPendingPremiumPlan(plan);
      expect(storage.getItem(key), matches(RegExp('^[0-9]+:$plan\$')));
      expect(takePendingPremiumPlan(), plan);
      expect(takePendingPremiumPlan(), isNull);
    }
  });

  test('cancellation or invalid selection discards the previous plan', () {
    rememberPendingPremiumPlan('year');
    clearPendingPremiumPlan();
    expect(takePendingPremiumPlan(), isNull);
    rememberPendingPremiumPlan('month');
    rememberPendingPremiumPlan('annual');
    expect(storage.getItem(key), isNull);
  });

  test('malformed, future and stale hints are discarded', () {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final invalid in [
      'invalid',
      '0:year',
      '$now:week',
      '$now:month:year',
      '${now + 60000}:month',
      '${now - const Duration(minutes: 15).inMilliseconds}:lifetime',
    ]) {
      storage.setItem(key, invalid);
      expect(takePendingPremiumPlan(), isNull);
      expect(storage.getItem(key), isNull);
    }
  });
}
