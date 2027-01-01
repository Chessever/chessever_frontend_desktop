import 'package:dartchess/dartchess.dart';

const _searchPath = '/games/search';

/// The bare path and collection links still belong to Smart Games. An
/// explicit empty FEN opens the search form, including on browser refresh.
bool isPositionSearchLocation(Uri? location) =>
    location != null &&
    location.path == _searchPath &&
    location.queryParameters.containsKey('fen') &&
    !location.queryParameters.containsKey('collection');

final _placement = RegExp(r'^(?:[prnbqkPRNBQK1-8]+/){7}[prnbqkPRNBQK1-8]+$');
final _castling = RegExp(r'^(?:-|[KQkq]{1,4})$');
final _ep = RegExp(r'^[a-h][36]$');
final _counter = RegExp(r'^\d{1,4}$');

/// Accept the website's four-field position key or a complete standard FEN.
/// Keep the input's en passant square even when no pawn can capture there.
/// Serializing the parsed chess position would silently remove that field.
String? normalizeSearchFen(String raw) {
  if (raw.length > 256) return null;
  final fields = raw.trim().split(RegExp(r'\s+'));
  if (fields.length == 4) fields.addAll(const ['0', '1']);
  if (fields.length != 6) return null;
  final board = fields[0];
  final turn = fields[1];
  final ep = fields[3];
  if (!_placement.hasMatch(board) ||
      (turn != 'w' && turn != 'b') ||
      !_castling.hasMatch(fields[2]) ||
      !_counter.hasMatch(fields[4]) ||
      !_counter.hasMatch(fields[5]) ||
      int.parse(fields[5]) < 1 ||
      ep != '-' && (!_ep.hasMatch(ep) || ep[1] != (turn == 'w' ? '6' : '3'))) {
    return null;
  }
  final fen = fields.join(' ');
  try {
    final setup = Setup.parseFen(fen);
    // The general analysis parser is intentionally lenient about missing
    // fields, Chess960 and variant pieces. Search is standard chess only.
    if (setup.board.fen != board) return null;
    Chess.fromSetup(setup, ignoreImpossibleCheck: true);
    return fen;
  } on Exception {
    return null;
  }
}

/// Replay and shared links may use different move counters or retain an
/// uncapturable en passant square. Legal captures still distinguish positions.
bool matchesSearchPosition(String requested, String actual) {
  String key(String fen) => Chess.fromSetup(
    Setup.parseFen(fen),
    ignoreImpossibleCheck: true,
  ).fen.split(' ').take(4).join(' ');
  try {
    return key(requested) == key(actual);
  } on Exception {
    return false;
  }
}

// Match normalizeAffiliateCode on chessever.com.
String? _referral(String? value) {
  final code = value?.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '');
  return code == null || code.isEmpty || code.length > 48 ? null : code;
}

/// Keep an invalid entry editable. Retain one extra character on overflow
/// so a long input cannot be truncated to a valid position on reload.
Uri positionSearchUri(String raw, {String? referral}) => Uri(
  path: _searchPath,
  queryParameters: {
    'fen':
        normalizeSearchFen(raw) ??
        (raw.length > 257 ? raw.substring(0, 257) : raw),
    if (_referral(referral) case final code?) 'referral': code,
  },
);

final _gameId = RegExp(r'^[A-Za-z0-9:._-]{1,128}$');

bool isPositionSearchGameId(String id) =>
    id != 'search' && _gameId.hasMatch(id);

/// Game links use the shared position seek. A partner's code in the search
/// address (`af_sub1` here) opens the game like a direct link to it; without
/// one the usual game access rules apply.
Uri positionSearchDestination(String path, String fen, {String? referral}) {
  const prefix = '/games/';
  if (path != '/analysis' &&
      (!path.startsWith(prefix) ||
          !isPositionSearchGameId(path.substring(prefix.length)))) {
    throw ArgumentError.value(path, 'path');
  }
  final position = normalizeSearchFen(fen);
  if (position == null) throw ArgumentError.value(fen, 'fen');
  return Uri.https('chessever.com', path, {
    'fen': position,
    if (_referral(referral) case final code?) 'af_sub1': code,
  });
}
