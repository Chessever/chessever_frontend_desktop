import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/panes/tournaments_pane.dart';
import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/services/editorial/inbox_provider.dart';
import 'package:chessever/desktop/services/play/play_profile_repository.dart';
import 'package:chessever/desktop/widgets/desktop_favorites_mosaic.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/repository/authentication/auth_repository.dart';
import 'package:chessever/repository/authentication/model/app_user.dart';
import 'package:chessever/repository/authentication/model/auth_state.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/event_artwork_provider.dart';
import 'package:chessever/desktop/state/tournament_live_first.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/game_view_mode_toggle.dart';
import 'package:chessever/desktop/widgets/phone_card_player_row.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/providers/for_you_games_logic.dart';
import 'package:chessever/providers/for_you_games_provider.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:chessever/widgets/event_card/event_image_provider.dart';

/// Frame-cost contract for the Events > For You feed, the app's home page.
///
/// These run the real feed (rows, live game cards, mini boards, eval rails)
/// over fixed data and count the work each frame does. Wall-clock numbers are
/// printed for comparison between runs; the assertions are on counts, which
/// do not depend on the machine.
void main() {
  const tabId = 'tournaments-default';
  const eventCount = 40;
  const gamesPerEvent = 5;

  final events = List<GroupEventCardModel>.generate(
    eventCount,
    _event,
    growable: false,
  );
  final snapshots = <String, ForYouEventGamesSnapshot>{
    for (var e = 0; e < eventCount; e++)
      events[e].id: ForYouEventGamesSnapshot(
        eventId: events[e].id,
        tourId: 'tour-$e',
        visibleGames: List<GamesTourModel>.generate(
          gamesPerEvent,
          (g) => _game(e, g),
          growable: false,
        ),
        pinnedIds: const <String>[],
      ),
  };

  Widget harness({
    List<GroupEventCardModel>? feedEvents,
    Map<String, ForYouEventGamesSnapshot>? feedSnapshots,
    ValueChanged<GroupEventCardModel>? onOpenTournament,
    bool showDiscoveryChrome = false,
    List<Object>? phoneActions,
    bool hasLive = true,
    bool light = false,
  }) {
    final visibleEvents = feedEvents ?? events;
    final boardPreviews = feedSnapshots ?? snapshots;
    return ProviderScope(
      overrides: [
        if (phoneActions != null || showDiscoveryChrome) ...[
          tournamentLiveGameEventIdsProvider.overrideWithValue(
            hasLive ? {events.first.id} : <String>{},
          ),
          favoritePlayersProviderNew.overrideWith(_NoFavoritePlayers.new),
          favoriteEventsProvider.overrideWith(_NoFavoriteEvents.new),
          tournamentLiveFirstStoreProvider.overrideWithValue(
            _PhonePreferences(),
          ),
          authStateProvider.overrideWith(_PhoneAuth.new),
          playUserProfileProvider.overrideWith(
            (_) async => PlayUserProfile.fallback('Alex'),
          ),
          subscriptionProvider.overrideWith(
            (_) => SubscriptionNotifier.stub(SubscriptionState()),
          ),
          botvinnikEnabledProvider.overrideWith(_EnabledBotvinnik.new),
          inboxHasUnreadProvider.overrideWithValue(false),
          effectiveCountryProvider.overrideWithValue(
            const AsyncValue.loading(),
          ),
          desktopMosaicFacesProvider.overrideWith((_, _) async => []),
        ],
        forYouEventsProvider.overrideWith(
          (_) =>
              _StaticForYou(ForYouState(events: visibleEvents, hasMore: false)),
        ),
        forYouEventGamesWithAutoRefreshProvider.overrideWith(
          (ref, eventId) => AsyncValue.data(boardPreviews[eventId]!),
        ),
        forYouEventSnapshotProvider.overrideWith(
          (ref, eventId) => AsyncValue.data(boardPreviews[eventId]!),
        ),
        tournamentLiveEventPrefetchProvider.overrideWith((ref) {}),
        gameStreamRepositoryProvider.overrideWithValue(
          _SilentGameStreamRepository(),
        ),
        boardSettingsProviderNew.overrideWith(_BoardSettings.new),
        engineSettingsProviderNew.overrideWith(_EngineSettings.new),
        gameCardEvalWithStockfishFallbackProvider.overrideWith(
          (ref, fen) async => _eval(fen),
        ),
        gameCardEvalCacheOnlyProvider.overrideWith(
          (ref, fen) async => _eval(fen),
        ),
        eventArtworkProvider.overrideWith(
          (ref, eventId) async => const EventImageData(),
        ),
      ],
      child: MaterialApp(
        theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
        builder:
            (context, child) =>
                FTheme(data: context.chessColors.forui, child: child!),
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Scaffold(
              body:
                  phoneActions != null
                      ? CompactWebLayout(
                        enabled: true,
                        child: PhoneWebActions(
                          onSearch: () => phoneActions.add('search'),
                          onProfile: ({onTodayOptions}) {
                            phoneActions.add('profile');
                            if (onTodayOptions != null) {
                              phoneActions.add(onTodayOptions);
                            }
                          },
                          onBotvinnik: () => phoneActions.add('botvinnik'),
                          onPane: phoneActions.add,
                          child: const TournamentsPane(tabId: desktopHomeTabId),
                        ),
                      )
                      : showDiscoveryChrome
                      ? const TournamentsPane(tabId: tabId)
                      : buildDesktopForYouFeedForTesting(
                        tabId: tabId,
                        onOpenTournament: onOpenTournament,
                      ),
            );
          },
        ),
      ),
    );
  }

  Future<void> mountFeed(WidgetTester tester) async {
    // The window in the bug report: a 1440p-class pane next to the sidebar.
    tester.view.physicalSize = const Size(1740, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(harness());
    // Settle async eval values, post-frame visibility reports and entrance
    // motion before measuring.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(LiveDesktopGameCard), findsWidgets);
  }

  for (final light in [false, true]) {
    testWidgets(
      'phone browser opens filters and Explore destinations in ${light ? 'light' : 'dark'} mode',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          harness(
            feedEvents: const [],
            showDiscoveryChrome: true,
            light: light,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Filters'));
        await tester.pumpAndSettle();
        expect(find.text(VisitorGateAction.filterEvents.title), findsOneWidget);
        await tester.ensureVisible(find.text('Not now'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Not now'));
        await tester.pumpAndSettle();
        expect(find.text(VisitorGateAction.filterEvents.title), findsNothing);

        // A signed-in player can open and reset the same filter controls.
        debugVisitorGateNeedsAccount = false;
        addTearDown(() => debugVisitorGateNeedsAccount = null);
        await tester.tap(find.text('Filters'));
        await tester.pumpAndSettle();
        expect(find.text('Event filters'), findsOneWidget);
        await tester.tap(find.text('Reset'));
        await tester.pumpAndSettle();
        expect(find.text('Event filters'), findsNothing);

        await tester.tap(find.text('Explore'));
        await tester.pumpAndSettle();
        final collections = find.text('Collections');
        expect(collections, findsOneWidget);
        await tester.tap(collections);
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(TournamentsPane)),
        );
        expect(
          container.read(desktopTabsProvider).active?.kind,
          TabKind.collections,
        );
        expect(tester.takeException(), isNull);
      },
      skip: !kIsWeb,
    );
  }

  testWidgets('phone Home uses four destinations and retains Today on swipe', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final actions = <Object>[];
    await tester.pumpWidget(
      harness(phoneActions: actions, feedEvents: events.take(3).toList()),
    );
    await tester.pumpAndSettle();
    Finder dock(String name) => find.byKey(ValueKey('phone-dock-$name'));
    expect(find.text('Feed'), findsNothing);
    expect(find.text('Stories'), findsNothing);
    final card = find.byType(LiveDesktopGameCard).first;
    final first = tester.element(card);
    final search = find.bySemanticsLabel('Search');
    final live = find.bySemanticsLabel('Live first');
    expect(tester.getCenter(search).dx, greaterThan(240));
    expect(tester.getCenter(live).dx, tester.getCenter(search).dx);
    expect(
      tester.getBottomLeft(live).dy,
      lessThan(tester.getTopLeft(search).dy),
    );
    expect(
      tester.getBottomLeft(search).dy,
      lessThan(tester.getTopLeft(dock('Home')).dy),
    );
    expect(tester.getCenter(search).dy, greaterThan(400));
    await tester.tap(dock('Events'));
    await tester.tap(dock('Botvinnik'));
    expect(dock('Profile'), findsNothing);
    expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
    expect(find.byIcon(Icons.tune_rounded), findsNothing);
    expect(tester.getCenter(find.text('Today')).dx, closeTo(160, 1));
    await tester.tap(dock('Menu'));
    final options = actions.removeLast() as VoidCallback;
    await tester.tap(find.bySemanticsLabel('Search'));
    expect(actions, [DesktopPane.events, 'botvinnik', 'profile', 'search']);
    await tester.tap(find.bySemanticsLabel('Live first'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Turn off Live first'), findsOneWidget);
    options();
    await tester.pumpAndSettle();
    expect(find.text('Event filters'), findsOneWidget);
    expect(find.text('Game view'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(284, 240), const Offset(-234, 0));
    await tester.pumpAndSettle();
    expect(find.text('Collections').hitTestable(), findsOneWidget);
    expect(search.hitTestable(), findsOneWidget);
    expect(find.bySemanticsLabel('Turn off Live first'), findsNothing);
    expect(find.text('Feed'), findsNothing);
    await tester.tap(dock('Home'));
    await tester.pumpAndSettle();
    expect(tester.element(card), same(first));
    await tester.dragFrom(const Offset(40, 240), const Offset(228, 0));
    await tester.pumpAndSettle();
    expect(find.text('My Games').hitTestable(), findsOneWidget);
    expect(find.text('Favorites').hitTestable(), findsNothing);
    expect(find.text('Countrymen').hitTestable(), findsNothing);
    expect(search.hitTestable(), findsOneWidget);
    await tester.tap(find.text('Library'));
    expect(actions.last, DesktopPane.library);
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(165, 394), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(dock('Home').hitTestable(), findsNothing);
    expect(find.text('Discovery').hitTestable(), findsOneWidget);
    expect(search.hitTestable(), findsNothing);
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(dock('Home').hitTestable(), findsOneWidget);
    expect(search.hitTestable(), findsOneWidget);
    expect(find.text(events.first.title).hitTestable(), findsOneWidget);
    tester.view.physicalSize = const Size(667, 270);
    await tester.pumpAndSettle();
    expect(dock('Events').hitTestable(), findsOneWidget);
    expect(
      tester.getRect(search).left,
      greaterThan(tester.getRect(dock('Menu')).right),
    );
    expect(
      tester.getRect(search).top,
      greaterThan(tester.getBottomRight(find.text('Countrymen')).dy),
    );
    expect(
      tester.getRect(search).center.dy,
      tester.getRect(dock('Home')).center.dy,
    );
    await tester.tap(find.text('Discovery'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Collections'));
    await tester.pump(const Duration(milliseconds: 250));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TournamentsPane)),
    );
    expect(
      container.read(desktopTabsProvider).active?.kind,
      TabKind.collections,
    );
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(320, 568), Size(390, 790), Size(844, 390)]) {
    testWidgets(
      'phone Today switches four previews without losing event games at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final actions = <Object>[];
        await tester.pumpWidget(
          harness(phoneActions: actions, feedEvents: [events.first]),
        );
        await tester.pumpAndSettle();
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(TournamentsPane)),
        );
        final cards = find.byType(LiveDesktopGameCard);
        final ids = snapshots[events.first.id]!.visibleGames.map(
          (game) => game.gameId,
        );

        Future<void> choose(IconData icon) async {
          await tester.tap(find.byKey(const ValueKey('phone-dock-Menu')));
          (actions.removeLast() as VoidCallback)();
          await tester.pumpAndSettle();
          final button = find.descendant(
            of: find.byType(GameViewModeToggle),
            matching: find.byIcon(icon),
          );
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Close'));
          await tester.pumpAndSettle();
        }

        void check(GamesListViewMode mode) {
          expect(tester.takeException(), isNull);
          expect(scope.read(gamesListViewModeProvider), mode);
          expect(cards, findsNWidgets(4));
          final grid = mode == GamesListViewMode.chessBoardGrid;
          final compact = mode == GamesListViewMode.gamesCard;
          expect(
            find.byType(PhonePreviewGrid),
            grid ? findsOneWidget : findsNothing,
          );
          final live = tester.widgetList<LiveDesktopGameCard>(cards);
          expect(
            live.map((card) => card.game.gameId),
            orderedEquals(ids.take(4)),
          );
          for (final card in live) {
            expect(
              card.layout,
              compact ? DesktopCardLayout.compact : DesktopCardLayout.grid,
            );
            expect(card.tournamentTitle, events.first.title);
            // The game picker must still receive the hidden fifth game.
            expect(
              card.eventGames.map((game) => game.gameId),
              orderedEquals(ids),
            );
          }
          final first = tester.getRect(cards.first);
          final next = tester.getRect(cards.at(1));
          expect(first.left, greaterThanOrEqualTo(0));
          expect(next.right, lessThanOrEqualTo(size.width));
          expect(next.size, first.size);
          if (grid) {
            expect(first.top, next.top);
            expect(next.left - first.right, closeTo(PhoneCardMetrics.gap, .01));
          } else {
            expect(first.left, next.left);
            expect(next.top - first.bottom, closeTo(PhoneCardMetrics.gap, .01));
            expect(first.width, greaterThan(220));
          }
          final rows = find.byType(PhoneCardPlayerRow);
          if (compact) {
            expect(rows, findsNothing);
            expect(first.height, PhoneCardMetrics.pairingHeight);
            final clocks = tester.widgetList<PhoneCardClock>(
              find.byType(PhoneCardClock),
            );
            expect(clocks, hasLength(8));
            expect(clocks.every((clock) => clock.compactPairing), isTrue);
          } else {
            expect(rows, findsNWidgets(8));
            for (final row in tester.widgetList<PhoneCardPlayerRow>(rows)) {
              expect(row.grid, grid);
            }
            final boardSide = first.width - PhoneCardMetrics.gaugeWidth(grid);
            final rowsHeight =
                2 *
                (PhoneCardMetrics.playerHeight(grid) + PhoneCardMetrics.rowGap);
            expect(first.height - rowsHeight, closeTo(boardSide, .01));
          }
        }

        check(GamesListViewMode.chessBoardGrid);
        await choose(Icons.view_list_rounded);
        check(GamesListViewMode.chessBoard);
        await choose(Icons.view_agenda_outlined);
        check(GamesListViewMode.gamesCard);
        await choose(Icons.grid_view_rounded);
        check(GamesListViewMode.chessBoardGrid);
      },
    );
  }

  testWidgets('phone Menu becomes Profile only for registered accounts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 790);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final actions = <Object>[];
    await tester.pumpWidget(
      harness(phoneActions: actions, feedEvents: events.take(1).toList()),
    );
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(TournamentsPane)),
    );
    final auth = scope.read(authStateProvider.notifier) as _PhoneAuth;
    final guest = AppUser(
      id: 'same',
      createdAt: DateTime(2026),
      isAnonymous: true,
    );
    final menu = find.byKey(const ValueKey('phone-dock-Menu'));
    final profile = find.byKey(const ValueKey('phone-dock-Profile'));
    for (final state in [
      const AppAuthState.unauthenticated(),
      AppAuthState.authenticated(guest),
    ]) {
      auth.change(state);
      await tester.pumpAndSettle();
      expect(menu, findsOneWidget);
      expect(profile, findsNothing);
    }
    auth.change(AppAuthState.authenticated(guest.copyWith(isAnonymous: false)));
    await tester.pumpAndSettle();
    expect(profile, findsOneWidget);
    expect(menu, findsNothing);
    await tester.tap(profile);
    expect(actions.first, 'profile');
    auth.change(const AppAuthState.unauthenticated());
    await tester.pumpAndSettle();
    expect(menu, findsOneWidget);
    expect(profile, findsNothing);
  });

  for (final (name, kind) in [
    ('Favorites', TabKind.favorites),
    ('Countrymen', TabKind.countrymen),
  ]) {
    testWidgets('phone Today opens $name above broadcasts', (tester) async {
      tester.view.physicalSize = const Size(390, 790);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        harness(
          phoneActions: [],
          hasLive: false,
          feedEvents: events.take(2).toList(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Live first'), findsNothing);
      final favorites = tester.getCenter(find.text('Favorites'));
      final countrymen = tester.getCenter(find.text('Countrymen'));
      expect(favorites.dx, lessThan(countrymen.dx));
      expect(favorites.dy, countrymen.dy);
      expect(
        favorites.dy,
        lessThan(tester.getTopLeft(find.text(events.first.title)).dy),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TournamentsPane)),
      );
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      expect(container.read(desktopTabsProvider).active?.kind, kind);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('phone browser stacks an event above two rows of game previews', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final event = events.first;
    final opened = <GroupEventCardModel>[];
    await tester.pumpWidget(
      CompactWebLayout(
        enabled: true,
        child: harness(
          feedEvents: [event],
          feedSnapshots: {event.id: snapshots[event.id]!},
          onOpenTournament: opened.add,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final title = find.text(event.title);
    final cards = find.byType(LiveDesktopGameCard);
    expect(cards, findsNWidgets(4));
    final board = tester.getRect(cards.first);
    expect(board.top, greaterThan(tester.getBottomLeft(title).dy));
    expect(board.left, 12);
    expect(tester.getRect(cards.at(1)).right, 308);
    expect(tester.getRect(cards.at(2)).top, greaterThan(board.bottom));
    expect(board.bottom, lessThan(568));
    await tester.tap(title);
    expect(opened, [event]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pinned event without previews opens from For You', (
    tester,
  ) async {
    final championship = _event(0, pinnedAt: DateTime.utc(2026, 11, 21));
    final unpinned = _event(1);
    final feedEvents = [championship, unpinned];
    final opened = <GroupEventCardModel>[];

    await tester.pumpWidget(
      harness(
        feedEvents: feedEvents,
        feedSnapshots: {
          for (final event in feedEvents)
            event.id: ForYouEventGamesSnapshot(
              eventId: event.id,
              tourId: 'tour-${event.id}',
              visibleGames: const [],
              pinnedIds: const [],
            ),
        },
        onOpenTournament: opened.add,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(unpinned.title), findsNothing);
    expect(find.byType(LiveDesktopGameCard), findsNothing);
    final eventCard = find.text(championship.title);
    expect(eventCard, findsOneWidget);
    await tester.tap(eventCard);
    expect(opened, [championship]);
  });

  testWidgets('steady scrolling does no card rebuild work between row mounts', (
    tester,
  ) async {
    await mountFeed(tester);
    final probe = _FrameProbe()..attach();
    addTearDown(probe.detach);

    // A trackpad-style scroll: small pixel deltas every frame, which take
    // the direct (non-animated) wheel path.
    final center = tester.getCenter(find.byType(ListView).first);
    for (var frame = 0; frame < 240; frame++) {
      tester.binding.handlePointerEvent(
        PointerScrollEvent(position: center, scrollDelta: const Offset(0, 12)),
      );
      await probe.frame(tester, const Duration(microseconds: 8333));
    }
    probe
      ..detach()
      ..report('trackpad scroll, 240 frames x 12 px');

    // Every card that was already mounted keeps its build output: the only
    // card builds are the ones for rows entering the cache window.
    final rowsEntered = (240 * 12 / 320).ceil() + 2;
    expect(
      probe.buildsOf<DesktopGameCard>(),
      lessThanOrEqualTo(rowsEntered * gamesPerEvent),
      reason: 'mounted cards must not rebuild while the feed scrolls',
    );
  });

  testWidgets('a wheel flick does not rebuild the mounted cards', (
    tester,
  ) async {
    await mountFeed(tester);
    final probe = _FrameProbe()..attach();
    addTearDown(probe.detach);

    final center = tester.getCenter(find.byType(ListView).first);
    // One wheel notch (animated 120 ms), then rest long enough for the
    // scroll-idle timer to fire. Repeated: this is how a mouse wheel is used.
    for (var notch = 0; notch < 6; notch++) {
      tester.binding.handlePointerEvent(
        PointerScrollEvent(position: center, scrollDelta: const Offset(0, 40)),
      );
      for (var frame = 0; frame < 48; frame++) {
        await probe.frame(tester, const Duration(microseconds: 8333));
      }
    }
    probe
      ..detach()
      ..report('6 wheel notches of 40 px with 400 ms rests');

    // 240 px of travel mounts at most one new row.
    expect(
      probe.buildsOf<DesktopGameCard>(),
      lessThanOrEqualTo(2 * gamesPerEvent),
      reason: 'starting and stopping a scroll must not rebuild every card',
    );
  });
}

/// Counts the build and paint work of each pumped frame.
class _FrameProbe {
  final Map<Type, int> _builds = <Type, int>{};
  final List<double> _frameMs = <double>[];
  final List<int> _frameBuilds = <int>[];
  final List<int> _framePaints = <int>[];
  int _buildsThisFrame = 0;
  int _paintsThisFrame = 0;
  RebuildDirtyWidgetCallback? _previousRebuild;
  ProfilePaintCallback? _previousPaint;

  void attach() {
    _previousRebuild = debugOnRebuildDirtyWidget;
    _previousPaint = debugOnProfilePaint;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      _buildsThisFrame++;
      final type = element.widget.runtimeType;
      _builds[type] = (_builds[type] ?? 0) + 1;
    };
    debugOnProfilePaint = (renderObject) => _paintsThisFrame++;
  }

  void detach() {
    debugOnRebuildDirtyWidget = _previousRebuild;
    debugOnProfilePaint = _previousPaint;
  }

  Future<void> frame(WidgetTester tester, Duration duration) async {
    _buildsThisFrame = 0;
    _paintsThisFrame = 0;
    final watch = Stopwatch()..start();
    await tester.pump(duration);
    watch.stop();
    _frameMs.add(watch.elapsedMicroseconds / 1000);
    _frameBuilds.add(_buildsThisFrame);
    _framePaints.add(_paintsThisFrame);
  }

  int buildsOf<T>() => _builds[T] ?? 0;

  void report(String label) {
    final sorted = [..._frameMs]..sort();
    double at(double q) =>
        sorted[math.min(sorted.length - 1, (sorted.length * q).floor())];
    final totalBuilds = _frameBuilds.fold<int>(0, (a, b) => a + b);
    final totalPaints = _framePaints.fold<int>(0, (a, b) => a + b);
    final top =
        _builds.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    debugPrint(
      '[for-you perf] $label\n'
      '  frames ${_frameMs.length}  '
      'frame ms p50 ${at(0.5).toStringAsFixed(2)} '
      'p95 ${at(0.95).toStringAsFixed(2)} '
      'max ${sorted.last.toStringAsFixed(2)} '
      'total ${sorted.fold<double>(0, (a, b) => a + b).toStringAsFixed(0)}\n'
      '  widget builds total $totalBuilds '
      'max/frame ${_frameBuilds.reduce(math.max)}  '
      'render paints total $totalPaints '
      'max/frame ${_framePaints.reduce(math.max)}\n'
      '  top builders: '
      '${top.take(12).map((e) => '${e.key} ${e.value}').join(', ')}',
    );
  }
}

class _NoFavoritePlayers extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => [];
}

class _NoFavoriteEvents extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => [];
}

class _PhonePreferences implements TournamentLiveFirstStore {
  @override
  Future<bool?> read() async => false;
  @override
  Future<void> write(bool value) async {}
}

class _PhoneAuth extends AuthController {
  void change(AppAuthState value) => state = AsyncValue.data(value);

  @override
  AppAuthState build() => const AppAuthState.loading();
}

class _EnabledBotvinnik extends BotvinnikEnabledNotifier {
  @override
  Future<bool> build() async => true;
}

class _StaticForYou extends StateNotifier<ForYouState>
    implements ForYouNotifier {
  _StaticForYou(super.state);

  @override
  Future<void> loadMore() async {}

  @override
  Future<void> refresh() async {}

  @override
  Future<void> refreshIfStale({
    Duration maxAge = const Duration(minutes: 5),
  }) async {}

  @override
  Future<void> checkLiveBoards({DateTime? now}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SilentGameStreamRepository extends GameStreamRepository {
  @override
  Stream<LiveGameUpdate?> subscribeToLiveGameUpdate(String gameId) =>
      const Stream<LiveGameUpdate?>.empty();

  @override
  Stream<Map<String, dynamic>?> subscribeToGameUpdates(String gameId) =>
      const Stream<Map<String, dynamic>?>.empty();

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesBatch(
    List<String> gameIds,
  ) {
    late final StreamController<Map<String, LiveGameUpdate>> controller;
    controller = StreamController<Map<String, LiveGameUpdate>>(
      onCancel: () => scheduleMicrotask(controller.close),
    );
    return controller.stream;
  }

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForRound(
    String roundId,
  ) => const Stream<Map<String, LiveGameUpdate>>.empty();

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForTour(
    String tourId,
  ) => const Stream<Map<String, LiveGameUpdate>>.empty();
}

class _BoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<void> setGamesListViewModeIndex(int index) async {
    state = AsyncData(
      state.requireValue.copyWith(gamesListViewModeIndex: index),
    );
  }

  @override
  Future<BoardSettingsNew> build() async {
    const settings = BoardSettingsNew();
    state = const AsyncValue.data(settings);
    return settings;
  }
}

class _EngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async {
    const settings = EngineSettings();
    state = const AsyncValue.data(settings);
    return settings;
  }
}

CloudEval _eval(String fen) => CloudEval(
  fen: fen,
  knodes: 1000,
  depth: 20,
  pvs: [Pv(moves: 'e2e4', cp: (fen.hashCode % 300) - 150)],
);

GroupEventCardModel _event(int index, {DateTime? pinnedAt}) {
  return GroupEventCardModel(
    id: 'event-$index',
    title: 'Stress Open ${2026 + index} Section ${index + 1}',
    dates: 'Nov 10 - 15, 2026',
    maxAvgElo: 2500 + index,
    timeUntilStart: '',
    tourEventCategory: TourEventCategory.live,
    timeControl: 'standard',
    startDate: DateTime.utc(2026, 11, 10),
    endDate: DateTime.utc(2026, 11, 15),
    pinnedAt: pinnedAt,
    // Community events draw their fallback artwork without a network image.
    eventSource: EventSource.communityEvent,
  );
}

// Real middlegame positions, so each mini board paints a full piece set.
const List<String> _fens = <String>[
  'r1bq1rk1/pp2bppp/2n1pn2/2pp4/3P1B2/2P1PN2/PP1NBPPP/R2QK2R w KQ - 0 8',
  'r2q1rk1/1b2bppp/p1np1n2/1p2p3/4P3/1BP2N1P/PP1P1PP1/RNBQR1K1 w - - 0 11',
  '2rq1rk1/pp1bppbp/2np1np1/8/3NP3/2N1BP2/PPPQ2PP/2KR1B1R w - - 0 11',
  'r1bqr1k1/pp1n1pbp/2pp1np1/4p3/2PPP3/2N2N1P/PP2BPP1/R1BQ1RK1 w - - 0 10',
  'r3k2r/pp1nbppp/2p1pn2/q4b2/2BP4/2N1PN2/PP1B1PPP/R2Q1RK1 w kq - 0 10',
  '4rrk1/1pp2ppp/p1np1q2/4p3/2B1P1b1/2PP1N2/PP3PPP/R2Q1RK1 w - - 0 13',
  'r4rk1/1pq1bppp/p1nppn2/8/3NPP2/2N1B3/PPPQ2PP/2KR1B1R w - - 0 12',
];

GamesTourModel _game(int event, int index) {
  final fen = _fens[(event * 3 + index) % _fens.length];
  return GamesTourModel(
    gameId: 'game-$event-$index',
    whitePlayer: _player('White ${event}_$index'),
    blackPlayer: _player('Black ${event}_$index'),
    whiteTimeDisplay: '45:12',
    blackTimeDisplay: '38:40',
    whiteClockCentiseconds: 271200,
    blackClockCentiseconds: 232000,
    gameStatus: GameStatus.ongoing,
    fen: fen,
    lastMove: 'e2e4',
    roundId: 'round-$event',
    tourId: 'tour-$event',
    tourSlug: 'stress-$event',
  );
}

PlayerCard _player(String name) {
  return PlayerCard(
    name: name,
    federation: 'USA',
    title: 'GM',
    rating: 2700,
    countryCode: 'USA',
    team: null,
  );
}
