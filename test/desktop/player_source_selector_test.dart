import 'package:chessever/desktop/models/player_source_label.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/panes/player_workspace_pane.dart'
    show
        PlayerWorkspaceSourcesCell,
        playerWorkspaceListAccounts,
        playerWorkspaceStatsSources;
import 'package:chessever/desktop/widgets/player_source_selector.dart';
import 'package:chessever/desktop/widgets/player_stats_dashboard.dart'
    show PlayerStatsSource;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

PlayerWorkspaceAccount _account(
  PlayerWorkspaceSource source,
  String username, {
  String? displayName,
  int games = 10,
}) => PlayerWorkspaceAccount(
  source: source,
  username: username,
  displayName: displayName,
  pgnPath: '/tmp/${source.storageKey}-$username.pgn',
  gameCount: games,
);

void main() {
  group('source names', () {
    test('online accounts read as their handle, never the profile name', () {
      expect(
        _account(
          PlayerWorkspaceSource.chesscom,
          'hikaru',
          displayName: 'Hikaru Nakamura',
        ).sourceName,
        '@hikaru',
      );
      expect(
        _account(PlayerWorkspaceSource.lichess, 'DrNykterstein').sourceName,
        '@DrNykterstein',
      );
      expect(
        _account(PlayerWorkspaceSource.lichess, '@typed_with_at').sourceName,
        '@typed_with_at',
      );
      expect(
        _account(PlayerWorkspaceSource.chesscom, 'hikaru').sourceDescription,
        '@hikaru on Chess.com',
      );
    });

    test('the ChessEver database reads as ChessEver', () {
      final account = _account(
        PlayerWorkspaceSource.chessever,
        'Magnus Carlsen',
        displayName: 'GM Magnus Carlsen',
      );
      expect(account.sourceName, 'ChessEver');
      expect(account.sourceDescription, 'ChessEver database');
      // The rail still says which player the database is linked to.
      expect(account.sourceIdentityLine, 'GM Magnus Carlsen');
    });

    test('a PGN reads as its clean file or collection name', () {
      expect(playerSourcePgnName('sadler1.pgn'), 'sadler1');
      expect(
        playerSourcePgnName('/Users/me/Downloads/sadler_games.pgn'),
        'sadler games',
      );
      expect(playerSourcePgnName(r'C:\Chess\Twic 1500.PGN'), 'Twic 1500');
      expect(playerSourcePgnName('archive.pgn.zst'), 'archive');
      expect(playerSourcePgnName('Carlsen-1712345678901234.pgn'), 'Carlsen');
      expect(playerSourcePgnName('3 PGN files'), '3 PGN files');
      expect(playerSourcePgnName('Candidates 2024'), 'Candidates 2024');
      expect(
        _account(
          PlayerWorkspaceSource.manual,
          'Najdorf files.pgn',
          displayName: 'Najdorf files.pgn',
        ).sourceDescription,
        'Najdorf files, PGN file',
      );
    });

    test('a PGN named by an id or nothing reads as a generic name', () {
      for (final raw in <String>[
        '',
        '   ',
        '.pgn',
        'Manual PGN',
        '9f86d081884c7d659a2feaa0',
        '3f2504e0-4f89-11d3-9a0c-0305e82c3301.pgn',
        '17123456789',
      ]) {
        expect(
          playerSourcePgnName(raw),
          kPlayerSourceUnnamedPgnLabel,
          reason: raw,
        );
      }
    });

    test('the selector names every database by that rule', () {
      const player = PlayerWorkspacePlayer(
        id: 'p',
        displayName: 'Prep Target',
        createdAtMs: 1,
        accounts: {
          PlayerWorkspaceSource.chessever: PlayerWorkspaceAccount(
            source: PlayerWorkspaceSource.chessever,
            username: 'Prep Target',
            pgnPath: 'chessever.pgn',
            gameCount: 12,
          ),
        },
        additionalAccounts: [
          PlayerWorkspaceAccount(
            source: PlayerWorkspaceSource.lichess,
            username: 'prep_target',
            pgnPath: 'lichess-a.pgn',
            gameCount: 8,
          ),
          PlayerWorkspaceAccount(
            source: PlayerWorkspaceSource.lichess,
            username: 'prep_alt',
            pgnPath: 'lichess-b.pgn',
            gameCount: 3,
          ),
          PlayerWorkspaceAccount(
            source: PlayerWorkspaceSource.manual,
            username: 'Najdorf_prep.pgn',
            displayName: 'Najdorf_prep.pgn',
            pgnPath: 'manual.pgn',
            gameCount: 40,
          ),
        ],
        combinedPgnPath: 'combined.pgn',
        combinedGameCount: 63,
      );
      final sources = playerWorkspaceStatsSources(player);
      expect(sources.map((source) => source.label), <String>[
        'All',
        'ChessEver',
        '@prep_target',
        '@prep_alt',
        'Najdorf prep',
      ]);
      expect(sources.first.description, 'All sources combined');
      expect(sources[2].description, '@prep_target on Lichess');
    });

    test('game counts are grouped and pluralised', () {
      expect(playerSourceGameCountLabel(1), '1 game');
      expect(playerSourceGameCountLabel(0), '0 games');
      expect(playerSourceGameCountLabel(1204), '1,204 games');
      expect(playerSourceGameCountLabel(1234567), '1,234,567 games');
    });
  });

  group('PlayerSourceSelector', () {
    const sources = <PlayerStatsSource>[
      PlayerStatsSource(
        label: 'All',
        description: 'All sources combined',
        accent: Colors.cyan,
        path: '/combined.pgn',
        gameCount: 1240,
        kind: PlayerWorkspaceSource.combined,
      ),
      PlayerStatsSource(
        label: '@hikaru_prep',
        description: '@hikaru_prep on Lichess',
        accent: Colors.white,
        path: '/lichess.pgn',
        gameCount: 1204,
        kind: PlayerWorkspaceSource.lichess,
      ),
      PlayerStatsSource(
        label: 'ChessEver',
        description: 'ChessEver database',
        accent: Colors.cyan,
        path: '/chessever.pgn',
        gameCount: 40,
        kind: PlayerWorkspaceSource.chessever,
      ),
      PlayerStatsSource(
        label: '@hikaru',
        description: '@hikaru on Chess.com',
        accent: Colors.green,
        path: '/chesscom.pgn',
        gameCount: 7,
        kind: PlayerWorkspaceSource.chesscom,
      ),
      PlayerStatsSource(
        label:
            'A collection name far too long to fit beside its mark in one line',
        description: 'A collection name, PGN file',
        accent: Colors.cyan,
        path: '/manual.pgn',
        gameCount: 1,
        kind: PlayerWorkspaceSource.manual,
      ),
    ];

    Future<List<int>> pump(WidgetTester tester, {double width = 900}) async {
      final picks = <int>[];
      var selected = 1;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                child: StatefulBuilder(
                  builder:
                      (context, setState) => PlayerSourceSelector(
                        sources: sources,
                        selectedIndex: selected,
                        onSelected: (i) {
                          picks.add(i);
                          setState(() => selected = i);
                        },
                      ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return picks;
    }

    testWidgets('shows every source as its mark and name, handles in full', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('@hikaru_prep'), findsOneWidget);
      final handle = tester.renderObject<RenderParagraph>(
        find.text('@hikaru_prep'),
      );
      expect(handle.didExceedMaxLines, isFalse);
      expect(find.byType(PlayerSourceBrandMark), findsNWidgets(5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('cuts only a name wider than the cap, at its end', (
      tester,
    ) async {
      await pump(tester);
      final long = tester.renderObject<RenderParagraph>(
        find.textContaining('A collection name far too long'),
      );
      expect(long.didExceedMaxLines, isTrue);
      expect(long.size.width, lessThanOrEqualTo(kPlayerSourceLabelMaxWidth));
    });

    testWidgets('the caption names the selected source in full', (
      tester,
    ) async {
      final picks = await pump(tester);
      expect(
        find.text('@hikaru_prep on Lichess · 1,204 games'),
        findsOneWidget,
      );
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(picks, <int>[0]);
      expect(find.text('All sources combined · 1,240 games'), findsOneWidget);
    });

    testWidgets('screen readers hear the platform, the handle and the count', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester);
      final node = tester.getSemantics(
        find.byKey(const ValueKey<String>('player-source-/lichess.pgn')),
      );
      expect(
        node,
        matchesSemantics(
          label: '@hikaru_prep on Lichess · 1,204 games',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          isInMutuallyExclusiveGroup: true,
          isFocusable: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      semantics.dispose();
    });

    testWidgets('the keyboard reaches and picks a source', (tester) async {
      final picks = await pump(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(picks, <int>[0]);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(picks, <int>[0, 1]);
    });

    testWidgets('wraps without overflow in a narrow pane', (tester) async {
      await pump(tester, width: 150);
      expect(tester.takeException(), isNull);
      expect(find.text('All'), findsOneWidget);
    });

    testWidgets('every mark sits in the same box, centred', (tester) async {
      await pump(tester);
      final boxes =
          tester
              .widgetList<PlayerSourceBrandMark>(
                find.byType(PlayerSourceBrandMark),
              )
              .map((mark) => mark.box)
              .toSet();
      expect(boxes, <double>{16});
      for (final element in find.byType(PlayerSourceBrandMark).evaluate()) {
        final mark = tester.getRect(find.byWidget(element.widget));
        final label = tester.getRect(
          find
              .descendant(
                of: find.ancestor(
                  of: find.byWidget(element.widget),
                  matching: find.byType(Row),
                ),
                matching: find.byType(Text),
              )
              .first,
        );
        expect(mark.size, const Size.square(16));
        // Mark and name share one centre line.
        expect((mark.center.dy - label.center.dy).abs(), lessThan(1));
      }
    });
  });

  group('Players list Sources cell', () {
    const lichess = PlayerWorkspaceAccount(
      source: PlayerWorkspaceSource.lichess,
      username: 'DrNykterstein',
    );
    const chesscom = PlayerWorkspaceAccount(
      source: PlayerWorkspaceSource.chesscom,
      username: 'MagnusCarlsen',
      displayName: 'Magnus Carlsen',
    );
    const chessever = PlayerWorkspaceAccount(
      source: PlayerWorkspaceSource.chessever,
      username: 'Magnus Carlsen',
      displayName: 'GM Magnus Carlsen',
    );
    const pgn = PlayerWorkspaceAccount(
      source: PlayerWorkspaceSource.manual,
      username: 'world_cup_2023.pgn',
      displayName: 'world_cup_2023.pgn',
    );

    PlayerWorkspacePlayer player(List<PlayerWorkspaceAccount> extra) =>
        PlayerWorkspacePlayer(
          id: 'magnus',
          displayName: 'Magnus Carlsen',
          createdAtMs: 1,
          additionalAccounts: extra,
        );

    Future<void> pumpCell(WidgetTester tester, PlayerWorkspacePlayer p) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 176,
                child: PlayerWorkspaceSourcesCell(player: p),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    test('accounts follow the source rail order', () {
      expect(
        playerWorkspaceListAccounts(
          player(const [pgn, chesscom, lichess, chessever]),
        ).map((account) => account.source),
        <PlayerWorkspaceSource>[
          PlayerWorkspaceSource.chessever,
          PlayerWorkspaceSource.lichess,
          PlayerWorkspaceSource.chesscom,
          PlayerWorkspaceSource.manual,
        ],
      );
    });

    testWidgets('two accounts read as bare marks and their names', (
      tester,
    ) async {
      await pumpCell(tester, player(const [chesscom, lichess]));
      expect(find.text('@DrNykterstein'), findsOneWidget);
      expect(find.text('@MagnusCarlsen'), findsOneWidget);
      // Never Chess.com's profile name, never a tinted pill.
      expect(find.text('Magnus Carlsen'), findsNothing);
      expect(find.text('Chess.com'), findsNothing);
      expect(find.byType(PlayerSourceBrandMark), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a PGN reads as its clean name', (tester) async {
      await pumpCell(tester, player(const [pgn]));
      expect(find.text('world cup 2023'), findsOneWidget);
      expect(find.textContaining('.pgn'), findsNothing);
    });

    testWidgets('three or more: the first named, the rest as marks', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpCell(tester, player(const [pgn, chesscom, lichess, chessever]));
      expect(find.text('ChessEver'), findsOneWidget);
      expect(find.text('@DrNykterstein'), findsNothing);
      expect(find.byType(PlayerSourceBrandMark), findsNWidgets(4));
      expect(
        find.bySemanticsLabel(
          'Sources: ChessEver database, @DrNykterstein on Lichess, '
          '@MagnusCarlsen on Chess.com, world cup 2023, PGN file',
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('no accounts says so', (tester) async {
      await pumpCell(tester, player(const []));
      expect(find.text('No accounts'), findsOneWidget);
    });
  });
}
