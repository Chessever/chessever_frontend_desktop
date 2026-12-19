import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/panes/player_workspace_pane.dart';
import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/player_opening_tree_builder.dart';
import 'package:chessever/desktop/services/player_workspace_repository.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/local_chess_library.dart';
import 'package:chessever/desktop/state/player_stats_provider.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart' show FTheme, FThemes, FToaster;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/desktop_premium_test_overrides.dart';
import 'support/phone_prep_games_sample.dart';
import 'support/phone_prep_sample.dart';

class _Store extends PlayerWorkspaceRepository {
  _Store(this.snapshot);
  PlayerWorkspaceSnapshot snapshot;
  @override
  Future<PlayerWorkspaceSnapshot> loadSnapshot() async => snapshot;
  @override
  Future<void> saveSnapshot(PlayerWorkspaceSnapshot next) async {
    snapshot = next;
  }
}

class _Cache extends LocalChessDatabaseRepository {
  _Cache() : super(database: () async => throw StateError('No test database'));
  @override
  PlayerOpeningTreeIndex? loadCompactOpeningTreeIndexForDatabase({
    required String databasePath,
  }) => null;
  @override
  Future<PlayerOpeningTreeIndex?> loadOpeningTreeIndexForDatabase({
    required String databasePath,
  }) async => null;
}

/// Table layout preferences, read and written in memory.
class _Db implements AppDatabase {
  final _values = <String, Object?>{};
  @override
  Future<T?> getJson<T>(String key) async => _values[key] as T?;
  @override
  Future<void> setJson(String key, Object value) async => _values[key] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _profile = PlayerWorkspacePlayer(
  id: 'prep',
  displayName: 'Magnus Carlsen',
  createdAtMs: 1,
  accounts: {
    PlayerWorkspaceSource.chessever: PlayerWorkspaceAccount(
      source: PlayerWorkspaceSource.chessever,
      username: 'Magnus Carlsen',
      pgnPath: 'sample/prep.pgn',
      gameCount: 130,
    ),
    PlayerWorkspaceSource.lichess: PlayerWorkspaceAccount(
      source: PlayerWorkspaceSource.lichess,
      username: 'DrNykterstein',
      pgnPath: 'sample/lichess.pgn',
      gameCount: 96,
    ),
  },
);

Future<ProviderContainer> _pump(
  WidgetTester t, {
  required List<PlayerWorkspacePlayer> players,
  String? openPlayerId,
  LinkedPrepSection? link,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(1400, 760);
  addTearDown(t.view.reset);
  final store = _Store(
    PlayerWorkspaceSnapshot(players: players, selectedPlayerId: openPlayerId),
  );
  final cache = _Cache();
  final container = ProviderContainer(
    overrides: [
      ...desktopPremiumTestOverrides,
      appDatabaseProvider.overrideWithValue(_Db()),
      boardSettingsProviderNew.overrideWith(PrepTestSettings.new),
      engineSettingsProviderNew.overrideWith(PrepTestEngine.new),
      playerWorkspaceRepositoryProvider.overrideWithValue(store),
      playerWorkspaceProvider.overrideWith(
        (ref) => PlayerWorkspaceNotifier(
          workspaceRepository: store,
          gamebaseRepository: ref.watch(gamebaseRepositoryProvider),
          localRepository: cache,
        ),
      ),
      localChessDatabaseRepositoryProvider.overrideWithValue(cache),
      localChessLibraryProvider.overrideWith(
        (ref) => LocalChessLibraryNotifier(localDatabaseRepository: cache),
      ),
      playerStatsProvider.overrideWith(
        (_, request) async => phonePrepSampleFor(request),
      ),
      playerWorkspaceGamesSourceProvider.overrideWith(
        (_, key) async => samplePrepGames(key.path),
      ),
    ],
  );
  addTearDown(container.dispose);
  final tabs = container.read(desktopTabsProvider.notifier);
  final tabId = tabs.open(TabKind.players, reuseExisting: false);
  if (openPlayerId != null) {
    tabs.navigateActive(
      TabKind.players,
      subtitle: playerWorkspaceRouteSubtitle(openPlayerId),
    );
  }
  if (link != null) {
    container.read(linkedPrepSectionProvider(tabId).notifier).state = link;
  }
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        builder: (context, child) {
          ResponsiveHelper.init(context);
          return FTheme(
            data: FThemes.zinc.dark,
            child: FToaster(child: child!),
          );
        },
        home: Scaffold(body: PlayerWorkspacePane(tabId: tabId)),
      ),
    ),
  );
  await _settle(t);
  return container;
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 150));
  }
}

/// The bar's reveal control only exists, and only takes taps, while folded.
bool _barShown(WidgetTester t) {
  final reveal = find.byKey(const ValueKey('collapsed-header-reveal'));
  return reveal.evaluate().isNotEmpty &&
      reveal.hitTestable().evaluate().isNotEmpty;
}

Future<void> _scroll(WidgetTester t, Finder list, double dy) async {
  await t.drag(list, Offset(0, -dy));
  await _settle(t);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Prepare list folds its title, player count and search', (
    t,
  ) async {
    await _pump(
      t,
      players: [
        for (var i = 0; i < 40; i++)
          PlayerWorkspacePlayer(
            id: 'p$i',
            displayName: 'Player $i',
            createdAtMs: i,
          ),
      ],
    );
    final layout = find.byType(CollapsingHeaderLayout);
    expect(layout, findsOneWidget);
    expect(find.text('Players'), findsWidgets);
    expect(_barShown(t), isFalse);

    final list = find.byType(ListView).first;
    await _scroll(t, list, 300);
    expect(_barShown(t), isTrue);
    // The bar keeps the title and the main action.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('collapsed-header-title')),
        matching: find.text('Players'),
      ),
      findsOneWidget,
    );

    // Search brings the header back with its field focused.
    await t.tap(find.byKey(const ValueKey('collapsed-header-search')));
    await _settle(t);
    expect(_barShown(t), isFalse);
    final field = t.widget<EditableText>(find.byType(EditableText).first);
    expect(field.focusNode.hasFocus, isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('Prepare profile Games folds the tabs and source row', (t) async {
    await _pump(
      t,
      players: const [_profile],
      openPlayerId: _profile.id,
      link: LinkedPrepSection.games,
    );
    await _settle(t);
    final layout = find.byType(CollapsingHeaderLayout);
    expect(layout, findsOneWidget);
    expect(find.byKey(const ValueKey('player-source-caption')), findsOneWidget);
    expect(_barShown(t), isFalse);

    expect(find.text('Sync new games'), findsNothing);
    expect(find.text('Columns'), findsOneWidget);
    expect(
      t.getCenter(find.text('Columns')).dy,
      closeTo(t.getCenter(find.text('Filters')).dy, 1),
    );
    await t.tap(find.text('Columns'));
    await _settle(t);
    expect(find.text('Reset columns'), findsOneWidget);
    await t.tap(find.text('Reset columns'));
    await _settle(t);
    final table = find.byKey(const ValueKey('local-games-table-list'));
    expect(table, findsOneWidget);
    final top = t.getTopLeft(table).dy;
    await _scroll(t, table, 400);
    expect(_barShown(t), isTrue);
    // The table gains the room the header gave up.
    expect(t.getTopLeft(table).dy, lessThan(top - 40));

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('collapsed-header-title')),
        matching: find.text('Magnus Carlsen'),
      ),
      findsOneWidget,
    );

    // Back at the top the header unfolds.
    await _scroll(t, table, -2000);
    expect(_barShown(t), isFalse);

    // The bar keeps the profile tabs: another tab opens from it, and the
    // tab strip moves back out of the Games header.
    await _scroll(t, table, 400);
    expect(_barShown(t), isTrue);
    await t.tap(find.text('Accounts').hitTestable().first);
    await _settle(t);
    expect(find.byType(CollapsingHeaderLayout), findsNothing);
    expect(find.text('Connected accounts'), findsOneWidget);
    expect(find.text('Sync new games'), findsNWidgets(2));
    expect(find.text('Reinstall source'), findsNothing);
    final menu = find.bySemanticsLabel('Account actions').hitTestable();
    await t.tap(menu.last);
    await _settle(t);
    expect(find.text('Reinstall source'), findsOneWidget);
    expect(find.text('Remove account'), findsOneWidget);
    expect(find.text('Add another username'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
