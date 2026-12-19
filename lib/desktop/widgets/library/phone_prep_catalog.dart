part of 'local_chess_files_view.dart';

/// Supplied only by a phone Prepare workspace. The whole source action and
/// the actions on individual games deliberately have different scopes.
class PhonePrepToolbar {
  const PhonePrepToolbar({
    required this.label,
    this.event,
    this.clearEvent,
    required this.online,
    required this.chooseSource,
    required this.openDatabase,
  });
  final String label;
  final String? event;
  final VoidCallback? clearEvent;
  final bool online;
  final VoidCallback chooseSource;
  final VoidCallback openDatabase;
}

class _PhonePrepCatalog extends ConsumerStatefulWidget {
  const _PhonePrepCatalog({
    required this.toolbar,
    required this.database,
    required this.games,
    required this.query,
    required this.search,
    required this.filter,
    required this.onFilter,
    required this.sort,
    required this.onSort,
    required this.onRefresh,
    required this.onSelectPath,
    required this.onPaste,
    required this.onSaveDatabase,
    required this.tree,
  });
  final PhonePrepToolbar toolbar;
  final LocalChessFileNode database;
  final List<LocalChessGame> games;
  final ValueNotifier<String> query;
  final TextEditingController search;
  final LocalChessGameFilter filter;
  final ValueChanged<LocalChessGameFilter> onFilter;
  final _LocalGamesSortConfig sort;
  final ValueChanged<_LocalGamesSortConfig> onSort;
  final Future<void> Function()? onRefresh;
  final ValueChanged<String> onSelectPath;
  final VoidCallback onPaste;
  final VoidCallback onSaveDatabase;
  final PlayerOpeningTreeIndex? tree;

  @override
  ConsumerState<_PhonePrepCatalog> createState() => _PhonePrepCatalogState();
}

// A pool game is not a tournament, even if the server fills in Event.
final _prepPool = RegExp(
  r"^(?:(?:rated|casual|unrated)\s.*\b(?:game|https?://\S+)|live chess|let'?s play!?|daily chess|online chess)$",
  caseSensitive: false,
);

String? phonePrepEventName(LocalChessGame game) {
  final md = game.game.metadata;
  final name = desktopTableDisplayValue(_meta(md, 'BroadcastName'));
  if (name.isNotEmpty) return name;
  final event = desktopTableDisplayValue(_meta(md, 'Event'));
  return event.isEmpty || _prepPool.hasMatch(event) ? null : event;
}

class _PrepSection {
  _PrepSection(this.title);
  final String? title;
  final games = <LocalChessGame>[];
}

/// Build section descriptors from headers alone. PGN data is read only by
/// visible board cards or after a user action on a specific game.
List<_PrepSection> _prepSections(List<LocalChessGame> games, bool groupEvents) {
  if (!groupEvents) return [_PrepSection(null)..games.addAll(games)];
  final sections = <_PrepSection>[];
  final tournaments = <String, _PrepSection>{};
  for (final game in games) {
    final event = phonePrepEventName(game);
    if (event == null) {
      if (sections.isEmpty || sections.last.title != null) {
        sections.add(_PrepSection(null));
      }
      sections.last.games.add(game);
    } else {
      final section = tournaments.putIfAbsent(event.toLowerCase(), () {
        final next = _PrepSection(event);
        sections.add(next);
        return next;
      });
      section.games.add(game);
    }
  }
  return sections;
}

class _PhonePrepCatalogState extends ConsumerState<_PhonePrepCatalog> {
  final _scroll = ScrollController();
  final _folded = <String>{};
  final _picked = <LocalChessGame>{};
  bool _searching = false;
  bool _selecting = false;
  late List<_PrepSection> _sections;
  late List<LocalChessGame> _visible;
  final _rows = <({int index, _PrepSection? header, bool pair})>[];
  int _columns = 0;

  // Explicit sort orders such as file order or player name only make
  // sense as a flat list. Event grouping would scramble the result.
  bool get _groupEvents =>
      !widget.toolbar.online &&
      (widget.sort.key == _LocalGamesSortKey.date ||
          widget.sort.key == _LocalGamesSortKey.event);

  @override
  void initState() {
    super.initState();
    _sections = _prepSections(widget.games, _groupEvents);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_PhonePrepCatalog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.games, oldWidget.games) ||
        widget.toolbar.online != oldWidget.toolbar.online) {
      _sections = _prepSections(widget.games, _groupEvents);
      _folded.clear();
      _picked.clear();
      _selecting = false;
      _columns = 0;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  // Only one lazy list, even when an account has thousands of events.
  // Opening a board and swiping between games follows this exact order.
  void _arrange(int columns) {
    if (_columns == columns) return;
    _columns = columns;
    _rows.clear();
    _visible = [];
    for (final section in _sections) {
      final title = section.title;
      if (title != null) {
        _rows.add((index: -1, header: section, pair: false));
        if (_folded.contains(title)) continue;
      }
      for (var i = 0; i < section.games.length; i += columns) {
        _rows.add((
          index: _visible.length + i,
          header: null,
          pair: i + 1 < section.games.length,
        ));
      }
      _visible.addAll(section.games);
    }
  }

  void _open(int index) {
    final game = _visible[index];
    if (_selecting) {
      setState(() {
        if (!_picked.remove(game)) _picked.add(game);
      });
      return;
    }
    final source = LocalBoardGamesSource.catalog(_visible)
      ..rememberSelection(game.id, index);
    _openLocalGame(
      ref,
      context,
      game,
      sourceLabel: widget.database.name,
      databaseGames: _visible,
      boardSource: source,
      localOpeningTreeIndex: widget.tree,
      onRefresh: widget.onRefresh,
    );
  }

  void _endSelection() => setState(() {
    _picked.clear();
    _selecting = false;
  });

  Future<void> _save(List<LocalChessGame> games) async {
    try {
      final parsed = [
        for (final game in games) ChessGame.fromPgn(game.id, game.rawPgn),
      ];
      final result = await showLibrarySaveToFolderDialog(
        context: context,
        ref: ref,
        games: parsed,
        sourceLabel: widget.toolbar.label,
      );
      if (!mounted || result == null || !result.didSave) return;
      if (_selecting) _endSelection();
      showDesktopToast(context, result.toToastMessage());
    } catch (_) {
      if (mounted) {
        showDesktopToast(
          context,
          'Could not read the selected games. Refresh the source and try again.',
          error: true,
        );
      }
    }
  }

  void _delete(List<LocalChessGame> games) => unawaited(
    _deleteLocalGames(
      context,
      ref,
      target: widget.database,
      gamesToDelete: games,
      onRefresh: widget.onRefresh,
      onSelectPath: widget.onSelectPath,
      clearSelection: _endSelection,
    ),
  );

  void _gameMenu(int index) {
    if (_selecting) return _open(index);
    final game = _visible[index];
    showPhoneEventSheet(context, [
      PhoneEventAction(
        label: 'Open game',
        icon: FIcons.externalLink,
        onPress: () {
          if (mounted &&
              index < _visible.length &&
              identical(_visible[index], game)) {
            _open(index);
          }
        },
      ),
      PhoneEventAction(
        label: 'Game info',
        icon: FIcons.info,
        onPress: () => showLocalGameInfoDialog(context, game),
      ),
      PhoneEventAction(
        label: 'Save to Library',
        icon: FIcons.library,
        onPress: () => _save([game]),
      ),
      PhoneEventAction(
        label: 'Select games',
        icon: FIcons.listChecks,
        onPress:
            () => setState(() {
              _selecting = true;
              _picked.add(game);
            }),
      ),
      PhoneEventAction(
        label: 'Copy PGN',
        icon: FIcons.copy,
        onPress: () => _copyLocalGames(context, [game]),
      ),
      PhoneEventAction(
        label: 'Delete game',
        icon: FIcons.trash2,
        onPress: () => _delete([game]),
      ),
    ]);
  }

  String _sortLabel(_LocalGamesSortKey key) {
    final label =
        key == _LocalGamesSortKey.originalOrder
            ? 'File order'
            : _localColumnLabel(key);
    if (widget.sort.key != key) return label;
    return widget.sort.dir == _LocalGamesSortDir.asc ? '$label ↑' : '$label ↓';
  }

  void _sortMenu() => showPhoneEventSheet(context, [
    for (final key in _LocalGamesSortKey.values)
      PhoneEventAction(
        label: _sortLabel(key),
        selected: widget.sort.key == key,
        onPress:
            () => widget.onSort(
              _LocalGamesSortConfig(
                key,
                key == widget.sort.key &&
                        widget.sort.dir == _LocalGamesSortDir.asc
                    ? _LocalGamesSortDir.desc
                    : _LocalGamesSortDir.asc,
              ),
            ),
      ),
  ]);

  void _menu() {
    final headings = _sections.map((s) => s.title).whereType<String>();
    showPhoneEventSheet(context, [
      if (widget.games.isNotEmpty)
        PhoneEventAction(
          label: 'Select games',
          icon: FIcons.listChecks,
          onPress: () => setState(() => _selecting = true),
        ),
      if (headings.isNotEmpty)
        PhoneEventAction(
          label: _folded.isEmpty ? 'Collapse all events' : 'Expand all events',
          icon: _folded.isEmpty ? FIcons.chevronsUp : FIcons.chevronsDown,
          onPress:
              () => setState(() {
                if (_folded.isEmpty) {
                  _folded.addAll(headings);
                } else {
                  _folded.clear();
                }
                _columns = 0;
              }),
        ),
      PhoneEventAction(
        label: 'Sort games',
        icon: FIcons.arrowDownUp,
        onPress: _sortMenu,
      ),
      PhoneEventAction(
        label: 'Open database',
        icon: FIcons.externalLink,
        onPress: widget.toolbar.openDatabase,
      ),
      PhoneEventAction(
        label: 'Save entire database to cloud',
        icon: FIcons.cloudUpload,
        onPress: widget.onSaveDatabase,
      ),
      PhoneEventAction(
        label: 'Paste games',
        icon: FIcons.clipboardPaste,
        onPress: widget.onPaste,
      ),
      if (widget.onRefresh case final refresh?)
        PhoneEventAction(
          label: 'Refresh games',
          icon: FIcons.refreshCw,
          onPress: refresh,
        ),
    ]);
  }

  Future<void> _filters() async {
    final next = await showDesktopGameFilterDialog(
      context: context,
      currentFilter: widget.filter.base,
      showFormatFilter: true,
    );
    if (next != null && mounted) {
      widget.onFilter(widget.filter.applyingDialog(next));
    }
  }

  void _closeSearch() {
    widget.search.clear();
    widget.query.value = '';
    setState(() => _searching = false);
  }

  Widget _selectionBar() {
    final picked = _picked.toList();
    return Row(
      children: [
        PhoneEventButton(
          label: 'Done',
          icon: const Icon(FIcons.x),
          onPress: _endSelection,
        ),
        Expanded(
          child: Text(
            '${picked.length} selected',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: context.chessColors.foreground,
            ),
          ),
        ),
        if (picked.isNotEmpty) ...[
          PhoneEventButton(
            label: 'Save selected games',
            icon: const Icon(FIcons.library),
            onPress: () => _save(picked),
          ),
          PhoneEventButton(
            label: 'Copy selected games',
            icon: const Icon(FIcons.copy),
            onPress: () => _copyLocalGames(context, picked),
          ),
          PhoneEventButton(
            label: 'Delete selected games',
            icon: const Icon(FIcons.trash2),
            onPress: () => _delete(picked),
          ),
        ],
      ],
    );
  }

  Widget _toolbar() {
    if (_selecting) return _selectionBar();
    final count = widget.filter.activeFilterCount;
    return Row(
      children: [
        if (_searching) ...[
          PhoneEventButton(
            label: 'Close search',
            icon: const Icon(FIcons.chevronLeft),
            onPress: _closeSearch,
          ),
          Expanded(
            child: DesktopSearchField(
              autofocus: true,
              controller: widget.search,
              hintText: 'Search games',
              onChanged: (q) => widget.query.value = q,
              onDismissEmpty: _closeSearch,
            ),
          ),
        ] else ...[
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                widget.toolbar.event ??
                    '${widget.games.length} ${widget.games.length == 1 ? 'game' : 'games'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
          ),
          if (widget.toolbar.event != null)
            PhoneEventButton(
              label: 'Show all events',
              icon: const Icon(FIcons.x),
              onPress: widget.toolbar.clearEvent!,
            ),
        ],
        const PhoneGameViewButton(),
        PhoneEventButton(
          label: 'Filter games',
          icon: Stack(
            clipBehavior: Clip.none,
            children: [
              const Icon(FIcons.slidersHorizontal),
              if (count > 0)
                Positioned(
                  right: -10,
                  top: -8,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: context.chessColors.accent,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Text(
                        '$count',
                        style: TextStyle(
                          fontSize: 10,
                          color: context.chessColors.background,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          onPress: _filters,
        ),
        if (count > 0)
          PhoneEventButton(
            label: 'Clear filters',
            icon: const Icon(FIcons.x),
            onPress: () => widget.onFilter(LocalChessGameFilter.empty),
          ),
        if (!_searching)
          PhoneEventButton(
            label: 'Game list actions',
            icon: const Icon(FIcons.ellipsisVertical),
            onPress: _menu,
          ),
      ],
    );
  }

  Widget _heading(_PrepSection section) {
    final title = section.title!;
    final folded = _folded.contains(title);
    return DesktopTappable(
      onPress:
          () => setState(() {
            if (!_folded.remove(title)) _folded.add(title);
            _columns = 0;
          }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: context.chessColors.foreground,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${section.games.length}',
              style: TextStyle(color: context.chessColors.secondary),
            ),
            const SizedBox(width: 8),
            Icon(
              folded ? FIcons.chevronDown : FIcons.chevronUp,
              color: context.chessColors.secondary,
              size: 16,
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(int i, GamesListViewMode mode) {
    final game = _visible[i];
    final card = _PrepGameTile(
      key: ObjectKey(game),
      game: game,
      mode: mode,
      sourceLabel: widget.toolbar.label,
      onOpen: () => _open(i),
      onMore: () => _gameMenu(i),
    );
    if (!_selecting) return card;
    return Stack(
      children: [
        card,
        Positioned(
          right: 7,
          top: 7,
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: context.chessColors.background,
                border: Border.all(color: context.chessColors.foreground),
              ),
              child: Icon(
                FIcons.check,
                color:
                    _picked.contains(game)
                        ? context.chessColors.accent
                        : Colors.transparent,
                size: 16,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _list(
    BuildContext context,
    BoxConstraints constraints,
    GamesListViewMode mode,
  ) {
    final available = constraints.maxWidth - 24;
    final cols = PhoneCardMetrics.columnsFor(mode, available);
    final metrics = PhoneCardMetrics.fit(
      available: available,
      screenHeight: MediaQuery.sizeOf(context).height,
      layout: mode.phoneLayout,
      columns: cols,
    );
    _arrange(cols);
    return PhoneTournamentCards(
      child: ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 86),
        itemCount: _rows.length,
        itemBuilder: (context, rowIndex) {
          final row = _rows[rowIndex];
          final header = row.header;
          final first = row.index;
          final hasSecond = row.pair;
          Widget child;
          if (header != null) {
            child = _heading(header);
          } else if (cols > 1) {
            child = PhonePreviewGrid(
              child: SizedBox(
                height: metrics.height,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(width: metrics.width, child: _tile(first, mode)),
                    const SizedBox(width: PhoneCardMetrics.gap),
                    SizedBox(
                      width: metrics.width,
                      child: hasSecond ? _tile(first + 1, mode) : null,
                    ),
                  ],
                ),
              ),
            );
          } else if (mode == GamesListViewMode.gamesCard) {
            child = _tile(first, mode);
          } else {
            child = Center(
              child: SizedBox(
                width: metrics.width,
                height: metrics.height,
                child: _tile(first, mode),
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: child,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(gamesListViewModeProvider);
    return PhoneScrollScope(
      enabled: true,
      page: widget.database.path,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: _toolbar(),
          ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (widget.games.isEmpty)
                  Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'No matching games',
                            style: TextStyle(
                              color: context.chessColors.foreground,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (widget.query.value.isNotEmpty ||
                              widget.filter.hasActiveFilters)
                            DesktopTappable(
                              onPress: () {
                                _closeSearch();
                                widget.onFilter(LocalChessGameFilter.empty);
                              },
                              child: Padding(
                                padding: EdgeInsets.all(12),
                                child: Text(
                                  'Clear search and filters',
                                  style: TextStyle(
                                    color: context.chessColors.accent,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  )
                else
                  LayoutBuilder(
                    builder:
                        (context, constraints) =>
                            _list(context, constraints, mode),
                  ),
                if (!_selecting && !_searching)
                  Positioned(
                    bottom: 16,
                    right: 16,
                    child: PhoneFloatingActions(
                      child: PhoneGlassButton(
                        label: 'Search games',
                        onPress: () => setState(() => _searching = true),
                        disc: 52,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PrepGameTile extends HookWidget {
  const _PrepGameTile({
    super.key,
    required this.game,
    required this.mode,
    required this.sourceLabel,
    required this.onOpen,
    required this.onMore,
  });
  final LocalChessGame game;
  final GamesListViewMode mode;
  final String sourceLabel;
  final VoidCallback onOpen;
  final VoidCallback onMore;
  @override
  Widget build(BuildContext context) {
    final boards = mode != GamesListViewMode.gamesCard;
    final board = useMemoized(() {
      if (!boards) return null;
      try {
        return GameCardData.fromChessGame(
          ChessGame.fromPgn(game.id, game.rawPgn),
        );
      } catch (_) {
        return null;
      }
    }, [game, boards]);
    if (board != null) {
      return DesktopGameCard(
        data: board,
        layout: mode.phoneLayout,
        onTap: onOpen,
        onContextMenu: (_) => onMore(),
        allowStockfishFallback: false,
      );
    }
    if (boards) {
      return Center(
        child: DesktopTappable(
          onPress: onOpen,
          child: Text(game.title, maxLines: 3, overflow: TextOverflow.ellipsis),
        ),
      );
    }
    return PhoneLibraryGameCard(
      game: chessGameToImportedGamesTourModel(
        game.game,
      ).copyWith(timeControl: _meta(game.game.metadata, 'TimeControl')),
      eventName: phonePrepEventName(game) ?? sourceLabel,
      onTap: onOpen,
      onMore: onMore,
    );
  }
}
