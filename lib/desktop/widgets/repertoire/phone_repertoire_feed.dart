part of 'repertoire_feed_view.dart';

/// Keep the promoted cards, folded days and the swipe order in agreement.
/// A missing title is a flat (rating-sorted) list. Only days can fold.
typedef _PhoneGroup =
    ({DateTime? day, String? title, List<GamesTourModel> games});

String _phoneDate(DateTime day) {
  final now = DateTime.now();
  final date = DateTime(day.year, day.month, day.day);
  if (date == DateTime(now.year, now.month, now.day)) return 'Today';
  if (date == DateTime(now.year, now.month, now.day - 1)) return 'Yesterday';
  return DateFormat('EEEE, MMM d').format(date);
}

/// Old unfinished rows should stay under their day. A live game can cross
/// midnight, so the phone also accepts a move from the past two hours.
bool _inPlay(GamesTourModel game) {
  if (!isPhoneLiveGame(game) || !game.effectiveGameStatus.isOngoing) {
    return false;
  }
  final now = DateTime.now().toUtc();
  final moved = game.lastMoveTime;
  // A missing move timestamp can be filled from a date-only field. Do not
  // treat that local midnight as a move at an instant in UTC.
  if (moved == null || moved == game.gameDay || moved == game.dateStart) {
    return DateUtils.isSameDay(game.gameDay ?? game.dateStart, now);
  }
  final since = now.difference(moved);
  return DateUtils.isSameDay(moved.toUtc(), now) ||
      (!since.isNegative && since <= const Duration(hours: 2));
}

class _PhoneRepertoireFeed extends ConsumerStatefulWidget {
  const _PhoneRepertoireFeed({
    super.key,
    required this.feed,
    required this.feedKey,
    required this.data,
    required this.active,
    required this.scroll,
    required this.onOpen,
    required this.onHistory,
  });

  final RepertoireFeedView feed;
  final RepertoireFeedKey feedKey;
  final RepertoireFeedState data;
  final bool active;
  final ScrollController scroll;
  final void Function(GamesTourModel, List<GamesTourModel>) onOpen;
  final void Function(String, String) onHistory;

  @override
  ConsumerState<_PhoneRepertoireFeed> createState() =>
      _PhoneRepertoireFeedState();
}

class _PhoneRepertoireFeedState extends ConsumerState<_PhoneRepertoireFeed> {
  bool _liveFirst = false;
  final _folded = <DateTime>{};

  void _toggleLive() {
    setState(() => _liveFirst = !_liveFirst);
    if (_liveFirst && widget.scroll.hasClients) widget.scroll.jumpTo(0);
  }

  List<_PhoneGroup> _groups(List<GamesTourModel> live) {
    final view = widget.feedKey.view;
    final promoted = {for (final game in live) game.gameId};
    List<GamesTourModel> rest(List<GamesTourModel> games) =>
        sortRepertoireGames(
          promoted.isEmpty
              ? games
              : games.where((game) => !promoted.contains(game.gameId)).toList(),
          view,
        );
    final days = widget.data.days;
    final sort = view.sort;
    return [
      if (live.isNotEmpty)
        (day: null, title: 'Live', games: sortRepertoireGames(live, view)),
      if (sort != null && sort.field != GamebaseSortField.date)
        (day: null, title: null, games: rest(widget.data.all))
      else
        for (final day
            in sort?.direction == GamebaseSortDirection.asc
                ? days.reversed
                : days)
          (day: day.day, title: _phoneDate(day.day), games: rest(day.games)),
    ]..removeWhere((group) => group.games.isEmpty);
  }

  void _loadOlder() {
    unawaited(
      ref.read(repertoireFeedProvider(widget.feedKey).notifier).loadOlder(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final feed = widget.feed;
    final entry = feed.entry;
    final state = widget.data;
    final live = state.live.where(_inPlay).toList();
    final showLive = _liveFirst || live.isNotEmpty;
    final groups = _groups(_liveFirst ? live : const []);
    final counts = [for (final group in groups) group.games.length];
    final shown = feed.open ? counts : repertoirePreviewCounts(counts);
    final locked = !feed.open && (state.hasMore || !listEquals(shown, counts));
    final route = [
      for (final (index, group) in groups.indexed)
        if (!_folded.contains(group.day)) ...group.games.take(shown[index]),
    ];
    final layout = ref.watch(gamesListViewModeProvider).phoneLayout;
    final history = entry?.historyFen;
    final hasPositions = feed.entries?.any((e) => !e.isOpening) == true;
    final strip =
        entry == null
            ? null
            : _PhoneEntryStrip(entry: entry, onRemove: feed.onRemove!);
    final short = MediaQuery.sizeOf(context).height < 500;
    final list = CustomScrollView(
      key: PageStorageKey(('repertoire-games', widget.key)),
      controller: widget.scroll,
      physics: const DesktopScrollPhysics(),
      slivers: [
        if (short && strip != null) SliverToBoxAdapter(child: strip),
        if (state.loading && state.days.isEmpty)
          const SliverToBoxAdapter(child: _FeedSpinner())
        else if (state.error == null && groups.isEmpty)
          SliverToBoxAdapter(
            child: _FeedNote(
              text:
                  widget.feedKey.view.narrowed
                      ? 'No recent games in this pace and rating band.'
                      : entry == null
                      ? 'No recent games in your repertoire yet.'
                      : history == null
                      ? 'No recent games in this opening yet.'
                      : 'No recent games here yet.',
            ),
          ),
        for (final (at, group) in groups.indexed)
          if (shown[at] > 0) ...[
            if (group.title case final title?)
              SliverToBoxAdapter(
                child: _PhoneDayHeader(
                  title: title,
                  count: group.games.length,
                  folded: _folded.contains(group.day),
                  onToggle:
                      group.day == null
                          ? null
                          : () => setState(() {
                            if (!_folded.remove(group.day)) {
                              _folded.add(group.day!);
                            }
                          }),
                ),
              ),
            if (!_folded.contains(group.day))
              PhoneGameSliver(
                itemCount: shown[at],
                itemBuilder: (context, index) {
                  final game = group.games[index];
                  return LiveDesktopGameCard(
                    // A card keeps its callbacks until its game changes, so unlocking
                    // needs a new one, with every game behind it.
                    key: ValueKey(('repertoire', game.gameId, feed.open)),
                    game: game,
                    tournamentTitle:
                        game.tourName ?? game.eventName ?? 'Repertoire',
                    routeTitle: entry?.title ?? 'Repertoire',
                    routeGames: route,
                    layout: layout,
                    streamingEnabled:
                        widget.active && !game.gameStatus.isFinished,
                    readOnlyPresentation: !widget.active,
                    allowStockfishFallback: false,
                    accessContext: kRepertoireAccessContext,
                    onTap: () => widget.onOpen(game, route),
                  );
                },
              ),
          ],
        if (locked && state.loaded)
          SliverToBoxAdapter(
            child: _UnlockGames(
              onPress: () => askRepertoireGamesPremium(context, ref),
            ),
          )
        else if (state.loadingOlder)
          const SliverToBoxAdapter(child: _FeedSpinner())
        else if (state.error case final error?)
          SliverToBoxAdapter(
            child: _FeedNote(
              text: error,
              action: DesktopToolbarPillButton(
                label: 'Try again',
                icon: Icons.refresh_rounded,
                onPress:
                    state.days.isEmpty
                        ? () => unawaited(
                          ref
                              .read(
                                repertoireFeedProvider(widget.feedKey).notifier,
                              )
                              .reload(),
                        )
                        : _loadOlder,
              ),
            ),
          )
        else if (state.loaded && !state.loading) ...[
          // One short day (or folded days) can leave nothing to scroll.
          if (state.hasMore)
            SliverToBoxAdapter(
              child: Center(
                child: DesktopToolbarPillButton(
                  label: 'Load older games',
                  icon: Icons.history_rounded,
                  onPress: _loadOlder,
                ),
              ),
            )
          else if (history != null)
            SliverToBoxAdapter(
              child: _PhoneHistoryLink(
                key: const ValueKey('repertoire_older_games'),
                action: 'All games',
                label: 'All games that reached this position',
                onPress: () => widget.onHistory(history, entry!.title),
              ),
            )
          else if (hasPositions && feed.onOpenSaved != null)
            SliverToBoxAdapter(
              child: _PhoneHistoryLink(
                key: const ValueKey('repertoire_union_older_games'),
                action: 'Your positions',
                label: 'Older games, from each of your saved positions',
                onPress: feed.onOpenSaved!,
              ),
            ),
        ],
        SliverToBoxAdapter(child: SizedBox(height: showLive ? 84 : 24)),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!short && strip != null) strip,
        Expanded(
          child: PhoneScrollScope(
            enabled: showLive,
            child: Stack(
              fit: StackFit.expand,
              children: [
                list,
                if (showLive)
                  PositionedDirectional(
                    bottom: 16,
                    end: 16,
                    child: PhoneFloatingActions(
                      child: PhoneGlassButton(
                        key: const ValueKey('repertoire_live_first'),
                        label:
                            _liveFirst ? 'Turn off Live first' : 'Live first',
                        liveFirst: _liveFirst,
                        onPress: _toggleLive,
                        disc: 52,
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

class _PhoneEntryStrip extends StatelessWidget {
  const _PhoneEntryStrip({required this.entry, required this.onRemove});

  final RepertoireEntry entry;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('repertoire_entry_strip'),
    padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 6, 12),
    child: Row(
      children: [
        if (entry.boardFen case final fen?) ...[
          RepertoireBoard(fen: fen, lastMove: entry.lastMove, size: 44),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Semantics(
            header: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (entry.caption.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    entry.caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RepertoireType.meta(context),
                  ),
                ],
              ],
            ),
          ),
        ),
        PhoneEventButton(
          label: 'Remove saved entry',
          icon: const Icon(Icons.delete_outline),
          onPress: onRemove,
        ),
      ],
    ),
  );
}

class _PhoneDayHeader extends StatelessWidget {
  const _PhoneDayHeader({
    required this.title,
    required this.count,
    required this.folded,
    required this.onToggle,
  });

  final String title;
  final int count;
  final bool folded;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final row = Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: context.chessColors.foreground.withValues(alpha: 0.1),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$title • $count ${count == 1 ? 'game' : 'games'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 16,
                height: 1.2,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (onToggle != null)
            Icon(
              folded
                  ? Icons.keyboard_arrow_down_rounded
                  : Icons.keyboard_arrow_up_rounded,
              size: 20,
              color: context.chessColors.secondary,
            ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Semantics(
        header: true,
        expanded: onToggle == null ? null : !folded,
        child:
            onToggle == null
                ? row
                : DesktopTappable(onPress: onToggle, child: row),
      ),
    );
  }
}

class _PhoneHistoryLink extends StatelessWidget {
  const _PhoneHistoryLink({
    super.key,
    required this.action,
    required this.label,
    required this.onPress,
  });

  final String action;
  final String label;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => DesktopTappable(
    semanticsLabel: label,
    onPress: onPress,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Text('Older games', style: RepertoireType.heading(context)),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              action,
              style: TextStyle(
                color: context.chessColors.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: context.chessColors.accent,
          ),
        ],
      ),
    ),
  );
}

/// The existing Explorer table retains exact-position pagination and access
/// checks. Close its overlay when a row opens the board in the shell.
class _PhoneHistory extends ConsumerWidget {
  const _PhoneHistory({required this.fen});

  final String fen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(desktopTabsProvider.select((tabs) => tabs.activeId), (_, _) {
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    });
    return SafeArea(
      child: RepertoireDialogFrame(
        width: 960,
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'All games',
                    style: RepertoireType.heading(context),
                  ),
                ),
                PhoneEventButton(
                  label: 'Close',
                  icon: const Icon(Icons.close_rounded),
                  onPress: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            Expanded(
              child: DesktopPositionGamesTable(
                fen: fen,
                exactFenSearch: true,
                openOnSingleTap: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
