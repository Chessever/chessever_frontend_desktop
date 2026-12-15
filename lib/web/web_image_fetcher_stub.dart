import 'web_image_fetcher_types.dart';

/// Non-web stub: [WebImageCacheManager] is only wired in `web_boot.dart`, and
/// unit tests on the VM inject their own [WebImageFetcher].
Future<WebImageFetchResult> fetchWebImageBytes(
  String url, {
  Map<String, String>? headers,
  required Duration timeout,
  required WebImageAbortToken abortToken,
}) {
  throw UnsupportedError('fetchWebImageBytes is only available on web.');
}
