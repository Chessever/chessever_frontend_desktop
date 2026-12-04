import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:chessever/desktop/services/local_opening_tree_builder.dart';
import 'package:chessever/desktop/services/local_chess_pgn_fingerprint.dart';
import 'package:chessever/desktop/services/local_pgn_source.dart';
import 'package:chessever/desktop/services/player_opening_tree_builder.dart';
import 'package:chessever/desktop/widgets/desktop_position_games_table.dart';
import 'package:chessever/desktop/widgets/desktop_opening_explorer.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/widgets/move_hover_preview.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/screens/gamebase/models/models.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_explorer_state.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_providers.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:dartchess/dartchess.dart';
import 'package:dio/dio.dart';
import 'package:forui/forui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'support/desktop_premium_test_overrides.dart';

const _initialFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
const _localTreePgn = '''
[Event "Local DB"]
[Site "Disk"]
[Date "2024.05.02"]
[Round "3"]
[White "Carlsen"]
[Black "Nakamura"]
[WhiteTitle "GM"]
[BlackTitle "GM"]
[WhiteFed "NOR"]
[BlackFed "USA"]
[WhiteElo "2830"]
[BlackElo "2780"]
[Result "1-0"]

1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 1-0
''';

const _secondLocalTreePgn = '''
[Event "Local DB"]
[Site "Disk"]
[Date "2024.05.03"]
[Round "4"]
[White "Anand"]
[Black "Durarbayli"]
[WhiteElo "2820"]
[BlackElo "2670"]
[Result "1/2-1/2"]

1. d4 Nf6 2. c4 e6 3. Nc3 Bb4 1/2-1/2
''';

void main() {
  testWidgets('player tree empty games stays loading until download settles', (
    tester,
  ) async {
    final (container, tree) = await _mountPlayerTreeGames(tester);
    addTearDown(container.dispose);
    expect(tree.downloadRequests, greaterThan(0));
    expect(find.text('No Games Found'), findsNothing);
    expect(find.text('Loading matching games…'), findsOneWidget);

    tree.completeGames();
    // The latest zero-row read predates completion. Do not announce an empty
    // result until the table has looked at the final download snapshot.
    await tester.pump();
    expect(find.text('No matching games'), findsNothing);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('No matching games'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('player tree shows the first matching rows before completion', (
    tester,
  ) async {
    final (container, tree) = await _mountPlayerTreeGames(tester);
    addTearDown(container.dispose);
    expect(find.text('Loading matching games…'), findsOneWidget);
    final index = buildLocalOpeningTreeIndex(
      treeId: 'fixture',
      databaseId: 'player-uuid',
      games: [
        LocalOpeningTreeGameInput(
          id: 'first-match',
          rawPgn: _localTreePgn,
          sourcePath: 'first-match.pgn',
          sourceRelativePath: 'first-match.pgn',
          fileName: 'first-match.pgn',
          indexInFile: 0,
          fileGameCount: 1,
        ),
      ],
    );
    tree.publishGames(index);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('Carlsen'), findsOneWidget);
    expect(find.text('Loading matching games…'), findsNothing);
    expect(tree.downloadComplete, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('failed matching games show Retry without clearing the tree', (
    tester,
  ) async {
    final (container, tree) = await _mountPlayerTreeGames(tester);
    addTearDown(container.dispose);
    tree.failGames();
    await tester.pump();
    expect(find.text("Couldn't load matching games"), findsOneWidget);
    expect(find.text('No matching games'), findsNothing);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(tree.retries, 1);
    expect(find.text('Loading matching games…'), findsOneWidget);
    // Drain Forui's tap animation timer after asserting the retry state.
    await tester.pump(const Duration(milliseconds: 210));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('renders position search results as a table', (tester) async {
    final repository = _FakeGamebaseRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: const MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: SizedBox(
              width: 360,
              height: 520,
              child: DesktopPositionGamesTable(
                fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('WHITE'), findsOneWidget);
    expect(find.text('BLACK'), findsOneWidget);
    expect(find.text('RES'), findsOneWidget);
    expect(find.text('YEAR'), findsOneWidget);
    expect(find.text('Carlsen'), findsOneWidget);
    expect(find.text('Nakamura'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is RichText && widget.text.toPlainText() == '1–0',
      ),
      findsOneWidget,
    );
    expect(find.text('2025'), findsOneWidget);
    expect(find.text('NOTATION'), findsNothing);
    expect(find.text('1.e4'), findsOneWidget);
    expect(
      find.byKey(
        const ValueKey<String>(
          'position-game-notation-token-games-gamebase-1-0',
        ),
      ),
      findsOneWidget,
    );
    expect(
      _horizontalScrollableCountIn(
        tester,
        find.byType(DesktopPositionGamesTable),
      ),
      1,
    );
    expect(find.text('10.d4'), findsOneWidget);
    expect(find.byType(MoveHoverPreview), findsWidgets);
    expect(find.text('A29'), findsOneWidget);
    expect(find.text('English Opening'), findsOneWidget);
    expect(find.text('Four Knights'), findsOneWidget);
    expect(find.text('Freestyle Chess'), findsOneWidget);
    expect(find.text('Reykjavik'), findsOneWidget);
    expect(find.text('RPD'), findsOneWidget);
    expect(find.text('ONL'), findsOneWidget);
  });

  testWidgets('prefers broadcast name in Event column', (tester) async {
    final repository = _FakeGamebaseRepository(
      broadcastName: 'Chicago Open 2026',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: const MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: SizedBox(
              width: 900,
              height: 520,
              child: DesktopPositionGamesTable(fen: _initialFen),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Chicago Open 2026'), findsOneWidget);
    expect(find.text('Freestyle Chess'), findsNothing);
  });

  testWidgets('prefers PGN BroadcastName in Event column', (tester) async {
    final repository = _FakeGamebaseRepository(
      rowPgn:
          '[Event "Freestyle Chess"]\n'
          '[BroadcastName "Chicago Open 2026"]\n\n'
          '1. e4 *',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: const MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: SizedBox(
              width: 900,
              height: 520,
              child: DesktopPositionGamesTable(fen: _initialFen),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Chicago Open 2026'), findsOneWidget);
    expect(find.text('Freestyle Chess'), findsNothing);
  });

  testWidgets('prefers nested BroadcastName in Event column', (tester) async {
    final repository = _FakeGamebaseRepository(
      rowData: const {
        'md': {'BroadcastName': 'Chicago Open 2026'},
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: const MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: SizedBox(
              width: 900,
              height: 520,
              child: DesktopPositionGamesTable(fen: _initialFen),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Chicago Open 2026'), findsOneWidget);
    expect(find.text('Freestyle Chess'), findsNothing);
  });

  testWidgets('prefers JSON data BroadcastName in Event column', (
    tester,
  ) async {
    final repository = _FakeGamebaseRepository(
      rowDataJson: jsonEncode({
        'md': {
          'Event': 'AMP-M',
          'BroadcastName':
              'Akademickie Mistrzostwa Polski w szachach - Mezczyzni',
        },
      }),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: const MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: SizedBox(
              width: 1100,
              height: 520,
              child: DesktopPositionGamesTable(fen: _initialFen),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();

    expect(
      find.text('Akademickie Mistrzostwa Polski w szachach - Mezczyzni'),
      findsOneWidget,
    );
    expect(find.text('Freestyle Chess'), findsNothing);
  });

  testWidgets('derives broadcast title from Lichess URL for round event', (
    tester,
  ) async {
    final repository = _FakeGamebaseRepository(
      eventName: 'Round 9: Torres Rosas, Luis Carlos - Opponent',
      site:
          'https://lichess.org/broadcast/titled-tuesday-june-09-2026-boards-1-100/round-9/abc/game',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: const MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: SizedBox(
              width: 1100,
              height: 520,
              child: DesktopPositionGamesTable(fen: _initialFen),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();

    expect(
      find.text('Titled Tuesday June 09 2026 Boards 1 100'),
      findsOneWidget,
    );
    expect(
      find.text('Round 9: Torres Rosas, Luis Carlos - Opponent'),
      findsNothing,
    );
  });

  testWidgets('reference layout uses reference-style games column order', (
    tester,
  ) async {
    final repository = _FakeGamebaseRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: const MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: SizedBox(
              width: 1200,
              height: 520,
              child: DesktopPositionGamesTable(
                fen: _initialFen,
                referenceLayout: true,
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();

    final orderedHeaders = [
      'WHITE',
      'ELO W',
      'BLACK',
      'ELO B',
      'RES',
      'YEAR',
      'EVENT',
      'NOTATION',
      'ECO',
    ];
    final lefts = [
      for (final header in orderedHeaders)
        tester.getTopLeft(find.text(header)).dx,
    ];
    for (var i = 1; i < lefts.length; i++) {
      expect(lefts[i], greaterThan(lefts[i - 1]));
    }
  });

  testWidgets('standalone games layout keeps metadata before long notation', (
    tester,
  ) async {
    final repository = _FakeGamebaseRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: const MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: SizedBox(
              width: 2200,
              height: 520,
              child: DesktopPositionGamesTable(fen: _initialFen),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();

    final orderedHeaders = [
      'WHITE',
      'ELO W',
      'BLACK',
      'ELO B',
      'RES',
      'YEAR',
      'EVENT',
      'OPENING',
    ];
    final lefts = [
      for (final header in orderedHeaders)
        tester.getTopLeft(find.text(header)).dx,
    ];
    for (var i = 1; i < lefts.length; i++) {
      expect(lefts[i], greaterThan(lefts[i - 1]));
    }
    expect(find.text('NOTATION'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Freestyle Chess')).dy,
      lessThan(tester.getTopLeft(find.text('1.e4')).dy),
    );
  });

  testWidgets('pauses position game queries while inactive', (tester) async {
    final repository = _FakeGamebaseRepository();
    var active = false;
    StateSetter? setHarnessState;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: StatefulBuilder(
              builder: (context, setState) {
                setHarnessState = setState;
                return SizedBox(
                  width: 360,
                  height: 520,
                  child: DesktopPositionGamesTable(
                    fen: _initialFen,
                    active: active,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();
    expect(repository.positionGameCalls, isEmpty);

    setHarnessState!(() => active = true);
    await tester.pump();
    await tester.pump(kDesktopPositionGamesNetworkDwell);
    await tester.pumpAndSettle();

    expect(repository.positionGameCalls, hasLength(1));
    expect(find.text('Carlsen'), findsOneWidget);

    setHarnessState!(() => active = false);
    await tester.pump();
    setHarnessState!(() => active = true);
    await tester.pump();
    await tester.pumpAndSettle();

    expect(repository.positionGameCalls, hasLength(1));
  });

  testWidgets(
    'keeps previous rows visible, marked as not current, until the next '
    'position answers',
    (tester) async {
      final repository = _DeferredGamebaseRepository();
      var fen = _initialFen;
      StateSetter? setHarnessState;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
          ...desktopPremiumTestOverrides,
            gamebaseRepositoryProvider.overrideWithValue(repository),
            boardSettingsProviderNew.overrideWith(
              _TestBoardSettingsNotifier.new,
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              backgroundColor: kBackgroundColor,
              body: StatefulBuilder(
                builder: (context, setState) {
                  setHarnessState = setState;
                  return SizedBox(
                    width: 720,
                    height: 520,
                    child: DesktopPositionGamesTable(fen: fen),
                  );
                },
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      expect(repository.requests, hasLength(1));
      repository.requests.single.complete(
        _singlePositionGamesResponse(
          id: 'gamebase-old',
          white: 'Carlsen',
          black: 'Nakamura',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Carlsen'), findsOneWidget);

      final afterE4 = Chess.initial.play(NormalMove.fromUci('e2e4')).fen;
      setHarnessState!(() => fen = afterE4);
      await tester.pump();

      // The start position's rows stay readable, under the progress line:
      // they are not this position's answer.
      expect(repository.requests, hasLength(1));
      expect(find.text('Carlsen'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      await tester.pump(kDesktopPositionGamesNetworkDwell);

      expect(repository.requests, hasLength(2));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      repository.requests.last.complete(
        _singlePositionGamesResponse(
          id: 'gamebase-new',
          white: 'Kasparov',
          black: 'Kramnik',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Carlsen'), findsNothing);
      expect(find.text('Kasparov'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    },
  );

  testWidgets('debounces rapid position changes before fetching games', (
    tester,
  ) async {
    final repository = _DeferredGamebaseRepository();
    var fen = _initialFen;
    StateSetter? setHarnessState;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: StatefulBuilder(
              builder: (context, setState) {
                setHarnessState = setState;
                return SizedBox(
                  width: 720,
                  height: 520,
                  child: DesktopPositionGamesTable(fen: fen),
                );
              },
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    expect(repository.requests, hasLength(1));
    repository.requests.single.complete(
      _singlePositionGamesResponse(
        id: 'gamebase-old',
        white: 'Carlsen',
        black: 'Nakamura',
      ),
    );
    await tester.pumpAndSettle();

    final afterE4 = Chess.initial.play(NormalMove.fromUci('e2e4'));
    final afterE5 = afterE4.play(NormalMove.fromUci('e7e5'));
    final afterNf3 = afterE5.play(NormalMove.fromUci('g1f3')).fen;

    // Stepping through a line faster than the dwell asks for nothing on the
    // way; the position the reader stops on is asked for once.
    const step = Duration(milliseconds: 300);
    setHarnessState!(() => fen = afterE4.fen);
    await tester.pump();
    await tester.pump(step);
    setHarnessState!(() => fen = afterE5.fen);
    await tester.pump();
    await tester.pump(step);
    setHarnessState!(() => fen = afterNf3);
    await tester.pump();
    await tester.pump(
      kDesktopPositionGamesNetworkDwell - const Duration(milliseconds: 1),
    );

    expect(repository.requests, hasLength(1));

    await tester.pump(const Duration(milliseconds: 1));

    expect(repository.requests, hasLength(2));
    expect(repository.requestFens.last, afterNf3);
  });

  testWidgets('right-click shows context menu without opening game tab', (
    tester,
  ) async {
    final repository = _FakeGamebaseRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: const MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: SizedBox(
              width: 360,
              height: 520,
              child: DesktopPositionGamesTable(fen: _initialFen),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();
    await tester.tapAt(
      tester.getCenter(find.text('Carlsen')),
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();

    expect(find.text('Open game in new tab'), findsOneWidget);
    expect(find.text('Insert game'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(DesktopPositionGamesTable)),
    );
    expect(container.read(boardTabGameArgsByTabIdProvider), isEmpty);
  });

  testWidgets('double-tapping the player-name area opens the game tab', (
    tester,
  ) async {
    final repository = _FakeGamebaseRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: const MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: SizedBox(
              width: 360,
              height: 520,
              child: DesktopPositionGamesTable(
                fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Carlsen'));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(find.text('Carlsen'));
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(DesktopPositionGamesTable)),
    );
    final argsByTab = container.read(boardTabGameArgsByTabIdProvider);

    expect(argsByTab, hasLength(1));
    final args = argsByTab.values.single;
    expect(args.gameId, 'gamebase-1');
    expect(args.whiteName, 'Carlsen');
    expect(args.blackName, 'Nakamura');
  });

  testWidgets('one player reads the same in every source spelling', (
    tester,
  ) async {
    final repository = _FakeGamebaseRepository(
      playerRows: const [
        {'white': 'Gukesh,D', 'black': 'So,W'},
        {'white': 'Gukesh D', 'black': 'So, Wesley'},
        {'white': 'Gukesh D (IND)', 'black': 'Ding Liren'},
      ],
    );

    await tester.pumpWidget(_positionGamesTableApp(repository));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Gukesh,D'), findsNWidgets(3));
    expect(find.text('D,G'), findsNothing);
    expect(find.text('(IND),G'), findsNothing);
    expect(find.text('So,W'), findsNWidgets(2));
    // No single surname to pick out: shown as written, never "Liren,D".
    expect(find.text('Ding Liren'), findsOneWidget);
    expect(find.text('Liren,D'), findsNothing);
  });

  testWidgets('a row with a canonical name shows and opens it', (tester) async {
    final repository = _FakeGamebaseRepository(
      playerRows: const [
        {
          'white': 'Dommaraju, Gukesh',
          'whiteCanonicalName': 'Gukesh D',
          'black': 'Ding Liren',
          'blackCanonicalName': 'Ding, Liren',
        },
        {
          'white': 'Dommaraju, Gukesh',
          'black': 'Ding Liren',
          'blackCanonicalName': null,
        },
      ],
    );

    await tester.pumpWidget(_positionGamesTableApp(repository));
    await tester.pump();
    await tester.pumpAndSettle();

    // The first row uses the FIDE spelling, the second falls back cleanly.
    expect(find.text('Gukesh,D'), findsOneWidget);
    expect(find.text('Ding,L'), findsOneWidget);
    expect(find.text('Dommaraju,G'), findsOneWidget);
    expect(find.text('Ding Liren'), findsOneWidget);

    await tester.tap(find.text('Gukesh,D'));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(find.text('Gukesh,D'));
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(DesktopPositionGamesTable)),
    );
    final args = container.read(boardTabGameArgsByTabIdProvider).values.single;
    expect(args.gameId, 'gamebase-0');
    expect(args.whiteName, 'Gukesh D');
    expect(args.blackName, 'Ding, Liren');
    expect(args.databaseGames.map((game) => game.whitePlayer), [
      'Gukesh D',
      'Dommaraju, Gukesh',
    ]);
  });

  testWidgets('local opening tree rows open as local PGN tabs', (tester) async {
    final repository = _FakeGamebaseRepository();
    final temp = io.Directory.systemTemp.createTempSync('chessever_local_row_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final file = io.File('${temp.path}/local-test.pgn');
    file.writeAsStringSync(
      '${_localTreePgn.trim()}\n\n${_secondLocalTreePgn.trim()}',
    );
    final index = buildLocalOpeningTreeIndex(
      treeId: 'local:test-db',
      databaseId: 'test-db',
      games: <LocalOpeningTreeGameInput>[
        LocalOpeningTreeGameInput(
          id: 'local-game-1',
          rawPgn: _localTreePgn,
          sourcePath: file.path,
          sourceRelativePath: 'local-test.pgn',
          fileName: 'local-test.pgn',
          indexInFile: 0,
          fileGameCount: 2,
        ),
        LocalOpeningTreeGameInput(
          id: 'local-game-2',
          rawPgn: _secondLocalTreePgn,
          sourcePath: file.path,
          sourceRelativePath: 'local-test.pgn',
          fileName: 'local-test.pgn',
          indexInFile: 1,
          fileGameCount: 2,
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: SizedBox(
              width: 360,
              height: 520,
              child: DesktopPositionGamesTable(
                fen: _initialFen,
                localOpeningTreeIndex: index,
                localOpeningTreeTitle: 'Local Test DB',
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(repository.positionGameCalls, isEmpty);
    expect(find.text('Carlsen'), findsOneWidget);

    await tester.tap(find.text('Carlsen'));
    await tester.pump(const Duration(milliseconds: 40));
    // Local hydration runs on a real isolate; give it a real event loop.
    await tester.runAsync(() async {
      await tester.tap(find.text('Carlsen'));
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(DesktopPositionGamesTable)),
    );
    final args = container.read(boardTabGameArgsByTabIdProvider).values.single;

    expect(args.gameId, isNull);
    expect(args.pgn, contains('[Event "Local DB"]'));
    expect(args.localOpeningTreeIndex, same(index));
    expect(args.localOpeningTreeTitle, 'Local Test DB');
    expect(args.databaseGames, hasLength(2));
    final secondGame = args.databaseGames.singleWhere(
      (game) => game.id == 'local-game-2',
    );
    expect(secondGame.pgn, contains('1. d4 Nf6'));
    expect(secondGame.localPgnSource?.sourcePath, file.path);
    expect(secondGame.localPgnSource?.sourceIndex, 1);
    expect(
      args.librarySaveOrigin?.kind,
      BoardTabLibrarySaveOriginKind.localPgnFile,
    );
    expect(args.librarySaveOrigin?.sourcePath, file.path);
    expect(args.librarySaveOrigin?.sourceIndex, 0);
  });

  for (final action in ['open', 'insert']) {
    for (final withOffsets in [true, false]) {
      for (final change in ['grow', 'shrink', 'reorder']) {
        testWidgets(
          'retained local result $action after $change (offsets: $withOffsets)',
          (tester) async {
            final temp = io.Directory.systemTemp.createTempSync(
              'position-span-',
            );
            addTearDown(() => temp.deleteSync(recursive: true));
            final file = io.File('${temp.path}/source.pgn');
            final first = _localTreePgn.trim().replaceFirst(
              '1. e4',
              '1. e4 {original annotation}',
            );
            final second = _secondLocalTreePgn.trim();
            final original = '$first\n\n$second';
            file.writeAsStringSync(original);
            final index = buildLocalOpeningTreeIndex(
              treeId: 'local:retained',
              databaseId: 'retained',
              games: [
                LocalOpeningTreeGameInput(
                  id: 'retained-neighbor',
                  rawPgn: second,
                  sourcePath: file.path,
                  sourceRelativePath: 'source.pgn',
                  fileName: 'source.pgn',
                  indexInFile: 1,
                  fileGameCount: 2,
                  sourceByteStart:
                      withOffsets ? utf8.encode('$first\n\n').length : null,
                  sourceByteEnd:
                      withOffsets ? utf8.encode(original).length : null,
                ),
              ],
            );
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
          ...desktopPremiumTestOverrides,
                  gamebaseRepositoryProvider.overrideWithValue(
                    _FakeGamebaseRepository(),
                  ),
                  boardSettingsProviderNew.overrideWith(
                    _TestBoardSettingsNotifier.new,
                  ),
                ],
                child: FTheme(
                  data: FThemes.zinc.dark,
                  child: FToaster(
                    child: MaterialApp(
                      home: Scaffold(
                        body: DesktopPositionGamesTable(
                          fen: _initialFen,
                          localOpeningTreeIndex: index,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(find.text('Anand'), findsOneWidget);
            // Retain the actual displayed result, then change only the physical
            // source. No index rebuild is allowed to refresh its stale spans.
            final changedFirst = first.replaceFirst(
              '{original annotation}',
              change == 'grow'
                  ? '{a much longer annotation with Unicode ♞}'
                  : '',
            );
            file.writeAsStringSync(
              change == 'reorder'
                  ? '$second\n\n$first'
                  : '$changedFirst\n\n$second',
            );
            if (action == 'insert') {
              await tester.tap(
                find.text('Anand'),
                buttons: kSecondaryMouseButton,
              );
              await tester.pumpAndSettle();
              await tester.tap(find.text('Insert game'));
              // The menu's close animation runs on fake time; the isolate
              // hydration needs a real event loop.
              await tester.pumpAndSettle();
              await tester.runAsync(
                () => Future<void>.delayed(
                  const Duration(milliseconds: 250),
                ),
              );
            } else {
              await tester.tap(find.text('Anand'));
              await tester.pump(const Duration(milliseconds: 40));
              await tester.runAsync(() async {
                await tester.tap(find.text('Anand'));
                await Future<void>.delayed(const Duration(milliseconds: 250));
              });
            }
            await tester.pumpAndSettle();
            final container = ProviderScope.containerOf(
              tester.element(find.byType(DesktopPositionGamesTable)),
            );
            if (action == 'insert') {
              final request = container.read(boardGameInsertRequestProvider);
              if (change == 'reorder') {
                expect(request, isNull);
                expect(
                  find.text('Could not load PGN for insert.'),
                  findsOneWidget,
                );
              } else {
                expect(request?.pgn, second);
                expect(request?.keepCurrentPosition, isTrue);
              }
            } else {
              final tabs = container.read(boardTabGameArgsByTabIdProvider);
              if (change == 'reorder') {
                expect(tabs, isEmpty);
                expect(
                  find.text('Could not load local PGN for this game.'),
                  findsOneWidget,
                );
              } else {
                final args = tabs.values.single;
                expect(args.pgn, second);
                expect(args.librarySaveOrigin?.sourceIndex, 1);
                expect(
                  args.librarySaveOrigin?.sourcePgnFingerprint,
                  localChessPgnFingerprint(second),
                );
                expect(
                  args.librarySaveOrigin?.sourceRecordRevision,
                  localPgnRecordRevision(second),
                );
                expect(args.databaseGames.single.pgn, second);
              }
            }
          },
        );
      }
    }
  }

  testWidgets('source switch refreshes position game rows', (tester) async {
    final repository = _FakeGamebaseRepository();
    final localIndex = buildLocalOpeningTreeIndex(
      treeId: 'local:switch-db',
      databaseId: 'switch-db',
      games: <LocalOpeningTreeGameInput>[
        LocalOpeningTreeGameInput(
          id: 'local-switch-1',
          rawPgn: '''
[Event "Local Switch"]
[Site "Disk"]
[Date "2026.06.28"]
[Round "1"]
[White "Local White"]
[Black "Local Black"]
[Result "1-0"]

1. e4 e5 2. Nf3 Nc6 1-0
''',
          sourcePath: '/tmp/local-switch.pgn',
          sourceRelativePath: 'local-switch.pgn',
          fileName: 'local-switch.pgn',
          indexInFile: 0,
          fileGameCount: 1,
        ),
      ],
    );
    PlayerOpeningTreeIndex? activeLocalIndex;
    late StateSetter setHostState;
    final controller = DesktopPositionGamesTableController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return SizedBox(
                  width: 480,
                  height: 520,
                  child: DesktopPositionGamesTable(
                    fen: _initialFen,
                    controller: controller,
                    localOpeningTreeIndex: activeLocalIndex,
                    localOpeningTreeTitle: 'Switch DB',
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Carlsen'), findsOneWidget);
    expect(controller.rowIdAt(0), 'gamebase-1');

    setHostState(() => activeLocalIndex = localIndex);
    await tester.pump();
    expect(find.text('Carlsen'), findsNothing);
    await tester.pumpAndSettle();
    expect(controller.rowIdAt(0), 'local-switch-1');

    setHostState(() => activeLocalIndex = null);
    await tester.pump();
    expect(controller.rowCount, 0);
    await tester.pumpAndSettle();
    expect(controller.rowIdAt(0), 'gamebase-1');
    expect(find.text('Carlsen'), findsOneWidget);
  });

  testWidgets('opened position game carries continuation title and query', (
    tester,
  ) async {
    final repository = _FakeGamebaseRepository();
    final afterE4 = Chess.initial.play(NormalMove.fromUci('e2e4')).fen;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: SizedBox(
              width: 360,
              height: 520,
              child: DesktopPositionGamesTable(
                fen: afterE4,
                moves: const ['e2e4'],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Carlsen'));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(find.text('Carlsen'));
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(DesktopPositionGamesTable)),
    );
    final args = container.read(boardTabGameArgsByTabIdProvider).values.single;

    expect(args.databaseTitle, 'Continuation after 1.e4');
    expect(args.databaseTitle, isNot('Gamebase Database'));
    expect(args.databaseGamesPagination, isNotNull);
    expect(args.databaseGamesPagination!.query.moves, const ['e2e4']);
    expect(args.databaseGamesPagination!.nextPageNumber, 1);
  });

  testWidgets('applies explorer filters and OpenAPI sort fields to queries', (
    tester,
  ) async {
    final repository = _FakeGamebaseRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: const MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: SizedBox(
              width: 360,
              height: 520,
              child: DesktopPositionGamesTable(
                fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(DesktopPositionGamesTable)),
    );
    container
        .read(gamebaseExplorerProvider.notifier)
        .updateFilters(
          const GamebaseFilters(
            timeControls: [TimeControl.rapid],
            minRating: 2400,
            maxRating: 2900,
            yearFrom: 2000,
            yearTo: 2024,
            isOnline: true,
            sortBy: GamebaseSortField.site,
            sortDirection: GamebaseSortDirection.asc,
          ),
        );
    await tester.pumpAndSettle();

    final query = repository.positionGameCalls.last;
    expect(query.timeControl, TimeControl.rapid);
    expect(query.minRating, 2400);
    expect(query.maxRating, 2900);
    expect(query.yearFrom, 2000);
    expect(query.yearTo, 2024);
    expect(query.isOnline, isTrue);
    expect(query.sortBy, GamebaseSortField.site);
    expect(query.sortDirection, GamebaseSortDirection.asc);
    expect(query.notationPlies, 16);
  });

  testWidgets('mouse hover stays passive and click selects the games table', (
    tester,
  ) async {
    final repository = _FakeGamebaseRepository(rowCount: 20);
    final controller = DesktopPositionGamesTableController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: SizedBox(
              width: 720,
              height: 160,
              child: AnimatedBuilder(
                animation: controller,
                builder:
                    (context, _) => DesktopPositionGamesTable(
                      fen:
                          'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
                      controller: controller,
                    ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();
    final verticalScrollable = _verticalScrollableIn(
      tester,
      find.byType(DesktopPositionGamesTable),
    );
    verticalScrollable.position.jumpTo(0);
    await tester.pump();
    expect(find.text('White0'), findsOneWidget);

    final beforeHover = verticalScrollable.position.pixels;
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      pointer.hover(tester.getCenter(find.text('White0'))),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));

    expect(verticalScrollable.position.pixels, closeTo(beforeHover, 0.01));
    expect(controller.selectedRowId, isNull);

    await tester.tap(find.text('White0'));
    await tester.pump();
    expect(controller.selectedRowId, 'gamebase-0');
  });

  testWidgets('mouse hover does not scroll the opening move table', (
    tester,
  ) async {
    final repository = _FakeGamebaseRepository();
    int? focusedMoveIndex;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...desktopPremiumTestOverrides,
          gamebaseRepositoryProvider.overrideWithValue(repository),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: StatefulBuilder(
              builder:
                  (context, setState) => SizedBox(
                    width: 360,
                    height: 180,
                    child: DesktopOpeningExplorer(
                      onMove: (_) {},
                      focusedMoveIndex: focusedMoveIndex,
                      onFocusMoveIndex:
                          (index) => setState(() => focusedMoveIndex = index),
                      compactColumns: true,
                      showHeader: false,
                    ),
                  ),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DesktopOpeningExplorer)),
    );
    container.read(gamebaseExplorerProvider.notifier).setPosition(_initialFen);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    final verticalScrollable = _verticalScrollableIn(
      tester,
      find.byType(DesktopOpeningExplorer),
    );
    verticalScrollable.position.jumpTo(120);
    await tester.pump();

    final beforeHover = verticalScrollable.position.pixels;
    final target =
        tester.getTopLeft(find.byType(DesktopOpeningExplorer)) +
        const Offset(48, 126);
    final pointer = TestPointer(2, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(target));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));

    expect(focusedMoveIndex, isNotNull);
    expect(verticalScrollable.position.pixels, closeTo(beforeHover, 0.01));
  });

  testWidgets(
    'empty opening explorer fits a short board rail without overflow',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
          ...desktopPremiumTestOverrides,
            gamebaseRepositoryProvider.overrideWithValue(
              _FakeGamebaseRepository(moveAggregates: const []),
            ),
            boardSettingsProviderNew.overrideWith(
              _TestBoardSettingsNotifier.new,
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              backgroundColor: kBackgroundColor,
              body: SizedBox(
                width: 840,
                height: 120,
                child: DesktopOpeningExplorer(
                  onMove: _noopMove,
                  compactColumns: true,
                  showHeader: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('No games match this position'), findsOneWidget);
    },
  );
}

void _noopMove(String _) {}

ScrollableState _verticalScrollableIn(WidgetTester tester, Finder ancestor) {
  final scrollables = find.descendant(
    of: ancestor,
    matching: find.byType(Scrollable),
  );
  for (final element in scrollables.evaluate()) {
    final state = tester.state<ScrollableState>(
      find.byElementPredicate((candidate) => candidate == element),
    );
    final direction = state.position.axisDirection;
    if (direction == AxisDirection.down || direction == AxisDirection.up) {
      return state;
    }
  }
  throw StateError('No vertical Scrollable found.');
}

int _horizontalScrollableCountIn(WidgetTester tester, Finder ancestor) {
  final scrollables = find.descendant(
    of: ancestor,
    matching: find.byType(Scrollable),
  );
  var count = 0;
  for (final element in scrollables.evaluate()) {
    final state = tester.state<ScrollableState>(
      find.byElementPredicate((candidate) => candidate == element),
    );
    final direction = state.position.axisDirection;
    if (direction == AxisDirection.right || direction == AxisDirection.left) {
      count++;
    }
  }
  return count;
}

const _spanishContinuation = <String>[
  'e2e4',
  'e7e5',
  'g1f3',
  'b8c6',
  'f1b5',
  'a7a6',
  'b5a4',
  'g8f6',
  'e1g1',
  'f8e7',
  'f1e1',
  'b7b5',
  'a4b3',
  'd7d6',
  'c2c3',
  'e8g8',
  'h2h3',
  'c8b7',
  'd2d4',
  'e5d4',
];

const _legalFirstMoves = <String>[
  'a2a3',
  'a2a4',
  'b2b3',
  'b2b4',
  'c2c3',
  'c2c4',
  'd2d3',
  'd2d4',
  'e2e3',
  'e2e4',
  'f2f3',
  'f2f4',
  'g2g3',
  'g2g4',
  'h2h3',
  'h2h4',
  'b1a3',
  'b1c3',
  'g1f3',
  'g1h3',
];

Future<(ProviderContainer, _ControlledPlayerTree)> _mountPlayerTreeGames(
  WidgetTester tester,
) async {
  const playerId = 'player-uuid';
  late _ControlledPlayerTree tree;
  final container = ProviderContainer(
    overrides: [
      ...desktopPremiumTestOverrides,
      gamebaseRepositoryProvider.overrideWithValue(_FakeGamebaseRepository()),
      boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
      playerOpeningTreeProvider.overrideWith((ref, id) {
        tree = _ControlledPlayerTree(ref, id);
        return tree;
      }),
    ],
  );
  final explorer = container.read(gamebaseExplorerProvider.notifier);
  explorer.enableLocalPlayerTree(playerId);
  explorer.updateFilters(
    const GamebaseFilters(
      playerIds: [playerId],
      selectedPlayers: [
        GamebasePlayer(
          id: playerId,
          fideId: '',
          name: 'Carlsen',
          gender: PlayerGender.male,
          fed: 'NOR',
        ),
      ],
    ),
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(
          body: DesktopPositionGamesTable(
            fen: _initialFen,
            waitForPlayerOpeningTree: true,
            playerOpeningTreePlayerId: playerId,
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 220));
  return (container, tree);
}

class _ControlledPlayerTree extends PlayerOpeningTreeBuildController {
  _ControlledPlayerTree(Ref ref, String id) : super(ref, id) {
    state = PlayerOpeningTreeState(
      playerId: id,
      progress: const PlayerOpeningTreeProgress(
        status: PlayerOpeningTreeStatus.complete,
      ),
    );
  }

  int downloadRequests = 0;
  int retries = 0;

  @override
  void retryGamesDownload() {
    retries++;
    state = state.copyWith(
      progress: state.progress.copyWith(gamesDownloadFailed: false),
    );
  }

  void failGames() {
    state = state.copyWith(
      progress: state.progress.copyWith(gamesDownloadFailed: true),
    );
  }

  @override
  void start({bool force = false}) {}

  @override
  void requestGamesDownload() => downloadRequests++;

  bool get downloadComplete => state.progress.gamesDownloadComplete;

  void publishGames(PlayerOpeningTreeIndex index) {
    state = state.copyWith(
      index: state.index.copyWithGames(index.toGamesIndex()),
    );
  }

  void completeGames() {
    state = state.copyWith(
      progress: state.progress.copyWith(gamesDownloadComplete: true),
    );
  }
}

class _FakeGamebaseRepository extends GamebaseRepository {
  _FakeGamebaseRepository({
    this.rowCount = 1,
    this.broadcastName,
    this.rowPgn,
    this.rowData,
    this.rowDataJson,
    this.eventName = 'Freestyle Chess',
    this.site = 'Reykjavik',
    this.moveAggregates,
    this.playerRows,
  }) : super(Dio(), baseUrl: 'http://localhost');

  final int rowCount;
  final String? broadcastName;
  final String? rowPgn;
  final Map<String, dynamic>? rowData;
  final String? rowDataJson;
  final String eventName;
  final String site;
  final List<MoveAggregate>? moveAggregates;

  /// One row per entry, each entry's keys (`white`, `whiteCanonicalName`,
  /// ...) laid over the default row. Overrides [rowCount].
  final List<Map<String, Object?>>? playerRows;
  final List<_CapturedPositionGamesQuery> positionGameCalls = [];

  @override
  Future<GamebaseResponse> getMoveAggregates({
    required String fen,
    List<String> moves = const [],
    String? playerId,
    TimeControl? timeControl,
    int? minRating,
    int? maxRating,
    String? color,
    String? result,
    int? yearFrom,
    int? yearTo,
    bool? isOnline,
  }) async {
    final moves =
        moveAggregates ??
        [
          for (final (i, uci) in _legalFirstMoves.indexed)
            MoveAggregate(
              uci: uci,
              white: 38 + i,
              black: 24,
              draws: 38,
              total: 90 + i,
              lastPlayed: DateTime(2025, 1, 1 + (i % 20)),
            ),
        ];
    return GamebaseResponse(
      status: 'success',
      data: GamebaseData(moves: moves),
    );
  }

  @override
  Future<GamebaseSearchQueryResponse> getPositionGames({
    required String fen,
    List<String> moves = const [],
    String? uci,
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 20,
    int notationPlies = 0,
  }) async {
    positionGameCalls.add(
      _CapturedPositionGamesQuery(
        timeControl: timeControl,
        minRating: minRating,
        maxRating: maxRating,
        yearFrom: yearFrom,
        yearTo: yearTo,
        isOnline: isOnline,
        sortBy: sortBy,
        sortDirection: sortDirection,
        notationPlies: notationPlies,
      ),
    );
    final continuation =
        fen.contains('/4P3/')
            ? _spanishContinuation.sublist(1)
            : _spanishContinuation;
    return GamebaseSearchQueryResponse(
      status: 'success',
      data: [
        for (var i = 0; i < (playerRows?.length ?? rowCount); i++)
          {
            'id':
                rowCount == 1 && playerRows == null
                    ? 'gamebase-1'
                    : 'gamebase-$i',
            'white': rowCount == 1 ? 'Carlsen' : 'White$i',
            'black': rowCount == 1 ? 'Nakamura' : 'Black$i',
            'whiteFed': 'NOR',
            'blackFed': 'USA',
            'whiteTitle': 'GM',
            'blackTitle': 'GM',
            'whiteElo': 2830 - i,
            'blackElo': 2780 + i,
            'result': i.isEven ? '1-0' : '0-1',
            'date': '2025-02-${(14 + i % 10).toString().padLeft(2, '0')}',
            if (broadcastName != null) 'broadcast_name': broadcastName,
            if (rowPgn != null) 'pgn': rowPgn,
            if (rowData != null) 'data': rowData,
            if (rowDataJson != null) 'data': rowDataJson,
            'event': eventName,
            'site': site,
            'timeControl': 'RAPID',
            'isOnline': true,
            'opening': 'English Opening',
            'variation': 'Four Knights',
            'eco': 'A29',
            'continuation': continuation,
            ...?playerRows?[i],
          },
      ],
      metadata: GamebasePaginationMetadata(
        pageNumber: pageNumber,
        pageSize: pageSize,
        hasMoreValue: false,
      ),
    );
  }
}

class _DeferredGamebaseRepository extends GamebaseRepository {
  _DeferredGamebaseRepository() : super(Dio(), baseUrl: 'http://localhost');

  final List<_DeferredPositionGamesRequest> requests =
      <_DeferredPositionGamesRequest>[];
  final List<String> requestFens = <String>[];

  @override
  Future<GamebaseSearchQueryResponse> getPositionGames({
    required String fen,
    List<String> moves = const [],
    String? uci,
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 20,
    int notationPlies = 0,
  }) {
    requestFens.add(fen);
    final request = _DeferredPositionGamesRequest();
    requests.add(request);
    return request.future;
  }
}

class _DeferredPositionGamesRequest {
  final Completer<GamebaseSearchQueryResponse> _completer =
      Completer<GamebaseSearchQueryResponse>();

  Future<GamebaseSearchQueryResponse> get future => _completer.future;

  void complete(GamebaseSearchQueryResponse response) {
    _completer.complete(response);
  }
}

Widget _positionGamesTableApp(GamebaseRepository repository) {
  return ProviderScope(
    overrides: [
      ...desktopPremiumTestOverrides,
      gamebaseRepositoryProvider.overrideWithValue(repository),
      boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
    ],
    child: const MaterialApp(
      home: Scaffold(
        backgroundColor: kBackgroundColor,
        body: SizedBox(
          width: 900,
          height: 520,
          child: DesktopPositionGamesTable(fen: _initialFen),
        ),
      ),
    ),
  );
}

GamebaseSearchQueryResponse _singlePositionGamesResponse({
  required String id,
  required String white,
  required String black,
}) {
  return GamebaseSearchQueryResponse(
    status: 'success',
    data: [
      {
        'id': id,
        'white': white,
        'black': black,
        'whiteFed': 'NOR',
        'blackFed': 'USA',
        'whiteTitle': 'GM',
        'blackTitle': 'GM',
        'whiteElo': 2830,
        'blackElo': 2780,
        'result': '1-0',
        'date': '2025-02-14',
        'event': 'Freestyle Chess',
        'site': 'Reykjavik',
        'timeControl': 'RAPID',
        'isOnline': true,
        'opening': 'English Opening',
        'variation': 'Four Knights',
        'eco': 'A29',
        'continuation': _spanishContinuation,
      },
    ],
    metadata: const GamebasePaginationMetadata(
      pageNumber: 0,
      pageSize: 25,
      hasMoreValue: false,
    ),
  );
}

class _CapturedPositionGamesQuery {
  const _CapturedPositionGamesQuery({
    this.timeControl,
    this.minRating,
    this.maxRating,
    this.yearFrom,
    this.yearTo,
    this.isOnline,
    this.sortBy,
    this.sortDirection,
    this.notationPlies,
  });

  final TimeControl? timeControl;
  final int? minRating;
  final int? maxRating;
  final int? yearFrom;
  final int? yearTo;
  final bool? isOnline;
  final GamebaseSortField? sortBy;
  final GamebaseSortDirection? sortDirection;
  final int? notationPlies;
}

class _TestBoardSettingsNotifier extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async {
    const settings = BoardSettingsNew(useFigurine: false);
    state = const AsyncValue.data(settings);
    return settings;
  }
}
