import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'direct_broadcast_transport.dart';

DirectBroadcastTransport createTransport() => _WebDirectBroadcastTransport();

class _WebDirectBroadcastTransport implements DirectBroadcastTransport {
  @override
  Future<DirectBroadcastStreamConnection> open(
    Uri uri, {
    Duration connectTimeout = const Duration(seconds: 6),
  }) async {
    final abort = web.AbortController();
    final timer = Timer(connectTimeout, () => abort.abort());
    final web.Response response;
    try {
      // No custom headers: keep GET a CORS simple request (zero preflight).
      response =
          await web.window
              .fetch(
                uri.toString().toJS,
                web.RequestInit(
                  method: 'GET',
                  mode: 'cors',
                  credentials: 'omit',
                  cache: 'no-store',
                  signal: abort.signal,
                ),
              )
              .toDart;
    } finally {
      timer.cancel();
    }

    if (!response.ok) {
      int? retryAfter;
      try {
        // Retry-After is not in Access-Control-Expose-Headers yet; tolerate null.
        retryAfter = parseRetryAfterSeconds(response.headers.get('retry-after'));
      } catch (_) {}
      try {
        await response.body?.cancel().toDart;
      } catch (_) {}
      abort.abort();
      throw DirectBroadcastHttpException(
        response.status,
        retryAfterSeconds: retryAfter,
      );
    }

    final body = response.body;
    if (body == null) {
      abort.abort();
      throw const DirectBroadcastHttpException(
        502,
        message: 'Empty streaming response body',
      );
    }

    final reader = body.getReader() as web.ReadableStreamDefaultReader;
    return _WebStreamConnection(abort: abort, reader: reader);
  }

  @override
  Future<bool> postViewport(
    Uri uri, {
    required String streamId,
    required String? boards,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final abort = web.AbortController();
    final timer = Timer(timeout, () => abort.abort());
    try {
      final headers = web.Headers()
        ..set('Content-Type', 'application/json');
      final response =
          await web.window
              .fetch(
                uri.toString().toJS,
                web.RequestInit(
                  method: 'POST',
                  mode: 'cors',
                  credentials: 'omit',
                  cache: 'no-store',
                  headers: headers,
                  body: jsonEncode(<String, Object?>{
                    'streamId': streamId,
                    'boards': boards,
                  }).toJS,
                  signal: abort.signal,
                ),
              )
              .toDart;
      try {
        await response.body?.cancel().toDart;
      } catch (_) {}
      return response.ok;
    } catch (_) {
      return false;
    } finally {
      timer.cancel();
    }
  }
}

class _WebStreamConnection implements DirectBroadcastStreamConnection {
  _WebStreamConnection({required this.abort, required this.reader}) {
    _bytes = StreamController<List<int>>(
      onCancel: () {
        unawaited(close());
      },
    );
    _lines = decodeDirectBroadcastLines(_bytes.stream);
    unawaited(_pump());
  }

  final web.AbortController abort;
  final web.ReadableStreamDefaultReader reader;
  late final StreamController<List<int>> _bytes;
  late final Stream<String> _lines;
  bool _closed = false;

  @override
  Stream<String> get lines => _lines;

  Future<void> _pump() async {
    try {
      while (!_closed) {
        final result = await reader.read().toDart;
        if (_closed || result.done) break;
        final value = result.value;
        if (value == null) continue;
        final Uint8List chunk = (value as JSUint8Array).toDart;
        if (chunk.isNotEmpty && !_bytes.isClosed) {
          _bytes.add(chunk);
        }
      }
    } catch (error, stackTrace) {
      if (!_closed && !_bytes.isClosed) {
        _bytes.addError(error, stackTrace);
      }
    } finally {
      await close();
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      abort.abort();
    } catch (_) {}
    try {
      await reader.cancel().toDart;
    } catch (_) {}
    if (!_bytes.isClosed) {
      await _bytes.close();
    }
  }
}
