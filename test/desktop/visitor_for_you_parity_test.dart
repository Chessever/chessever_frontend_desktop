import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_past_event_access.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/events/visitor_live_feed.dart';
import 'package:chessever/desktop/panes/tournaments_pane.dart';
import 'package:chessever/desktop/state/event_artwork_provider.dart';
import 'package:chessever/desktop/state/signed_out_events_presentation.dart';
import 'package:chessever/desktop/state/tournament_live_first.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/providers/for_you_games_logic.dart';
import 'package:chessever/providers/for_you_games_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:chessever/widgets/event_card/event_image_provider.dart';

/// A signed-out visitor on chessever.com reads the same For You feed as a
/// signed-in reader (the For You RPCs are granted to anon). The public live
/// feed is only the fallback for a failed read.
void main() {
  const tabId = 'tournaments-default';
  final feedEvents = [for (var i = 0; i < 3; i++) _event('feed-$i')];
  final feedSnapshots = {
    for (final event in feedEvents) event.id: _snapshot(event.id),
  };
  final fallbackEvent = _event('fallback');

  group('visitorNeedsForYouFallback', () {
    test('only a failed, empty, settled feed falls back', () {
      expect(visitorNeedsForYouFallback(const ForYouState(error: 'x')), isTrue);
      expect(
        visitorNeedsForYouFallback(
          const ForYouState(error: 'x', isLoading: true),
        ),
        isFalse,
      );
      expect(
        visitorNeedsForYouFallback(ForYouState(events: feedEvents, error: 'x')),
        isFalse,
      );
      expect(visitorNeedsForYouFallback(const ForYouState()), isFalse);
      expect(
        visitorNeedsForYouFallback(const ForYouState(isLoading: true)),
        isFalse,
      );
    });
  });

  Future<List<String>> renderedTitles(
    WidgetTester tester, {
    required bool visitor,
    required ForYouState feed,
    required List<String> visitorFeedReads,
    ValueChanged<GroupEventCardModel>? onOpenEvent,
    ValueChanged<String>? onOpenGameOfTour,
  }) async {
    tester.view.physicalSize = const Size(1740, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          webVisitorProvider.overrideWithValue(visitor),
          forYouEventsProvider.overrideWith((_) => _StaticForYou(feed)),
          visitorLiveFeedProvider.overrideWith((ref) async {
            visitorFeedReads.add('read');
            return SignedOutEventsPresentationData(
              capturedAt: DateTime.utc(2026, 12, 18),
              forYouEvents: AsyncData([fallbackEvent]),
              snapshots: {fallbackEvent.id: _snapshot(fallbackEvent.id)},
            );
          }),
          forYouEventGamesWithAutoRefreshProvider.overrideWith(
            (ref, eventId) => AsyncValue.data(feedSnapshots[eventId]!),
          ),
          forYouEventSnapshotProvider.overrideWith(
            (ref, eventId) => AsyncValue.data(feedSnapshots[eventId]!),
          ),
          tournamentLiveEventPrefetchProvider.overrideWith((ref) {}),
          favoritePlayersProviderNew.overrideWith(_NoFavoritePlayers.new),
          favoriteEventsProvider.overrideWith(_NoFavoriteEvents.new),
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
          // The first thing opening a game asks. It stays unanswered here.
          desktopGameIsPastProvider.overrideWith((ref, game) {
            onOpenGameOfTour?.call(game.tourId);
            return Completer<bool>().future;
          }),
          eventArtworkProvider.overrideWith(
            (ref, eventId) async => const EventImageData(),
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return Scaffold(
                body: buildDesktopForYouFeedForTesting(
                  tabId: tabId,
                  onOpenTournament: onOpenEvent,
                ),
              );
            },
          ),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final titles = [
      for (final event in [...feedEvents, fallbackEvent])
        if (find.text(event.title).evaluate().isNotEmpty) event.title,
    ];
    final positions = {
      for (final title in titles)
        title: tester.getTopLeft(find.text(title).first).dy,
    };
    titles.sort((a, b) => positions[a]!.compareTo(positions[b]!));
    return titles;
  }

  testWidgets('a visitor sees the signed-in feed, rows and order', (
    tester,
  ) async {
    final feed = ForYouState(events: feedEvents, hasMore: false);
    final signedInReads = <String>[];
    final signedIn = await renderedTitles(
      tester,
      visitor: false,
      feed: feed,
      visitorFeedReads: signedInReads,
    );
    final signedInCards = find.byType(LiveDesktopGameCard).evaluate().length;

    final visitorReads = <String>[];
    final visitor = await renderedTitles(
      tester,
      visitor: true,
      feed: feed,
      visitorFeedReads: visitorReads,
    );
    final visitorCards = find.byType(LiveDesktopGameCard).evaluate().length;

    expect(signedIn, [for (final event in feedEvents) event.title]);
    expect(visitor, signedIn);
    expect(visitorCards, signedInCards);
    expect(visitorCards, greaterThan(0));
    expect(visitorReads, isEmpty, reason: 'no separate guest feed');
    expect(signedInReads, isEmpty);
  });

  testWidgets('a click beside the boards opens the event, on a board not', (
    tester,
  ) async {
    final opened = <String>[];
    final openedGames = <String>[];
    await renderedTitles(
      tester,
      visitor: false,
      feed: ForYouState(events: feedEvents, hasMore: false),
      visitorFeedReads: [],
      onOpenEvent: (event) => opened.add(event.id),
      onOpenGameOfTour: openedGames.add,
    );
    final boards = find.byType(LiveDesktopGameCard);
    final first = tester.getRect(boards.at(0));
    final second = tester.getRect(boards.at(1));
    expect(second.top, first.top, reason: 'both boards of the first event');

    // The free area to the right of the last board.
    await tester.tapAt(second.centerRight + const Offset(40, 0));
    await tester.pump();
    expect(opened, [feedEvents.first.id]);
    expect(openedGames, isEmpty);

    opened.clear();
    await tester.tapAt(first.center);
    await tester.pump();
    expect(opened, isEmpty);
    expect(openedGames, ['tour-${feedEvents.first.id}']);
  });

  testWidgets('a failed feed falls back to the public live feed', (
    tester,
  ) async {
    const failed = ForYouState(error: 'permission denied', hasMore: false);
    final reads = <String>[];
    final visitor = await renderedTitles(
      tester,
      visitor: true,
      feed: failed,
      visitorFeedReads: reads,
    );
    expect(visitor, [fallbackEvent.title]);
    expect(reads, isNotEmpty);
    expect(find.byType(LiveDesktopGameCard), findsWidgets);
  });

  testWidgets('a signed-in reader keeps the error state on a failed feed', (
    tester,
  ) async {
    const failed = ForYouState(error: 'permission denied', hasMore: false);
    final reads = <String>[];
    final signedIn = await renderedTitles(
      tester,
      visitor: false,
      feed: failed,
      visitorFeedReads: reads,
    );
    expect(signedIn, isEmpty);
    expect(reads, isEmpty);
    expect(find.text('permission denied'), findsOneWidget);
  });
}

GroupEventCardModel _event(String id) => GroupEventCardModel(
  id: id,
  title: 'Parity Open $id',
  dates: 'Dec 15 - 20, 2026',
  maxAvgElo: 2600,
  timeUntilStart: '',
  tourEventCategory: TourEventCategory.live,
  timeControl: 'standard',
  startDate: DateTime.utc(2026, 12, 15),
  endDate: DateTime.utc(2026, 12, 20),
  eventSource: EventSource.communityEvent,
);

ForYouEventGamesSnapshot _snapshot(String eventId) => ForYouEventGamesSnapshot(
  eventId: eventId,
  tourId: 'tour-$eventId',
  visibleGames: [
    for (var g = 0; g < 2; g++)
      GamesTourModel(
        gameId: '$eventId-game-$g',
        whitePlayer: _player('White $eventId $g'),
        blackPlayer: _player('Black $eventId $g'),
        whiteTimeDisplay: '45:12',
        blackTimeDisplay: '38:40',
        whiteClockCentiseconds: 271200,
        blackClockCentiseconds: 232000,
        gameStatus: GameStatus.ongoing,
        fen:
            'r1bq1rk1/pp2bppp/2n1pn2/2pp4/3P1B2/2P1PN2/PP1NBPPP/R2QK2R w KQ - 0 8',
        lastMove: 'e2e4',
        roundId: 'round-$eventId',
        tourId: 'tour-$eventId',
        tourSlug: 'tour-$eventId',
      ),
  ],
  pinnedIds: const <String>[],
);

PlayerCard _player(String name) => PlayerCard(
  name: name,
  federation: 'USA',
  title: 'GM',
  rating: 2700,
  countryCode: 'USA',
  team: null,
);

CloudEval _eval(String fen) => CloudEval(
  fen: fen,
  knodes: 1000,
  depth: 20,
  pvs: [Pv(moves: 'e2e4', cp: 20)],
);

class _NoFavoritePlayers extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => [];
}

class _NoFavoriteEvents extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => [];
}

class _StaticForYou extends StateNotifier<ForYouState>
    implements ForYouNotifier {
  @override
  Future<void> keepListCurrent({DateTime? now}) async {}

  _StaticForYou(super.state);

  @override
  set onScreen(bool value) {}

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
