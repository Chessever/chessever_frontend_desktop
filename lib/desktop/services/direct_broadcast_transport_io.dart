import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'direct_broadcast_transport.dart';

DirectBroadcastTransport createTransport() => _IoDirectBroadcastTransport();

class _IoDirectBroadcastTransport implements DirectBroadcastTransport {
  @override
  Future<DirectBroadcastStreamConnection> open(
    Uri uri, {
    Duration connectTimeout = const Duration(seconds: 6),
  }) async {
    final client = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = connectTimeout;
    try {
      final request = await client.getUrl(uri).timeout(connectTimeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/x-ndjson');
      final response = await request.close().timeout(connectTimeout);
      if (response.statusCode != HttpStatus.ok) {
        final retryAfter = parseRetryAfterSeconds(
          response.headers.value(HttpHeaders.retryAfterHeader),
        );
        try {
          await response.drain<void>().timeout(const Duration(seconds: 1));
        } catch (_) {}
        client.close(force: true);
        throw DirectBroadcastHttpException(
          response.statusCode,
          retryAfterSeconds: retryAfter,
        );
      }
      return _IoStreamConnection(client: client, response: response);
    } catch (_) {
      client.close(force: true);
      rethrow;
    }
  }

  @override
  Future<bool> postViewport(
    Uri uri, {
    required String streamId,
    required String? boards,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.postUrl(uri).timeout(timeout);
      request.headers.contentType = ContentType.json;
      final payload = utf8.encode(
        jsonEncode(<String, Object?>{'streamId': streamId, 'boards': boards}),
      );
      request.contentLength = payload.length;
      request.add(payload);
      final response = await request.close().timeout(timeout);
      await response.drain<void>().timeout(timeout);
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }
}

class _IoStreamConnection implements DirectBroadcastStreamConnection {
  _IoStreamConnection({required this.client, required this.response}) {
    _lines = decodeDirectBroadcastLines(response);
  }

  final HttpClient client;
  final HttpClientResponse response;
  late final Stream<String> _lines;
  bool _closed = false;

  @override
  Stream<String> get lines => _lines;

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    client.close(force: true);
  }
}
