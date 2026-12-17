@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:web/web.dart' as web;

import 'package:chessever/desktop/services/collections_reader.dart'
    show collectionsReaderProvider;
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/web/web_url_sync.dart';

import '../desktop/support/collections_fakes.dart'
    show FakeCollectionsReader, premiumBook;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('rewarded overlay owns its hash until the ad closes', () async {
    final history = web.window.history;
    final location = web.window.location;
    final initialUrl = location.href;
    final initialState = history.state;
    final base = web.document.createElement('base') as web.HTMLBaseElement;
    base.href = Uri.parse(initialUrl).resolve('/').toString();
    web.document.head!.prepend(base);

    final reader = FakeCollectionsReader();
    final container = ProviderContainer(
      overrides: [collectionsReaderProvider.overrideWithValue(reader)],
    );
    addTearDown(() {
      WebUrlSync.stop();
      container.dispose();
      base.remove();
      history.replaceState(initialState, '', initialUrl);
    });

    Future<void> traverse(void Function() navigate) async {
      final pop = web.window.onPopState.first;
      navigate();
      await pop.timeout(const Duration(seconds: 4));
      await Future<void>.delayed(Duration.zero);
    }

    final book = '/collections/${premiumBook.slug}';
    history.replaceState(null, '', book);
    await WebUrlSync.start(container);
    expect(reader.detailReads, [premiumBook.slug]);
    final tab = container.read(desktopTabsProvider).activeId;
    await traverse(() => location.hash = 'goog_rewarded');
    expect(location.hash, '#goog_rewarded');
    expect(reader.detailReads, [premiumBook.slug]);
    expect(container.read(desktopTabsProvider).activeId, tab);
    await traverse(() => history.back());
    expect(location.pathname, book);
    expect(location.hash, isEmpty);
    expect(container.read(desktopTabsProvider).activeId, tab);
  });
}
