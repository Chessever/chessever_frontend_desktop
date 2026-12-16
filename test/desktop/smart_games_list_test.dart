import 'dart:async';

import 'package:chessever/desktop/panes/desktop_smart_games_pane.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_smart_games.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_game_keyboard_focus.dart';
import 'package:chessever/desktop/widgets/desktop_game_section_heading.dart';
import 'package:chessever/l10n/app_localizations.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/premium_games/providers/premium_games_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/services.dart';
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

  void replace(List<GamesTourModel> games) {
    state = AsyncData(state.requireValue.copyWith(games: games));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PlayerCard _player(String name) => PlayerCard(
  name: name,
  federation: '',
  title: 'GM',
  rating: 2700,
  countryCode: '',
  team: null,
);

GamesTourModel _game(
  int i, {
  int day = 1,
  GameSource source = GameSource.supabase,
}) => GamesTourModel(
  gameId: 'g$i',
  source: source,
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
  gameDay: DateTime.utc(2026, 1, day, 16),
  lastMoveTime: DateTime.utc(2026, 1, day, 16),
  boardNr: i + 1,
  eventName: 'Winter Open',
);

Future<_Games> _mount(
  WidgetTester tester,
  List<GamesTourModel> games, {
  Stream<Map<String, LiveGameUpdate>> updates = const Stream.empty(),
  PremiumGamesType type = PremiumGamesType.gm,
}) async {
  tester.view.physicalSize = const Size(1200, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final tabs = DesktopTabsNotifier();
  final tab = tabs.open(TabKind.smartGames, title: 'Smart Games');
  final source = _Games(games);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentBroadcastGames,
        gameRepositoryProvider.overrideWithValue(_OfflineRepository()),
        subscriptionProvider.overrideWith(
          (ref) =>
              SubscriptionNotifier.stub(SubscriptionState(isSubscribed: true)),
        ),
        desktopTabsProvider.overrideWith((ref) => tabs),
        desktopSmartGamesTypeByTabIdProvider.overrideWith((ref) => {tab: type}),
        gamesListViewModeProvider.overrideWithValue(
          GamesListViewMode.chessBoard,
        ),
        premiumGamesProvider(type).overrideWith((ref) => source),
        gameUpdatesBatchStreamProvider.overrideWith((ref, key) => updates),
      ],
      child: WidgetsApp(
        color: const Color(0xff101010),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, _) {
          ResponsiveHelper.init(context);
          return FTheme(
            data: FThemes.zinc.dark,
            child: Overlay.wrap(child: DesktopSmartGamesPane(tabId: tab)),
          );
        },
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return source;
}

List<String> _mounted(WidgetTester tester) =>
    tester
        .widgetList<DesktopGameKeyboardItem>(
          find.byType(DesktopGameKeyboardItem, skipOffstage: false),
        )
        .map((item) => item.gameId)
        .toList();

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 40));
  }
  // Lets the page header finish folding or unfolding.
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets(
    'Smart Games List mounts nearby rows and reaches either end by keyboard',
    (tester) async {
      final games = List.generate(120, _game);
      await _mount(tester, games);
      final ids = _mounted(tester);
      expect(ids.first, 'g0');
      expect(ids.length, lessThan(40));
      expect(ids, isNot(contains('g118')));
      expect(find.text('White 119').hitTestable(), findsNothing);
      Offset inList(Finder finder) =>
          tester.getTopLeft(finder) -
          tester.getTopLeft(
            find
                .ancestor(of: finder, matching: find.byType(CustomScrollView))
                .first,
          );
      final first = inList(find.text('White 0'));
      expect(inList(find.text('White 1')).dy - first.dy, 38);
      await _key(tester, LogicalKeyboardKey.home);
      await _key(tester, LogicalKeyboardKey.end);
      expect(_mounted(tester).last, 'g119');
      expect(find.text('White 119').hitTestable(), findsOneWidget);
      // End aligns the last row, leaving the feed's trailing spacer below it.
      // The page header then folds, the list gains its room and settles at
      // its end, so the spacer shows under the last row.
      final viewport =
          find
              .ancestor(
                of: find.text('White 119'),
                matching: find.byType(CustomScrollView),
              )
              .first;
      final last = find.ancestor(
        of: find.text('White 119'),
        matching: find.byType(DesktopGameKeyboardItem),
      );
      final listBottom = tester.getBottomLeft(viewport).dy;
      expect(tester.getBottomLeft(last).dy, lessThanOrEqualTo(listBottom));
      expect(
        tester.getBottomLeft(last).dy,
        greaterThanOrEqualTo(listBottom - 24),
      );
      expect(_mounted(tester), isNot(contains('g0')));
      await _key(tester, LogicalKeyboardKey.home);
      // Home reveals the section header, scrolling past its four-pixel top
      // padding (the page header stays folded: the list is not at its top).
      expect(inList(find.text('White 0')), first - const Offset(0, 4));
      expect(_mounted(tester), isNot(contains('g118')));
    },
  );

  testWidgets('Smart Games List shows new results even for an unmounted game', (
    tester,
  ) async {
    final updates = StreamController<Map<String, LiveGameUpdate>>.broadcast();
    addTearDown(updates.close);
    await _mount(tester, List.generate(90, _game), updates: updates.stream);
    expect(find.text('1-0'), findsNothing);
    expect(find.text('0-1'), findsNothing);
    expect(updates.hasListener, isTrue);
    updates.add(const {
      'g0': LiveGameUpdate(gameId: 'g0', status: '1-0'),
      'g88': LiveGameUpdate(gameId: 'g88', status: '0-1'),
    });
    await tester.pump();
    await tester.pump();
    expect(find.text('1-0'), findsOneWidget);
    expect(find.text('0-1'), findsNothing);
    await _key(tester, LogicalKeyboardKey.home);
    await _key(tester, LogicalKeyboardKey.end);
    expect(find.text('0-1').hitTestable(), findsOneWidget);
    expect(find.text('1-0'), findsNothing);
  });

  testWidgets(
    'Arrow keys keep the original edge alignment after manual scrolling',
    (tester) async {
      await _mount(tester, List.generate(120, _game));
      final top = find.text('White 0');
      final position = Scrollable.of(tester.element(top)).position;
      await _key(tester, LogicalKeyboardKey.home);
      position.jumpTo(2700);
      await tester.pump();
      await _key(tester, LogicalKeyboardKey.arrowDown);
      // Scrolled, the page header has folded and the list fills the pane.
      final listRect = tester.getRect(find.byType(CustomScrollView).first);
      // The keyboard selection is above the viewport. Down should keep the
      // current end visible. Paging down would move farther from that row.
      expect(position.pixels, 2700);
      await _key(tester, LogicalKeyboardKey.arrowUp);
      final first = find.ancestor(
        of: top,
        matching: find.byType(DesktopGameKeyboardItem),
      );
      expect(tester.getRect(first).top, listRect.top);

      await _key(tester, LogicalKeyboardKey.end);
      await _key(tester, LogicalKeyboardKey.arrowUp);
      position.jumpTo(480);
      await tester.pump();
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(position.pixels, 480);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      final nextToLast = find.ancestor(
        of: find.text('White 118'),
        matching: find.byType(DesktopGameKeyboardItem),
      );
      expect(tester.getRect(nextToLast).bottom, listRect.bottom);
    },
  );

  testWidgets(
    'Opening a scrolled row keeps its ordered board window and continuation',
    (tester) async {
      // A completed offline game leaves both PGN and live refresh local.
      final games = List.generate(
        90,
        (i) => _game(
          i,
          source: GameSource.twic,
        ).copyWith(gameStatus: GameStatus.draw),
      );
      await _mount(tester, games);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DesktopSmartGamesPane)),
        listen: false,
      );
      await _key(tester, LogicalKeyboardKey.home);
      await _key(tester, LogicalKeyboardKey.end);
      await tester.tap(find.text('White 88'));
      await tester.pump(const Duration(milliseconds: 75));
      expect(container.read(boardTabGameArgsByTabIdProvider), isEmpty);
      await tester.tap(find.text('White 88'));
      await tester.pumpAndSettle();
      final tab = container.read(desktopTabsProvider).activeId;
      final board = container.read(boardTabGameArgsByTabIdProvider)[tab]!;
      expect(board.gameId, 'g88');
      // The board keeps 30 games on either side, including unmounted rows.
      expect(
        board.routeGames.map((g) => g.id),
        games.skip(58).map((g) => g.gameId),
      );
      expect(board.routeGamesContinuation, isNotNull);
    },
  );

  testWidgets('Filtering from the last date reveals a previously hidden row', (
    tester,
  ) async {
    await _mount(tester, [
      for (var i = 0; i < 120; i++) _game(i, day: i < 60 ? 2 : 1),
    ]);
    await _key(tester, LogicalKeyboardKey.home);
    await _key(tester, LogicalKeyboardKey.end);
    expect(find.text('White 119').hitTestable(), findsOneWidget);
    expect(find.text('White 38').hitTestable(), findsNothing);

    // The page header has folded; its search button brings the field back.
    await tester.tap(find.byKey(const ValueKey('collapsed-header-search')));
    await tester.pump(const Duration(milliseconds: 300));
    final search = find.byType(EditableText);
    await tester.enterText(search, 'white 38');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_mounted(tester), ['g38']);
    expect(find.text('White 38').hitTestable(), findsOneWidget);
    expect(find.text('White 119'), findsNothing);

    await tester.enterText(search, '');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('White 0').hitTestable(), findsOneWidget);
    expect(_mounted(tester).first, 'g0');
  });

  testWidgets(
    'Date headings stay visible with their games and follow replaced rows',
    (tester) async {
      final source = await _mount(tester, [
        _game(2),
        _game(0, day: 2),
        _game(1, day: 2),
      ]);
      expect(_mounted(tester), ['g0', 'g1', 'g2']);
      expect(find.text('WHITE'), findsNWidgets(2));
      expect(find.byType(DesktopGameSectionHeading), findsNWidgets(2));
      await tester.tap(find.text('2 games'));
      await tester.pump();
      expect(_mounted(tester), ['g0', 'g1', 'g2']);
      source.replace([_game(4, day: 2), _game(1, day: 2), _game(3, day: 2)]);
      await tester.pump();
      await tester.pump();
      expect(find.text('WHITE'), findsOneWidget);
      expect(find.byType(DesktopGameSectionHeading), findsOneWidget);
      expect(find.text('3 games'), findsOneWidget);
      expect(_mounted(tester), ['g1', 'g3', 'g4']);
      expect(find.text('White 0'), findsNothing);
    },
  );

  testWidgets('Event sections keep their details beside the title', (
    tester,
  ) async {
    await _mount(tester, [
      _game(0),
      _game(1),
    ], type: PremiumGamesType.classical);
    final heading = find.byType(DesktopGameSectionHeading);
    for (final label in ['Winter Open', '2 games', '2 live', 'Avg 2700']) {
      expect(
        find.descendant(of: heading, matching: find.text(label)),
        findsOneWidget,
      );
    }
    await tester.tap(find.text('2 live'));
    await tester.pump();
    expect(_mounted(tester), ['g0', 'g1']);
  });

  testWidgets('Enter opens the first game under a date after Home', (
    tester,
  ) async {
    await _mount(tester, [
      for (var i = 0; i < 3; i++)
        _game(
          i,
          day: i < 2 ? 2 : 1,
          source: GameSource.twic,
        ).copyWith(gameStatus: GameStatus.draw),
    ]);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DesktopSmartGamesPane)),
      listen: false,
    );
    await _key(tester, LogicalKeyboardKey.end);
    await _key(tester, LogicalKeyboardKey.home);
    await _key(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final tab = container.read(desktopTabsProvider).activeId;
    expect(container.read(boardTabGameArgsByTabIdProvider)[tab]?.gameId, 'g0');
  });
}
