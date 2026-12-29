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
import 'package:chessever/desktop/widgets/desktop_endgame_board_overlay.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/engine_panel.dart';
import 'package:chessever/desktop/widgets/toby/what_toby_thinks.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show GameStatus;
import 'package:chessever/theme/app_theme.dart';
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
    final colors = context.chessColors;
    final feed =
        active
            ? ref.watch(liveGamesFeedProvider)
            : const AsyncLoading<List<_Row>>();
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
            events.any((e) => e['slug'] == focus.value)
                ? focus.value
                : events.firstOrNull?['slug'];
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: events.length + 1,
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
            final event = events[index - 1];
            final slug = event['slug'] as String;
            final games = (event['games'] as List).cast<_Row>();
            final game =
                games
                    .where((g) => g['id'] == selected.value[slug])
                    .firstOrNull ??
                games.firstOrNull;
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
                              'Live',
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
                  if (game != null) ...[
                    if (games.length > 1)
                      SizedBox(
                        height: 42,
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          itemCount: games.length,
                          itemBuilder: (context, i) {
                            final g = games[i];
                            return _action(
                              context,
                              '${g["board_nr"] ?? i + 1}. ${g["player_white"]} – ${g["player_black"]}',
                              () {
                                selected.value = {
                                  ...selected.value,
                                  slug: g['id'],
                                };
                                focus.value = slug;
                              },
                              selected: g == game,
                            );
                          },
                        ),
                      ),
                    _Game(
                      key: ValueKey(game['id']),
                      game: game,
                      focused: owner == slug,
                      onFocus: () => focus.value = slug,
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _Game extends HookConsumerWidget {
  const _Game({
    super.key,
    required this.game,
    required this.focused,
    required this.onFocus,
  });
  final _Row game;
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
    final line = useMemoized(() => LiveLine(pgn), [pgn]);
    final cursor = useState<int?>(null);
    final flip = useState(false);
    final ply = math.min(cursor.value ?? line.moves.length, line.moves.length);
    final fen =
        cursor.value == null && game['fen'] != null
            ? game['fen'] as String
            : line.positions[ply];
    final panel = useMemoized(TobyPanelController.new);
    useEffect(() => panel.dispose, [panel]);
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final colors = context.chessColors;
    final tab = ref.watch(tobyTabSelectedProvider);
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
      gameOver: false,
      variant: headers['Variant'],
      positionKey: fen,
      request: () {
        if (fen.split(' ').first != line.positions[ply].split(' ').first) {
          return null;
        }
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
          site: headers['Site'],
          event: headers['Event'],
        );
      },
    );
    Widget player(String side) {
      final seconds =
          cursor.value == null ? game['last_clock_$side'] as int? : null;
      final clock =
          seconds == null
              ? ''
              : '   ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, "0")}';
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
        final stacked = c.maxWidth < 640;
        final size = math.min(500.0, stacked ? c.maxWidth : c.maxWidth * .48);
        final board = SizedBox(
          width: size,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              player(flip.value ? 'white' : 'black'),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: DesktopEndgameBoard(
                  size: size,
                  fen: fen,
                  orientation: flip.value ? Side.black : Side.white,
                  status: GameStatus.ongoing,
                  settings: settings,
                  lastMove: ply > 0 ? Move.parse(line.uci[ply - 1]) : null,
                ),
              ),
              player(flip.value ? 'black' : 'white'),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  _action(context, '|‹', () => go(0)),
                  _action(context, '‹', () => go(ply - 1)),
                  _action(context, '›', () => go(ply + 1)),
                  _action(
                    context,
                    'Live',
                    () => go(line.moves.length),
                    selected: cursor.value == null,
                  ),
                  _action(context, 'Flip', () => flip.value = !flip.value),
                ],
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
              Text(
                'Notation',
                style: TextStyle(
                  color: colors.secondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  primary: false,
                  reverse: true,
                  child: Wrap(
                    children: [
                      if (line.moves.isEmpty)
                        Text(
                          remote.connectionState == ConnectionState.waiting
                              ? 'Loading moves…'
                              : 'Waiting for moves',
                          style: TextStyle(color: colors.secondary),
                        ),
                      for (var i = 0; i < line.moves.length; i++)
                        _action(
                          context,
                          line.moves[i],
                          () => go(i + 1),
                          selected: ply == i + 1,
                        ),
                    ],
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
                const SizedBox(width: 16),
                Expanded(child: analysis),
              ],
            );
      },
    );
  }
}

/// Main-line positions indexed by ply, including the starting position at 0.
class LiveLine {
  LiveLine(String? pgn) {
    try {
      final parsed = PgnGame.parsePgn(pgn ?? '');
      headers = parsed.headers;
      var position = PgnGame.startingPosition(headers);
      positions[0] = position.fen;
      for (final node in parsed.moves.mainline()) {
        final move = position.parseSan(node.san);
        if (move == null) break;
        final next = position.play(move);
        moves.add(
          position.turn == Side.white
              ? '${position.fullmoves}. ${node.san}'
              : node.san,
        );
        uci.add(move.uci);
        positions.add(next.fen);
        position = next;
      }
    } catch (_) {
      // A broadcast may be between writes. Keep its last readable ply.
    }
  }
  Map<String, String> headers = {};
  final positions = <String>[kInitialFEN];
  final moves = <String>[];
  final uci = <String>[];
}
