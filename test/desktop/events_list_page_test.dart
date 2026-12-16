import 'dart:convert';
import 'dart:io';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/events/event_directory_card.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/theme/app_theme.dart';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/phone_screenshots.dart';

class _FavoriteEvents extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => const [];
}

const _titles = [
  'FIDE Freestyle Chess World Championship 2027 - Qualifiers',
  'bonabanco Wroclaw Chess Festival 2026',
  'XI Campeonato Iberoamericano 2026',
  'Copa Mercosur 2026',
  'Troisdorf Open 2026',
  'London Chess Classic 2026',
  'Sunway Sitges Open 2026',
  'Rilton Cup 2026/27',
  'Hastings Masters 2026/27',
  'Groningen Chess Festival 2026',
];

Future<void> _mount(WidgetTester tester, Size size, {bool? compact}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final client = MockClient(
    (request) async => http.Response(
      jsonEncode({
        'groups': [
          {
            'title': 'Live',
            'cards': [
              for (var i = 0; i < 24; i++)
                {
                  'slug': 'event-$i',
                  'title': _titles[i % _titles.length],
                  'state': i < 6 ? 'live' : 'current',
                  'start': '2026-12-${(i % 12 + 1).toString().padLeft(2, '0')}',
                  'end': '2026-12-${(i % 12 + 14).toString().padLeft(2, '0')}',
                  'location': i.isEven ? 'Online' : 'Wroclaw, Poland',
                },
            ],
          },
        ],
        'nextPage': null,
      }),
      200,
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        favoriteEventsProvider.overrideWith(_FavoriteEvents.new),
        desktopEventsReaderProvider.overrideWithValue(
          DesktopEventsReader(client),
        ),
      ],
      child: MaterialApp(
        theme: ThemeData.dark().copyWith(
          textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Geist'),
        ),
        home: Scaffold(
          backgroundColor: kBackgroundColor,
          body: CompactWebLayout(
            enabled: compact ?? size.width < 600,
            child: RepaintBoundary(
              key: phoneShotKey,
              child: const DesktopEventsPane(tabId: 'directory'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The Events list (chessever.com/events) sits on the app's page grid: the
/// app background, one title, the app's tabs, search and buttons, and the
/// same edges and width as every other page. `EVENTS_SHOTS_DIR=<dir>`
/// writes the top and scrolled views at 1280, 768 and 375 px.
void main() {
  final shots = Platform.environment['EVENTS_SHOTS_DIR'];
  final before = Platform.environment['EVENTS_BEFORE'] == '1';

  setUpAll(loadPhoneFonts);

  for (final size in const [
    Size(1920, 1000),
    Size(1280, 820),
    Size(768, 900),
    Size(375, 760),
  ]) {
    testWidgets(
      'Events list sits on the page grid at ${size.width.toInt()}px',
      (tester) async {
        await _mount(tester, size);
        final name = '${size.width.toInt()}';
        if (shots != null) await capturePhoneShot(tester, shots, '$name-top');
        final phone = size.width < 600;

        if (!before) {
          // One background, the app's: no pure-black page behind the list.
          expect(
            find.byWidgetPredicate(
              (w) => w is ColoredBox && w.color == kBlackColor,
            ),
            findsNothing,
          );
          if (!phone) {
            final title = tester.getRect(find.text('Events').first);
            final card = tester.getRect(find.byType(EventDirectoryCard).first);
            // The title and the cards start on the same edge, the page grid's.
            expect(title.left, closeTo(card.left, 0.5));
            expect(card.left, closeTo(PageGrid.inset(size.width), 0.5));
            expect(
              find.byType(DesktopSegmentedTabs<EventPeriod>),
              findsOneWidget,
            );
          }
        }

        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          pointer.hover(Offset(size.width / 2, size.height - 120)),
        );
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, 600)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
        if (shots != null) {
          await capturePhoneShot(tester, shots, '$name-scrolled');
        }
        if (!before && !phone) {
          expect(
            find.byKey(const ValueKey('collapsed-header-reveal')).hitTestable(),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  // Review findings: the wide title row never overflows between the phone
  // layout and a full window, the archive pill keeps its tap action for
  // screen readers, and the list tabs do not move when Live first comes
  // and goes.
  testWidgets('the Events title row fits every pane width', (tester) async {
    for (final width in const [460.0, 520.0, 810.0, 860.0, 900.0, 1000.0]) {
      await _mount(tester, Size(width, 800), compact: false);
      expect(tester.takeException(), isNull, reason: 'at ${width}px');
    }
  });

  testWidgets('the Chess.com pill is a pressable button', (tester) async {
    final semantics = tester.ensureSemantics();
    await _mount(tester, const Size(1280, 820));
    final node = tester.getSemantics(find.bySemanticsLabel('Chess.com events'));
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    semantics.dispose();
  });

  testWidgets('the list tabs stay put across Past, Current and Upcoming', (
    tester,
  ) async {
    await _mount(tester, const Size(1280, 820));
    final tabs = find.byType(DesktopSegmentedTabs<EventPeriod>);
    final current = tester.getRect(tabs);
    await tester.tap(find.text('Upcoming'));
    await tester.pumpAndSettle();
    expect(tester.getRect(tabs).left, closeTo(current.left, 0.5));
    expect(tester.takeException(), isNull);
  });

  // Berkay's rule: every control on ONE row under the title, in reading
  // order, one height, one gap, centred on one line, search taking the
  // rest of the row up to the grid's end edge.
  testWidgets('every Events control sits on one toolbar row', (tester) async {
    await _mount(tester, const Size(1280, 820));
    final row = find.byType(PageToolbar);
    expect(row, findsOneWidget);
    final title = tester.getRect(find.text('Events').first);
    final scope = tester.getRect(
      find.byType(DesktopSegmentedTabs<EventDirectoryFilter>),
    );
    final archive = tester.getRect(
      find.widgetWithText(DesktopSegmentButton, 'Chess.com'),
    );
    final live = tester.getRect(
      find.widgetWithText(DesktopSegmentButton, 'Live first'),
    );
    final lists = tester.getRect(
      find.byType(DesktopSegmentedTabs<EventPeriod>),
    );
    final search = tester.getRect(find.byType(DesktopSearchField));
    final controls = [scope, archive, live, lists];
    for (final rect in [...controls, search]) {
      expect(rect.height, closeTo(PageGrid.controlHeight, 0.5));
      expect(rect.center.dy, closeTo(scope.center.dy, 0.5));
    }
    // Under the title, on its start edge.
    expect(scope.top, greaterThan(title.bottom));
    expect(scope.left, closeTo(title.left, 0.5));
    // In order, one gap apart.
    for (var i = 1; i < controls.length; i++) {
      expect(
        controls[i].left - controls[i - 1].right,
        closeTo(PageGrid.space2, 0.5),
      );
    }
    // Search keeps its own width on the grid's end edge; nothing stretches
    // to fill the row, so the space before it stays empty.
    expect(search.right, closeTo(1280 - 24, 0.5));
    expect(search.width, closeTo(PageGrid.searchFieldWidth, 0.5));
    expect(search.left, greaterThan(lists.right + PageGrid.space2));
    expect(
      tester.allRenderObjects
          .whereType<RenderPageToolbar>()
          .toSet()
          .single
          .lineCount,
      1,
    );
  });

  // Berkay: a desktop page never stretches search across a wide row.
  testWidgets('search keeps its width on a very wide page', (tester) async {
    await _mount(tester, const Size(1920, 1000));
    final search = tester.getRect(find.byType(DesktopSearchField));
    expect(search.width, closeTo(PageGrid.searchFieldWidth, 0.5));
    final inset = PageGrid.inset(1920);
    expect(search.right, closeTo(1920 - inset, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the toolbar row wraps as a whole on a narrow pane', (
    tester,
  ) async {
    await _mount(tester, const Size(700, 820), compact: false);
    final row =
        tester.allRenderObjects.whereType<RenderPageToolbar>().toSet().single;
    expect(row.lineCount, greaterThan(1));
    final scope = tester.getRect(
      find.byType(DesktopSegmentedTabs<EventDirectoryFilter>),
    );
    final search = tester.getRect(find.byType(DesktopSearchField));
    // Lines keep the grid's edges; search ends on the end edge.
    expect(scope.left, closeTo(24, 0.5));
    expect(search.right, closeTo(700 - 24, 0.5));
    expect(tester.takeException(), isNull);
  });
}
