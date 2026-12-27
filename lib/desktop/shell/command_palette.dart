import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/utils/event_dates.dart';
import 'package:chessever/desktop/shell/desktop_nav_icons.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/web/web_url_sync_lifecycle.dart'
    show closeWebOverlayEntry, openWebOverlayEntry;
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/desktop_main_routes.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/utils/list_keyboard_nav.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/desktop_smart_games.dart';
import 'package:chessever/desktop/state/global_search_query.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';
import 'package:chessever/desktop/widgets/player_search_failed_notice.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/providers/supabase_combined_search_provider.dart';
import 'package:chessever/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/search/enhanced_group_broadcast_local_storage.dart';
import 'package:chessever/widgets/search/opening_search_suggestion.dart';
import 'package:chessever/widgets/search/search_result_model.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/live_indicator.dart';

/// reference-style global command palette. Opens with Cmd/Ctrl+K from
/// anywhere in the desktop shell.
///
/// Modes:
/// 1. Empty query — pane jumps + quick actions (flip board, import PGN…).
/// 2. Typed query — real Supabase search across tournaments and players via
///    [supabaseCombinedSearchProvider]. Pane jumps fall to the bottom as a
///    fallback. Country names / FIDE codes (e.g. "USA", "Norway") trigger
///    the country-players path that returns the top-rated chess players for
///    that federation. Player rows open a Player Profile tab; tournament
///    rows open a Tournament Detail tab.
class CommandPalette extends HookConsumerWidget {
  const CommandPalette({
    super.key,
    required this.onSelectPane,
    required this.onAction,
    required this.onDismiss,
    this.initialQuery = '',
  });

  final String initialQuery;

  final ValueChanged<DesktopPane> onSelectPane;
  final ValueChanged<CommandAction> onAction;
  final VoidCallback onDismiss;

  static Future<void> show(
    BuildContext context, {
    required ValueChanged<DesktopPane> onSelectPane,
    required ValueChanged<CommandAction> onAction,
    String initialQuery = '',
  }) {
    // In the browser the palette owns a Back entry: browser and Android Back
    // close it before they leave the page beneath, and a route change
    // closes it too.
    ModalRoute<void>? route;
    void close() {
      final open = route;
      final navigator = open?.navigator;
      if (open == null || navigator == null || !open.isActive) return;
      if (open.isCurrent) {
        navigator.pop();
      } else {
        navigator.removeRoute(open);
      }
    }

    final historyEntry = openWebOverlayEntry(close);
    return Navigator.of(context, rootNavigator: true)
        .push<void>(
          DesktopDialogRoute<void>(
            alignment: Alignment.topCenter,
            reduceMotion: MediaQuery.disableAnimationsOf(context),
            barrierDismissible: true,
            barrierLabel: 'Dismiss command palette',
            barrierColor: Colors.black.withValues(alpha: 0.45),
            pageBuilder: (context, _, __) {
              route ??= ModalRoute.of(context);
              return CommandPalette(
                initialQuery: initialQuery,
                onSelectPane: onSelectPane,
                onAction: onAction,
                onDismiss: () => Navigator.of(context).pop(),
              );
            },
          ),
        )
        .whenComplete(() => closeWebOverlayEntry(historyEntry));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact = isCompactWebViewport(MediaQuery.sizeOf(context));
    final query = useState(initialQuery);
    final debounced = useState(initialQuery.trim());
    final highlighted = useState<int?>(null);
    final controller = useTextEditingController.fromValue(
      TextEditingValue(
        text: initialQuery,
        selection: TextSelection.collapsed(offset: initialQuery.length),
      ),
    );
    final focusNode = useFocusNode();
    final keyboardFocus = useFocusNode(skipTraversal: true);
    final debounceTimer = useRef<Timer?>(null);
    // The reader moved the highlight, so new results leave it where it is.
    final pickedByHand = useRef(false);
    // Enter came before the results did: the best match opens when it lands.
    final openWhenReady = useRef(false);

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) focusNode.requestFocus();
      });
      return () {
        debounceTimer.value?.cancel();
      };
    }, const []);

    final paneEntries = useMemoized(_buildPaneEntries, const []);

    // 250ms debounce so we don't fire a Supabase RPC on every keystroke.
    void onQueryChanged(String value) {
      query.value = value;
      highlighted.value = null;
      pickedByHand.value = false;
      openWhenReady.value = false;
      debounceTimer.value?.cancel();
      if (value.trim().length < 2) {
        debounced.value = '';
        return;
      }
      debounceTimer.value = Timer(const Duration(milliseconds: 250), () {
        debounced.value = value.trim();
        WebEvent.searchSubmit.track(WebPlacement.search);
      });
    }

    // Pane jumps & quick actions filtered by the live query.
    final filteredPanes = _filterPanes(paneEntries, query.value);

    // Supabase results for the *debounced* query. The provider handles caching
    // and short-query bail-out, but we still gate on length here so the empty
    // state doesn't flicker between "no query" and "0 results".
    final hasRemoteQuery = debounced.value.trim().length >= 2;
    final remoteSearch =
        hasRemoteQuery
            ? ref.watch(supabaseCombinedSearchProvider(debounced.value))
            : AsyncValue<EnhancedSearchResult>.data(
              EnhancedSearchResult.empty(),
            );

    final remoteResult = remoteSearch.maybeWhen(
      data: (data) => data,
      orElse: () => EnhancedSearchResult.empty(),
    );
    final isRemoteLoading = hasRemoteQuery && remoteSearch.isLoading;
    // Pending = user typed something but the debounce hasn't released the
    // value into the provider yet. Show "searching…" so the user knows the
    // empty list isn't authoritative.
    final isRemotePending =
        query.value.trim().length >= 2 &&
        debounced.value.trim() != query.value.trim();
    // Players may be missing because the search failed, not because nobody
    // matches.
    final playersFailed =
        hasRemoteQuery &&
        !isRemotePending &&
        !isRemoteLoading &&
        (remoteSearch.hasError || remoteResult.playersFailed);

    // A person's name puts the players it matches above a long list of
    // events that only feature them.
    final playersLead = commandPalettePlayersLead(
      query: debounced.value,
      playerNames: [
        for (final p in remoteResult.playerResults.take(3))
          p.player?.name ?? p.matchedText,
      ],
      eventNames: [
        for (final t in remoteResult.tournamentResults.take(1))
          t.tournament.title,
      ],
    );

    // Build a flat ordered list of selectable rows so keyboard navigation can
    // walk across adaptive sections without caring about the current layout.
    // Display order is events first, then players (players first for a name),
    // then other command/jump rows. The initial highlight is chosen
    // separately by score.
    final flat = <_PaletteRowData>[];
    final tournamentRows = [
      for (final t in remoteResult.tournamentResults.take(10))
        _PaletteRowData.tournament(t),
    ];
    final playerRows = [
      for (final p in remoteResult.playerResults.take(10))
        _PaletteRowData.player(p),
    ];
    if (playersLead) {
      flat
        ..addAll(playerRows)
        ..addAll(tournamentRows);
    } else {
      flat
        ..addAll(tournamentRows)
        ..addAll(playerRows);
    }
    // Openings are indexed locally (the bundled ECO catalog), so they answer
    // on the live query without waiting for the remote debounce.
    final openingResults = useMemoized(
      () => searchOpeningSuggestions(query.value, limit: 6),
      [query.value],
    );
    for (final opening in openingResults) {
      flat.add(_PaletteRowData.opening(opening));
    }
    for (final entry in filteredPanes) {
      flat.add(_PaletteRowData.entry(entry));
    }

    final emptyResult =
        hasRemoteQuery &&
        !isRemotePending &&
        !isRemoteLoading &&
        !playersFailed &&
        flat.isEmpty;
    useEffect(() {
      if (emptyResult) WebEvent.searchNoResults.track(WebPlacement.search);
      return null;
    }, [emptyResult, debounced.value]);
    final rowKeys = useMemoized(
      () => List<GlobalKey>.generate(flat.length, (_) => GlobalKey()),
      [flat.length, debounced.value, filteredPanes.length],
    );

    void invokeRow(_PaletteRowData row) {
      WebEvent.searchResultSelect.track(WebPlacement.search);
      ref.read(desktopGlobalSearchQueryProvider.notifier).state = null;
      onDismiss();
      switch (row.kind) {
        case _RowKind.player:
          final player = row.player!.player;
          if (player == null) return;
          WebEvent.playerSelect.track(WebPlacement.search);
          openPlayerProfile(
            ref,
            PlayerProfileArgs(
              playerName: player.name,
              fideId: player.fideId,
              title: player.title,
              federation: player.fed,
              rating: player.rating,
              gamebasePlayerId: player.gamebasePlayerId,
              memorialSourceIdentity: player.memorialSourceIdentity,
              memorialRouteId: player.memorialRouteId,
            ),
          );
        case _RowKind.tournament:
          setActiveTournament(ref, row.tournament!.tournament);
        case _RowKind.opening:
          ref
              .read(desktopSmartEventOpenerProvider)
              .open(
                SmartEventRequest.forOpeningSelection(row.opening!.selection),
              );
        case _RowKind.entry:
          final e = row.entry!;
          switch (e.kind) {
            case _EntryKind.pane:
              onSelectPane(e.pane!);
            case _EntryKind.action:
              onAction(e.action!);
          }
      }
    }

    void openSearchResultsForQuery() {
      final value = query.value.trim();
      if (value.length < 2) return;
      debounceTimer.value?.cancel();
      if (value != debounced.value) {
        WebEvent.searchSubmit.track(WebPlacement.search);
      }
      ref.read(desktopGlobalSearchQueryProvider.notifier).state = value;
      onDismiss();
      onSelectPane(DesktopPane.tournaments);
    }

    void openHighlighted() {
      final selected = highlighted.value;
      if (selected == null || selected >= flat.length) {
        openSearchResultsForQuery();
      } else {
        invokeRow(flat[selected]);
      }
    }

    // Keys the palette acts on stop here: passed on, one Enter would also
    // press whatever holds the focus once the palette has closed.
    KeyEventResult onKey(FocusNode _, KeyEvent event) {
      if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
        return KeyEventResult.ignored;
      }
      final enter =
          event.logicalKey == LogicalKeyboardKey.enter ||
          event.logicalKey == LogicalKeyboardKey.numpadEnter;
      // In the compact palette, TextField handles the browser/IME search
      // action. One Enter must not dismiss the dialog and open two routes.
      if (compact && enter) return KeyEventResult.ignored;
      if (enter) {
        if (event is KeyRepeatEvent) return KeyEventResult.handled;
        final value = query.value.trim();
        final pending = value.length >= 2 && value != debounced.value;
        if (!pickedByHand.value && (pending || isRemoteLoading)) {
          openWhenReady.value = true;
          if (pending) {
            debounceTimer.value?.cancel();
            debounced.value = value;
            WebEvent.searchSubmit.track(WebPlacement.search);
          }
        } else {
          openHighlighted();
        }
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        onDismiss();
        return KeyEventResult.handled;
      }
      if (flat.isEmpty) return KeyEventResult.ignored;
      final before = highlighted.value;
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        highlighted.value = nextCommandPaletteHighlight(
          current: highlighted.value,
          itemCount: flat.length,
          direction: 1,
        );
      } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        highlighted.value = nextCommandPaletteHighlight(
          current: highlighted.value,
          itemCount: flat.length,
          direction: -1,
        );
      } else if (event.logicalKey == LogicalKeyboardKey.pageDown) {
        highlighted.value = pageCommandPaletteHighlight(
          current: highlighted.value,
          itemCount: flat.length,
          direction: 1,
        );
      } else if (event.logicalKey == LogicalKeyboardKey.pageUp) {
        highlighted.value = pageCommandPaletteHighlight(
          current: highlighted.value,
          itemCount: flat.length,
          direction: -1,
        );
      } else if (event.logicalKey == LogicalKeyboardKey.home) {
        highlighted.value = 0;
      } else if (event.logicalKey == LogicalKeyboardKey.end) {
        highlighted.value = flat.length - 1;
      } else {
        return KeyEventResult.ignored;
      }
      if (highlighted.value != before) pickedByHand.value = true;
      return KeyEventResult.handled;
    }

    // Keep the cursor valid, and when fresh search results arrive, start on
    // the strongest match overall instead of forcing the user to arrow first.
    useEffect(
      () {
        final selected = highlighted.value;
        if (flat.isEmpty) {
          highlighted.value = null;
        } else if (!pickedByHand.value ||
            selected == null ||
            selected >= flat.length) {
          // The phone's list, and a list led by the player the query names,
          // start at the first row.
          highlighted.value =
              compact || playersLead
                  ? 0
                  : _bestCommandPaletteInitialHighlight(flat);
        }
        if (openWhenReady.value && !isRemotePending && !isRemoteLoading) {
          openWhenReady.value = false;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) openHighlighted();
          });
        }
        return null;
      },
      [
        flat.length,
        query.value,
        debounced.value,
        remoteResult,
        isRemoteLoading,
      ],
    );

    useEffect(() {
      final selected = highlighted.value;
      if (selected == null || selected < 0 || selected >= rowKeys.length) {
        return null;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final context = rowKeys[selected].currentContext;
        if (context == null) return;
        Scrollable.ensureVisible(
          context,
          duration:
              MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : DesktopMotion.feedbackDuration,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      });
      return null;
    }, [highlighted.value, rowKeys.length]);

    final panel = Align(
      alignment: compact ? Alignment.topCenter : const Alignment(0, -0.4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 920, maxHeight: 560),
        child: Material(
          color: Colors.transparent,
          child: Focus(
            focusNode: keyboardFocus,
            onKeyEvent: onKey,
            child: Container(
              decoration: BoxDecoration(
                color: context.chessColors.panel,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.chessColors.divider),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.5),
                    blurRadius: 32,
                    offset: const Offset(0, 16),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _SearchField(
                    controller: controller,
                    focusNode: focusNode,
                    onChanged: onQueryChanged,
                    isLoading: isRemoteLoading || isRemotePending,
                    onSubmitted:
                        compact ? (_) => openSearchResultsForQuery() : null,
                    onDismiss: compact ? onDismiss : null,
                    onClear:
                        compact && query.value.isNotEmpty
                            ? () {
                              controller.clear();
                              onQueryChanged('');
                              focusNode.requestFocus();
                            }
                            : null,
                  ),
                  Divider(height: 1, color: context.chessColors.divider),
                  if (playersFailed)
                    PlayerSearchFailedNotice(
                      padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                      onRetry:
                          () => ref.invalidate(
                            supabaseCombinedSearchProvider(debounced.value),
                          ),
                    ),
                  if (!playersFailed || flat.isNotEmpty)
                    Flexible(
                      child: _buildBody(
                        remote: remoteResult,
                        openings: openingResults,
                        panes: filteredPanes,
                        query: query.value,
                        compact: compact,
                        playersLead: playersLead,
                        isLoading: isRemoteLoading || isRemotePending,
                        hasRemoteQuery: hasRemoteQuery,
                        highlighted: highlighted.value,
                        flat: flat,
                        rowKeys: rowKeys,
                        onSelect: (i) {
                          pickedByHand.value = true;
                          highlighted.value = i;
                        },
                        onOpen: invokeRow,
                      ),
                    ),
                  if (!compact) ...[
                    Divider(height: 1, color: context.chessColors.divider),
                    _PaletteFooter(
                      // The footer carries the remote search's progress, so
                      // it never covers a result row.
                      isLoading:
                          flat.isNotEmpty &&
                          (isRemoteLoading || isRemotePending),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!compact) return panel;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      minimum: const EdgeInsets.all(12),
      child: Padding(
        padding: EdgeInsets.only(
          // Without the keyboard, the panel ends above the floating dock so
          // its last rows are never drawn behind it.
          bottom: keyboard > 0 ? keyboard : commandPaletteCompactDockClearance,
        ),
        child: panel,
      ),
    );
  }

  Widget _buildBody({
    required EnhancedSearchResult remote,
    required List<OpeningSearchSuggestion> openings,
    required List<_PaletteEntry> panes,
    required String query,
    required bool compact,
    required bool playersLead,
    required bool isLoading,
    required bool hasRemoteQuery,
    int? highlighted,
    required List<_PaletteRowData> flat,
    required List<GlobalKey> rowKeys,
    required ValueChanged<int> onSelect,
    required ValueChanged<_PaletteRowData> onOpen,
  }) {
    if (flat.isEmpty) {
      if (isLoading) return const _LoadingState();
      if (hasRemoteQuery && query.trim().length >= 2) {
        return _NoResults(query: query);
      }
      return const _EmptyEntries();
    }

    final hasPlayers = remote.playerResults.isNotEmpty;
    final hasTournaments = remote.tournamentResults.isNotEmpty;
    final hasPanes = panes.isNotEmpty;
    final hasOpenings = openings.isNotEmpty;
    final hasSearchResults = hasPlayers || hasTournaments || hasOpenings;

    final sections = <_PaletteSection>[];
    _PaletteSection? events;
    _PaletteSection? players;
    if (hasTournaments) {
      events = _PaletteSection(
        label: 'Events',
        count: remote.tournamentResults.length,
        icon: Icons.emoji_events_rounded,
        children: [
          for (var i = 0; i < remote.tournamentResults.take(10).length; i++)
            _keyedRow(
              rowKeys,
              _indexOf(flat, _RowKind.tournament, i),
              _TournamentRow(
                result: remote.tournamentResults[i],
                selected: highlighted == _indexOf(flat, _RowKind.tournament, i),
                onSelect:
                    () => onSelect(_indexOf(flat, _RowKind.tournament, i)),
                onOpen:
                    () => onOpen(flat[_indexOf(flat, _RowKind.tournament, i)]),
                query: query,
              ),
            ),
        ],
      );
    }
    if (hasPlayers) {
      players = _PaletteSection(
        label: 'Players',
        count: remote.playerResults.length,
        icon: Icons.person_rounded,
        children: [
          for (var i = 0; i < remote.playerResults.take(10).length; i++)
            _keyedRow(
              rowKeys,
              _indexOf(flat, _RowKind.player, i),
              _PlayerRow(
                player: remote.playerResults[i],
                selected: highlighted == _indexOf(flat, _RowKind.player, i),
                onSelect: () => onSelect(_indexOf(flat, _RowKind.player, i)),
                onOpen: () => onOpen(flat[_indexOf(flat, _RowKind.player, i)]),
                query: query,
              ),
            ),
        ],
      );
    }
    for (final section in playersLead ? [players, events] : [events, players]) {
      if (section != null) sections.add(section);
    }
    if (hasOpenings) {
      sections.add(
        _PaletteSection(
          label: 'Openings',
          count: openings.length,
          icon: Icons.menu_book_rounded,
          children: [
            for (var i = 0; i < openings.length; i++)
              _keyedRow(
                rowKeys,
                _indexOf(flat, _RowKind.opening, i),
                _OpeningRow(
                  opening: openings[i],
                  selected: highlighted == _indexOf(flat, _RowKind.opening, i),
                  onSelect: () => onSelect(_indexOf(flat, _RowKind.opening, i)),
                  onOpen:
                      () => onOpen(flat[_indexOf(flat, _RowKind.opening, i)]),
                ),
              ),
          ],
        ),
      );
    }
    if (hasPanes) {
      sections.add(
        _PaletteSection(
          label: hasSearchResults ? 'Others' : 'Navigate',
          count: panes.length,
          icon: Icons.arrow_forward_rounded,
          children: [
            for (var i = 0; i < panes.length; i++)
              _keyedRow(
                rowKeys,
                _indexOf(flat, _RowKind.entry, i),
                _PaletteRow(
                  entry: panes[i],
                  showShortcut: !compact,
                  selected: highlighted == _indexOf(flat, _RowKind.entry, i),
                  onSelect: () => onSelect(_indexOf(flat, _RowKind.entry, i)),
                  onOpen: () => onOpen(flat[_indexOf(flat, _RowKind.entry, i)]),
                ),
              ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final useColumns = !compact && constraints.maxWidth >= 640;
        final content =
            useColumns
                ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < sections.length; i++) ...[
                      if (i > 0)
                        VerticalDivider(
                          width: 1,
                          color: context.chessColors.divider,
                        ),
                      Expanded(
                        child: _PaletteResultsList(
                          header: sections[i].header,
                          children: sections[i].children,
                        ),
                      ),
                    ],
                  ],
                )
                : _PaletteResultsList(
                  children: [
                    for (final section in sections) ...[
                      section.header,
                      ...section.children,
                    ],
                  ],
                );

        // Progress shows in the field's spinner (and the wide footer),
        // never over the rows.
        return content;
      },
    );
  }

  Widget _keyedRow(List<GlobalKey> rowKeys, int index, Widget child) {
    if (index < 0 || index >= rowKeys.length) return child;
    return KeyedSubtree(key: rowKeys[index], child: child);
  }

  /// Index of the i-th row of [kind] within the flat list. Linear scan,
  /// fine for our row counts (~30 max).
  int _indexOf(List<_PaletteRowData> flat, _RowKind kind, int nth) {
    var seen = 0;
    for (var i = 0; i < flat.length; i++) {
      if (flat[i].kind == kind) {
        if (seen == nth) return i;
        seen++;
      }
    }
    return 0;
  }
}

class _PaletteSection {
  const _PaletteSection({
    required this.label,
    required this.count,
    required this.icon,
    required this.children,
  });

  final String label;
  final int count;
  final IconData icon;
  final List<Widget> children;

  Widget get header => _SectionHeader(label: label, count: count, icon: icon);
}

class _PaletteResultsList extends StatefulWidget {
  const _PaletteResultsList({this.header, required this.children});

  final Widget? header;
  final List<Widget> children;

  @override
  State<_PaletteResultsList> createState() => _PaletteResultsListState();
}

class _PaletteResultsListState extends State<_PaletteResultsList> {
  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    _scrollController = DesktopScrollController();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final header = widget.header;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (header != null) header,
        Expanded(
          child: Scrollbar(
            controller: _scrollController,
            thumbVisibility: false,
            interactive: true,
            child: ListView(
              controller: _scrollController,
              primary: false,
              padding: const EdgeInsets.only(bottom: 12),
              children: widget.children,
            ),
          ),
        ),
      ],
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.isLoading,
    this.onSubmitted,
    this.onDismiss,
    this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final bool isLoading;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onDismiss;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final compact = onDismiss != null;
    return Padding(
      padding:
          compact
              ? const EdgeInsets.fromLTRB(14, 4, 4, 4)
              : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          if (isLoading)
            SizedBox(
              width: 18,
              height: 18,
              child: DesktopSpinner(
                fixedArc: true,
                semanticsLabel: 'Searching',
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
              ),
            )
          else
            Icon(Icons.search, size: 18, color: context.chessColors.secondary),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              textInputAction: compact ? TextInputAction.search : null,
              autofocus: true,
              cursorColor: context.chessColors.accent,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 15,
              ),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText:
                    compact
                        ? 'Search ChessEver'
                        : 'Search players, tournaments, openings, or country…',
                hintStyle: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 14,
                ),
              ),
            ),
          ),
          if (onClear != null)
            _CompactFieldButton(
              icon: Icons.backspace_outlined,
              label: 'Clear search',
              onPress: onClear!,
            ),
          if (onDismiss != null)
            _CompactFieldButton(
              icon: Icons.close_rounded,
              label: 'Close search',
              onPress: onDismiss!,
            ),
        ],
      ),
    );
  }
}

/// A phone field button: the glyph keeps the 32-point ghost button's look,
/// while the whole 44-point square takes the tap.
class _CompactFieldButton extends StatelessWidget {
  const _CompactFieldButton({
    required this.icon,
    required this.label,
    required this.onPress,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      key: ValueKey('command-palette-$label'),
      dimension: commandPaletteCompactButtonSize,
      child: DesktopTappable(
        onPress: onPress,
        semanticsLabel: label,
        borderRadius: BorderRadius.circular(8),
        hoverColor: context.chessColors.hover,
        child: Center(
          child: Icon(icon, size: 18, color: context.chessColors.secondary),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.label,
    required this.count,
    required this.icon,
  });

  final String label;
  final int count;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Row(
        children: [
          Icon(icon, size: 12, color: context.chessColors.secondary),
          const SizedBox(width: 8),
          Text(
            label.toUpperCase(),
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '· $count',
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 10,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({
    required this.player,
    required this.selected,
    required this.onSelect,
    required this.onOpen,
    required this.query,
  });

  final SearchResult player;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onOpen;
  final String query;

  @override
  Widget build(BuildContext context) {
    final p = player.player;
    if (p == null) return const SizedBox.shrink();
    return ClickCursor(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // One click opens, as in any command palette; arrow keys still
        // move the highlight first.
        onTap: onOpen,
        child: _SelectionMotion(
          selected: selected,
          builder:
              (context, t) => Container(
                margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: _selectionFill(context, t),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    _AvatarBadge(text: p.title ?? _initial(p.name)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (p.fed != null && p.fed!.isNotEmpty) ...[
                                FederationFlag(
                                  federation: p.fed,
                                  width: 16,
                                  height: 11,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                                const SizedBox(width: 8),
                              ],
                              Flexible(
                                child: Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Color.lerp(
                                      context.chessColors.secondary,
                                      context.chessColors.foreground,
                                      t,
                                    ),
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _playerSubtitle(p),
                            style: TextStyle(
                              color: context.chessColors.secondary,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (p.rating != null && p.rating! > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: context.chessColors.hover,
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(
                            color: context.chessColors.divider,
                          ),
                        ),
                        child: Text(
                          p.rating.toString(),
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 10,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
        ),
      ),
    );
  }

  String _initial(String name) {
    final parts = name.split(RegExp(r'[ ,]+')).where((p) => p.isNotEmpty);
    if (parts.isEmpty) return '?';
    return parts.first.substring(0, 1).toUpperCase();
  }

  String _playerSubtitle(SearchPlayer p) {
    final pieces = <String>[
      if (p.fed != null && p.fed!.isNotEmpty) p.fed!.toUpperCase(),
      if (p.fideId != null && p.fideId! > 0) 'FIDE ${p.fideId}',
    ];
    if (pieces.isEmpty) return 'Player';
    return pieces.join(' · ');
  }
}

class _TournamentRow extends StatelessWidget {
  const _TournamentRow({
    required this.result,
    required this.selected,
    required this.onSelect,
    required this.onOpen,
    required this.query,
  });

  final SearchResult result;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onOpen;
  final String query;

  @override
  Widget build(BuildContext context) {
    final t = result.tournament;
    return ClickCursor(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // One click opens, as in any command palette; arrow keys still
        // move the highlight first.
        onTap: onOpen,
        child: _SelectionMotion(
          selected: selected,
          builder:
              (context, sel) => Container(
                margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: _selectionFill(context, sel),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    _StatusDot(category: t.tourEventCategory),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.title,
                            style: TextStyle(
                              color: Color.lerp(
                                context.chessColors.secondary,
                                context.chessColors.foreground,
                                sel,
                              ),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _subtitle(t),
                            style: TextStyle(
                              color: context.chessColors.secondary,
                              fontSize: 12,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (t.maxAvgElo > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: context.chessColors.hover,
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(
                            color: context.chessColors.divider,
                          ),
                        ),
                        child: Text(
                          'avg ${t.maxAvgElo}',
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 10,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
        ),
      ),
    );
  }

  String _subtitle(GroupEventCardModel t) {
    final pieces = <String>[
      switch (t.tourEventCategory) {
        TourEventCategory.live => 'Live',
        TourEventCategory.ongoing => 'Ongoing',
        TourEventCategory.upcoming => 'Upcoming',
        TourEventCategory.completed => 'Completed',
      },
      if (groupEventDatesLabel(t) case final dates when dates.isNotEmpty) dates,
      if (t.location != null && t.location!.isNotEmpty) t.location!,
      if (t.timeControl.isNotEmpty) t.timeControl,
    ];
    return pieces.join(' · ');
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.category});

  final TourEventCategory category;

  @override
  Widget build(BuildContext context) {
    // Live is the shared indicator; the subtitle already says the status.
    if (category == TourEventCategory.live) {
      return const LiveIndicator.dot(size: 8, semanticLabel: null);
    }
    // Upcoming is a ring so it never reads as the (primary) Live dot.
    final upcoming = category == TourEventCategory.upcoming;
    final color = switch (category) {
      TourEventCategory.live => liveIndicatorColor(context),
      TourEventCategory.ongoing => context.chessColors.statusGreen,
      TourEventCategory.upcoming => context.chessColors.accent,
      TourEventCategory.completed => context.chessColors.metadata,
    };
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        color: upcoming ? null : color,
        shape: BoxShape.circle,
        border: upcoming ? Border.all(color: color, width: 1.5) : null,
      ),
    );
  }
}

class _AvatarBadge extends StatelessWidget {
  const _AvatarBadge({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            color: context.chessColors.accent,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _LoadingState extends StatelessWidget {
  const _LoadingState();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 160,
      child: Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: DesktopSpinner(
            fixedArc: true,
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
          ),
        ),
      ),
    );
  }
}

class _InlineLoading extends StatelessWidget {
  const _InlineLoading();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 14,
          height: 14,
          child: DesktopSpinner(
            fixedArc: true,
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
          ),
        ),
        SizedBox(width: 8),
        Text(
          'Searching…',
          style: TextStyle(color: context.chessColors.secondary, fontSize: 11),
        ),
      ],
    );
  }
}

class _NoResults extends StatelessWidget {
  const _NoResults({required this.query});
  final String query;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search_off_rounded,
              size: 28,
              color: context.chessColors.secondary,
            ),
            const SizedBox(height: 10),
            Text(
              'No matches for "$query"',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Try a player surname, an event keyword, or a country.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyEntries extends StatelessWidget {
  const _EmptyEntries();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.all(24),
      child: Center(
        child: Text(
          'No matches',
          style: TextStyle(color: context.chessColors.secondary, fontSize: 12),
        ),
      ),
    );
  }
}

class _OpeningRow extends StatelessWidget {
  const _OpeningRow({
    required this.opening,
    required this.selected,
    required this.onSelect,
    required this.onOpen,
  });

  final OpeningSearchSuggestion opening;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return ClickCursor(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // One click opens, as in any command palette; arrow keys still
        // move the highlight first.
        onTap: onOpen,
        child: _SelectionMotion(
          selected: selected,
          builder:
              (context, t) => Container(
                margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: _selectionFill(context, t),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      opening.codeLabel,
                      style: TextStyle(
                        color: Color.lerp(
                          context.chessColors.secondary,
                          context.chessColors.accent,
                          t,
                        ),
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            opening.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Color.lerp(
                                context.chessColors.secondary,
                                context.chessColors.foreground,
                                t,
                              ),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            opening.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.chessColors.secondary,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
        ),
      ),
    );
  }
}

class _PaletteRow extends StatelessWidget {
  const _PaletteRow({
    required this.entry,
    required this.showShortcut,
    required this.selected,
    required this.onSelect,
    required this.onOpen,
  });

  final _PaletteEntry entry;
  final bool showShortcut;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return ClickCursor(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // One click opens, as in any command palette; arrow keys still
        // move the highlight first.
        onTap: onOpen,
        child: _SelectionMotion(
          selected: selected,
          builder:
              (context, t) => Container(
                margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: _selectionFill(context, t),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    Icon(
                      entry.icon,
                      size: 18,
                      color: Color.lerp(
                        context.chessColors.secondary,
                        context.chessColors.accent,
                        t,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.title,
                            style: TextStyle(
                              color: Color.lerp(
                                context.chessColors.secondary,
                                context.chessColors.foreground,
                                t,
                              ),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (entry.subtitle != null)
                            Text(
                              entry.subtitle!,
                              style: TextStyle(
                                color: context.chessColors.secondary,
                                fontSize: 11,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (showShortcut && entry.shortcut != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: context.chessColors.hover,
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(
                            color: context.chessColors.divider,
                          ),
                        ),
                        child: Text(
                          entry.shortcut!,
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 10,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
        ),
      ),
    );
  }
}

/// Keep the selected colours immediate. Only the row scale interpolates,
/// without changing the scroll extent or rebuilding the contents per frame.
class _SelectionMotion extends StatelessWidget {
  const _SelectionMotion({required this.selected, required this.builder});

  final bool selected;
  final Widget Function(BuildContext context, double t) builder;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: selected && !reduce ? 1.01 : 1),
      duration: reduce ? Duration.zero : DesktopMotion.feedbackDuration,
      curve: DesktopMotion.smoothOut,
      builder:
          (_, scale, child) =>
              MotionScale(scale: reduce ? 1 : scale, child: child),
      child: builder(context, selected ? 1 : 0),
    );
  }
}

Color _selectionFill(BuildContext context, double t) =>
    context.chessColors.accent.withValues(alpha: 0.18 * t.clamp(0.0, 1.0));

class _PaletteFooter extends StatelessWidget {
  const _PaletteFooter({required this.isLoading});

  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: context.chessColors.secondary, fontSize: 11),
        child: Row(
          children: [
            const _FooterHint(label: 'Navigate', keys: ['↑', '↓']),
            const SizedBox(width: 16),
            const _FooterHint(label: 'Open', keys: ['↵']),
            const SizedBox(width: 16),
            const _FooterHint(label: 'Close', keys: ['Esc']),
            const Spacer(),
            if (isLoading) const _InlineLoading(),
          ],
        ),
      ),
    );
  }
}

class _FooterHint extends StatelessWidget {
  const _FooterHint({required this.label, required this.keys});

  final String label;
  final List<String> keys;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final k in keys) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: context.chessColors.hover,
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: context.chessColors.divider),
            ),
            child: Text(k),
          ),
          const SizedBox(width: 4),
        ],
        Text(label),
      ],
    );
  }
}

enum _EntryKind { pane, action }

enum _RowKind { player, tournament, opening, entry }

class _PaletteRowData {
  const _PaletteRowData.player(this.player)
    : kind = _RowKind.player,
      tournament = null,
      opening = null,
      entry = null;
  const _PaletteRowData.tournament(this.tournament)
    : kind = _RowKind.tournament,
      player = null,
      opening = null,
      entry = null;
  const _PaletteRowData.opening(this.opening)
    : kind = _RowKind.opening,
      player = null,
      tournament = null,
      entry = null;
  const _PaletteRowData.entry(this.entry)
    : kind = _RowKind.entry,
      player = null,
      tournament = null,
      opening = null;

  final _RowKind kind;
  final SearchResult? player;
  final SearchResult? tournament;
  final OpeningSearchSuggestion? opening;
  final _PaletteEntry? entry;
}

class _PaletteEntry {
  const _PaletteEntry.pane({
    required this.pane,
    required this.title,
    required this.icon,
    this.subtitle,
    this.shortcut,
  }) : kind = _EntryKind.pane,
       action = null;

  const _PaletteEntry.action({
    required this.action,
    required this.title,
    required this.icon,
    this.subtitle,
    this.shortcut,
  }) : kind = _EntryKind.action,
       pane = null;

  final _EntryKind kind;
  final DesktopPane? pane;
  final CommandAction? action;
  final String title;
  final String? subtitle;

  /// Material outlined icon. Pane jumps and quick actions both use the
  /// same family so the palette stays visually uniform with the sidebar.
  final IconData icon;
  final String? shortcut;
}

/// Command-palette actions that are not pane jumps. The shell decides what
/// to do with each one in a single switch — keeps the wiring centralized.
enum CommandAction {
  flipBoard,
  importPgn,
  openLocalChessFiles,
  toggleSidebar,
  openPreferences,
}

List<_PaletteEntry> _buildPaneEntries() {
  return <_PaletteEntry>[
    for (final route in desktopMainRoutes)
      _PaletteEntry.pane(
        pane: route.pane,
        title: route.paletteTitle,
        subtitle: route.paletteSubtitle,
        icon: route.icon,
        shortcut: desktopMainRouteShortcutLabel(route.pane),
      ),
    const _PaletteEntry.pane(
      pane: DesktopPane.boardEditor,
      title: 'Open Board Editor',
      icon: DesktopNavIcons.boardEditor,
    ),
    _PaletteEntry.pane(
      pane: DesktopPane.settings,
      title: 'Open Settings',
      icon: DesktopNavIcons.settings,
      shortcut: desktopPrimaryShortcutLabel(','),
    ),
    const _PaletteEntry.action(
      action: CommandAction.flipBoard,
      title: 'Flip Board',
      subtitle: 'Show the position from the other side',
      icon: Icons.flip_camera_android_rounded,
      shortcut: 'F',
    ),
    _PaletteEntry.action(
      action: CommandAction.importPgn,
      title: 'Open PGN on Board…',
      subtitle: 'Load a single .pgn as an analysis tab',
      icon: Icons.file_open_rounded,
      shortcut: desktopPrimaryShortcutLabel('O'),
    ),
    const _PaletteEntry.action(
      action: CommandAction.openLocalChessFiles,
      title: 'Import PGN in Library…',
      subtitle: 'Add local PGN files from disk',
      icon: Icons.snippet_folder_outlined,
    ),
    _PaletteEntry.action(
      action: CommandAction.toggleSidebar,
      title: 'Toggle Sidebar',
      icon: Icons.menu_open_rounded,
      shortcut: desktopPrimaryShortcutLabel('B'),
    ),
    _PaletteEntry.action(
      action: CommandAction.openPreferences,
      title: 'Preferences…',
      icon: Icons.tune_rounded,
      shortcut: desktopPrimaryShortcutLabel(','),
    ),
  ];
}

/// The phone palette's Clear and Close buttons: a full touch target.
@visibleForTesting
const double commandPaletteCompactButtonSize = 44;

/// Room the phone palette leaves above the floating dock when the keyboard
/// is down (the dock's 72 points, less the panel's 12-point margin, plus a
/// small gap).
@visibleForTesting
const double commandPaletteCompactDockClearance = 64;

/// Whether the palette lists players before events: the query reads
/// as one of the leading players' names, and the top event's own name does
/// not match it (an event found through its players, such as a weekly
/// Titled Tuesday for "Carlsen", stays below them).
@visibleForTesting
bool commandPalettePlayersLead({
  required String query,
  required List<String> playerNames,
  required List<String> eventNames,
}) {
  final tokens = _searchWords(query);
  if (tokens.isEmpty) return false;
  bool names(String text) {
    final words = _searchWords(text);
    return tokens.every((token) => words.any((w) => w.startsWith(token)));
  }

  if (!playerNames.any(names)) return false;
  return !eventNames.any(names);
}

List<String> _searchWords(String text) => text
    .toLowerCase()
    .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
    .where((word) => word.isNotEmpty)
    .toList(growable: false);

@visibleForTesting
int? nextCommandPaletteHighlight({
  required int? current,
  required int itemCount,
  required int direction,
}) {
  if (itemCount <= 0) return null;
  if (current == null) return direction >= 0 ? 0 : itemCount - 1;
  return (current + direction + itemCount) % itemCount;
}

@visibleForTesting
int? pageCommandPaletteHighlight({
  required int? current,
  required int itemCount,
  required int direction,
}) {
  if (itemCount <= 0) return null;
  final base = current ?? (direction >= 0 ? -1 : itemCount);
  return (base + (kDesktopListPageStep * direction)).clamp(0, itemCount - 1);
}

int? _bestCommandPaletteInitialHighlight(List<_PaletteRowData> rows) {
  if (rows.isEmpty) return null;
  var bestIndex = 0;
  var bestScore = double.negativeInfinity;
  for (var i = 0; i < rows.length; i++) {
    final score = switch (rows[i].kind) {
      _RowKind.tournament => rows[i].tournament?.score ?? 0,
      _RowKind.player => rows[i].player?.score ?? 0,
      // An exact ECO code or family typed into the palette is the strongest
      // possible match; otherwise remote events and players lead.
      _RowKind.opening =>
        (rows[i].opening?.score ?? 0) >= 19800 ? 1000000 : -0.5,
      _RowKind.entry => -1,
    };
    if (score > bestScore) {
      bestScore = score.toDouble();
      bestIndex = i;
    }
  }
  return bestIndex;
}

@visibleForTesting
List<String> debugCommandPaletteEntryTitles() {
  return _buildPaneEntries().map((entry) => entry.title).toList();
}

@visibleForTesting
String? debugCommandPaletteShortcutForTitle(String title, {bool? isMacOS}) {
  for (final route in desktopMainRoutes) {
    if (route.paletteTitle == title) {
      return desktopMainRouteShortcutLabel(route.pane, isMacOS: isMacOS);
    }
  }
  for (final entry in _buildPaneEntries()) {
    if (entry.title == title) return entry.shortcut;
  }
  return null;
}

@visibleForTesting
CommandAction? debugCommandPaletteActionForTitle(String title) {
  for (final entry in _buildPaneEntries()) {
    if (entry.title == title) return entry.action;
  }
  return null;
}

/// Lightweight subsequence-based fuzzy match for pane jumps. Score = shorter
/// remaining distance between matched characters wins.
List<_PaletteEntry> _filterPanes(List<_PaletteEntry> entries, String raw) {
  final query = raw.trim().toLowerCase();
  if (query.isEmpty) return entries;

  final scored = <(int score, _PaletteEntry entry)>[];
  for (final entry in entries) {
    final haystack = '${entry.title} ${entry.subtitle ?? ''}'.toLowerCase();
    final score = _subsequenceScore(haystack, query);
    if (score >= 0) scored.add((score, entry));
  }
  scored.sort((a, b) => a.$1.compareTo(b.$1));
  return scored.map((s) => s.$2).toList(growable: false);
}

int _subsequenceScore(String haystack, String needle) {
  var i = 0;
  var firstMatch = -1;
  var lastMatch = -1;
  for (var c = 0; c < haystack.length && i < needle.length; c++) {
    if (haystack[c] == needle[i]) {
      firstMatch = firstMatch == -1 ? c : firstMatch;
      lastMatch = c;
      i++;
    }
  }
  if (i < needle.length) return -1;
  return (lastMatch - firstMatch) + firstMatch;
}
