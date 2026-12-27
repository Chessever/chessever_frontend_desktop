@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:web/web.dart' as web;

import 'package:chessever/desktop/auth/desktop_guest_gate.dart';
import 'package:chessever/desktop/rankings/rankings_frame_web.dart';
import 'package:chessever/desktop/state/community_likes_providers.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/web/web_url_sync.dart';

/// The global search owns a Back entry over the page it covers: Back closes
/// it and stays on that page, and a result it opens takes the entry over.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;
  final history = web.window.history;
  String path() => web.window.location.pathname + web.window.location.search;
  Future<void> flush() => Future<void>.delayed(Duration.zero);

  setUp(() {
    final initialUrl = web.window.location.href;
    final initialState = history.state;
    final base = web.document.createElement('base') as web.HTMLBaseElement;
    base.href = Uri.parse(initialUrl).resolve('/').toString();
    web.document.head!.prepend(base);
    container = ProviderContainer();
    addTearDown(() {
      WebUrlSync.stop();
      container.dispose();
      base.remove();
      history.replaceState(initialState, '', initialUrl);
    });
  });

  Future<void> traverse(void Function() navigate) async {
    final pop = web.window.onPopState.first;
    navigate();
    await pop.timeout(const Duration(seconds: 4));
    await flush();
  }

  Future<void> openLikes() async {
    container.read(desktopTabsProvider.notifier).open(TabKind.likes);
    await flush();
    container.read(communityLikesSectionProvider.notifier).state =
        CommunityLikesSection.players;
    await flush();
    expect(path(), '/app/likes/week?view=players');
  }

  test('taps reach the rankings frame only after the last menu closes', () {
    final depth = DesktopGuestGateObserver.instance.modalDepth;
    final initial = depth.value;
    final frame = web.HTMLIFrameElement();
    frame.style.cssText = 'position:fixed;inset:0;z-index:2147483647';
    web.document.body!.append(frame);
    depth.value = 2;
    final unbind = bindRankingsFrameInput(frame);
    addTearDown(() {
      unbind();
      depth.value = initial;
      frame.remove();
    });

    bool hitsFrame() => web.document.elementFromPoint(10, 10) == frame;
    expect(hitsFrame(), isFalse);
    depth.value = 1;
    expect(hitsFrame(), isFalse);
    depth.value = 0;
    expect(hitsFrame(), isTrue);
    depth.value = 1;
    expect(hitsFrame(), isFalse);
  });

  test('Back closes the search and stays on the page beneath', () async {
    history.replaceState(null, '', '/collections');
    await WebUrlSync.start(container);
    await openLikes();

    var closed = 0;
    void close() => closed++;
    WebUrlSync.openOverlay(close);
    expect(path(), '/app/likes/week?view=players');

    await traverse(() => history.back());
    expect(closed, 1);
    expect(path(), '/app/likes/week?view=players');
    expect(container.read(desktopTabsProvider).active?.kind, TabKind.likes);
    WebUrlSync.closeOverlay(close);

    // The next Back leaves the page as before.
    await traverse(() => history.back());
    expect(path(), '/collections');
  });

  test('a search closed by itself drops its entry', () async {
    history.replaceState(null, '', '/collections');
    await WebUrlSync.start(container);
    await openLikes();
    void close() {}
    WebUrlSync.openOverlay(close);
    final pop = web.window.onPopState.first;
    WebUrlSync.closeOverlay(close);
    await pop.timeout(const Duration(seconds: 4));
    await flush();
    expect(path(), '/app/likes/week?view=players');
    expect(container.read(desktopTabsProvider).active?.kind, TabKind.likes);
    await traverse(() => history.back());
    expect(path(), '/collections');
  });

  test('a result opened from the search takes its entry over', () async {
    history.replaceState(null, '', '/collections');
    await WebUrlSync.start(container);
    var closed = 0;
    void close() => closed++;
    WebUrlSync.openOverlay(close);
    // The palette pops itself, then opens the result.
    WebUrlSync.closeOverlay(close);
    await openLikes();
    // Wait past the deferred drop of a closed overlay's entry.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(path(), '/app/likes/week?view=players');
    // One Back returns to the page the search covered: no entry is left.
    await traverse(() => history.back());
    expect(path(), '/collections');
    expect(closed, 0);
  });

  test('a page change while the search is open closes it', () async {
    history.replaceState(null, '', '/collections');
    await WebUrlSync.start(container);
    var closed = 0;
    void close() => closed++;
    WebUrlSync.openOverlay(close);
    await openLikes();
    expect(closed, 1);
    WebUrlSync.closeOverlay(close);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(path(), '/app/likes/week?view=players');
    await traverse(() => history.back());
    expect(path(), '/collections');
  });
}
