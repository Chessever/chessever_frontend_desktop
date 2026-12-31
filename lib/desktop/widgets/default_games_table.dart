import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/utils/library_multi_select.dart';
import 'package:chessever/desktop/widgets/adaptive_games_table.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/desktop/widgets/desktop_game_points.dart';
import 'package:chessever/desktop/widgets/new_tab_modifier.dart';
import 'package:chessever/desktop/widgets/table_display_value.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show openTournamentGameTab;
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/country_utils.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/desktop/widgets/live_indicator.dart';
import 'package:chessever/widgets/raster_country_flag.dart';

part 'phone_player_games.dart';

/// Shared desktop database-style games table.
///
/// This is the default games table for every desktop surface that renders a
/// table view of games. Hosts provide the already-filtered row set; this widget
/// owns the common columns, compact dark density, hover/selection decoration,
/// and sortable header behavior used by the player-profile Games tab.
class DefaultGamesTable extends ConsumerStatefulWidget {
  const DefaultGamesTable({
    super.key,
    required this.games,
    required this.controller,
    this.active = true,
    this.routeTitle,
    this.routeGamesContinuation,
    this.routeGames,
    this.selectedIds = const <String>{},
    this.selectionMode = false,
    this.onToggleSelection,
    this.onReplaceSelection,
    this.onOpenGame,
    this.onContext,
    this.footer,
    this.rowKeyPrefix = 'default-game-table',
    this.hiddenColumnIds = const <String>{},
    this.phoneMatchups = false,
  });

  final bool active;
  final List<GamesTourModel> games;
  final ScrollController controller;
  final String? routeTitle;
  final BoardTabGamesContinuation? routeGamesContinuation;
  final List<GamesTourModel>? routeGames;
  final bool selectionMode;
  final Set<String> selectedIds;
  final ValueChanged<String>? onToggleSelection;
  final ValueChanged<Set<String>>? onReplaceSelection;
  final void Function(GamesTourModel game, {required bool inNewTab})?
  onOpenGame;
  final Future<void> Function({
    required Offset globalPos,
    required GamesTourModel game,
  })?
  onContext;
  final Widget? footer;
  final String rowKeyPrefix;
  final Set<String> hiddenColumnIds;

  /// The profile opts in so phone rows share the same live data, selection,
  /// game-opening path and pagination as its sortable database table.
  final bool phoneMatchups;

  @override
  ConsumerState<DefaultGamesTable> createState() => _DefaultGamesTableState();
}

class _DefaultGamesTableState extends ConsumerState<DefaultGamesTable> {
  double get _rowHeight =>
      widget.phoneMatchups ? _PhonePlayerGameRow.extent(context) : 34;
  double get _headerHeight => widget.phoneMatchups ? 0 : 26;

  static const Map<String, double> _lazyColumnWidths = <String, double>{
    'number': 38,
    'white': 184,
    'whiteElo': 58,
    'black': 184,
    'blackElo': 58,
    'result': 54,
    'date': 98,
    'event': 250,
    'round': 106,
    'eco': 54,
    'opening': 270,
    'site': 170,
  };

  Map<String, double> get _scaledLazyColumnWidths {
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    if (scale == 1) return _lazyColumnWidths;
    return {
      for (final entry in _lazyColumnWidths.entries)
        entry.key: entry.value * scale,
    };
  }

  double get _lazyRowExtent =>
      12 + MediaQuery.textScalerOf(context).scale(_rowHeight - 12);

  late final FocusNode _focusNode;
  AdaptiveSortState? _sortState;
  String? _highlightedGameId;
  int? _selectionAnchorIndex;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode(debugLabel: 'default-games-table');
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  List<GamesTourModel> get _baseRows =>
      List<GamesTourModel>.of(widget.games, growable: false);

  List<GamesTourModel> _sortRows(List<GamesTourModel> source) {
    final rows = List<GamesTourModel>.of(source, growable: false);
    final sort = _sortState;
    if (sort == null) return rows;
    final String Function(GamesTourModel)? labelKey = switch (sort.field) {
      GamebaseSortField.event => defaultGameEventLabel,
      GamebaseSortField.site => defaultGameSite,
      _ => null,
    };
    if (labelKey != null) {
      // Derive each label once (O(n)) instead of twice per comparison.
      final keys = Map<GamesTourModel, String>.identity();
      for (final row in rows) {
        keys[row] = labelKey(row);
      }
      rows.sort((a, b) {
        final cmp = _compareText(keys[a], keys[b]);
        return sort.direction == GamebaseSortDirection.asc ? cmp : -cmp;
      });
      return rows;
    }
    rows.sort((a, b) {
      final cmp = _compareGamesForSort(a, b, sort.field);
      return sort.direction == GamebaseSortDirection.asc ? cmp : -cmp;
    });
    return rows;
  }

  int _compareGamesForSort(
    GamesTourModel a,
    GamesTourModel b,
    GamebaseSortField field,
  ) {
    switch (field) {
      case GamebaseSortField.id:
        return _compareText(a.gameId, b.gameId);
      case GamebaseSortField.date:
        return _compareDate(_gameDate(a), _gameDate(b));
      case GamebaseSortField.eco:
        return _compareText(a.eco, b.eco);
      case GamebaseSortField.opening:
      case GamebaseSortField.variation:
        return _compareText(a.openingName, b.openingName);
      case GamebaseSortField.event:
        return _compareText(defaultGameEventLabel(a), defaultGameEventLabel(b));
      case GamebaseSortField.site:
        return _compareText(defaultGameSite(a), defaultGameSite(b));
      case GamebaseSortField.whiteName:
        return _compareText(a.whitePlayer.name, b.whitePlayer.name);
      case GamebaseSortField.blackName:
        return _compareText(a.blackPlayer.name, b.blackPlayer.name);
      case GamebaseSortField.whiteTitle:
        return _compareText(a.whitePlayer.title, b.whitePlayer.title);
      case GamebaseSortField.blackTitle:
        return _compareText(a.blackPlayer.title, b.blackPlayer.title);
      case GamebaseSortField.whiteFideId:
        return _compareInt(a.whitePlayer.fideId, b.whitePlayer.fideId);
      case GamebaseSortField.blackFideId:
        return _compareInt(a.blackPlayer.fideId, b.blackPlayer.fideId);
      case GamebaseSortField.whiteElo:
        return _compareInt(a.whitePlayer.rating, b.whitePlayer.rating);
      case GamebaseSortField.blackElo:
        return _compareInt(a.blackPlayer.rating, b.blackPlayer.rating);
      case GamebaseSortField.whiteFed:
        return _compareText(
          _playerFederation(a.whitePlayer),
          _playerFederation(b.whitePlayer),
        );
      case GamebaseSortField.blackFed:
        return _compareText(
          _playerFederation(a.blackPlayer),
          _playerFederation(b.blackPlayer),
        );
      case GamebaseSortField.whitePlayerId:
        return _compareText(
          a.whitePlayer.gamebasePlayerId,
          b.whitePlayer.gamebasePlayerId,
        );
      case GamebaseSortField.blackPlayerId:
        return _compareText(
          a.blackPlayer.gamebasePlayerId,
          b.blackPlayer.gamebasePlayerId,
        );
      case GamebaseSortField.timeControl:
        return _compareText(a.timeControl, b.timeControl);
      case GamebaseSortField.result:
        return _compareText(
          defaultGameResultText(a.gameStatus),
          defaultGameResultText(b.gameStatus),
        );
      case GamebaseSortField.avgElo:
        return _compareInt(a.avgElo, b.avgElo);
    }
  }

  void _highlight(GamesTourModel game) {
    if (widget.active && !_focusNode.hasFocus) {
      _focusNode.requestFocus();
    }
    if (_highlightedGameId == game.gameId) return;
    setState(() => _highlightedGameId = game.gameId);
  }

  void _replaceSelectionRange(
    List<GamesTourModel> rows, {
    required int from,
    required int to,
  }) {
    final replaceSelection = widget.onReplaceSelection;
    if (!widget.selectionMode || replaceSelection == null || rows.isEmpty) {
      return;
    }
    replaceSelection(
      LibraryMultiSelect.range(
        rowIds: [for (final row in rows) row.gameId],
        from: from,
        to: to,
      ),
    );
  }

  KeyEventResult _handleKey(
    FocusNode node,
    KeyEvent event,
    List<GamesTourModel> rows,
    List<GamesTourModel> routeGames,
  ) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (rows.isEmpty) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final currentIndex = _currentHighlightedIndex(rows);
    int? nextIndex;
    if (key == LogicalKeyboardKey.arrowDown) {
      nextIndex = (currentIndex < 0 ? 0 : currentIndex + 1).clamp(
        0,
        rows.length - 1,
      );
    } else if (key == LogicalKeyboardKey.arrowUp) {
      nextIndex = (currentIndex < 0 ? 0 : currentIndex - 1).clamp(
        0,
        rows.length - 1,
      );
    } else if (key == LogicalKeyboardKey.pageDown) {
      nextIndex = (currentIndex < 0 ? 0 : currentIndex + _pageJump).clamp(
        0,
        rows.length - 1,
      );
    } else if (key == LogicalKeyboardKey.pageUp) {
      nextIndex = (currentIndex < 0 ? 0 : currentIndex - _pageJump).clamp(
        0,
        rows.length - 1,
      );
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      final index = currentIndex < 0 ? 0 : currentIndex;
      if (widget.phoneMatchups) {
        _activateMatchup(rows[index], rows, routeGames);
        return KeyEventResult.handled;
      }
      _highlight(rows[index]);
      _openGame(rows[index], inNewTab: false, routeGames: routeGames);
      return KeyEventResult.handled;
    } else {
      return KeyEventResult.ignored;
    }

    final index = nextIndex.toInt();
    if (HardwareKeyboard.instance.isShiftPressed && widget.selectionMode) {
      final anchor = (_selectionAnchorIndex ?? currentIndex).clamp(
        0,
        rows.length - 1,
      );
      _selectionAnchorIndex = anchor.toInt();
      _replaceSelectionRange(rows, from: _selectionAnchorIndex!, to: index);
    } else {
      _selectionAnchorIndex = index;
    }
    _highlight(rows[index]);
    _scrollIndexIntoView(index);
    return KeyEventResult.handled;
  }

  int _currentHighlightedIndex(List<GamesTourModel> rows) {
    final id = _highlightedGameId;
    if (id == null) return -1;
    return rows.indexWhere((game) => game.gameId == id);
  }

  int get _pageJump {
    if (!widget.controller.hasClients) return 10;
    final viewport = widget.controller.position.viewportDimension;
    if (!viewport.isFinite || viewport <= 0) return 10;
    return (viewport / _rowHeight).floor().clamp(
      widget.phoneMatchups ? 1 : 8,
      30,
    );
  }

  void _scrollIndexIntoView(int index) {
    if (!widget.controller.hasClients) return;
    final position = widget.controller.position;
    final rowTop = _headerHeight + (index * _rowHeight);
    final rowBottom = rowTop + _rowHeight;
    var target = position.pixels;
    if (rowTop < position.pixels) {
      target = rowTop;
    } else if (rowBottom > position.pixels + position.viewportDimension) {
      target = rowBottom - position.viewportDimension;
    } else {
      return;
    }
    widget.controller.animateTo(
      target.clamp(position.minScrollExtent, position.maxScrollExtent),
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOutCubic,
    );
  }

  void _selectRowInSelectionMode(
    GamesTourModel game,
    List<GamesTourModel> rows, {
    bool shiftPressed = false,
  }) {
    final index = rows.indexWhere((row) => row.gameId == game.gameId);
    if (index < 0) return;
    _highlight(game);
    if (shiftPressed && widget.onReplaceSelection != null) {
      final anchor = (_selectionAnchorIndex ?? _currentHighlightedIndex(rows));
      final safeAnchor = (anchor < 0 ? index : anchor).clamp(
        0,
        rows.length - 1,
      );
      _selectionAnchorIndex = safeAnchor.toInt();
      _replaceSelectionRange(rows, from: _selectionAnchorIndex!, to: index);
      return;
    }
    _selectionAnchorIndex = index;
    widget.onToggleSelection?.call(game.gameId);
  }

  List<GamesTourModel> _mergeLiveRows(List<GamesTourModel> rows) {
    if (!widget.active || !ref.watch(shouldStreamProvider)) return rows;

    final updatesById = <String, LiveGameUpdate>{};
    final batchKeys =
        liveBatchKeysForGames(
          games: rows,
          scopePrefix: '${widget.rowKeyPrefix}:${rows.length}',
        ).values.toSet();
    for (final batchKey in batchKeys) {
      final updates = ref.watch(
        gameUpdatesBatchStreamProvider(
          batchKey,
        ).select((async) => async.valueOrNull),
      );
      if (updates != null) {
        updatesById.addAll(updates);
      }
    }

    if (updatesById.isEmpty) return rows;
    return [
      for (final row in rows)
        _mergeDefaultTableLiveGame(row, updatesById[row.gameId]),
    ];
  }

  List<GamesTourModel> _mergeLiveRouteGames(
    List<GamesTourModel> routeGames,
    List<GamesTourModel> visibleRows,
  ) {
    if (routeGames.isEmpty) return routeGames;

    final visibleById = <String, GamesTourModel>{
      for (final row in visibleRows) row.gameId: row,
    };
    var changed = false;
    final merged = <GamesTourModel>[];
    for (final game in routeGames) {
      final visibleGame = visibleById[game.gameId];
      if (visibleGame == null) {
        merged.add(game);
        continue;
      }
      if (visibleGame != game) changed = true;
      merged.add(visibleGame);
    }
    return changed ? merged : routeGames;
  }

  void _openGame(
    GamesTourModel game, {
    required bool inNewTab,
    required List<GamesTourModel> routeGames,
  }) {
    final customOpen = widget.onOpenGame;
    if (customOpen != null) {
      customOpen(game, inNewTab: inNewTab);
      return;
    }
    unawaited(
      openTournamentGameTab(
        ref,
        game,
        defaultGameEventLabel(game),
        routeTitle: widget.routeTitle ?? defaultGameEventLabel(game),
        routeGames: routeGames,
        routeGamesContinuation: widget.routeGamesContinuation,
        focus: widget.active,
        reuseExisting: !inNewTab,
        replaceActive: !inNewTab,
        viewSource: ChessboardView.playerProfile,
      ),
    );
  }

  void _activateMatchup(
    GamesTourModel game,
    List<GamesTourModel> rows,
    List<GamesTourModel> routeGames,
  ) {
    if (widget.selectionMode) {
      _selectRowInSelectionMode(
        game,
        rows,
        shiftPressed: HardwareKeyboard.instance.isShiftPressed,
      );
      return;
    }
    _highlight(game);
    _openGame(
      game,
      inNewTab: isNewTabModifierPressed(),
      routeGames: routeGames,
    );
  }

  @override
  Widget build(BuildContext context) {
    final liveRows = _mergeLiveRows(_baseRows);
    final rows = _sortRows(liveRows);
    final routeGames = _mergeLiveRouteGames(
      widget.routeGames ?? widget.games,
      liveRows,
    );
    Widget focused(Widget child) => Focus(
      focusNode: _focusNode,
      autofocus: widget.active,
      canRequestFocus: widget.active,
      onKeyEvent: (node, event) => _handleKey(node, event, rows, routeGames),
      child: child,
    );
    if (widget.phoneMatchups) {
      return focused(
        CustomScrollView(
          key: PageStorageKey((
            widget.rowKeyPrefix,
            widget.routeGamesContinuation?.argument,
            widget.routeTitle,
          )),
          controller: widget.controller,
          slivers: [
            SliverFixedExtentList.builder(
              itemExtent: _rowHeight,
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final game = rows[index];
                final onContext = widget.onContext;
                return _PhonePlayerGameRow(
                  key: ValueKey('${widget.rowKeyPrefix}-${game.gameId}'),
                  game: game,
                  selectionMode: widget.selectionMode,
                  selected:
                      widget.selectionMode
                          ? widget.selectedIds.contains(game.gameId)
                          : _highlightedGameId == game.gameId,
                  onTap: () => _activateMatchup(game, rows, routeGames),
                  onContext:
                      onContext == null || widget.selectionMode
                          ? null
                          : (position) => unawaited(
                            onContext(globalPos: position, game: game),
                          ),
                );
              },
            ),
            if (widget.footer != null) SliverToBoxAdapter(child: widget.footer),
          ],
        ),
      );
    }
    return focused(
      AdaptiveGamesTable<GamesTourModel>(
        columns: _buildColumns(rows),
        rows: rows,
        scrollController: widget.controller,
        rowMinHeight: _rowHeight,
        headerHeight: _headerHeight,
        lazyRowExtent: _lazyRowExtent,
        lazyColumnWidths: _scaledLazyColumnWidths,
        minTableWidth: 1280,
        padding: const EdgeInsets.only(right: 6),
        sortState: _sortState,
        onSortChanged: (next) => setState(() => _sortState = next),
        rowDecorationBuilder: (game, hovered) {
          if (widget.selectedIds.contains(game.gameId) ||
              _highlightedGameId == game.gameId) {
            return BoxDecoration(
              color: context.chessColors.accent.withValues(alpha: 0.16),
              border: Border(
                left: BorderSide(color: context.chessColors.accent, width: 2),
                bottom: BorderSide(
                  color: context.chessColors.divider,
                  width: 0.5,
                ),
              ),
            );
          }
          if (hovered) {
            return BoxDecoration(
              color: context.chessColors.hover,
              border: Border(
                bottom: BorderSide(
                  color: context.chessColors.divider,
                  width: 0.5,
                ),
              ),
            );
          }
          return null;
        },
        rowKeyBuilder:
            (game) => ValueKey('${widget.rowKeyPrefix}-${game.gameId}'),
        onRowTap: (game, {required bool inNewTab, required bool shiftPressed}) {
          if (widget.selectionMode) {
            _selectRowInSelectionMode(game, rows, shiftPressed: shiftPressed);
            return;
          }
          // A plain single click only selects/highlights the row so accidental
          // clicks never replace the active board. Cmd/Ctrl-click deliberately
          // follows the desktop new-tab convention.
          _highlight(game);
          if (inNewTab) {
            _openGame(game, inNewTab: true, routeGames: routeGames);
          }
        },
        onRowDoubleTap: (game, {required bool inNewTab}) {
          if (widget.selectionMode) {
            _selectRowInSelectionMode(game, rows);
            return;
          }
          _highlight(game);
          _openGame(game, inNewTab: inNewTab, routeGames: routeGames);
        },
        onRowSecondaryTap:
            widget.onContext == null
                ? null
                : (game, position) => unawaited(
                  widget.onContext!(globalPos: position, game: game),
                ),
        footer: widget.footer,
      ),
    );
  }

  List<AdaptiveColumn<GamesTourModel>> _buildColumns(
    List<GamesTourModel> rows,
  ) {
    final rowNumberById = <String, int>{};
    for (var i = 0; i < rows.length; i++) {
      rowNumberById.putIfAbsent(rows[i].gameId, () => i + 1);
    }
    final columns = [
      AdaptiveColumn<GamesTourModel>(
        id: 'number',
        label: '#',
        minWidth: 20,
        headerAlignment: Alignment.centerRight,
        cellAlignment: Alignment.centerRight,
        cellBuilder:
            (_, game) =>
                _DefaultGamesNumberCell(value: rowNumberById[game.gameId]),
      ),
      AdaptiveColumn<GamesTourModel>(
        id: 'white',
        label: 'WHITE',
        sortField: GamebaseSortField.whiteName,
        cellBuilder:
            (_, game) => _DefaultGamesPlayerCell(player: game.whitePlayer),
      ),
      AdaptiveColumn<GamesTourModel>(
        id: 'whiteElo',
        label: 'ELO W',
        sortField: GamebaseSortField.whiteElo,
        headerAlignment: Alignment.centerRight,
        cellAlignment: Alignment.centerRight,
        cellBuilder:
            (_, game) => _DefaultGamesNumberCell(
              value:
                  game.whitePlayer.rating > 0 ? game.whitePlayer.rating : null,
            ),
      ),
      AdaptiveColumn<GamesTourModel>(
        id: 'black',
        label: 'BLACK',
        sortField: GamebaseSortField.blackName,
        cellBuilder:
            (_, game) => _DefaultGamesPlayerCell(player: game.blackPlayer),
      ),
      AdaptiveColumn<GamesTourModel>(
        id: 'blackElo',
        label: 'ELO B',
        sortField: GamebaseSortField.blackElo,
        headerAlignment: Alignment.centerRight,
        cellAlignment: Alignment.centerRight,
        cellBuilder:
            (_, game) => _DefaultGamesNumberCell(
              value:
                  game.blackPlayer.rating > 0 ? game.blackPlayer.rating : null,
            ),
      ),
      AdaptiveColumn<GamesTourModel>(
        id: 'result',
        label: 'RES',
        sortField: GamebaseSortField.result,
        headerAlignment: Alignment.center,
        cellAlignment: Alignment.center,
        cellBuilder:
            (_, game) => _DefaultGamesResultCell(
              result: defaultGameResultText(game.gameStatus),
            ),
      ),
      AdaptiveColumn<GamesTourModel>(
        id: 'date',
        label: 'DATE',
        sortField: GamebaseSortField.date,
        headerAlignment: Alignment.centerRight,
        cellAlignment: Alignment.centerRight,
        cellBuilder:
            (_, game) => _DefaultGamesTextCell(
              value: defaultGameDateLabel(game),
              color: context.chessColors.secondary,
              maxWidth: 88,
              align: TextAlign.right,
            ),
      ),
      AdaptiveColumn<GamesTourModel>(
        id: 'event',
        label: 'EVENT',
        sortField: GamebaseSortField.event,
        cellBuilder:
            (_, game) => _DefaultGamesTextCell(
              value: defaultGameEventLabel(game),
              color: context.chessColors.foreground,
              maxWidth: 240,
            ),
      ),
      AdaptiveColumn<GamesTourModel>(
        id: 'round',
        label: 'ROUND',
        cellBuilder:
            (_, game) => _DefaultGamesTextCell(
              value: defaultGameRoundLabel(game),
              color: context.chessColors.secondary,
              maxWidth: 96,
            ),
      ),
      AdaptiveColumn<GamesTourModel>(
        id: 'eco',
        label: 'ECO',
        sortField: GamebaseSortField.eco,
        cellBuilder:
            (_, game) => _DefaultGamesTextCell(
              value: game.eco ?? '',
              color: context.chessColors.secondary,
              maxWidth: 44,
            ),
      ),
      AdaptiveColumn<GamesTourModel>(
        id: 'opening',
        label: 'OPENING',
        sortField: GamebaseSortField.opening,
        cellBuilder:
            (_, game) => _DefaultGamesTextCell(
              value: game.openingName ?? '',
              color: context.chessColors.secondary,
              maxWidth: 260,
            ),
      ),
      AdaptiveColumn<GamesTourModel>(
        id: 'site',
        label: 'SITE',
        sortField: GamebaseSortField.site,
        cellBuilder:
            (_, game) => _DefaultGamesTextCell(
              value: defaultGameSite(game),
              color: context.chessColors.secondary,
              maxWidth: 160,
            ),
      ),
    ];
    final hiddenColumnIds = widget.hiddenColumnIds;
    if (hiddenColumnIds.isEmpty) return columns;
    return [
      for (final column in columns)
        if (!hiddenColumnIds.contains(column.id)) column,
    ];
  }
}

GamesTourModel _mergeDefaultTableLiveGame(
  GamesTourModel game,
  LiveGameUpdate? update,
) {
  if (update == null) return game;
  return mergeLiveGameUpdateWithBase(baseGame: game, update: update);
}

class _DefaultGamesTextCell extends StatelessWidget {
  const _DefaultGamesTextCell({
    required this.value,
    required this.color,
    required this.maxWidth,
    this.align = TextAlign.left,
  });

  final String value;
  final Color color;
  final double maxWidth;
  final TextAlign align;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Text(
        defaultGameTableDisplayValue(value),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: align,
        style: TextStyle(color: color, fontSize: 11.5, height: 1.1),
      ),
    );
  }
}

class _DefaultGamesNumberCell extends StatelessWidget {
  const _DefaultGamesNumberCell({required this.value});

  final int? value;

  @override
  Widget build(BuildContext context) {
    return Text(
      (value == null || value! <= 0) ? '' : value.toString(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.right,
      style: TextStyle(
        color: context.chessColors.secondary,
        fontSize: 11.5,
        height: 1.1,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
  }
}

class _DefaultGamesResultCell extends StatelessWidget {
  const _DefaultGamesResultCell({required this.result});

  final String result;

  @override
  Widget build(BuildContext context) {
    final text = defaultGameTableDisplayValue(result);
    if (text.isEmpty) return const SizedBox.shrink();
    return Container(
      constraints: const BoxConstraints(minWidth: 34),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: context.chessColors.divider),
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          height: 1,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _DefaultGamesPlayerCell extends StatelessWidget {
  const _DefaultGamesPlayerCell({required this.player});

  final PlayerCard player;

  @override
  Widget build(BuildContext context) {
    final flagFederation = defaultGamePlayerFlagFederation(player);
    final title = player.title.trim();
    // The FIDE spelling when Gamebase sent one ([PlayerCard.displayName]).
    final playerName = defaultGamePlayerName(player.displayName);
    if (playerName.isEmpty) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 170),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (flagFederation != null) ...[
            FederationFlag(
              federation: flagFederation,
              height: 14,
              width: 20,
              borderRadius: BorderRadius.circular(2),
            ),
            const SizedBox(width: 6),
          ],
          if (title.isNotEmpty) ...[
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.accent,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                height: 1.1,
              ),
            ),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              playerName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                height: 1.1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

DateTime? _gameDate(GamesTourModel game) => game.bucketDate;

String defaultGameEventLabel(GamesTourModel game) {
  return _resolveDefaultGameEventName(
        metadataEvent: game.eventName ?? game.tourName,
        tourSlug: game.tourSlug,
        tourId: game.tourId,
      ) ??
      '';
}

String defaultGameSite(GamesTourModel game) {
  if (game.isOnline) return 'Online';
  final slug = game.tourSlug?.trim() ?? '';
  if (defaultGameTableDisplayValue(slug).isEmpty) return '';
  return _humanizeDefaultGameSlug(slug);
}

/// `Surname, I.` by the shared desktop rules ([desktopCompactPlayerNameParts]):
/// FIDE's "Gukesh D" reads "Gukesh, D.", never "D, G.". A name with no comma
/// and no single surname ("Sam Shankland") is shown as written.
String defaultGamePlayerName(String rawName) {
  return desktopCompactPlayerNameParts(rawName).displayLabel;
}

String defaultGameRoundLabel(GamesTourModel game) {
  final candidates = <String?>[game.roundSlug, game.roundId];
  for (final candidate in candidates) {
    final value = defaultGameTableDisplayValue(candidate);
    if (value.isEmpty || _looksLikeEcoCode(value)) continue;
    return value;
  }
  return '';
}

/// Normalizes unavailable metadata at the compact desktop-table boundary.
///
/// Stored PGN values remain untouched; only their table presentation is
/// blanked. This keeps real values while preventing parser/storage sentinels
/// from becoming visible data.
String defaultGameTableDisplayValue(Object? raw) {
  return desktopTableDisplayValue(raw);
}

// Compiled once: these run per row inside sort comparators and cell builds.
final RegExp _ecoCodePattern = RegExp(r'^[A-E][0-9]{2}$', caseSensitive: false);
final RegExp _uuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  caseSensitive: false,
);
final RegExp _hex24Pattern = RegExp(r'^[0-9a-f]{24}$', caseSensitive: false);
final RegExp _hexIdPattern = RegExp(r'^[0-9a-f]{12,64}$', caseSensitive: false);
final RegExp _slugSeparatorPattern = RegExp(r'[-_]+');

bool _looksLikeEcoCode(String value) {
  return _ecoCodePattern.hasMatch(value.trim());
}

String? _resolveDefaultGameEventName({
  required String? metadataEvent,
  required String? tourSlug,
  required String? tourId,
}) {
  final fromMetadata = metadataEvent?.trim() ?? '';
  if (_isReadableDefaultGameEventName(fromMetadata)) return fromMetadata;

  final fromSlug = tourSlug?.trim() ?? '';
  if (_isReadableDefaultGameEventName(fromSlug)) {
    return _humanizeDefaultGameSlug(fromSlug);
  }

  final fromId = tourId?.trim() ?? '';
  if (_isReadableDefaultGameEventName(fromId)) return fromId;
  return null;
}

bool _isReadableDefaultGameEventName(String value) {
  final displayValue = defaultGameTableDisplayValue(value);
  if (displayValue.isEmpty) return false;
  final lower = displayValue.toLowerCase();
  if (lower == 'library' ||
      lower == 'gamebase' ||
      lower == 'opening_explorer' ||
      lower == 'import_preview' ||
      lower == 'event') {
    return false;
  }
  return !_looksLikeOpaqueDefaultGameEventId(value);
}

bool _looksLikeOpaqueDefaultGameEventId(String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) return false;
  if (_uuidPattern.hasMatch(text)) return true;
  if (_hex24Pattern.hasMatch(text)) return true;
  return _hexIdPattern.hasMatch(text);
}

String _humanizeDefaultGameSlug(String value) {
  if (!value.contains('-') && !value.contains('_')) return value;
  final words =
      value.split(_slugSeparatorPattern).where((s) => s.isNotEmpty).toList();
  if (words.isEmpty) return value;
  return words
      .map((word) {
        final lower = word.toLowerCase();
        return '${lower[0].toUpperCase()}${lower.substring(1)}';
      })
      .join(' ');
}

String defaultGameDateLabel(GamesTourModel game) {
  final date = _gameDate(game);
  if (date == null) return '';
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

String defaultGameResultText(GameStatus status) {
  switch (status) {
    case GameStatus.whiteWins:
      return '1-0';
    case GameStatus.blackWins:
      return '0-1';
    case GameStatus.draw:
      return '½-½';
    case GameStatus.bothLost:
      return '0-0';
    case GameStatus.ongoing:
      return '';
    case GameStatus.unknown:
      return '';
  }
}

String _playerFederation(PlayerCard player) {
  final fed = player.federation.trim();
  if (fed.isNotEmpty) return fed;
  return player.countryCode.trim();
}

/// Federation value that can render in a compact default-games-table row.
///
/// The table needs to decide whether to reserve the flag slot before building
/// it. Keep FID/FIDE raw so [FederationFlag] can render its bundled FIDE mark;
/// resolve normal country values up front so an unresolvable marker does not
/// leave an empty flag-and-gap reservation ahead of the player name.
String? defaultGamePlayerFlagFederation(PlayerCard player) {
  final federation = _playerFederation(player).trim();
  if (federation.isEmpty) return null;

  final normalized = federation.toUpperCase();
  if (CountryUtils.isWithoutCountry(normalized)) return normalized;
  if (normalized == '?' || normalized == 'UNKNOWN') return null;

  String? iso2;
  if (normalized.length == 2) {
    iso2 = normalized;
  } else if (normalized.length == 3) {
    iso2 = CountryUtils.toIso2Code(normalized);
  } else {
    final manual = CountryUtils.countryNameToIso2(federation);
    iso2 = manual.isNotEmpty ? manual : CountryUtils.getCountryCode(federation);
  }

  if (iso2 == null || iso2.length != 2) return null;
  if (!RasterCountryFlag.exists(iso2)) return null;

  // Retain the source value instead of returning [iso2]. FederationFlag has
  // specific handling for England, Scotland, and Wales that would otherwise
  // be flattened to the UK flag.
  return federation;
}

int _compareText(String? a, String? b) =>
    (a ?? '').toLowerCase().compareTo((b ?? '').toLowerCase());

int _compareInt(int? a, int? b) => (a ?? -1).compareTo(b ?? -1);

int _compareDate(DateTime? a, DateTime? b) {
  final av = a?.millisecondsSinceEpoch ?? -1;
  final bv = b?.millisecondsSinceEpoch ?? -1;
  return av.compareTo(bv);
}
