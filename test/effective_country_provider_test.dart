import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:country_picker/country_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('effectiveCountryProvider reactivity', () {
    test('reflects temp country immediately on change', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final tr = CountryService().findByCode('TR')!;
      final fr = CountryService().findByCode('FR')!;

      // Prime effective provider so it subscribes to temp + persisted.
      container.read(effectiveCountryProvider);

      container.read(temporaryCountryProvider.notifier).state = tr;
      expect(
        container.read(effectiveCountryProvider).valueOrNull?.countryCode,
        'TR',
      );

      container.read(temporaryCountryProvider.notifier).state = fr;
      expect(
        container.read(effectiveCountryProvider).valueOrNull?.countryCode,
        'FR',
      );
    });

  });
}
