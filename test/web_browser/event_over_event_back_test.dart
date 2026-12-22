@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:web/web.dart' as web;

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/web/web_url_sync.dart';

// Its own file: Chrome keeps 50 history entries per page, and
// event_workspace_back_test.dart already uses most of them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String path() => web.window.location.pathname + web.window.location.search;
  Future<void> flush() => Future<void>.delayed(Duration.zero);

  test('header Back from a second event returns to the first', () async {
    final history = web.window.history;
    final initialUrl = web.window.location.href;
    final initialState = history.state;
    final base = web.document.createElement('base') as web.HTMLBaseElement;
    base.href = Uri.parse(initialUrl).resolve('/').toString();
    web.document.head!.prepend(base);
    final container = ProviderContainer();
    addTearDown(() {
      WebUrlSync.stop();
      container.dispose();
      base.remove();
      history.replaceState(initialState, '', initialUrl);
    });

    history.replaceState(null, '', '/home');
    await WebUrlSync.start(container);
    const first = '/events/open/games';
    await openDesktopWebLocation(Uri.parse(first), container);
    await flush();
    expect(path(), first);

    // A second event opens in the same tab, which still holds the first
    // event's address while the second one resolves.
    final id =
        container
            .read(desktopTabsProvider.notifier)
            .navigateActive(TabKind.eventDetail)!;
    container.read(eventLocationByTabProvider.notifier).state = {
      id: parseEventLocation(Uri.parse(first))!,
    };
    container.read(eventPreviewByTabProvider.notifier).state = {
      id: (
        card: const EventCardData.preview(
          slug: '',
          title: 'Cup',
          state: 'live',
        ),
        opening: (
          from: first,
          groupId: 'cup',
          tourHint: null,
          section: EventSection.games,
          round: null,
        ),
        primaryTour: null,
      ),
    };
    await flush();
    expect(path(), '/broadcast/cup/cup');

    const second = '/events/cup/games';
    container.read(eventCanonicalizationProvider.notifier).state = (
      tabId: id,
      from: '/broadcast/cup/cup',
      to: second,
    );
    container.read(eventLocationByTabProvider.notifier).state = {
      id: parseEventLocation(Uri.parse(second))!,
    };
    container.read(eventPreviewByTabProvider.notifier).state = const {};
    await flush();
    expect(path(), second);

    final pop = web.window.onPopState.first;
    expect(WebUrlSync.goBackFromWorkspace(), isTrue);
    await pop.timeout(const Duration(seconds: 4));
    await flush();
    expect(path(), first);
  });

  test('two editions in one tab each keep their own Back step', () async {
    final history = web.window.history;
    final initialUrl = web.window.location.href;
    final initialState = history.state;
    final base = web.document.createElement('base') as web.HTMLBaseElement;
    base.href = Uri.parse(initialUrl).resolve('/').toString();
    web.document.head!.prepend(base);
    final container = ProviderContainer();
    addTearDown(() {
      WebUrlSync.stop();
      container.dispose();
      base.remove();
      history.replaceState(initialState, '', initialUrl);
    });
    history.replaceState(null, '', '/home');
    await WebUrlSync.start(container);
    const current = '/events/open/games?edition=2025';
    const older = '/events/open/games?edition=2024';
    await openDesktopWebLocation(Uri.parse(current), container);
    await flush();
    await openDesktopWebLocation(Uri.parse(older), container);
    await flush();
    expect(path(), older);

    final pop = web.window.onPopState.first;
    expect(WebUrlSync.goBackFromWorkspace(), isTrue);
    await pop.timeout(const Duration(seconds: 4));
    await flush();
    await flush();
    expect(path(), current);
  });
}
