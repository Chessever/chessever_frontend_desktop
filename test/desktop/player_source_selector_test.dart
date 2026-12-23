import 'package:chessever/desktop/models/player_source_label.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/panes/player_workspace_pane.dart'
    show playerWorkspaceListAccounts, playerWorkspaceStatsSources;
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
  });
}
