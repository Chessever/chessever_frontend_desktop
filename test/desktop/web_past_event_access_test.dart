import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing_provider.dart';
import 'package:chessever/desktop/services/store_ratings.dart';
import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/auth/web_game_view.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever/web/game_view_storage.dart';
import 'dart:async';

import 'package:chessever/desktop/position_search/position_search_data.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/screens/gamebase/models/gamebase_game.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/auth/desktop_past_event_access.dart';
import 'package:chessever/desktop/services/desktop_board_window_payload.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/widgets/desktop_board_access_gate.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/event_games_table.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

class _LinkedGames implements GamebaseRepository {
  final fetched = <String>[];

  @override
  Future<GamebaseGameWithPgn?> getGameWithPgn(String id) async {
    fetched.add(id);
    return GamebaseGameWithPgn(
      id: id,
      date: DateTime(2025),
      result: GameResult.draw,
      timeControl: TimeControl.classical,
      pgn: '1. e4 e5 *',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Lookup implements DesktopEventAccessLookup {
  bool? past = false;
  bool? current = false;
  GroupBroadcast? event;
  GroupBroadcast? slugEvent;
  String? requestedId;
  int calls = 0;
  int broadcastCalls = 0;
  bool failNextBroadcast = false;
  @override
  Future<bool?> isPast(String eventId) async {
    calls++;
    return past;
  }

  @override
  Future<bool?> isCurrent(String eventId) async => current;
  @override
  Future<GroupBroadcast?> broadcast(String eventOrTourId) async {
    requestedId = eventOrTourId;
    broadcastCalls++;
    if (failNextBroadcast) {
      failNextBroadcast = false;
      throw StateError('Event lookup failed');
    }
    return event;
  }

  @override
  Future<GroupBroadcast?> broadcastBySlug(String slug) async => slugEvent;

  final tourSlugs = <String, GroupBroadcast>{};
  bool? roundAhead = false;
  @override
  Future<GroupBroadcast?> broadcastByTourSlug(String slug) async =>
      tourSlugs[slug];
  @override
  Future<bool?> hasRoundAhead(String eventId) async => roundAhead;
}

class _Subscription extends SubscriptionNotifier {
  _Subscription(super.state) : super.stub();
  void update(SubscriptionState value) => state = value;
}

class _IdleGames extends StateNotifier<AsyncValue<List<Games>>>
    implements GamesTourNotifier {
  _IdleGames() : super(const AsyncValue.loading());
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  void setDesktopPollingConsumer({
    required String consumerId,
    required bool active,
  }) {}

  @override
  void removeDesktopPollingConsumer(String consumerId) {}
}

void main() {
  group('direct screens', _directScreenTests);
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 11, 5, 12);
  DesktopEventAccessKey event({
    DateTime? start,
    DateTime? end,
    bool past = false,
  }) => (id: 'event', start: start, end: end, played: null, fromPastList: past);

  test('last event day and undated events stay free; grace matches phone', () {
    expect(desktopEventWindowIsPast(end: now, now: now), isFalse);
    expect(
      desktopEventWindowIsPast(
        end: now.subtract(const Duration(days: 1)),
        now: now,
      ),
      isTrue,
    );
    expect(
      desktopEventWindowIsPast(
        start: now.subtract(const Duration(days: 7)),
        now: now,
      ),
      isFalse,
    );
    expect(
      desktopEventWindowIsPast(
        start: now.subtract(const Duration(days: 8)),
        now: now,
      ),
      isTrue,
    );
    expect(desktopEventWindowIsPast(now: now), isFalse);
  });

  test(
    'Past SQL membership wins over live, Current, and future dates',
    () async {
      final lookup =
          _Lookup()
            ..past = true
            ..current = true;
      expect(
        await resolveDesktopEventIsPast(
          lookup: lookup,
          event: event(end: now.add(const Duration(days: 2))),
          liveIds: ['event'],
          now: now,
        ),
        isTrue,
      );
    },
  );

  test('live and Current protect events whose local dates look old', () async {
    final lookup = _Lookup();
    final old = event(end: now.subtract(const Duration(days: 100)));
    expect(
      await resolveDesktopEventIsPast(
        lookup: lookup,
        event: old,
        liveIds: ['event'],
        now: now,
      ),
      isFalse,
    );
    lookup.current = true;
    expect(
      await resolveDesktopEventIsPast(
        lookup: lookup,
        event: old,
        liveIds: [],
        now: now,
      ),
      isFalse,
    );
    lookup.current = false;
    expect(
      await resolveDesktopEventIsPast(
        lookup: lookup,
        event: old,
        liveIds: [],
        now: now,
      ),
      isTrue,
    );
    lookup.current = null;
    expect(
      await resolveDesktopEventIsPast(
        lookup: lookup,
        event: old,
        liveIds: [],
        now: now,
      ),
      isFalse,
    );
  });

  test(
    'Past list hint and missing-date canonical metadata are respected',
    () async {
      final lookup = _Lookup();
      expect(
        await resolveDesktopEventIsPast(
          lookup: lookup,
          event: event(past: true),
          liveIds: [],
          now: now,
        ),
        isTrue,
      );
      lookup.event = GroupBroadcast(
        id: 'event',
        createdAt: now,
        name: 'Event',
        search: [],
        dateEnd: now.subtract(const Duration(days: 2)),
      );
      expect(
        await resolveDesktopEventIsPast(
          lookup: lookup,
          event: event(),
          liveIds: [],
          now: now,
        ),
        isTrue,
      );
    },
  );

  ProviderContainer containerFor(
    _Lookup lookup, {
    _Subscription? subscription,
    bool enabled = true,
    _LinkedGames? games,
    http.Client? search,
  }) => ProviderContainer(
    overrides: [
      if (search != null)
        positionSearchClientProvider.overrideWithValue(search),
      // The paywall asks for both over the network, and a test may end first.
      storeRatingsProvider.overrideWith(
        (_) async => (ios: null, android: null),
      ),
      desktopPricingProvider.overrideWith(
        (_) async => DesktopPricing.resolveForCountry('US'),
      ),
      if (games != null) gamebaseRepositoryProvider.overrideWithValue(games),
      desktopPastEventAccessEnabledProvider.overrideWithValue(enabled),
      desktopBoardMembershipRecheckEnabledProvider.overrideWithValue(enabled),
      desktopEventAccessLookupProvider.overrideWithValue(lookup),
      gamesTourProvider.overrideWith((ref, tourId) => _IdleGames()),
      gameUpdatesBatchArrivalStreamProvider.overrideWith(
        (ref, key) => const Stream.empty(),
      ),
      liveGroupBroadcastIdsProvider.overrideWith(
        (_) => Stream.value(<String>[]),
      ),
      gameUpdatesStreamProvider.overrideWith(
        (ref, gameId) => const Stream<Map<String, dynamic>?>.empty(),
      ),
      gameUpdatesBatchStreamProvider.overrideWith(
        (ref, key) => const Stream<Map<String, LiveGameUpdate>>.empty(),
      ),
      subscriptionProvider.overrideWith(
        (_) => subscription ?? _Subscription(SubscriptionState()),
      ),
      desktopEntitlementProvider.overrideWithValue(
        DesktopEntitlementSnapshot.guest,
      ),
    ],
  );

  test('finished replays stay free through the three-day boundary', () {
    final boundary = now.subtract(const Duration(days: 3));
    final game = _game().copyWith(
      gameStatus: GameStatus.draw,
      lastMoveTime: boundary,
      gameDay: now.subtract(const Duration(days: 4)),
    );
    DesktopAccessContext? immediate(GamesTourModel game) =>
        desktopGameEventAccessWithoutLookup(
          desktopPastEventOpenContext,
          game,
          now: now,
        );

    expect(immediate(game)?.feature, DesktopFeature.broadcast);
    expect(
      immediate(
        game.copyWith(
          lastMoveTime: boundary.subtract(const Duration(seconds: 1)),
        ),
      ),
      isNull,
    );
    expect(
      immediate(
        game.copyWith(clearLastMoveTime: true, roundStartsAt: boundary),
      )?.feature,
      DesktopFeature.broadcast,
    );
    expect(immediate(game.copyWith(gameStatus: GameStatus.unknown)), isNull);
    expect(
      desktopGameEventAccessWithoutLookup(
        desktopPastEventOpenContext.copyWith(action: DesktopAction.insertMove),
        game,
        now: now,
      ),
      isNull,
    );

    final favorites = desktopPastEventOpenContext.copyWith(
      feature: DesktopFeature.favorites,
      origin: DesktopDiscoveryOrigin.favorites,
    );
    expect(
      desktopGameEventAccessWithoutLookup(favorites, game, now: now),
      favorites,
    );
  });

  for (final settled in ['premium', 'free', 'error']) {
    test(
      'game-link admission waits for $settled membership without a transient dialog',
      () async {
        final subscription = _Subscription(SubscriptionState(isLoading: true));
        final container = containerFor(_Lookup(), subscription: subscription);
        addTearDown(container.dispose);
        final presented = <DesktopAccess>[];
        addTearDown(
          registerDesktopPaywallPresenter(container, (
            decision, {
            context,
            resume,
            required surface,
          }) async {
            presented.add(decision.outcome);
            return false;
          }),
        );
        var completed = false;
        final admitted = requireDesktopAction(
          container,
          desktopPastEventOpenContext,
          surface: 'game_link',
        ).then((value) {
          completed = true;
          return value;
        });
        await Future<void>.delayed(Duration.zero);
        expect(presented, isEmpty);
        expect(completed, isFalse);
        subscription.update(
          SubscriptionState(
            isSubscribed: settled == 'premium',
            error: settled == 'error' ? 'Unavailable' : null,
          ),
        );
        expect(await admitted, settled == 'premium');
        expect(presented, switch (settled) {
          'premium' => <DesktopAccess>[],
          'free' => [DesktopAccess.premiumRequired],
          _ => [DesktopAccess.temporarilyUnavailable],
        });
      },
    );
  }

  test(
    'failed event classification is retried and never cached as access',
    () async {
      final lookup = _Lookup()..failNextBroadcast = true;
      final container = containerFor(lookup);
      addTearDown(container.dispose);
      const access = DesktopAccessContext(
        feature: DesktopFeature.broadcast,
        action: DesktopAction.openContent,
        origin: DesktopDiscoveryOrigin.deepLink,
      );
      await expectLater(
        resolveDesktopGameEventAccess(container, game: _game(), access: access),
        throwsStateError,
      );
      await container.pump();
      final resolved = await resolveDesktopGameEventAccess(
        container,
        game: _game(),
        access: access,
      );
      expect(resolved.feature, DesktopFeature.broadcast);
      expect(lookup.broadcastCalls, 2);
    },
  );

  test(
    'game classification uses its own event and preserves source gates',
    () async {
      final lookup =
          _Lookup()
            ..past = true
            ..event = GroupBroadcast(
              id: 'event',
              createdAt: now,
              name: 'Event',
              search: [],
            );
      final container = containerFor(lookup);
      addTearDown(container.dispose);
      const base = DesktopAccessContext(
        feature: DesktopFeature.playerProfile,
        action: DesktopAction.openContent,
        origin: DesktopDiscoveryOrigin.playerProfile,
      );
      final resolved = await resolveDesktopGameEventAccess(
        container,
        game: _game(),
        access: base,
        eventBroadcastId: 'unrelated-current-event',
      );
      expect(lookup.requestedId, _game().tourId);
      expect(resolved.feature, DesktopFeature.eventDiscovery);
      expect(resolved.origin, DesktopDiscoveryOrigin.broadcast);
      final favorites = base.copyWith(
        feature: DesktopFeature.favorites,
        origin: DesktopDiscoveryOrigin.favorites,
      );
      expect(
        await resolveDesktopGameEventAccess(
          container,
          game: _game(),
          access: favorites,
        ),
        favorites,
      );
      // The website judges a Favorites game by its event.
      expect(
        await resolveDesktopGameEventAccess(
          container,
          game: _game(),
          access: desktopFavoritesFeedAccessContext,
          isWebApp: true,
        ),
        desktopFavoritesFeedAccessContext,
      );
      final current = await resolveDesktopGameEventAccess(
        container,
        game: _game().copyWith(
          gameStatus: GameStatus.ongoing,
          lastMoveTime: DateTime.now(),
        ),
        access: desktopFavoritesFeedAccessContext,
        isWebApp: true,
      );
      expect(current.feature, DesktopFeature.broadcast);
      expect(current.origin, DesktopDiscoveryOrigin.broadcast);
    },
  );

  test(
    'unknown broadcast remains free, unresolved archive remains paid',
    () async {
      final container = containerFor(_Lookup());
      addTearDown(container.dispose);
      const base = DesktopAccessContext(
        feature: DesktopFeature.playerProfile,
        action: DesktopAction.openContent,
        origin: DesktopDiscoveryOrigin.playerProfile,
      );
      expect(
        (await resolveDesktopGameEventAccess(
          container,
          game: _game(),
          access: base,
        )).feature,
        DesktopFeature.broadcast,
      );
      expect(
        (await resolveDesktopGameEventAccess(
          container,
          game: _game().copyWith(source: GameSource.gamebase),
          access: base,
        )).feature,
        DesktopFeature.eventDiscovery,
      );
    },
  );

  test(
    'public historical collections keep their no-export provenance',
    () async {
      final container = containerFor(_Lookup());
      addTearDown(container.dispose);
      const access = DesktopAccessContext(
        feature: DesktopFeature.collection,
        action: DesktopAction.openContent,
        origin: DesktopDiscoveryOrigin.collection,
      );
      final old = await resolveDesktopGameEventAccess(
        container,
        game: _game().copyWith(
          source: GameSource.savedAnalysis,
          gameDay: DateTime(1953),
        ),
        access: access,
      );
      expect(old.feature, DesktopFeature.eventDiscovery);
      expect(old.isCollectionContent, isTrue);
      final current = await resolveDesktopGameEventAccess(
        container,
        game: _game().copyWith(
          source: GameSource.savedAnalysis,
          gameDay: DateTime.now(),
        ),
        access: access,
      );
      expect(current.feature, DesktopFeature.collection);
      expect(current.isCollectionContent, isTrue);
    },
  );

  test('a reused event name cannot admit an old archive edition', () async {
    final lookup =
        _Lookup()
          ..current = true
          ..slugEvent = GroupBroadcast(
            id: 'current-event',
            createdAt: now,
            name: 'Annual event',
            search: [],
            dateStart: now,
            dateEnd: now,
          );
    final container = containerFor(lookup);
    addTearDown(container.dispose);
    const access = DesktopAccessContext(
      feature: DesktopFeature.playerProfile,
      action: DesktopAction.openContent,
      origin: DesktopDiscoveryOrigin.playerProfile,
    );
    final old = await resolveDesktopGameEventAccess(
      container,
      game: _game().copyWith(
        source: GameSource.gamebase,
        gameDay: DateTime(1953),
      ),
      access: access,
    );
    expect(old.feature, DesktopFeature.eventDiscovery);
    final current = await resolveDesktopGameEventAccess(
      container,
      game: _game().copyWith(source: GameSource.gamebase, gameDay: now),
      access: access,
    );
    expect(current.feature, DesktopFeature.broadcast);
  });

  group('a finished game opens free only while its event is running', () {
    // Speed Chess Championship XI: Past lists it between the quarterfinals and
    // the finals, and the archive knows it under another name.
    // Noon UTC: a game's day is a plain calendar day, an event's start a
    // moment, and their days must not differ at night in another time zone.
    final now = DateTime.now().toUtc();
    final today = DateTime.utc(now.year, now.month, now.day, 12);
    final played = today.subtract(const Duration(days: 10));
    final started = today.subtract(const Duration(days: 40));
    GroupBroadcast championship({required DateTime? end, DateTime? start}) =>
        GroupBroadcast(
          id: 'gb_championship',
          createdAt: today,
          name: 'Speed Chess Championship XI (2026-27)',
          search: [],
          dateStart: start ?? started,
          dateEnd: end,
        );
    final running = championship(end: today.add(const Duration(days: 40)));

    GamesTourModel finished({
      required GameSource source,
      String? slug,
      DateTime? day,
    }) => _game().copyWith(
      source: source,
      tourId:
          source == GameSource.supabase
              ? 'tour'
              : '2026 Speed Chess Championship',
      broadcastSlug: slug,
      gameStatus: GameStatus.whiteWins,
      gameDay: day,
      lastMoveTime: day,
    );

    Future<DesktopFeature> open(
      _Lookup lookup, {
      bool eventPage = false,
      String? slug = 'speed-chess-championship',
      DateTime? day,
      bool dated = true,
      bool sideList = false,
      DesktopDiscoveryOrigin origin = DesktopDiscoveryOrigin.broadcast,
    }) async {
      final container = containerFor(lookup..past = true);
      addTearDown(container.dispose);
      var game = finished(
        source: eventPage ? GameSource.supabase : GameSource.twic,
        slug: eventPage ? null : slug,
        day: dated ? day ?? played : null,
      );
      if (sideList) {
        game = gamesTourModelFromTournamentSummary(
          TournamentGameSummary.fromGamesTourModel(game),
          source: game.source,
        );
      }
      final access = await resolveDesktopGameEventAccess(
        container,
        game: game,
        access:
            eventPage
                ? desktopPastEventOpenContext.copyWith(origin: origin)
                : const DesktopAccessContext(
                  feature: DesktopFeature.playerProfile,
                  action: DesktopAction.openContent,
                  origin: DesktopDiscoveryOrigin.playerProfile,
                ),
      );
      return access.feature;
    }

    _Lookup withEvent(GroupBroadcast event, {bool? roundAhead}) =>
        _Lookup()
          ..event = event
          ..tourSlugs['speed-chess-championship'] = event
          ..roundAhead = roundAhead;
    _Lookup archiveOnly(GroupBroadcast event, {bool? roundAhead}) =>
        withEvent(event, roundAhead: roundAhead)..event = null;

    test('running event: free from the event page and a player page', () async {
      expect(
        await open(withEvent(running, roundAhead: true), eventPage: true),
        DesktopFeature.broadcast,
      );
      expect(
        await open(withEvent(running, roundAhead: true)),
        DesktopFeature.broadcast,
      );
    });

    test('finished event: locked, also with a stray date or round', () async {
      final ended = championship(end: today.subtract(const Duration(days: 5)));
      for (final eventPage in [true, false]) {
        for (final (event, roundAhead) in [
          (ended, false),
          (ended, true),
          (running, false),
          (running, null),
          (championship(end: null), true),
        ]) {
          expect(
            await open(
              withEvent(event, roundAhead: roundAhead),
              eventPage: eventPage,
            ),
            DesktopFeature.eventDiscovery,
            reason:
                'eventPage: $eventPage, end: ${event.dateEnd}, '
                'round ahead: $roundAhead',
          );
        }
      }
    });

    test('only the edition running now opens, on every route', () async {
      final lookup = withEvent(running, roundAhead: true);
      final lastYear = today.subtract(const Duration(days: 400));
      for (final (sideList, origin) in [
        (false, DesktopDiscoveryOrigin.broadcast),
        (true, DesktopDiscoveryOrigin.broadcast),
        (false, DesktopDiscoveryOrigin.deepLink),
      ]) {
        Future<DesktopFeature> from(DateTime? day, {_Lookup? event}) => open(
          event ?? lookup,
          eventPage: true,
          sideList: sideList,
          origin: origin,
          day: day,
          dated: day != null,
        );
        final route = 'side list: $sideList, ${origin.name}';
        expect(await from(started), DesktopFeature.broadcast, reason: route);
        expect(await from(played), DesktopFeature.broadcast, reason: route);
        for (final day in [
          started.subtract(const Duration(days: 1)),
          lastYear,
          null,
        ]) {
          expect(
            await from(day),
            DesktopFeature.eventDiscovery,
            reason: '$route, played $day',
          );
        }
        // Next year's edition is announced: nothing of this one opens yet.
        final next = withEvent(
          championship(
            start: today.add(const Duration(days: 30)),
            end: today.add(const Duration(days: 40)),
          ),
          roundAhead: true,
        );
        expect(
          await from(played, event: next),
          DesktopFeature.eventDiscovery,
          reason: '$route, next edition',
        );
      }
    });

    test('unknown event or an older edition: locked', () async {
      final lookup = archiveOnly(running, roundAhead: true);
      expect(await open(lookup), DesktopFeature.broadcast);
      expect(await open(lookup, slug: null), DesktopFeature.eventDiscovery);
      expect(await open(lookup, slug: '2026'), DesktopFeature.eventDiscovery);
      expect(
        await open(lookup, day: today.subtract(const Duration(days: 400))),
        DesktopFeature.eventDiscovery,
      );
    });
  });

  test('copying a side list asks for each game, not for the board', () async {
    final today = DateTime.now();
    final event = GroupBroadcast(
      id: 'gb_league',
      createdAt: today,
      name: 'League',
      search: [],
      dateStart: today.subtract(const Duration(days: 40)),
      dateEnd: today.add(const Duration(days: 40)),
    );
    final lookup =
        _Lookup()
          ..past = true
          ..roundAhead = true
          ..tourSlugs['league'] = event;
    final container = containerFor(lookup);
    addTearDown(container.dispose);
    GamesTourModel row(String id, DateTime day, {String? slug}) =>
        _game().copyWith(
          gameId: id,
          source: GameSource.twic,
          tourId: 'Name in the archive',
          broadcastSlug: slug,
          gameStatus: GameStatus.whiteWins,
          lastMoveTime: day,
        );
    final day = today.subtract(const Duration(days: 10));
    final free = row('free', day, slug: 'league');
    final old = row('old', DateTime(2019, 5, 4));
    // The board opened from a player page on its one free game.
    final board = BoardTabGameArgs(
      gameId: 'free',
      pgn: '1. e4 e5 *',
      label: 'Free game',
      whiteName: 'White',
      blackName: 'Black',
      sourceGame: free,
      accessContext: desktopPastEventOpenContext.copyWith(
        feature: DesktopFeature.broadcast,
      ),
    );
    Future<bool> copies(List<GamesTourModel> games, {bool restored = false}) {
      final rows = games.map(TournamentGameSummary.fromGamesTourModel).toList();
      final args =
          restored
              ? DesktopBoardWindowPayload.decode(
                DesktopBoardWindowPayload.fromArgs(
                  board.copyWith(routeGames: rows),
                ).encode(),
              ).args!
              : board;
      return admitEventRailCopy(
        container,
        activeArgs: args,
        games: restored ? args.routeGames : rows,
      );
    }

    expect(await copies([free]), isTrue);
    expect(await copies([old]), isFalse);
    expect(await copies([free, old]), isFalse);
    // The same in a detached window, which keeps no source game.
    expect(await copies([free], restored: true), isTrue);
    expect(await copies([free, old], restored: true), isFalse);
    // And an archive row opened there is still an archive game, which is
    // asked for, while a broadcast row stays one.
    final row0 = TournamentGameSummary.fromGamesTourModel(old);
    expect(row0.sourceBeside(null), GameSource.twic);
    expect(row0.sourceBeside(GameSource.supabase), GameSource.twic);
    final broadcastRow = TournamentGameSummary.fromGamesTourModel(
      old.copyWith(source: GameSource.supabase),
    );
    expect(broadcastRow.sourceBeside(null), GameSource.supabase);
  });

  test('disabling game classification does not query the event', () async {
    final lookup = _Lookup()..past = true;
    final container = containerFor(lookup, enabled: false);
    addTearDown(container.dispose);
    const access = DesktopAccessContext(
      feature: DesktopFeature.broadcast,
      action: DesktopAction.openContent,
      origin: DesktopDiscoveryOrigin.broadcast,
    );
    expect(
      await resolveDesktopGameEventAccess(
        container,
        game: _game(),
        access: access,
      ),
      access,
    );
    expect(lookup.calls, 0);
  });
}

GamesTourModel _game() => GamesTourModel(
  gameId: 'game',
  whitePlayer: PlayerCard(
    name: 'White',
    federation: '',
    title: '',
    rating: 0,
    countryCode: '',
    team: null,
  ),
  blackPlayer: PlayerCard(
    name: 'Black',
    federation: '',
    title: '',
    rating: 0,
    countryCode: '',
    team: null,
  ),
  whiteTimeDisplay: '',
  blackTimeDisplay: '',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: GameStatus.unknown,
  roundId: 'round',
  tourId: 'tour',
);

class _Spent extends GameViewAllowance {
  @override
  bool canOpen() => false;
}

void _directScreenTests() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;
  setUp(() {
    container = ProviderContainer(
      overrides: [
        webVisitorProvider.overrideWithValue(true),
        gameViewAllowanceProvider.overrideWithValue(_Spent()),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<bool> openDirect(String path) => openDesktopWebLocation(
    Uri.parse('https://chessever.com$path'),
    container,
    directEntry: true,
  );

  test('a direct event filter still requires sign-in', () async {
    await openDirect('/?format=blitz');
    expect(
      container.read(currentPastAppliedFilterProvider).formatsAndStates,
      isNot(contains('blitz')),
    );
  });

}
