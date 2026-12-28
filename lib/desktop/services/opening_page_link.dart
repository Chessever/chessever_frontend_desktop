import 'package:dartchess/dartchess.dart' show Chess;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:url_launcher/url_launcher.dart';

import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';

final _eco = RegExp(r'^[A-E][0-9]{2}');

/// Moves of a game its opening link carries. No named line is longer; the
/// website reads as many (`openings/server/reached.mjs`).
const _openingMoves = 44;

/// The website's page about the opening [game] reached. The website finds it
/// by the game's positions; the ECO code is what it falls back to. Null for a
/// game with neither, and in the store edition, which has no website.
Uri? openingPageUri(ChessGame game) {
  if (!kIsWeb && isMacAppStore) return null;
  final eco = _eco.stringMatch(
    game.metadata['ECO']?.toString().trim().toUpperCase() ?? '',
  );
  String position(String fen) => fen.trim().split(' ').take(3).join(' ');
  final moves =
      position(game.startingFen) == position(Chess.initial.fen)
          ? game.mainline.take(_openingMoves).map((move) => move.uci).join('.')
          : '';
  if (eco == null && moves.isEmpty) return null;
  return Uri.https(
    'chessever.com',
    eco == null ? '/openings' : '/openings/$eco',
    moves.isEmpty ? null : {'moves': moves},
  );
}

/// Opens [page] beside the game: in a new browser tab, or in the browser from
/// the desktop app.
Future<bool> openOpeningPage(Uri page) =>
    kIsWeb
        ? launchUrl(page, webOnlyWindowName: '_blank')
        : launchDesktopWebUrl(page);
