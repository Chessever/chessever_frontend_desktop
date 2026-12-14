import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/models/player_source_preview.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';

void main() {
  test('Lichess: total, time controls and the account start', () {
    final account = PlayerWorkspaceAccount(
      source: PlayerWorkspaceSource.lichess,
      username: 'drnykterstein',
      availableGameCount: 1842,
      rawStats: {
        'count': {'all': 1842},
        'perfs': {
          'blitz': {'games': 1041, 'rating': 3100},
          'rapid': {'games': 389},
          'classical': {'games': 412},
          'bullet': {'games': 0},
        },
        'createdAt': DateTime.utc(2009, 5, 3).millisecondsSinceEpoch,
      },
    );
    final preview = playerSourcePreviewFor(account)!;
    expect(
      playerSourcePreviewHeadline(preview),
      'About 1,842 games available · since 2009',
    );
    expect(
      playerSourcePreviewBreakdown(preview),
      'Blitz 1,041 · Classical 412 · Rapid 389',
    );
    expect(playerSourcePreviewPeak(preview), isNull);
  });

  test('Chess.com: W/D/L per class, peak and joined', () {
    final account = PlayerWorkspaceAccount(
      source: PlayerWorkspaceSource.chesscom,
      username: 'hikaru',
      rawStats: {
        'chess_blitz': {
          'record': {'win': 100, 'draw': 20, 'loss': 30},
          'best': {'rating': 3300},
        },
        'chess_bullet': {
          'record': {'win': 50, 'draw': 5, 'loss': 10},
          'best': {'rating': 3400},
        },
        'joined': DateTime.utc(2014, 1, 1).millisecondsSinceEpoch ~/ 1000,
      },
    );
    final preview = playerSourcePreviewFor(account)!;
    expect(preview.games, 215);
    expect(
      playerSourcePreviewHeadline(preview),
      'About 215 games available · since 2014',
    );
    expect(playerSourcePreviewPeak(preview), 'Peak 3400 in bullet');
  });

  test('ChessEver stats: an exact total and the most played openings', () {
    final preview =
        playerSourcePreviewFromGamebaseStats({
          'status': 'success',
          'data': {
            'totals': {'games': 912, 'wins': 400, 'draws': 300, 'losses': 212},
            'openings': {
              'all': [
                {'eco': 'B90', 'openingName': 'Sicilian Defense', 'games': 120},
                {'eco': 'C65', 'openingName': 'Ruy Lopez', 'games': 180},
                {'eco': 'A00', 'openingName': null, 'games': 3},
              ],
            },
          },
        })!;
    expect(playerSourcePreviewHeadline(preview), '912 games available');
    expect(
      playerSourcePreviewOpenings(preview),
      'Most played: Ruy Lopez 180 · Sicilian Defense 120',
    );
    expect(playerSourcePreviewFromGamebaseStats({'data': {}}), isNull);
  });

  test('a profile with nothing says nothing, never 0', () {
    const empty = PlayerWorkspaceAccount(
      source: PlayerWorkspaceSource.lichess,
      username: 'new',
    );
    expect(playerSourcePreviewFor(empty), isNull);
    const pgn = PlayerWorkspaceAccount(
      source: PlayerWorkspaceSource.manual,
      username: 'games.pgn',
    );
    expect(playerSourcePreviewFor(pgn), isNull);
  });

  test('ChessEver download preview: years, time controls and peak', () {
    final preview =
        playerSourcePreviewFromGamebaseDownloadPreview({
          'status': 'success',
          'data': {
            'totalGames': 1842,
            'firstYear': 2009,
            'lastYear': 2026,
            'timeControls': {'classical': 412, 'rapid': 389, 'blitz': 1041},
            'peakGameRating': 2851,
            'topOpenings': [
              {'eco': 'B90', 'name': 'Sicilian Defense', 'games': 120},
              {'eco': 'C65', 'name': null, 'games': 80},
            ],
          },
        })!;
    expect(
      playerSourcePreviewHeadline(preview),
      '1,842 games available · since 2009',
    );
    expect(
      playerSourcePreviewBreakdown(preview),
      'Blitz 1,041 · Classical 412 · Rapid 389',
    );
    expect(playerSourcePreviewPeak(preview), 'Peak rating 2851');
    expect(
      playerSourcePreviewOpenings(preview),
      'Most played: Sicilian Defense 120 · C65 80',
    );
  });
}
