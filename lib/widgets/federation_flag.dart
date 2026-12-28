import 'package:chessever/utils/country_utils.dart';
import 'package:chessever/widgets/raster_country_flag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_country_flags/flutter_country_flags.dart' as fcf;

class FederationFlag extends StatelessWidget {
  const FederationFlag({
    super.key,
    required this.federation,
    this.width,
    this.height,
    this.borderRadius,
  });

  /// Federation value from APIs.
  /// Can be ISO2 ("US"), FIDE alpha-3 ("USA"), or a country name ("Norway").
  final String? federation;
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;

  /// UK constituent countries that need special flag handling.
  /// Maps FIDE codes to flutter_country_flags Country enum.
  static const Map<String, fcf.Country> _ukSubdivisions = {
    'ENG': fcf.Country.england,
    'SCO': fcf.Country.scotland,
    'WLS': fcf.Country.wales,
  };

  @override
  Widget build(BuildContext context) {
    final raw = (federation ?? '').trim();
    final normalized = raw.toUpperCase();

    if (raw.isEmpty) {
      return _empty();
    }

    final lowerRaw = raw.toLowerCase();

    // '?' still means unknown/missing and should not show a placeholder.
    // Explicit FID/FIDE (and NON, no country) values are intentional identity
    // data and should render the bundled FIDE mark instead of disappearing.
    if (normalized == '?') {
      return _empty();
    }
    if (CountryUtils.isWithoutCountry(normalized)) {
      return _fideFlag();
    }

    // Handle UK subdivisions (England, Scotland, Wales) with their own flags.
    if (_ukSubdivisions.containsKey(normalized)) {
      return _ukSubdivisionFlag(context, normalized);
    }
    if (lowerRaw == 'england') return _ukSubdivisionFlag(context, 'ENG');
    if (lowerRaw == 'scotland') return _ukSubdivisionFlag(context, 'SCO');
    if (lowerRaw == 'wales') return _ukSubdivisionFlag(context, 'WLS');

    String? iso2;
    if (normalized.length == 2) {
      iso2 = normalized;
    } else if (normalized.length == 3) {
      iso2 = CountryUtils.toIso2Code(normalized);
    } else {
      // Country name (e.g. "Norway", "Austria") — use manual mapping first
      // (more reliable), then fall back to country_picker's name lookup.
      final manual = CountryUtils.countryNameToIso2(raw);
      iso2 = manual.isNotEmpty ? manual : CountryUtils.getCountryCode(raw);
    }

    if (iso2 == null || iso2.length != 2) {
      return _empty();
    }

    // The raster flag rounds its own corners: no clip per flag per frame.
    return RasterCountryFlag(
      iso2,
      width: width ?? 60,
      height: height ?? 40,
      borderRadius: borderRadius ?? BorderRadius.circular(3),
    );
  }

  Widget _ukSubdivisionFlag(BuildContext context, String fideCode) {
    final country = _ukSubdivisions[fideCode];
    if (country == null) return _empty();

    final radius = borderRadius ?? BorderRadius.circular(3);
    return ClipRRect(
      borderRadius: radius,
      child: fcf.FlutterCountryFlags(
        country: country,
        width: width,
        height: height,
      ),
    );
  }

  Widget _fideFlag() {
    final radius = borderRadius ?? BorderRadius.circular(3);
    final w = width ?? 60;
    final h = height ?? 40;
    return ClipRRect(
      borderRadius: radius,
      child: Image.asset(
        'assets/pngs/fide_logo.webp',
        width: width,
        height: height,
        cacheWidth: (w * 2).round().clamp(24, 160),
        cacheHeight: (h * 2).round().clamp(24, 160),
        // Logo is roughly square; contain avoids cropping it in the flag slot.
        fit: BoxFit.contain,
      ),
    );
  }

  Widget _empty() => const SizedBox.shrink();
}
