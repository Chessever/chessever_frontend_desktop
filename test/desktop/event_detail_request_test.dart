import 'dart:async';
import 'dart:convert';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

const EventDetailsRequest _request = (
  slug: 'winter-open',
  section: EventSection.games,
  edition: '2026',
  tour: 'Open & Masters',
  round: 'r+1',
  coverage: 'board-prizes',
);

class _Attempt {
  _Attempt(this.request) {
    if (request case http.Abortable(:final abortTrigger?)) {
      abortTrigger.then((_) {
        if (response.isCompleted) return;
        aborted = true;
        response.completeError(http.RequestAbortedException(request.url));
      });
    }
  }

  final http.BaseRequest request;
  final response = Completer<http.StreamedResponse>();
  bool aborted = false;

  void reply(
    int status, {
    String body = '',
    Map<String, String> headers = const {},
  }) {
    response.complete(
      http.StreamedResponse(
        Stream.value(utf8.encode(body)),
        status,
        headers: headers,
        request: request,
      ),
    );
  }

  void succeed(String title) => reply(
    200,
    body: jsonEncode({
      'card': {'slug': _request.slug, 'title': title, 'state': 'live'},
      'sections': ['games'],
      'initialSection': 'games',
    }),
  );
}

class _Client extends http.BaseClient {
  final attempts = <_Attempt>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final attempt = _Attempt(request);
    attempts.add(attempt);
    return attempt.response.future;
  }
}

void _exercise(
  void Function(FakeAsync, List<_Attempt>, List<Object?>) check, {
  bool visitor = false,
}) {
  fakeAsync((clock) {
    final client = _Client();
    final outcomes = <Object?>[];
    DesktopEventsReader(client, visitor: () => visitor)
        .details(_request)
        .then<void>(
          (event) => outcomes.add(event?.card.title),
          onError: (Object error) => outcomes.add(error),
        );
    clock.flushMicrotasks();
    expect(client.attempts, hasLength(1));
    check(clock, client.attempts, outcomes);
    // A completed load must never schedule more work.
    final count = client.attempts.length;
    clock.elapse(const Duration(minutes: 1));
    expect(client.attempts, hasLength(count));
    expect(outcomes, hasLength(1));
  });
}

void main() {
  test('a quick response never starts a backup', () {
    _exercise((clock, attempts, outcomes) {
      attempts.single.succeed('Quick response');
      clock.flushMicrotasks();
      expect(outcomes.single, 'Quick response');
    });
  });

  for (final winner in [0, 1]) {
    test('either request can win after 12s (winner ${winner + 1})', () {
      _exercise((clock, attempts, outcomes) {
        clock.elapse(const Duration(milliseconds: 11999));
        expect(attempts, hasLength(1));
        clock.elapse(const Duration(milliseconds: 1));
        expect(attempts, hasLength(2));
        for (final attempt in attempts) {
          expect(attempt.aborted, isFalse);
          expect(attempt.request.method, 'GET');
          expect(attempt.request.url.path, '/api/events/detail');
          expect(attempt.request.url.queryParameters, {
            'slug': 'winter-open',
            'section': 'games',
            'edition': '2026',
            'tour': 'Open & Masters',
            'round': 'r+1',
            'tab': 'board-prizes',
          });
        }
        // Both requests stay in contention past the old 18s timeout.
        clock.elapse(const Duration(seconds: 32));
        expect(outcomes, isEmpty);
        expect(attempts, hasLength(2));
        attempts[winner].succeed('Late response');
        clock.flushMicrotasks();
        expect(outcomes.single, 'Late response');
        expect(attempts[1 - winner].aborted, isTrue);
      });
    });
  }

  test('a failed backup leaves the original request alive', () {
    _exercise((clock, attempts, outcomes) {
      clock.elapse(const Duration(seconds: 12));
      attempts.last.reply(503);
      clock.elapse(const Duration(seconds: 5));
      expect(outcomes, isEmpty);
      expect(attempts, hasLength(2));
      attempts.first.succeed('Recovered');
      clock.flushMicrotasks();
      expect(outcomes.single, 'Recovered');
    });
  });

  test('both attempts abort at the same 48s deadline', () {
    _exercise((clock, attempts, outcomes) {
      clock.elapse(const Duration(milliseconds: 47999));
      expect(outcomes, isEmpty);
      expect(attempts, hasLength(2));
      expect(attempts.any((a) => a.aborted), isFalse);
      clock.elapse(const Duration(milliseconds: 1));
      expect(outcomes.single, isA<TimeoutException>());
      expect(attempts.every((a) => a.aborted), isTrue);
    });
  });

  test('leaving the event aborts both active requests immediately', () {
    fakeAsync((clock) {
      final client = _Client();
      final cancelled = Completer<void>();
      Object? failure;
      DesktopEventsReader(client)
          .details(_request, cancelled: cancelled.future)
          .then<void>(
            (_) => fail('Unexpected success'),
            onError: (Object error) {
              failure = error;
            },
          );
      clock.elapse(const Duration(seconds: 13));
      expect(client.attempts, hasLength(2));
      cancelled.complete();
      clock.flushMicrotasks();
      expect(failure, isA<http.RequestAbortedException>());
      expect(client.attempts.every((a) => a.aborted), isTrue);
      expect(clock.nonPeriodicTimerCount, 0);
    });
  });

  for (final status in [408, 500, 502, 503, 504, 520, 522, 524, null]) {
    test('early ${status ?? "network error"} retries once after 400ms', () {
      _exercise((clock, attempts, outcomes) {
        if (status == null) {
          attempts.single.response.completeError(
            http.ClientException('offline'),
          );
        } else {
          attempts.single.reply(status);
        }
        clock.elapse(const Duration(milliseconds: 399));
        expect(attempts, hasLength(1));
        expect(outcomes, isEmpty);
        clock.elapse(const Duration(milliseconds: 1));
        expect(attempts, hasLength(2));
        attempts.last.succeed('Recovered');
        clock.flushMicrotasks();
        expect(outcomes.single, 'Recovered');
      });
    });
  }

  test('two transient failures stop without a third attempt', () {
    _exercise((clock, attempts, outcomes) {
      attempts.single.reply(502);
      clock.elapse(const Duration(milliseconds: 400));
      attempts.last.reply(503);
      clock.flushMicrotasks();
      expect(outcomes.single, isA<StateError>());
      expect(attempts, hasLength(2));
    });
  });

  for (final visitor in [false, true]) {
    test('details are marked for a visitor only ($visitor)', () {
      fakeAsync((clock) {
        final client = _Client();
        EventDetails? details;
        DesktopEventsReader(
          client,
          visitor: () => visitor,
        ).details(_request).then((value) => details = value);
        clock.flushMicrotasks();
        client.attempts.single.succeed('Read');
        clock.flushMicrotasks();
        expect(details!.forVisitor, visitor);
      });
    });
  }

  for (final status in [408, 500, 502, 503, 504, 520, 522, 524, null]) {
    test('visitor: early ${status ?? "network error"} retries after 1.5s', () {
      _exercise((clock, attempts, outcomes) {
        if (status == null) {
          attempts.single.response.completeError(
            http.ClientException('offline'),
          );
        } else {
          attempts.single.reply(status);
        }
        clock.elapse(const Duration(milliseconds: 1499));
        expect(attempts, hasLength(1));
        expect(outcomes, isEmpty);
        clock.elapse(const Duration(milliseconds: 1));
        expect(attempts, hasLength(2));
        attempts.last.succeed('Recovered');
        clock.flushMicrotasks();
        expect(outcomes.single, 'Recovered');
      }, visitor: true);
    });
  }

  test('visitor: a second failure waits 4s before the last attempt', () {
    _exercise((clock, attempts, outcomes) {
      attempts.single.reply(500);
      clock.elapse(const Duration(milliseconds: 1500));
      expect(attempts, hasLength(2));
      attempts.last.response.completeError(http.ClientException('offline'));
      clock.elapse(const Duration(milliseconds: 3999));
      expect(attempts, hasLength(2));
      expect(outcomes, isEmpty);
      clock.elapse(const Duration(milliseconds: 1));
      expect(attempts, hasLength(3));
      attempts.last.succeed('Third time');
      clock.flushMicrotasks();
      expect(outcomes.single, 'Third time');
    }, visitor: true);
  });

  test('visitor: three transient failures stop without a fourth attempt', () {
    _exercise((clock, attempts, outcomes) {
      attempts.single.reply(502);
      clock.elapse(const Duration(milliseconds: 1500));
      attempts.last.reply(503);
      clock.elapse(const Duration(seconds: 4));
      expect(attempts, hasLength(3));
      expect(outcomes, isEmpty);
      attempts.last.reply(500);
      clock.flushMicrotasks();
      expect(outcomes.single, isA<StateError>());
      expect(attempts, hasLength(3));
    }, visitor: true);
  });

  test(
    'visitor: a backup and the original both failing still earn a last try',
    () {
      _exercise((clock, attempts, outcomes) {
        clock.elapse(const Duration(seconds: 12));
        expect(attempts, hasLength(2));
        attempts.last.reply(503);
        clock.flushMicrotasks();
        attempts.first.reply(500);
        clock.elapse(const Duration(milliseconds: 3999));
        expect(attempts, hasLength(2));
        clock.elapse(const Duration(milliseconds: 1));
        expect(attempts, hasLength(3));
        attempts.last.succeed('Recovered late');
        clock.flushMicrotasks();
        expect(outcomes.single, 'Recovered late');
      }, visitor: true);
    },
  );

  for (final header in ['Retry-After', 'retry-after']) {
    test('no retry on 503 with $header', () {
      _exercise((clock, attempts, outcomes) {
        attempts.single.reply(503, headers: {header: '10'});
        clock.flushMicrotasks();
        expect(outcomes, hasLength(1));
        expect(outcomes.single, isA<StateError>());
      });
    });
  }

  for (final status in [403, 404, 429, 200]) {
    final label = switch (status) {
      200 => 'invalid JSON',
      _ => '$status',
    };
    test('no retry on $label', () {
      _exercise((clock, attempts, outcomes) {
        attempts.single.reply(status, body: '{');
        clock.flushMicrotasks();
        if (status == 404) {
          expect(outcomes.single, isNull);
        } else if (status == 200) {
          expect(outcomes.single, isA<FormatException>());
        } else {
          expect(outcomes.single, isA<StateError>());
        }
      });
    });
  }
}
