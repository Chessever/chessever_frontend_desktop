import 'package:chessever/web/web_analytics_identity.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/web/web_analytics_navigation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only signed-in UUIDs map to stable web pseudonyms', () {
    const id = '12345678-1234-4123-8123-123456789abc';
    const expected =
        '1700e6f5e3c0f0e6f8cc191a241d9b3cbc863c44a8c6486c6569055fbeee97c5';
    expect(webAnalyticsId(id, anonymous: false), expected);
    expect(webAnalyticsId(id.toUpperCase(), anonymous: false), expected);
    expect(webAnalyticsId(id, anonymous: true), isNull);
    for (final invalid in [null, '', 'test@example.org', 'guest']) {
      expect(webAnalyticsId(invalid, anonymous: false), isNull);
    }
    syncWebAnalyticsAccount(id, anonymous: false);
    syncWebAnalyticsAccount(null, anonymous: true);
  });

  test(
    'only accounts created during a completed sign-in count as registrations',
    () {
      final hits = <WebEvent>[];
      WebEvent.debugSink = (event, _) => hits.add(event);
      addTearDown(() => WebEvent.debugSink = null);
      final start = DateTime.utc(2026, 1, 1);
      for (final offset in [-1, 2, 11, null]) {
        trackWebAccountResult(
          started: start,
          completed: start.add(const Duration(seconds: 10)),
          created: offset == null ? null : start.add(Duration(seconds: offset)),
        );
      }
      expect(hits, [
        WebEvent.login,
        WebEvent.signUp,
        WebEvent.login,
        WebEvent.login,
      ]);
    },
  );

  test('native transport needs neither browser globals nor Firebase', () {
    for (final event in WebEvent.values) {
      event.track(WebPlacement.shell);
    }
    expect(
      WebEvent.values.map((e) => e.label).toSet(),
      hasLength(WebEvent.values.length),
    );
  });

  test('only fixed view instructions leave the navigation state', () {
    final calls = <String>[];
    final navigation = WebAnalyticsNavigation(
      send: (name, mode) {
        expect(name, 'page_view');
        calls.add(mode);
      },
    );
    const game = (game: 'private', selection: null);
    navigation
      ..record(tab: 'home', board: null)
      ..record(tab: 'home', board: null)
      ..record(tab: 'game', board: game)
      ..record(tab: 'game', board: game)
      ..record(tab: 'game', board: (game: 'next', selection: null))
      ..record(tab: 'game', board: game)
      ..record(tab: 'other', board: game)
      ..record(tab: 'other', board: null, silent: true)
      ..reset()
      ..record(tab: 'home', board: null);
    expect(calls, [
      'sync',
      'navigate',
      'new',
      'sync',
      'new',
      'new',
      'new',
      'sync',
      'sync',
    ]);
  });
}
