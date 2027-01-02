import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import 'package:chessever/desktop/services/toby/toby_prediction.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/toby_panel.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/desktop_endgame_board_overlay.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/engine_panel.dart';
import 'package:chessever/desktop/widgets/event_games_table.dart';
import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/desktop/widgets/toby/what_toby_thinks.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show GameStatus;
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/pgn_clock_utils.dart';
import 'package:chessever/web/web_mount.dart';

typedef _Row = Map<String, dynamic>;

final liveGamesFeedProvider = StreamProvider.autoDispose<List<_Row>>((
  ref,
) async* {
  final url =
      kIsWeb
          ? webOwnUrl(Uri.base, '/api/live', webMountPath)
          : Uri.https(chesseverComHost, '/api/live');
  final client = http.Client();
  var closed = false;
  ref.onDispose(() {
    closed = true;
    client.close();
  });
  // Tolerate a missed poll without leaving a stale board marked live forever.
  var missed = 0;
  List<_Row>? previous;
  while (!closed) {
    try {
      final response = await client
          .get(url)
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) throw const FormatException();
      final json = jsonDecode(utf8.decode(response.bodyBytes)) as _Row;
      previous = (json['events'] as List).cast<_Row>();
      missed = 0;
      yield previous;
    } catch (_) {
      if (previous == null || ++missed >= 3) rethrow;
    }
    await Future<void>.delayed(
      Duration(
        seconds:
            previous.isEmpty || (previous.first['games'] as List).isEmpty
                ? 30
                : 6,
      ),
    );
  }
});

/// What the page shows of one event: its boards, and the open one.
typedef LiveEventBoards =
    ({
      Map<String, dynamic> event,
      List<Map<String, dynamic>> games,
      String? id,
    });

/// Keeps the open board of each event when its game ends.
///
/// The feed lists only games in progress. One that has just ended would take
/// its last move and its result along and hand its place to another game. So
/// it stays, first as last seen and then as the database has it, until the
/// reader opens another board or the event's next round begins.
class LiveBoards {
  final _open = <String, ({_Row event, _Row game, int index})>{};
  final _ended = <String, _Row>{};
  final _notEnded = <String>{};

  /// Open games that left the feed and whose end is not known yet.
  Set<String> get toRead => _toRead;
  Set<String> _toRead = const {};

  /// The answer of the database for one of [toRead].
  void read(Games game) {
    final open =
        _open.values.where((open) => open.game['id'] == game.id).firstOrNull;
    if (open == null) return;
    if (!GameStatus.fromString(game.status).isFinished) {
      // Still going on: the feed has moved to the event's next round.
      _notEnded.add(game.id);
      return;
    }
    _ended[game.id] = {
      ...open.game,
      'fen': game.fen ?? open.game['fen'],
      'pgn': game.pgn,
      'status': game.status,
      'last_clock_white': game.lastClockWhite,
      'last_clock_black': game.lastClockBlack,
      'last_move_time': game.lastMoveTime?.toIso8601String(),
    };
  }

  /// [picked] is the board the reader chose in an event, by its slug;
  /// [focused] the event whose board they used last.
  List<LiveEventBoards> show(
    List<Map<String, dynamic>> feed,
    Map<String, String> picked, {
    String? focused,
  }) {
    final toRead = <String>{};
    final shown = <LiveEventBoards>[
      for (final event in feed)
        _show(event, picked[event['slug']], toRead, stays: false),
    ];
    // Its last game has ended: the event itself has left the feed. It stays
    // for a reader who chose or used a board in it.
    final listed = {for (final event in feed) event['slug']};
    for (final MapEntry(key: slug, value: open) in _open.entries.toList()) {
      if (listed.contains(slug)) continue;
      final kept =
          picked.containsKey(slug) || focused == slug
              ? _show(
                {...open.event, 'games': const []},
                picked[slug],
                toRead,
                stays: true,
              )
              : null;
      if (kept?.id == null) {
        _open.remove(slug);
      } else {
        shown.insert(0, kept!);
      }
    }
    _toRead = toRead;
    final open = {for (final open in _open.values) open.game['id']};
    _ended.removeWhere((id, _) => !open.contains(id));
    _notEnded.removeWhere((id) => !open.contains(id));
    return shown;
  }

  LiveEventBoards _show(
    _Row event,
    String? picked,
    Set<String> toRead, {
    required bool stays,
  }) {
    final slug = event['slug'] as String;
    final games = (event['games'] as List).cast<_Row>();
    _Row? listed(Object? id) =>
        games.where((game) => game['id'] == id).firstOrNull;
    final open = _open[slug];
    final openId = open?.game['id'] as String?;
    var game = listed(picked) ?? listed(openId);
    // A board picked since is on the page, so it is in the feed as well.
    if (openId != null && listed(openId) == null && listed(picked) == null) {
      final sameRound =
          games.isEmpty
              ? stays || picked == openId
              : open!.event['round'] == event['round'];
      if (sameRound && !_notEnded.contains(openId)) {
        final ended = _ended[openId];
        if (ended == null) toRead.add(openId);
        return (
          event: event,
          games: [...games]
            ..insert(math.min(open!.index, games.length), ended ?? open.game),
          id: openId,
        );
      }
    }
    game ??= games.firstOrNull;
    if (game == null) {
      _open.remove(slug);
    } else {
      _open[slug] = (event: event, game: game, index: games.indexOf(game));
    }
    return (event: event, games: games, id: game?['id'] as String?);
  }
}

Widget _action(
  BuildContext context,
  String title,
  VoidCallback onPress, {
  bool selected = false,
}) {
  final colors = context.chessColors;
  return DesktopTappable(
    onPress: onPress,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: selected ? colors.accent.withValues(alpha: .16) : null,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        title,
        style: TextStyle(
          color: colors.accent,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

class LiveGames extends HookConsumerWidget {
  const LiveGames({super.key, required this.tabId, required this.onOpen});
  final String? tabId;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active =
        tabId == null ||
        ref.watch(desktopTabsProvider.select((s) => s.activeId == tabId));
    final focus = useState<String?>(null);
    final selected = useState(<String, String>{});
    final boards = useMemoized(LiveBoards.new);
    final finalRows = useState(0);
    final colors = context.chessColors;
    final feed =
        active
            ? ref.watch(liveGamesFeedProvider)
            : const AsyncLoading<List<_Row>>();
    final shown = switch (feed) {
      AsyncData(:final value) => boards.show(
        value,
        selected.value,
        focused: focus.value,
      ),
      _ => const <LiveEventBoards>[],
    };
    // A failed read is tried again with the feed's next answer.
    useEffect(() {
      for (final id in boards.toRead) {
        unawaited(
          ref
              .read(gameRepositoryProvider)
              .getGameWithPGN(id)
              .then((game) {
                if (!context.mounted) return;
                boards.read(game);
                finalRows.value++;
              })
              .catchError((Object _) {}),
        );
      }
      return null;
    }, [feed.valueOrNull]);
    return feed.when(
      loading: () => const Center(child: DesktopSpinner()),
      error:
          (_, __) => Center(
            child: _action(
              context,
              'Could not load games · Retry',
              () => ref.invalidate(liveGamesFeedProvider),
            ),
          ),
      data: (events) {
        final live =
            events.isNotEmpty && (events.first['games'] as List).isNotEmpty;
        // Stockfish is shared across boards. Only the selected event owns a search.
        final owner =
            shown.any((e) => e.event['slug'] == focus.value)
                ? focus.value
                : shown.firstOrNull?.event['slug'];
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: shown.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 18,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        SitePage.live.label,
                        style: TextStyle(
                          color: colors.foreground,
                          fontSize: 25,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      _action(context, 'All events', () => onOpen('/events')),
                    ],
                  ),
                  if (!live)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Text(
                        events.isEmpty
                            ? 'No live or upcoming events.'
                            : 'No games are live right now. Upcoming events',
                        style: TextStyle(color: colors.secondary),
                      ),
                    ),
                ],
              );
            }
            final (:event, :games, :id) = shown[index - 1];
            final slug = event['slug'] as String;
            final game = games.where((g) => g['id'] == id).firstOrNull;
            final start = DateTime.tryParse(event['start'] ?? '');
            final date =
                start == null
                    ? ''
                    : (start.isUtc
                        ? DateFormat.MMMd().add_jm().format(start.toLocal())
                        : DateFormat.MMMd().format(start));
            return Container(
              key: ValueKey(slug),
              margin: const EdgeInsets.only(top: 16),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.panel,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.divider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    event['title'],
                    style: TextStyle(
                      color: colors.foreground,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        game == null
                            ? date
                            : [
                              if ((event['games'] as List).isNotEmpty) 'Live',
                              event['round'],
                            ].whereType<String>().join(' · '),
                        style: TextStyle(color: colors.secondary),
                      ),
                      _action(
                        context,
                        'Open event',
                        () => onOpen(
                          '/events/$slug${game == null ? "" : "/games"}',
                        ),
                      ),
                      if (game != null)
                        _action(
                          context,
                          'Open board',
                          () => onOpen(
                            '/games/${Uri.encodeComponent(game["id"])}',
                          ),
                        ),
                    ],
                  ),
                  if (game != null)
                    _Game(
                      key: ValueKey(game['id']),
                      game: game,
                      boards: _BoardList(
                        key: PageStorageKey(slug),
                        games: games,
                        selected: game,
                        onSelect: (id) {
                          selected.value = {...selected.value, slug: id};
                          focus.value = slug;
                        },
                      ),
                      focused: owner == slug,
                      onFocus: () => focus.value = slug,
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// Only the first board of an event brings its status: `*`, as all of them.
GameStatus _statusOf(_Row game) =>
    GameStatus.fromString(game['status'] as String? ?? '*');

class _BoardList extends StatelessWidget {
  const _BoardList({
    super.key,
    required this.games,
    required this.selected,
    required this.onSelect,
  });

  final List<_Row> games;
  final _Row selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: ListView.builder(
        primary: false,
        padding: const EdgeInsets.all(4),
        itemCount: games.length,
        itemBuilder: (context, index) {
          final row = games[index];
          final active = row['id'] == selected['id'];
          final summary = TournamentGameSummary(
            id: row['id'],
            name: '${row["player_white"]} – ${row["player_black"]}',
            whitePlayer: row['player_white'] ?? 'White',
            blackPlayer: row['player_black'] ?? 'Black',
            whiteClockSeconds: row['last_clock_white'],
            blackClockSeconds: row['last_clock_black'],
            boardNumber: row['board_nr'] ?? index + 1,
            lastMoveTime: DateTime.tryParse(row['last_move_time'] ?? ''),
            fen: row['fen'],
            status: _statusOf(row),
            hasStarted: true,
            hasPgn: row['pgn'] != null,
          );
          return DesktopTappable(
            key: ValueKey(summary.id),
            onPress: () => onSelect(summary.id),
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: active ? colors.accent.withValues(alpha: .16) : null,
                borderRadius: BorderRadius.circular(6),
              ),
              child: EventBoardMatchup(game: summary, selected: active),
            ),
          );
        },
      ),
    );
  }
}

class _Game extends HookConsumerWidget {
  const _Game({
    super.key,
    required this.game,
    required this.boards,
    required this.focused,
    required this.onFocus,
  });
  final _Row game;
  final _BoardList boards;
  final bool focused;
  final VoidCallback onFocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fetch = useMemoized(
      () =>
          game['pgn'] == null
              ? ref.read(gameRepositoryProvider).getGamePgn(game['id'])
              : null,
      [game['last_move_time'], game['pgn']],
    );
    final remote = useFuture(fetch);
    final pgn = game['pgn'] as String? ?? remote.data;
    final line = useMemoized(() => LiveLine(pgn, gameId: game['id']), [pgn]);
    final cursor = useState<int?>(null);
    final flip = useState(false);
    final ply = math.min(cursor.value ?? line.moves.length, line.moves.length);
    final fen =
        cursor.value == null && game['fen'] != null
            ? game['fen'] as String
            : line.positions[ply];
    final status = _statusOf(game);
    // The position is newer than the moves until those are read again.
    final movesFit =
        fen.split(' ').first == line.positions[ply].split(' ').first;
    final panel = useMemoized(TobyPanelController.new);
    useEffect(() => panel.dispose, [panel]);
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final colors = context.chessColors;
    final tab = ref.watch(tobyTabSelectedProvider);
    final mode =
        settings.notationInline
            ? NotationLayoutMode.inline
            : NotationLayoutMode.ladder;
    final layout = useValueNotifier(mode);
    useEffect(() {
      layout.value = mode;
      return null;
    }, [mode]);
    if (pgn == null && game['fen'] == null) {
      return Center(
        child:
            remote.hasError || remote.connectionState == ConnectionState.done
                ? const Text('Moves unavailable')
                : const DesktopSpinner(),
      );
    }
    void go(int n) {
      cursor.value = n >= line.moves.length ? null : math.max(0, n);
      onFocus();
    }

    final headers = line.headers;
    final target = resolveTobyTarget(
      foreground: focused,
      previewing: false,
      gameOver: status.isFinished && cursor.value == null,
      variant: headers['Variant'],
      positionKey: fen,
      request: () {
        if (!movesFit) return null;
        final readable = tobyReadableLine(
          startFen: headers['FEN'],
          moves: line.uci.take(ply).toList(),
        );
        if (readable == null) return null;
        return TobyRequest(
          startFen: readable.startFen,
          moves: readable.moves,
          timeControl: headers['TimeControl'],
          whiteRating: int.tryParse(headers['WhiteElo'] ?? ''),
          blackRating: int.tryParse(headers['BlackElo'] ?? ''),
          // The feed's PGNs are our cloud's, whose Elo tags are FIDE's.
          whiteRatingKind: TobyRatingKind.fide,
          blackRatingKind: TobyRatingKind.fide,
          site: headers['Site'],
          event: headers['Event'],
          clocks: line.clocksAfter(
            ply,
            whiteToMove: fen.split(' ').elementAtOrNull(1) != 'b',
            feed: cursor.value == null ? game : null,
          ),
          clocksAreNew: true,
          players: tobyGamePlayers(headers),
        );
      },
    );
    Widget player(String side) {
      final seconds =
          cursor.value == null ? game['last_clock_$side'] as int? : null;
      final white = side == 'white';
      final clock = switch (cursor.value == null ? status : null) {
        GameStatus.draw => '   ½',
        GameStatus.whiteWins => white ? '   1' : '   0',
        GameStatus.blackWins => white ? '   0' : '   1',
        _ when seconds != null =>
          '   ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, "0")}',
        _ => '',
      };
      return Text(
        '${game["player_$side"] ?? side}$clock',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: colors.foreground,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, c) {
        const gap = 14.0;
        final narrow = c.maxWidth < 560;
        final stacked = c.maxWidth < 900;
        final railWidth =
            narrow
                ? 0.0
                : (c.maxWidth * (stacked ? .39 : .25)).clamp(
                  220.0,
                  EventGamesTable.width,
                );
        final available = c.maxWidth - railWidth - (narrow ? 0 : gap);
        final size = math.min(
          500.0,
          stacked ? available : (available - gap) * .53,
        );
        final boardWidth = size + (narrow ? 0 : railWidth + gap);
        final board = SizedBox(
          width: boardWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (narrow) ...[
                SizedBox(
                  height: math.min(120, 8.0 + 56 * boards.games.length),
                  child: boards,
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  if (!narrow)
                    SizedBox(
                      width: railWidth + gap,
                      child: Text(
                        'Boards (${boards.games.length})',
                        style: TextStyle(
                          color: colors.secondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  Expanded(child: player(flip.value ? 'white' : 'black')),
                ],
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: size,
                child: Row(
                  children: [
                    if (!narrow) ...[
                      SizedBox(width: railWidth, child: boards),
                      const SizedBox(width: gap),
                    ],
                    SizedBox.square(
                      dimension: size,
                      child: DesktopEndgameBoard(
                        size: size,
                        fen: fen,
                        orientation: flip.value ? Side.black : Side.white,
                        status:
                            cursor.value == null ? status : GameStatus.ongoing,
                        settings: settings,
                        lastMove:
                            ply > 0 && movesFit
                                ? Move.parse(line.uci[ply - 1])
                                : null,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: EdgeInsets.only(left: boardWidth - size),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    player(flip.value ? 'black' : 'white'),
                    Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        _action(context, '|‹', () => go(0)),
                        _action(context, '‹', () => go(ply - 1)),
                        _action(context, '›', () => go(ply + 1)),
                        _action(
                          context,
                          status.isFinished ? 'End' : 'Live',
                          () => go(line.moves.length),
                          selected: cursor.value == null,
                        ),
                        _action(
                          context,
                          'Flip',
                          () => flip.value = !flip.value,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
        final analysis = SizedBox(
          height: stacked ? 340 : size + 70,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (focused)
                SizedBox(
                  height: 184,
                  child: EnginePanel(
                    fen: fen,
                    sideToMove: fen.split(' ').elementAtOrNull(1) ?? 'w',
                    headers: headers,
                    activePly: ply,
                    autoAnalysisAllowed: false,
                    toby: WhatTobyThinks(
                      target: target,
                      controller: panel,
                      compactPredictions: true,
                    ),
                    tobyHeaderLabel: TobyHeaderLabel(
                      target: target,
                      controller: panel,
                    ),
                    tobyTabSelected: tab,
                    unifiedAnalysis: true,
                    phoneLayout: stacked,
                  ),
                )
              else
                _action(context, 'Analyze with Stockfish & Toby', onFocus),
              const SizedBox(height: 8),
              Expanded(
                child: NotationLadderView(
                  game: line.game,
                  movesOnly: true,
                  keepParentScrollPosition: true,
                  phoneLayout: narrow,
                  activePointer: ply == 0 ? const [] : [ply - 1],
                  onJump:
                      (pointer) => go(pointer.isEmpty ? 0 : pointer.first + 1),
                  useFigurine: settings.useFigurine,
                  pieceAssets: settings.pieceAssets,
                  layoutModeController: layout,
                  onSwitchLayout:
                      () => unawaited(
                        ref
                            .read(boardSettingsProviderNew.notifier)
                            .toggleNotationInline(!settings.notationInline),
                      ),
                ),
              ),
            ],
          ),
        );
        return stacked
            ? Column(children: [board, analysis])
            : Row(
              children: [
                board,
                const SizedBox(width: gap),
                Expanded(child: analysis),
              ],
            );
      },
    );
  }
}

/// Main-line positions indexed by ply, including the starting position at 0.
class LiveLine {
  LiveLine(String? pgn, {String gameId = ''}) {
    try {
      final parsed = ChessGame.fromPgn(gameId, pgn ?? '');
      // Replay and engine requests follow the broadcast main line only.
      game = parsed.copyWith(
        mainline: [
          for (final move in parsed.mainline)
            move.variations == null
                ? move
                : move.copyWith(overrideVariations: true),
        ],
      );
    } catch (_) {
      // The board can still show the feed's FEN during a partial PGN update.
      game = ChessGame(
        gameId: gameId,
        startingFen: kInitialFEN,
        metadata: {},
        mainline: [],
      );
    }
  }

  late final ChessGame game;
  ChessLine get moves => game.mainline;
  Map<String, String> get headers => game.metadata.cast<String, String>();
  late final positions = [game.startingFen, for (final move in moves) move.fen];
  late final uci = [for (final move in moves) move.uci];

  /// Both players' remaining time after [ply] moves: what the PGN recorded,
  /// and the clocks of the [feed]'s row while its position is the one shown.
  TobyClockSnapshot? clocksAfter(
    int ply, {
    required bool whiteToMove,
    Map<String, dynamic>? feed,
  }) {
    int? millis(int? seconds) => seconds == null ? null : seconds * 1000;
    int? recorded(int index) =>
        index < 0
            ? null
            : millis(parsePgnClockToSeconds(moves[index].clockTime));
    return tobyPostMoveClocks(
      whiteToMove: whiteToMove,
      moverMs: recorded(ply - 1),
      opponentMs: recorded(ply - 2),
      publishedWhiteMs: millis(feed?['last_clock_white'] as int?),
      publishedBlackMs: millis(feed?['last_clock_black'] as int?),
    );
  }
}
