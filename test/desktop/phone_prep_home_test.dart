import 'dart:async';
import 'dart:io';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/services/player_workspace_repository.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever/screens/gamebase/models/gamebase_player.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/phone_prep_host.dart';
import 'support/phone_screenshots.dart';

const _people = [
  ('1503014', 'Magnus Carlsen', 'NOR', 2778),
  ('2016192', 'Hikaru Nakamura', 'USA', 2781),
  ('2020009', 'Fabiano Caruana', 'USA', 2772),
  ('46616543', 'Gukesh D', 'IND', 2760),
  ('24116068', 'Ian Nepomniachtchi', 'RUS', 2753),
  ('12573981', 'Alireza Firouzja', 'FRA', 2749),
  ('8602883', 'Nodirbek Abdusattorov', 'UZB', 2748),
  ('35009192', 'Arjun Erigaisi', 'IND', 2747),
];
GamebasePlayer _person(int i) {
  final (fide, name, country, rating) = _people[i];
  return GamebasePlayer(
    id: 'db$i',
    fideId: fide,
    name: name,
    title: 'GM',
    gender: PlayerGender.male,
    fed: country,
    ratingClassical: rating,
  );
}

PlayerWorkspacePlayer _profile(int i, int games) {
  final (fide, name, country, rating) = _people[i];
  return PlayerWorkspacePlayer(
    id: 'player$i',
    displayName: 'GM $name',
    createdAtMs: 9 - i,
    fideId: fide,
    title: 'GM',
    country: country,
    accounts: {
      PlayerWorkspaceSource.chessever: PlayerWorkspaceAccount(
        source: PlayerWorkspaceSource.chessever,
        username: name,
        ratings: {'Classical': rating},
        gameCount: games,
      ),
      if (i == 0)
        PlayerWorkspaceSource.lichess: const PlayerWorkspaceAccount(
          source: PlayerWorkspaceSource.lichess,
          username: 'DrNykterstein',
          gameCount: 96,
        ),
      if (i == 0)
        PlayerWorkspaceSource.chesscom: const PlayerWorkspaceAccount(
          source: PlayerWorkspaceSource.chesscom,
          username: 'MagnusCarlsen',
          gameCount: 48,
        ),
    },
  );
}

class _Store extends PlayerWorkspaceRepository {
  _Store({bool empty = false})
    : snapshot = PlayerWorkspaceSnapshot(
        players:
            empty
                ? []
                : [
                  _profile(0, 130),
                  _profile(2, 1287),
                  _profile(3, 276),
                  _profile(5, 0),
                  const PlayerWorkspacePlayer(
                    id: 'manual',
                    displayName: 'Club opponent',
                    createdAtMs: 1,
                  ),
                ],
      );
  PlayerWorkspaceSnapshot snapshot;
  final queries = <String>[];
  final resolved = <String>[];
  Completer<List<GamebasePlayer>>? first;
  bool mismatch = false;
  @override
  Future<PlayerWorkspaceSnapshot> loadSnapshot() async => snapshot;
  @override
  Future<void> saveSnapshot(PlayerWorkspaceSnapshot next) async {
    snapshot = next;
  }

  @override
  Future<GamebasePlayer?> findChessEverPlayerByFideId(
    GamebaseRepository repository,
    String fideId,
  ) async {
    resolved.add(fideId);
    return mismatch
        ? _person(0)
        : _person(_people.indexWhere((p) => p.$1 == fideId));
  }

  @override
  Future<List<GamebasePlayer>> searchChessEverPlayers(
    GamebaseRepository repository,
    String query,
  ) async {
    queries.add(query);
    if (first != null && queries.length == 1) return first!.future;
    return [
      for (int i = 0; i < _people.length; i++)
        if (_people[i].$2.toLowerCase().contains(query.toLowerCase()))
          _person(i),
    ];
  }
}

class _Favorites extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => [
    FavoritePlayer(
      id: 'favorite',
      userId: 'reader',
      fideId: _people[1].$1,
      playerName: _people[1].$2,
      metadata: const {'country': 'USA', 'rating': 2781, 'title': 'GM'},
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    ),
  ];
}

class _Rankings extends Fake implements RankingsReader {
  int reads = 0;
  bool paginate = false;
  @override
  Future<RankingPlayers> players(
    RankingQuery query, {
    String? cursor,
    int? limit,
    String search = '',
  }) async {
    reads++;
    return (
      players: [
        for (final (id, name, country, rating)
            in !paginate
                ? _people
                : cursor == null
                ? _people.take(3)
                : _people.skip(2))
          RankedPlayer.fromJson({
            'fideid': int.parse(id),
            'name': name,
            'title': 'GM',
            'country': country,
            'rating': rating,
          }),
      ],
      nextCursor: paginate && cursor == null ? 'next' : null,
      summary: null,
    );
  }
}

Future<ProviderContainer> _home(
  WidgetTester t,
  _Store repo, {
  Size size = const Size(390, 760),
  bool locked = false,
  VoidCallback? onBack,
  _Rankings? rankings,
}) => pumpPrepProfile(
  t,
  homeRepo: repo,
  size: size,
  onBack: onBack,
  overrides: [
    rankingsReaderProvider.overrideWithValue(rankings ?? _Rankings()),
    playerPhotoProvider.overrideWith((_, _) async => null),
    favoritePlayersProviderNew.overrideWith(_Favorites.new),
    if (locked)
      desktopAccessDecisionProvider(
        const DesktopAccessContext(
          feature: DesktopFeature.prepare,
          action: DesktopAction.create,
          origin: DesktopDiscoveryOrigin.localFile,
        ),
      ).overrideWithValue(
        const DesktopAccessDecision(
          DesktopAccess.premiumRequired,
          DesktopAccessReason.premiumPrepareTarget,
        ),
      ),
  ],
);
Finder _button(String label) =>
    find.byWidgetPredicate((w) => w is PhoneEventButton && w.label == label);
Future<void> _settle(WidgetTester t) async {
  await t.pump();
  for (int i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 250));
  }
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await _settle(t);
}

Future<void> _search(WidgetTester t, String term) async {
  await t.enterText(find.byType(EditableText), term);
  await _settle(t);
}

Future<void> _capture(WidgetTester t, String key) async {
  final shots = Platform.environment['PHONE_SHOTS_DIR'];
  if (shots != null) await capturePhoneShot(t, shots, key);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPhoneFonts);

  testWidgets(
    'profiles keep source folds and shell Back as the directory slides in',
    (t) async {
      int backs = 0;
      final ranks = _Rankings();
      await _home(t, _Store(), onBack: () => backs++, rankings: ranks);
      expect(find.text('Magnus Carlsen'), findsOneWidget);
      expect(find.text('274 games'), findsOneWidget);
      expect(ranks.reads, 0);
      await _capture(t, 'profiles');
      await _tap(t, _button('Show sources').first);
      expect(find.text('@DrNykterstein'), findsOneWidget);
      await _capture(t, 'expanded');
      await t.dragFrom(const Offset(5, 335), const Offset(-160, 0));
      await _settle(t);
      expect(ranks.reads, 0);
      await t.dragFrom(const Offset(310, 350), const Offset(-260, 0));
      await _settle(t);
      expect(find.text('Search players'), findsOneWidget);
      expect(ranks.reads, 1);
      expect(find.text('Hikaru Nakamura'), findsOneWidget);
      expect(
        t.getTopLeft(find.text('Hikaru Nakamura')).dy,
        lessThan(t.getTopLeft(find.text('Magnus Carlsen')).dy),
      );
      await _capture(t, 'players');
      await _tap(t, find.text('Profiles'));
      expect(find.text('@DrNykterstein'), findsOneWidget);
      await _tap(t, _button('Hide sources').first);
      await _tap(t, _button('Actions for Magnus Carlsen'));
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Remove player'), findsOneWidget);
      await _capture(t, 'profile-menu');
      await t.tapAt(const Offset(20, 24));
      await _settle(t);
      await _tap(t, _button('Back'));
      expect(backs, 1);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('the empty roster opens the existing add player workflow', (
    t,
  ) async {
    await _home(t, _Store(empty: true));
    expect(find.text('Prepare for your next opponent'), findsOneWidget);
    await _capture(t, 'no-profiles');
    await _tap(t, find.byKey(const ValueKey('prep_add_empty')));
    expect(find.text('Add player'), findsWidgets);
    expect(find.byType(EditableText), findsOneWidget);
    await _capture(t, 'add-player');
    await _search(t, 'Hikaru');
    expect(find.text('GM Hikaru Nakamura'), findsOneWidget);
    await _capture(t, 'add-player-match');
    await _tap(t, find.text('GM Hikaru Nakamura'));
    expect(find.text('About'), findsOneWidget);
    await _capture(t, 'new-profile');
    await _tap(t, find.byKey(const ValueKey('profile-source-manage')));
    expect(find.text('Lichess'), findsWidgets);
    await _capture(t, 'new-sources');
    expect(t.takeException(), isNull);
  });
  for (final (size, keyboard) in const [
    (Size(320, 568), 260.0),
    (Size(740, 360), 155.0),
  ]) {
    testWidgets('the add-player dialog scrolls with keyboard open at $size', (
      t,
    ) async {
      final store = _Store();
      final c = await _home(t, store, size: size);
      await _tap(t, find.byKey(const ValueKey('prep_add_floating')));
      t.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await _settle(t);
      await _search(t, 'Hikaru');
      final result = find.text('GM Hikaru Nakamura');
      await t.ensureVisible(result);
      await _settle(t);
      expect(result.hitTestable(), findsOneWidget);
      expect(t.getCenter(result).dy, lessThan(size.height - keyboard));
      final manual = find.text('Create manual player');
      await t.ensureVisible(manual);
      await _settle(t);
      expect(manual.hitTestable(), findsOneWidget);
      expect(t.getCenter(manual).dy, lessThan(size.height - keyboard));
      await t.tap(manual);
      t.view.resetViewInsets();
      await _settle(t);
      expect(
        c
            .read(playerWorkspaceProvider)
            .players
            .any((p) => p.displayName == 'Hikaru'),
        isTrue,
      );
      expect(t.takeException(), isNull);
    });
  }
  testWidgets(
    'typing searches ChessEver and saved handles, ignoring a stale result',
    (t) async {
      final store = _Store()..first = Completer<List<GamebasePlayer>>();
      await _home(t, store);
      await _tap(t, find.text('Players'));
      await _search(t, 'Arjun');
      await _search(t, 'Hikaru');
      store.first!.complete([_person(7)]);
      await _settle(t);
      expect(find.text('Hikaru Nakamura'), findsOneWidget);
      expect(find.text('Arjun Erigaisi'), findsNothing);
      await _capture(t, 'search');
      await _tap(t, find.text('Hikaru Nakamura'));
      await _capture(t, 'confirm-add');
      await _tap(t, find.text('Cancel'));
      expect(store.resolved, isEmpty);
      expect(store.snapshot.players, hasLength(5));
      await _search(t, 'DrNykterstein');
      expect(find.text('Magnus Carlsen'), findsOneWidget);
      await _search(t, 'Magnus');
      expect(find.text('Magnus Carlsen'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'directory pages deduplicate favorites and resolve only on confirmation',
    (t) async {
      final store = _Store();
      final ranks = _Rankings()..paginate = true;
      final container = await _home(t, store, rankings: ranks);
      await _tap(t, find.text('Players'));
      expect(find.text('Gukesh D'), findsNothing);
      await _tap(t, find.text('More players'));
      expect(ranks.reads, 2);
      expect(find.text('Fabiano Caruana'), findsOneWidget);
      expect(find.text('Gukesh D'), findsOneWidget);
      await _tap(t, find.text('Hikaru Nakamura'));
      expect(store.resolved, isEmpty);
      await _tap(t, find.text('Add & connect'));
      expect(store.resolved, [_people[1].$1]);
      final state = container.read(playerWorkspaceProvider);
      final player = state.playerForFideId(_people[1].$1);
      expect(player, isNotNull);
      expect(player!.chesseverPlayerId, 'db1');
      expect(find.text('Add account'), findsOneWidget);
      await _capture(t, 'add-account');
      expect(
        playerWorkspacePlayerIdFromTab(
          container.read(desktopTabsProvider).active,
        ),
        player.id,
      );
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('a different FIDE match cannot create the wrong player', (
    t,
  ) async {
    final store = _Store()..mismatch = true;
    await _home(t, store);
    await _tap(t, find.text('Players'));
    await _tap(t, find.text('Hikaru Nakamura'));
    expect(store.resolved, isEmpty);
    await _tap(t, find.text('Add & connect'));
    expect(store.resolved, [_people[1].$1]);
    expect(find.textContaining('Could not find this player'), findsOneWidget);
    expect(store.snapshot.players, hasLength(5));
    expect(t.takeException(), isNull);
  });
  testWidgets('blocked access still lets the reader search saved players', (
    t,
  ) async {
    final store = _Store();
    final ranks = _Rankings();
    await _home(t, store, locked: true, rankings: ranks);
    await _tap(t, find.text('Players'));
    await _search(t, 'DrNykterstein');
    expect(find.text('Magnus Carlsen'), findsOneWidget);
    expect(store.queries, isEmpty);
    expect(ranks.reads, 0);
    expect(t.takeException(), isNull);
  });
  testWidgets('manual addition opens one new workspace', (t) async {
    final store = _Store();
    final container = await _home(t, store);
    await _tap(t, find.text('Players'));
    await _search(t, 'Study partner');
    await _capture(t, 'manual');
    await _tap(t, find.text('Create manual player'));
    final active = container.read(desktopTabsProvider).active;
    final player = container
        .read(playerWorkspaceProvider)
        .players
        .singleWhere((e) => e.displayName == 'Study partner');
    expect(playerWorkspacePlayerIdFromTab(active), player.id);
    expect(t.takeException(), isNull);
  });
  for (final size in [const Size(320, 568), const Size(740, 360)]) {
    testWidgets('profile controls and search fit $size', (t) async {
      await _home(t, _Store(), size: size);
      await _tap(t, _button('Show sources').first);
      await _tap(t, find.text('Players'));
      await _search(t, 'Hikaru');
      expect(find.text('Hikaru Nakamura'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
