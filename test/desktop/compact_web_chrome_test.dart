import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/desktop/services/editorial/inbox_provider.dart';
import 'package:chessever/desktop/shell/compact_web_chrome.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_dock.dart';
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
        MaterialApp(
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

  test('uses the touch layout on portrait and landscape phones', () {
    expect(isCompactWebViewport(const Size(320, 568)), isTrue);
    expect(isCompactWebViewport(const Size(430, 932)), isTrue);
    expect(isCompactWebViewport(const Size(852, 393)), isTrue);
    expect(isCompactWebViewport(const Size(768, 1024)), isFalse);
    expect(isCompactWebViewport(const Size(1024, 768)), isFalse);
  });

  testWidgets('phone Rankings, Players and News share Home’s bottom dock', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 690);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final actions = <String>[];
    var activeTab = TabKind.rankings;
    late StateSetter navigate;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          phoneHasAccountProvider.overrideWithValue(false),
          botvinnikEnabledProvider.overrideWith(_DisabledBotvinnik.new),
          botvinnikDockVisibleProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: CompactWebLayout(
                    enabled: true,
                    child: StatefulBuilder(
                      builder: (_, setState) {
                        navigate = setState;
                        return Column(
                          children: [
                            const Expanded(child: Text('Workspace')),
                            PhoneWorkspaceDock(
                              activeTab: activeTab,
                              keyboardVisible:
                                  MediaQuery.viewInsetsOf(context).bottom > 0,
                              onHome: () => actions.add('home'),
                              onEvents: () => actions.add('events'),
                              onProfile: () => actions.add('menu'),
                              onBotvinnik: () => actions.add('chat'),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
          ),
        ),
      ),
    );

    final dock = find.byType(PhoneDock);
    for (final kind in [TabKind.rankings, TabKind.players, TabKind.news]) {
      navigate(() => activeTab = kind);
      await tester.pump();
      expect(dock.hitTestable(), findsOneWidget, reason: kind.name);
      expect(tester.widget<PhoneDock>(dock).selected, isNull);
    }
    for (final label in ['Home', 'Events', 'Menu']) {
      await tester.tap(find.byKey(ValueKey('phone-dock-$label')));
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(actions, ['home', 'events', 'menu']);

    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    await tester.pump();
    expect(dock, findsNothing);
    tester.view.resetViewInsets();

    tester.view.physicalSize = const Size(852, 393);
    await tester.pump();
    expect(dock.hitTestable(), findsOneWidget);

    tester.view.physicalSize = const Size(1100, 700);
    await tester.pump();
    expect(dock, findsNothing);

    tester.view.physicalSize = const Size(375, 690);
    navigate(() => activeTab = TabKind.events);
    await tester.pump();
    expect(
      tester.widget<PhoneDock>(dock).selected,
      PhoneDockDestination.events,
    );
    navigate(() => activeTab = TabKind.board);
    await tester.pump();
    expect(dock, findsNothing);
  });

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
    },
  );

  testWidgets(
    'menu opens a destination and can return to an existing game tab',
    (tester) async {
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
      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      expect(actions, [DesktopPane.library]);
      expect(find.text('Menu'), findsNothing);

      await tester.tap(find.byIcon(Icons.menu_rounded));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Game 8'), 160);
      await tester.tap(find.text('Game 8'));
      await tester.pumpAndSettle();
      expect(actions, [DesktopPane.library, 'game']);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(milliseconds: 250));
    },
  );
}

class _DisabledBotvinnik extends BotvinnikEnabledNotifier {
  @override
  Future<bool> build() async => false;
}
