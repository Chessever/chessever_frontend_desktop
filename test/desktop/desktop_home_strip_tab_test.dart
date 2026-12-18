import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/shell/desktop_tab_bar.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/web_arrival.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton, kTertiaryButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _StableEngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
}

final _homeChip = find.byKey(const ValueKey(desktopHomeTabId));
final _accent = find.byKey(const ValueKey('desktop-active-tab-accent'));

Future<ProviderContainer> _pumpStrip(WidgetTester tester) async {
  final container = ProviderContainer(
    overrides: [
      engineSettingsProviderNew.overrideWith(_StableEngineSettings.new),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 900, height: 46, child: DesktopTabBar()),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return container;
}

List<String> _chipTitles(WidgetTester tester) => [
  for (final box in tester.widgetList<SizedBox>(
    find.descendant(
      of: find.byType(DesktopTabBar),
      matching: find.byWidgetPredicate(
        (widget) => widget is SizedBox && widget.key is ValueKey<String>,
      ),
    ),
  ))
    (box.key! as ValueKey<String>).value,
];

void main() {
  testWidgets('a first visit at the root shows one active Home tab', (
    tester,
  ) async {
    final container = await _pumpStrip(tester);
    expect(await openDesktopWebLocation(Uri.parse('/'), container), isTrue);
    await tester.pump();

    final tabs = container.read(desktopTabsProvider);
    // Home stays out of the tab list; the strip draws it.
    expect(tabs.tabs, isEmpty);
    expect(tabs.isHomeVisible, isTrue);
    expect(_chipTitles(tester), [desktopHomeTabId]);
    expect(
      find.descendant(of: _homeChip, matching: find.text('Home')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: _homeChip,
        matching: find.byIcon(Icons.home_outlined),
      ),
      findsOneWidget,
    );
    expect(find.descendant(of: _homeChip, matching: _accent), findsOneWidget);

    // Home cannot be closed: no middle-click close, no context menu.
    final mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kTertiaryButton,
    );
    await mouse.down(tester.getCenter(_homeChip));
    await mouse.up();
    final right = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await right.down(tester.getCenter(_homeChip));
    await right.up();
    await tester.pumpAndSettle();
    expect(_homeChip, findsOneWidget);
    expect(
      find.byWidgetPredicate((widget) => widget is PopupMenuEntry),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a first visit by deep link shows that page as the only tab', (
    tester,
  ) async {
    final container = await _pumpStrip(tester);
    container.read(webArrivalPendingProvider.notifier).state = true;
    await tester.pump();
    // While the address is routed the page is blank, and so is the strip:
    // Home never shows before the page the link asked for.
    expect(_homeChip, findsNothing);

    openEventLocation(
      container,
      parseEventLocation(Uri.parse('/events/winter-open/games'))!,
      card: EventCardData.preview(
        slug: 'winter-open',
        title: 'Winter Open',
        state: 'live',
      ),
    );
    container.read(webArrivalPendingProvider.notifier).state = false;
    await tester.pump();

    final tabs = container.read(desktopTabsProvider);
    expect(tabs.tabs, hasLength(1));
    expect(tabs.active?.kind, TabKind.eventDetail);
    expect(_homeChip, findsNothing);
    expect(_chipTitles(tester), [tabs.activeId]);
    expect(find.text('Winter Open'), findsOneWidget);
  });

  testWidgets(
    'open tabs plus a deep link keep their tabs and add no Home tab',
    (tester) async {
      final container = await _pumpStrip(tester);
      final notifier = container.read(desktopTabsProvider.notifier);
      final library = notifier.open(TabKind.library);
      final favorites = notifier.open(TabKind.favorites);
      await tester.pump();
      expect(_homeChip, findsNothing);

      final event = openEventLocation(
        container,
        parseEventLocation(Uri.parse('/events/winter-open/games'))!,
        card: EventCardData.preview(
          slug: 'winter-open',
          title: 'Winter Open',
          state: 'live',
        ),
      );
      await tester.pump();
      final tabs = container.read(desktopTabsProvider);
      expect(tabs.tabs.map((tab) => tab.id), [library, favorites, event]);
      expect(tabs.activeId, event);
      expect(_chipTitles(tester), [library, favorites, event]);

      // Going Home from open work keeps the strip as it is.
      notifier.showHome();
      await tester.pump();
      expect(_homeChip, findsNothing);
      expect(_chipTitles(tester), [library, favorites, event]);
    },
  );

  testWidgets('closing the last tab leaves the Home tab in the strip', (
    tester,
  ) async {
    final container = await _pumpStrip(tester);
    final notifier = container.read(desktopTabsProvider.notifier);
    final events = notifier.open(TabKind.events);
    await tester.pump();
    expect(_chipTitles(tester), [events]);

    notifier.close(events);
    await tester.pump();
    final tabs = container.read(desktopTabsProvider);
    expect(tabs.tabs, isEmpty);
    expect(tabs.isHomeVisible, isTrue);
    expect(_chipTitles(tester), [desktopHomeTabId]);
    expect(find.descendant(of: _homeChip, matching: _accent), findsOneWidget);

    // The next page opened from Home takes the Home chip's place.
    notifier.open(TabKind.news);
    await tester.pump();
    expect(_homeChip, findsNothing);
    expect(_chipTitles(tester), hasLength(1));
    expect(find.text('News'), findsOneWidget);
  });
}
