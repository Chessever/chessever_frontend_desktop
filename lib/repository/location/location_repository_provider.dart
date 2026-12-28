import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

final locationRepositoryProvider = AutoDisposeProvider<LocationRepository>((
  ref,
) {
  return LocationRepository();
});

// Location Repository
class LocationRepository {
  Future<String> getCountryCode() async {
    // A browser's language says little about where its reader is: many set
    // English (United States) all over the world. The site's own edge knows.
    if (kIsWeb) {
      final country = await _countryOfVisit();
      if (country != null) return country;
    }

    // Use device locale for instant country detection (no network call)
    final locale = ui.PlatformDispatcher.instance.locale;
    final countryCode = locale.countryCode;

    if (countryCode != null && countryCode.isNotEmpty) {
      return countryCode;
    }

    // Fallback to US if locale has no country
    return 'US';
  }

  static Future<String?> _countryOfVisit() async {
    try {
      final response = await http
          .get(Uri.base.resolve('/cdn-cgi/trace'))
          .timeout(const Duration(seconds: 3));
      return response.statusCode == 200 ? countryOfTrace(response.body) : null;
    } catch (_) {
      return null;
    }
  }
}

/// The country in Cloudflare's description of a visit, or null when it does
/// not know: `XX`, and `T1` for the Tor network.
@visibleForTesting
String? countryOfTrace(String trace) {
  for (final line in const LineSplitter().convert(trace)) {
    if (!line.startsWith('loc=')) continue;
    final code = line.substring(4).trim().toUpperCase();
    return RegExp(r'^[A-Z]{2}$').hasMatch(code) && code != 'XX' ? code : null;
  }
  return null;
}
