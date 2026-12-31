import 'package:chessever/desktop/share/share_poster.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/utils/country_utils.dart';
import 'package:chessever/widgets/raster_country_flag.dart';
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

  // FIDE sends NON for a player without a country, which became XX, and the
  // flag package draws a white box for a code it does not know.
  test('a player without a country gets the FIDE mark, never a white box', () {
    for (final code in ['FID', 'FIDE', 'NON', ' non ']) {
      expect(CountryUtils.isWithoutCountry(code), isTrue, reason: code);
      expect(sharePosterHasFlag(code), isTrue, reason: code);
      expect(CountryUtils.toFlagEmoji(code.trim()), isEmpty, reason: code);
    }
    for (final code in ['NOR', 'NO', 'none', '', '?', null]) {
      expect(CountryUtils.isWithoutCountry(code), isFalse, reason: code);
    }
    // The country is unknown: no flag and no mark.
    for (final code in ['none', 'NONE', '?', '']) {
      expect(sharePosterHasFlag(code), isFalse, reason: code);
    }
    for (final code in ['XX', 'xx', 'QQ', '']) {
      expect(RasterCountryFlag.exists(code), isFalse, reason: code);
    }
    expect(RasterCountryFlag.exists('NO'), isTrue);
  });

  test('every country in the player list has a flag, a name and a way back', () {
    // Federations of the live player list that had none of the three: 890
    // players, and Countrymen was empty for them.
    for (final code in const [
      'CUR', 'NCL', 'SOL', 'BIZ', 'COM', 'GRN', //
      'KIR', 'IVB', 'TGA', 'GRL', 'MHL',
    ]) {
      final iso2 = CountryUtils.toIso2Code(code);
      expect(RasterCountryFlag.exists(iso2), isTrue, reason: code);
      expect(CountryUtils.toFideCode(iso2), code);
      expect(CountryUtils.getCountryName(code), isNotEmpty, reason: code);
    }
  });
}
