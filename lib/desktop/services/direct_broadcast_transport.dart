import 'dart:async';
import 'dart:convert';

import 'direct_broadcast_transport_stub.dart'
    if (dart.library.js_interop) 'direct_broadcast_transport_web.dart'
    if (dart.library.io) 'direct_broadcast_transport_io.dart'
    as impl;

/// Non-2xx response from the direct broadcast streaming endpoint.
class DirectBroadcastHttpException implements Exception {
  const DirectBroadcastHttpException(
    this.statusCode, {
    this.retryAfterSeconds,
    this.message,
  });

  final int statusCode;
  final int? retryAfterSeconds;
  final String? message;

  @override
  String toString() =>
      'DirectBroadcastHttpException($statusCode'
      '${retryAfterSeconds == null ? '' : ', retryAfter: ${retryAfterSeconds}s'}'
      '${message == null ? '' : ': $message'})';
}

/// An open streaming NDJSON connection.
abstract interface class DirectBroadcastStreamConnection {
  /// Complete UTF-8 decoded lines emitted as soon as each newline arrives.
  Stream<String> get lines;

  /// Closes the underlying stream idempotently.
  Future<void> close();
}

/// Platform transport for `GET /api/stream/round/<id>` and `POST /viewport`.
abstract interface class DirectBroadcastTransport {
  Future<DirectBroadcastStreamConnection> open(
    Uri uri, {
    Duration connectTimeout = const Duration(seconds: 6),
  });

  Future<bool> postViewport(
    Uri uri, {
    required String streamId,
    required String? boards,
    Duration timeout = const Duration(seconds: 5),
  });
}

DirectBroadcastTransport createDirectBroadcastTransport() =>
    impl.createTransport();

/// Streaming UTF-8 + newline decoder that tolerates chunks split inside a line
/// or inside a multi-byte UTF-8 sequence.
Stream<String> decodeDirectBroadcastLines(Stream<List<int>> byteChunks) {
  return byteChunks
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter());
}

/// Parses a `Retry-After` integer-seconds header defensively.
int? parseRetryAfterSeconds(String? raw) {
  final trimmed = raw?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  final seconds = int.tryParse(trimmed);
  if (seconds == null || seconds < 0) return null;
  return seconds;
}
