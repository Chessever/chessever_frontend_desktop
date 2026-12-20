part of 'repertoire_pane.dart';

/// Phone presentation of the same account-scoped repertoire. Switching the
/// list and feed is local, while the shell still owns Back out of the pane.
class _PhoneRepertoire extends ConsumerStatefulWidget {
  const _PhoneRepertoire({
    required this.account,
    required this.entries,
    required this.filters,
    required this.selected,
    required this.subscribed,
    required this.unionOpen,
    required this.onSelect,
    required this.onRemove,
    required this.onRemoveMany,
  });

  final String? account;
  final List<RepertoireEntry> entries;
  final GameFilter filters;
  final RepertoireEntry? selected;
  final bool subscribed;
  final bool unionOpen;
  final ValueChanged<String?> onSelect;
  final Future<void> Function(RepertoireEntry entry, {bool ask}) onRemove;
  final ValueChanged<List<RepertoireEntry>> onRemoveMany;

  @override
  ConsumerState<_PhoneRepertoire> createState() => _PhoneRepertoireState();
}

class _PhoneRepertoireState extends ConsumerState<_PhoneRepertoire> {
  late bool _games =
      widget.entries.isNotEmpty && widget.unionOpen && widget.selected == null;
  late bool _opened = _games;
  bool _awaitingInitialEntries = true;
  bool _asking = false;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _awaitingInitialEntries = widget.entries.isEmpty;
  }

  @override
  void didUpdateWidget(_PhoneRepertoire oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.entries.isEmpty || !widget.unionOpen) {
      _games = _opened = false;
    } else if (widget.selected != null) {
      _games = false;
    } else if (_awaitingInitialEntries) {
      // The first account sync can arrive after the pane has mounted.
      _games = _opened = true;
    }
    if (widget.entries.isNotEmpty) _awaitingInitialEntries = false;
  }

  Future<bool> _requestGames() async {
    if (_asking) return false;
    _asking = true;
    try {
      await ref.read(repertoirePremiumPromptProvider)(
        context,
        RepertoirePremiumAsk.games,
      );
      return mounted && ref.read(repertoireOpeningAccessProvider);
    } finally {
      _asking = false;
    }
  }

  Future<void> _switch(bool games) async {
    if (games == _games) return;
    if (games && !widget.unionOpen && !await _requestGames()) return;
    if (!mounted || widget.entries.isEmpty || widget.selected != null) return;
    setState(() {
      _games = games;
      if (games) _opened = true;
    });
  }

  Future<void> _open(RepertoireEntry entry) async {
    final open = repertoireEntryGamesOpen(
      isOpening: entry.isOpening,
      subscribed: ref.read(repertoireOpeningAccessProvider),
    );
    if (!open && !await _requestGames()) return;
    if (!mounted || !widget.entries.any((e) => e.id == entry.id)) return;
    widget.onSelect(entry.id);
  }

  void _showSavedGame(String id) {
    if (!mounted) return;
    final entry = widget.entries.where((item) => item.id == id).firstOrNull;
    if (entry != null) unawaited(_open(entry));
  }

  Future<void> _add({required bool opening}) async {
    if (_editing || !mounted) return;
    // A save and Undo can notify after their futures resolve. Only the
    // initial account sync may change the landing tab automatically.
    _awaitingInitialEntries = false;
    _editing = true;
    try {
      if (opening) {
        await addRepertoireOpening(context, ref, onSeeGames: _showSavedGame);
      } else {
        await addRepertoirePosition(context, ref, onSeeGames: _showSavedGame);
      }
    } finally {
      _editing = false;
    }
  }

  void _chooseAdd() => showPhoneEventSheet(context, [
    PhoneEventAction(
      icon: Icons.auto_stories_outlined,
      label: 'Add Opening',
      onPress: () => _add(opening: true),
    ),
    PhoneEventAction(
      icon: Icons.grid_view_outlined,
      label: 'Add Position',
      onPress: () => _add(opening: false),
    ),
  ]);

  Future<void> _save(GameFilter filters) async {
    if (!mounted) return;
    final ok = await ref
        .read(myRepertoireProvider(widget.account).notifier)
        .setFilters(filters);
    if (mounted && !ok) {
      showDesktopToast(context, 'Couldn’t save your filters.', error: true);
    }
  }

  Widget _header({required bool controls}) {
    final count =
        widget.filters.activeFilterCount + widget.filters.activeSortCount;
    return SizedBox(
      height: 48,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: NavigationToolbar(
          middleSpacing: 2,
          leading: PhoneEventButton(
            label: 'Back',
            icon: const Icon(FIcons.chevronLeft, size: 26),
            onPress:
                widget.selected != null
                    ? () => widget.onSelect(null)
                    : PhoneWebActions.maybeOf(context)?.onBack ??
                        () => ref.read(desktopTabsProvider.notifier).showHome(),
          ),
          middle: Semantics(
            header: true,
            child: Text(
              'Repertoire',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          trailing:
              widget.entries.isEmpty
                  ? null
                  : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const RepertoireStarButton(compact: true),
                      if (!controls)
                        const SizedBox(width: 88)
                      else ...[
                        const PhoneGameViewButton(),
                        PhoneEventButton(
                          label:
                              count == 0
                                  ? 'Filter games'
                                  : 'Filter games ($count)',
                          icon: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              const Icon(FIcons.slidersHorizontal),
                              if (count > 0)
                                PositionedDirectional(
                                  top: -7,
                                  end: -9,
                                  child: Container(
                                    width: 17,
                                    height: 17,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: context.chessColors.accent,
                                    ),
                                    child: Text(
                                      '$count',
                                      style: TextStyle(
                                        color: context.chessColors.background,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          onPress:
                              () => showPhoneEventSheet(context, [
                                _PhoneRepertoireFilters(
                                  initial: widget.filters,
                                  onApply: _save,
                                ),
                              ]),
                        ),
                      ],
                    ],
                  ),
        ),
      ),
    );
  }

  Widget _saved() => PhoneRepertoireSaved(
    entries: widget.entries,
    subscribed: widget.subscribed,
    onSelect: _open,
    onRemove: widget.onRemove,
    onRemoveMany: widget.onRemoveMany,
    onAdd: _chooseAdd,
  );

  Widget _addButton() => PositionedDirectional(
    end: 16,
    bottom: 16,
    child: DesktopTappable(
      key: const ValueKey('repertoire_add'),
      semanticsLabel: 'Add to Repertoire',
      onPress: _chooseAdd,
      borderRadius: BorderRadius.circular(28),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.chessColors.foreground,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Color(0x40000000),
              blurRadius: 8,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: SizedBox.square(
          dimension: 54,
          child: Icon(
            FIcons.plus,
            size: 27,
            color: context.chessColors.background,
          ),
        ),
      ),
    ),
  );

  Widget _body() {
    final detail = widget.selected;
    if (widget.entries.isEmpty) {
      return Stack(fit: StackFit.expand, children: [_saved(), _addButton()]);
    }
    final tabs = [
      PhoneEventTab(
        label: 'Games',
        selected: _games,
        open: () => _switch(true),
      ),
      PhoneEventTab(
        label: 'Saved',
        selected: !_games,
        open: () => _switch(false),
      ),
    ];
    final pages = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: PhoneEventStrip(tabs: tabs),
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (widget.unionOpen)
                PhoneRetainedPage(
                  index: 0,
                  selected: _games,
                  opened: _opened,
                  child: RepertoireFeedView.whole(
                    key: const ValueKey('repertoire_whole'),
                    account: widget.account,
                    entries: widget.entries,
                    filters: widget.filters,
                    active: _games && detail == null,
                    open: widget.unionOpen,
                    onOpenSaved: () => _switch(false),
                  ),
                ),
              PhoneRetainedPage(
                index: 1,
                selected: !_games,
                opened: true,
                child: _saved(),
              ),
              if (!_games) _addButton(),
            ],
          ),
        ),
      ],
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: detail != null,
          child: TickerMode(
            enabled: detail == null,
            // Without access a tap on Games asks first. A drag must never
            // reveal or request that feed.
            child:
                widget.unionOpen
                    ? PhoneEventSwipe(tabs: tabs, child: pages)
                    : pages,
          ),
        ),
        if (detail != null)
          RepertoireFeedView.entry(
            key: ValueKey('repertoire_entry:${detail.id}'),
            account: widget.account,
            entry: detail,
            filters: widget.filters,
            open: repertoireEntryGamesOpen(
              isOpening: detail.isOpening,
              subscribed: ref.watch(repertoireOpeningAccessProvider),
            ),
            onRemove: () => widget.onRemove(detail, ask: true),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.selected;
    final controls =
        detail == null
            ? _games && widget.unionOpen
            : repertoireEntryGamesOpen(
              isOpening: detail.isOpening,
              subscribed: ref.watch(repertoireOpeningAccessProvider),
            );
    return ColoredBox(
      color: context.chessColors.background,
      child: Column(
        children: [_header(controls: controls), Expanded(child: _body())],
      ),
    );
  }
}

/// Edits stay in the sheet until Apply. Preserve a synced custom rating band
/// or sort until the reader explicitly picks a replacement.
class _PhoneRepertoireFilters extends StatefulWidget {
  const _PhoneRepertoireFilters({required this.initial, required this.onApply});
  final GameFilter initial;
  final ValueChanged<GameFilter> onApply;

  @override
  State<_PhoneRepertoireFilters> createState() =>
      _PhoneRepertoireFiltersState();
}

class _PhoneRepertoireFiltersState extends State<_PhoneRepertoireFilters> {
  late GameFilter _draft = widget.initial;

  Widget _section<T>(
    String title,
    Map<T, String> options,
    T? selected,
    ValueChanged<T> pick,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 18),
      Text(title, style: RepertoireType.heading(context)),
      const SizedBox(height: 9),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final item in options.entries)
            Semantics(
              selected: item.key == selected,
              child: DesktopTappable(
                onPress: () => setState(() => pick(item.key)),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 42),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color:
                          item.key == selected
                              ? context.chessColors.accent.withValues(alpha: .4)
                              : context.chessColors.divider,
                    ),
                    color:
                        item.key == selected
                            ? context.chessColors.accent.withValues(alpha: .1)
                            : context.chessColors.hover,
                  ),
                  child: Text(
                    item.value,
                    style: RepertoireType.body(context).copyWith(
                      color:
                          item.key == selected
                              ? context.chessColors.accent
                              : context.chessColors.foreground,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final sort = _draft.sorts.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _section<GameTimeControlFilter>(
          'Time control',
          const {
            GameTimeControlFilter.all: 'Any speed',
            GameTimeControlFilter.classical: 'Classical',
            GameTimeControlFilter.rapid: 'Rapid',
            GameTimeControlFilter.blitz: 'Blitz',
          },
          _draft.timeControl,
          (v) => _draft = _draft.copyWith(timeControl: v),
        ),
        _section<int>(
          'Average rating',
          {
            0: 'Any rating',
            for (final (name, floor) in desktopSmartRatingLevels.values)
              floor: '$name $floor+',
          },
          _draft.maxRating == GameFilter.absoluteMaxRating
              ? _draft.minRating
              : null,
          (v) =>
              _draft = _draft.copyWith(
                minRating: v,
                maxRating: GameFilter.absoluteMaxRating,
              ),
        ),
        _section<RepertoireSortChoice>(
          'Sort by',
          {for (final value in RepertoireSortChoice.values) value: value.label},
          RepertoireSortChoice.values.where((v) => v.matches(sort)).firstOrNull,
          (v) =>
              _draft = _draft.copyWith(
                sorts: [if (v.criterion case final criterion?) criterion],
              ),
        ),
        const SizedBox(height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            DesktopToolbarPillButton(
              label: 'Reset',
              height: 44,
              icon: Icons.refresh_rounded,
              onPress: () => setState(() => _draft = GameFilter()),
            ),
            DesktopToolbarPillButton(
              label: 'Apply',
              height: 44,
              icon: Icons.check_rounded,
              tone: DesktopToolbarPillTone.primary,
              onPress: () {
                Navigator.of(context).pop();
                if (_draft != widget.initial) widget.onApply(_draft);
              },
            ),
          ],
        ),
      ],
    );
  }
}
