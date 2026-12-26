import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';

import 'package:chessever/desktop/news/news_models.dart';

/// A story told over a board: what the reader shows when an article links its
/// moves, instead of the plain article page.
///
/// The format is ordinary Markdown, so the phone app, the crawler page and
/// older builds still read it as links and lists:
///
/// * a move: `[31.Qd3](/games/<id>?ply=61)`, where `ply` counts half-moves
///   from the start (1 is White's first). `&line=g5e4,b6e3` plays that line
///   on top, for a move that was only possible;
/// * a table: a list whose every item is `- <score>: [Player](/player/...)`,
///   several players separated by commas. One player per item also shows the
///   favorite heart;
/// * the games of a day: a list whose every item is
///   `- R5: [Sarana beat Caruana](/games/<id>): Sarana leads alone`.
///
/// Only a link straight to `/player/<slug>/<id>` puts a story on that player's
/// profile. Standings link to `/player/<slug>/<id>/overview`, which opens the
/// same page without filing the story there.

/// One move named in a story.
@immutable
class NewsMoveLink {
  const NewsMoveLink(this.gameId, this.ply, [this.line = const []]);

  final String gameId;
  final int ply;

  /// UCI moves played after [ply]; empty for a move of the game.
  final List<String> line;

  static NewsMoveLink? parse(Uri uri) {
    final gameId = newsGameId(uri);
    final ply = int.tryParse(uri.queryParameters['ply'] ?? '');
    if (gameId == null || ply == null || ply < 0 || ply > 1000) return null;
    final line = [
      for (final move in (uri.queryParameters['line'] ?? '').split(','))
        if (RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$').hasMatch(move)) move,
    ];
    return NewsMoveLink(gameId, ply, line);
  }

  @override
  bool operator ==(Object other) =>
      other is NewsMoveLink &&
      other.gameId == gameId &&
      other.ply == ply &&
      listEquals(other.line, line);

  @override
  int get hashCode => Object.hash(gameId, ply, Object.hashAll(line));
}

/// The game a chessever.com link opens, or null.
String? newsGameId(Uri uri) {
  if (uri.hasAuthority &&
      uri.host != 'chessever.com' &&
      uri.host != 'www.chessever.com') {
    return null;
  }
  final parts = uri.pathSegments;
  if (parts.length != 2 || parts.first != 'games') return null;
  return RegExp(r'^[\w-]{4,40}$').hasMatch(parts.last) ? parts.last : null;
}

final _link = RegExp(r'\[([^\]\n]+)\]\(([^)\s]+)\)');

NewsMoveLink? _moveOf(String href) {
  final uri = Uri.tryParse(href.replaceAll('&amp;', '&'));
  return uri == null ? null : NewsMoveLink.parse(uri);
}

/// The first move [markdown] names, which says whose game it is about.
NewsMoveLink? firstNewsMove(String markdown) =>
    _link
        .allMatches(markdown)
        .map((match) => _moveOf(match[2]!))
        .nonNulls
        .firstOrNull;

/// [markdown] with its moves set apart from the player names around them, the
/// one on the board as a chip.
String newsMovesMarkdown(String markdown, NewsMoveLink? shown) =>
    markdown.replaceAllMapped(_link, (match) {
      final move = _moveOf(match[2]!);
      if (move == null) return match[0]!;
      final text = match[1]!.replaceAll('`', '').replaceAll('*', '');
      return move == shown
          ? '[`$text`](${match[2]})'
          : '[**$text**](${match[2]})';
    });

// -----------------------------------------------------------------------------
// Blocks
// -----------------------------------------------------------------------------

@immutable
class NewsPlayerRef {
  const NewsPlayerRef(this.name, this.fideId, this.href);

  final String name;
  final int fideId;
  final String href;
}

/// One score and who has it.
typedef NewsScoreRow =
    ({String score, List<NewsPlayerRef> players, String rest});

/// One game of the day.
typedef NewsGameRow = ({String label, String text, String gameId, String note});

sealed class NewsStoryPart {
  const NewsStoryPart();
}

final class NewsStoryText extends NewsStoryPart {
  const NewsStoryText(this.markdown);
  final String markdown;
}

final class NewsStoryTable extends NewsStoryPart {
  const NewsStoryTable(this.rows);
  final List<NewsScoreRow> rows;

  /// Each player on a row of their own: the players of the story.
  bool get isPlayers => rows.every((row) => row.players.length == 1);
}

final class NewsStoryGames extends NewsStoryPart {
  const NewsStoryGames(this.rows);
  final List<NewsGameRow> rows;
}

final _scoreItem = RegExp(r'^- ([0-9½/.]{1,7}): (.+)$');
final _gameItem = RegExp(
  r'^- ([^:\[\]]{1,12}): \[([^\]]+)\]\(([^)\s]+)\)(?:: (.+))?$',
);
final _playerPath = RegExp(r'/player/[^/)\s]+/([1-9]\d{0,14})(?:/overview)?$');

NewsPlayerRef? _playerOf(Match link) {
  final id = int.tryParse(_playerPath.firstMatch(link[2]!)?.group(1) ?? '');
  return id == null ? null : NewsPlayerRef(link[1]!, id, link[2]!);
}

NewsScoreRow? _scoreRow(String line) {
  final match = _scoreItem.firstMatch(line);
  if (match == null) return null;
  final players = _link.allMatches(match[2]!).map(_playerOf).nonNulls.toList();
  if (players.isEmpty) return null;
  // What is left once the names are gone: "and seven others".
  final rest =
      match[2]!
          .replaceAll(_link, '')
          .replaceAll(RegExp(r'^[,\s]+|[,\s]+$'), '')
          .replaceAll(RegExp(r'(?:,\s*)+'), ' ')
          .trim();
  return (score: match[1]!, players: players, rest: rest);
}

NewsGameRow? _gameRow(String line) {
  final match = _gameItem.firstMatch(line);
  final uri = match == null ? null : Uri.tryParse(match[3]!);
  final gameId = uri == null ? null : newsGameId(uri);
  if (gameId == null) return null;
  return (
    label: match![1]!.trim(),
    text: match[2]!,
    gameId: gameId,
    note: match[4]?.trim() ?? '',
  );
}

/// [markdown] in reading order: prose, tables and lists of games.
List<NewsStoryPart> newsStoryParts(String markdown) {
  final out = <NewsStoryPart>[];
  final prose = <String>[];
  void flush() {
    if (prose.isEmpty) return;
    out.add(NewsStoryText(prose.join('\n\n')));
    prose.clear();
  }

  for (final paragraph in markdown.split(RegExp(r'\n{2,}'))) {
    final lines = paragraph.trim().split('\n').map((l) => l.trim()).toList();
    final scores = lines.map(_scoreRow).nonNulls.toList();
    final games = lines.map(_gameRow).nonNulls.toList();
    if (scores.length == lines.length) {
      flush();
      out.add(NewsStoryTable(scores));
    } else if (games.length == lines.length) {
      flush();
      out.add(NewsStoryGames(games));
    } else if (paragraph.trim().isNotEmpty) {
      prose.add(paragraph);
    }
  }
  flush();
  return out;
}

/// Whether [blocks] name a move; an article that names none keeps the plain
/// page.
bool isNewsStory(List<NewsBlock> blocks) => blocks.any(
  (block) => switch (block) {
    NewsMarkdownBlock(:final markdown) => firstNewsMove(markdown) != null,
    _ => false,
  },
);

/// Every player linked in [blocks], for their flags.
Set<int> newsStoryPlayerIds(List<NewsBlock> blocks) => {
  for (final block in blocks)
    if (block is NewsMarkdownBlock)
      for (final match in _link.allMatches(block.markdown))
        if (_playerOf(match) case final player?) player.fideId,
};

/// How the article itself writes each player, for the board: its own spelling
/// (`Zhao Xue`, `Charvi A`) over the broadcast's reordered one.
Map<int, String> newsStoryNames(List<NewsBlock> blocks) {
  final names = <int, String>{};
  for (final block in blocks) {
    if (block is! NewsMarkdownBlock) continue;
    for (final match in _link.allMatches(block.markdown)) {
      final player = _playerOf(match);
      if (player == null) continue;
      final known = names[player.fideId];
      if (known == null || player.name.length > known.length) {
        names[player.fideId] = player.name;
      }
    }
  }
  return names;
}

/// [text] as Markdown with the players [blocks] link linked here too, by the
/// very names the article uses for them.
String newsLinkedNames(String text, List<NewsBlock> blocks) {
  final hrefs = <String, String?>{};
  for (final block in blocks) {
    if (block is! NewsMarkdownBlock) continue;
    for (final match in _link.allMatches(block.markdown)) {
      final player = _playerOf(match);
      if (player == null) continue;
      final path = '/player/${newsPlayerSlug(player.href)}/${player.fideId}';
      // One name for two players points at neither.
      hrefs.update(
        player.name,
        (known) => known == path ? known : null,
        ifAbsent: () => path,
      );
    }
  }
  hrefs.removeWhere((name, href) => href == null);
  if (hrefs.isEmpty) return text;
  final names =
      hrefs.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
  return text.replaceAllMapped(
    RegExp(
      '(?<!\\p{L})(?:${names.map(RegExp.escape).join('|')})(?!\\p{L})',
      unicode: true,
    ),
    (match) => '[${match[0]}](${hrefs[match[0]]})',
  );
}

String newsPlayerSlug(String href) =>
    RegExp(r'/player/([^/]+)/').firstMatch(href)?.group(1) ?? 'player';

/// A story's name among the day's others: `Round 4`, `Day 1`.
String? newsDayLabel(String title) {
  // "Day 1" ends a day even when the headline also names a round.
  final match =
      RegExp(r'\bday (\d{1,2})\b', caseSensitive: false).firstMatch(title) ??
      RegExp(r'\bround (\d{1,2})\b', caseSensitive: false).firstMatch(title);
  if (match == null) return null;
  final word = match[0]!.toLowerCase().startsWith('d') ? 'Day' : 'Round';
  return '$word ${match[1]}';
}

/// `World Rapid 2026 Round 4: Sarana Beats Erigaisi` as the event it is from
/// and its headline; the whole title when it does not start with one.
({String? event, String headline}) newsStoryTitle(String title) {
  final colon = title.indexOf(': ');
  final event = colon < 0 ? '' : title.substring(0, colon).trim();
  if (newsDayLabel(event) == null) return (event: null, headline: title);
  return (event: event, headline: title.substring(colon + 2).trim());
}

// -----------------------------------------------------------------------------
// The game
// -----------------------------------------------------------------------------

@immutable
class NewsGamePlayer {
  const NewsGamePlayer({
    required this.name,
    required this.fed,
    required this.rating,
    required this.fideId,
  });

  final String name;
  final String fed;
  final int? rating;
  final int? fideId;
}

/// A game ready to step through. Index 0 of every list is the start position.
class NewsGame {
  NewsGame._({
    required this.id,
    required this.white,
    required this.black,
    required this.result,
    required this.fens,
    required this.sans,
    required this.moves,
    required this.evals,
    required this.clocks,
  });

  final String id;
  final NewsGamePlayer white;
  final NewsGamePlayer black;

  /// `1-0`, `0-1`, `1/2-1/2` or `*`.
  final String result;
  final List<String> fens;
  final List<String> sans;
  final List<Move?> moves;

  /// White's advantage in pawns after each move, a mate as ±100 less its
  /// distance; null where the game has no report.
  final List<double?> evals;

  /// Seconds left for whoever just moved.
  final List<int?> clocks;

  int get last => fens.length - 1;
  bool get hasEvals => evals.any((eval) => eval != null);
  bool get hasClocks => clocks.where((clock) => clock != null).length > 4;

  /// The winner sits at the bottom.
  Side get bottom => result == '0-1' ? Side.black : Side.white;

  NewsGamePlayer player(Side side) => side == Side.white ? white : black;

  static NewsGame? parse(String id, String? pgn) {
    if (pgn == null || pgn.trim().isEmpty) return null;
    try {
      final game = PgnGame.parsePgn(pgn);
      var position = PgnGame.startingPosition(game.headers);
      final fens = [position.fen];
      final sans = [''];
      final moves = <Move?>[null];
      final evals = <double?>[null];
      final clocks = <int?>[null];
      for (final node in game.moves.mainline()) {
        final move = position.parseSan(node.san);
        if (move == null) break;
        position = position.play(move);
        double? eval;
        int? clock;
        for (final raw in node.comments ?? const <String>[]) {
          final comment = PgnComment.fromPgn(
            raw.replaceAll(RegExp(r'\s+'), ' '),
          );
          clock ??= comment.clock?.inSeconds;
          final mate = comment.eval?.mate;
          eval ??=
              mate == null
                  ? comment.eval?.pawns
                  : mate.isNegative
                  ? -100.0 - mate
                  : 100.0 - mate;
        }
        fens.add(position.fen);
        sans.add(node.san);
        moves.add(move);
        evals.add(eval);
        clocks.add(clock);
      }
      if (fens.length < 2) return null;
      String header(String key) => game.headers[key]?.trim() ?? '';
      NewsGamePlayer player(String side) => NewsGamePlayer(
        name: newsPlayerName(header(side), header('${side}Fed')),
        fed: header('${side}Fed'),
        rating: int.tryParse(header('${side}Elo')),
        fideId: int.tryParse(header('${side}FideId')),
      );
      return NewsGame._(
        id: id,
        white: player('White'),
        black: player('Black'),
        result: header('Result'),
        fens: fens,
        sans: sans,
        moves: moves,
        evals: evals,
        clocks: clocks,
      );
    } catch (_) {
      return null;
    }
  }

  /// `31.Qd3`, `31...Rxf5`.
  String label(int ply) =>
      ply == 0
          ? 'Start'
          : '${(ply + 1) ~/ 2}${ply.isOdd ? '.' : '...'}${sans[ply]}';

  /// Seconds [side] has left at [ply].
  int? clockOf(Side side, int ply) {
    for (var i = ply; i > 0; i--) {
      if (i.isOdd == (side == Side.white) && clocks[i] != null) {
        return clocks[i];
      }
    }
    return null;
  }

  /// The move that decided the game: the loser's costliest by winning
  /// chances, so that a slip in an equal position outweighs a bigger number
  /// in a lost one. In a draw, either side's.
  late final int? turningPoint = () {
    int? best;
    var most = 0.12;
    for (var i = 1; i <= last; i++) {
      final before = evals[i - 1], after = evals[i];
      if (before == null || after == null) continue;
      if (result == (i.isOdd ? '1-0' : '0-1')) continue;
      // Only the mover's own loss counts.
      final loss =
          (newsWinChance(before) - newsWinChance(after)) * (i.isOdd ? 1 : -1);
      if (loss > most) {
        most = loss;
        best = i;
      }
    }
    return best;
  }();

  /// Where a story about this game opens: just before it turned.
  int get opening => turningPoint == null ? last : turningPoint! - 1;

  /// The position in words, never an engine number.
  String verdict(int ply) {
    if (sans[ply].endsWith('#')) return 'Checkmate';
    if (ply == last) {
      return switch (result) {
        '1-0' => 'White won',
        '0-1' => 'Black won',
        '1/2-1/2' => 'Draw',
        _ => '',
      };
    }
    return newsVerdict(evals[ply]);
  }
}

/// White's winning chances for an advantage in pawns (lichess's curve).
double newsWinChance(double pawns) =>
    1 / (1 + math.exp(-0.368208 * pawns.clamp(-12, 12)));

String newsVerdict(double? pawns) {
  if (pawns == null) return '';
  final side = pawns.isNegative ? 'Black' : 'White';
  final size = pawns.abs();
  if (size > 50) return '$side has mate in ${(100 - size).round()}';
  if (size < 0.5) return 'Equal';
  if (size < 1) return '$side is slightly better';
  if (size < 2) return '$side is better';
  return '$side is winning';
}

/// `Sarana, Alexey` as people say it: the family name stays first where it
/// is said first, and before a lone initial (`Charvi, A`).
String newsPlayerName(String pgnName, [String fed = '']) {
  final parts = pgnName.split(',').map((part) => part.trim()).toList();
  if (parts.length != 2 || parts.any((part) => part.isEmpty)) return pgnName;
  return parts[1].length == 1 ||
          const {'CHN', 'VIE', 'KOR', 'TPE'}.contains(fed)
      ? '${parts[0]} ${parts[1]}'
      : '${parts[1]} ${parts[0]}';
}

String newsClock(int seconds) {
  final hours = seconds ~/ 3600;
  final minutes = seconds ~/ 60 % 60;
  final rest = (seconds % 60).toString().padLeft(2, '0');
  return hours > 0
      ? '$hours:${minutes.toString().padLeft(2, '0')}:$rest'
      : '$minutes:$rest';
}
