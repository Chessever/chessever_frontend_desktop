import 'dart:io';
import 'dart:ui' as ui;

import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/desktop/events/phone_event_header.dart'
    show PhoneEventButton;
import 'package:chessever/desktop/panes/player_profile_pane.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/services/fide_rating_history_service.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/compact_web_chrome.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_launch_button.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/credited_player_portrait.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/phone_profile_performance.dart';
import 'package:chessever/desktop/widgets/player_profile_view.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/providers/player_backfill_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/png_asset.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/phone_screenshots.dart';
import 'support/sample_profile_games.dart';

class _Workspace extends StateNotifier<PlayerWorkspaceState>
    implements PlayerWorkspaceNotifier {
  _Workspace() : super(const PlayerWorkspaceState());
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Favorites extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => const [];
}

class _Botvinnik extends BotvinnikEnabledNotifier {
  @override
  Future<bool> build() async => true;
}

Future<void> _profile(
  WidgetTester tester,
  Size size,
  List<String> actions, {
  String name = 'Carlsen, Magnus',
  int fideId = 1503014,
  bool empty = false,
  bool light = false,
  Widget? downloadedDatabaseDetails,
  Map<String, GroupEventCardModel> eventCards = const {},
  List<PlayerEventData> moreEvents = const [],
  Future<PlayerEditorial> Function()? loadEditorial,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  const series = [
    2796,
    2800,
    2802,
    2809,
    2805,
    2810,
    2825,
    2833,
    2837,
    2821,
    2816,
    2825,
    2830,
    2830,
    2818,
    2800,
  ];
  final phone = isCompactWebViewport(size);
  final theme = light ? AppTheme.lightTheme : AppTheme.darkTheme;
  final colors = theme.extension<ChessColors>()!;
  final profile = PlayerProfileView(
    tabId: 'profile',
    args: PlayerProfileArgs(playerName: name, fideId: fideId),
    downloadedDatabaseDetails: downloadedDatabaseDetails,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        favoritePlayersProviderNew.overrideWith(_Favorites.new),
        botvinnikEnabledProvider.overrideWith(_Botvinnik.new),
        phoneHasAccountProvider.overrideWith((_) => false),
        chessPlayerByFideIdProvider.overrideWith((_, _) async => null),
        playerWorkspaceProvider.overrideWith((_) => _Workspace()),
        playerProfileGamesKeyProvider.overrideWith(
          (_, key) => SampleProfileGames(key, empty: empty),
        ),
        gamesListViewModeProvider.overrideWith(
          (_) => GamesListViewMode.gamesCard,
        ),
        twicPlayerStatsProvider.overrideWith(
          (_, _) async => empty ? null : sampleProfileAnalytics,
        ),
        playerTwicEventCardsProvider.overrideWith((_, _) async => eventCards),
        playerEventsKeyProvider.overrideWith(
          (_, _) async => [
            if (!empty)
              PlayerEventData(
                tourId: 'event',
                tourName: 'Invitational',
                gamesPlayed: 9,
                score: 6,
                startDate: DateTime(2026, 1, 15),
                endDate: DateTime(2026, 1, 26),
                dominantTimeControl: 'Classical',
              ),
            ...moreEvents,
          ],
        ),
        playerEditorialProvider.overrideWith(
          (_, _) async =>
              loadEditorial != null
                  ? await loadEditorial()
                  : (
                    birthYear: 1990,
                    accounts: <PlayerPublicAccount>[
                      (
                        provider: 'fide',
                        label: 'FIDE profile · 1503014',
                        url: Uri.https('ratings.fide.com', '/profile/1503014'),
                      ),
                      (
                        provider: 'chesscom',
                        label: 'Chess.com · @MagnusCarlsen',
                        url: Uri.https(
                          'www.chess.com',
                          '/member/MagnusCarlsen',
                        ),
                      ),
                      (
                        provider: 'lichess',
                        label: 'Lichess · @DrNykterstein',
                        url: Uri.https('lichess.org', '/@/DrNykterstein'),
                      ),
                      (
                        provider: 'youtube',
                        label: 'YouTube · @themagnuscarlsen',
                        url: Uri.https('www.youtube.com', '/@themagnuscarlsen'),
                      ),
                    ],
                    about: (
                      summary: [
                        'Norwegian chess grandmaster Magnus Carlsen won his first world championship in 2013.',
                      ],
                      achievements: [
                        (year: '2013', label: 'World Chess Champion'),
                      ],
                      sources: [
                        (
                          label: 'FIDE profile',
                          url: Uri.https(
                            'ratings.fide.com',
                            '/profile/1503014',
                          ),
                        ),
                      ],
                    ),
                    newsCount: 1,
                    news: [
                      (
                        latest: (
                          title: 'Tournament highlights',
                          path: '/news/1/highlights',
                          publishedAt: DateTime.utc(2026, 1, 26),
                        ),
                        imageUrl: null,
                        description: 'Highlights from the latest round.',
                        articles: <PlayerNewsArticle>[],
                      ),
                    ],
                  ),
        ),
        twicProfileSummaryProvider.overrideWith(
          (_, _) async => const TwicProfileSummary(
            gamebasePlayerId: 'player',
            totalGames: 3000,
            totalEvents: 43,
          ),
        ),
        playerProfileDataKeyProvider.overrideWith(
          (_, _) async => PlayerProfileData(
            fideId: fideId,
            name: name,
            federation: 'NOR',
            title: 'GM',
            birthday: null,
            classicalRating: 2838,
            rapidRating: 2830,
            blitzRating: 2880,
          ),
        ),
        fideRatingHistoryProvider.overrideWith(
          (_, _) async => FideRatingHistory({
            for (final type in FideRatingHistoryType.values)
              type: [
                for (final (i, value) in series.indexed)
                  FideRatingHistoryPoint(
                    month: DateTime.utc(2025, i + 1),
                    rating: value + [0, 30, 80][type.index],
                    games: 8,
                  ),
              ],
          }),
        ),
      ],
      child: RepaintBoundary(
        key: phoneShotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme.copyWith(
            textTheme: theme.textTheme.apply(fontFamily: 'Geist'),
          ),
          home: Scaffold(
            backgroundColor: colors.background,
            body: FTheme(
              data: colors.forui,
              child: CompactWebLayout(
                enabled: true,
                child: PhoneWebActions(
                  onSearch: () => actions.add('search'),
                  onBack: () => actions.add('back'),
                  onBotvinnik: () {},
                  onProfile: ({onTodayOptions}) {},
                  onPane: (_) {},
                  child:
                      phone
                          ? Column(
                            children: [
                              Expanded(
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    profile,
                                    const PhoneWorkspaceSearch(),
                                  ],
                                ),
                              ),
                              PhoneWorkspaceDock(
                                tabs: const DesktopTabsState(
                                  activeId: 'profile',
                                  tabs: [
                                    DesktopTab(
                                      id: 'profile',
                                      kind: TabKind.playerProfile,
                                      title: 'Player',
                                    ),
                                  ],
                                ),
                                onSearch: () => actions.add('search'),
                                onEvents: () {},
                                onBotvinnik: () {},
                                onProfile: () {},
                              ),
                            ],
                          )
                          : profile,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 550));
}

void main() {
  testWidgets('the phone player profile keeps the creator photo credit', (
    tester,
  ) async {
    final photo = creatorPortraits['2614324']!;
    final key = NetworkImage(photo.thumbnail);
    final image =
        (await tester.runAsync(() => createTestImage(width: 40, height: 60)))!;
    imageCache.putIfAbsent(
      key,
      () => OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image))),
    );
    addTearDown(() => imageCache.evict(key));
    await _profile(
      tester,
      const Size(390, 850),
      [],
      name: 'Botez, Andrea',
      fideId: 2614324,
    );
    await tester.pumpAndSettle();
    final avatar = find.byType(CreditedPlayerPortrait);
    expect(avatar, findsOneWidget);
    expect(tester.widget<CreditedPlayerPortrait>(avatar).photo, photo);
    await tester.tap(avatar);
    await tester.pumpAndSettle();
    expect(find.text('Photo by MattKC'), findsOneWidget);
    expect(find.text('CC BY-SA 4.0'), findsOneWidget);
    await tester.tap(find.byIcon(FIcons.x).last);
    await tester.pumpAndSettle();
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPhoneFonts);
  for (final size in [const Size(390, 664), const Size(1280, 900)]) {
    testWidgets('recent tournament opens its own broadcast at $size', (
      tester,
    ) async {
      const covered = GroupEventCardModel(
        id: 'group-id',
        title: 'Autumn Open',
        dates: '',
        maxAvgElo: 2700,
        timeUntilStart: '',
        tourEventCategory: TourEventCategory.completed,
        timeControl: 'Classical',
        startDate: null,
        endDate: null,
      );
      await _profile(
        tester,
        size,
        [],
        moreEvents: const [
          PlayerEventData(
            tourId: 'Autumn Open',
            tourName: 'Autumn Open',
            gamesPlayed: 7,
          ),
        ],
        eventCards: const {'Autumn Open': covered},
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlayerProfileView)),
        listen: false,
      );
      final scroll =
          Scrollable.of(tester.element(find.text('Rating history'))).position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pump();
      await tester.tap(find.text('Invitational'));
      await tester.pump();
      expect(container.read(activeTournamentProvider), isNull);
      expect(find.text('Recent tournaments'), findsOneWidget);
      await tester.tap(find.text('Autumn Open'));
      await tester.pump();
      expect(container.read(activeTournamentProvider), covered);
      expect(container.read(activeTabKindProvider), TabKind.tournamentDetail);
      expect(find.text('Recent tournaments'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('View all still opens the profile Events section', (
    tester,
  ) async {
    await _profile(tester, const Size(390, 664), []);
    await tester.ensureVisible(find.text('View all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View all'));
    await tester.pumpAndSettle();
    expect(find.text('Recent tournaments'), findsNothing);
    expect(find.text('Invitational'), findsOneWidget);
  });

  testWidgets('active game filters have a readable count on light profiles', (
    tester,
  ) async {
    await _profile(tester, const Size(390, 850), [], light: true);
    await tester.tap(find.text('2830'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Games').first);
    await tester.pumpAndSettle();
    final badge = find.byWidgetPredicate(
      (widget) =>
          widget is Container &&
          widget.decoration is BoxDecoration &&
          (widget.decoration as BoxDecoration).color == ChessColors.light.error,
    );
    final count = find.descendant(of: badge, matching: find.text('1'));
    expect(
      tester.widget<Text>(count).style?.color,
      ChessColors.light.background,
    );
  });

  testWidgets('phone performance filters stay relative to the player', (
    tester,
  ) async {
    await _profile(tester, const Size(390, 850), []);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlayerProfileView)),
      listen: false,
    );
    const key = PlayerProfileKey(
      source: PlayerProfileDataSource.twic,
      playerName: 'Carlsen, Magnus',
      fideId: 1503014,
    );
    PlayerProfileGamesState games() =>
        container.read(playerProfileGamesKeyProvider(key));
    PhoneProfilePerformance card() =>
        tester.widget(find.byType(PhoneProfilePerformance));

    expect(card().averageOpponent, 2679);
    await tester.tap(find.text('2830'));
    await tester.pumpAndSettle();
    for (final (label, expected) in [
      ('Win Rate', PlayerResultFilter.win),
      ('Draw Rate', PlayerResultFilter.draw),
      ('Loss Rate', PlayerResultFilter.loss),
    ]) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(games().playerResultFilter, expected);
      expect(card().selectedOutcome, expected.name);
      expect(games().filter.timeControl, GameTimeControlFilter.rapid);
    }
    await tester.tap(find.text('Loss Rate'));
    await tester.pumpAndSettle();
    expect(games().playerResultFilter, PlayerResultFilter.all);
    expect(card().selectedOutcome, isNull);
    for (final (label, color, selectedWhite) in [
      ('As White', GameColorFilter.white, true),
      ('As Black', GameColorFilter.black, false),
      ('As Black', GameColorFilter.all, null),
    ]) {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(games().filter.color, color);
      expect(card().selectedWhite, selectedWhite);
      expect(games().filter.timeControl, GameTimeControlFilter.rapid);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('download details remain reachable without public stats', (
    tester,
  ) async {
    await _profile(
      tester,
      const Size(390, 664),
      [],
      empty: true,
      downloadedDatabaseDetails: const Text('View downloaded games'),
    );
    expect(find.byType(PhoneProfilePerformance), findsNothing);
    final link = find.text('View downloaded games');
    await tester.ensureVisible(link);
    await tester.pumpAndSettle();
    expect(link.hitTestable(), findsOneWidget);
  });

  testWidgets('an empty phone profile still has Back', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 664));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var backs = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: FTheme(
            data: FThemes.zinc.dark,
            child: CompactWebLayout(
              enabled: true,
              child: PhoneWebActions(
                onBack: () => backs++,
                onSearch: () {},
                onBotvinnik: () {},
                onPane: (_) {},
                onProfile: ({onTodayOptions}) {},
                child: const PlayerProfilePane(tabId: 'missing'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(PhoneEventButton));
    await tester.pump(const Duration(milliseconds: 300));
    expect(backs, 1);
  });
  final shots = Platform.environment['PHONE_SHOTS_DIR'];
  if (shots != null) {
    testWidgets('capture the scrollable parts of the phone profile', (
      tester,
    ) async {
      await _profile(tester, const Size(390, 1350), []);
      for (final section in ['Overview', 'Games', 'About', 'News', 'Events']) {
        await tester.tap(find.text(section).first);
        await tester.pumpAndSettle();
        await capturePhoneShot(
          tester,
          shots,
          'profile-full-${section.toLowerCase()}',
        );
      }
    });
  }
  for (final size in [
    const Size(320, 568),
    const Size(390, 664),
    const Size(430, 850),
    const Size(740, 360),
  ]) {
    testWidgets('profile at $size keeps all three ratings across sections', (
      tester,
    ) async {
      final actions = <String>[];
      await _profile(tester, size, actions);
      expect(tester.takeException(), isNull);
      expect(find.byType(BotvinnikLaunchButton), findsNothing);
      final name = find.text('Magnus Carlsen');
      expect(name, findsOneWidget);
      final nameBox = tester.getRect(name);
      final fide = tester.getRect(find.text('FIDE ID 1503014'));
      final born = tester.getRect(find.text('Born 1990'));
      expect(
        tester.getRect(find.text('GM').first).center.dy,
        closeTo(nameBox.center.dy, 2),
      );
      expect(nameBox.height, lessThan(26));
      expect(fide.top - nameBox.bottom, greaterThanOrEqualTo(4));
      expect(born.top, closeTo(fide.top, 1));
      expect(born.left - fide.right, greaterThanOrEqualTo(12));
      expect(find.text('NOR'), findsNothing);
      expect(find.byType(PhoneProfilePerformance), findsOneWidget);
      expect(find.byType(DesktopPlayerProfileResultSummary), findsNothing);
      expect(find.text('Overall Performance').hitTestable(), findsOneWidget);
      expect(find.text('Rating history'), findsOneWidget);
      expect(find.text('2800'), findsOneWidget);
      for (final asset in [
        PngAsset.classicalIcon,
        PngAsset.rapidIcon,
        PngAsset.blitzIcon,
      ]) {
        expect(find.image(AssetImage(asset)), findsOneWidget);
      }
      Future<void> capture(String screen) async {
        if (shots != null && (size.width == 390 || screen == 'Overview')) {
          await capturePhoneShot(
            tester,
            shots,
            'profile-${size.width.toInt()}-${screen.toLowerCase()}',
          );
        }
      }

      await capture('Overview');
      await tester.tap(find.text('Links'));
      await tester.pumpAndSettle();
      expect(find.text('FIDE profile · 1503014'), findsOneWidget);
      expect(find.text('Chess.com · @MagnusCarlsen'), findsOneWidget);
      expect(find.text('Lichess · @DrNykterstein'), findsOneWidget);
      await capture('Links');
      await tester.tap(find.byIcon(FIcons.x));
      await tester.pumpAndSettle();
      expect(find.text('Lichess · @DrNykterstein'), findsNothing);
      final overviewScroll =
          Scrollable.of(tester.element(find.text('Rating history'))).position;
      final topOfRatings = tester.getTopLeft(find.text('2800'));
      final historyOffset =
          tester.getTopLeft(find.text('Rating history')).dy -
          tester.getTopLeft(find.text('Overall Performance')).dy;
      expect(historyOffset, greaterThan(0));
      overviewScroll.jumpTo(historyOffset);
      await tester.pump();
      expect(tester.getTopLeft(find.text('2800')), topOfRatings);
      expect(find.text('Rating history').hitTestable(), findsOneWidget);
      await capture('scrolled');
      overviewScroll.jumpTo(overviewScroll.maxScrollExtent);
      await tester.pump();
      expect(find.text('Invitational').hitTestable(), findsOneWidget);
      await capture('bottom');
      overviewScroll.jumpTo(0);
      await tester.pump();
      for (final section in ['Games', 'About', 'Events', 'News', 'Overview']) {
        await tester.tap(find.text(section).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(tester.takeException(), isNull);
        expect(find.text('2880'), findsOneWidget);
        if (section != 'Overview') await capture(section);
        if (section == 'Games') {
          await tester.tap(find.byIcon(Icons.tune_rounded));
          await tester.pump();
          expect(find.text('Filters'), findsOneWidget);
          expect(find.text('Table'), findsOneWidget);
          await capture('Filters');
          await tester.tap(find.text('Done'));
          await tester.pump(const Duration(milliseconds: 300));
        }
      }
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlayerProfileView)),
        listen: false,
      );
      const key = PlayerProfileKey(
        source: PlayerProfileDataSource.twic,
        playerName: 'Carlsen, Magnus',
        fideId: 1503014,
      );
      for (final (rating, expected) in [
        ('2830', GameTimeControlFilter.rapid),
        ('2880', GameTimeControlFilter.blitz),
        ('2880', GameTimeControlFilter.all),
      ]) {
        await tester.tap(find.text(rating));
        await tester.pump();
        expect(
          container.read(playerProfileGamesKeyProvider(key)).filter.timeControl,
          expected,
        );
        if (expected != GameTimeControlFilter.all) await capture(expected.name);
      }
      await tester.tap(find.byType(PhoneGlassButton));
      await tester.tap(find.byIcon(FIcons.chevronLeft));
      expect(actions, ['search', 'back']);
      await tester.pump(const Duration(milliseconds: 400));
    });
  }

  testWidgets('a news retry preserves the profile and reveals new stories', (
    tester,
  ) async {
    var calls = 0;
    await _profile(
      tester,
      const Size(390, 664),
      [],
      loadEditorial: () async {
        calls++;
        return (
          about: (
            summary: ['Reviewed biography'],
            achievements: <({String? year, String label})>[],
            sources: <({String label, Uri url})>[],
          ),
          newsCount: calls == 1 ? 0 : 1,
          news:
              calls == 1
                  ? null
                  : <PlayerNewsGroup>[
                    (
                      latest: (
                        path: '/news/21/recovered',
                        title: 'Recovered story',
                        publishedAt: null,
                      ),
                      imageUrl: null,
                      description: 'Story',
                      articles: <PlayerNewsArticle>[],
                    ),
                  ],
          accounts: <PlayerPublicAccount>[],
          birthYear: 1990,
        );
      },
    );
    expect(find.text('Links'), findsNothing);
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    expect(find.text('Reviewed biography'), findsOneWidget);
    await tester.tap(find.text('News'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Recovered story'), findsOneWidget);
    expect(find.text('Born 1990'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long display name wraps at 320 and keeps its suffix', (
    tester,
  ) async {
    await _profile(
      tester,
      const Size(320, 568),
      [],
      name: 'Montgomery-Williams, Christopher Alexander, Jr.',
    );
    final title = find.text('Christopher Alexander Montgomery-Williams Jr.');
    expect(tester.widget<Text>(title).maxLines, isNull);
    expect(tester.getSize(title).height, greaterThan(30));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Prepare'), findsOneWidget);
    expect(find.text('Build Tree'), findsOneWidget);
    await tester.tapAt(const Offset(15, 350));
    await tester.pumpAndSettle();
  });

  testWidgets('empty sections fit a short landscape phone', (tester) async {
    await _profile(tester, const Size(568, 320), [], empty: true);
    for (final (tab, message) in [
      ('Games', 'No games to relive — yet'),
      ('Events', 'No events on file'),
    ]) {
      await tester.tap(find.text(tab).first);
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the desktop header folds into a bar while a section scrolls', (
    tester,
  ) async {
    await _profile(tester, const Size(1280, 640), []);
    final reveal = find.byKey(const ValueKey('collapsed-header-reveal'));
    final bar = find.byType(CollapsedHeaderBar);
    CollapsingHeaderPhase phase() =>
        CollapsingHeaderController.maybeOf(
          tester.element(find.byType(BotvinnikLaunchButton)),
        )!.phase;
    expect(bar, findsNothing);
    expect(phase(), CollapsingHeaderPhase.expanded);

    final overview =
        Scrollable.of(
          tester.element(find.byType(DesktopPlayerProfileResultSummary)),
        ).position;
    overview.jumpTo(200);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(phase(), CollapsingHeaderPhase.collapsed);
    expect(reveal.hitTestable(), findsOneWidget);
    // The bar keeps the player, the tabs and the favorite.
    expect(
      find.descendant(of: bar, matching: find.text('Magnus Carlsen')),
      findsOneWidget,
    );
    expect(find.descendant(of: bar, matching: find.text('GM')), findsOneWidget);
    expect(
      find.descendant(of: bar, matching: find.byType(DesktopFavoriteButton)),
      findsOneWidget,
    );
    // The header's own actions are folded away.
    expect(find.text('Build Tree').hitTestable(), findsNothing);

    // Reveal drops the full header over the still list.
    final scrolled = overview.pixels;
    expect(scrolled, greaterThan(24));
    await tester.tap(reveal);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(phase(), CollapsingHeaderPhase.peeking);
    expect(find.text('Build Tree').hitTestable(), findsOneWidget);
    expect(overview.pixels, scrolled);

    // Scrolling folds the peek again; a tab picked in the bar then opens
    // the header for the new section.
    overview.jumpTo(scrolled - 10);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(phase(), CollapsingHeaderPhase.collapsed);
    await tester.tap(find.descendant(of: bar, matching: find.text('Events')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Invitational'), findsWidgets);
    expect(bar, findsNothing);
    expect(find.text('Build Tree').hitTestable(), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('the phone profile keeps its rating header in view', (
    tester,
  ) async {
    await _profile(tester, const Size(390, 664), []);
    final overview =
        Scrollable.of(tester.element(find.text('Rating history'))).position;
    overview.jumpTo(overview.maxScrollExtent);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CollapsedHeaderBar), findsNothing);
    expect(find.text('2880').hitTestable(), findsOneWidget);
  });

  for (final size in const [Size(1280, 800), Size(960, 800), Size(768, 1024)]) {
    testWidgets('the desktop tabs and Games search start on the header edge '
        'at $size', (tester) async {
      await _profile(tester, size, []);
      await tester.tap(find.text('Games').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      final avatar = tester.getRect(
        find
            .ancestor(of: find.text('MC'), matching: find.byType(Container))
            .first,
      );
      expect(avatar.left, 20);
      expect(tester.getTopLeft(find.text('About').first).dx, 20);
      expect(tester.getTopLeft(find.byType(DesktopSearchField)).dx, 20);
      expect(
        tester.getTopRight(find.byType(DesktopSearchField)).dx,
        lessThan(size.width - 20),
      );
      expect(tester.takeException(), isNull);
    });
  }

  final wave2 = Platform.environment['WAVE2_SHOTS_DIR'];
  if (wave2 != null) {
    for (final (name, size) in [
      ('1280', const Size(1280, 800)),
      ('768', const Size(768, 1024)),
      ('375', const Size(375, 812)),
    ]) {
      testWidgets('capture the profile sections at $name', (tester) async {
        await _profile(tester, size, []);
        for (final section in ['Overview', 'Games']) {
          await tester.tap(find.text(section).first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
          // Without the precache: a phone games card waits on an image
          // the test never serves.
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(phoneShotKey),
          );
          final image = await tester.runAsync(() => boundary.toImage());
          final bytes = await tester.runAsync(
            () => image!.toByteData(format: ui.ImageByteFormat.png),
          );
          image!.dispose();
          Directory(wave2).createSync(recursive: true);
          File(
            '$wave2/profile-$name-${section.toLowerCase()}.png',
          ).writeAsBytesSync(bytes!.buffer.asUint8List());
        }
      });
    }
  }

  testWidgets('wide profile keeps desktop actions and rating cards', (
    tester,
  ) async {
    await _profile(tester, const Size(1440, 900), []);
    expect(find.byType(PhoneProfilePerformance), findsNothing);
    expect(find.byType(DesktopPlayerProfileResultSummary), findsOneWidget);
    expect(find.byType(BotvinnikLaunchButton), findsOneWidget);
    expect(find.text('Links'), findsOneWidget);
    if (shots != null) await capturePhoneShot(tester, shots, 'profile-wide');
    expect(find.text('Build Tree'), findsOneWidget);
    expect(find.text('Prepare'), findsOneWidget);
    expect(find.byType(PhoneGlassButton), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
