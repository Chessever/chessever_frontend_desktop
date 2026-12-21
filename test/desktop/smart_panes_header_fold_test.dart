import 'package:chessever/desktop/panes/desktop_smart_event_pane.dart';
import 'package:chessever/desktop/panes/desktop_smart_games_pane.dart';
import 'package:chessever/desktop/state/desktop_smart_games.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/l10n/app_localizations.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever/screens/premium_games/providers/premium_games_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/current_broadcast_games.dart';

class _OfflineRepository extends Fake implements GameRepository {}

class _Games extends StateNotifier<AsyncValue<PremiumGamesState>>
    implements PremiumGamesNotifier {
  _Games(List<GamesTourModel> games)
    : super(
        AsyncData(
          PremiumGamesState.initial.copyWith(games: games, hasMore: false),
        ),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Event extends StateNotifier<AsyncValue<SmartAggregateEvent>>
    implements SmartAggregateEventNotifier {
  _Event(SmartAggregateEvent event) : super(AsyncData(event));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoFavorites extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => const [];
}

PlayerCard _player(String name) => PlayerCard(
  name: name,
  federation: '',
  title: 'GM',
  rating: 2700,
  countryCode: '',
  team: null,
);

GamesTourModel _game(int i) => GamesTourModel(
  gameId: 'g$i',
  whitePlayer: _player('White $i'),
  blackPlayer: _player('Black $i'),
  whiteTimeDisplay: '05:00',
  blackTimeDisplay: '05:00',
  whiteClockCentiseconds: 30000,
  blackClockCentiseconds: 30000,
  gameStatus: GameStatus.ongoing,
  roundId: 'r',
  tourId: 'tour',
  tourSlug: 'open',
  gameDay: DateTime.utc(2026, 1, 1, 16),
  lastMoveTime: DateTime.utc(2026, 1, 1, 16),
  boardNr: i + 1,
  eventName: 'Winter Open',
);

GroupEventCardModel _card(int i) => GroupEventCardModel(
  id: 'event-$i',
  title: 'Winter Open $i',
  dates: 'Jan 1 - 2',
  maxAvgElo: 2600,
  timeUntilStart: '',
  tourEventCategory: TourEventCategory.completed,
  timeControl: 'Classical',
  startDate: DateTime.utc(2026, 1, 1),
  endDate: DateTime.utc(2026, 1, 2),
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Widget _host(List<Override> overrides, Widget pane) => ProviderScope(
  overrides: overrides,
  child: WidgetsApp(
    color: const Color(0xff101010),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    builder: (context, _) {
      ResponsiveHelper.init(context);
      return FTheme(data: FThemes.zinc.dark, child: Overlay.wrap(child: pane));
    },
  ),
);

/// The fold's phase, read from inside the page's list.
CollapsingHeaderPhase? _phase(WidgetTester tester, Finder list) =>
    CollapsingHeaderController.maybeOf(tester.element(list.first))?.phase;

final _reveal = find.byKey(const ValueKey('collapsed-header-reveal'));
final _search = find.byKey(const ValueKey('collapsed-header-search'));

void main() {
  testWidgets('Smart Games folds its header while the list scrolls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tabs = DesktopTabsNotifier();
    final tab = tabs.open(TabKind.smartGames, title: 'Smart Games');
    await tester.pumpWidget(
      _host([
        currentBroadcastGames,
        gameRepositoryProvider.overrideWithValue(_OfflineRepository()),
        subscriptionProvider.overrideWith(
          (ref) =>
              SubscriptionNotifier.stub(SubscriptionState(isSubscribed: true)),
        ),
        desktopTabsProvider.overrideWith((ref) => tabs),
        desktopSmartGamesTypeByTabIdProvider.overrideWith(
          (ref) => {tab: PremiumGamesType.gm},
        ),
        gamesListViewModeProvider.overrideWithValue(
          GamesListViewMode.chessBoard,
        ),
        premiumGamesProvider(
          PremiumGamesType.gm,
        ).overrideWith((ref) => _Games(List.generate(120, _game))),
        gameUpdatesBatchStreamProvider.overrideWith(
          (ref, key) => const Stream.empty(),
        ),
      ], DesktopSmartGamesPane(tabId: tab)),
    );
    await _settle(tester);

    final field = find.byType(EditableText);
    expect(field.hitTestable(), findsOneWidget);
    expect(_reveal, findsNothing);
    final listTop = tester.getTopLeft(find.byType(CustomScrollView)).dy;
    expect(listTop, greaterThan(120));

    Scrollable.of(tester.element(find.text('White 0'))).position.jumpTo(600);
    await _settle(tester);

    expect(
      _phase(tester, find.byType(CustomScrollView)),
      CollapsingHeaderPhase.collapsed,
    );
    expect(_reveal.hitTestable(), findsOneWidget);
    expect(field.hitTestable(), findsNothing);
    expect(
      tester.getTopLeft(find.byType(CustomScrollView)).dy,
      lessThan(listTop - 60),
    );

    // The bar's search brings the header back with the field focused.
    await tester.tap(_search);
    await _settle(tester);
    expect(
      _phase(tester, find.byType(CustomScrollView)),
      CollapsingHeaderPhase.peeking,
    );
    expect(field.hitTestable(), findsOneWidget);
    expect(
      tester.state<EditableTextState>(field).widget.focusNode.hasFocus,
      isTrue,
    );
  });

  testWidgets('Smart Event folds its title, criteria and tabs', (tester) async {
    tester.view.physicalSize = const Size(1200, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const tab = 'smart-event-tab';
    final events = List.generate(60, _card);
    final request = SmartEventRequest(
      source: SmartEventSource.forYou,
      tierLabel: 'GM',
      titleSuffix: 'Games',
      minElo: 2500,
      maxElo: 3200,
      caption: 'From your 2500+ filter',
      countSingular: 'event',
      countPlural: 'events',
      events: events,
    );
    final event = SmartAggregateEvent(
      games: const [],
      tournamentCount: events.length,
      avgElo: 2600,
      minElo: 2500,
      tournamentNames: [for (final e in events) e.title],
      dateStart: DateTime.utc(2026, 1, 1),
      dateEnd: DateTime.utc(2026, 1, 2),
      timeControls: const ['Classical'],
      pinnedGameIds: const [],
      events: events,
      gameEventNames: const {},
      gameEventIds: const {},
    );
    await tester.pumpWidget(
      _host([
        favoriteEventsProvider.overrideWith(_NoFavorites.new),
        desktopSmartEventTabStateByTabIdProvider.overrideWith(
          (ref) => {tab: DesktopSmartEventTabState(request: request)},
        ),
        smartAggregateEventRepositoryProvider.overrideWith(
          (ref, query) => _Event(event),
        ),
      ], const DesktopSmartEventPane(tabId: tab)),
    );
    await _settle(tester);
    await tester.tap(find.text('Events'));
    await _settle(tester);

    final title = find.text(request.displayName);
    expect(title.hitTestable(), findsOneWidget);
    expect(_reveal, findsNothing);

    Scrollable.of(
      tester.element(find.text('Winter Open 0')),
    ).position.jumpTo(400);
    await _settle(tester);

    expect(
      _phase(tester, find.byType(ListView)),
      CollapsingHeaderPhase.collapsed,
    );
    expect(_reveal.hitTestable(), findsOneWidget);
    expect(_search.hitTestable(), findsOneWidget);
    // The bar keeps the views: switching one opens the header again.
    expect(find.text('About').hitTestable(), findsOneWidget);
    await tester.tap(find.text('About').hitTestable());
    await _settle(tester);
    expect(_reveal, findsNothing);
    // The header says the criteria in a sentence, as the card does, and
    // offers the phone's two ways to keep it.
    expect(find.text('Game average 2500+').hitTestable(), findsOneWidget);
    expect(find.text(request.caption), findsNothing);
    expect(find.text('Add to My Space').hitTestable(), findsOneWidget);
    expect(find.bySemanticsLabel('Star GM Games'), findsOneWidget);
  });
}
