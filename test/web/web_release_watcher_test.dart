import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/web/web_auto_update.dart';
import 'package:chessever/web/web_release_watcher.dart';

void main() {
  group('parseVersionJson', () {
    test('reads Flutter version.json as version+build', () {
      expect(
        WebReleaseWatcher.parseVersionJson(
          '{"app_name":"chessever","version":"22.19.0","build_number":"535",'
          '"package_name":"chessever"}',
        ),
        '22.19.0+535',
      );
    });

    test('rejects a challenge page and malformed bodies', () {
      expect(
        WebReleaseWatcher.parseVersionJson('<!DOCTYPE html><title>Just a'),
        isNull,
      );
      expect(WebReleaseWatcher.parseVersionJson('[]'), isNull);
      expect(WebReleaseWatcher.parseVersionJson('{"version":""}'), isNull);
    });
  });

  group('check', () {
    late List<String> newer;
    late int current;
    late String? body;
    late DateTime clock;
    late int fetches;

    WebReleaseWatcher watcher({String running = '22.19.0+535'}) {
      return WebReleaseWatcher(
        runningVersion: running,
        onNewerRelease: newer.add,
        onCurrent: () => current++,
        fetchVersionJson: () async {
          fetches++;
          return body;
        },
        now: () => clock,
      );
    }

    String versionJson(String version, String build) =>
        '{"version":"$version","build_number":"$build"}';

    setUp(() {
      newer = [];
      current = 0;
      body = null;
      clock = DateTime(2026, 10, 31, 12);
      fetches = 0;
    });

    test('reports a newer deploy, including a build-only bump', () async {
      body = versionJson('22.19.0', '536');
      await watcher().check();
      expect(newer, ['22.19.0+536']);
      expect(current, 0);
    });

    test('reports current for the same build and for a rollback', () async {
      final w = watcher();
      body = versionJson('22.19.0', '535');
      await w.check();
      body = versionJson('22.18.4', '534');
      await w.check();
      expect(newer, isEmpty);
      expect(current, 2);
    });

    test('a failed or unreadable fetch changes nothing', () async {
      final w = watcher();
      body = null;
      await w.check();
      body = '<!DOCTYPE html>';
      await w.check();
      expect(newer, isEmpty);
      expect(current, 0);
    });

    test('does not check without a compiled version', () async {
      body = versionJson('22.19.0', '536');
      await watcher(running: '').check();
      expect(fetches, 0);
    });

    test('focus checks are throttled, explicit checks are not', () async {
      final w = watcher();
      body = versionJson('22.19.0', '535');
      await w.checkIfStale();
      clock = clock.add(const Duration(seconds: 10));
      await w.checkIfStale();
      expect(fetches, 1);
      await w.check();
      expect(fetches, 2);
      clock = clock.add(WebReleaseWatcher.minFocusGap);
      await w.checkIfStale();
      expect(fetches, 3);
    });
  });

  test('a page reloads by itself only when nothing in it would be lost', () {
    WebOpenTab tab(
      TabKind kind,
      String address, {
      String id = 'a',
      bool fresh = false,
      bool changed = false,
    }) => (
      id: id,
      kind: kind,
      address: address,
      title: '',
      fresh: fresh,
      changed: changed,
    );
    bool safe(List<WebOpenTab> tabs) =>
        webReloadBlocker(WebPageWork(tabs: tabs)) == null;

    expect(safe([]), isTrue);
    expect(
      safe([
        tab(TabKind.eventDetail, '/events/norway-chess/players'),
        tab(TabKind.eventDetail, '/events/tata-steel'),
        tab(TabKind.sitePage, '/about'),
        tab(TabKind.events, '/events', fresh: true),
      ]),
      isTrue,
    );

    // Boards and games never come back as they were, whatever tab is shown.
    for (final (kind, address) in [
      (TabKind.board, '/games/abc'),
      (TabKind.board, '/analysis'),
      (TabKind.play, '/play'),
      (TabKind.boardEditor, '/analysis?editor=1'),
      (TabKind.openingExplorer, '/analysis?explorer=1'),
      (TabKind.databaseWorkspace, '/databases?source=local'),
      (TabKind.players, '/players'),
      (TabKind.sitePage, '/watch'),
      (TabKind.sitePage, '/gift'),
    ]) {
      expect(
        safe([
          tab(TabKind.eventDetail, '/events/tata-steel'),
          tab(kind, address, fresh: true),
        ]),
        isFalse,
        reason: address,
      );
    }
    // Two tabs of one event would come back as one.
    expect(
      safe([
        tab(TabKind.eventDetail, '/events/tata-steel'),
        tab(TabKind.eventDetail, '/events/tata-steel/players'),
      ]),
      isFalse,
    );
    // What the reader picked on these pages is not in their address.
    expect(safe([tab(TabKind.events, '/events')]), isFalse);
    expect(safe([tab(TabKind.rankings, '/chess-players')]), isFalse);
    expect(safe([tab(TabKind.news, '/news')]), isFalse);
    expect(
      safe([tab(TabKind.eventDetail, '/events/tata-steel', changed: true)]),
      isFalse,
    );

    for (final work in const [
      WebPageWork(boardOpen: true),
      WebPageWork(unsavedMoves: true),
      WebPageWork(engineGame: true),
      WebPageWork(floatingBoard: true),
      WebPageWork(streamPlaying: true),
      WebPageWork(dialogOpen: true),
      WebPageWork(typedText: true),
      WebPageWork(scrolledPage: true),
      WebPageWork(homeChanged: true),
      WebPageWork(jobRunning: true),
      WebPageWork(chatInUse: true),
      WebPageWork(accountStep: true),
      WebPageWork(unsavedFiles: true),
      WebPageWork(clickedBefore: true),
      WebPageWork(sending: true),
    ]) {
      expect(webReloadBlocker(work), isNotNull);
    }
  });

  test('the Update button names what it would throw away', () {
    WebOpenTab tab(String id, TabKind kind, String address) => (
      id: id,
      kind: kind,
      address: address,
      title: '',
      fresh: false,
      changed: false,
    );
    final event = tab('a', TabKind.eventDetail, '/events/tata-steel');
    final board = tab('b', TabKind.board, '/games/abc');

    // The board shown comes back by its address, one behind it does not.
    WebPageWork shown(String id) =>
        WebPageWork(tabs: [event, board], activeId: id, boardOpen: true);
    expect(webReloadLosses(shown('b')), isEmpty);
    expect(webReturningTabs(shown('b')), [event, board]);
    expect(webReloadLosses(shown('a')), hasLength(1));
    expect(webReturningTabs(shown('a')), [event]);

    for (final work in const [
      WebPageWork(unsavedMoves: true),
      WebPageWork(unsavedMoves: true, gameWithoutAddress: true),
      WebPageWork(gameWithoutAddress: true),
      WebPageWork(drawings: true),
      WebPageWork(editorPosition: true),
      WebPageWork(filesOnlyHere: true),
      WebPageWork(engineGame: true),
      WebPageWork(jobRunning: true),
      WebPageWork(sending: true),
      WebPageWork(accountStep: true),
    ]) {
      expect(webReloadLosses(work), hasLength(1));
    }
  });

  test(
    'the Update button waits a day unless a newer build is important',
    () async {
      final built = DateTime(2026, 12, 22);
      Future<bool> due(Duration age, {String? important}) async {
        final watcher = WebReleaseWatcher(
          runningVersion: '23.19.42+1166',
          builtAt: built,
          onNewerRelease: (_) {},
          onCurrent: () {},
          fetchVersionJson:
              () async =>
                  '{"version":"23.19.50","build_number":"1174"'
                  '${important == null ? '' : ',"important":"$important"'}}',
          now: () => built.add(age),
        );
        await watcher.check();
        return watcher.buttonDue;
      }

      expect(await due(const Duration(hours: 3)), isFalse);
      expect(await due(const Duration(hours: 25)), isTrue);
      const early = Duration(hours: 1);
      expect(await due(early, important: '23.19.45+1169'), isTrue);
      expect(await due(early, important: '23.19.42+1166'), isFalse);
    },
  );
}
