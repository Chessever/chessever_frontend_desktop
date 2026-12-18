import 'dart:async';

import 'package:http/http.dart' as http;

const eventDetailRetryDelay = Duration(seconds: 12);

/// The wait before the one extra attempt after a temporary failure, for
/// signed-in readers and the native app.
const eventDetailDefaultBackoff = [Duration(milliseconds: 400)];

/// Waits before the second and third attempt after a temporary failure, for
/// web visitors. The event API often recovers within seconds, so a visitor
/// should rarely see a failure that a short pause would have fixed.
const eventDetailBackoff = [Duration(milliseconds: 1500), Duration(seconds: 4)];

/// One public GET, with one extra attempt per [backoff] entry. A request
/// still waiting after [eventDetailRetryDelay] gets a parallel backup, and a
/// slow request can still win even if another fails. Every attempt shares
/// one deadline.
Future<http.Response> fetchEventDetail(
  http.Client client,
  Uri uri, {
  Future<void>? cancelled,
  List<Duration> backoff = eventDetailDefaultBackoff,
}) {
  final result = Completer<http.Response>();
  final abort = Completer<void>();
  late Timer backup;
  final maxAttempts = backoff.length + 1;
  var attempts = 0;
  var pending = 0;
  // The last temporary failure, reported if no attempt succeeds.
  http.Response? failedResponse;
  ({Object error, StackTrace stack})? failedError;

  void giveUp() {
    if (failedResponse case final response?) {
      result.complete(response);
    } else if (failedError case final failure?) {
      result.completeError(failure.error, failure.stack);
    }
  }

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
      failedResponse = response;
      failedError = null;
    } catch (error, stack) {
      if (result.isCompleted) return;
      if (error is! http.ClientException ||
          error is http.RequestAbortedException) {
        result.completeError(error, stack);
        return;
      }
      failedResponse = null;
      failedError = (error: error, stack: stack);
    } finally {
      pending--;
    }
    // Another attempt is still in flight and may yet succeed.
    if (result.isCompleted || pending > 0) return;
    if (attempts >= maxAttempts) {
      giveUp();
      return;
    }
    backup.cancel();
    backup = Timer(backoff[attempts - 1], send);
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
