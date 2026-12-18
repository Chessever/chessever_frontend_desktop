import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart' show FIcons;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/my_likes_provider.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_date_gate_prompt.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_lock_reasons.dart';
import 'package:chessever/desktop/widgets/desktop_locked_content.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/library/library_table_row_style.dart';
import 'package:chessever/desktop/widgets/library/my_likes/like_tags_dialog.dart';
import 'package:chessever/desktop/widgets/library/phone_library_game_card.dart';
import 'package:chessever/desktop/widgets/library/phone_library_heart.dart';
import 'package:chessever/desktop/widgets/phone_discovery.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/web_pgn_access.dart';
import 'package:chessever/repository/library/library_repository.dart';
import 'package:chessever/repository/library/models/library_folder.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
import 'package:chessever/repository/liked_games/liked_analyses_query.dart';
import 'package:chessever/repository/liked_games/liked_games_provider.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/chessboard/models/like_tag.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever/screens/chessboard/utils/pgn_external_compat.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/save_to_library_guard.dart';
import 'package:chessever/widgets/paywall/premium_paywall_sheet.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

part 'phone_my_likes.dart';

/// Selection id the Library rail uses for the My Likes destination.
const String kMyLikesDestinationId = '__library_my_likes__';

typedef MyLikesOpenCallback =
    void Function(
      SavedAnalysis analysis,
      List<SavedAnalysis> openable, {
      bool newWindow,
    });

enum _LikeRowAction { open, openWindow, tags, copyPgn, copyTo, moveTo, remove }

enum _ExportChoice { premium, slice }

/// The My Likes destination inside the Library.
///
/// Browsing, searching, filtering, sorting, tagging and removing are free for
/// every like. Content actions (open, copy, export, copy or move into a
/// database) are free for likes from today and the previous six local days,
/// and are re-checked the moment the user takes them. Older likes stay listed,
/// drawn locked, and are never deleted.
class MyLikesView extends HookConsumerWidget {
  const MyLikesView({
    super.key,
    required this.onOpen,
    this.onPhoneBack,
    this.databaseTargets = const <LibraryFolder>[],
  });

  final MyLikesOpenCallback onOpen;
  final VoidCallback? onPhoneBack;

  /// Regular cloud databases a like can be copied or moved into.
  final List<LibraryFolder> databaseTargets;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = isCompactWebLayout(context);
    final viewAsync = ref.watch(myLikesViewProvider);
    final query = ref.watch(myLikesQueryProvider);
    final tagCounts = ref.watch(myLikesTagCountsProvider);
    final searchController = useTextEditingController(text: query.search);
    final debounce = useRef<Timer?>(null);
    final selectedId = useState<String?>(null);
    final byDay = useState(false);
    final collapsed = useState<Set<String>>(const <String>{});
    final focusNode = useFocusNode(debugLabel: 'my-likes');
    useEffect(() => () => debounce.value?.cancel(), const []);

    final data = viewAsync.valueOrNull;

    final grouped =
        byDay.value &&
        !query.hasExplicitSort &&
        data?.sections.firstOrNull?.key != kMyLikesSortedSectionKey;
    List<SavedAnalysis> visibleOrder({bool skipFolded = false}) => [
      for (final section in data?.sections ?? const [])
        if (!skipFolded || !grouped || !collapsed.value.contains(section.key))
          for (final entry in section.value) entry.analysis,
    ];

    void onSearchChanged(String value) {
      debounce.value?.cancel();
      if (phone && value.isEmpty) {
        ref.read(myLikesQueryProvider.notifier).clearSearch();
        return;
      }
      debounce.value = Timer(const Duration(milliseconds: 250), () {
        ref.read(myLikesQueryProvider.notifier).setSearch(value);
      });
    }

    void clearAll() {
      debounce.value?.cancel();
      searchController.clear();
      ref.read(myLikesQueryProvider.notifier).clearAll();
    }

    void refresh() {
      ref.invalidate(myLikesRowsProvider);
      unawaited(ref.read(likedGamesProvider.notifier).refresh());
    }

    void mostLiked() =>
        ref.read(desktopTabsProvider.notifier).open(TabKind.likes);

    Future<void> openLike(SavedAnalysis analysis, {bool newWindow = false}) =>
        _openLike(
          context,
          ref,
          analysis,
          visibleOrder(),
          onOpen,
          newWindow: newWindow,
        );

    Future<void> onRowAction(SavedAnalysis analysis, _LikeRowAction action) =>
        _handleRowAction(
          context,
          ref,
          analysis,
          action,
          visibleOrder: visibleOrder(),
          onOpen: onOpen,
          databaseTargets: databaseTargets,
        );

    KeyEventResult onKey(FocusNode _, KeyEvent event) {
      if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
        return KeyEventResult.ignored;
      }
      final order = visibleOrder(skipFolded: true);
      if (order.isEmpty) return KeyEventResult.ignored;
      final index = order.indexWhere((a) => a.id == selectedId.value);
      final key = event.logicalKey;
      if (key == LogicalKeyboardKey.arrowDown ||
          key == LogicalKeyboardKey.arrowUp) {
        final step = key == LogicalKeyboardKey.arrowDown ? 1 : -1;
        final next = (index < 0 ? 0 : index + step).clamp(0, order.length - 1);
        selectedId.value = order[next].id;
        return KeyEventResult.handled;
      }
      if (index < 0) return KeyEventResult.ignored;
      if (key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter) {
        unawaited(openLike(order[index]));
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.delete ||
          key == LogicalKeyboardKey.backspace) {
        unawaited(onRowAction(order[index], _LikeRowAction.remove));
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    final visibleTags = [
      for (final tag in kLikeTags)
        if ((tagCounts[tag.label] ?? 0) > 0 || query.tags.contains(tag.label))
          tag,
    ];

    if (phone) {
      return _PhoneMyLikes(
        view: viewAsync,
        query: query,
        tags: visibleTags,
        counts: tagCounts,
        search: searchController,
        onSearch: onSearchChanged,
        onBack: onPhoneBack,
        onClear: clearAll,
        onRefresh: refresh,
        onMostLiked: mostLiked,
        onExport: () => _exportLikes(context, ref, visibleOrder()),
        onOpen: (analysis) => openLike(analysis),
        onMore:
            (analysis) => showPhoneEventSheet(context, [
              for (final item
                  in _likeMenuEntries(
                    analysis,
                    canCopyOrMove: databaseTargets.isNotEmpty,
                  ).whereType<DesktopContextMenuItem<_LikeRowAction>>())
                if (item.enabled)
                  PhoneEventAction(
                    label: item.label,
                    icon: item.icon,
                    onPress: () => onRowAction(analysis, item.value),
                  ),
            ]),
      );
    }

    final heading = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'My Likes',
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (data != null) ...[
          const SizedBox(width: 12),
          Text(
            query.isNarrowed
                ? '${data.visibleCount} of ${data.totalLiked}'
                : data.totalLiked == 1
                ? '1 game'
                : '${data.totalLiked} games',
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 13,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
    final search = DesktopSearchField(
      controller: searchController,
      hintText: 'Search player, event or title',
      onChanged: onSearchChanged,
      onClear: () {
        debounce.value?.cancel();
        searchController.clear();
        ref.read(myLikesQueryProvider.notifier).clearSearch();
      },
    );
    final controls = [
      Builder(
        builder:
            (buttonContext) => DesktopToolbarPillButton(
              label: query.sort.label,
              icon: Icons.swap_vert_rounded,
              tooltip: 'Sort likes',
              onPress: () => _pickSort(buttonContext, ref, query),
            ),
      ),
      Builder(
        builder:
            (buttonContext) => DesktopToolbarPillButton(
              label:
                  query.structuredFilterCount == 0
                      ? 'Filters'
                      : 'Filters ${query.structuredFilterCount}',
              icon: Icons.tune_rounded,
              tabularFigures: true,
              tone:
                  query.structuredFilterCount == 0
                      ? DesktopToolbarPillTone.neutral
                      : DesktopToolbarPillTone.primary,
              tooltip: 'Filter by result or speed',
              onPress: () => _pickFilters(buttonContext, ref, query),
            ),
      ),
    ];
    final actions = [
      DesktopToolbarPillButton(
        label: 'Most liked',
        icon: Icons.leaderboard_outlined,
        tooltip: 'The games the community liked most',
        onPress: mostLiked,
      ),
      DesktopToolbarPillButton(
        label: 'Export PGN',
        icon: Icons.file_download_outlined,
        tooltip: 'Export the likes in this list as one PGN file',
        onPress:
            data == null || data.visibleCount == 0
                ? null
                : () => _exportLikes(context, ref, visibleOrder()),
      ),
    ];
    return Focus(
      focusNode: focusNode,
      onKeyEvent: onKey,
      child: ColoredBox(
        color: context.chessColors.background,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 1100;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (wide)
                        Row(
                          children: [
                            heading,
                            const SizedBox(width: 16),
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: search,
                              ),
                            ),
                            for (final button in [...controls, ...actions]) ...[
                              const SizedBox(width: 8),
                              button,
                            ],
                          ],
                        )
                      else ...[
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            heading,
                            Wrap(spacing: 8, runSpacing: 8, children: actions),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (constraints.maxWidth >= 540)
                          Row(
                            children: [
                              Expanded(child: search),
                              for (final button in controls) ...[
                                const SizedBox(width: 8),
                                button,
                              ],
                            ],
                          )
                        else
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [search, ...controls],
                          ),
                      ],
                      if (visibleTags.isNotEmpty ||
                          query.isNarrowed ||
                          (!query.hasExplicitSort &&
                              data?.isEmpty == false)) ...[
                        const SizedBox(height: 14),
                        _LikeFilters(
                          tags: visibleTags,
                          counts: tagCounts,
                          query: query,
                          onTag:
                              (label) => ref
                                  .read(myLikesQueryProvider.notifier)
                                  .toggleTag(label),
                          onClear: clearAll,
                          grouped: grouped,
                          onGroup: () => byDay.value = !byDay.value,
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
            if (data != null && data.lockedCount > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Text(
                  kIsWeb
                      ? 'Open liked games with Premium. Liking, browsing and organizing stay free.'
                      : 'Likes from the last 7 days open free. '
                          '${data.lockedCount == 1 ? '1 older like stays' : '${data.lockedCount} older likes stay'} '
                          'here, locked, until you go Premium.',
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
              ),
            Expanded(
              child: viewAsync.when(
                skipLoadingOnReload: true,
                loading:
                    () => Center(
                      child: SizedBox.square(
                        dimension: 22,
                        child: DesktopSpinner(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(
                            context.chessColors.accent,
                          ),
                        ),
                      ),
                    ),
                error:
                    (error, _) => _MyLikesMessage(
                      title: "Couldn't load your likes",
                      body: 'Check your connection and try again.',
                      actionLabel: 'Retry',
                      actionIcon: Icons.refresh_rounded,
                      onAction: refresh,
                    ),
                data: (data) {
                  if (data.isEmpty) {
                    return const _MyLikesMessage(
                      title: 'No likes yet',
                      body:
                          "Right-click any game and choose Like game to keep it here.",
                    );
                  }
                  if (data.hasNoMatches) {
                    return _MyLikesMessage(
                      title: 'No likes match',
                      body: 'Try a different search, tag or filter.',
                      actionLabel: 'Clear all',
                      actionIcon: Icons.filter_alt_off_rounded,
                      onAction: clearAll,
                    );
                  }
                  return _MyLikesList(
                    grouped: grouped,
                    data: data,
                    selectedId: selectedId.value,
                    collapsed: collapsed.value,
                    onToggleSection: (key) {
                      final next = <String>{...collapsed.value};
                      if (!next.remove(key)) next.add(key);
                      collapsed.value = next;
                    },
                    onSelect: (analysis) {
                      selectedId.value = analysis.id;
                      focusNode.requestFocus();
                    },
                    onOpen: (analysis) => openLike(analysis),
                    onContextMenu: (analysis, position) async {
                      selectedId.value = analysis.id;
                      final action = await _showRowMenu(
                        context,
                        position,
                        analysis,
                        canCopyOrMove: databaseTargets.isNotEmpty,
                      );
                      if (action == null || !context.mounted) return;
                      await onRowAction(analysis, action);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _likedOnLabel(SavedAnalysis analysis) =>
    formatLikedDay(likedAtOf(analysis));

Future<bool> _admitLikeContentAction(
  BuildContext context,
  WidgetRef ref,
  SavedAnalysis analysis,
  DesktopAction action,
) {
  return resolveDesktopDateGate(
    context,
    evaluate:
        () => likedGameDecision(
          analysis,
          action,
          subscription: ref.read(subscriptionProvider),
          entitlement: ref.read(desktopEntitlementProvider),
        ),
    title: 'This like is from before the last 7 days',
    body:
        'The free plan opens, copies and exports likes from today and the 6 '
        'days before. You liked this game on ${_likedOnLabel(analysis)}. '
        'Premium opens your full like history.',
  );
}

Future<void> _openLike(
  BuildContext context,
  WidgetRef ref,
  SavedAnalysis analysis,
  List<SavedAnalysis> visibleOrder,
  MyLikesOpenCallback onOpen, {
  bool newWindow = false,
}) async {
  if (analysis.id.isEmpty) return;
  final admitted = await _admitLikeContentAction(
    context,
    ref,
    analysis,
    DesktopAction.openContent,
  );
  if (!admitted || !context.mounted) return;
  // Recomputed now, not when the list was drawn, so the board's game list
  // never carries a like that crossed the window since.
  final openable = openableLikedAnalyses(
    visibleOrder,
    subscription: ref.read(subscriptionProvider),
    entitlement: ref.read(desktopEntitlementProvider),
  );
  onOpen(analysis, openable, newWindow: newWindow);
}

Future<void> _handleRowAction(
  BuildContext context,
  WidgetRef ref,
  SavedAnalysis analysis,
  _LikeRowAction action, {
  required List<SavedAnalysis> visibleOrder,
  required MyLikesOpenCallback onOpen,
  required List<LibraryFolder> databaseTargets,
}) async {
  switch (action) {
    case _LikeRowAction.open:
      await _openLike(context, ref, analysis, visibleOrder, onOpen);
    case _LikeRowAction.openWindow:
      await _openLike(
        context,
        ref,
        analysis,
        visibleOrder,
        onOpen,
        newWindow: true,
      );
    case _LikeRowAction.tags:
      final likeId = analysis.sourceGameId;
      if (likeId == null || likeId.isEmpty) return;
      if (isCompactWebLayout(context)) {
        _showPhoneTags(context, likeId);
        return;
      }
      await showLikeTagsDialog(context, likeId);
    case _LikeRowAction.copyPgn:
      if (!await ensureWebPgnAccess(context, importing: false)) return;
      if (!context.mounted) return;
      if (!await _admitLikeContentAction(
        context,
        ref,
        analysis,
        DesktopAction.copy,
      )) {
        return;
      }
      await Clipboard.setData(
        ClipboardData(
          text: toExternalCompatiblePgn(exportGameToPgn(analysis.chessGame)),
        ),
      );
      if (context.mounted) showDesktopToast(context, 'PGN copied');
    case _LikeRowAction.copyTo:
    case _LikeRowAction.moveTo:
      await _copyOrMoveLike(
        context,
        ref,
        analysis,
        move: action == _LikeRowAction.moveTo,
        targets: databaseTargets,
      );
    case _LikeRowAction.remove:
      final removed = await ref
          .read(likedGamesProvider.notifier)
          .removeAnalysis(analysis);
      if (!context.mounted) return;
      showDesktopToast(
        context,
        removed ? 'Removed from My Likes' : "Couldn't remove this like.",
        error: !removed,
      );
  }
}

/// Copying or moving a like into a regular database is a content action (the
/// Likes window applies) and it creates a counted saved game, so capacity is
/// checked before anything is written. A move is checked exactly like a copy:
/// the row leaves the uncounted Likes collection and starts counting.
Future<void> _copyOrMoveLike(
  BuildContext context,
  WidgetRef ref,
  SavedAnalysis analysis, {
  required bool move,
  required List<LibraryFolder> targets,
}) async {
  if (analysis.id.isEmpty || targets.isEmpty) return;
  if (!await _admitLikeContentAction(
    context,
    ref,
    analysis,
    DesktopAction.save,
  )) {
    return;
  }
  if (!context.mounted) return;
  final target = await _pickDatabase(
    context,
    targets,
    title: move ? 'Move to database' : 'Save a copy to database',
  );
  if (target == null || target.isLikedGames || !context.mounted) return;
  if (!await canSaveMoreGames(context, gamesToAdd: 1)) return;
  if (!context.mounted) return;

  final repo = ref.read(libraryRepositoryProvider);
  try {
    if (move) {
      await repo.moveAnalysisToFolder(analysis.id, target.id);
      await ref.read(likedGamesProvider.notifier).refresh();
    } else {
      await repo.createSavedAnalysis(
        analysis.copyWith(id: '', folderId: target.id),
      );
    }
    if (!context.mounted) return;
    showDesktopToast(
      context,
      move
          ? 'Moved to ${target.displayName}'
          : 'Copied to ${target.displayName}',
    );
  } catch (_) {
    if (!context.mounted) return;
    showDesktopToast(
      context,
      move ? "Couldn't move this game." : "Couldn't copy this game.",
      error: true,
    );
  }
}

Future<void> _exportLikes(
  BuildContext context,
  WidgetRef ref,
  List<SavedAnalysis> visible,
) async {
  List<SavedAnalysis>? allLikes;
  if (kIsWeb) {
    try {
      allLikes = await ref.read(likedGamesProvider.future);
    } catch (_) {
      if (context.mounted) {
        showDesktopToast(
          context,
          "Couldn't load your likes. Try again.",
          error: true,
        );
      }
      return;
    }
    if (!context.mounted) return;
  }
  LikedGamesExportSlice evaluate() => likedGamesExportSlice(
    visible,
    subscription: ref.read(subscriptionProvider),
    entitlement: ref.read(desktopEntitlementProvider),
    allLikes: allLikes,
  );

  var slice = evaluate();
  if (slice.undetermined > 0) {
    showDesktopToast(
      context,
      "Couldn't confirm your membership. Check your connection and try again.",
      error: true,
    );
    return;
  }
  var toExport = slice.accessible;
  if (slice.locked > 0) {
    final choice = await showDesktopDialog<_ExportChoice>(
      context,
      builder:
          (_) => _ExportSliceDialog(
            accessible: slice.accessible.length,
            locked: slice.locked,
          ),
    );
    if (choice == null || !context.mounted) return;
    if (choice == _ExportChoice.premium) {
      await showPremiumPaywallSheet(
        context: context,
        desktopDecision: const DesktopAccessDecision(
          DesktopAccess.premiumRequired,
          DesktopAccessReason.premiumLikesOutsideWindow,
        ),
      );
      if (!context.mounted) return;
      // Re-evaluated after the sheet: a purchase exports everything, a
      // declined upgrade exports the free slice (latest 20 on the web).
      slice = evaluate();
      if (slice.undetermined > 0) {
        showDesktopToast(
          context,
          "Couldn't confirm your membership. Try the export again.",
          error: true,
        );
        return;
      }
    }
    toExport = slice.accessible;
  }
  if (toExport.isEmpty) {
    showDesktopToast(context, 'Nothing to export.');
    return;
  }

  final pgn = [
    for (final analysis in toExport) exportGameToPgn(analysis.chessGame).trim(),
  ].where((text) => text.isNotEmpty).join('\n\n');
  try {
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Export My Likes as PGN',
      fileName: 'my_likes.pgn',
      bytes: Uint8List.fromList(utf8.encode('$pgn\n')),
      mimeType: 'application/x-chess-pgn',
      darwinOptions: const DarwinOptions(saveExtensions: ['pgn']),
      windowsOptions: const WindowsOptions(saveExtensions: ['pgn']),
      linuxOptions: const LinuxOptions(saveExtensions: ['pgn']),
    );
    if (saved == null) return;
    if (!context.mounted) return;
    showDesktopToast(
      context,
      toExport.length == 1
          ? 'Exported 1 game'
          : 'Exported ${toExport.length} games',
    );
  } catch (_) {
    if (!context.mounted) return;
    showDesktopToast(context, "Couldn't write the PGN file.", error: true);
  }
}

Future<_LikeRowAction?> _showRowMenu(
  BuildContext context,
  Offset position,
  SavedAnalysis analysis, {
  required bool canCopyOrMove,
}) {
  return showDesktopContextMenu<_LikeRowAction>(
    context: context,
    position: position,
    width: 248,
    entries: _likeMenuEntries(analysis, canCopyOrMove: canCopyOrMove),
  );
}

List<DesktopContextMenuEntry<_LikeRowAction>> _likeMenuEntries(
  SavedAnalysis analysis, {
  required bool canCopyOrMove,
}) {
  final hasLikeId = analysis.sourceGameId?.isNotEmpty == true;
  return [
    const DesktopContextMenuItem(
      value: _LikeRowAction.open,
      icon: Icons.open_in_new_rounded,
      label: 'Open in board',
    ),
    const DesktopContextMenuItem(
      value: _LikeRowAction.openWindow,
      icon: Icons.open_in_new_rounded,
      label: 'Open in new window',
    ),
    const DesktopContextMenuDivider(),
    DesktopContextMenuItem(
      value: _LikeRowAction.tags,
      icon: Icons.sell_outlined,
      label: 'Edit tags',
      enabled: hasLikeId,
    ),
    const DesktopContextMenuItem(
      value: _LikeRowAction.copyPgn,
      icon: Icons.content_copy_rounded,
      label: 'Copy PGN',
    ),
    DesktopContextMenuItem(
      value: _LikeRowAction.copyTo,
      icon: Icons.library_add_outlined,
      label: 'Save a copy to database',
      enabled: canCopyOrMove,
    ),
    DesktopContextMenuItem(
      value: _LikeRowAction.moveTo,
      icon: Icons.drive_file_move_outline,
      label: 'Move to database',
      enabled: canCopyOrMove,
    ),
    const DesktopContextMenuDivider(),
    const DesktopContextMenuItem(
      value: _LikeRowAction.remove,
      icon: Icons.heart_broken_outlined,
      label: 'Remove like',
      destructive: true,
    ),
  ];
}

Future<void> _pickSort(
  BuildContext context,
  WidgetRef ref,
  LikedAnalysesQuery query,
) async {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null) return;
  final origin = box.localToGlobal(Offset(0, box.size.height + 4));
  final picked = await showDesktopContextMenu<LikedGamesSort>(
    context: context,
    position: origin,
    width: 220,
    entries: [
      for (final sort in LikedGamesSort.values)
        DesktopContextMenuItem(
          value: sort,
          icon:
              sort == query.sort
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
          label: sort.label,
        ),
    ],
  );
  if (picked != null) ref.read(myLikesQueryProvider.notifier).setSort(picked);
}

Future<void> _pickFilters(
  BuildContext context,
  WidgetRef ref,
  LikedAnalysesQuery query,
) async {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null) return;
  final origin = box.localToGlobal(Offset(0, box.size.height + 4));
  final picked = await showDesktopContextMenu<Object>(
    context: context,
    position: origin,
    width: 220,
    entries: [
      for (final result in LikedGamesResultFilter.values)
        DesktopContextMenuItem<Object>(
          value: result,
          icon:
              result == query.result
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
          label: result.label,
        ),
      const DesktopContextMenuDivider<Object>(),
      for (final speed in LikedGamesTimeControlFilter.values)
        DesktopContextMenuItem<Object>(
          value: speed,
          icon:
              speed == query.timeControl
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
          label: speed.label,
        ),
    ],
  );
  final notifier = ref.read(myLikesQueryProvider.notifier);
  if (picked is LikedGamesResultFilter) notifier.setResult(picked);
  if (picked is LikedGamesTimeControlFilter) notifier.setTimeControl(picked);
}

Future<LibraryFolder?> _pickDatabase(
  BuildContext context,
  List<LibraryFolder> targets, {
  required String title,
}) {
  return showDesktopDialog<LibraryFolder>(
    context,
    builder: (_) => _DatabasePickerDialog(title: title, targets: targets),
  );
}

/// Keep the most used tags in reach, in the familiar catalogue order.
/// An active filter always stays visible when the strip is folded.
class _LikeFilters extends HookWidget {
  const _LikeFilters({
    required this.tags,
    required this.counts,
    required this.query,
    required this.onTag,
    required this.onClear,
    required this.grouped,
    required this.onGroup,
  });

  final List<LikeTag> tags;
  final Map<String, int> counts;
  final LikedAnalysesQuery query;
  final ValueChanged<String> onTag;
  final VoidCallback onClear;
  final bool grouped;
  final VoidCallback onGroup;

  @override
  Widget build(BuildContext context) {
    final expanded = useState(false);
    final ranked = [...tags]..sort((a, b) {
      final order = (counts[b.label] ?? 0).compareTo(counts[a.label] ?? 0);
      return order == 0 ? tags.indexOf(a).compareTo(tags.indexOf(b)) : order;
    });
    return LayoutBuilder(
      builder: (context, constraints) {
        final limit = ((constraints.maxWidth - 290) / 146).floor().clamp(1, 7);
        final quick = ranked.take(limit).toSet();
        final strip = Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final tag in tags)
              if (expanded.value ||
                  quick.contains(tag) ||
                  query.tags.contains(tag.label))
                _QuickTag(
                  tag: tag,
                  count: counts[tag.label] ?? 0,
                  active: query.tags.contains(tag.label),
                  onTap: () => onTag(tag.label),
                ),
            if (tags.length > limit)
              DesktopToolbarPillButton(
                label: expanded.value ? 'Fewer tags' : 'More tags',
                icon:
                    expanded.value
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                height: 32,
                onPress: () => expanded.value = !expanded.value,
              ),
            if (query.isNarrowed)
              DesktopToolbarPillButton(
                label: 'Clear all',
                icon: Icons.close_rounded,
                height: 32,
                onPress: onClear,
              ),
          ],
        );
        if (query.hasExplicitSort) return strip;
        final toggle = DesktopToolbarPillButton(
          label: 'Group by day',
          icon: Icons.calendar_today_outlined,
          height: 32,
          tone:
              grouped
                  ? DesktopToolbarPillTone.primary
                  : DesktopToolbarPillTone.neutral,
          onPress: onGroup,
        );
        if (constraints.maxWidth < 540) {
          return Wrap(spacing: 8, runSpacing: 8, children: [strip, toggle]);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Expanded(child: strip), const SizedBox(width: 12), toggle],
        );
      },
    );
  }
}

class _QuickTag extends StatelessWidget {
  const _QuickTag({
    required this.tag,
    required this.count,
    required this.active,
    required this.onTap,
  });
  final LikeTag tag;
  final int count;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: active,
      child: DesktopTappable(
        onPress: onTap,
        hoverColor: context.chessColors.hover,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          height: 32,
          decoration: BoxDecoration(
            color:
                active
                    ? tag.color.withValues(alpha: .14)
                    : context.chessColors.foreground.withValues(alpha: .04),
            border: Border.all(
              color:
                  active
                      ? tag.color.withValues(alpha: .55)
                      : Colors.transparent,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                active ? Icons.check_rounded : tag.icon,
                size: 15,
                color: tag.color,
              ),
              const SizedBox(width: 7),
              Text(
                tag.label,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                '$count',
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 11,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MyLikesList extends StatelessWidget {
  const _MyLikesList({
    required this.grouped,
    required this.data,
    required this.selectedId,
    required this.collapsed,
    required this.onToggleSection,
    required this.onSelect,
    required this.onOpen,
    required this.onContextMenu,
  });

  final MyLikesData data;
  final bool grouped;
  final String? selectedId;
  final Set<String> collapsed;
  final ValueChanged<String> onToggleSection;
  final ValueChanged<SavedAnalysis> onSelect;
  final ValueChanged<SavedAnalysis> onOpen;
  final void Function(SavedAnalysis analysis, Offset position) onContextMenu;

  @override
  Widget build(BuildContext context) {
    // Use one lazy list in table mode, even across years of one-game days.
    final sections =
        grouped
            ? data.sections
            : [
              MapEntry(kMyLikesSortedSectionKey, [
                for (final section in data.sections) ...section.value,
              ]),
            ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          const _MyLikesColumnsHeader(),
          Expanded(
            child: DesktopScrollHost(
              child: CustomScrollView(
                slivers: [
                  for (final section in sections) ...[
                    if (grouped)
                      SliverToBoxAdapter(
                        child: _MyLikesDayHeader(
                          label: formatLikedDateHeader(section.key),
                          count: section.value.length,
                          collapsed: collapsed.contains(section.key),
                          onToggle: () => onToggleSection(section.key),
                        ),
                      ),
                    if (!grouped || !collapsed.contains(section.key))
                      SliverList.builder(
                        itemCount: section.value.length,
                        itemBuilder: (context, index) {
                          final entry = section.value[index];
                          return _MyLikesRow(
                            entry: entry,
                            showFullDate: !grouped,
                            selected: entry.analysis.id == selectedId,
                            onSelect: () => onSelect(entry.analysis),
                            onOpen: () => onOpen(entry.analysis),
                            onContextMenu:
                                (position) =>
                                    onContextMenu(entry.analysis, position),
                          );
                        },
                      ),
                  ],
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const double _kLockColumn = 24;
TextStyle _headerStyle(BuildContext context) => TextStyle(
  color: context.chessColors.secondary,
  fontSize: 12,
  fontWeight: FontWeight.w600,
);

class _MyLikesColumnsHeader extends StatelessWidget {
  const _MyLikesColumnsHeader();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(3 + _kLockColumn, 10, 12, 10),
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        borderRadius: BorderRadius.circular(8),
      ),
      child: DefaultTextStyle.merge(
        style: _headerStyle(context),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        child: const _LikeCells(
          header: true,
          white: Text('White'),
          black: Text('Black'),
          result: Center(child: Text('Result')),
          event: Text('Event'),
          eco: Center(child: Text('ECO')),
          tags: Text('Tags'),
          liked: Text('Liked', textAlign: TextAlign.right),
        ),
      ),
    );
  }
}

/// One layout for headings and rows. With both sidebars open, put White
/// above Black, then move event details below the pair on the smallest panes.
class _LikeCells extends StatelessWidget {
  const _LikeCells({
    required this.white,
    required this.black,
    required this.result,
    required this.event,
    required this.eco,
    required this.tags,
    required this.liked,
    this.header = false,
  });

  final Widget white, black, result, event, eco, tags, liked;
  final bool header;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 940;
        final small = constraints.maxWidth < 570;
        const gap = SizedBox(width: 14);
        Widget pair(Widget a, Widget b) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [a, const SizedBox(height: 5), b],
        );
        final row = Row(
          children: [
            if (stacked)
              Expanded(
                flex: 5,
                child:
                    header ? const Text('White / Black') : pair(white, black),
              )
            else ...[
              Expanded(flex: 5, child: white),
              gap,
              Expanded(flex: 5, child: black),
            ],
            gap,
            SizedBox(width: 62, child: result),
            gap,
            if (!small) ...[
              Expanded(
                flex: 5,
                child: stacked && !header ? pair(event, tags) : event,
              ),
              gap,
              SizedBox(width: 48, child: eco),
              gap,
              if (!stacked) ...[Expanded(flex: 4, child: tags), gap],
            ],
            SizedBox(width: 90, child: liked),
          ],
        );
        if (!small || header) return row;
        return pair(
          row,
          Row(
            children: [
              SizedBox(width: 48, child: eco),
              gap,
              Expanded(child: event),
              gap,
              Expanded(child: tags),
            ],
          ),
        );
      },
    );
  }
}

/// Liked-at day header: a disclosure chevron in the lock column, the day, and
/// its like count. The whole 40 px row toggles the day.
class _MyLikesDayHeader extends StatefulWidget {
  const _MyLikesDayHeader({
    required this.label,
    required this.count,
    required this.collapsed,
    required this.onToggle,
  });

  final String label;
  final int count;
  final bool collapsed;
  final VoidCallback onToggle;

  @override
  State<_MyLikesDayHeader> createState() => _MyLikesDayHeaderState();
}

class _MyLikesDayHeaderState extends State<_MyLikesDayHeader> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final count = widget.count;
    return Semantics(
      button: true,
      expanded: !widget.collapsed,
      label: '${widget.label}, ${count == 1 ? '1 like' : '$count likes'}',
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onToggle,
          child: SizedBox(
            height: 40,
            child: Padding(
              // Mirrors the rows: the 3 px selection edge, then the lock
              // column, so the day lines up with the White column.
              padding: const EdgeInsets.only(left: 3, right: 12),
              child: Row(
                children: [
                  SizedBox(
                    width: _kLockColumn,
                    child: Center(
                      child: Icon(
                        widget.collapsed
                            ? Icons.keyboard_arrow_right_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color:
                            _hovered
                                ? context.chessColors.foreground
                                : context.chessColors.secondary,
                      ),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$count',
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 12.5,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MyLikesRow extends StatefulWidget {
  const _MyLikesRow({
    required this.entry,
    required this.showFullDate,
    required this.selected,
    required this.onSelect,
    required this.onOpen,
    required this.onContextMenu,
  });

  final MyLikesEntry entry;
  final bool showFullDate;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onOpen;
  final ValueChanged<Offset> onContextMenu;

  @override
  State<_MyLikesRow> createState() => _MyLikesRowState();
}

class _MyLikesRowState extends State<_MyLikesRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final md = entry.analysis.chessGame.metadata;
    String meta(String key) => (md[key]?.toString() ?? '').trim();
    final event = entry.game.eventName ?? '';
    final date = entry.likedAt;
    final now = DateTime.now();
    final liked =
        DateUtils.isSameDay(date, now)
            ? 'Today'
            : DateUtils.isSameDay(
              date,
              DateTime(now.year, now.month, now.day - 1),
            )
            ? 'Yesterday'
            : DateFormat(
              date.year == now.year ? 'MMM d' : 'MMM d, y',
            ).format(date);
    final cells = _LikeCells(
      white: LibraryTablePlayerCell(
        name: entry.game.whitePlayer.name,
        federation: entry.game.whitePlayer.federation,
        fideId: entry.game.whitePlayer.fideId,
        title: entry.game.whitePlayer.title,
        rating: meta('WhiteElo'),
      ),
      black: LibraryTablePlayerCell(
        name: entry.game.blackPlayer.name,
        federation: entry.game.blackPlayer.federation,
        fideId: entry.game.blackPlayer.fideId,
        title: entry.game.blackPlayer.title,
        rating: meta('BlackElo'),
      ),
      result: LibraryTableResultPill(
        result: meta('Result'),
        color: entry.isLocked ? context.chessColors.secondary : null,
      ),
      event: Text(
        event,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: context.chessColors.secondary, fontSize: 12.5),
      ),
      eco: LibraryTableEcoCell(eco: meta('ECO')),
      tags: _TagLine(tags: entry.analysis.tags),
      liked: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (widget.showFullDate)
            Text(
              liked,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          Text(
            DateFormat.Hm().format(date),
            style: TextStyle(
              color:
                  widget.showFullDate
                      ? context.chessColors.foreground.withValues(alpha: .55)
                      : context.chessColors.secondary,
              fontSize: 11.5,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onSelect,
        onDoubleTap: widget.onOpen,
        onSecondaryTapUp: (details) {
          widget.onSelect();
          widget.onContextMenu(details.globalPosition);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOutCubic,
          constraints: BoxConstraints(minHeight: widget.showFullDate ? 54 : 44),
          padding: const EdgeInsets.fromLTRB(0, 8, 12, 8),
          decoration: librarySelectedRowDecoration(
            context,
            selected: widget.selected,
            hovered: _hovered,
          ),
          child: Row(
            children: [
              SizedBox(
                width: _kLockColumn,
                child: Center(
                  child:
                      entry.isLocked
                          ? const DesktopLockGlyph(reason: kLikeLockedReason)
                          : null,
                ),
              ),
              Expanded(
                child: DesktopDesaturated(
                  enabled: entry.isLocked,
                  child: cells,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TagLine extends StatelessWidget {
  const _TagLine({required this.tags});

  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    if (tags.isEmpty) return const SizedBox.shrink();
    return DesktopTooltip(
      message: tags.join(' · '),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final visible =
              constraints.maxWidth >= 192 && tags.length == 2 ? 2 : 1;
          return Row(
            children: [
              for (final label in tags.take(visible)) ...[
                if (label != tags.first) const SizedBox(width: 5),
                Flexible(child: _TagBadge(label: label)),
              ],
              if (tags.length > visible)
                Padding(
                  padding: const EdgeInsets.only(left: 5),
                  child: Text(
                    '+${tags.length - visible}',
                    style: _headerStyle(context),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _TagBadge extends StatelessWidget {
  const _TagBadge({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = likeTagByLabel(label)?.color ?? context.chessColors.secondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: Color.lerp(color, context.chessColors.foreground, .20),
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _MyLikesMessage extends StatelessWidget {
  const _MyLikesMessage({
    required this.title,
    required this.body,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
  }) : assert(
         (actionLabel == null) == (actionIcon == null),
         'An action names its own icon',
       );

  final String title;
  final String body;
  final String? actionLabel;

  /// Matches the action: a reload for Retry, a filter-off for Clear all.
  final IconData? actionIcon;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 14),
              DesktopToolbarPillButton(
                label: actionLabel!,
                icon: actionIcon,
                onPress: onAction,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ExportSliceDialog extends StatelessWidget {
  const _ExportSliceDialog({required this.accessible, required this.locked});

  final int accessible;
  final int locked;

  @override
  Widget build(BuildContext context) {
    const rule =
        kIsWeb
            ? 'The free plan exports your 20 most recently liked games.'
            : 'The free plan exports likes from today and the 6 days before.';
    // Non-breaking spaces keep each count on the same line as its noun.
    if (accessible == 0) {
      return DesktopDateGateDialog(
        title:
            locked == 1
                ? 'This like needs Premium to export'
                : 'These likes need Premium to export',
        body:
            '$rule ${locked == 1 ? 'This like is' : 'All $locked likes here are'} '
            '${kIsWeb ? 'outside that set' : 'older'}. Premium exports your full like history.',
        onDismiss: () => Navigator.of(context).pop(),
        onPremium: () => Navigator.of(context).pop(_ExportChoice.premium),
      );
    }
    // The export the user asked for is the primary action; Premium is the
    // alternative and Cancel backs out.
    return DesktopDateGateDialog(
      title: 'Export $accessible of ${accessible + locked} likes?',
      body:
          '$rule Premium also exports the other '
          '$locked ${locked == 1 ? 'like' : 'likes'}.',
      dismissLabel: 'Cancel',
      onDismiss: () => Navigator.of(context).pop(),
      onPremium: () => Navigator.of(context).pop(_ExportChoice.premium),
      actionLabel: 'Export $accessible',
      onAction: () => Navigator.of(context).pop(_ExportChoice.slice),
    );
  }
}

class _DatabasePickerDialog extends StatelessWidget {
  const _DatabasePickerDialog({required this.title, required this.targets});

  final String title;
  final List<LibraryFolder> targets;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380, maxHeight: 480),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.chessColors.panel,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.chessColors.divider),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 18, 8, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                  child: Text(
                    title,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Flexible(
                  child: DesktopScrollHost(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final folder in targets)
                          _DatabasePickerRow(
                            folder: folder,
                            onTap: () => Navigator.of(context).pop(folder),
                          ),
                      ],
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

class _DatabasePickerRow extends StatefulWidget {
  const _DatabasePickerRow({required this.folder, required this.onTap});

  final LibraryFolder folder;
  final VoidCallback onTap;

  @override
  State<_DatabasePickerRow> createState() => _DatabasePickerRowState();
}

class _DatabasePickerRowState extends State<_DatabasePickerRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: _hovered ? context.chessColors.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                Icons.storage_rounded,
                size: 16,
                color:
                    _hovered
                        ? context.chessColors.foreground
                        : context.chessColors.secondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.folder.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color:
                        _hovered
                            ? context.chessColors.foreground
                            : context.chessColors.secondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
