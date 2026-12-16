import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart' show FIcons;
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/phone_event_header.dart';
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
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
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

/// Below this width Repertoire is one column with Games and Saved as
/// segments, as on the phone; above it the saved list stands beside the
/// games.
const double kRepertoireSplitBreakpoint = 900;

/// The saved list's width beside the games.
const double _kRailWidth = 340;

/// The saved list and the games pad their content this far in from their
/// own edges; the page inset takes the rest, so their content starts and
/// ends on the title row's edges.
const double _kBodyContentPadding = 24;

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
/// that reach them. The phone's My Space › Repertoire, laid out for a wide
/// window: the saved list beside the games, every entry with its board.
class RepertoirePane extends ConsumerWidget {
  const RepertoirePane({super.key, required this.tabId});

  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(currentUserProvider.select((user) => user?.id));
    return _RepertoireView(key: ValueKey(account), account: account);
  }
}

enum _NarrowPage { games, saved }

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

  _NarrowPage _narrowPage = _NarrowPage.games;
  final _pages = PageController();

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
      _selected = id;
      _narrowPage = _NarrowPage.games;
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

  void _showNarrowPage(_NarrowPage page) {
    setState(() => _narrowPage = page);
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

  Future<void> _add(Offset at) async {
    final choice = await showDesktopContextMenu<int>(
      context: context,
      position: at,
      width: 220,
      entries: const [
        DesktopContextMenuItem(
          value: 0,
          icon: Icons.menu_book_outlined,
          label: 'Add opening…',
        ),
        DesktopContextMenuItem(
          value: 1,
          icon: Icons.grid_view_outlined,
          label: 'Add position…',
        ),
      ],
    );
    if (!mounted || choice == null) return;
    final id =
        choice == 0
            ? await addRepertoireOpening(context, ref)
            : await addRepertoirePosition(context, ref);
    if (id != null && mounted) _select(id);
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
    final unionOpen = repertoireUnionGamesOpen(
      hasOpenings: repertoire.openings.isNotEmpty,
      subscribed: subscribed,
    );
    if (isCompactWebLayout(context)) {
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

    final shown = selected;
    Widget feed({required bool split}) =>
        shown == null
            ? RepertoireFeedView.whole(
              key: const ValueKey('repertoire_whole'),
              account: widget.account,
              entries: entries,
              filters: repertoire.filters,
              open: unionOpen,
              onOpenSaved:
                  split ? null : () => _showNarrowPage(_NarrowPage.saved),
            )
            : RepertoireFeedView.entry(
              key: ValueKey('repertoire_entry:${shown.id}'),
              account: widget.account,
              entry: shown,
              filters: repertoire.filters,
              open: repertoireEntryGamesOpen(
                isOpening: shown.isOpening,
                subscribed: subscribed,
              ),
              onRemove: () => _remove(shown, ask: true),
              // Beside the list, the list is the way back.
              onBack: split ? null : () => _select(null),
            );

    return Focus(
      onKeyEvent: _onKey,
      child: ColoredBox(
        color: kBackgroundColor,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final split = constraints.maxWidth >= kRepertoireSplitBreakpoint;
            final inset = PageGrid.inset(constraints.maxWidth);
            // Centres the body inside the page's width on the widest panes.
            final bodyInset = EdgeInsets.symmetric(
              horizontal: (inset - _kBodyContentPadding).clamp(
                0.0,
                double.infinity,
              ),
            );
            final header = _Header(
              inset: inset,
              account: widget.account,
              openings: repertoire.openings.length,
              positions: positions.length,
              narrowPage: split || entries.isEmpty ? null : _narrowPage,
              onNarrowPage: _showNarrowPage,
              onAdd: _add,
            );
            if (entries.isEmpty) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  Expanded(child: _EmptyRepertoire(onAdd: _add)),
                ],
              );
            }
            final saved = RepertoireSavedList(
              account: widget.account,
              entries: entries,
              selectedId: selected?.id,
              subscribed: subscribed,
              unionOpen: unionOpen,
              onSelect: _select,
              onRemove: (entry) => unawaited(_remove(entry)),
              onRemoveMany: (list) => unawaited(_removeMany(list)),
            );
            if (split) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  Expanded(
                    child: Padding(
                      padding: bodyInset,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(width: _kRailWidth, child: saved),
                          Expanded(child: feed(split: true)),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                Expanded(
                  // The segments are pages, as on the phone: a trackpad swipe
                  // turns between them and a segment press slides there.
                  child: Padding(
                    padding: bodyInset,
                    child: PageView(
                      controller: _pages,
                      onPageChanged:
                          (index) => setState(
                            () => _narrowPage = _NarrowPage.values[index],
                          ),
                      children: [feed(split: false), saved],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The page's title row on the page grid: the title, what is saved, the
/// Games and Saved segments in one-column mode, Star and Add.
class _Header extends ConsumerWidget {
  const _Header({
    required this.inset,
    required this.account,
    required this.openings,
    required this.positions,
    required this.narrowPage,
    required this.onNarrowPage,
    required this.onAdd,
  });

  final double inset;
  final String? account;
  final int openings;
  final int positions;

  /// The segment on show in one-column mode; null beside the list.
  final _NarrowPage? narrowPage;
  final ValueChanged<_NarrowPage> onNarrowPage;
  final ValueChanged<Offset> onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(repertoireSyncStatusProvider(account));
    final counts = [
      if (openings > 0) '$openings ${openings == 1 ? 'opening' : 'openings'}',
      if (positions > 0)
        '$positions ${positions == 1 ? 'position' : 'positions'}',
    ].join(' · ');
    final meta = [
      if (counts.isNotEmpty) counts,
      if (sync != null) sync,
    ].join(' · ');
    final page = narrowPage;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        inset,
        PageGrid.headerTop,
        inset,
        PageGrid.headerBottom,
      ),
      child: PageTitleRow(
        title: 'Repertoire',
        subtitle: meta.isEmpty ? null : meta,
        tabs:
            page == null
                ? null
                : DesktopSegmentedTabs<_NarrowPage>(
                  tabs: const [
                    DesktopSegmentedTab(
                      value: _NarrowPage.games,
                      label: 'Games',
                    ),
                    DesktopSegmentedTab(
                      value: _NarrowPage.saved,
                      label: 'Saved',
                    ),
                  ],
                  selected: page,
                  onChanged: onNarrowPage,
                ),
        // Nothing saved: the page's own Add to Repertoire is the one way in.
        actions: [
          if (openings + positions > 0) ...[
            const RepertoireStarButton(),
            Builder(
              builder: (buttonContext) {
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
                      icon: Icons.add_rounded,
                      tooltip: 'Add an opening or a position',
                      onPress: add,
                    ),
                  ),
                );
              },
            ),
          ],
        ],
        // The segments and two short controls sit beside the title on
        // every pane this layout serves; stack only when they would not.
        stackBelow: 560,
      ),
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
              const Text(
                'Follow your openings',
                style: RepertoireType.title,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'Save an opening or a position. Every game that reaches it '
                'gathers here, on every device you sign in to.',
                style: RepertoireType.note,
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
              const Text(
                'On any board, right-click and choose Save position to '
                'Repertoire.',
                style: RepertoireType.meta,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
