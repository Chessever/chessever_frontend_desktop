import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/repertoire/desktop_repertoire_editor.dart';
import 'package:chessever/desktop/widgets/repertoire/phone_repertoire_editor.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/eco_openings.dart';
import 'package:chessever/widgets/search/eco_browse_tree.dart';
import 'package:chessever/widgets/search/opening_search_suggestion.dart';

part 'phone_repertoire_openings.dart';

typedef OpeningBatchResult = ({int added, Set<String> savedIds, int? room});
typedef SaveOpeningBatch =
    Future<OpeningBatchResult?> Function(
      List<OpeningSearchSelection> selections,
    );

/// Picks openings to save, as many as the reader ticks. With the field empty
/// it browses the whole opening tree ([ecoFilterBrowseTree], the phone's
/// Opening filter tree), every family collapsed; typing filters that tree
/// with the same search the field always had ([searchOpeningSuggestions]),
/// opening the branches that lead to each match. [savedIds] are the
/// [RepertoireOpening.id]s already saved: those rows read as in Repertoire
/// and cannot be ticked. [room] caps the selection for a free reader.
///
/// With [onSave], persist each batch in place. Otherwise return the selection.
Future<List<OpeningSearchSelection>> showRepertoireOpeningPicker(
  BuildContext context, {
  Set<String> savedIds = const {},
  int? room,
  SaveOpeningBatch? onSave,
}) async {
  final compact = isCompactWebLayout(context);
  return await showDesktopDialog<List<OpeningSearchSelection>>(
        context,
        builder:
            (_) => CompactWebLayout(
              enabled: compact,
              child: RepertoireOpeningPicker(
                savedIds: savedIds,
                room: room,
                onSave: onSave,
              ),
            ),
      ) ??
      const [];
}

/// The body of [showRepertoireOpeningPicker].
class RepertoireOpeningPicker extends StatefulWidget {
  const RepertoireOpeningPicker({
    super.key,
    this.savedIds = const {},
    this.room,
    this.onSave,
  });

  final Set<String> savedIds;
  final int? room;
  final SaveOpeningBatch? onSave;

  @override
  State<RepertoireOpeningPicker> createState() =>
      _RepertoireOpeningPickerState();
}

/// One line of the tree: an ECO volume's label, or an opening.
class _Row {
  const _Row.volume(String this.volume)
    : suggestion = null,
      depth = 0,
      hasChildren = false,
      expanded = false,
      matched = false,
      label = '',
      parentIndex = -1;

  const _Row.opening({
    required OpeningSearchSuggestion this.suggestion,
    required this.depth,
    required this.hasChildren,
    required this.expanded,
    required this.matched,
    required this.label,
    required this.parentIndex,
  }) : volume = null;

  final String? volume;
  final OpeningSearchSuggestion? suggestion;
  final int depth;
  final bool hasChildren;
  final bool expanded;

  /// Whether the search found this row, not only a branch leading to it.
  final bool matched;
  final String label;
  final int parentIndex;

  String? get id => suggestion?.id;
}

const double _rowExtent = 34;
const List<String> _volumes = ['A', 'B', 'C', 'D', 'E'];
const int _searchLimit = 24;

class _RepertoireOpeningPickerState extends State<RepertoireOpeningPicker> {
  final _field = TextEditingController();
  final _fieldFocus = FocusNode(debugLabel: 'Opening search');
  final _treeFocus = FocusNode(debugLabel: 'Opening tree');
  final _scroll = ScrollController();
  final _phoneSearch = GlobalKey();
  final _phoneLine = PhoneRepertoireLine();
  final _collapsedVolumes = <String>{};
  OpeningSearchSuggestion? _chosen;

  /// Ticked openings by suggestion id, in the order they were ticked.
  final _selected = <String, OpeningSearchSuggestion>{};

  /// Branches the reader opened while browsing.
  final _expanded = <String>{};

  /// While searching: branches the reader closed, and branches opened to all
  /// their children rather than only the ones leading to a match.
  final _searchClosed = <String>{};
  final _searchOpened = <String>{};

  OpeningBatchResult? _batch;
  int? get _room => _batch == null ? widget.room : _batch!.room;
  bool _saving = false;
  int _added = 0;
  final _savedKeys = <String, bool>{};

  late final Map<String, List<EcoBrowseNode>> _tree = ecoFilterBrowseTree();
  late final Map<String, EcoBrowseNode> _nodes = {
    for (final roots in _tree.values) ..._indexNodes(roots),
  };

  String _query = '';
  List<OpeningSearchSuggestion> _results = const [];
  late List<_Row> _rows = _buildRows();
  String? _cursorId;
  final _desktopLine = PhoneRepertoireLine();
  OpeningLineMatches? _boardMatches;
  bool _lastMatches = false;
  bool _roomFull = false;

  bool get _searching => _results.isNotEmpty;
  bool get _noMatch =>
      _results.isEmpty &&
      _query.trim().length >= minimumOpeningSearchCharacters;

  static Map<String, EcoBrowseNode> _indexNodes(List<EcoBrowseNode> nodes) => {
    for (final node in nodes) ...{
      node.suggestion.id: node,
      ..._indexNodes(node.children),
    },
  };

  @override
  void dispose() {
    _field.dispose();
    _fieldFocus.dispose();
    _treeFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool _isSaved(OpeningSearchSuggestion suggestion) =>
      _savedKeys[suggestion.id] ??= (_batch?.savedIds ?? widget.savedIds)
          .contains(RepertoireOpening(suggestion.selection).id);

  // ---- Rows ---------------------------------------------------------------

  /// Ticked lines the tree has no row of (a named line found by search),
  /// shown under the ECO code they belong to.
  Map<String, List<OpeningSearchSuggestion>> _selectedLinesByCode() {
    final byCode = <String, List<OpeningSearchSuggestion>>{};
    for (final suggestion in _selected.values) {
      if (_nodes.containsKey(suggestion.id)) continue;
      final anchor = _nodes[suggestion.filter.code];
      if (anchor == null) continue;
      byCode.putIfAbsent(anchor.suggestion.id, () => []).add(suggestion);
    }
    return byCode;
  }

  List<_Row> _buildRows() {
    // A single move such as e4 can match hundreds of openings. Resolve only
    // the visible rows, keeping the phone's ordering and transpositions.
    if (_boardMatches case final matches?) {
      return UnmodifiableListView(
        Iterable.generate(matches.length, (index) {
          final item = matches[index];
          return _Row.opening(
            suggestion: item,
            depth: 0,
            hasChildren: false,
            expanded: false,
            matched: true,
            label: item.fullTitle,
            parentIndex: -1,
          );
        }),
      );
    }
    final rows = <_Row>[];
    final selectedLines = _selectedLinesByCode();
    if (_searching) {
      _buildSearchRows(rows, selectedLines);
    } else if (!_noMatch) {
      for (final letter in _volumes) {
        final roots = _tree[letter];
        if (roots == null || roots.isEmpty) continue;
        rows.add(_Row.volume(letter));
        if (_collapsedVolumes.contains(letter)) continue;
        for (final root in roots) {
          _appendBrowse(rows, root, null, -1, selectedLines);
        }
      }
    }
    return rows;
  }

  void _appendBrowse(
    List<_Row> rows,
    EcoBrowseNode node,
    OpeningSearchSuggestion? parent,
    int parentIndex,
    Map<String, List<OpeningSearchSuggestion>> selectedLines,
  ) {
    final id = node.suggestion.id;
    final lines = selectedLines[id] ?? const [];
    final hasChildren = node.children.isNotEmpty || lines.isNotEmpty;
    final open = hasChildren && _expanded.contains(id);
    final index = rows.length;
    rows.add(
      _Row.opening(
        suggestion: node.suggestion,
        depth: node.depth,
        hasChildren: hasChildren,
        expanded: open,
        matched: false,
        label: _labelUnder(node.suggestion, parent),
        parentIndex: parentIndex,
      ),
    );
    if (!open) return;
    for (final child in node.children) {
      _appendBrowse(rows, child, node.suggestion, index, selectedLines);
    }
    for (final line in lines) {
      rows.add(
        _Row.opening(
          suggestion: line,
          depth: node.depth + 1,
          hasChildren: false,
          expanded: false,
          matched: false,
          label: _labelUnder(line, node.suggestion),
          parentIndex: index,
        ),
      );
    }
  }

  void _buildSearchRows(
    List<_Row> rows,
    Map<String, List<OpeningSearchSuggestion>> selectedLines,
  ) {
    final rank = <String, int>{};
    final best = <String, int>{};
    final included = <String>{};
    final foundLines = <String, List<OpeningSearchSuggestion>>{};
    final loose = <(int, OpeningSearchSuggestion)>[];

    for (var i = 0; i < _results.length; i++) {
      final result = _results[i];
      rank[result.id] = i;
      var anchor = _nodes[result.id];
      if (anchor == null) {
        // A named line: the tree stops at its ECO code, so the line hangs
        // under that code's row.
        anchor = _nodes[result.filter.code];
        if (anchor == null) {
          loose.add((i, result));
          continue;
        }
        foundLines.putIfAbsent(anchor.suggestion.id, () => []).add(result);
      }
      for (final id in [...anchor.ancestorIds, anchor.suggestion.id]) {
        included.add(id);
        best[id] = math.min(best[id] ?? i, i);
      }
    }

    // Branches are ordered by their best match, so the strongest result
    // stays on top as it was in the flat list.
    final tops = <(int, Object)>[
      for (final letter in _volumes)
        for (final root in _tree[letter] ?? const <EcoBrowseNode>[])
          if (included.contains(root.suggestion.id))
            (best[root.suggestion.id]!, root),
      for (final entry in loose) (entry.$1, entry.$2),
    ]..sort((a, b) => a.$1.compareTo(b.$1));

    void append(
      EcoBrowseNode node,
      OpeningSearchSuggestion? parent,
      int parentIndex,
    ) {
      final id = node.suggestion.id;
      final found = foundLines[id] ?? const <OpeningSearchSuggestion>[];
      final lines = [
        ...found,
        for (final line in selectedLines[id] ?? const [])
          if (!rank.containsKey(line.id)) line,
      ];
      final leading = [
        for (final child in node.children)
          if (included.contains(child.suggestion.id)) child,
      ];
      final hasChildren = node.children.isNotEmpty || lines.isNotEmpty;
      final all = _searchOpened.contains(id);
      final open =
          hasChildren &&
          !_searchClosed.contains(id) &&
          (all || leading.isNotEmpty || found.isNotEmpty);
      final index = rows.length;
      rows.add(
        _Row.opening(
          suggestion: node.suggestion,
          depth: node.depth,
          hasChildren: hasChildren,
          expanded: open,
          matched: rank.containsKey(id),
          label: _labelUnder(node.suggestion, parent),
          parentIndex: parentIndex,
        ),
      );
      if (!open) return;
      for (final child in all ? node.children : leading) {
        append(child, node.suggestion, index);
      }
      for (final line in all ? lines : found) {
        rows.add(
          _Row.opening(
            suggestion: line,
            depth: node.depth + 1,
            hasChildren: false,
            expanded: false,
            matched: rank.containsKey(line.id),
            label: _labelUnder(line, node.suggestion),
            parentIndex: index,
          ),
        );
      }
    }

    for (final (_, top) in tops) {
      if (top is EcoBrowseNode) {
        append(top, null, -1);
      } else if (top is OpeningSearchSuggestion) {
        rows.add(
          _Row.opening(
            suggestion: top,
            depth: 0,
            hasChildren: false,
            expanded: false,
            matched: true,
            label: _labelUnder(top, null),
            parentIndex: -1,
          ),
        );
      }
    }
  }

  /// The part of [suggestion]'s name its [parent] row does not already say.
  static String _labelUnder(
    OpeningSearchSuggestion suggestion,
    OpeningSearchSuggestion? parent,
  ) {
    final parts =
        suggestion.hierarchyLabel.isEmpty
            ? [suggestion.fullTitle]
            : suggestion.hierarchyLabel.split(' › ');
    if (parent == null || parent.hierarchyLabel.isEmpty) {
      return parts.join(' › ');
    }
    final parentParts = parent.hierarchyLabel.split(' › ');
    var shared = 0;
    while (shared < parts.length - 1 &&
        shared < parentParts.length &&
        parts[shared].toLowerCase() == parentParts[shared].toLowerCase()) {
      shared++;
    }
    return parts.skip(shared).join(' › ');
  }

  int get _cursorIndex =>
      _cursorId == null ? -1 : _rows.indexWhere((row) => row.id == _cursorId);

  _Row? get _cursorRow {
    final index = _cursorIndex;
    return index < 0 ? null : _rows[index];
  }

  // ---- Changes ------------------------------------------------------------

  // Opening a branch, moving the keyboard cursor, or choosing a search
  // result seeds the playable board. Hover alone never erases a draft.
  void _previewRow(_Row row) {
    _cursorId = row.id;
    final item = row.suggestion;
    if (item == null || isCompactWebLayout(context)) return;
    _desktopLine.load(item.movePath);
    if (!_desktopLine.canUndo ||
        _desktopLine.currentPly != item.movePath.length) {
      _desktopLine.load(repertoireEcoLine(item.codeLabel));
    }
  }

  void _played() {
    setState(() {
      _added = 0;
      _field.clear();
      _query = '';
      _results = const [];
      _cursorId = null;
      _roomFull = false;
      _boardMatches =
          _desktopLine.canUndo
              ? _desktopLine.matches ?? OpeningLineMatches.empty()
              : null;
      _lastMatches = (_boardMatches?.length ?? 0) > 0 && _desktopLine.retained;
      _rows = _buildRows();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _onQueryChanged(String value) {
    setState(() {
      _added = 0;
      _query = value;
      _boardMatches = null;
      _results = searchOpeningSuggestions(value, limit: _searchLimit);
      _searchClosed.clear();
      _searchOpened.clear();
      _rows = _buildRows();
      if (_searching) {
        _previewRow(_rows.firstWhere((row) => row.matched, orElse: _firstRow));
      } else {
        _cursorId = null;
      }
    });
    if (_phoneSearch.currentContext case final search?) {
      Scrollable.ensureVisible(search);
    } else if (_scroll.hasClients) {
      _scroll.jumpTo(0);
    }
  }

  _Row _firstRow() => _rows.firstWhere(
    (row) => row.suggestion != null,
    orElse: () => const _Row.volume(''),
  );

  void _toggleSelected(OpeningSearchSuggestion suggestion) {
    if (_saving || _isSaved(suggestion)) return;
    setState(() {
      _added = 0;
      if (_selected.remove(suggestion.id) == null) {
        final room = _room;
        if (room != null && _selected.length >= room) {
          _roomFull = true;
          return;
        }
        _selected[suggestion.id] = suggestion;
      }
      _roomFull = false;
      _rows = _buildRows();
    });
  }

  void _toggleExpanded(_Row row) {
    final id = row.id;
    if (id == null || !row.hasChildren) return;
    setState(() {
      if (_searching) {
        if (row.expanded) {
          _searchClosed.add(id);
          _searchOpened.remove(id);
        } else {
          _searchClosed.remove(id);
          _searchOpened.add(id);
        }
      } else if (!_expanded.remove(id)) {
        _expanded.add(id);
      }
      _rows = _buildRows();
    });
  }

  void _pressRow(_Row row) {
    setState(() => _previewRow(row));
    if (row.hasChildren) {
      _toggleExpanded(row);
    } else {
      _toggleSelected(row.suggestion!);
    }
  }

  void _moveCursor(int delta) {
    final from = _cursorIndex;
    var index = from < 0 ? (delta > 0 ? -1 : _rows.length) : from;
    do {
      index += delta;
    } while (index >= 0 &&
        index < _rows.length &&
        _rows[index].suggestion == null);
    if (index < 0) {
      // Up from the first row goes back to the field.
      if (from >= 0) {
        setState(() => _cursorId = _searching ? _cursorId : null);
        _fieldFocus.requestFocus();
        if (_scroll.hasClients) _scroll.jumpTo(0);
      }
      return;
    }
    if (index >= _rows.length) return;
    setState(() => _previewRow(_rows[index]));
    _treeFocus.requestFocus();
    _revealRow(index);
  }

  void _revealRow(int index) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final phone = _phoneSearch.currentContext != null;
    final extent = phone ? _phoneRowExtent : _rowExtent;
    final start =
        phone
            ? position.maxScrollExtent +
                position.viewportDimension -
                _rows.length * extent -
                12
            : 0.0;
    final top = start + index * extent;
    final bottom = top + extent;
    if (top < position.pixels) {
      _scroll.jumpTo(top);
    } else if (bottom > position.pixels + position.viewportDimension) {
      _scroll.jumpTo(
        math.min(bottom - position.viewportDimension, position.maxScrollExtent),
      );
    }
  }

  void _collapseOrParent() {
    final index = _cursorIndex;
    if (index < 0) return;
    final row = _rows[index];
    if (row.expanded) {
      _toggleExpanded(row);
    } else if (row.parentIndex >= 0) {
      setState(() => _previewRow(_rows[row.parentIndex]));
      _revealRow(row.parentIndex);
    }
  }

  void _expandOrChild() {
    final index = _cursorIndex;
    if (index < 0) return;
    final row = _rows[index];
    if (!row.hasChildren) return;
    if (!row.expanded) {
      _toggleExpanded(row);
    } else if (index + 1 < _rows.length &&
        _rows[index + 1].parentIndex == index) {
      setState(() => _previewRow(_rows[index + 1]));
      _revealRow(index + 1);
    }
  }

  Future<void> _submit() async {
    if (_saving || ModalRoute.of(context)?.isCurrent == false) return;
    final selections = [for (final item in _selected.values) item.selection];
    if (selections.isEmpty) {
      // Enter with no ticks adds the row under the cursor.
      final item = _cursorRow?.suggestion;
      if (item == null || _room == 0 || _isSaved(item)) return;
      selections.add(item.selection);
    }
    final save = widget.onSave;
    if (save == null) {
      Navigator.of(context).pop(selections);
      return;
    }
    setState(() {
      _saving = true;
      _added = 0;
    });
    try {
      final batch = await save(selections);
      if (!mounted || batch == null) return;
      _batch = batch;
      _added = batch.added;
      _savedKeys.clear();
      _selected.removeWhere((_, item) => _isSaved(item));
      _roomFull = false;
      _rows = _buildRows();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (!_treeFocus.hasFocus && !_fieldFocus.hasFocus) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      _moveCursor(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _moveCursor(-1);
      return KeyEventResult.handled;
    }
    // The field keeps its caret keys, space and Enter (onSubmitted).
    if (!_treeFocus.hasFocus || _fieldFocus.hasFocus) {
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _collapseOrParent();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _expandOrChild();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space) {
      final suggestion = _cursorRow?.suggestion;
      if (suggestion != null) _toggleSelected(suggestion);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _submit();
      return KeyEventResult.handled;
    }
    // Typing in the tree goes back to the field.
    final character = event.character;
    if (character != null &&
        character.length == 1 &&
        character.codeUnitAt(0) >= 0x20 &&
        character.codeUnitAt(0) != 0x7f &&
        !HardwareKeyboard.instance.isMetaPressed &&
        !HardwareKeyboard.instance.isControlPressed) {
      final text = _field.text + character;
      _field.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      _fieldFocus.requestFocus();
      _onQueryChanged(text);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ---- Build --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (isCompactWebLayout(context)) {
      return _phonePicker(
        context,
        changeLine:
            () => setState(() {
              _chosen = null;
              _roomFull = false;
              if (_query.isNotEmpty) {
                _field.clear();
                _query = '';
                _results = const [];
                _rows = _buildRows();
              }
              _cursorId = null;
            }),
        choose:
            (suggestion) => setState(() {
              _chosen = suggestion;
              if (!_phoneLine.retained) _phoneLine.load(suggestion.movePath);
              _scroll.jumpTo(0);
            }),
        fold:
            (letter) => setState(() {
              if (!_collapsedVolumes.add(letter)) {
                _collapsedVolumes.remove(letter);
              }
              _rows = _buildRows();
            }),
      );
    }
    final count = _selected.length;
    return RepertoireDialogFrame(
      width: 940,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: LayoutBuilder(
          builder: (context, bounds) {
            final stacked = bounds.maxWidth < 640;
            final boardSize = math.min(
              stacked ? bounds.maxWidth : bounds.maxWidth * .41,
              (bounds.maxHeight - DesktopRepertoireEditor.controlsHeight - 196)
                  .clamp(224.0, 380.0)
                  .toDouble(),
            );
            final bodyHeight =
                boardSize + DesktopRepertoireEditor.controlsHeight + 56;
            final board = _editor(boardSize);
            final catalogue = _catalogue();
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Add openings', style: RepertoireType.heading(context)),
                  const SizedBox(height: 4),
                  Text(
                    'Play moves to find matching openings, or search by name or ECO code. Select one or more lines to save.',
                    style: RepertoireType.meta(context),
                  ),
                  const SizedBox(height: 16),
                  if (stacked) ...[
                    Center(child: board),
                    const SizedBox(height: 12),
                    SizedBox(height: 300, child: catalogue),
                  ] else
                    SizedBox(
                      height: bodyHeight,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          board,
                          const SizedBox(width: 24),
                          Expanded(child: catalogue),
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                  Divider(height: 1, color: context.chessColors.divider),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: _footerNote(count)),
                      DesktopDialogButton(
                        label: widget.onSave == null ? 'Cancel' : 'Done',
                        onPress:
                            _saving ? null : () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 8),
                      DesktopDialogButton(
                        label: switch (count) {
                          0 => 'Add openings',
                          1 => 'Add 1 opening',
                          _ => 'Add $count openings',
                        },
                        tone: DesktopDialogButtonTone.primary,
                        onPress: count == 0 || _saving ? null : _submit,
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _catalogue() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RepertoireField(
          controller: _field,
          focusNode: _fieldFocus,
          autofocus: true,
          hint: 'Najdorf, B90 or 1.e4 c5 2.Nf3',
          onChanged: _onQueryChanged,
          onSubmitted: (_) {
            _submit();
            if (mounted) _fieldFocus.requestFocus();
          },
        ),
        const SizedBox(height: 12),
        if (_boardMatches case final matches?)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _lastMatches
                        ? 'Last matching openings'
                        : 'Matching openings',
                    style: RepertoireType.body(context),
                  ),
                ),
                Text('${matches.length}', style: RepertoireType.count(context)),
                const SizedBox(width: 12),
                DesktopDialogButton(
                  label: 'Browse all',
                  tone: DesktopDialogButtonTone.ghost,
                  onPress: () => _onQueryChanged(''),
                ),
              ],
            ),
          ),
        Expanded(child: _treeView()),
      ],
    );
  }

  Widget _footerNote(int count) {
    if (_added > 0) {
      return RepertoireAddedNote(
        _added == 1 ? 'Opening added' : '$_added openings added',
      );
    }
    final room = _room;
    if (_roomFull && room != null) {
      return Text(
        'The free plan keeps $freeRepertoireEntries entries. '
        'Premium keeps any number.',
        style: RepertoireType.meta(
          context,
        ).copyWith(color: context.chessColors.error),
      );
    }
    return Text(
      [
        '$count selected',
        if (room != null) 'room for $room on the free plan',
      ].join(' · '),
      style: RepertoireType.count(context),
    );
  }

  Widget _treeView() {
    if (_boardMatches?.length == 0) {
      return Center(
        child: Text(
          'No named opening yet. Keep playing or search for a line.',
          textAlign: TextAlign.center,
          style: RepertoireType.note(context),
        ),
      );
    }
    if (_noMatch) {
      return Center(
        child: Text(
          'No opening matches "${_query.trim()}".',
          style: RepertoireType.note(context),
          textAlign: TextAlign.center,
        ),
      );
    }
    final cursor = _cursorIndex;
    return Focus(
      focusNode: _treeFocus,
      child: ListView.builder(
        controller: _scroll,
        physics: const DesktopScrollPhysics(),
        itemCount: _rows.length,
        itemExtent: _rowExtent,
        itemBuilder: (context, index) {
          final row = _rows[index];
          return row.volume != null
              ? _VolumeRow(letter: row.volume!)
              : _openingRow(row, cursor: index == cursor);
        },
      ),
    );
  }

  Widget _openingRow(_Row row, {required bool cursor}) {
    final suggestion = row.suggestion!;
    final saved = _isSaved(suggestion);
    final ticked = saved || _selected.containsKey(suggestion.id);
    // While searching, the rows that only lead to a match step back.
    final lead = !_searching || row.matched;
    return ExcludeFocus(
      child: DesktopTappable(
        key: ValueKey('repertoire-opening-${suggestion.id}'),
        onPress: () => _pressRow(row),
        semanticsLabel: '${suggestion.fullTitle}, ${suggestion.codeLabel}',
        borderRadius: BorderRadius.circular(6),
        hoverColor: context.chessColors.hover,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: EdgeInsets.only(
            left: 2 + math.min(row.depth, 4) * 16.0,
            right: 10,
          ),
          decoration: BoxDecoration(
            color:
                cursor
                    ? context.chessColors.hover
                    : context.chessColors.hover.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 24,
                child:
                    row.hasChildren
                        ? _Disclosure(
                          key: ValueKey(
                            'repertoire-opening-toggle-${suggestion.id}',
                          ),
                          expanded: row.expanded,
                          label: suggestion.fullTitle,
                          onPress: () {
                            setState(() => _previewRow(row));
                            _toggleExpanded(row);
                          },
                        )
                        : null,
              ),
              const SizedBox(width: 4),
              FCheckbox(
                key: ValueKey('repertoire-opening-check-${suggestion.id}'),
                value: ticked,
                enabled: !saved,
                semanticsLabel:
                    saved
                        ? '${suggestion.fullTitle}, in Repertoire'
                        : 'Select ${suggestion.fullTitle}',
                onChange: (_) {
                  setState(() => _previewRow(row));
                  _toggleSelected(suggestion);
                },
                style:
                    (style) =>
                        style.copyWith(size: 16, childPadding: EdgeInsets.zero),
              ),
              const SizedBox(width: 10),
              Expanded(child: _label(row.label, lead: lead, saved: saved)),
              if (saved) ...[
                const SizedBox(width: 10),
                Text('In Repertoire', style: RepertoireType.meta(context)),
              ],
              const SizedBox(width: 12),
              Text(
                suggestion.codeLabel,
                style: RepertoireType.count(context).copyWith(
                  color:
                      lead
                          ? context.chessColors.secondary
                          : context.chessColors.secondary.withValues(
                            alpha: 0.5,
                          ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(String label, {required bool lead, required bool saved}) {
    final base = RepertoireType.body(context).copyWith(
      color:
          lead && !saved
              ? context.chessColors.foreground
              : context.chessColors.secondary,
      fontWeight: lead ? FontWeight.w600 : FontWeight.w500,
    );
    final query = _query.trim().toLowerCase();
    final at =
        _searching && lead && query.isNotEmpty
            ? label.toLowerCase().indexOf(query)
            : -1;
    if (at < 0) {
      return Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: base,
      );
    }
    // The words the reader typed, in the heaviest weight of the row.
    final end = at + query.length;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: label.substring(0, at)),
          TextSpan(
            text: label.substring(at, end),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              decoration: TextDecoration.underline,
              decorationColor: context.chessColors.secondary,
            ),
          ),
          TextSpan(text: label.substring(end)),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: base,
    );
  }

  Widget _editor(double size) {
    final item = _cursorRow?.suggestion ?? _desktopLine.label;
    return SizedBox(
      width: size,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DesktopRepertoireEditor(
            line: _desktopLine,
            size: size,
            onChanged: _played,
          ),
          SizedBox(
            height: 56,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                item == null
                    ? (_desktopLine.canUndo
                        ? 'No named opening yet'
                        : 'Click or drag pieces to play both sides.')
                    : '${item.codeLabel}  ·  ${item.fullTitle}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:
                    item == null
                        ? RepertoireType.note(context)
                        : RepertoireType.body(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The label over one ECO volume: its name, and its code range lined up
/// with the codes of the rows below.
class _VolumeRow extends StatelessWidget {
  const _VolumeRow({required this.letter});

  final String letter;

  @override
  Widget build(BuildContext context) {
    final name = EcoOpenings.getCategory(letter)?.name ?? letter;
    return Padding(
      padding: const EdgeInsets.only(left: 8, right: 10, bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Text(
              name,
              style: RepertoireType.meta(
                context,
              ).copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          Text('${letter}00-${letter}99', style: RepertoireType.count(context)),
        ],
      ),
    );
  }
}

/// The arrow that opens and closes a branch.
class _Disclosure extends StatelessWidget {
  const _Disclosure({
    super.key,
    required this.expanded,
    required this.label,
    required this.onPress,
  });

  final bool expanded;
  final String label;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    return DesktopTappable(
      onPress: onPress,
      semanticsLabel: '${expanded ? 'Collapse' : 'Expand'} $label',
      borderRadius: BorderRadius.circular(6),
      hoverColor: context.chessColors.hover,
      child: Center(
        child: AnimatedRotation(
          turns: expanded ? 0.25 : 0,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: context.chessColors.secondary,
          ),
        ),
      ),
    );
  }
}
