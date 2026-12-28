import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/auth/visitor_gate_card.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/setup/library_visitor_page.dart';
import 'package:chessever/desktop/setup/visitor_picks.dart';
import 'package:chessever/desktop/setup/visitor_player_picks.dart';
import 'package:chessever/desktop/setup/web_setup.dart';
import 'package:chessever/desktop/setup/web_setup_dialog.dart';
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/services/editorial/inbox_provider.dart';
import 'package:chessever/desktop/shell/compact_web_chrome.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/desktop_pane_navigation.dart';
import 'package:chessever/desktop/shell/desktop_shell.dart';
import 'package:chessever/desktop/shell/desktop_sidebar.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/library_destination.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_sign_in.dart';
import 'package:chessever/desktop/widgets/collections/collection_catalog_row.dart';
import 'package:chessever/desktop/widgets/desktop_user_profile_button.dart';
import 'package:chessever/desktop/widgets/library/my_likes/my_likes_view.dart'
    show kMyLikesDestinationId;
import 'package:chessever/providers/app_version_provider.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart'
    show loadPremiumSerif;
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

import 'support/collections_fakes.dart';

/// The visitor gate's call sites: each one opens the one visitor sheet (or
/// the feature's preview) with its own catalog entry, and signed-in readers
/// keep what they had.
void main() {
  // Loaded by a page itself, it could arrive after the page is gone.
  setUpAll(loadPremiumSerif);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugVisitorGateNeedsAccount = true;
  });
  tearDown(() {
    debugVisitorGateNeedsAccount = null;
    debugBotvinnikUsesVisitorGate = false;
  });

  Finder cardOf(VisitorGateAction action) => find.byWidgetPredicate(
    (widget) => widget is VisitorGateCard && widget.action == action,
  );

  void wide(WidgetTester tester) {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('sidebar Sign in', () {
    Future<List<String>> pumpSidebar(
      WidgetTester tester, {
      required bool visitor,
    }) async {
      wide(tester);
      final profiles = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appVersionProvider.overrideWith((ref) async => '23.15.37'),
            inboxHasUnreadProvider.overrideWithValue(false),
            botvinnikEnabledProvider.overrideWith(_BotvinnikOn.new),
            webVisitorProvider.overrideWithValue(visitor),
            subscriptionProvider.overrideWith(
              (ref) => SubscriptionNotifier.stub(SubscriptionState()),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  height: 900,
                  child: DesktopSidebar(
                    current: DesktopPane.events,
                    expanded: true,
                    onSelect: (_, {required inNewTab}) {},
                    feedbackScreenshotKey: GlobalKey(),
                    onToggleExpanded: () {},
                    onSearch: () {},
                    onHowToUse: () {},
                    onOpenUserProfile: () => profiles.add('profile'),
                    showDownloadButton: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return profiles;
    }

    testWidgets('a visitor gets the sign-in sheet in place, no profile tab', (
      tester,
    ) async {
      final profiles = await pumpSidebar(tester, visitor: true);
      await tester.tap(find.byIcon(Icons.login_rounded));
      await tester.pumpAndSettle();

      expect(cardOf(VisitorGateAction.generic), findsOneWidget);
      expect(
        find.byKey(const ValueKey('visitor-free-account-benefits')),
        findsOneWidget,
      );
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(profiles, isEmpty);

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(cardOf(VisitorGateAction.generic), findsNothing);
      expect(profiles, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a signed-in reader still opens their profile', (tester) async {
      debugVisitorGateNeedsAccount = false;
      final profiles = await pumpSidebar(tester, visitor: false);
      await tester.tap(find.byType(DesktopUserAvatar));
      await tester.pumpAndSettle();

      expect(profiles, ['profile']);
      expect(cardOf(VisitorGateAction.generic), findsNothing);
      // forui's tappable keeps a short press timer after the tap.
      await tester.pump(const Duration(seconds: 1));
    });
  });

  testWidgets('the phone menu Sign in opens the sheet over the page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final profiles = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          webVisitorProvider.overrideWithValue(true),
          phoneHasAccountProvider.overrideWithValue(false),
          inboxHasUnreadProvider.overrideWithValue(false),
          botvinnikEnabledProvider.overrideWith(_BotvinnikOn.new),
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
                            currentPane: DesktopPane.tournaments,
                            tabs: const DesktopTabsState(
                              tabs: [],
                              activeId: desktopHomeTabId,
                            ),
                            onOpenPane: (_) {},
                            onOpenTab: (_) {},
                            onCloseTab: (_) {},
                            onProfile: () => profiles.add('profile'),
                            onHelp: () {},
                            onFeedback: () {},
                            onBotvinnik: () {},
                          ),
                      child: const Text('Open menu'),
                    ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open menu'));
    await tester.pumpAndSettle();
    final signIn = find.text('Sign in');
    await tester.scrollUntilVisible(signIn, 160);
    await tester.pumpAndSettle();
    await tester.tap(signIn);
    await tester.pumpAndSettle();

    expect(profiles, isEmpty);
    expect(cardOf(VisitorGateAction.generic), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(profiles, isEmpty);
  });

  group('collection star', () {
    Future<(BuildContext, FakeFavoriteEvents)> pumpStar(
      WidgetTester tester, {
      required bool Function() signedIn,
    }) async {
      wide(tester);
      final favorites = FakeFavoriteEvents();
      late BuildContext captured;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            collectionsReaderProvider.overrideWithValue(
              FakeCollectionsReader(),
            ),
            favoriteEventsProvider.overrideWith(() => favorites),
            collectionStarAccountProvider.overrideWithValue(signedIn),
          ],
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: Builder(
                builder: (context) {
                  captured = context;
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        ),
      );
      return (captured, favorites);
    }

    testWidgets('a visitor gets the star gate, not an error toast', (
      tester,
    ) async {
      final (context, favorites) = await pumpStar(
        tester,
        signedIn: () => false,
      );
      final press = pressCollectionStar(context, freeBook);
      await tester.pumpAndSettle();

      expect(cardOf(VisitorGateAction.starCollection), findsOneWidget);
      expect(find.text('Sign in to star collections.'), findsNothing);

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      await press;
      expect(favorites.toggled, isEmpty);
      expect(find.text('Sign in to star collections.'), findsNothing);
    });

    testWidgets('the star is pressed again once the gate returns an account', (
      tester,
    ) async {
      // The gate passes straight through, as it does after a sign-in: the
      // first try had no account, the retry has one.
      debugVisitorGateNeedsAccount = false;
      var tries = 0;
      final (context, favorites) = await pumpStar(
        tester,
        signedIn: () => tries++ > 0,
      );
      await pressCollectionStar(context, freeBook);
      await tester.pumpAndSettle();

      expect(favorites.toggled, [collectionFavoriteId(freeBook.slug)]);
    });
  });

  group('panes', () {
    testWidgets('/my-likes shows the My Likes preview, not the Library one', (
      tester,
    ) async {
      wide(tester);
      final container = ProviderContainer(
        overrides: [
          webVisitorProvider.overrideWithValue(true),
          visitorTopGamesProvider.overrideWith((_) async => const []),
        ],
      );
      addTearDown(container.dispose);
      container.read(libraryDestinationRequestProvider.notifier).state = (
        1,
        kMyLikesDestinationId,
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: resolveDesktopTabContent(
              const DesktopTab(id: 'lib', kind: TabKind.library, title: 'L'),
            ),
          ),
        ),
      );
      expect(cardOf(VisitorGateAction.myLikes), findsOneWidget);
      expect(find.text('Sign in to see your liked games'), findsOneWidget);
      expect(find.byType(LibraryVisitorPage), findsNothing);

      container.read(libraryDestinationRequestProvider.notifier).state = null;
      await tester.pump();
      expect(find.byType(LibraryVisitorPage), findsOneWidget);
    });

    test(
      'opening the Library drops a visitor\'s waiting /my-likes request',
      () {
        for (final visitor in [true, false]) {
          final container = ProviderContainer(
            overrides: [webVisitorProvider.overrideWithValue(visitor)],
          );
          addTearDown(container.dispose);
          container.read(libraryDestinationRequestProvider.notifier).state = (
            1,
            kMyLikesDestinationId,
          );
          openDesktopPaneFromContainer(container, DesktopPane.library);
          expect(
            container.read(libraryDestinationRequestProvider),
            visitor ? isNull : (1, kMyLikesDestinationId),
            reason: 'visitor: $visitor',
          );
        }
      },
    );

    testWidgets('a private tab without a page of its own shows the card', (
      tester,
    ) async {
      wide(tester);
      const previews = {
        TabKind.referrals: VisitorGateAction.inviteFriends,
        TabKind.points: VisitorGateAction.inviteFriends,
      };
      for (final MapEntry(:key, :value) in previews.entries) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [webVisitorProvider.overrideWithValue(true)],
            child: MaterialApp(
              home: resolveDesktopTabContent(
                DesktopTab(id: key.name, kind: key, title: key.name),
              ),
            ),
          ),
        );
        expect(cardOf(value), findsOneWidget, reason: key.name);
      }
    });
  });

  test('the heart above a round lists its players, compatriots first', () {
    PlayerCard card(String name, int id, String country, int rating) =>
        PlayerCard(
          name: name,
          federation: country,
          title: '',
          rating: rating,
          countryCode: country,
          team: null,
          fideId: id,
        );
    GamesTourModel game(
      String id,
      PlayerCard white,
      PlayerCard black, {
      GameStatus status = GameStatus.ongoing,
      String? lastMove,
    }) => GamesTourModel(
      gameId: id,
      whitePlayer: white,
      blackPlayer: black,
      whiteTimeDisplay: '',
      blackTimeDisplay: '',
      whiteClockCentiseconds: 0,
      blackClockCentiseconds: 0,
      gameStatus: status,
      lastMove: lastMove,
      roundId: 'r',
      tourId: 't',
    );
    final players = roundPlayers([
      game(
        'a',
        card('Peng', 1, 'CN', 2514),
        card('Lu', 2, 'US', 2203),
        lastMove: 'e2e4',
      ),
      game(
        'b',
        card('Iniyan', 3, 'IN', 2590),
        // Nobody can follow a player FIDE does not know.
        card('Guest', 0, 'US', 0),
        status: GameStatus.whiteWins,
        lastMove: 'e2e4',
      ),
      // Paired, not played yet.
      game('c', card('Zhao', 4, 'AU', 2415), card('Peng', 1, 'CN', 2514)),
    ], 'us');
    expect(
      [for (final row in players) row.player.name],
      ['Lu', 'Iniyan', 'Peng', 'Zhao'],
    );
    expect([for (final row in players) row.live], [true, false, true, false]);
    expect(players[1].note, 'Won this round');
    expect(players[3].note, isNull);
  });

  testWidgets('Not now takes back the players picked above a round', (
    tester,
  ) async {
    wide(tester);
    final kept = <String, String>{};
    late BuildContext context;
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerPhotoProvider.overrideWith((ref, id) async => null),
          webSetupStoreProvider.overrideWith(
            (_) => WebSetupStore(
              read: (key) => kept[key],
              write: (key, value) => kept[key] = value,
            ),
          ),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (c, r, _) {
              context = c;
              ref = r;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    const player = WebSetupPlayer(fideId: '3', name: 'Iniyan, Pa');
    var closed = false;
    final result = showVisitorPlayerPicks(context, const [
      (player: player, note: null, live: false),
    ], onKeep: (_) {}).whenComplete(() => closed = true);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(WebSetupPlayerLine));
    await tester.pumpAndSettle();
    expect(ref.read(webVisitorPicksProvider).single.fideId, '3');
    expect(closed, isFalse);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(await result, isFalse);
    expect(ref.read(webVisitorPicksProvider), isEmpty);
    expect(ref.read(webSetupStoreProvider.notifier).takePicks(), isNull);
  });

  testWidgets('Botvinnik in the browser uses the visitor sheet', (
    tester,
  ) async {
    wide(tester);
    debugBotvinnikUsesVisitorGate = true;
    late BuildContext context;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: FTheme(
            data: FThemes.zinc.dark,
            child: Builder(
              builder: (c) {
                context = c;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      ),
    );
    final result = showBotvinnikSignIn(context);
    await tester.pumpAndSettle();
    expect(cardOf(VisitorGateAction.botvinnik), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(await result, isFalse);
  });
}

class _BotvinnikOn extends BotvinnikEnabledNotifier {
  @override
  Future<bool> build() async => true;
}
