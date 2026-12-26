import 'dart:async';
import 'dart:math' as math;

import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/news/news_content.dart';
import 'package:chessever/desktop/news/news_controls.dart';
import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/news/news_repository.dart';
import 'package:chessever/desktop/news/news_rich_blocks.dart';
import 'package:chessever/desktop/news/news_story.dart';
import 'package:chessever/desktop/services/desktop_player_favorite_actions.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/federation_flag.dart';

// The board beside a story, and the rows of players and games around it.

// -----------------------------------------------------------------------------
// Data
// -----------------------------------------------------------------------------

/// A story's game with its moves, or null when it has none to show.
final newsStoryGameProvider = FutureProvider.autoDispose
    .family<NewsGame?, String>((ref, id) async {
      final game = await ref.watch(gameRepositoryProvider).getGameWithPGN(id);
      return NewsGame.parse(id, game.pgn);
    });

/// How the database knows a player a story names.
typedef NewsPlayerFacts =
    ({String name, String fed, String? title, int? rating});

typedef NewsPlayersLoader =
    Future<Map<int, NewsPlayerFacts>> Function(List<int> fideIds);

final newsStoryPlayersLoaderProvider = Provider<NewsPlayersLoader>(
  (_) => (ids) async {
    final rows = await Supabase.instance.client
        .from('chess_players')
        .select('fideid,name,title,rating,country')
        .inFilter('fideid', ids)
        .timeout(const Duration(seconds: 10));
    return {
      for (final row in List<Map<String, dynamic>>.from(rows))
        if (row['fideid'] case final num id)
          id.toInt(): (
            name: '${row['name'] ?? ''}',
            fed: '${row['country'] ?? ''}',
            title: row['title'] as String?,
            rating: (row['rating'] as num?)?.toInt(),
          ),
    };
  },
);

/// The players of one story by FIDE ID; the key is their ids, sorted and
/// joined, so that every row of a story shares one request.
final newsStoryPlayersProvider = FutureProvider.autoDispose
    .family<Map<int, NewsPlayerFacts>, String>((ref, key) async {
      final ids = key.split(',').map(int.tryParse).nonNulls.toList();
      if (ids.isEmpty) return const {};
      return ref.watch(newsStoryPlayersLoaderProvider)(ids);
    });

String newsStoryPlayersKey(Iterable<int> ids) =>
    (ids.toSet().toList()..sort()).join(',');

/// The two players of each game in a list of games.
typedef NewsPairLoader =
    Future<Map<String, List<({String name, String fed})>>> Function(
      List<String> gameIds,
    );

final newsGamePairsLoaderProvider = Provider<NewsPairLoader>(
  (_) => (ids) async {
    final rows = await Supabase.instance.client
        .from('games')
        .select('id,players')
        .inFilter('id', ids)
        .timeout(const Duration(seconds: 10));
    return {
      for (final row in List<Map<String, dynamic>>.from(rows))
        '${row['id']}': [
          for (final player in (row['players'] as List?) ?? const [])
            if (player is Map)
              (
                name: newsPlayerName('${player['name'] ?? ''}'),
                fed: '${player['fed'] ?? ''}',
              ),
        ],
    };
  },
);

final newsGamePairsProvider = FutureProvider.autoDispose
    .family<Map<String, List<({String name, String fed})>>, String>(
      (ref, key) => ref.watch(newsGamePairsLoaderProvider)(key.split(',')),
    );

// -----------------------------------------------------------------------------
// The day's stories
// -----------------------------------------------------------------------------

/// A day's stories by the key of each, kept so that going from one round to
/// the next never blanks the row they are picked from.
final _days = <String, List<NewsGroupArticle>>{};

/// The rounds and days of one event, newest first, the open one marked.
/// Nothing when there is only one, and nothing for a story that is neither.
class NewsDayTabs extends ConsumerStatefulWidget {
  const NewsDayTabs({super.key, required this.news, required this.onOpen});

  final FeedNews news;
  final ValueChanged<String> onOpen;

  @override
  ConsumerState<NewsDayTabs> createState() => _NewsDayTabsState();
}

class _NewsDayTabsState extends ConsumerState<NewsDayTabs> {
  final _scroll = ScrollController();
  final _open = GlobalKey();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(NewsDayTabs old) {
    super.didUpdateWidget(old);
    if (old.news.key != widget.news.key) unawaited(_load());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final news = widget.news;
    _reveal();
    try {
      final page = await ref
          .read(newsGroupRepositoryProviderFor(news.publisher))
          .load(news.id);
      final day =
          [
              NewsGroupArticle(
                id: news.id,
                title: news.title,
                publishedAt: news.publishedAt,
                publisher: news.publisher,
              ),
              ...page.items,
            ].where((story) => newsDayLabel(story.title) != null).toList()
            ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
      for (final story in day) {
        _days[story.key] = day;
      }
      if (mounted) setState(() {});
      _reveal();
    } catch (_) {
      // The list beside the reader still has them; no row is not an error.
    }
  }

  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final tab = _open.currentContext;
    if (mounted && tab != null) {
      unawaited(Scrollable.ensureVisible(tab, alignment: 0.5));
    }
  });

  @override
  Widget build(BuildContext context) {
    final day = _days[widget.news.key] ?? const <NewsGroupArticle>[];
    if (day.length < 2) return const SizedBox.shrink();
    final colors = context.chessColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.divider)),
      ),
      child: SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: 22,
          children: [
            for (final story in day)
              NewsLinkSurface(
                key: story.key == widget.news.key ? _open : null,
                label: story.title,
                onPress: () => widget.onOpen(story.key),
                builder: (hovered) {
                  final open = story.key == widget.news.key;
                  return Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          width: 2,
                          color: open ? colors.accent : Colors.transparent,
                        ),
                      ),
                    ),
                    child: Text(
                      newsDayLabel(story.title)!,
                      style: TextStyle(
                        color:
                            open || hovered
                                ? colors.foreground
                                : colors.secondary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// The board
// -----------------------------------------------------------------------------

/// Which game and move the story's board shows.
class NewsBoardController extends ChangeNotifier {
  NewsBoardController(this._gameId, {this.names = const {}});

  /// The story's own spelling of its players, by FIDE ID.
  final Map<int, String> names;
  String _gameId;
  int? _ply;
  List<String> _line = const [];
  String _lineText = '';

  String get gameId => _gameId;

  /// The half-move on the board; null until the reader picks one, which
  /// means the game's own [NewsGame.opening].
  int? get ply => _ply;
  List<String> get line => _line;
  String get lineText => _lineText;

  void show(NewsMoveLink move, String text) =>
      _set(move.gameId, move.ply, move.line, move.line.isEmpty ? '' : text);

  void open(String gameId) => _set(gameId, null, const [], '');

  void step(int ply) => _set(_gameId, ply, const [], '');

  void _set(String gameId, int? ply, List<String> line, String text) {
    _gameId = gameId;
    _ply = ply;
    _line = line;
    _lineText = text;
    notifyListeners();
  }
}

class _Shown {
  _Shown(NewsBoardController controller, this.game)
    : names = controller.names,
      ply = (controller.ply ?? game.opening).clamp(0, game.last) {
    fen = game.fens[ply];
    move = game.moves[ply];
    label = game.label(ply);
    verdict = game.verdict(ply);
    if (controller.line.isEmpty) return;
    try {
      Position position = Chess.fromSetup(Setup.parseFen(fen));
      Move? last;
      for (final uci in controller.line) {
        last = Move.parse(uci);
        if (last == null || !position.isLegal(last)) return;
        position = position.play(last);
      }
      fen = position.fen;
      move = last;
      label = controller.lineText;
      verdict = '';
    } catch (_) {
      // A line that does not fit the game leaves the game's own position.
    }
  }

  final NewsGame game;
  final Map<int, String> names;
  final int ply;
  late String fen;
  late Move? move;
  late String label;
  late String verdict;

  String nameOf(NewsGamePlayer player) => names[player.fideId] ?? player.name;
}

class _Board extends ConsumerWidget {
  const _Board({required this.shown, required this.size, this.labels = true});

  final _Shown shown;
  final double size;
  final bool labels;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: cg.StaticChessboard(
        size: size,
        fen: shown.fen,
        orientation: shown.game.bottom,
        lastMove: shown.move,
        settings: cg.StaticChessboardSettings.fromBoardSettings(
          cg.ChessboardSettings(
            enableCoordinates: labels,
            colorScheme: settings.colorScheme,
            pieceAssets: settings.pieceAssets,
          ),
        ),
      ),
    );
  }
}

class _PlayerLine extends StatelessWidget {
  const _PlayerLine({
    required this.shown,
    required this.side,
    required this.onLink,
    this.small = false,
  });

  final _Shown shown;
  final Side side;
  final NewsLinkHandler onLink;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final player = shown.game.player(side);
    final clock = shown.game.clockOf(side, shown.ply);
    final result = switch (shown.game.result) {
      '1-0' => side == Side.white ? '1' : '0',
      '0-1' => side == Side.white ? '0' : '1',
      '1/2-1/2' => '½',
      _ => '',
    };
    final known = shown.nameOf(player);
    final name = Text(
      known,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: colors.foreground,
        fontSize: small ? 14 : 15,
        fontWeight: FontWeight.w600,
      ),
    );
    const figures = [FontFeature.tabularFigures()];
    return SizedBox(
      height: small ? 24 : NewsBoardPanel.playerRow,
      child: Row(
        children: [
          FederationFlag(federation: player.fed, width: 20, height: 14),
          const SizedBox(width: 8),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child:
                      player.fideId == null
                          ? name
                          : NewsLinkSurface(
                            label: known,
                            onPress:
                                () => onLink(
                                  newsPlayerUri(known, player.fideId!),
                                ),
                            builder: (_) => name,
                          ),
                ),
                if (player.rating != null && !small) ...[
                  const SizedBox(width: 8),
                  Text(
                    '${player.rating}',
                    style: TextStyle(
                      color: colors.secondary,
                      fontSize: 13.5,
                      fontFeatures: figures,
                    ),
                  ),
                ],
                const SizedBox(width: 8),
              ],
            ),
          ),
          if (clock != null)
            Text(
              newsClock(clock),
              style: TextStyle(
                color: clock < 60 ? colors.danger : colors.foreground,
                fontSize: small ? 14 : 14.5,
                fontWeight: FontWeight.w500,
                fontFeatures: figures,
              ),
            ),
          if (result.isNotEmpty && !small)
            SizedBox(
              width: 24,
              child: Text(
                result,
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: colors.foreground,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A player's profile, by the same address the story's own links use.
Uri newsPlayerUri(String name, int fideId) =>
    Uri.parse('$kChesseverSiteUrl/player/${newsSlug(name)}/$fideId');

/// The story's board: both players with their clocks, the position, the move
/// in words, and who stood better through the game.
class NewsBoardPanel extends ConsumerWidget {
  const NewsBoardPanel({
    super.key,
    required this.controller,
    required this.width,
    required this.onLink,
    this.maxHeight = double.infinity,
  });

  final NewsBoardController controller;
  final double width;

  /// Everything fits in this height, the board giving way first.
  final double maxHeight;
  final NewsLinkHandler onLink;

  static const double playerRow = 34;
  static const double _around = playerRow * 2 + 46 + 84;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final colors = context.chessColors;
      final size = math.max(180.0, math.min(width, maxHeight - _around));
      final loaded = ref.watch(newsStoryGameProvider(controller.gameId));
      Widget frame(Widget child) => SizedBox(
        width: size,
        height: size + _around,
        child: Center(child: child),
      );
      final game = loaded.valueOrNull;
      if (game == null) {
        return frame(
          loaded.isLoading
              ? SizedBox.square(
                dimension: 20,
                child: DesktopSpinner(strokeWidth: 2, color: colors.accent),
              )
              : NewsPaneRetry(
                onRetry:
                    () => ref.invalidate(
                      newsStoryGameProvider(controller.gameId),
                    ),
              ),
        );
      }
      final shown = _Shown(controller, game);
      final bottom = game.bottom;
      return SelectionContainer.disabled(
        child: SizedBox(
          width: size,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _PlayerLine(shown: shown, side: bottom.opposite, onLink: onLink),
              _Board(shown: shown, size: size),
              _PlayerLine(shown: shown, side: bottom, onLink: onLink),
              SizedBox(
                height: 46,
                child: Row(
                  children: [
                    _Steps(controller: controller, shown: shown),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          text: shown.label,
                          style: TextStyle(
                            color: colors.foreground,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                          children: [
                            if (shown.verdict.isNotEmpty)
                              TextSpan(
                                text: '   ${shown.verdict}',
                                style: TextStyle(
                                  color: colors.secondary,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    NewsIconButton(
                      'Open full game',
                      Icons.open_in_full_rounded,
                      () => onLink(
                        Uri.parse('$kChesseverSiteUrl/games/${game.id}'),
                      ),
                    ),
                  ],
                ),
              ),
              if (game.hasEvals || game.hasClocks)
                _Graph(
                  key: ValueKey(game.id),
                  shown: shown,
                  onPick: controller.step,
                ),
            ],
          ),
        ),
      );
    },
  );
}

class NewsPaneRetry extends StatelessWidget {
  const NewsPaneRetry({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => NewsLinkSurface(
    label: "Couldn't load the game. Retry",
    onPress: onRetry,
    builder:
        (_) => Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            "Couldn't load the game. Retry",
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 14,
            ),
          ),
        ),
  );
}

class _Steps extends StatelessWidget {
  const _Steps({required this.controller, required this.shown});

  final NewsBoardController controller;
  final _Shown shown;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      NewsIconButton(
        'Previous move',
        Icons.chevron_left_rounded,
        shown.ply == 0 ? null : () => controller.step(shown.ply - 1),
      ),
      const SizedBox(width: 4),
      NewsIconButton(
        'Next move',
        Icons.chevron_right_rounded,
        shown.ply == shown.game.last
            ? null
            : () => controller.step(shown.ply + 1),
      ),
    ],
  );
}

/// The same board, small, for a phone: it stays on screen once the big one
/// has scrolled away, so a tapped move is always seen.
class NewsMiniBoard extends ConsumerWidget {
  const NewsMiniBoard({
    super.key,
    required this.controller,
    required this.margin,
    required this.onLink,
  });

  final NewsBoardController controller;
  final EdgeInsets margin;
  final NewsLinkHandler onLink;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final game =
          ref.watch(newsStoryGameProvider(controller.gameId)).valueOrNull;
      if (game == null) return const SizedBox.shrink();
      final colors = context.chessColors;
      final shown = _Shown(controller, game);
      return SelectionContainer.disabled(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.background,
            border: Border(bottom: BorderSide(color: colors.divider)),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(margin.left, 8, margin.right, 8),
            child: Row(
              children: [
                _Board(shown: shown, size: 124, labels: false),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final side in [game.bottom.opposite, game.bottom])
                        _PlayerLine(
                          shown: shown,
                          side: side,
                          onLink: onLink,
                          small: true,
                        ),
                      SizedBox(
                        height: 32,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            shown.verdict,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.secondary,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              shown.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.foreground,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          _Steps(controller: controller, shown: shown),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Who stood better after every move; without a report, the time each player
/// had left. Tap or drag to go there.
class _Graph extends StatelessWidget {
  const _Graph({super.key, required this.shown, required this.onPick});

  final _Shown shown;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      void pick(double x) => onPick(
        (x / box.maxWidth * shown.game.last).round().clamp(0, shown.game.last),
      );
      final colors = context.chessColors;
      return Semantics(
        label:
            shown.game.hasEvals
                ? 'Who was better through the game'
                : 'Time left through the game',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (tap) => pick(tap.localPosition.dx),
            onHorizontalDragUpdate: (drag) => pick(drag.localPosition.dx),
            child: CustomPaint(
              size: Size(box.maxWidth, 84),
              painter: _GraphPainter(
                game: shown.game,
                ply: shown.ply,
                light:
                    colors.isLight
                        ? const Color(0xFFB9C4C8)
                        : const Color(0xFFF0F0F3),
                dark:
                    colors.isLight
                        ? const Color(0xFF55646B)
                        : const Color(0xFF4B5A61),
                line: colors.divider,
                cursor: colors.accent,
                mark: colors.danger,
                background: colors.background,
                text: TextStyle(
                  color: colors.foreground,
                  fontFamily: DefaultTextStyle.of(context).style.fontFamily,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _GraphPainter extends CustomPainter {
  const _GraphPainter({
    required this.game,
    required this.ply,
    required this.light,
    required this.dark,
    required this.line,
    required this.cursor,
    required this.mark,
    required this.background,
    required this.text,
  });

  final NewsGame game;
  final int ply;
  final Color light;
  final Color dark;
  final Color line;
  final Color cursor;
  final Color mark;
  final Color background;
  final TextStyle text;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    double x(int i) => i / game.last * w;
    if (game.hasEvals) {
      final mid = h / 2;
      final path = Path()..moveTo(0, mid);
      final heights = <double>[];
      var last = 0.0;
      for (var i = 0; i <= game.last; i++) {
        final eval = game.evals[i];
        if (eval != null) last = (newsWinChance(eval) - 0.5) * 2;
        heights.add(mid - last * (mid - 4));
        path.lineTo(x(i), heights.last);
      }
      path
        ..lineTo(w, mid)
        ..close();
      for (final (rect, color) in [
        (Rect.fromLTWH(0, 0, w, mid), light),
        (Rect.fromLTWH(0, mid, w, mid), dark),
      ]) {
        canvas
          ..save()
          ..clipRect(rect)
          ..drawPath(path, Paint()..color = color)
          ..restore();
      }
      canvas.drawLine(Offset(0, mid), Offset(w, mid), Paint()..color = line);
      if (game.turningPoint case final turn?) {
        _tag(canvas, size, Offset(x(turn), heights[turn]), game.label(turn));
      }
    } else {
      final most = game.clocks.nonNulls.fold(1, math.max);
      for (final (side, color) in [(Side.black, dark), (Side.white, light)]) {
        final path = Path();
        var started = false;
        for (var i = 1; i <= game.last; i++) {
          final clock = game.clocks[i];
          if (clock == null || i.isOdd != (side == Side.white)) continue;
          final y = h - 4 - clock / most * (h - 10);
          started ? path.lineTo(x(i), y) : path.moveTo(x(i), y);
          started = true;
        }
        canvas.drawPath(
          path,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      canvas.drawLine(
        Offset(0, h - 3),
        Offset(w, h - 3),
        Paint()..color = line,
      );
      _text(canvas, 'Time left', Offset(0, h - 24));
    }
    final at = x(ply).clamp(1.0, w - 1);
    canvas.drawLine(
      Offset(at, 0),
      Offset(at, h),
      Paint()
        ..color = cursor
        ..strokeWidth = 2,
    );
  }

  TextPainter _layout(String value) => TextPainter(
    text: TextSpan(text: value, style: text),
    textDirection: TextDirection.ltr,
  )..layout();

  void _text(Canvas canvas, String value, Offset at) {
    final painter = _layout(value);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (at & painter.size).inflate(3),
        const Radius.circular(3),
      ),
      Paint()..color = background.withValues(alpha: 0.72),
    );
    painter.paint(canvas, at);
  }

  void _tag(Canvas canvas, Size size, Offset at, String value) {
    final painter = _layout(value);
    final before = at.dx > size.width * 0.55;
    _text(
      canvas,
      value,
      Offset(
        before ? at.dx - painter.width - 14 : at.dx + 14,
        (at.dy - painter.height / 2).clamp(2, size.height - painter.height - 2),
      ),
    );
    canvas
      ..drawCircle(at, 6, Paint()..color = background)
      ..drawCircle(at, 4, Paint()..color = mark);
  }

  @override
  bool shouldRepaint(_GraphPainter old) =>
      old.game != game ||
      old.ply != ply ||
      old.cursor != cursor ||
      old.light != light;
}

// -----------------------------------------------------------------------------
// Players and games in the text
// -----------------------------------------------------------------------------

/// Scores and who has them, every player with a flag. One player to a row
/// also carries the heart that adds them to the reader's favorites.
class NewsScoreTable extends ConsumerWidget {
  const NewsScoreTable({
    super.key,
    required this.table,
    required this.playersKey,
    required this.onLink,
    this.title,
  });

  /// Heads a table of players, across from the hearts' own label.
  final String? title;
  final NewsStoryTable table;
  final String playersKey;
  final NewsLinkHandler onLink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.chessColors;
    final facts =
        ref.watch(newsStoryPlayersProvider(playersKey)).valueOrNull ?? const {};
    Widget name(NewsPlayerRef player, {bool strong = false}) => NewsLinkSurface(
      label: player.name,
      onPress: () {
        final uri = resolveNewsHref(player.href);
        if (uri != null) onLink(uri);
      },
      builder:
          (hovered) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FederationFlag(
                federation: facts[player.fideId]?.fed,
                width: 20,
                height: 14,
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  player.name,
                  style: TextStyle(
                    color: hovered ? colors.accent : colors.foreground,
                    fontSize: 15.5,
                    height: 1.3,
                    fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
    );
    final score = TextStyle(
      color: colors.foreground,
      fontSize: table.isPlayers ? 15.5 : 18,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    if (table.isPlayers) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child:
                    title == null
                        ? const SizedBox.shrink()
                        : NewsSectionHeading(text: title!),
              ),
              Text(
                'Add to favorites',
                style: TextStyle(color: colors.secondary, fontSize: 13.5),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final row in table.rows)
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: name(row.players.single),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(row.score, style: score),
                  const SizedBox(width: 8),
                  _Heart(
                    player: row.players.single,
                    facts: facts[row.players.single.fideId],
                  ),
                ],
              ),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, row) in table.rows.indexed)
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: colors.divider)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 48, child: Text(row.score, style: score)),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 7,
                        children: [
                          for (final player in row.players)
                            name(player, strong: index == 0),
                          if (row.rest.isNotEmpty)
                            Text(
                              row.rest,
                              style: TextStyle(
                                color: colors.secondary,
                                fontSize: 15.5,
                                height: 1.3,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Adds the player to the reader's favorites by the site's one rule: a
/// visitor signs in, a free account stops at its limit, Premium just adds.
class _Heart extends ConsumerWidget {
  const _Heart({required this.player, required this.facts});

  final NewsPlayerRef player;
  final NewsPlayerFacts? facts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = facts?.name.isNotEmpty == true ? facts!.name : player.name;
    final favorite = ref.watch(
      favoritePlayersProviderNew.select(
        (favorites) =>
            favorites.valueOrNull?.any(
              (entry) => favoritePlayerMatchesIdentity(
                entry,
                fideId: '${player.fideId}',
                playerName: name,
              ),
            ) ??
            false,
      ),
    );
    return NewsIconButton(
      favorite
          ? 'Remove ${player.name} from favorites'
          : 'Add ${player.name} to favorites',
      favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      () => unawaited(
        setDesktopPlayerFavorite(
          context,
          ref,
          favorite: !favorite,
          playerName: name,
          fideId: '${player.fideId}',
          countryCode: facts?.fed,
          rating: facts?.rating,
          title: facts?.title,
        ),
      ),
      active: favorite,
    );
  }
}

/// The games of a day. A row puts its game on the story's board.
class NewsGameList extends ConsumerWidget {
  const NewsGameList({
    super.key,
    required this.games,
    required this.controller,
    required this.onOpen,
  });

  final NewsStoryGames games;
  final NewsBoardController controller;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.chessColors;
    final pairs =
        ref
            .watch(
              newsGamePairsProvider(
                games.rows.map((row) => row.gameId).join(','),
              ),
            )
            .valueOrNull ??
        const {};
    return ListenableBuilder(
      listenable: controller,
      builder:
          (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, row) in games.rows.indexed) ...[
                if (index > 0 && games.rows[index - 1].label != row.label)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Divider(height: 1, color: colors.divider),
                  ),
                NewsLinkSurface(
                  label: '${row.label}. ${row.text}. ${row.note}',
                  onPress: () => onOpen(row.gameId),
                  builder: (hovered) {
                    final open = controller.gameId == row.gameId;
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color:
                            open
                                ? colors.accent.withValues(alpha: 0.10)
                                : hovered
                                ? colors.hover
                                : null,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 9,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 34,
                              child: Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  index > 0 &&
                                          games.rows[index - 1].label ==
                                              row.label
                                      ? ''
                                      : row.label,
                                  style: TextStyle(
                                    color:
                                        open ? colors.accent : colors.secondary,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 3,
                                children: [
                                  _GameText(
                                    text: row.text,
                                    players: pairs[row.gameId] ?? const [],
                                  ),
                                  if (row.note.isNotEmpty)
                                    Text(
                                      row.note,
                                      style: TextStyle(
                                        color: colors.secondary,
                                        fontSize: 13.5,
                                        height: 1.35,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
    );
  }
}

/// `Sarana beat Caruana` with each player's flag in front, the first in bold.
class _GameText extends StatelessWidget {
  const _GameText({required this.text, required this.players});

  final String text;
  final List<({String name, String fed})> players;

  String? _fed(String name) {
    // The story may use a shorter or differently ordered name than the game.
    final words = newsSlug(name).split('-').toSet();
    ({String name, String fed})? best;
    var most = 0;
    for (final player in players) {
      final shared =
          newsSlug(player.name).split('-').where(words.contains).length;
      if (shared > most) {
        most = shared;
        best = player;
      }
    }
    return best?.fed;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final match = RegExp(r'^(.+?) (beat|drew with) (.+)$').firstMatch(text);
    TextStyle style(bool strong) => TextStyle(
      color: colors.foreground,
      fontSize: 15.5,
      height: 1.35,
      fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
    );
    if (match == null) return Text(text, style: style(true));
    Widget player(String name, bool strong) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FederationFlag(federation: _fed(name), width: 20, height: 14),
        const SizedBox(width: 7),
        Flexible(child: Text(name, style: style(strong))),
      ],
    );
    return Wrap(
      spacing: 6,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        player(match[1]!, true),
        Text(match[2]!, style: style(false).copyWith(color: colors.secondary)),
        player(match[3]!, false),
      ],
    );
  }
}
