import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/panes/library_pane.dart';
import 'package:chessever/desktop/setup/account_visitor_pages.dart';
import 'package:chessever/desktop/setup/favorites_visitor_page.dart';
import 'package:chessever/desktop/setup/library_visitor_page.dart';
import 'package:chessever/desktop/setup/repertoire_visitor_page.dart';
import 'package:chessever/desktop/setup/visitor_picks.dart';
import 'package:chessever/desktop/shell/desktop_shell.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/desktop_smart_games.dart';
import 'package:chessever/desktop/panes/desktop_smart_event_pane.dart';
import 'package:chessever/desktop/panes/desktop_smart_games_pane.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart'
    show loadPremiumSerif;
import 'package:chessever/screens/premium_games/providers/premium_games_provider.dart';
import 'package:chessever/screens/group_event/smart_event/smart_aggregate_event_provider.dart';

void main() {
  // Loaded by a page itself, it could arrive after the page is gone.
  setUpAll(loadPremiumSerif);

  const protectedTabs = {
    TabKind.library: LibraryVisitorPage,
    TabKind.inbox: InboxVisitorPage,
    TabKind.favorites: FavoritesVisitorPage,
    TabKind.repertoire: RepertoireVisitorPage,
    TabKind.userProfile: ProfileVisitorPage,
  };

  for (final width in [320.0, 1200.0]) {
    testWidgets('private tabs show inline sign-in at width $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 360);
      addTearDown(tester.view.reset);

      for (final entry in protectedTabs.entries) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              webVisitorProvider.overrideWithValue(true),
              visitorTopGamesProvider.overrideWith((_) async => const []),
            ],
            child: MaterialApp(home: resolveDesktopTabContent(_tab(entry.key))),
          ),
        );
        expect(find.byType(entry.value), findsOneWidget);
        expect(find.text('Continue with Google'), findsOneWidget);
        expect(find.text('Continue with Apple'), findsOneWidget);
        expect(find.text('Continue as guest'), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });
  }

  test('public presets open without looking up account favorites', () {
    final container = ProviderContainer(
      overrides: [webVisitorProvider.overrideWithValue(true)],
    );
    addTearDown(container.dispose);
    final request = desktopLinkedSmartPreset('gm')!;
    final id = container.read(desktopSmartEventOpenerProvider).open(request);
    final events = container.read(desktopSmartEventTabStateByTabIdProvider);
    expect(events[id]!.savedCriteriaKey, isNull);
    expect(
      container.exists(smartEventSavedFavoriteProvider(request.criteriaKey)),
      isFalse,
    );
  });

  testWidgets('private smart tabs block before reading games', (tester) async {
    final container = ProviderContainer(
      overrides: [webVisitorProvider.overrideWithValue(true)],
    );
    addTearDown(container.dispose);
    final tab = _tab(TabKind.smartGames);
    container.read(desktopSmartGamesTypeByTabIdProvider.notifier).state = {
      tab.id: PremiumGamesType.favorites,
    };
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: resolveDesktopTabContent(tab)),
      ),
    );
    expect(find.text('Sign in to view your favorites'), findsOneWidget);
    expect(find.byType(DesktopSmartGamesPane), findsNothing);
    final request = desktopLinkedSmartPreset('gm')!;
    container.read(desktopSmartEventTabStateByTabIdProvider.notifier).state = {
      tab.id: DesktopSmartEventTabState(
        request: request,
        savedCriteriaKey: request.criteriaKey,
      ),
    };
    await tester.pump();
    expect(find.text('Sign in to view your saved event'), findsOneWidget);
    expect(find.byType(DesktopSmartEventPane), findsNothing);
  });

  testWidgets('a cloud folder workspace shows the blocker', (tester) async {
    final container = ProviderContainer(
      overrides: [webVisitorProvider.overrideWithValue(true)],
    );
    addTearDown(container.dispose);
    final tab = _tab(TabKind.databaseWorkspace);
    container.read(databaseWorkspaceArgsByTabIdProvider.notifier).state = {
      tab.id: const DatabaseWorkspaceArgs.folder(
        folderId: 'saved-folder',
        title: 'Saved games',
        isSubscribed: false,
      ),
    };
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: resolveDesktopTabContent(tab)),
      ),
    );
    expect(find.text('Sign in to open your cloud library'), findsOneWidget);
    expect(find.byType(DatabaseWorkspacePane), findsNothing);
  });

  testWidgets('the same pane mounts its content on sign-in', (tester) async {
    final visitor = StateProvider<bool>((_) => true);
    final container = ProviderContainer(
      overrides: [webVisitorProvider.overrideWith((ref) => ref.watch(visitor))],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: WebAccountSignInPane(
            action: 'open your library',
            child: Text('Private content'),
          ),
        ),
      ),
    );
    expect(find.text('Private content'), findsNothing);
    container.read(visitor.notifier).state = false;
    await tester.pump();
    expect(find.text('Sign in to open your library'), findsNothing);
    expect(find.text('Private content'), findsOneWidget);
    container.read(visitor.notifier).state = true;
    await tester.pump();
    expect(find.text('Private content'), findsNothing);
  });

  test('public destinations use their usual content', () {
    for (final kind in [
      TabKind.tournaments,
      TabKind.events,
      TabKind.likes,
      TabKind.news,
      TabKind.play,
      TabKind.collections,
      TabKind.playerProfile,
      TabKind.rankings,
    ]) {
      expect(
        resolveDesktopTabContent(_tab(kind)),
        isNot(isA<WebAccountSignInPane>()),
      );
    }
  });
}

DesktopTab _tab(TabKind kind) =>
    DesktopTab(id: kind.name, kind: kind, title: kind.defaultTitle);
