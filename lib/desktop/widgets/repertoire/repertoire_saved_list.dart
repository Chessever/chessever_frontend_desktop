import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/theme/app_theme.dart';

/// The saved openings and positions, each a row that shows its own games,
/// under the row for the whole repertoire.
class RepertoireSavedList extends StatelessWidget {
  const RepertoireSavedList({
    super.key,
    required this.account,
    required this.entries,
    required this.selectedId,
    required this.subscribed,
    required this.unionOpen,
    required this.onSelect,
    required this.onRemove,
  });

  final String? account;
  final List<RepertoireEntry> entries;

  /// The entry on show; null is the whole repertoire.
  final String? selectedId;
  final bool subscribed;
  final bool unionOpen;
  final ValueChanged<String?> onSelect;
  final ValueChanged<RepertoireEntry> onRemove;

  @override
  Widget build(BuildContext context) {
    final openings = [
      for (final entry in entries)
        if (entry.isOpening) entry,
    ];
    final positions = [
      for (final entry in entries)
        if (!entry.isOpening) entry,
    ];
    Widget row(RepertoireEntry entry) => _EntryRow(
      key: ValueKey('repertoire_row:${entry.id}'),
      entry: entry,
      selected: entry.id == selectedId,
      locked: entry.isOpening && !subscribed,
      onSelect: () => onSelect(entry.id),
      onRemove: () => onRemove(entry),
    );
    return ListView(
      key: const PageStorageKey<String>('repertoire_saved_list'),
      physics: const DesktopScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 0, 12, 24),
      children: [
        _WholeRow(
          entries: entries,
          selected: selectedId == null,
          locked: !unionOpen,
          onSelect: () => onSelect(null),
        ),
        if (openings.isNotEmpty) ...[
          _SectionLabel('Openings', count: openings.length),
          for (final entry in openings) row(entry),
        ],
        if (positions.isNotEmpty) ...[
          _SectionLabel('Positions', count: positions.length),
          for (final entry in positions) row(entry),
        ],
        const SizedBox(height: 16),
        _PrivacyNote(
          allowance:
              subscribed
                  ? null
                  // Past the limit (Premium ended): everything stays, and
                  // the line says so rather than "5 of 4".
                  : entries.length > freeRepertoireEntries
                  ? '${entries.length} saved, $freeRepertoireEntries free'
                  : '${entries.length} of $freeRepertoireEntries free',
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.title, {required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 20, 8, 8),
      child: Row(
        children: [
          Text(title, style: RepertoireType.heading),
          const SizedBox(width: 8),
          Text('$count', style: RepertoireType.count),
        ],
      ),
    );
  }
}

/// The surface a selectable row sits on: the sidebar's vocabulary (a quiet
/// fill on hover, the accent tint and edge when selected).
class _RowSurface extends StatefulWidget {
  const _RowSurface({
    required this.selected,
    required this.onPress,
    required this.semanticsLabel,
    required this.child,
    this.onSecondary,
  });

  final bool selected;
  final VoidCallback onPress;
  final String semanticsLabel;
  final ValueChanged<Offset>? onSecondary;
  final Widget Function(bool hovered) child;

  @override
  State<_RowSurface> createState() => _RowSurfaceState();
}

class _RowSurfaceState extends State<_RowSurface> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final fill =
        selected
            ? kPrimaryColor.withValues(alpha: _hovered ? 0.16 : 0.10)
            : _hovered
            ? kBlack2Color
            : Colors.transparent;
    final edge =
        selected ? kPrimaryColor.withValues(alpha: 0.35) : Colors.transparent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onSecondaryTapUp:
              widget.onSecondary == null
                  ? null
                  : (details) => widget.onSecondary!(details.globalPosition),
          child: Semantics(
            selected: selected,
            child: DesktopTappable(
              onPress: widget.onPress,
              semanticsLabel: widget.semanticsLabel,
              borderRadius: BorderRadius.circular(10),
              hoverColor: Colors.transparent,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOut,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: edge),
                ),
                child: widget.child(_hovered),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The whole repertoire: its first boards as a small mosaic, and what the
/// feed holds.
class _WholeRow extends StatelessWidget {
  const _WholeRow({
    required this.entries,
    required this.selected,
    required this.locked,
    required this.onSelect,
  });

  final List<RepertoireEntry> entries;
  final bool selected;
  final bool locked;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final boards = entries.take(4).toList();
    return _RowSurface(
      selected: selected,
      onPress: onSelect,
      semanticsLabel: 'All games in your repertoire',
      child:
          (_) => Row(
            children: [
              SizedBox.square(
                dimension: 52,
                child: Wrap(
                  spacing: 2,
                  runSpacing: 2,
                  children: [
                    for (var i = 0; i < 4; i++)
                      i < boards.length
                          ? RepertoireBoard(
                            fen: boards[i].boardFen,
                            size: 25,
                            radius: 3,
                          )
                          : const SizedBox.square(
                            dimension: 25,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: kBlack3Color,
                                borderRadius: BorderRadius.all(
                                  Radius.circular(3),
                                ),
                              ),
                            ),
                          ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('All games', style: RepertoireType.body),
                    SizedBox(height: 2),
                    Text(
                      'Everything you saved, newest first',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: RepertoireType.meta,
                    ),
                  ],
                ),
              ),
              if (locked) const _LockMark(),
              // The entry rows' menu slot, so every lock sits in one column.
              const SizedBox(width: 28),
            ],
          ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    super.key,
    required this.entry,
    required this.selected,
    required this.locked,
    required this.onSelect,
    required this.onRemove,
  });

  final RepertoireEntry entry;
  final bool selected;
  final bool locked;
  final VoidCallback onSelect;
  final VoidCallback onRemove;

  Future<void> _menu(BuildContext context, Offset at) async {
    final choice = await showDesktopContextMenu<int>(
      context: context,
      position: at,
      width: 220,
      entries: [
        const DesktopContextMenuItem(
          value: 0,
          icon: Icons.view_agenda_outlined,
          label: 'See games',
        ),
        DesktopContextMenuItem(
          value: 1,
          icon: Icons.delete_outline_rounded,
          label: entry.isOpening ? 'Remove opening' : 'Remove position',
          destructive: true,
        ),
      ],
    );
    if (choice == 0) onSelect();
    if (choice == 1) onRemove();
  }

  @override
  Widget build(BuildContext context) {
    return _RowSurface(
      selected: selected,
      onPress: onSelect,
      semanticsLabel: entry.title,
      onSecondary: (at) => unawaited(_menu(context, at)),
      child:
          (hovered) => Row(
            children: [
              RepertoireBoard(
                fen: entry.boardFen,
                lastMove: entry.lastMove,
                size: 52,
                radius: 4,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: RepertoireType.body,
                    ),
                    if (entry.caption.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        entry.caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RepertoireType.meta,
                      ),
                    ],
                  ],
                ),
              ),
              if (locked) const _LockMark(),
              // The row's menu: always there for the keyboard and screen
              // readers, drawn only under the pointer or when selected.
              Opacity(
                opacity: hovered || selected ? 1 : 0,
                child: DesktopTooltip(
                  message: 'More',
                  child: Builder(
                    builder:
                        (buttonContext) => DesktopTappable(
                          semanticsLabel: 'More for ${entry.title}',
                          borderRadius: BorderRadius.circular(6),
                          onPress: () {
                            final box =
                                buttonContext.findRenderObject() as RenderBox?;
                            unawaited(
                              _menu(
                                context,
                                box == null
                                    ? Offset.zero
                                    : box.localToGlobal(
                                      Offset(0, box.size.height),
                                    ),
                              ),
                            );
                          },
                          child: const SizedBox.square(
                            dimension: 28,
                            child: Center(
                              child: Icon(
                                Icons.more_horiz_rounded,
                                size: 18,
                                color: kWhiteColor70,
                              ),
                            ),
                          ),
                        ),
                  ),
                ),
              ),
            ],
          ),
    );
  }
}

/// A Premium entry the reader cannot open yet.
class _LockMark extends StatelessWidget {
  const _LockMark();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 6),
      child: DesktopTooltip(
        message: 'Opening games are Premium',
        child: Icon(Icons.lock_outline_rounded, size: 15, color: kWhiteColor70),
      ),
    );
  }
}

class _PrivacyNote extends ConsumerWidget {
  const _PrivacyNote({this.allowance});

  /// "2 of 4 free" for a reader without Premium.
  final String? allowance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.lock_outline_rounded,
              size: 13,
              color: kWhiteColor70,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'Only you can see your repertoire'),
                  if (allowance case final free?)
                    TextSpan(
                      text: ' · $free',
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
              key: const ValueKey('repertoire_privacy_note'),
              style: RepertoireType.meta,
            ),
          ),
        ],
      ),
    );
  }
}
