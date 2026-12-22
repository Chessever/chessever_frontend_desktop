import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

import 'package:chessever/web/web_mount.dart';

/// One store's public average and how many people rated the app there.
typedef StoreRating = ({double score, int? count});
typedef StoreRatings = ({StoreRating? ios, StoreRating? android});

/// The US storefront ratings that `web_worker/app_ratings.js` reads about once
/// a day. Never write a score or a count into the app: a store that is not
/// answering has no rating here, and the surface leaves it out.
final storeRatingsProvider = FutureProvider<StoreRatings>((ref) async {
  final client = http.Client();
  ref.onDispose(client.close);
  try {
    return await fetchStoreRatings(client);
  } catch (_) {
    return (ios: null, android: null);
  }
});

@visibleForTesting
Future<StoreRatings> fetchStoreRatings(http.Client client) async {
  const path = '/_rankings/app-ratings';
  final response = await client
      .get(
        kIsWeb
            ? Uri.base.resolve(webBrowserPath(path, webMountPath))
            : Uri.https('chessever.com', path),
        headers: const {'accept': 'application/json'},
      )
      .timeout(const Duration(seconds: 5));
  if (response.statusCode != 200) return (ios: null, android: null);
  final data = jsonDecode(response.body);
  if (data is! Map) return (ios: null, android: null);
  StoreRating? rating(String store) {
    final score = data[store];
    final count = data['${store}Count'];
    if (score is! num || score < 1 || score > 5) return null;
    return (
      score: score.toDouble(),
      count: count is int && count > 0 ? count : null,
    );
  }

  return (ios: rating('ios'), android: rating('android'));
}
