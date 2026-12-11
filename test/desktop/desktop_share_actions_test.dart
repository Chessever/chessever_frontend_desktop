import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/desktop/services/desktop_deep_link_router.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/screens/gamebase/models/models.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

const _canonicalGameId = 'fe6351a5-6354-4c16-b7f6-9124e5d9a9ef';
const _fullPgn = '''
[Event "Smart Event"]
[Site "ChessEver"]
[Date "2026.07.13"]
[White "White"]
[Black "Black"]
[Result "*"]

1. e4 e5 2. Nf3 Nc6 *
''';
const _shortPgn = '''
[Event "Smart Event"]
[Site "ChessEver"]
[Date "2026.07.13"]
[White "White"]
[Black "Black"]
[Result "*"]

1. e4 *
''';
const _headerOnlyPgn = '''
[Event "Smart Event"]
[Site "ChessEver"]
[Date "2026.07.13"]
[White "White"]
[Black "Black"]
[Result "*"]

*
''';

GamesTourModel _game({
  String gameId = _canonicalGameId,
  GameSource source = GameSource.supabase,
  String? pgn,
}) {
  return GamesTourModel(
    gameId: gameId,
    source: source,
    whitePlayer: PlayerCard(
      name: 'White',
      federation: '',
      title: '',
      rating: 0,
      countryCode: '',
      team: null,
    ),
    blackPlayer: PlayerCard(
      name: 'Black',
      federation: '',
      title: '',
      rating: 0,
      countryCode: '',
      team: null,
    ),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.ongoing,
    roundId: 'round',
    roundSlug: 'A00',
    tourId: 'tour',
    tourSlug: 'smart-event',
    pgn: pgn,
  );
}

class _FakeGamebaseRepository extends GamebaseRepository {
  _FakeGamebaseRepository(this._pgn)
    : super(Dio(), baseUrl: 'http://localhost');

  final String _pgn;

  @override
  Future<GamebaseGameWithPgn?> getGameWithPgn(String id) async {
    return GamebaseGameWithPgn(
      id: id,
      date: DateTime(2026),
      result: GameResult.whiteWins,
      timeControl: TimeControl.classical,
      pgn: _pgn,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  group('desktop Gamebase Smart Event sharing', () {
    test('uses the Supabase deep link for a canonical Gamebase UUID', () {
      final supabaseUrl = buildDesktopGameShareUrl(game: _game());
      final gamebaseUrl = buildDesktopGameShareUrl(
        game: _game(source: GameSource.gamebase),
      );

      expect(gamebaseUrl, supabaseUrl);
      expect(
        gamebaseUrl,
        'https://chessever.com/games/$_canonicalGameId?tour=smart-event&round=A00',
      );
    });

    test('keeps local and short-ID Gamebase rows unshareable', () {
      expect(
        buildDesktopGameShareUrl(
          game: _game(gameId: 'gamebase-local-1', source: GameSource.gamebase),
        ),
        isNull,
      );
      expect(
        buildDesktopGameShareUrl(
          game: _game(gameId: 'abcdefgh', source: GameSource.gamebase),
        ),
        isNull,
      );
    });

    test('gives a TWIC archive game (the player-profile Games tab) a link', () {
      // Player-profile rows are GameSource.twic with a gamebase UUID and
      // display-label tour/round, so the link is the gamebase deep link:
      // https://chessever.com/games/<uuid>?src=gamebase (mobile parity).
      final url = buildDesktopGameShareUrl(
        game: _game(source: GameSource.twic),
      );

      expect(url, 'https://chessever.com/games/$_canonicalGameId?src=gamebase');
      final link = parseDesktopGameDeepLink(Uri.parse(url!));
      expect(link?.id, _canonicalGameId);
      expect(link?.fromGamebase, isTrue);
    });

    test('derives a TWIC share link from the Lichess Site header', () {
      const broadcastPgn = '''
[Event "Norway Chess 2026"]
[Site "https://lichess.org/broadcast/norway-chess-2026/round-6/AbCd1234/xYz45678"]
[White "White"]
[Black "Black"]
[Result "1-0"]

*
''';
      expect(
        buildDesktopGameShareUrl(
          game: _game(source: GameSource.twic, pgn: broadcastPgn),
        ),
        'https://chessever.com/games/xYz45678',
      );
    });

    testWidgets('resolves a TWIC share link from the fetched PGN when the '
        'list row cannot produce one', (tester) async {
      // A player-profile/TWIC list row carries only a header PGN and may
      // hold a non-UUID id, so no link can be built from it alone; the
      // share dialog resolves the link from the fetched full PGN, whose
      // Site header names the Lichess game.
      final game = _game(
        gameId: 'twic-1',
        source: GameSource.twic,
        pgn: _headerOnlyPgn,
      );
      expect(buildDesktopGameShareUrl(game: game), isNull);

      const broadcastPgn = '''
[Event "Norway Chess 2026"]
[Site "https://lichess.org/broadcast/norway-chess-2026/round-6/AbCd1234/xYz45678"]
[White "White"]
[Black "Black"]
[Result "1-0"]

1. e4 e5 *
''';
      WidgetRef? capturedRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            gamebaseRepositoryProvider.overrideWithValue(
              _FakeGamebaseRepository(broadcastPgn),
            ),
          ],
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pump();

      final url = await resolveDesktopGameShareUrl(
        ref: capturedRef!,
        game: game,
      );

      expect(url, 'https://chessever.com/games/xYz45678');
    });

    test('archive PGN headers carry the game link but no event link', () {
      final headers = <String, dynamic>{'Site': 'chess.com INT'};

      applyDesktopChessEverPgnLinks(
        headers,
        game: _game(source: GameSource.twic),
      );

      expect(
        headers['ChessEverGameUrl'],
        'https://chessever.com/games/$_canonicalGameId?src=gamebase',
      );
      expect(headers.containsKey('ChessEverEventUrl'), isFalse);
      expect(headers['Site'], 'chess.com INT');
    });

    test('writes only canonical ChessEver links into broadcast PGN headers', () {
      final headers = <String, dynamic>{
        'Site': 'https://lichess.org/broadcast/smart-event/round-1',
        'Source': 'https://lichess.org/abcdefgh',
        'BroadcastURL': 'https://lichess.org/broadcast/smart-event/round-1',
        'GameURL': 'https://lichess.org/abcdefgh',
      };

      applyDesktopChessEverPgnLinks(headers, game: _game());

      expect(
        headers['ChessEverGameUrl'],
        'https://chessever.com/games/$_canonicalGameId?tour=smart-event&round=A00',
      );
      expect(
        headers['ChessEverEventUrl'],
        'https://chessever.com/broadcast/smart-event/tour',
      );
      expect(headers['Site'], headers['ChessEverGameUrl']);
      expect(headers['Source'], headers['ChessEverGameUrl']);
      expect(headers.containsKey('BroadcastURL'), isFalse);
      expect(headers.containsKey('GameURL'), isFalse);
    });

    test(
      'hydrates a canonical Gamebase row from Supabase before export',
      () async {
        var supabaseCalls = 0;
        var gamebaseCalls = 0;

        final resolved = await resolveDesktopGameSharePgn(
          game: _game(source: GameSource.gamebase, pgn: _shortPgn),
          fetchSupabasePgn: (gameId) async {
            supabaseCalls++;
            expect(gameId, _canonicalGameId);
            return _fullPgn;
          },
          fetchGamebasePgn: (_) async {
            gamebaseCalls++;
            return _shortPgn;
          },
        );

        expect(resolved, contains('2. Nf3 Nc6'));
        expect(supabaseCalls, 1);
        expect(gamebaseCalls, 0);
      },
    );

    test('shares a ChessEver Direct game id passed without a model', () {
      // `<8-char round id>-<base36 hash>` minted by the broadcasting backend
      // for self-streamed boards without a stable external id.
      final url = buildDesktopGameShareUrl(
        gameId: 'AbCd1234-1x2y3z',
        tourSlug: 'smart-event',
        roundSlug: 'A00',
      );

      expect(
        url,
        'https://chessever.com/games/AbCd1234-1x2y3z?tour=smart-event&round=A00',
      );
    });

    test('keeps a local Gamebase PGN on the Gamebase fallback path', () async {
      var supabaseCalls = 0;
      var gamebaseCalls = 0;

      final resolved = await resolveDesktopGameSharePgn(
        game: _game(
          gameId: 'gamebase-local-1',
          source: GameSource.gamebase,
          pgn: _headerOnlyPgn,
        ),
        fetchSupabasePgn: (_) async {
          supabaseCalls++;
          return _fullPgn;
        },
        fetchGamebasePgn: (gameId) async {
          gamebaseCalls++;
          expect(gameId, 'gamebase-local-1');
          return _fullPgn;
        },
      );

      expect(resolved, contains('2. Nf3 Nc6'));
      expect(supabaseCalls, 0);
      expect(gamebaseCalls, 1);
    });
  });

  group('a game read from a published collection', () {
    test('has no public game address', () {
      expect(buildDesktopGameShareUrl(game: _game()), isNotNull);
      expect(
        buildDesktopGameShareUrl(game: _game(), collectionContent: true),
        isNull,
      );
      expect(
        buildDesktopGameShareUrl(
          gameId: _canonicalGameId,
          collectionContent: true,
        ),
        isNull,
      );
    });

    test('gains no ChessEver link in its PGN headers', () {
      final headers = <String, dynamic>{
        'Site': 'https://lichess.org/broadcast/smart-event/round-1',
      };
      applyDesktopChessEverPgnLinks(
        headers,
        game: _game(),
        collectionContent: true,
      );
      expect(headers, {
        'Site': 'https://lichess.org/broadcast/smart-event/round-1',
      });
    });
  });
}
