import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'web_image_fetcher_types.dart';

/// Fetches image bytes directly via `window.fetch` -> `response.arrayBuffer()`
/// with an explicit `AbortController` timeout covering both response headers
/// and body transfer.
///
/// Going through `window.fetch` automatically uses `web/index.html`'s `/_img`
/// CORS relay and honors the browser's native HTTP cache (`cache: 'default'`),
/// without `http.BrowserClient`'s chunk-by-chunk stream copying or
/// `flutter_cache_manager`'s unbounded `MemoryCacheSystem` copies.
Future<WebImageFetchResult> fetchWebImageBytes(
  String url, {
  Map<String, String>? headers,
  required Duration timeout,
  required WebImageAbortToken abortToken,
}) async {
  if (abortToken.isAborted) {
    throw WebImageFetchException('Aborted before fetch', url: url, aborted: true);
  }

  final controller = web.AbortController();
  var timedOut = false;
  var callerAborted = false;

  abortToken.addListener(() {
    callerAborted = true;
    controller.abort();
  });

  final timer = Timer(timeout, () {
    timedOut = true;
    controller.abort();
  });

  try {
    final init = web.RequestInit(
      method: 'GET',
      credentials: 'same-origin',
      cache: 'default',
      redirect: 'follow',
      signal: controller.signal,
    );
    if (headers != null && headers.isNotEmpty) {
      final jsHeaders = web.Headers();
      for (final entry in headers.entries) {
        jsHeaders.set(entry.key, entry.value);
      }
      init.headers = jsHeaders;
    }

    final response = await web.window.fetch(url.toJS, init).toDart;
    final status = response.status;
    if (status < 200 || status >= 300) {
      throw WebImageFetchException(
        'HTTP $status',
        url: url,
        statusCode: status,
      );
    }

    final arrayBuffer = await response.arrayBuffer().toDart;
    final bytes = arrayBuffer.toDart.asUint8List();
    if (bytes.isEmpty) {
      throw WebImageFetchException('Empty image response', url: url, statusCode: status);
    }

    return WebImageFetchResult(
      bytes: bytes,
      validTill: _validTillFromCacheControl(response.headers.get('cache-control')),
      eTag: response.headers.get('etag'),
    );
  } on WebImageFetchException {
    rethrow;
  } catch (error) {
    if (timedOut) {
      throw WebImageFetchException(
        'Timed out after ${timeout.inMilliseconds} ms',
        url: url,
        timedOut: true,
      );
    }
    if (callerAborted || abortToken.isAborted) {
      throw WebImageFetchException('Aborted', url: url, aborted: true);
    }
    throw WebImageFetchException('$error', url: url);
  } finally {
    timer.cancel();
  }
}

DateTime _validTillFromCacheControl(String? header) {
  var ttl = const Duration(days: 7);
  if (header != null && header.isNotEmpty) {
    for (final part in header.split(',')) {
      final token = part.trim().toLowerCase();
      if (token == 'no-cache' || token == 'no-store') {
        ttl = Duration.zero;
        break;
      }
      if (token.startsWith('max-age=')) {
        final seconds = int.tryParse(token.substring('max-age='.length));
        if (seconds != null && seconds >= 0) {
          ttl = Duration(seconds: seconds);
        }
      }
    }
  }
  return DateTime.now().add(ttl);
}
