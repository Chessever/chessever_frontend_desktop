import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/desktop/widgets/desktop_endgame_board_overlay.dart';
import 'package:chessever/desktop/state/board_eval.dart';
import 'package:chessever/desktop/events/live_games.dart';
import 'package:chessever/desktop/shell/desktop_shell.dart';
import 'package:chessever/desktop/shell/desktop_tab_bar.dart';
import 'dart:convert';
import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/widgets/desktop_rankings_button.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart'
    show shouldStreamProvider;
import 'package:country_picker/country_picker.dart';
import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/news/news_content.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/news/news_repository.dart';
import 'package:chessever/desktop/panes/desktop_news_pane.dart';
import 'package:chessever/desktop/panes/inbox_pane.dart';
import 'package:chessever/desktop/panes/favorites_pane.dart';
import 'package:chessever/desktop/panes/friend_rewards.dart';
import 'package:chessever/desktop/panes/players_pane.dart';
import 'package:chessever/desktop/panes/repertoire_pane.dart';
import 'package:chessever/desktop/panes/settings_pane.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_feed.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/setup/account_visitor_pages.dart';
import 'package:chessever/desktop/setup/favorites_visitor_page.dart';
import 'package:chessever/desktop/setup/library_visitor_page.dart';
import 'package:chessever/desktop/setup/repertoire_visitor_page.dart';
import 'package:chessever/desktop/setup/visitor_picks.dart';
import 'package:chessever/desktop/setup/web_setup.dart';
import 'package:chessever/desktop/services/editorial/inbox_provider.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_registry.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/repository/authentication/model/app_user.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/repository/local_storage/local_storage_repository.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/favorites/favorite_players_provider.dart';
import 'package:chessever/screens/favorites/provider/favorites_mode_provider.dart';
import 'package:chessever/screens/favorites/story/favorite_stories_provider.dart';
import 'package:chessever/screens/favorites/story/favorite_story.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart'
    show loadPremiumSerif;
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../inbox_fakes.dart';
import 'settings_page_test_support.dart';
import 'support/collections_fakes.dart';
import 'support/current_broadcast_games.dart';
import 'support/phone_screenshots.dart';
import 'support/watch_library_fixture.dart';

/// One test per main screen: it opens at desktop and phone width without an
/// error or an overflow. A new main screen gets a line here; how a screen
/// looks does not.
void main() {
  setUpAll(() async {
    await loadPhoneFonts();
    // Loaded by a page itself, it could arrive after the page is gone.
    await loadPremiumSerif();
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final screens = <String, Future<void> Function(WidgetTester, Size)>{
    'Events': _mountEvents,
    'News': _mountNews,
    'Inbox': _mountInbox,
    'Referral contest':
        (tester, size) => _mountVisitorExample(
          tester,
          size,
          const ReferralContest(visitor: true),
        ),
    'Repertoire': _mountRepertoire,
    'Favorites': _mountFavorites,
    'Favorites for a visitor': _mountVisitorFavorites,
    'Library for a visitor': _mountVisitorLibrary,
    'Repertoire for a visitor': _mountVisitorRepertoire,
    'Inbox for a visitor':
        (tester, size) =>
            _mountVisitorExample(tester, size, const InboxVisitorPage()),
    'Profile for a visitor':
        (tester, size) =>
            _mountVisitorExample(tester, size, const ProfileVisitorPage()),
    'Settings': _mountSettings,
    'Rankings': (tester, size) => _mountRankings(tester, size, '/rankings'),
    'Live': (tester, size) async {
      await _mountSitePage(tester, size, SitePage.live);
      final board = find.byType(DesktopEndgameBoard);
      final first = tester.widget<DesktopEndgameBoard>(board).fen;
      await tester.tap(find.byKey(const ValueKey('second')));
      await tester.pumpAndSettle();
      final second = tester.widget<DesktopEndgameBoard>(board).fen;
      expect(second, isNot(first));
      final notation = find.byType(NotationLadderView);
      final toggle = find.byKey(const ValueKey('notation-layout-toggle'));
      final before =
          tester
              .widget<NotationLadderView>(notation)
              .layoutModeController!
              .value;
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(
        tester.widget<NotationLadderView>(notation).layoutModeController!.value,
        isNot(before),
      );
      expect(tester.widget<DesktopEndgameBoard>(board).fen, second);
    },
    'Watch': (tester, size) => _mountSitePage(tester, size, SitePage.watch),
    'Apps': (tester, size) => _mountSitePage(tester, size, SitePage.apps),
  };
  for (final MapEntry(key: name, value: mount) in screens.entries) {
    testWidgets('$name opens at desktop and phone width', (tester) async {
      await http.runWithClient(() async {
        for (final size in const [Size(1280, 820), Size(375, 760)]) {
          await mount(tester, size);
          expect(tester.takeException(), isNull, reason: '$name at $size');
          // Toasts and prompts leave timers; let them run out.
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 5));
        }
      }, () => _siteClient);
    });
  }

  testWidgets(
    'country tabs defer games, preserve the ranking and gate the chosen board',
    (tester) async {
      for (final size in const [Size(1280, 820), Size(375, 760)]) {
        final games = _CountryGames();
        final subscription = FakeSubscription(freeSubscription);
        final account = StateProvider((_) => DesktopEntitlementSnapshot.guest);
        const path = '/chess-players/country/uzbekistan?list=rapid&scope=all';
        final container = await _mountRankings(
          tester,
          size,
          path,
          overrides: [
            currentBroadcastGames,
            gameRepositoryProvider.overrideWithValue(games),
            shouldStreamProvider.overrideWith((_) => false),
            boardSettingsProviderNew.overrideWith(
              () => RecordingBoardSettings(
                const BoardSettingsNew(showEvaluationBar: false),
              ),
            ),
            engineSettingsProviderNew.overrideWith(
              () => RecordingEngineSettings(
                const EngineSettings(showEngineGauge: false),
              ),
            ),
            subscriptionProvider.overrideWith((_) => subscription),
            desktopEntitlementProvider.overrideWith(
              (ref) => ref.watch(account),
            ),
            effectiveCountryProvider.overrideWithValue(
              AsyncData(CountryService().findByCode('AZ')!),
            ),
          ],
        );
        final id = container.read(desktopTabsProvider).active!.id;
        RankingsLocation current() =>
            container.read(rankingsLocationByTabProvider)[id]!;
        final gates = <DesktopAccessContext?>[];
        addTearDown(
          registerDesktopPaywallPresenter(container, (
            decision, {
            context,
            resume,
            required surface,
          }) async {
            gates.add(context);
            return false;
          }),
        );
        Future<void> select(int index) async {
          final tabs =
              size.width < 700
                  ? find.byType(DesktopRankingsTab)
                  : find.descendant(
                    of: find.byType(DesktopSegmentedTabs<RankingsPage>),
                    matching: find.byType(FButton),
                  );
          await tester.tap(tabs.at(index));
          await tester.pumpAndSettle();
        }

        expect(current().page, RankingsPage.country);
        await select(1);
        expect(current().page, RankingsPage.countryNews);
        expect(games.reads, isEmpty);
        await select(2);
        expect(current().page, RankingsPage.countryGames);
        expect(games.reads, ['UZB']);
        final card = find.byType(LiveDesktopGameCard).first;
        expect(gates, isEmpty);
        for (final signedIn in [false, true]) {
          if (signedIn) {
            container
                .read(account.notifier)
                .state = const DesktopEntitlementSnapshot(accountId: 'member');
            await tester.pump();
          }
          await tester.tap(card);
          await tester.pumpAndSettle();
          expect(container.read(desktopTabsProvider).active!.id, id);
          expect(gates.last?.origin, DesktopDiscoveryOrigin.countrymen);
          expect(gates.last?.rankingGame, (federation: 'UZB', gameId: 'UZB-1'));
        }
        expect(gates, hasLength(2));
        expect(games.hydrated, isEmpty);
        subscription.set(premiumSubscription);
        await tester.pump();
        await tester.tap(card);
        await tester.pumpAndSettle();
        final board = container.read(desktopTabsProvider).active!;
        expect(games.hydrated, contains('UZB-1'));
        expect(
          container.read(boardTabGameArgsByTabIdProvider)[board.id]?.gameId,
          'UZB-1',
        );
        expect(gates, hasLength(2));
        container.read(desktopTabsProvider.notifier).goBack();
        await tester.pumpAndSettle();
        expect(
          container.read(desktopTabsProvider).active?.kind,
          TabKind.rankings,
        );
        expect(current().page, RankingsPage.countryGames);
        await select(0);
        expect(rankingsUri(current()).toString(), path);
        expect(container.read(temporaryCountryProvider), isNull);
        expect(
          container.read(effectiveCountryProvider).requireValue.countryCode,
          'AZ',
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 5));
      }
    },
  );

  group('unsaved input survives switching tabs:', () {
    testWidgets(
      'Home and workspace editors retain the same elements across activation and final close',
      (tester) async {
        final tabs = DesktopTabsNotifier();
        addTearDown(tabs.dispose);
        final screenshot = GlobalKey();
        Future<void> render() => tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: DesktopWorkspaceStack(
                  tabs: tabs.state.tabs,
                  activeId: tabs.state.activeId,
                  feedbackScreenshotKey: screenshot,
                  contentBuilder:
                      (tab) => TextField(key: ValueKey('editor:${tab.id}')),
                ),
              ),
            ),
          ),
        );
        await render();
        final home = find.byKey(const ValueKey('editor:tournaments-default'));
        await tester.enterText(home, 'Home filter preserved');
        final homeElement = tester.element(home);
        final library = tabs.open(TabKind.library);
        await render();
        final editor = find.byKey(ValueKey('editor:$library'));
        await tester.enterText(editor, 'Unsaved workspace input');
        final workspaceElement = tester.element(editor);
        tabs.showHome();
        await render();
        expect(tester.element(home), same(homeElement));
        expect(find.text('Home filter preserved'), findsOneWidget);
        expect(find.text('Unsaved workspace input'), findsNothing);
        expect(
          find.byKey(ValueKey('editor:$library'), skipOffstage: false),
          findsOneWidget,
        );
        tabs.activate(library);
        await render();
        expect(tester.element(editor), same(workspaceElement));
        expect(find.text('Unsaved workspace input'), findsOneWidget);
        tabs.close(library);
        await render();
        expect(tester.element(home), same(homeElement));
        expect(find.text('Home filter preserved'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    // A visit that starts on another page never builds Home's feed behind it:
    // Home builds the first time it is shown, then stays like every slot.
    testWidgets('Home builds only once it is shown', (tester) async {
      final tabs = DesktopTabsNotifier();
      addTearDown(tabs.dispose);
      final library = tabs.open(TabKind.library);
      var homeBuilds = 0;
      Future<void> render({bool arrivalPending = false}) => tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: DesktopWorkspaceStack(
                tabs: tabs.state.tabs,
                activeId: tabs.state.activeId,
                arrivalPending: arrivalPending,
                feedbackScreenshotKey: GlobalKey(),
                contentBuilder: (tab) {
                  if (tab.id == 'tournaments-default') homeBuilds++;
                  return Text('page:${tab.id}');
                },
              ),
            ),
          ),
        ),
      );
      await render();
      expect(find.text('page:$library'), findsOneWidget);
      expect(
        find.text('page:tournaments-default', skipOffstage: false),
        findsNothing,
      );
      tabs.showHome();
      await render();
      expect(find.text('page:tournaments-default'), findsOneWidget);
      tabs.activate(library);
      await render();
      // Kept once built.
      expect(
        find.text('page:tournaments-default', skipOffstage: false),
        findsOneWidget,
      );
      expect(homeBuilds, greaterThan(0));
    });

    testWidgets('no page shows until the browser address is routed', (
      tester,
    ) async {
      final tabs = DesktopTabsNotifier();
      addTearDown(tabs.dispose);
      Future<void> render({required bool pending}) => tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: DesktopWorkspaceStack(
                tabs: tabs.state.tabs,
                activeId: tabs.state.activeId,
                arrivalPending: pending,
                feedbackScreenshotKey: GlobalKey(),
                contentBuilder: (tab) => Text('page:${tab.id}'),
              ),
            ),
          ),
        ),
      );
      await render(pending: true);
      expect(
        find.text('page:tournaments-default', skipOffstage: false),
        findsNothing,
      );
      // The address routed to another page: Home is still never built.
      final events = tabs.open(TabKind.events);
      await render(pending: false);
      expect(find.text('page:$events'), findsOneWidget);
      expect(
        find.text('page:tournaments-default', skipOffstage: false),
        findsNothing,
      );
    });
  });

  testWidgets('a screen reader opens a tab, and closes it only with its X', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final tabs = container.read(desktopTabsProvider.notifier);
    tabs.open(TabKind.rankings, title: 'Rankings');
    tabs.open(TabKind.library, title: 'Library');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: SizedBox(height: 46, child: DesktopTabBar())),
        ),
      ),
    );

    tester.semantics.tap(find.semantics.byLabel('Rankings'));
    await tester.pump();
    expect(tabs.currentState.active?.title, 'Rankings');
    expect(tabs.currentState.tabs, hasLength(2));

    tester.semantics.tap(find.semantics.byLabel('Close Library'));
    await tester.pump(const Duration(seconds: 5));
    expect(tabs.currentState.tabs.single.title, 'Rankings');
    semantics.dispose();
  });
}

Future<void> _mountSettings(WidgetTester tester, Size size) async {
  _size(tester, size);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: settingsPreviewOverrides(const SettingsPreviewState()),
      child: _frame(size, const SettingsPane()),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _frame(Size size, Widget child, {bool? compact}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  // The browser build's font, so the shots read like app.chessever.com.
  theme: AppTheme.darkTheme.copyWith(
    textTheme: AppTheme.darkTheme.textTheme.apply(
      fontFamily: 'packages/forui/Inter',
    ),
  ),
  home: Builder(
    builder: (context) {
      ResponsiveHelper.init(context);
      return FTheme(
        data: FThemes.zinc.dark,
        child: FToaster(
          child: Scaffold(
            backgroundColor: kBackgroundColor,
            body: CompactWebLayout(
              enabled: compact ?? size.width < 600,
              child: RepaintBoundary(key: phoneShotKey, child: child),
            ),
          ),
        ),
      );
    },
  ),
);

void _size(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

Map<String, dynamic> _newsRow(int id, String title, String day) => {
  'id': id,
  'title': title,
  'summary': 'The deciding games of the day, and what they mean.',
  'content':
      'Round $id brought the decisive games. The leaders traded blows '
      'in a sharp Sicilian before agreeing to a draw on move 41.\n\n'
      'Behind them the chasing pack closed in, with three players now '
      'half a point back going into the final day.',
  'source_url': null,
  'image_url': null,
  'status': 'published',
  'published_at': day,
  'created_at': day,
  'updated_at': day,
  'feed_published_at': day,
  'group_article_count': 1,
  'group_broadcast_id': null,
};

final _newsRows = [
  for (var i = 8; i >= 1; i--)
    _newsRow(i, switch (i % 4) {
      0 => 'Carlsen wins the World Rapid after a dramatic final round',
      1 => 'Oro reaches 5/5 at the Sunway Sitges Open',
      2 => 'Svane clinches the Masters with a round to spare',
      _ => 'Hastings Masters: the leaders draw, the pack closes in',
    }, '2026-12-${(i + 1).toString().padLeft(2, '0')}T10:00:00Z'),
];

Future<void> _mountNews(WidgetTester tester, Size size) async {
  _size(tester, size);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        desktopNewsCatalogFactoryProvider.overrideWithValue(
          () => NewsCatalogRepository(
            fetchOwn:
                (offset, limit) async =>
                    _newsRows.skip(offset).take(limit).toList(),
            fetchPartners: (_, _) async => const [],
          ),
        ),
        desktopNewsArticleLoaderProvider.overrideWithValue((link) async {
          final row =
              _newsRows.where((row) => row['id'] == link.id).firstOrNull;
          return row == null ? null : normalizeNewsRow(row);
        }),
        desktopNewsGroupRepositoryProvider.overrideWithValue(
          NewsGroupRepository(
            fetchAnchor: (_) async => null,
            fetchRows: (_, _, _, _) async => const [],
          ),
        ),
      ],
      child: _frame(size, const DesktopNewsPane(tabId: 'news')),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _mountInbox(
  WidgetTester tester,
  Size size, {
  bool failFetch = false,
}) async {
  _size(tester, size);
  final source = FakeInboxSource();
  final cache = FakeInboxCache();
  final controller = InboxController(
    ownerId: inboxOwnerA,
    source: source,
    cache: cache,
  );
  await controller.start();
  // The cached list stays; the next sync fails and says so inline.
  source.failFetch = failFetch;
  final container = ProviderContainer(
    overrides: [inboxProvider.overrideWith((ref) => controller)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      key: UniqueKey(),
      container: container,
      child: _frame(size, const InboxPane()),
    ),
  );
  await tester.pumpAndSettle();
}

class _EmptyFeed extends RepertoireFeedNotifier {
  @override
  RepertoireFeedState build(RepertoireFeedKey arg) =>
      const RepertoireFeedState(loaded: true);
}

const _account = 'user-1';

/// Also picks a player and takes them out again: what the browser holds is all
/// that brings the picks to the account.
Future<void> _mountFavorites(WidgetTester tester, Size size) async {
  _size(tester, size);
  const names = {
    1: 'Carlsen, Magnus',
    2: 'Vachier-Lagrave, Maxime',
    3: 'Praggnanandhaa, Rameshbabu',
  };
  PlayerCard card(int id) => PlayerCard(
    name: names[id]!,
    federation: 'NOR',
    title: 'GM',
    rating: 2804,
    countryCode: 'NO',
    team: null,
    fideId: id,
  );
  StoryGame game(int id, int number, {bool playing = false}) => StoryGame(
    isWhite: true,
    game: GamesTourModel(
      gameId: '$id-$number',
      source: GameSource.supabase,
      whitePlayer: card(id),
      blackPlayer: card(id == 1 ? 2 : 1),
      whiteTimeDisplay: '02:39',
      blackTimeDisplay: '00:46',
      whiteClockCentiseconds: 15900,
      blackClockCentiseconds: 4600,
      gameStatus: playing ? GameStatus.ongoing : GameStatus.draw,
      roundId: 'round',
      roundSlug: 'round-$number',
      tourId: 'event',
    ),
  );
  final live = game(1, 12, playing: true);
  final container = ProviderContainer(
    overrides: [
      currentUserProvider.overrideWithValue(null),
      favoritePlayersNotifierProvider.overrideWith(_Favorites.new),
      favoriteStoriesProvider.overrideWith(
        () => _Stories(
          FavoriteStories(
            stories: [
              for (final id in names.keys)
                FavoriteStory(
                  player: StoryPlayer(
                    name: names[id]!,
                    fideId: id,
                    federation: 'NOR',
                    rating: 2804,
                  ),
                  line: const StoryLine(
                    'Unbeaten in 11 games today',
                    weight: 1,
                  ),
                  games: [
                    for (var i = 1; i < 12; i++) game(id, i),
                    if (id == 1) live,
                  ],
                  live: id == 1 ? live : null,
                ),
            ],
            suggestions: const [],
            liveBatch: LiveGamesBatchKey(scopeId: 'test', gameIds: const []),
          ),
        ),
      ),
      selectedFavoritesModeProvider.overrideWith(
        (_) => FavoritesScreenMode.favorites,
      ),
      shouldStreamProvider.overrideWith((_) => false),
      playerPhotoProvider.overrideWith((_, _) async => null),
      boardSettingsProviderNew.overrideWith(
        () => RecordingBoardSettings(const BoardSettingsNew()),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        builder:
            (context, child) =>
                FTheme(data: context.chessColors.forui, child: child!),
        home: const Scaffold(body: FavoritesPane()),
      ),
    ),
  );
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
  // Everybody is on the page, and a card opens on its games.
  await tester.tap(find.textContaining('Carlsen').first);
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
  expect(find.byType(DesktopEndgameBoard), findsWidgets);
}

class _Favorites extends FavoritePlayersNotifier {
  @override
  Future<FavoritePlayersState> build() async => FavoritePlayersState(
    players: [
      for (final (id, name) in [
        (1, 'Carlsen, Magnus'),
        (2, 'Vachier-Lagrave, Maxime'),
        (3, 'Praggnanandhaa, Rameshbabu'),
      ])
        PlayerStandingModel(
          countryCode: 'NOR',
          title: 'GM',
          name: name,
          score: 2804,
          scoreChange: 0,
          matchScore: null,
          fideId: id,
        ),
    ],
  );
}

class _Stories extends FavoriteStoriesNotifier {
  _Stories(this.stories);

  final FavoriteStories stories;

  @override
  Future<FavoriteStories> build() async => stories;
}

Future<void> _mountVisitorFavorites(WidgetTester tester, Size size) async {
  _size(tester, size);
  final kept = <String, String>{};
  WebSetupStore store() => WebSetupStore(
    read: (key) => kept[key],
    write: (key, value) => kept[key] = value,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        webSetupStoreProvider.overrideWith((_) => store()),
        playerPhotoProvider.overrideWith((_, _) async => null),
        webSetupPlayersProvider.overrideWith(
          (_, _) async => const [
            WebSetupPlayer(fideId: '1', name: 'First, A', title: 'GM'),
            WebSetupPlayer(fideId: '2', name: 'Second, B', rating: 2700),
          ],
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(body: FavoritesVisitorPage()),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.bySemanticsLabel('Follow Second, B'));
  await tester.pumpAndSettle();
  expect(store().takePicks()!.players.single.fideId, '2');
  await tester.tap(find.bySemanticsLabel('Remove Second, B'));
  await tester.pump(const Duration(milliseconds: 300));
  expect(store().takePicks(), isNull);
}

/// Also saves a game: what the browser holds is all that brings it to the
/// account.
Future<void> _mountVisitorLibrary(WidgetTester tester, Size size) async {
  _size(tester, size);
  final kept = <String, String>{};
  WebSetupStore store() => WebSetupStore(
    read: (key) => kept[key],
    write: (key, value) => kept[key] = value,
  );
  final games = visitorTopGames({
    'games': [
      for (final id in ['a', 'b'])
        {
          'id': id,
          'round_id': 'r',
          'round_slug': 'round-1',
          'tour_id': 't',
          'tour_slug': 't',
          'event_name': 'An Open with a rather long name 2026/27',
          'status': '1-0',
          'fen': '8/6r1/8/4R3/kp1NPK2/7P/8/8 b - - 3 63',
          'last_move': 'g3f4',
          'last_move_time': '2026-12-17T12:00:00Z',
          'players': [
            for (final side in ['White', 'Black'])
              {
                'name': '$side$id, X',
                'title': 'GM',
                'rating': 2600,
                'fideId': 1,
                'fed': 'NED',
                'clock': 0,
              },
          ],
        },
    ],
  });
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        webSetupStoreProvider.overrideWith((_) => store()),
        visitorTopGamesProvider.overrideWith((_) async => games),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(body: LibraryVisitorPage()),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.bySemanticsLabel('Save Whitea – Blacka'));
  await tester.pump(const Duration(milliseconds: 400));
  expect(store().takeGames(), ['a']);
  await tester.tap(find.bySemanticsLabel('Remove Whitea – Blacka').last);
  await tester.pump(const Duration(milliseconds: 400));
  expect(store().takeGames(), isEmpty);
}

/// Also follows an opening: it lands in the browser's signed-out Repertoire,
/// which the account takes over.
Future<void> _mountVisitorRepertoire(WidgetTester tester, Size size) async {
  _size(tester, size);
  final prefs = (await SharedPreferencesService.instance.ensureInitialized())!;
  await prefs.clear();
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      key: UniqueKey(),
      container: container,
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(body: RepertoireVisitorPage()),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
  await tester.enterText(find.byType(EditableText), 'caro');
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.bySemanticsLabel('Follow Caro-Kann defence').first);
  await tester.pump();
  // The line plays out and rests on its last move.
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 350));
  }
  expect(
    RepertoireState.decode(
      prefs.getString(repertoireOpeningsStorageKey(null)),
    ).openings.single.selection.movePath,
    ['e4', 'c6'],
  );
  expect(
    tester
        .widgetList<RepertoireBoard>(find.byType(RepertoireBoard))
        .first
        .lastMove
        ?.uci,
    'c7c6',
  );
}

Future<void> _mountVisitorExample(
  WidgetTester tester,
  Size size,
  Widget page,
) async {
  _size(tester, size);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(theme: AppTheme.darkTheme, home: Scaffold(body: page)),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _mountRepertoire(
  WidgetTester tester,
  Size size, {
  bool compact = false,
}) async {
  _size(tester, size);
  final prefs = (await SharedPreferencesService.instance.ensureInitialized())!;
  await prefs.clear();
  final najdorf = [
    'e4',
    'c5',
    'Nf3',
    'd6',
    'd4',
    'cxd4',
    'Nxd4',
    'Nf6',
    'Nc3',
    'a6',
  ];
  final carlsbad = ['d4', 'd5', 'c4', 'e6', 'Nc3', 'Nf6', 'cxd5', 'exd5'];
  await prefs.setString(
    repertoireOpeningsStorageKey(_account),
    RepertoireState(
      openings: [
        RepertoireOpening.fromJson({
          'eco': 'B90',
          'label': 'Sicilian Najdorf',
          'moves': najdorf,
          'aggregate': false,
        })!,
      ],
    ).encode(),
  );
  await prefs.setString(
    repertoirePositionsStorageKey(_account),
    encodeRepertoirePositions([
      RepertoirePosition.fromJson({
        'fen': repertoireLineEnd(carlsbad)!.fen,
        'title': 'Carlsbad',
        'moves': carlsbad,
      })!,
    ]),
  );
  final container = ProviderContainer(
    overrides: [
      currentUserProvider.overrideWithValue(
        AppUser(id: _account, createdAt: DateTime.utc(2026)),
      ),
      subscriptionProvider.overrideWith(
        (ref) => FakeSubscription(premiumSubscription),
      ),
      repertoireFeedProvider.overrideWith(_EmptyFeed.new),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      key: UniqueKey(),
      container: container,
      child: _frame(size, const RepertoirePane(tabId: 'tab'), compact: compact),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

class _FavoriteEvents extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => const [];
}

Future<void> _mountEvents(
  WidgetTester tester,
  Size size, {
  bool? compact,
}) async {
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
                  'title': 'Chess Festival with a rather long name 2026/27 $i',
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

String _watchLibrary() => watchLibraryJson([
  for (final (i, title)
      in const ['Tata Steel Chess 2027', 'London Chess Classic 2026'].indexed)
    watchEventJson(
      id: 'tour:event-$i',
      name: title,
      videos: [
        for (final (language, code) in [('English', 'en'), ('Spanish', 'es')])
          if (i.isEven || code == 'en')
            watchVideoJson(
              path: '/watch/tour/event-$i/$code',
              title: '$title · $language commentary',
              language: code,
              languageLabel: language,
              sessionKey: 'time:$i',
              sessionLabel: '',
              sessionTime: '2026-12-0${i + 1}T14:00:00Z',
            ),
      ],
    ),
]);

final _siteClient = MockClient((request) async {
  final path = request.url.path;
  if (path == '/_rankings/api/watch/streams') {
    return http.Response(
      _watchLibrary(),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
  return http.Response('', 404);
});

Future<void> _mountSitePage(
  WidgetTester tester,
  Size size,
  SitePage page, {
  Uri? location,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final app = ProviderScope(
    overrides: [
      if (page == SitePage.live) ...[
        boardEvalProvider.overrideWith(
          (ref, fen) => BoardEvalNotifier(
            ref,
            fen,
            const BoardEvalConfig(
              enabled: false,
              searchTimeIndex: 0,
              principalVariationIndex: 0,
            ),
          ),
        ),
        liveGamesFeedProvider.overrideWith(
          (_) => Stream.value([
            {
              'slug': 'open',
              'title': 'Open',
              'games': [
                {
                  'id': 'first',
                  'player_white': 'White',
                  'player_black': 'Black',
                  'pgn': '1. e4 e5 *',
                },
                {
                  'id': 'second',
                  'player_white': 'Adams',
                  'player_black': 'Jones',
                  'pgn': '1. d4 Nf6 2. c4 *',
                },
              ],
            },
          ]),
        ),
        boardSettingsProviderNew.overrideWith(
          () => RecordingBoardSettings(const BoardSettingsNew()),
        ),
        engineSettingsProviderNew.overrideWith(
          () => RecordingEngineSettings(
            const EngineSettings(showEngineGauge: false),
          ),
        ),
      ],
    ],
    child: MaterialApp(
      theme: ThemeData.dark().copyWith(
        textTheme: ThemeData.dark().textTheme.apply(
          fontFamily: 'packages/forui/Inter',
        ),
      ),
      home: Scaffold(
        backgroundColor: kBackgroundColor,
        body: CompactWebLayout(
          enabled: size.width < 600,
          child: RepaintBoundary(
            key: phoneShotKey,
            child: SitePageView(
              key: ValueKey((page, location)),
              document: sitePageDocument(page),
              location: location,
              onOpenLink: (_, _) async {},
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

const _names = [
  'Carlsen, Magnus',
  'Nakamura, Hikaru',
  'Caruana, Fabiano',
  'Gukesh D',
  'Erigaisi Arjun',
  'Abdusattorov, Nodirbek',
  'Firouzja, Alireza',
  'So, Wesley',
  'Giri, Anish',
  'Praggnanandhaa R',
  'Keymer, Vincent',
  'Wei, Yi',
];

http.Client _rankingsClient() => MockClient((request) async {
  final last = request.url.pathSegments.last;
  final body = switch (last) {
    'overview' => {
      'ratedPlayers': 2540,
      'grandmasters': 18,
      'women': 190,
      'juniors': 271,
      'dataMonth': 'December 2026',
      'topRatedPlayerName': 'Carlsen, Magnus',
      'topRatedPlayerRating': 2830,
      'topTenAverage': 2630,
      'newsCount': 3,
      'events': [],
    },
    'news' => {'totalCount': 0, 'pageSize': 24, 'items': []},
    'memorial' => {
      'launchCount': 1,
      'contributionUrl': 'https://example.com/contribute',
      'players': [
        for (final (i, name)
            in [
              'Fischer, Robert James',
              'Tal, Mikhail',
              'Petrosian, Tigran',
            ].indexed)
          {
            'rank': i + 1,
            'name': name,
            'title': 'GM',
            'lastFederationCode': 'USA',
            'federationName': 'United States of America',
            'peakRating': 2785 - i * 40,
            'born': '19${43 - i}-03-09',
            'died': '2008-01-17',
            'peakDate': '1972-07-01',
          },
      ],
    },
    'federations' => {
      'federations': [
        for (final (i, (code, name))
            in const [
              ('USA', 'United States of America'),
              ('IND', 'India'),
              ('NOR', 'Norway'),
              ('CHN', 'China'),
              ('FRA', 'France'),
              ('GER', 'Germany'),
              ('UZB', 'Uzbekistan'),
              ('NED', 'Netherlands'),
              ('ARM', 'Armenia'),
              ('POL', 'Poland'),
              ('ESP', 'Spain'),
              ('HUN', 'Hungary'),
            ].indexed)
          {
            'code': code,
            'name': name,
            'slug': name.toLowerCase().replaceAll(' ', '-'),
            'rank': i + 1,
            'topTenAverage': 2740 - i * 9,
          },
      ],
    },
    'search' => {
      'results': [
        {
          'fideId': 1,
          'name': 'Testplayer, Ada',
          'country': 'NOR',
          'rating': 2400,
        },
      ],
    },
    _ => {
      'players': [
        for (final (i, name) in _names.indexed)
          {
            'fideid': 1503014 + i,
            'name': name,
            'title': 'GM',
            'rating': 2830 - i * 12,
            'rapid_rating': 2810 - i * 11,
            'blitz_rating': 2860 - i * 14,
            'peak_rating': 2882 - i * 10,
            'peak_rating_period': '2025-10-01',
            'country': 'NOR',
            'birthday': 1990 + i,
          },
      ],
      'nextCursor': null,
    },
  };
  return http.Response(jsonEncode(body), 200);
});

/// A bundle of its own per test: the flags cache their bytes per bundle,
/// and a load left pending by the last test's clock never finishes here.
class _FreshBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) => rootBundle.load(key);
}

class _CountryGames implements GameRepository {
  final reads = <String>[];
  final hydrated = <String>[];

  @override
  Future<Games> getGameWithPGN(String gameId) async {
    hydrated.add(gameId);
    final rows = await getGamesByCountryAndDate(
      countryCode: gameId.split('-').first,
      date: DateTime(2026, 12, 18),
    );
    return rows.single;
  }

  @override
  Future<List<DateTime>> getDistinctDatesForCountry({
    required String countryCode,
    int minElo = 2000,
    int limit = 30,
    int offset = 0,
    DateTime? before,
  }) async {
    reads.add(countryCode);
    return [DateTime(2026, 12, 18)];
  }

  @override
  Future<List<Games>> getGamesByCountryAndDate({
    required String countryCode,
    required DateTime date,
    int minElo = 2000,
    String? eco,
  }) async => [
    Games(
      id: '$countryCode-1',
      roundId: 'r1',
      roundSlug: 'round-1',
      tourId: 'tour-1',
      tourSlug: 'Open',
      status: '1-0',
      lastMove: 'Qxf7#',
      gameDay: date,
      lastMoveTime: date,
      pgn: '1. e4 e5 2. Qh5 Nc6 3. Bc4 Nf6 4. Qxf7# 1-0',
      players: [
        for (final (i, code) in [countryCode, 'FRA'].indexed)
          Player(
            name: 'Player $i',
            title: 'GM',
            rating: 2600,
            fideId: i + 1,
            fed: code,
            clock: 0,
            team: '',
          ),
      ],
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<ProviderContainer> _mountRankings(
  WidgetTester tester,
  Size size,
  String path, {
  List<Override> overrides = const [],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      rankingsReaderProvider.overrideWithValue(
        RankingsReader(_rankingsClient(), rankingsApiBase(inBrowser: false)),
      ),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await openDesktopWebLocation(Uri.parse(path), container);
  final tabId = container.read(desktopTabsProvider).active!.id;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: ThemeData.dark().copyWith(
          scaffoldBackgroundColor: kBackgroundColor,
        ),
        // Above the navigator, so a shot holds what floats over the page.
        builder:
            (context, child) =>
                RepaintBoundary(key: phoneShotKey, child: child),
        home: FTheme(
          data: FThemes.zinc.dark,
          child: Material(
            color: kBackgroundColor,
            child: DefaultAssetBundle(
              bundle: _FreshBundle(),
              child: CompactWebLayout(
                enabled: size.width < 600,
                child: RankingsPane(tabId: tabId),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  // Let the search debounce run out.
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
  return container;
}
