import 'dart:convert';

import 'package:chessever/web/premium_attribution.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const promo = 'chessever_web_promo_code';
  const partner = 'chessever_web_affiliate_attribution';
  const pending = 'chessever_pending_stripe_checkout';
  const captured = '2026-12-01T00:00:00.000Z';
  final now = DateTime.utc(2026, 12, 15);
  final data = <String, String>{};
  setUp(data.clear);
  PremiumAttribution read() => PremiumAttribution.fromStorage(
    read: (key) => data[key],
    write: (key, value) => data[key] = value,
    now: now,
  );
  const affiliate = {
    'affiliate_code': 'rook',
    'af_status': 'Non-organic',
    'captured_at': captured,
    'af_sub1': 'rook',
    'af_sub2': 'chess10',
    'campaign': 'Winter 26',
  };

  test('valid stored promo wins, unrelated data never enters checkout', () {
    data[promo] = jsonEncode({'code': 'Save_20', 'captured_at': captured});
    data[partner] = jsonEncode({
      ...affiliate,
      'landing_url': 'https://example.org/?token=secret',
      'return_to': 'other',
      'af_ad': ['invalid'],
      'pid': 'a' * 129,
      'c': 'https://example.org',
    });
    final attribution = read();
    expect(attribution.hasPromo, isTrue);
    expect(attribution.checkoutFields, {
      'promo_code': 'save_20',
      'affiliate_attribution': {...affiliate, 'af_sub2': 'save_20'},
    });
    expect(data.keys, unorderedEquals([promo, partner]));
  });

  test(
    'partner discount survives malformed promo and pending record is minimal',
    () {
      data[promo] = 'malformed';
      data[partner] = jsonEncode(affiliate);
      final attribution = read();
      expect(attribution.hasPromo, isTrue);
      expect(attribution.checkoutFields, {'affiliate_attribution': affiliate});
      attribution.rememberCheckout(tier: 1, interval: 'year', amount: 99.99);
      final record = jsonDecode(data[pending]!) as Map<String, dynamic>;
      expect(
        DateTime.parse(record.remove('created_at') as String).isUtc,
        isTrue,
      );
      expect(record, {
        'tier': 1,
        'interval': 'year',
        'amount': 99.99,
        'currency': 'USD',
        'affiliate_code': 'rook',
      });
    },
  );

  test('promo alone survives invalid partner, time and slug limits apply', () {
    data[partner] = jsonEncode({...affiliate, 'affiliate_code': 'a/b'});
    data[promo] = jsonEncode({'code': 'save', 'captured_at': captured});
    expect(read().checkoutFields, {'promo_code': 'save'});
    for (final stamp in [
      '2026-11-30T23:59:59Z',
      '2026-12-15T00:01:01Z',
      'invalid',
      null,
    ]) {
      data[partner] = jsonEncode({...affiliate, 'captured_at': stamp});
      data[promo] = jsonEncode({'code': 'save', 'captured_at': stamp});
      expect(read().checkoutFields, isEmpty);
    }
    for (final code in ['ab', 'a' * 49, 'promo&x', 42]) {
      data[promo] = jsonEncode({'code': code, 'captured_at': captured});
      expect(read().hasPromo, isFalse);
    }
  });

  test('empty or unavailable storage cannot block a checkout', () {
    final denied = PremiumAttribution.fromStorage(
      read: (_) => throw StateError('denied'),
      write: (_, _) => throw StateError('denied'),
      now: now,
    );
    for (final attribution in [const PremiumAttribution(), denied, read()]) {
      expect(attribution.checkoutFields, isEmpty);
      expect(attribution.hasPromo, isFalse);
      attribution.rememberCheckout(tier: 3, interval: 'month', amount: 4.49);
    }
    expect(jsonDecode(data[pending]!), isNot(contains('affiliate_code')));
  });
}
