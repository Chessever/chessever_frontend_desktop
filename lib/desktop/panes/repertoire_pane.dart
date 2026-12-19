import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart' show FIcons;
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/desktop_events_panes.dart'
    show DesktopEventHero, DesktopEventTab, DesktopEventToolbar;
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/repertoire/repertoire_feed.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/desktop_game_filter_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/game_view_mode_toggle.dart';
import 'package:chessever/desktop/events/phone_event_swipe.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_actions.dart';
import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_sync_status.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/state/desktop_smart_games.dart'
    show desktopSmartRatingLevels;
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/repertoire/phone_repertoire_saved.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_feed_view.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_saved_list.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_star_button.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:chessever/widgets/search/eco_browse_tree.dart';

part 'phone_repertoire.dart';

/// A request to show one saved entry, from a link or a push: a saved
/// position's four-field key, or the ECO code its game matched by (the
/// phone's `MyRepertoireScreen.open(positionKey:, ecoCode:)`).
@immutable
class RepertoireFocusRequest {
  const RepertoireFocusRequest({this.positionKey, this.ecoCode});

  final String? positionKey;
  final String? ecoCode;
}

/// Set by `/app/repertoire?position=…&eco=…`; the pane takes it and clears it.
final repertoireFocusRequestProvider = StateProvider<RepertoireFocusRequest?>(
  (ref) => null,
);

/// The reader's Repertoire: openings and positions they saved, and the games
/// that reach them. Desktop uses the same tabs and controls as an event.
class RepertoirePane extends ConsumerWidget {
  const RepertoirePane({super.key, required this.tabId});

  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(currentUserProvider.select((user) => user?.id));
    return _RepertoireView(key: ValueKey(account), account: account);
  }
}

enum _RepertoirePage { games, saved }

class _RepertoireView extends ConsumerStatefulWidget {
  const _RepertoireView({super.key, required this.account});

  final String? account;

  @override
  ConsumerState<_RepertoireView> createState() => _RepertoireViewState();
}

class _RepertoireViewState extends ConsumerState<_RepertoireView> {
  /// The entry whose games show; null shows the whole repertoire's.
  String? _selected;

  /// Whether the reader has picked something yet. Until they do, the pane
  /// may move its own landing as entries load.
  bool _picked = false;

  _RepertoirePage _page = _RepertoirePage.games;
  final _pages = PageController(keepPage: false);
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'repertoire-search');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeFocusRequest());
    // The Add openings dialog browses this tree; build it off the UI
    // thread now so the dialog opens at once.
    unawaited(warmEcoFilterBrowseTree());
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _pages.dispose();
    super.dispose();
  }

  RepertoireState get _repertoire =>
      ref.read(myRepertoireProvider(widget.account));
  List<RepertoirePosition> get _positions =>
      ref.read(repertoirePositionsProvider(widget.account));

  /// A link or push named an entry: show it. One no longer saved leaves the
  /// pane where it is.
  void _takeFocusRequest() {
    if (!mounted) return;
    final request = ref.read(repertoireFocusRequestProvider);
    if (request == null) return;
    ref.read(repertoireFocusRequestProvider.notifier).state = null;
    final key = request.positionKey?.trim();
    final eco = request.ecoCode?.trim().toUpperCase();
    String? found;
    if (key != null && key.isNotEmpty) {
      found =
          _positions.where((position) => position.id == key).firstOrNull?.id ??
          _repertoire.openings
              .where((opening) => opening.match.positionKeys.contains(key))
              .firstOrNull
              ?.id;
    }
    if (found == null && eco != null && eco.isNotEmpty) {
      found =
          _repertoire.openings
              .where(
                (opening) =>
                    opening.match.ecoCodes.contains(eco) ||
                    opening.match.fallbackEcoCodes.contains(eco),
              )
              .firstOrNull
              ?.id;
    }
    if (found != null) _select(found);
  }

  void _select(String? id) {
    setState(() {
      _picked = true;
      _searchFocus.unfocus();
      _search.clear();
      _selected = id;
      _page = _RepertoirePage.games;
    });
    if (_pages.hasClients) {
      unawaited(
        _pages.animateToPage(
          0,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  void _changePage(_RepertoirePage page) {
    if (_page == page) return;
    _searchFocus.unfocus();
    _search.clear();
    setState(() => _page = page);
  }

  void _showPage(_RepertoirePage page) {
    _changePage(page);
    if (_pages.hasClients) {
      unawaited(
        _pages.animateToPage(
          page.index,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  Future<void> _editView() async {
    final next = await showDesktopGameFilterDialog(
      context: context,
      currentFilter: _repertoire.filters,
      sections: const {
        DesktopGameFilterSection.timeControl,
        DesktopGameFilterSection.rating,
      },
    );
    if (next == null || !mounted) return;
    await _saveFilters(
      _repertoire.filters.copyWith(
        timeControl: next.timeControl,
        minRating: next.minRating,
        maxRating: next.maxRating,
      ),
    );
  }

  Future<void> _saveFilters(GameFilter filters) async {
    final saved = await ref
        .read(myRepertoireProvider(widget.account).notifier)
        .setFilters(filters);
    if (!saved && mounted) {
      showDesktopToast(context, 'Couldn’t save your view.', error: true);
    }
  }

  Future<void> _pickSort(Offset at) async {
    final current = _repertoire.filters.sorts.firstOrNull;
    final choice = await showDesktopContextMenu<RepertoireSortChoice>(
      context: context,
      position: at,
      width: 220,
      entries: [
        for (final choice in RepertoireSortChoice.values)
          DesktopContextMenuItem(
            value: choice,
            icon:
                choice.matches(current)
                    ? Icons.check_rounded
                    : Icons.sort_rounded,
            label: choice.label,
          ),
      ],
    );
    if (choice == null || !mounted) return;
    await _saveFilters(
      _repertoire.filters.copyWith(
        sorts: [if (choice.criterion case final criterion?) criterion],
      ),
    );
  }

  Future<void> _add(Offset at) async {
    // With openings saved, the picker also edits them.
    final hasOpenings =
        ref.read(myRepertoireProvider(widget.account)).openings.isNotEmpty;
    final choice = await showDesktopContextMenu<int>(
      context: context,
      position: at,
      width: 220,
      entries: [
        DesktopContextMenuItem(
          value: 0,
          icon: Icons.menu_book_outlined,
          label: hasOpenings ? 'Add or edit openings…' : 'Add opening…',
        ),
        const DesktopContextMenuItem(
          value: 1,
          icon: Icons.grid_view_outlined,
          label: 'Add position…',
        ),
      ],
    );
    if (!mounted || choice == null) return;
    // Keep the current tab, line and search when the reader finishes adding.
    if (choice == 0) {
      await addRepertoireOpening(context, ref);
    } else {
      await addRepertoirePosition(context, ref);
    }
  }

  Future<void> _remove(RepertoireEntry entry, {bool ask = false}) async {
    if (ask &&
        !await showRepertoireConfirm(
          context,
          title: 'Remove from Repertoire?',
          message:
              '${entry.title} leaves your Repertoire. You can restore it with '
              'Undo.',
          confirmLabel: 'Remove',
          destructive: true,
        )) {
      return;
    }
    if (!mounted) return;
    final opening = entry.opening;
    final position = entry.position;
    final bool removed;
    if (opening != null) {
      removed = await removeRepertoireOpening(context, ref, opening);
    } else if (position != null) {
      removed = await removeRepertoirePosition(context, ref, position);
    } else {
      removed = false;
    }
    if (removed && mounted && _selected == entry.id) {
      setState(() => _selected = null);
    }
  }

  /// The saved list's checked entries, under one Undo.
  Future<void> _removeMany(List<RepertoireEntry> entries) async {
    final removed = await removeRepertoireEntries(context, ref, entries);
    if (mounted && removed.contains(_selected)) {
      setState(() => _selected = null);
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape && _selected != null) {
      _select(null);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final repertoire = ref.watch(myRepertoireProvider(widget.account));
    final positions = ref.watch(repertoirePositionsProvider(widget.account));
    final subscribed = ref.watch(
      subscriptionProvider.select((state) => state.isSubscribed),
    );
    final entries = repertoireEntries(
      openings: repertoire.openings,
      positions: positions,
    );
    ref.listen(repertoireFocusRequestProvider, (_, next) {
      if (next != null) _takeFocusRequest();
    });

    // An entry removed elsewhere (Undo's opposite, another device) leaves
    // the selection: back to the whole repertoire.
    var selected = entries.where((entry) => entry.id == _selected).firstOrNull;
    if (_selected != null && selected == null) {
      final missing = _selected;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selected == missing) setState(() => _selected = null);
      });
    }
    final openingAccess = ref.watch(repertoireOpeningAccessProvider);
    final unionOpen = repertoireUnionGamesOpen(
      hasOpenings: repertoire.openings.isNotEmpty,
      subscribed: openingAccess,
    );
    // The PageView starts on Games when it is mounted again.
    final compact = isCompactWebLayout(context);
    if (compact || entries.isEmpty) _page = _RepertoirePage.games;
    if (compact) {
      return Focus(
        onKeyEvent: _onKey,
        child: _PhoneRepertoire(
          account: widget.account,
          entries: entries,
          filters: repertoire.filters,
          selected: selected,
          subscribed: subscribed,
          unionOpen: unionOpen,
          onSelect: _select,
          onRemove: _remove,
          onRemoveMany: _removeMany,
        ),
      );
    }
    // The landing, as on the phone: the whole repertoire when its games
    // are open; otherwise a saved position's free games when there is one.
    if (!_picked && selected == null && !unionOpen) {
      selected = entries.where((entry) => !entry.isOpening).firstOrNull;
    }

    if (entries.isEmpty) {
      return ColoredBox(
        color: context.chessColors.background,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.all(24),
              child: PageTitleRow(title: 'Repertoire'),
            ),
            Expanded(child: _EmptyRepertoire(onAdd: _add)),
          ],
        ),
      );
    }

    final shown = selected;
    final games = _page == _RepertoirePage.games;
    final open =
        shown == null
            ? unionOpen
            : repertoireEntryGamesOpen(
              isOpening: shown.isOpening,
              subscribed: openingAccess,
            );
    final feed = ValueListenableBuilder<TextEditingValue>(
      valueListenable: _search,
      builder:
          (context, query, _) =>
              shown == null
                  ? RepertoireFeedView.whole(
                    key: const ValueKey('repertoire_whole'),
                    account: widget.account,
                    entries: entries,
                    filters: repertoire.filters,
                    open: open,
                    search: query.text,
                    active: games,
                    onOpenSaved: () => _showPage(_RepertoirePage.saved),
                  )
                  : RepertoireFeedView.entry(
                    key: ValueKey('repertoire_entry:${shown.id}'),
                    account: widget.account,
                    entry: shown,
                    filters: repertoire.filters,
                    open: open,
                    search: query.text,
                    active: games,
                    onRemove: () => _remove(shown, ask: true),
                  ),
    );
    final sync = ref.watch(repertoireSyncStatusProvider(widget.account));
    final openings = repertoire.openings.length;
    final counts = [
      if (openings > 0) '$openings ${openings == 1 ? 'opening' : 'openings'}',
      if (positions.isNotEmpty)
        '${positions.length} ${positions.length == 1 ? 'position' : 'positions'}',
    ].join(' · ');
    final title = !games ? 'Saved lines' : shown?.title ?? 'All games';
    final canFilter = games && open;
    final current = games ? shown : null;
    final hint = canFilter ? 'Search games or lines' : 'Search saved lines';
    Widget navigation() => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        for (final page in _RepertoirePage.values)
          DesktopEventTab(
            label: page == _RepertoirePage.games ? 'Games' : 'Saved',
            selected: _page == page,
            onPress: () => _showPage(page),
          ),
      ],
    );
    return Focus(
      onKeyEvent: _onKey,
      child: ColoredBox(
        color: context.chessColors.background,
        child: CollapsingHeaderLayout(
          resetKey: (_page, shown?.id),
          collapsedBar: CollapsedHeaderBar(
            title: title,
            height: 60,
            leading: RepertoireBoard(
              fen: (current ?? entries.first).boardFen,
              lastMove: (current ?? entries.first).lastMove,
              size: 36,
            ),
            navigation: navigation(),
            searchFocus: _searchFocus,
            searchTooltip: hint,
            revealLabel: 'Show repertoire details',
          ),
          header: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child:
                          current == null
                              ? Text(
                                'Repertoire',
                                style: RepertoireType.heading(context),
                              )
                              : Align(
                                alignment: Alignment.centerLeft,
                                child: DesktopEventTab(
                                  label: '← All games',
                                  onPress: () => _select(null),
                                ),
                              ),
                    ),
                    if (games && shown != null) ...[
                      DesktopToolbarPillButton(
                        label: 'Remove',
                        icon: Icons.delete_outline_rounded,
                        tooltip: 'Remove from Repertoire',
                        onPress: () => _remove(shown, ask: true),
                      ),
                      const SizedBox(width: 8),
                    ],
                    const RepertoireStarButton(),
                    const SizedBox(width: 8),
                    _AddButton(onAdd: _add),
                  ],
                ),
                const SizedBox(height: 8),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.chessColors.panel,
                    border: Border.all(color: context.chessColors.divider),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(1),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        DesktopEventHero(
                          title: title,
                          titleMaxLines: 3,
                          artworkMaxWidth: current == null ? 504 : 96,
                          artwork:
                              (width) =>
                                  current == null
                                      ? _BoardStrip(
                                        entries: entries,
                                        width: width,
                                        onSelect: _select,
                                        onMore:
                                            () => _showPage(
                                              _RepertoirePage.saved,
                                            ),
                                      )
                                      : RepertoireBoard(
                                        fen: current.boardFen,
                                        lastMove: current.lastMove,
                                        size: width,
                                      ),
                          details: [
                            const SizedBox(height: 6),
                            if (games && shown != null) ...[
                              if (shown.caption.isNotEmpty)
                                Text(
                                  shown.caption,
                                  style: RepertoireType.note(context),
                                ),
                              if (shown.moves.isNotEmpty)
                                RepertoireMoveLine(moves: shown.moves),
                            ] else ...[
                              Text(counts, style: RepertoireType.note(context)),
                              if (sync != null)
                                Text(sync, style: RepertoireType.meta(context)),
                            ],
                          ],
                          search: _LineSearch(
                            controller: _search,
                            focus: _searchFocus,
                            hint: hint,
                            entries: entries,
                            suggest: games,
                            onSelect: _select,
                          ),
                          gamesControls:
                              canFilter ? const GameViewModeToggle() : null,
                        ),
                        Divider(height: 1, color: context.chessColors.divider),
                        ColoredBox(
                          color: context.chessColors.background,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              DesktopEventToolbar(navigation: navigation()),
                              if (canFilter)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  child: _ViewControls(
                                    view: RepertoireFeedFilter.of(
                                      repertoire.filters,
                                    ),
                                    onEditView: _editView,
                                    onPickSort: _pickSort,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          body: PageView(
            controller: _pages,
            onPageChanged:
                (index) => _changePage(_RepertoirePage.values[index]),
            children: [
              feed,
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _search,
                builder:
                    (context, query, _) => RepertoireSavedList(
                      search: query.text,
                      entries: entries,
                      selectedId: shown?.id,
                      subscribed: subscribed,
                      unionOpen: unionOpen,
                      onSelect: _select,
                      onRemove: (entry) => unawaited(_remove(entry)),
                      onRemoveMany: (list) => unawaited(_removeMany(list)),
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Keep the header at one row regardless of the size of the collection.
class _BoardStrip extends StatelessWidget {
  const _BoardStrip({
    required this.entries,
    required this.width,
    required this.onSelect,
    required this.onMore,
  });

  final List<RepertoireEntry> entries;
  final double width;
  final ValueChanged<String> onSelect;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    const gap = 8.0;
    const minimum = 48.0;
    final slots = math.max(1, ((width + gap) / (minimum + gap)).floor());
    final visible = entries.length <= slots ? entries.length : slots - 1;
    final remaining = entries.length - visible;
    final cells = visible + (remaining == 0 ? 0 : 1);
    final size = math.min(88.0, ((width + gap) / cells - gap).floorToDouble());
    Widget tile(String id, String label, VoidCallback onTap, Widget child) =>
        DesktopTooltip(
          message: label,
          maxWidth: 320,
          child: DesktopTappable(
            key: ValueKey('repertoire_thumbnail:$id'),
            semanticsLabel: label,
            onPress: onTap,
            child: child,
          ),
        );
    return SizedBox(
      height: 88,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: gap,
        children: [
          for (final entry in entries.take(visible))
            tile(
              entry.id,
              [
                entry.title,
                if (entry.caption.isNotEmpty) entry.caption,
              ].join(' · '),
              () => onSelect(entry.id),
              RepertoireBoard(
                fen: entry.boardFen,
                lastMove: entry.lastMove,
                size: size,
                radius: 5,
              ),
            ),
          if (remaining > 0)
            tile(
              'more',
              'View all ${entries.length} saved lines',
              onMore,
              Container(
                width: size,
                height: size,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  color: context.chessColors.accent.withValues(alpha: .08),
                  border: Border.all(
                    color: context.chessColors.accent.withValues(alpha: .32),
                  ),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '+$remaining',
                    style: RepertoireType.heading(
                      context,
                    ).copyWith(color: context.chessColors.accent),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Games can jump directly to a matching saved line, even when its games
/// aren't in the loaded days yet. The Saved tab filters its own rows.
class _LineSearch extends StatelessWidget {
  const _LineSearch({
    required this.controller,
    required this.focus,
    required this.hint,
    required this.entries,
    required this.suggest,
    required this.onSelect,
  });
  final TextEditingController controller;
  final FocusNode focus;
  final String hint;
  final List<RepertoireEntry> entries;
  final bool suggest;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    Widget field(VoidCallback? submit) => DesktopSearchField(
      controller: controller,
      focusNode: focus,
      hintText: hint,
      onChanged: (_) {},
      onEditingComplete: submit,
      onDismissEmpty: focus.unfocus,
    );
    if (!suggest) return field(null);
    return RawAutocomplete<RepertoireEntry>(
      textEditingController: controller,
      focusNode: focus,
      displayStringForOption: (entry) => entry.title,
      fieldViewBuilder: (_, _, _, submit) => field(submit),
      optionsBuilder: (value) {
        final query = value.text.trim();
        if (query.isEmpty) return const [];
        return entries.where(RepertoireSearch(query).matchesEntry);
      },
      onSelected: (entry) => onSelect(entry.id),
      optionsViewBuilder: (context, choose, options) {
        final matches = options.toList();
        final active = AutocompleteHighlightedOption.of(context);
        return Container(
          margin: const EdgeInsets.only(top: 4),
          constraints: const BoxConstraints(maxHeight: 310),
          decoration: BoxDecoration(
            color: context.chessColors.panel,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: context.chessColors.divider),
            boxShadow: const [
              BoxShadow(color: Color(0x44000000), blurRadius: 16),
            ],
          ),
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.all(4),
            itemCount: matches.length,
            itemBuilder: (context, i) {
              final entry = matches[i];
              if (i == active) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!context.mounted) return;
                  Scrollable.ensureVisible(context, alignment: .5);
                });
              }
              return DesktopTappable(
                key: ValueKey('repertoire_suggestion:${entry.id}'),
                onPress: () => choose(entry),
                hoverColor: context.chessColors.foreground.withValues(
                  alpha: .05,
                ),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(5),
                    color:
                        i == active
                            ? context.chessColors.accent.withValues(alpha: .1)
                            : null,
                  ),
                  child: Row(
                    children: [
                      RepertoireBoard(
                        fen: entry.boardFen,
                        lastMove: entry.lastMove,
                        size: 38,
                        radius: 4,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: RepertoireType.body(context),
                            ),
                            if (entry.caption.isNotEmpty)
                              Text(
                                entry.caption,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: RepertoireType.meta(context),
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
        );
      },
    );
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton({required this.onAdd});

  final ValueChanged<Offset> onAdd;

  @override
  Widget build(BuildContext buttonContext) {
    void add() {
      final box = buttonContext.findRenderObject() as RenderBox?;
      final at =
          box == null
              ? Offset.zero
              : box.localToGlobal(Offset(0, box.size.height + 6));
      onAdd(at);
    }

    return Semantics(
      container: true,
      button: true,
      label: 'Add an opening or a position',
      onTap: add,
      excludeSemantics: true,
      child: DesktopKeyboardAction(
        focusRingRadius: 8,
        onPress: add,
        child: DesktopToolbarPillButton(
          label: 'Add',
          tone: DesktopToolbarPillTone.primary,
          icon: Icons.add_rounded,
          tooltip: 'Add an opening or a position',
          onPress: add,
        ),
      ),
    );
  }
}

class _ViewControls extends StatelessWidget {
  const _ViewControls({
    required this.view,
    required this.onEditView,
    required this.onPickSort,
  });

  final RepertoireFeedFilter view;
  final VoidCallback onEditView;
  final ValueChanged<Offset> onPickSort;

  @override
  Widget build(BuildContext context) {
    final narrowedCount =
        (view.pace != GameTimeControlFilter.all ? 1 : 0) +
        (view.minRating != GameFilter.defaultMinRating ||
                view.maxRating != GameFilter.absoluteMaxRating
            ? 1
            : 0);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        Builder(
          builder:
              (buttonContext) => DesktopToolbarPillButton(
                label: RepertoireSortChoice.of(view.sort).label,
                icon: Icons.swap_vert_rounded,
                tooltip: 'Order of the games',
                onPress: () {
                  final box = buttonContext.findRenderObject() as RenderBox?;
                  onPickSort(
                    box == null
                        ? Offset.zero
                        : box.localToGlobal(Offset(0, box.size.height + 6)),
                  );
                },
              ),
        ),
        DesktopToolbarPillButton(
          label: narrowedCount == 0 ? 'Filter' : 'Filter · $narrowedCount',
          icon: Icons.tune_rounded,
          tone:
              narrowedCount == 0
                  ? DesktopToolbarPillTone.neutral
                  : DesktopToolbarPillTone.primary,
          tooltip: 'Narrow the games by pace and rating',
          tabularFigures: true,
          onPress: onEditView,
        ),
      ],
    );
  }
}

/// Nothing saved yet: a real opening on a real board, what the page does in
/// one line, and the one way in.
class _EmptyRepertoire extends StatelessWidget {
  const _EmptyRepertoire({required this.onAdd});

  final ValueChanged<Offset> onAdd;

  /// The Ruy Lopez after 3.Bb5, its last move marked as a game card marks it.
  static const _example = ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5'];

  @override
  Widget build(BuildContext context) {
    final end = repertoireLineBoard(moves: _example);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 48),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RepertoireBoard(
                fen: end.fen,
                lastMove: end.lastMove,
                size: 176,
                radius: 8,
              ),
              const SizedBox(height: 24),
              Text(
                'Follow your openings',
                style: RepertoireType.title(context),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Save an opening or a position. Every game that reaches it '
                'gathers here, on every device you sign in to.',
                style: RepertoireType.note(context),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              Builder(
                builder:
                    (buttonContext) => DesktopToolbarPillButton(
                      label: 'Add to Repertoire',
                      icon: Icons.add_rounded,
                      onPress: () {
                        final box =
                            buttonContext.findRenderObject() as RenderBox?;
                        onAdd(
                          box == null
                              ? Offset.zero
                              : box.localToGlobal(
                                Offset(0, box.size.height + 6),
                              ),
                        );
                      },
                    ),
              ),
              const SizedBox(height: 16),
              Text(
                'On any board, right-click and choose Save position to '
                'Repertoire.',
                style: RepertoireType.meta(context),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
