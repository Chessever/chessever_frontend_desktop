@TestOn('browser')
library;

import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:web/web.dart' as web;

import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart'
    show openDesktopWebLocation;
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/providers/group_event_category.dart' as ge;
import 'package:chessever/web/web_url_sync.dart';

// Its own page: Chrome keeps 50 session-history entries per page.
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

  void category(ge.GroupEventCategory value) =>
      container.read(ge.selectedGroupCategoryProvider.notifier).state = value;

  test('Discovery › Tournaments pushes; category tabs still replace', () async {
    // A new entry drops any forward ones an earlier test left behind.
    history.pushState(null, '', '/');
    await WebUrlSync.start(container, viewport: () => const Size(393, 852));
    expect(path(), '/');
    final home = history.length;

    // A category tab refines Home in place.
    category(ge.GroupEventCategory.past);
    await flush();
    expect(path(), '/?tab=past');
    expect(history.length, home);
    category(ge.GroupEventCategory.forYou);
    await flush();
    expect(path(), '/');
    expect(history.length, home);

    // The phone's Discovery tile asks for its own entry.
    container.read(desktopWebPushNextLocationProvider.notifier).state = true;
    category(ge.GroupEventCategory.current);
    await flush();
    expect(path(), '/?tab=current');
    expect(history.length, home + 1);
    expect(container.read(desktopWebPushNextLocationProvider), isFalse);

    await traverse(() => history.back());
    expect(path(), '/');
    expect(
      container.read(ge.selectedGroupCategoryProvider),
      ge.GroupEventCategory.forYou,
    );
  });

  // Keep settings navigation outside the event suite's limited history.
  test(
    'referral and points tabs preserve Settings in browser history',
    () async {
      history.replaceState(null, '', '/app/settings');
      await WebUrlSync.start(container);
      for (final url in ['/app/referrals', '/referrals/year-end', '/app/points']) {
        expect(await openDesktopWebLocation(Uri.parse(url), container), isTrue);
        await flush();
        expect(path(), url);
      }
      await traverse(() => history.back());
      expect(path(), '/referrals/year-end');
      await traverse(() => history.back());
      expect(path(), '/app/referrals');
      await traverse(() => history.back());
      expect(path(), '/app/settings');
      await traverse(() => history.forward());
      expect(
        container.read(desktopTabsProvider).active?.kind,
        TabKind.referrals,
      );
    },
  );
}
