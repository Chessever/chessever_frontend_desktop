import 'package:chessever/desktop/services/billing/desktop_pricing_country_lock.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing_provider.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeLockStore extends DesktopPricingCountryLockStore {
  _FakeLockStore({this.locked});

  DesktopPricingCountryLock? locked;
  final List<String> saved = [];

  @override
  Future<DesktopPricingCountryLock?> load() async => locked;

  @override
  Future<void> save(String country) async {
    saved.add(country);
    locked = DesktopPricingCountryLock(
      country: country,
      lockedAt: DateTime.now(),
    );
  }
}

DesktopPricingCountryLock _lock(String country, {DateTime? at}) {
  return DesktopPricingCountryLock(
    country: country,
    lockedAt: at ?? DateTime.now(),
  );
}

void main() {
  test(
    'web uses the server quote and never substitutes a default price',
    () async {
      final quote = await resolveDesktopPricing(
        web: true,
        fetchApiBody:
            () async => {
              'currency': 'USD',
              'tier': 2,
              'monthlyAmount': 8.99,
              'annualAmount': 79.99,
            },
      );
      expect(quote.pricing.annualAmount, 79.99);
      await expectLater(
        resolveDesktopPricing(web: true, fetchApiBody: () async => {'tier': 1}),
        throwsStateError,
      );
    },
  );


  group('parsePricingCountryLock', () {
    test('round-trips a fresh lock and rejects the rest', () {
      final now = DateTime.now();
      final fresh = formatPricingCountryLock(_lock('TR', at: now));
      expect(parsePricingCountryLock(fresh, now: now)?.country, 'TR');

      final expired = formatPricingCountryLock(
        _lock('TR', at: now.subtract(pricingCountryLockTtl)),
      );
      expect(parsePricingCountryLock(expired, now: now), isNull);

      expect(parsePricingCountryLock(null), isNull);
      expect(parsePricingCountryLock(''), isNull);
      expect(parsePricingCountryLock('TR'), isNull);
      expect(parsePricingCountryLock('TR.notanumber'), isNull);
      expect(parsePricingCountryLock('XX.9999999999'), isNull);
    });
  });

  group('parsePricingApiBody', () {
    test('parses the site API shape', () {
      final resolved =
          parsePricingApiBody({
            'country': 'TR',
            'tier': 2,
            'currency': 'USD',
            'monthlyAmount': 8.99,
            'annualAmount': 79.99,
          })!;
      expect(resolved.pricing.tier, 2);
      expect(resolved.pricing.monthlyAmount, 8.99);
      expect(resolved.pricing.annualAmount, 79.99);
      expect(resolved.countryCode, 'TR');
      expect(resolved.currencyCode, 'USD');
      expect(resolved.isRemote, isTrue);
    });

    test('rejects an unknown tier and falls back per amount', () {
      expect(parsePricingApiBody({'tier': 9}), isNull);
      expect(parsePricingApiBody({}), isNull);

      final partial = parsePricingApiBody({'tier': 3})!;
      expect(partial.pricing.tier, 3);
      expect(partial.pricing.monthlyAmount, 4.49);
      expect(partial.pricing.annualAmount, 31.99);
      expect(partial.countryCode, isNull);
      expect(partial.currencyCode, 'USD');
    });
  });


  group('resolveDesktopPricing', () {
    test('a locked country wins without touching the network', () async {
      final store = _FakeLockStore(locked: _lock('TR'));
      final resolved = await resolveDesktopPricing(
        lockStore: store,
        fetchApiBody: () => throw StateError('must not be called'),
        fetchTraceBody: () => throw StateError('must not be called'),
      );
      expect(resolved.pricing.tier, 3);
      expect(resolved.countryCode, 'TR');
      expect(store.saved, isEmpty);
    });

    test('garbage everywhere resolves the tier 1 default', () async {
      final store = _FakeLockStore();
      final resolved = await resolveDesktopPricing(
        lockStore: store,
        fetchApiBody: () async => {'tier': 'nonsense'},
        fetchTraceBody: () async => 'no location here',
      );
      expect(resolved.pricing.tier, 1);
      expect(resolved.pricing.monthlyAmount, 10.99);
      expect(resolved.countryCode, isNull);
      expect(store.saved, isEmpty);
    });

  });
}
