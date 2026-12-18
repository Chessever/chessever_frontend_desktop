import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/editorial/inbox_provider.dart';
import 'package:chessever/desktop/shell/compact_web_chrome.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';

void main() {
  testWidgets(
    'phone Home gives nested horizontal lists priority over page changes',
    (tester) async {
      tester.view.physicalSize = const Size(375, 690);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final rail = ScrollController();
      addTearDown(rail.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: PhoneWebHome(
                space: const Text('Personal'),
                discovery: const Text('Catalog'),
                today: Column(
                  children: [
                    SizedBox(
                      height: 100,
                      child: ListView(
                        controller: rail,
                        scrollDirection: Axis.horizontal,
                        children: const [
                          SizedBox(width: 900, child: Text('Nested list')),
                        ],
                      ),
                    ),
                    const Expanded(child: Center(child: Text('Broadcasts'))),
                  ],
                ),
                onTodayTop: () {},
                onSearch: () {},
                dockBuilder: (_) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );
      await tester.dragFrom(const Offset(300, 150), const Offset(-250, 2));
      await tester.pumpAndSettle();
      expect(rail.offset, greaterThan(100));
      expect(find.text('Broadcasts').hitTestable(), findsOneWidget);
      await tester.dragFrom(const Offset(300, 360), const Offset(-250, 0));
      await tester.pumpAndSettle();
      expect(find.text('Catalog').hitTestable(), findsOneWidget);
      await tester.tap(find.text('My Space'));
      await tester.pumpAndSettle();
      expect(find.text('Personal').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      expect(rail.offset, greaterThan(100));
      await tester.pump(const Duration(milliseconds: 250));
    },
  );

  testWidgets('phone Home reopens on Discovery after its Tournaments tile', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 690);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: PhoneWebHome(
              openOnDiscovery: true,
              space: const Text('Personal'),
              discovery: const Text('Catalog'),
              today: const Center(child: Text('Broadcasts')),
              onTodayTop: () {},
              onSearch: () {},
              dockBuilder: (_) => const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Catalog').hitTestable(), findsOneWidget);
    expect(find.text('Broadcasts').hitTestable(), findsNothing);
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(find.text('Broadcasts').hitTestable(), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
  });

  test('uses the touch layout on portrait and landscape phones', () {
    expect(isCompactWebViewport(const Size(320, 568)), isTrue);
    expect(isCompactWebViewport(const Size(430, 932)), isTrue);
    expect(isCompactWebViewport(const Size(852, 393)), isTrue);
    expect(isCompactWebViewport(const Size(768, 1024)), isFalse);
    expect(isCompactWebViewport(const Size(1024, 768)), isFalse);
  });

  testWidgets(
    'ranking and player search uses the Home control above the dock',
    (tester) async {
      for (final kind in TabKind.values) {
        expect(
          phonePaneHasFloatingSearch(kind),
          kind == TabKind.rankings || kind == TabKind.playerProfile,
        );
      }
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var searches = 0;
      Future<void> show(double keyboard) => tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(320, 568),
              viewInsets: EdgeInsets.only(bottom: keyboard),
            ),
            child: PhoneWebActions(
              onSearch: () => searches++,
              onPane: (_) {},
              onProfile: ({onTodayOptions}) {},
              onBotvinnik: () {},
              child: const Column(
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [SizedBox.expand(), PhoneWorkspaceSearch()],
                    ),
                  ),
                  SizedBox(height: 72),
                ],
              ),
            ),
          ),
        ),
      );
      await show(0);
      final search = find.byType(PhoneGlassButton);
      expect(tester.getRect(search).bottomRight, const Offset(308, 486));
      await tester.tap(search);
      await tester.pumpAndSettle();
      expect(searches, 1);
      await tester.pump(const Duration(milliseconds: 250));
      await show(220);
      expect(search, findsNothing);
    },
  );

  for (final (kind, size) in [
    (TabKind.rankings, const Size(390, 720)),
    (TabKind.playerProfile, const Size(740, 360)),
  ]) {
    testWidgets(
      'phone $kind Search follows the list and leaves the dock in place',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final list = ScrollController();
        addTearDown(list.dispose);
        final tabs = DesktopTabsState(
          activeId: 'page',
          tabs: [DesktopTab(id: 'page', kind: kind, title: 'Page')],
        );
        final container = ProviderContainer(
          overrides: [
            phoneHasAccountProvider.overrideWithValue(false),
            botvinnikEnabledProvider.overrideWith(_DisabledBotvinnik.new),
          ],
        );
        addTearDown(container.dispose);
        Future<void> mount({
          bool keyboard = false,
          double height = 2400,
        }) async {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                home: MediaQuery(
                  data: MediaQueryData(size: size),
                  child: PhoneWebActions(
                    keyboardVisible: keyboard,
                    onSearch: () {},
                    onPane: (_) {},
                    onProfile: ({onTodayOptions}) {},
                    onBotvinnik: () {},
                    child: PhoneWorkspaceColumn(
                      tabs: tabs,
                      compact: true,
                      keyboardVisible: keyboard,
                      children: [
                        SizedBox(
                          height: 44,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: const [SizedBox(width: 2000)],
                          ),
                        ),
                        Expanded(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ListView(
                                controller: list,
                                children: [SizedBox(height: height)],
                              ),
                              const PhoneWorkspaceSearch(),
                            ],
                          ),
                        ),
                        PhoneWorkspaceDock(
                          tabs: tabs,
                          keyboardVisible: keyboard,
                          onSearch: () {},
                          onEvents: () {},
                          onProfile: () {},
                          onBotvinnik: () {},
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        await mount();
        final search = find.byType(PhoneGlassButton).hitTestable();
        final dock = find.byKey(const ValueKey('phone-dock-Home'));
        Future<void> drag(double dy) async {
          await tester.dragFrom(const Offset(150, 200), Offset(0, dy));
          await tester.pumpAndSettle();
        }

        expect(search, findsOneWidget);
        final dockOrigin = tester.getCenter(dock);
        await tester.dragFrom(const Offset(230, 20), const Offset(-150, 0));
        await tester.pumpAndSettle();
        expect(search, findsOneWidget);
        await drag(-120);
        expect(search, findsNothing);
        expect(tester.getCenter(dock), dockOrigin);
        await drag(55);
        expect(list.offset, greaterThan(0));
        expect(search, findsOneWidget);
        await drag(-110);
        expect(search, findsNothing);
        if (kind == TabKind.rankings) {
          container.read(rankingsLocationByTabProvider.notifier).state = {
            'page': rankingsLocation(RankingsPage.players),
          };
        } else {
          container.read(playerProfileSectionByTabIdProvider.notifier).state = {
            'page': PlayerProfileSection.games,
          };
        }
        await tester.pumpAndSettle();
        expect(search, findsOneWidget);
        await drag(-110);
        expect(search, findsNothing);
        list.jumpTo(list.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(search, findsOneWidget);
        list.jumpTo(0);
        await drag(-100);
        expect(search, findsNothing);
        await mount(keyboard: true);
        expect(find.byType(PhoneGlassButton), findsNothing);
        await mount();
        expect(search, findsOneWidget);
        list.jumpTo(0);
        await mount(height: list.position.viewportDimension + 65);
        await drag(-45);
        expect(search, findsOneWidget);
      },
    );
  }

  testWidgets('phone header keeps Back, Search, and Menu in reach', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final actions = <String>[];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [inboxHasUnreadProvider.overrideWithValue(false)],
        child: MaterialApp(
          home: FTheme(
            data: FThemes.zinc.dark,
            child: Scaffold(
              body: Column(
                children: [
                  CompactWebToolbar(
                    title: 'Long broadcast title for a world championship game',
                    onBack: () => actions.add('back'),
                    onSearch: () => actions.add('search'),
                    onMenu: () => actions.add('menu'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    for (final icon in [
      Icons.arrow_back_rounded,
      Icons.search_rounded,
      Icons.menu_rounded,
    ]) {
      await tester.tap(find.byIcon(icon));
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(actions, ['back', 'search', 'menu']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Profile puts web-only destinations in reach without another Events entry',
    (tester) async {
      tester.view.physicalSize = const Size(375, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final actions = <Object>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            phoneHasAccountProvider.overrideWithValue(true),
            inboxHasUnreadProvider.overrideWithValue(false),
            botvinnikEnabledProvider.overrideWith(_DisabledBotvinnik.new),
            subscriptionProvider.overrideWith(
              (ref) => SubscriptionNotifier.stub(SubscriptionState()),
            ),
          ],
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: Scaffold(
                body: Builder(
                  builder:
                      (context) => GestureDetector(
                        onTap:
                            () => showCompactWebMenu(
                              context,
                              profile: true,
                              onTodayOptions: () => actions.add('options'),
                              currentPane: DesktopPane.tournaments,
                              tabs: const DesktopTabsState(
                                tabs: [],
                                activeId: desktopHomeTabId,
                              ),
                              onOpenPane: actions.add,
                              onOpenTab: actions.add,
                              onCloseTab: actions.add,
                              onProfile: () => actions.add('profile'),
                              onHelp: () {},
                              onFeedback: () {},
                              onBotvinnik: () {},
                            ),
                        child: const Text('Open profile'),
                      ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open profile'));
      await tester.pumpAndSettle();
      for (final title in [
        'My profile',
        'Play',
        'Watch',
        'Chess Creators',
        'Settings',
      ]) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text('Events'), findsNothing);
      expect(find.text('Feed'), findsNothing);
      await tester.tap(find.text('Filters and game view'));
      await tester.pumpAndSettle();
      expect(actions.removeLast(), 'options');
      await tester.tap(find.text('Open profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();
      expect(actions, [DesktopPane.play]);
      await tester.tap(find.text('Open profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('My profile'));
      await tester.pumpAndSettle();
      expect(actions.last, 'profile');
      final container = ProviderScope.containerOf(
        tester.element(find.text('Open profile')),
        listen: false,
      );
      await tester.tap(find.text('Open profile'));
      await tester.pumpAndSettle();
      final download = find.text('Download app');
      await tester.scrollUntilVisible(download, 160);
      await tester.pumpAndSettle();
      await tester.tap(download);
      await tester.pumpAndSettle();
      expect(download, findsNothing);
      expect(container.read(desktopWebLocationProvider), '/mobile');
      expect(actions.last, 'profile');
    },
  );

  testWidgets(
    'menu opens a destination and can return to an existing game tab',
    (tester) async {
      final events = <WebEvent>[];
      WebEvent.debugSink = (event, _) => events.add(event);
      addTearDown(() => WebEvent.debugSink = null);
      await tester.binding.setSurfaceSize(const Size(320, 360));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const tabs = DesktopTabsState(
        tabs: [DesktopTab(id: 'game', kind: TabKind.board, title: 'Game 8')],
        activeId: desktopHomeTabId,
      );
      final actions = <Object>[];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            inboxHasUnreadProvider.overrideWithValue(false),
            botvinnikEnabledProvider.overrideWith(_DisabledBotvinnik.new),
            subscriptionProvider.overrideWith(
              (ref) => SubscriptionNotifier.stub(SubscriptionState()),
            ),
          ],
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: Scaffold(
                body: Builder(
                  builder:
                      (context) => Column(
                        children: [
                          CompactWebToolbar(
                            title: 'ChessEver',
                            onBack: null,
                            onSearch: () {},
                            onMenu:
                                () => showCompactWebMenu(
                                  context,
                                  currentPane: DesktopPane.tournaments,
                                  tabs: tabs,
                                  onOpenPane: actions.add,
                                  onOpenTab: actions.add,
                                  onCloseTab: actions.add,
                                  onProfile: () {},
                                  onHelp: () {},
                                  onFeedback: () {},
                                  onBotvinnik: () {},
                                ),
                          ),
                        ],
                      ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.menu_rounded));
      await tester.pumpAndSettle();
      expect(find.text('More'), findsNothing);
      expect(find.text('News'), findsNothing);
      expect(find.text('Creators'), findsOneWidget);
      expect(find.byIcon(Icons.help_outline).hitTestable(), findsOneWidget);
      expect(
        find.byIcon(Icons.feedback_outlined).hitTestable(),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(find.text('Library'), 80);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      expect(actions, [DesktopPane.library]);
      expect(find.text('Menu'), findsNothing);

      await tester.tap(find.byIcon(Icons.menu_rounded));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Game 8'), 160);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Game 8'));
      await tester.pumpAndSettle();
      expect(actions, [DesktopPane.library, 'game']);
      expect(events, [WebEvent.navigationClick, WebEvent.navigationClick]);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(milliseconds: 250));
    },
  );
}

class _DisabledBotvinnik extends BotvinnikEnabledNotifier {
  @override
  Future<bool> build() async => false;
}
