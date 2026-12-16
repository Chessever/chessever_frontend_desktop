import 'dart:async';
import 'dart:convert';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _page({
  int age = 0,
  bool refreshed = false,
  bool extra = false,
}) => http.Response(
  jsonEncode({
    'view': 'timeline',
    'renderedAt':
        DateTime.now().subtract(Duration(seconds: age)).millisecondsSinceEpoch,
    'groups': [
      {
        'title': 'Live now',
        'cards': [
          if (extra)
            {'title': 'Another event', 'slug': 'extra', 'state': 'live'}
          else ...[
            if (refreshed)
              {'title': 'New arrival', 'slug': 'new', 'state': 'live'},
            for (var i = 1; i <= 10; i++)
              {
                'title': 'Event $i',
                'slug': 'event-$i',
                'state': 'live',
                'groupIds': [refreshed && i == 9 ? 'other' : 'group-$i'],
                'openingTourId': refreshed ? 'latest-$i' : 'old-$i',
              },
          ],
        ],
      },
    ],
    if (!extra) 'nextPage': 1,
  }),
  200,
);

Future<ProviderContainer> _mount(
  WidgetTester tester,
  Future<http.Response> Function(http.Request) read, {
  bool phone = false,
  ValueNotifier<bool>? foreground,
  bool preload = false,
}) async {
  await tester.binding.setSurfaceSize(
    phone ? const Size(390, 700) : const Size(1300, 650),
  );
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [
      desktopEventsReaderProvider.overrideWithValue(
        DesktopEventsReader(MockClient(read)),
      ),
    ],
  );
  addTearDown(container.dispose);
  if (preload) {
    await container.read(
      eventDirectoryPageProvider(defaultEventDirectory).future,
    );
  }
  const pane = CompactWebLayout(
    enabled: true,
    child: DesktopEventsPane(tabId: 'directory'),
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: WidgetsApp(
        color: const Color(0xff101010),
        builder:
            (_, _) => PageStorage(
              bucket: PageStorageBucket(),
              child:
                  foreground == null
                      ? pane
                      : ValueListenableBuilder(
                        valueListenable: foreground,
                        builder:
                            (_, active, child) =>
                                TickerMode(enabled: active, child: child!),
                        child: pane,
                      ),
            ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  for (final phone in [false, true]) {
    testWidgets(
      'Current keeps scroll, loaded pages and only matching hints (phone: $phone)',
      (tester) async {
        final reads = <String?>[];
        final refreshed = Completer<http.Response>();
        final container = await _mount(tester, (request) async {
          final page = request.url.queryParameters['page'];
          reads.add(page);
          if (page == '1') return _page(extra: true);
          return reads.length == 1 ? _page(age: 10) : refreshed.future;
        }, phone: phone);
        final scroll =
            tester
                .widget<CustomScrollView>(find.byType(CustomScrollView))
                .controller!;
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(reads, ['0', '1']);
        expect(find.text('Another event'), findsOneWidget);
        final position = tester.getTopLeft(find.text('Event 10'));

        // The snapshot was already ten seconds old at receipt.
        await tester.pump(const Duration(seconds: 36));
        await tester.pump();
        expect(reads, ['0', '1', '0']);
        expect(tester.getTopLeft(find.text('Event 10')), position);
        refreshed.complete(_page(refreshed: true));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.text('Event 10')), position);
        expect(find.text('Another event'), findsOneWidget);

        await tester.tap(find.text('Event 10'));
        await tester.pumpAndSettle();
        final preview = container.read(eventPreviewByTabProvider).values.single;
        expect(preview.card.openingTourAt(DateTime.now()), 'latest-10');
        await tester.tap(find.text('Event 9'));
        await tester.pumpAndSettle();
        expect(
          container.read(eventLocationByTabProvider).values.last.slug,
          'event-9',
        );
        expect(container.read(eventPreviewByTabProvider).length, 1);

        scroll.jumpTo(0);
        await tester.pumpAndSettle();
        expect(find.text('New arrival'), findsOneWidget);
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(find.text('Another event'), findsOneWidget);
        expect(reads, ['0', '1', '0']);
      },
    );
  }

  testWidgets('a hidden browser pauses polling even without another frame', (
    tester,
  ) async {
    var requests = 0;
    await _mount(tester, (_) async {
      requests++;
      return _page();
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump(const Duration(minutes: 2));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(requests, 1);
    await tester.pump(const Duration(seconds: 46));
    await tester.pumpAndSettle();
    expect(requests, 2);
  });

  testWidgets(
    'a restored old Current page refreshes on return, never offstage',
    (tester) async {
      final active = ValueNotifier(false);
      addTearDown(active.dispose);
      var requests = 0;
      await _mount(
        tester,
        (_) async {
          requests++;
          return requests == 1 ? _page(age: 90) : _page(refreshed: true);
        },
        foreground: active,
        preload: true,
      );
      await tester.pump(const Duration(minutes: 2));
      expect(requests, 1);
      active.value = true;
      await tester.pump();
      await tester.pumpAndSettle();
      expect(requests, 2);
      expect(find.text('New arrival'), findsOneWidget);
      active.value = false;
      await tester.pump();
      await tester.pump(const Duration(minutes: 1));
      expect(requests, 2);
    },
  );

  testWidgets(
    'a stale response and refresh failure cannot create a retry loop',
    (tester) async {
      var requests = 0;
      await _mount(tester, (_) async {
        requests++;
        return requests == 1
            ? _page(age: 90)
            : http.Response('unavailable', 503);
      });
      await tester.pump(const Duration(seconds: 15));
      expect(requests, 1);
      await tester.pump(const Duration(seconds: 20));
      await tester.pumpAndSettle();
      expect(requests, 2);
      await tester.pump(const Duration(seconds: 30));
      expect(requests, 2);
      expect(find.text('Event 1'), findsOneWidget);
    },
  );
}
