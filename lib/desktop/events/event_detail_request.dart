import 'dart:async';

import 'package:http/http.dart' as http;

const eventDetailRetryDelay = Duration(seconds: 12);

/// One public GET, with at most one extra attempt. A slow first request
/// can still win even if the second request fails. Both share one deadline.
Future<http.Response> fetchEventDetail(
  http.Client client,
  Uri uri, {
  Future<void>? cancelled,
}) {
  final result = Completer<http.Response>();
  final abort = Completer<void>();
  late Timer backup;
  var attempts = 0;
  var pending = 0;

  Future<void> send() async {
    if (result.isCompleted) return;
    attempts++;
    pending++;
    try {
      final request = http.AbortableRequest(
        'GET',
        uri,
        abortTrigger: abort.future,
      );
      final response = await http.Response.fromStream(
        await client.send(request),
      );
      if (result.isCompleted) return;
      const temporary = {408, 500, 502, 503, 504, 520, 522, 524};
      if (!temporary.contains(response.statusCode) ||
          response.headers.keys.any(
            (name) => name.toLowerCase() == 'retry-after',
          )) {
        result.complete(response);
        return;
      }
      if (attempts == 2 && pending == 1) result.complete(response);
    } catch (error, stack) {
      if (result.isCompleted) return;
      if (error is! http.ClientException ||
          error is http.RequestAbortedException ||
          (attempts == 2 && pending == 1)) {
        result.completeError(error, stack);
        return;
      }
    } finally {
      pending--;
    }
    if (!result.isCompleted && attempts == 1) {
      backup.cancel();
      backup = Timer(const Duration(milliseconds: 400), send);
    }
  }

  backup = Timer(eventDetailRetryDelay, send);
  final deadline = Timer(const Duration(seconds: 48), () {
    if (!result.isCompleted) {
      result.completeError(TimeoutException('Event details timed out'));
    }
  });
  cancelled?.then((_) {
    if (!result.isCompleted) {
      result.completeError(http.RequestAbortedException(uri));
    }
  });
  unawaited(send());
  return result.future.whenComplete(() {
    backup.cancel();
    deadline.cancel();
    abort.complete();
  });
}
