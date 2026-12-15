import 'dart:typed_data';

/// Cooperative cancellation signal passed to a browser image fetch.
///
/// Triggers aborting the underlying `AbortController` if a scrolled-past image
/// widget unmounts before the response arrives.
class WebImageAbortToken {
  bool _aborted = false;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isAborted => _aborted;

  void addListener(void Function() listener) {
    if (_aborted) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void abort() {
    if (_aborted) return;
    _aborted = true;
    final listeners = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in listeners) {
      listener();
    }
  }
}

/// Decoded payload returned by a single browser image fetch.
class WebImageFetchResult {
  const WebImageFetchResult({
    required this.bytes,
    required this.validTill,
    this.eTag,
  });

  final Uint8List bytes;
  final DateTime validTill;
  final String? eTag;
}

/// Failure thrown when a web image request fails, returns a non-2xx status,
/// times out, or is aborted.
class WebImageFetchException implements Exception {
  const WebImageFetchException(
    this.message, {
    required this.url,
    this.statusCode,
    this.timedOut = false,
    this.aborted = false,
  });

  final String message;
  final String url;
  final int? statusCode;
  final bool timedOut;
  final bool aborted;

  @override
  String toString() => 'WebImageFetchException($url): $message';
}

typedef WebImageFetcher =
    Future<WebImageFetchResult> Function(
      String url, {
      Map<String, String>? headers,
      required Duration timeout,
      required WebImageAbortToken abortToken,
    });
