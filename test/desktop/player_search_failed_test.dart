import 'dart:async';

import 'package:chessever/desktop/head_to_head/versus_models.dart';
import 'package:chessever/desktop/head_to_head/versus_picker_dialog.dart';
import 'package:chessever/desktop/shell/command_palette.dart';
import 'package:chessever/desktop/widgets/player_search_failed_notice.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/memorial_player.dart';
import 'package:chessever/repository/supabase/chess_player/chess_player_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart'
    show worldPlayersSearchProvider;
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/providers/supabase_combined_search_provider.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/widgets/search/enhanced_group_broadcast_local_storage.dart';
import 'package:chessever/widgets/search/search_result_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _event = GroupEventCardModel(
  id: 'e',
  title: 'Player Search',
  dates: '',
  maxAvgElo: 0,
  timeUntilStart: '',
  tourEventCategory: TourEventCategory.completed,
  timeControl: 'Standard',
  endDate: null,
  startDate: null,
);

EnhancedSearchResult _found(String name) => EnhancedSearchResult(
  tournamentResults: const [],
  playerResults: [
    SearchResult(
      tournament: _event,
      score: 95,
      matchedText: name,
      type: SearchResultType.player,
      player: SearchPlayer(
        id: name,
        name: name,
        tournamentId: 'e',
        tournamentName: 'Player Search',
      ),
    ),
  ],
);

const _failed = EnhancedSearchResult(
  tournamentResults: [],
  playerResults: [],
  playersFailed: true,
);

Future<void> _pumpPalette(
  WidgetTester tester,
  Future<EnhancedSearchResult> Function(String query) search,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        supabaseCombinedSearchProvider.overrideWith(
          (_, query) => search(query),
        ),
      ],
      child: MaterialApp(
        home: CommandPalette(
          onSelectPane: (_) {},
          onAction: (_) {},
          onDismiss: () {},
        ),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump(const Duration(milliseconds: 280));
}

void main() {
  final events = <WebEvent>[];
  setUp(() {
    events.clear();
    WebEvent.debugSink = (event, _) => events.add(event);
  });
  tearDown(() => WebEvent.debugSink = null);

  testWidgets('the palette says a search failed and retries it', (
    tester,
  ) async {
    var calls = 0;
    await _pumpPalette(tester, (_) async {
      if (calls++ == 0) return _failed;
      return _found('Zzqxname, Test');
    });
    await _type(tester, 'zzqxname');
    await tester.pumpAndSettle();

    expect(find.byType(PlayerSearchFailedNotice), findsOneWidget);
    expect(find.textContaining('No matches'), findsNothing);
    expect(events, isNot(contains(WebEvent.searchNoResults)));

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.byType(PlayerSearchFailedNotice), findsNothing);
    expect(find.text('Zzqxname, Test'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 350));
  });

  testWidgets('an empty search that worked still says no matches', (
    tester,
  ) async {
    await _pumpPalette(tester, (_) async => EnhancedSearchResult.empty());
    await _type(tester, 'zzqxname');
    await tester.pumpAndSettle();
    expect(find.byType(PlayerSearchFailedNotice), findsNothing);
    expect(find.text('No matches for "zzqxname"'), findsOneWidget);
    expect(events, contains(WebEvent.searchNoResults));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a late answer to an older query is ignored', (tester) async {
    final answers = <String, Completer<EnhancedSearchResult>>{};
    await _pumpPalette(
      tester,
      (query) => (answers[query] = Completer()).future,
    );
    // Typed without a pause, only the last word is searched.
    await tester.enterText(find.byType(TextField), 'zzq');
    await tester.pump(const Duration(milliseconds: 100));
    await _type(tester, 'zzqxold');
    expect(answers.keys, ['zzqxold']);
    await _type(tester, 'zzqxnew');

    answers['zzqxnew']!.complete(_found('New, Zzqxnew'));
    await tester.pumpAndSettle();
    answers['zzqxold']!.complete(_found('Old, Zzqxold'));
    await tester.pumpAndSettle();
    expect(find.text('New, Zzqxnew'), findsOneWidget);
    expect(find.text('Old, Zzqxold'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 350));
  });

  testWidgets('the player picker says a search failed and retries it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = _Players();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          chessPlayerRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          home: Builder(
            builder:
                (context) => TextButton(
                  onPressed:
                      () => showVersusSidePicker(
                        context,
                        kind: VersusKind.players,
                      ),
                  child: const Text('open'),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 300));

    repository.answer = () => throw Exception('timeout');
    await tester.enterText(find.byType(EditableText), 'zzqxname');
    await tester.pump(const Duration(milliseconds: 310));
    await tester.pump();
    expect(find.byType(PlayerSearchFailedNotice), findsOneWidget);
    expect(find.textContaining('No player found'), findsNothing);

    repository.answer =
        () => const PlayerNameSearchResult([
          ChessPlayer(fideid: 9, name: 'Zzqxname, Test', rating: 1800),
        ]);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(PlayerSearchFailedNotice), findsNothing);
    expect(find.byKey(const ValueKey('versus_pick_players_9')), findsOneWidget);

    // No name holds "wgm", so the title is listed; other misses stop there.
    repository.answer = () => const PlayerNameSearchResult([]);
    await tester.enterText(find.byType(EditableText), 'wgm');
    await tester.pump(const Duration(milliseconds: 310));
    await tester.pump();
    expect(repository.titles, ['WGM']);
    await tester.enterText(find.byType(EditableText), 'xq');
    await tester.pump(const Duration(milliseconds: 310));
    await tester.pump();
    expect(find.text('No player found for "xq"'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 350));
  });

  test(
    'Favorites keeps the newest answer and retries the same words',
    () async {
      final repository = _AllPlayers();
      final container = ProviderContainer(
        overrides: [
          chessPlayerRepositoryProvider.overrideWithValue(repository),
          gamebaseRepositoryProvider.overrideWithValue(_NoMemorials()),
        ],
      );
      addTearDown(container.dispose);
      container.listen(worldPlayersSearchProvider, (_, _) {});
      final notifier = container.read(worldPlayersSearchProvider.notifier);
      List<String> names() => [
        for (final p in container.read(worldPlayersSearchProvider).players)
          p.name,
      ];
      ChessPlayer player(String name) => ChessPlayer(fideid: 9, name: name);

      final old = notifier.search('zzqxold');
      final latest = notifier.search('zzqxnew');
      repository.answers['zzqxnew']!.complete([player('New, Zzqxnew')]);
      await latest;
      repository.answers['zzqxold']!.complete([player('Old, Zzqxold')]);
      await old;
      expect(names(), ['New, Zzqxnew']);

      final failing = notifier.search('zzqxfail');
      repository.answers['zzqxfail']!.completeError(Exception('timeout'));
      await failing;
      expect(container.read(worldPlayersSearchProvider).error, isNotNull);
      final retry = notifier.retry();
      repository.answers['zzqxfail']!.complete([player('Zzqxfail, Test')]);
      await retry;
      expect(names(), ['Zzqxfail, Test']);
    },
  );
}

class _Players extends Fake implements ChessPlayerRepository {
  PlayerNameSearchResult Function() answer =
      () => const PlayerNameSearchResult([]);
  final titles = <String>[];

  @override
  Future<List<ChessPlayer>> getTopPlayers({
    int limit = 30,
    int offset = 0,
    Iterable<String>? titles,
  }) async {
    this.titles.addAll(titles ?? const []);
    return const [];
  }

  @override
  Future<PlayerNameSearchResult> searchPlayersByNameWords({
    required String query,
    int limit = 30,
  }) async => answer();
}

class _AllPlayers extends Fake implements ChessPlayerRepository {
  final answers = <String, Completer<List<ChessPlayer>>>{};

  @override
  Future<List<ChessPlayer>> getTopPlayers({
    int limit = 30,
    int offset = 0,
    Iterable<String>? titles,
  }) async => const [];

  @override
  Future<List<ChessPlayer>> searchAllPlayers({
    required String query,
    int limit = 30,
    int offset = 0,
    Iterable<String>? titles,
  }) => (answers[query] = Completer()).future;
}

class _NoMemorials extends Fake implements GamebaseRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Future<List<MemorialPlayer>>.value(const []);
}
