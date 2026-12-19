import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/theme/app_theme.dart';

/// The saved openings and positions, each a row that shows its own games,
/// under the row for the whole repertoire.
///
/// Removing is never hidden: every row carries a More button (drawn under
/// the pointer and on focus, always on touch screens and in the browser),
/// Delete or Backspace removes the focused row, and Select (or a Cmd / Ctrl
/// or Shift click) checks several rows to remove together. Every removal
/// goes through the pane's own path and its Undo.
class RepertoireSavedList extends StatefulWidget {
  const RepertoireSavedList({
    super.key,
    required this.entries,
    this.search = '',
    required this.selectedId,
    required this.subscribed,
    required this.unionOpen,
    required this.onSelect,
    required this.onRemove,
    required this.onRemoveMany,
  });

  final List<RepertoireEntry> entries;
  final String search;

  /// The entry on show; null is the whole repertoire.
  final String? selectedId;
  final bool subscribed;
  final bool unionOpen;
  final ValueChanged<String?> onSelect;
  final ValueChanged<RepertoireEntry> onRemove;

  /// Removes the checked entries, in list order, under one Undo.
  final ValueChanged<List<RepertoireEntry>> onRemoveMany;

  @override
  State<RepertoireSavedList> createState() => _RepertoireSavedListState();
}

class _RepertoireSavedListState extends State<RepertoireSavedList> {
  // All selection and keyboard operations use the same rows we draw.
  late List<RepertoireEntry> _visible;

  List<RepertoireEntry> _filtered() =>
      widget.search.trim().isEmpty
          ? widget.entries
          : widget.entries
              .where(RepertoireSearch(widget.search).matchesEntry)
              .toList();

  /// Whether rows are being checked to remove together.
  bool _selecting = false;
  Set<String> _checked = const {};

  /// Where a Shift click's range starts.
  String? _anchor;

  /// The row holding the keyboard, if any.
  String? _focusedId;

  /// The row that takes the keyboard once a removal lands.
  String? _refocusId;

  final Map<String, FocusNode> _nodes = {};
  final _mouse = RendererBinding.instance.mouseTracker;
  late bool _mouseConnected = _mouse.mouseIsConnected;

  @override
  void initState() {
    super.initState();
    _visible = _filtered();
    _mouse.addListener(_onMouseChanged);
  }

  @override
  void didUpdateWidget(RepertoireSavedList oldWidget) {
    super.didUpdateWidget(oldWidget);
    _visible = _filtered();
    if (oldWidget.search != widget.search) {
      _anchor = null;
      _refocusId = null;
      _selecting = false;
      _checked = const {};
    }
    final ids = {for (final entry in _visible) entry.id};
    for (final id in _nodes.keys.where((id) => !ids.contains(id)).toList()) {
      _nodes.remove(id)!.dispose();
    }
    if (_checked.any((id) => !ids.contains(id))) {
      _checked = _checked.where(ids.contains).toSet();
    }
    final next = _refocusId;
    if (next != null && oldWidget.entries.length != widget.entries.length) {
      _refocusId = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _nodes[next]?.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _mouse.removeListener(_onMouseChanged);
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _onMouseChanged() {
    final connected = _mouse.mouseIsConnected;
    if (connected != _mouseConnected && mounted) {
      setState(() => _mouseConnected = connected);
    }
  }

  /// Touch screens have no hover to find the More button by, and the
  /// browser may be a phone: there it is always drawn.
  bool get _menusAlwaysShown => kIsWeb || !_mouseConnected;

  FocusNode _node(String id) =>
      _nodes.putIfAbsent(id, () => FocusNode(debugLabel: 'repertoire_row:$id'));

  void _press(RepertoireEntry entry) {
    final keys = HardwareKeyboard.instance;
    if (keys.isShiftPressed) {
      _selectRange(entry);
    } else if (keys.isMetaPressed || keys.isControlPressed) {
      _toggle(entry, keepShown: true);
    } else if (_selecting) {
      _toggle(entry);
    } else {
      _anchor = entry.id;
      widget.onSelect(entry.id);
    }
  }

  /// Checks or unchecks [entry]. A Cmd / Ctrl click that starts a selection
  /// keeps the entry on show in it, as a file list does.
  void _toggle(RepertoireEntry entry, {bool keepShown = false}) {
    final shown = widget.selectedId;
    setState(() {
      final next = {
        ..._checked,
        if (!_selecting &&
            keepShown &&
            shown != null &&
            shown != entry.id &&
            _visible.any((item) => item.id == shown))
          shown,
      };
      if (!next.remove(entry.id)) next.add(entry.id);
      _checked = next;
      _selecting = true;
      _anchor = entry.id;
    });
  }

  void _selectRange(RepertoireEntry entry) {
    final ids = [for (final item in _visible) item.id];
    final from = ids.indexOf(_anchor ?? widget.selectedId ?? entry.id);
    final to = ids.indexOf(entry.id);
    if (to < 0) return;
    final start = from < 0 ? to : from;
    final (low, high) = start <= to ? (start, to) : (to, start);
    setState(() {
      _checked = ids.sublist(low, high + 1).toSet();
      _selecting = true;
      _anchor ??= entry.id;
    });
  }

  void _beginSelecting([RepertoireEntry? first]) {
    setState(() {
      _selecting = true;
      _checked = {if (first != null) first.id};
      _anchor = first?.id;
    });
  }

  void _endSelecting() {
    setState(() {
      _selecting = false;
      _checked = const {};
    });
  }

  bool get _allChecked =>
      _visible.isNotEmpty && _checked.length == _visible.length;

  void _toggleAll() {
    setState(() {
      _checked = _allChecked ? const {} : {for (final e in _visible) e.id};
    });
  }

  /// The keyboard moves to the row after the ones leaving (or before them,
  /// at the end of the list), so Delete can be pressed again.
  void _planRefocus(Set<String> leaving) {
    final focused = _focusedId;
    if (focused == null) return;
    final ids = [for (final entry in _visible) entry.id];
    final at = ids.indexOf(focused);
    if (at < 0) return;
    _refocusId =
        ids.skip(at).where((id) => !leaving.contains(id)).firstOrNull ??
        ids
            .take(at)
            .toList()
            .reversed
            .where((id) => !leaving.contains(id))
            .firstOrNull;
  }

  void _removeOne(RepertoireEntry entry) {
    _planRefocus({entry.id});
    widget.onRemove(entry);
  }

  void _removeChecked() {
    final leaving = [
      for (final entry in _visible)
        if (_checked.contains(entry.id)) entry,
    ];
    if (leaving.isEmpty) return;
    _planRefocus(_checked);
    _endSelecting();
    widget.onRemoveMany(leaving);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    // Only a fresh press: a held Delete must not empty the list.
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      if (_selecting && _checked.isNotEmpty) {
        _removeChecked();
        return KeyEventResult.handled;
      }
      final focused =
          _visible.where((entry) => entry.id == _focusedId).firstOrNull;
      if (focused == null) return KeyEventResult.ignored;
      _removeOne(focused);
      return KeyEventResult.handled;
    }
    if (!_selecting) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.escape) {
      _endSelecting();
      return KeyEventResult.handled;
    }
    final keys = HardwareKeyboard.instance;
    if (key == LogicalKeyboardKey.keyA &&
        (keys.isMetaPressed || keys.isControlPressed)) {
      setState(() => _checked = {for (final e in _visible) e.id});
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final entries = _visible;
    final total = widget.entries.length;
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
      selected:
          _selecting
              ? _checked.contains(entry.id)
              : entry.id == widget.selectedId,
      checked: _selecting ? _checked.contains(entry.id) : null,
      locked: entry.isOpening && !widget.unionOpen,
      menuAlwaysShown: _menusAlwaysShown,
      focusNode: _node(entry.id),
      onFocusChange: (focused) {
        if (focused) {
          _focusedId = entry.id;
        } else if (_focusedId == entry.id) {
          _focusedId = null;
        }
      },
      onPress: () => _press(entry),
      onSeeGames: () {
        if (_selecting) _endSelecting();
        widget.onSelect(entry.id);
      },
      onSelectSeveral: () => _beginSelecting(entry),
      onRemove: () => _removeOne(entry),
    );
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SelectBar(
            allowance:
                widget.subscribed
                    ? null
                    // Past the limit (Premium ended): everything
                    // stays, and the line says so rather than
                    // "5 of 4".
                    : total > freeRepertoireEntries
                    ? '$total saved, '
                        '$freeRepertoireEntries free'
                    : '$total of $freeRepertoireEntries free',
            canSelect: entries.length > 1,
            selecting: _selecting,
            checked: _checked.length,
            allChecked: _allChecked,
            onBegin: _beginSelecting,
            onToggleAll: _toggleAll,
            onRemove: _removeChecked,
            onDone: _endSelecting,
          ),
          Expanded(
            child: ListView(
              key:
                  widget.search.trim().isEmpty
                      ? const PageStorageKey<String>('repertoire_saved_list')
                      : ValueKey(widget.search),
              physics: const DesktopScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              children: [
                if (entries.isEmpty)
                  Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No saved lines match your search.',
                      textAlign: TextAlign.center,
                      style: RepertoireType.note(context),
                    ),
                  ),
                if (widget.search.trim().isEmpty)
                  _WholeRow(
                    entries: entries,
                    selected: !_selecting && widget.selectedId == null,
                    locked: !widget.unionOpen,
                    // While rows are being checked the whole repertoire is
                    // not one of them.
                    onSelect: _selecting ? null : () => widget.onSelect(null),
                  ),
                if (openings.isNotEmpty) ...[
                  _SectionLabel('Openings', count: openings.length),
                  for (final entry in openings) row(entry),
                ],
                if (positions.isNotEmpty) ...[
                  _SectionLabel('Positions', count: positions.length),
                  for (final entry in positions) row(entry),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Above the list: Select, or while checking, All, Remove and Done.
class _SelectBar extends StatelessWidget {
  const _SelectBar({
    required this.allowance,
    required this.canSelect,
    required this.selecting,
    required this.checked,
    required this.allChecked,
    required this.onBegin,
    required this.onToggleAll,
    required this.onRemove,
    required this.onDone,
  });

  final String? allowance;
  final bool canSelect;
  final bool selecting;
  final int checked;
  final bool allChecked;
  final VoidCallback onBegin;
  final VoidCallback onToggleAll;
  final VoidCallback onRemove;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(width: 6);
    return Padding(
      // The rows' own edges, so the pills line up with them.
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
      child: Row(
        children: [
          if (!selecting) ...[
            Expanded(child: _PrivacyNote(allowance: allowance)),
            if (canSelect)
              DesktopToolbarPillButton(
                key: const ValueKey('repertoire_select'),
                label: 'Select',
                icon: Icons.checklist_rounded,
                tooltip: 'Select several to remove',
                height: 30,
                onPress: onBegin,
              ),
          ] else ...[
            DesktopToolbarPillButton(
              key: const ValueKey('repertoire_select_all'),
              label: allChecked ? 'None' : 'All',
              icon:
                  allChecked
                      ? Icons.deselect_rounded
                      : Icons.select_all_rounded,
              tooltip: allChecked ? 'Clear the selection' : 'Select all',
              height: 30,
              onPress: onToggleAll,
            ),
            const Spacer(),
            DesktopToolbarPillButton(
              key: const ValueKey('repertoire_remove_checked'),
              label: checked == 0 ? 'Remove' : 'Remove $checked',
              icon: Icons.delete_outline_rounded,
              tooltip:
                  checked == 0
                      ? 'Check the entries to remove'
                      : 'Remove from Repertoire (Delete)',
              tabularFigures: true,
              height: 30,
              onPress: checked == 0 ? null : onRemove,
            ),
            gap,
            // A bare mark, so the bar fits the rail beside the list.
            DesktopTooltip(
              message: 'Done (Esc)',
              child: DesktopTappable(
                key: const ValueKey('repertoire_select_done'),
                semanticsLabel: 'Done selecting',
                borderRadius: BorderRadius.circular(8),
                hoverColor: context.chessColors.hover,
                onPress: onDone,
                child: SizedBox.square(
                  dimension: 30,
                  child: Center(
                    child: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: context.chessColors.secondary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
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
          Text(title, style: RepertoireType.heading(context)),
          const SizedBox(width: 8),
          Text('$count', style: RepertoireType.count(context)),
        ],
      ),
    );
  }
}

/// The surface a selectable row sits on: the sidebar's vocabulary (a quiet
/// fill on hover, the accent tint and edge when selected, a plain edge when
/// it holds the keyboard).
class _RowSurface extends StatefulWidget {
  const _RowSurface({
    required this.selected,
    required this.onPress,
    required this.semanticsLabel,
    required this.child,
    this.onSecondary,
    this.focusNode,
    this.onFocusChange,
    this.checked,
    this.onRemove,
  });

  final bool selected;

  /// Null disables the row.
  final VoidCallback? onPress;
  final String semanticsLabel;
  final ValueChanged<Offset>? onSecondary;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocusChange;

  /// Whether the row is checked; null outside selecting.
  final bool? checked;

  /// Offered to screen readers as the row's own Remove action.
  final VoidCallback? onRemove;

  /// Builds the row; `revealed` is true under the pointer or while the row
  /// (or its More button) holds the keyboard.
  final Widget Function(bool revealed) child;

  @override
  State<_RowSurface> createState() => _RowSurfaceState();
}

class _RowSurfaceState extends State<_RowSurface> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final enabled = widget.onPress != null;
    final hovered = _hovered && enabled;
    // The keyboard's place, drawn only when the keyboard is in use.
    final showFocus =
        _focused &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    final fill =
        selected
            ? context.chessColors.accent.withValues(
              alpha: hovered ? 0.16 : 0.10,
            )
            : hovered
            ? context.chessColors.panel
            : Colors.transparent;
    final edge =
        selected
            ? context.chessColors.accent.withValues(
              alpha: showFocus ? 0.6 : 0.35,
            )
            : showFocus
            ? context.chessColors.foreground.withValues(alpha: 0.32)
            : Colors.transparent;
    final onRemove = widget.onRemove;
    final focusNode = widget.focusNode;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (focused) {
          setState(() => _focused = focused);
          widget.onFocusChange?.call(focused);
        },
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            onSecondaryTapUp:
                widget.onSecondary == null
                    ? null
                    : (details) => widget.onSecondary!(details.globalPosition),
            child: Semantics(
              selected: widget.checked == null ? selected : null,
              checked: widget.checked,
              customSemanticsActions:
                  onRemove == null
                      ? null
                      : {
                        const CustomSemanticsAction(label: 'Remove'): onRemove,
                      },
              child: DesktopTappable(
                focusNode: focusNode,
                onPress:
                    enabled
                        ? () {
                          // The row takes the keyboard, so Delete works on
                          // what was just clicked.
                          focusNode?.requestFocus();
                          widget.onPress!();
                        }
                        : null,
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
                  child: widget.child(_hovered || _focused),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The combined feed, distinct from individual position thumbnails.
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

  /// Null while rows are being checked.
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: onSelect == null ? 0.45 : 1,
      duration: const Duration(milliseconds: 140),
      child: _RowSurface(
        selected: selected,
        onPress: onSelect,
        semanticsLabel: 'All games in your repertoire',
        child:
            (_) => Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: (selected
                            ? context.chessColors.accent
                            : context.chessColors.foreground)
                        .withValues(alpha: .08),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(
                    Icons.grid_view_rounded,
                    size: 24,
                    color:
                        selected
                            ? context.chessColors.accent
                            : context.chessColors.secondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('All games', style: RepertoireType.body(context)),
                      const SizedBox(height: 2),
                      Text(
                        entries.length == 1
                            ? '1 saved line'
                            : 'All ${entries.length} saved lines',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RepertoireType.meta(context),
                      ),
                    ],
                  ),
                ),
                if (locked) const _LockMark(),
                // The entry rows' menu slot, so every lock sits in one
                // column.
                const SizedBox(width: _kMenuSlot),
              ],
            ),
      ),
    );
  }
}

/// The square at a row's end that holds its More button or its check.
const double _kMenuSlot = 28;

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    super.key,
    required this.entry,
    required this.selected,
    required this.checked,
    required this.locked,
    required this.menuAlwaysShown,
    required this.focusNode,
    required this.onFocusChange,
    required this.onPress,
    required this.onSeeGames,
    required this.onSelectSeveral,
    required this.onRemove,
  });

  final RepertoireEntry entry;
  final bool selected;

  /// Null outside selecting.
  final bool? checked;
  final bool locked;
  final bool menuAlwaysShown;
  final FocusNode focusNode;
  final ValueChanged<bool> onFocusChange;
  final VoidCallback onPress;
  final VoidCallback onSeeGames;
  final VoidCallback onSelectSeveral;
  final VoidCallback onRemove;

  String get _removeLabel =>
      entry.isOpening ? 'Remove opening' : 'Remove position';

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
        const DesktopContextMenuItem(
          value: 2,
          icon: Icons.checklist_rounded,
          label: 'Select several…',
        ),
        DesktopContextMenuItem(
          value: 1,
          icon: Icons.delete_outline_rounded,
          label: _removeLabel,
          destructive: true,
        ),
      ],
    );
    if (choice == 0) onSeeGames();
    if (choice == 1) onRemove();
    if (choice == 2) onSelectSeveral();
  }

  @override
  Widget build(BuildContext context) {
    final isChecked = checked;
    return _RowSurface(
      selected: selected,
      onPress: onPress,
      semanticsLabel: entry.title,
      focusNode: focusNode,
      onFocusChange: onFocusChange,
      checked: isChecked,
      onRemove: onRemove,
      onSecondary: (at) => unawaited(_menu(context, at)),
      child:
          (revealed) => Row(
            children: [
              RepertoireBoard(
                fen: entry.boardFen,
                lastMove: entry.lastMove,
                size: 80,
                radius: 5,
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
                      style: RepertoireType.body(context),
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
                    if (entry.moves.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      RepertoireMoveLine(moves: entry.moves),
                    ],
                  ],
                ),
              ),
              if (locked) const _LockMark(),
              if (isChecked != null)
                // The row is the control; the box only shows its state.
                ExcludeFocus(
                  child: ExcludeSemantics(
                    child: IgnorePointer(
                      child: SizedBox.square(
                        dimension: _kMenuSlot,
                        child: Center(
                          child: FCheckbox(
                            key: ValueKey('repertoire_check:${entry.id}'),
                            value: isChecked,
                            onChange: (_) {},
                            style:
                                (style) => style.copyWith(
                                  size: 16,
                                  childPadding: EdgeInsets.zero,
                                ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else
                // The row's menu: always there for the keyboard and screen
                // readers; drawn under the pointer, on focus, when selected,
                // and always where there is no pointer to hover with.
                AnimatedOpacity(
                  opacity: menuAlwaysShown || revealed || selected ? 1 : 0,
                  duration: const Duration(milliseconds: 120),
                  child: DesktopTooltip(
                    message: 'More',
                    child: Builder(
                      builder:
                          (buttonContext) => DesktopTappable(
                            semanticsLabel: 'More for ${entry.title}',
                            borderRadius: BorderRadius.circular(6),
                            hoverColor: context.chessColors.hover,
                            onPress: () {
                              final box =
                                  buttonContext.findRenderObject()
                                      as RenderBox?;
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
                            child: SizedBox.square(
                              dimension: _kMenuSlot,
                              child: Center(
                                child: Icon(
                                  Icons.more_vert_rounded,
                                  size: 18,
                                  color: context.chessColors.secondary,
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
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 6),
      child: DesktopTooltip(
        message: 'Opening games are Premium',
        child: Icon(
          Icons.lock_outline_rounded,
          size: 15,
          color: context.chessColors.secondary,
        ),
      ),
    );
  }
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote({this.allowance});

  /// "2 of 4 free" for a reader without Premium.
  final String? allowance;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.lock_outline_rounded,
              size: 13,
              color: context.chessColors.secondary,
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
              style: RepertoireType.meta(context),
            ),
          ),
        ],
      ),
    );
  }
}
