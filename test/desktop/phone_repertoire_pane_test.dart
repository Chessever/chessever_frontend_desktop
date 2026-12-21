import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart' show FIcons, FTheme, FThemes, FToaster;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/panes/repertoire_pane.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_actions.dart';
import 'package:chessever/desktop/repertoire/repertoire_feed.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_feed_view.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/authentication/model/app_user.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/repository/local_storage/local_storage_repository.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:chessever/utils/date_time_provider.dart';
import 'package:chessever/utils/chessground_image_cache.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:chessever/widgets/search/eco_browse_tree.dart';
import 'support/collections_fakes.dart';
import 'support/phone_screenshots.dart';

const _account = 'reader';
const _najdorf = [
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
const _spanish = ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5'];
const _carlsbad = ['d4', 'd5', 'c4', 'e6', 'Nc3', 'Nf6', 'cxd5', 'exd5'];

RepertoireOpening _opening(String code, String name, List<String> moves) =>
    RepertoireOpening.fromJson({
      'eco': code,
      'label': name,
      'moves': moves,
      'aggregate': false,
    })!;
RepertoirePosition _position(String title, List<String> moves) =>
    RepertoirePosition.fromJson({
      'fen': repertoireLineEnd(moves)!.fen,
      'title': title,
      'moves': moves,
    })!;

class _Settings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => BoardSettingsNew(
    showEvaluationBar: false,
    gamesListViewModeIndex: GamesListViewMode.chessBoardGrid.index,
  );
  @override
  Future<void> setGamesListViewModeIndex(int index) async {
    state = AsyncValue.data(
      state.requireValue.copyWith(gamesListViewModeIndex: index),
    );
  }
}

class _NoEngine extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async =>
      const EngineSettings(showEngineGauge: false);
}

class _NoFavorites extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => const [];
}

class _Feed extends RepertoireFeedNotifier {
  _Feed(this.onRead);
  final VoidCallback onRead;
  @override
  RepertoireFeedState build(RepertoireFeedKey arg) {
    onRead();
    final today = DateTime.now().toUtc();
    final players = [
      ('Carlsen, Magnus', 'NOR', 2831),
      ('Caruana, Fabiano', 'USA', 2792),
      ('Gukesh D', 'IND', 2783),
      ('Nakamura, Hikaru', 'USA', 2802),
      ('Giri, Anish', 'NED', 2730),
      ('Keymer, Vincent', 'GER', 2752),
      ('Abdusattorov, Nodirbek', 'UZB', 2760),
      ('Firouzja, Alireza', 'FRA', 2755),
    ];
    PlayerCard player(int i) {
      final (name, fed, rating) = players[i];
      return PlayerCard(
        name: name,
        federation: fed,
        title: 'GM',
        rating: rating,
        countryCode: fed,
        team: null,
      );
    }

    GamesTourModel game(int i, List<String> moves, String last) {
      return GamesTourModel(
        gameId: 'sample-$i',
        source: GameSource.gamebase,
        whitePlayer: player(i * 2),
        blackPlayer: player(i * 2 + 1),
        whiteTimeDisplay: '24:05',
        blackTimeDisplay: '18:23',
        whiteClockCentiseconds: 144500,
        blackClockCentiseconds: 110300,
        gameStatus:
            [
              GameStatus.whiteWins,
              GameStatus.ongoing,
              GameStatus.blackWins,
              GameStatus.draw,
            ][i],
        gameDay: i < 2 ? today : today.subtract(const Duration(days: 1)),
        fen: repertoireLineEnd(moves)!.fen,
        lastMove: last,
        lastMoveTime: today,
        roundId: 'round',
        tourId: 'sample',
        eventName: i < 2 ? 'Norway Chess' : 'Grand Chess Tour',
      );
    }

    final games = switch (arg.match.fallbackEcoCodes.singleOrNull) {
      'B90' => [
        game(0, [..._najdorf, 'Be3', 'e5', 'Nb3', 'Be6'], 'c8e6'),
        game(3, [..._najdorf, 'Bg5', 'e6', 'f4', 'Be7', 'Qf3'], 'd1f3'),
      ],
      'C60' => [
        game(1, [..._spanish, 'a6', 'Ba4', 'Nf6', 'O-O', 'Be7'], 'f8e7'),
      ],
      _ when arg.match.positionKeys.length == 1 => [
        game(2, [..._carlsbad, 'Bg5', 'Be7', 'e3', 'O-O'], 'e8g8'),
      ],
      _ => [
        game(0, [..._najdorf, 'Be3', 'e5', 'Nb3', 'Be6'], 'c8e6'),
        game(1, [..._spanish, 'a6', 'Ba4', 'Nf6', 'O-O', 'Be7'], 'f8e7'),
        game(2, [..._carlsbad, 'Bg5', 'Be7', 'e3', 'O-O'], 'e8g8'),
        game(3, [..._najdorf, 'Bg5', 'e6', 'f4', 'Be7', 'Qf3'], 'd1f3'),
      ],
    };
    return RepertoireFeedState(
      loaded: true,
      days: [
        (day: today, games: games.take(2).toList()),
        (
          day: today.subtract(const Duration(days: 1)),
          games: games.skip(2).toList(),
        ),
      ],
    );
  }

  @override
  Future<void> refresh() async {}
}

Future<void> _settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 410));
  await t.pump(const Duration(milliseconds: 260));
  await t.pump();
}

Future<void> _tap(WidgetTester t, Finder target) async {
  await t.tap(target);
  await _settle(t);
}

Finder _button(String label) =>
    find.byWidgetPredicate((w) => w is PhoneEventButton && w.label == label);
Finder _key(String id) => find.byKey(ValueKey(id));

Future<ProviderContainer> _open(
  WidgetTester t, {
  bool premium = true,
  bool openings = true,
  bool positions = true,
  VoidCallback? onBack,
  VoidCallback? onRead,
  VoidCallback? onAsk,
  RepertoireFocusRequest? request,
  Size size = const Size(390, 760),
}) async {
  t.view.physicalSize = size;
  if (Platform.environment['PHONE_SHOTS_DIR'] != null) {
    await t.runAsync(
      () => ChessgroundImageCache.preloadPieceSet(
        const BoardSettingsNew().pieceSet,
      ),
    );
  }
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final prefs = (await SharedPreferencesService.instance.ensureInitialized())!;
  await prefs.clear();
  if (openings) {
    await prefs.setString(
      repertoireOpeningsStorageKey(_account),
      RepertoireState(
        openings: [
          _opening('B90', 'Sicilian Najdorf', _najdorf),
          _opening('C60', 'Ruy Lopez', _spanish),
        ],
      ).encode(),
    );
  }
  if (positions) {
    await prefs.setString(
      repertoirePositionsStorageKey(_account),
      encodeRepertoirePositions([
        _position('Carlsbad structure', _carlsbad),
        _position('Isolated queen’s pawn', [
          'd4',
          'd5',
          'c4',
          'e6',
          'Nc3',
          'c5',
          'cxd5',
          'exd5',
          'Nf3',
          'Nc6',
          'g3',
          'cxd4',
          'Nxd4',
        ]),
      ]),
    );
  }
  final c = ProviderContainer(
    overrides: [
      currentUserProvider.overrideWithValue(
        AppUser(id: _account, createdAt: DateTime.utc(2026)),
      ),
      subscriptionProvider.overrideWith(
        (_) =>
            FakeSubscription(premium ? premiumSubscription : freeSubscription),
      ),
      repertoireFeedProvider.overrideWith(() => _Feed(onRead ?? () {})),
      repertoirePremiumPromptProvider.overrideWithValue((_, ask) async {
        onAsk?.call();
        return false;
      }),
      repertoireAlertProbeProvider.overrideWithValue((_) async => true),
      shouldStreamProvider.overrideWith((_) => false),
      dateTimeProvider.overrideWith((_) => Stream.value(DateTime.now())),
      boardSettingsProviderNew.overrideWith(_Settings.new),
      engineSettingsProviderNew.overrideWith(_NoEngine.new),
      favoritePlayersProviderNew.overrideWith(_NoFavorites.new),
    ],
  );
  addTearDown(c.dispose);
  if (request != null) {
    c.read(repertoireFocusRequestProvider.notifier).state = request;
  }
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: RepaintBoundary(
        key: phoneShotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return FTheme(
                data: FThemes.zinc.dark,
                child: FToaster(
                  child: Scaffold(
                    body: CompactWebLayout(
                      enabled: true,
                      child: PhoneWebActions(
                        onBack: onBack,
                        onPane: (_) {},
                        onBotvinnik: () {},
                        onSearch: () {},
                        onProfile: ({onTodayOptions}) {},
                        child: const RepertoirePane(tabId: 'repertoire'),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
  await _settle(t);
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPhoneFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final shots = Platform.environment['PHONE_SHOTS_DIR'];
  Future<void> capture(WidgetTester t, String name) async {
    if (shots != null) await capturePhoneShot(t, shots, name);
  }

  testWidgets(
    'empty repertoire offers both add paths without tabs or desktop instructions',
    (t) async {
      await _open(t, openings: false, positions: false);
      expect(find.text('Saved'), findsNothing);
      expect(find.textContaining('right-click'), findsNothing);
      await capture(t, 'empty');
      await _tap(t, _key('repertoire_add'));
      expect(find.text('Add Opening'), findsOneWidget);
      expect(find.text('Add Position'), findsOneWidget);
      await capture(t, 'empty-add');
    },
  );
  testWidgets(
    'Games layouts, Live first and Saved actions share the same phone shell',
    (t) async {
      var backs = 0;
      final c = await _open(t, onBack: () => backs++);
      expect(find.text('Repertoire'), findsOneWidget);
      expect(find.byType(PhoneGameViewButton), findsOneWidget);
      expect(_key('repertoire_add'), findsNothing);
      await capture(t, 'games');
      await _tap(t, find.textContaining('Today •'));
      await capture(t, 'folded');
      await _tap(t, find.textContaining('Today •'));
      await _tap(t, _key('repertoire_live_first'));
      await capture(t, 'live');
      await _tap(t, _key('repertoire_live_first'));
      await _tap(t, find.byType(PhoneGameViewButton));
      expect(c.read(gamesListViewModeProvider), GamesListViewMode.chessBoard);
      await capture(t, 'large');
      await _tap(t, find.byType(PhoneGameViewButton));
      expect(c.read(gamesListViewModeProvider), GamesListViewMode.gamesCard);
      await capture(t, 'pairings');
      await _tap(t, find.byType(PhoneGameViewButton));
      await _tap(t, find.text('Saved'));
      expect(find.text('Openings'), findsOneWidget);
      expect(find.byType(PhoneGameViewButton), findsNothing);
      await capture(t, 'saved');
      await _tap(t, find.text('Ruy Lopez'));
      await capture(t, 'spanish');
      await _tap(t, _button('Back'));
      await _tap(t, _key('repertoire_add'));
      await capture(t, 'add');
      await t.tapAt(const Offset(40, 50));
      await _settle(t);
      await _tap(t, find.text('Sicilian Najdorf'));
      expect(find.text('Saved'), findsNothing);
      expect(_key('repertoire_entry_strip'), findsOneWidget);
      await capture(t, 'opening');
      await _tap(t, _button('Remove saved entry'));
      expect(find.text('Remove from Repertoire?'), findsOneWidget);
      await capture(t, 'confirm');
      await _tap(t, find.text('Cancel'));
      await _tap(t, _button('Back'));
      expect(backs, 0);
      expect(find.text('Openings'), findsOneWidget);
      await _tap(t, find.text('Carlsbad structure'));
      await capture(t, 'position');
      await _tap(t, _button('Back'));
      await _tap(t, find.text('Isolated queen’s pawn'));
      await capture(t, 'iqp');
      await _tap(t, _button('Back'));
      await _tap(t, _button('Back'));
      expect(backs, 1);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('removing a focused opening returns to Saved with Undo', (
    t,
  ) async {
    await _open(t, request: const RepertoireFocusRequest(ecoCode: 'b90'));
    await _tap(t, _button('Remove saved entry'));
    await _tap(t, find.text('Remove'));
    expect(find.text('Saved'), findsOneWidget);
    expect(find.text('Sicilian Najdorf'), findsNothing);
    expect(find.text('Ruy Lopez'), findsOneWidget);
    await capture(t, 'opening-removed');
    await _tap(t, find.text('Undo'));
    expect(find.text('Sicilian Najdorf'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'gated union stays on Saved and asks before any games, a position\'s included',
    (t) async {
      int reads = 0, asks = 0;
      await _open(
        t,
        premium: false,
        onRead: () => reads++,
        onAsk: () => asks++,
      );
      expect(find.text('Openings'), findsOneWidget);
      await capture(t, 'free');
      await t.dragFrom(const Offset(50, 175), const Offset(265, 0));
      await _settle(t);
      expect(asks, 0);
      await _tap(t, find.text('Games'));
      await _tap(t, find.text('Sicilian Najdorf'));
      expect(asks, 2);
      expect(reads, 0);
      // Trello #1529: a saved position asks too, and reads nothing.
      await _tap(t, find.text('Carlsbad structure'));
      expect(asks, 3);
      expect(reads, 0);
      expect(_key('repertoire_entry_strip'), findsNothing);
      expect(find.text('Positions'), findsOneWidget);
    },
  );
  testWidgets(
    'positions alone: a free reader stays on Saved and every way in asks',
    (t) async {
      int reads = 0, asks = 0;
      await _open(
        t,
        premium: false,
        openings: false,
        onRead: () => reads++,
        onAsk: () => asks++,
      );
      expect(_key('repertoire_whole'), findsNothing);
      expect(find.text('Positions'), findsOneWidget);
      // A swipe never reveals or requests the feed.
      await t.dragFrom(const Offset(45, 184), const Offset(249, 0));
      await _settle(t);
      expect(_key('repertoire_whole'), findsNothing);
      expect(asks, 0);
      await _tap(t, find.text('Games'));
      expect(asks, 1);
      await _tap(t, find.text('Carlsbad structure'));
      expect(asks, 2);
      expect(reads, 0);
      expect(_key('repertoire_entry_strip'), findsNothing);
    },
  );
  testWidgets('a link naming a saved position shows its locked note', (
    t,
  ) async {
    int reads = 0;
    await _open(
      t,
      premium: false,
      onRead: () => reads++,
      request: RepertoireFocusRequest(
        positionKey: repertoirePositionKey(repertoireLineEnd(_carlsbad)!.fen),
      ),
    );
    expect(_key('repertoire_entry_strip'), findsOneWidget);
    expect(find.text('Games in Repertoire are Premium'), findsOneWidget);
    expect(reads, 0);
  });
  testWidgets(
    'positions alone with Premium: edge gestures, swiping both ways',
    (t) async {
      await _open(t, openings: false);
      expect(_key('repertoire_whole'), findsOneWidget);
      await t.dragFrom(const Offset(380, 210), const Offset(-255, 0));
      await _settle(t);
      expect(_key('repertoire_whole'), findsOneWidget);
      await t.dragFrom(const Offset(310, 184), const Offset(-260, 0));
      await _settle(t);
      expect(find.text('Positions'), findsOneWidget);
      await t.dragFrom(const Offset(45, 184), const Offset(249, 0));
      await _settle(t);
      expect(_key('repertoire_whole'), findsOneWidget);
    },
  );
  testWidgets('filter draft applies all criteria together and survives tabs', (
    t,
  ) async {
    final c = await _open(t);
    await _tap(t, _button('Filter games'));
    await capture(t, 'filters');
    await _tap(t, find.text('Classical'));
    await _tap(t, find.text('GM 2500+'));
    await _tap(t, find.text('Strongest first'));
    expect(c.read(myRepertoireProvider(_account)).filters.activeFilterCount, 0);
    await capture(t, 'filters-selected');
    await _tap(t, find.text('Apply'));
    final filters = c.read(myRepertoireProvider(_account)).filters;
    expect(filters.timeControl, GameTimeControlFilter.classical);
    expect(filters.minRating, 2500);
    expect(
      filters.sorts.single.field,
      RepertoireSortChoice.strongest.criterion!.field,
    );
    await capture(t, 'filtered');
    await _tap(t, find.text('Saved'));
    await _tap(t, find.text('Games'));
    await _tap(t, _button('Filter games (3)'));
    await _tap(t, find.text('Reset'));
    await _tap(t, find.text('Apply'));
    expect(
      c.read(myRepertoireProvider(_account)).filters.hasActiveFilters,
      isFalse,
    );
  });
  testWidgets('entry links, star prompt and list actions', (t) async {
    await _open(t, request: const RepertoireFocusRequest(ecoCode: 'b90'));
    expect(_key('repertoire_entry_strip'), findsOneWidget);
    expect(find.text('Sicilian Najdorf'), findsOneWidget);
    await _tap(t, _button('Back'));
    await _tap(t, _button('Star your repertoire'));
    expect(find.text('Just star'), findsOneWidget);
    await capture(t, 'star');
    await t.tapAt(const Offset(15, 15));
    await _settle(t);
    await _tap(t, _button('Actions for Sicilian Najdorf'));
    await capture(t, 'more');
    await _tap(t, find.text('Select multiple'));
    await capture(t, 'multiple');
  });
  testWidgets(
    'Add Opening stays open after a save, adds several at once and edits '
    'saved openings',
    (t) async {
      final c = await _open(t, openings: false, positions: false);
      await _tap(t, _key('repertoire_add'));
      await _tap(t, find.text('Add Opening'));
      Future<void> tick(Finder target) async {
        await t.ensureVisible(target);
        await _settle(t);
        await _tap(t, target);
      }

      final roots = ecoFilterBrowseTree()['A']!;
      await tick(_key('repertoire-opening-${roots[0].suggestion.id}'));
      await tick(_key('repertoire-opening-${roots[1].suggestion.id}'));
      await tick(_key('repertoire-save-opening'));
      expect(c.read(myRepertoireProvider(_account)).openings, hasLength(2));
      // Still choosing, the saved ones listed and ticked on top.
      expect(find.text('2 openings added'), findsOneWidget);
      expect(find.text('Edit Openings'), findsOneWidget);
      expect(find.text('In your Repertoire', skipOffstage: false), findsOne);

      // Untick one saved opening: one tap removes it, Undo puts it back.
      final first = RepertoireOpening(roots[0].suggestion.selection).id;
      await t.scrollUntilVisible(
        _key('repertoire-opening-saved:$first'),
        -120,
        scrollable: find.byType(Scrollable).last,
      );
      await tick(_key('repertoire-opening-saved:$first'));
      expect(find.text('Remove 1 opening'), findsOneWidget);
      await tick(_key('repertoire-save-opening'));
      expect(c.read(myRepertoireProvider(_account)).openings, hasLength(1));
      await tick(_key('repertoire-opening-undo'));
      expect(c.read(myRepertoireProvider(_account)).openings, hasLength(2));

      // Back is the way out, then one summary on the page.
      await _tap(t, find.byIcon(FIcons.chevronLeft).last);
      expect(find.text('Edit Openings'), findsNothing);
      expect(find.text('2 openings added'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'adding the first position stays on Saved, opens its games and supports Undo',
    (t) async {
      final c = await _open(t, openings: false, positions: false);
      await _tap(t, _key('repertoire_add'));
      await _tap(t, find.text('Add Position'));
      await _tap(t, _key('repertoire-position-input'));
      Finder field(String id) => find.descendant(
        of: _key('repertoire-position-$id'),
        matching: find.byType(TextField),
      );
      await t.enterText(field('fen'), '1.d4 Nf6');
      await _settle(t);
      await t.enterText(field('title'), 'My line');
      await _settle(t);
      await _tap(t, _key('repertoire-save-position'));
      expect(
        c.read(repertoirePositionsProvider(_account)).single.title,
        'My line',
      );
      // The sheet stays open to add more; Back returns to the page.
      expect(find.text('Position added'), findsOneWidget);
      await _tap(t, find.byIcon(FIcons.chevronLeft).last);
      expect(find.text('Positions'), findsOneWidget);
      await capture(t, 'added');
      await _tap(t, find.text('See games'));
      expect(_key('repertoire_entry_strip'), findsOneWidget);
      await capture(t, 'my-line');
      await _tap(t, _button('Remove saved entry'));
      await capture(t, 'my-confirm');
      await _tap(t, find.text('Remove'));
      expect(c.read(repertoirePositionsProvider(_account)), isEmpty);
      expect(find.text('Follow your openings'), findsOneWidget);
      await capture(t, 'removed');
      await _tap(t, find.text('Undo'));
      await capture(t, 'restored');
      expect(
        c.read(repertoirePositionsProvider(_account)).single.title,
        'My line',
      );
      expect(t.takeException(), isNull);
    },
  );
  for (final size in [const Size(320, 568), const Size(740, 360)]) {
    testWidgets('Repertoire fits $size and returns to the list', (t) async {
      await _open(t, size: size);
      await _tap(t, find.text('Saved'));
      await _tap(t, find.text('Sicilian Najdorf'));
      await _tap(t, _button('Back'));
      expect(find.text('Openings'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
