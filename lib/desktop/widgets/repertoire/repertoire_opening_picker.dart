import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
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

/// The repertoire's openings, and the free plan's room left for more (null
/// for Premium, negative for a reader above the limit).
typedef RepertoireRoom = ({List<OpeningSearchSelection> saved, int? room});

/// What one saved batch did, for the picker to show and carry on from: the
/// openings it [added] and [removed] (what Undo takes back), the repertoire
/// after it, the picks that [failed] (still ticked, marked, so the reader can
/// try again) and, for an Undo, what the free plan had no room to bring back
/// ([limited]).
typedef OpeningBatchResult =
    ({
      List<OpeningSearchSelection> added,
      List<OpeningSearchSelection> removed,
      RepertoireRoom now,
      List<OpeningSearchSelection> failed,
      List<OpeningSearchSelection> limited,
    });

/// What an Undo leaves: the openings still to bring [back] and to take [out],
/// offered again, and what to say.
typedef OpeningUndo =
    ({
      List<OpeningSearchSelection> back,
      List<OpeningSearchSelection> out,
      String? note,
      String? error,
    });

/// Reads what an Undo of [back] and [out] did. A [batch] that is null or
/// failed changed nothing, so all of it is offered again; what the free plan
/// had no room for stays on offer too.
OpeningUndo openingUndoOutcome({
  required List<OpeningSearchSelection> back,
  required List<OpeningSearchSelection> out,
  required OpeningBatchResult? batch,
}) {
  if (batch == null || batch.failed.isNotEmpty) {
    return (
      back: back,
      out: out,
      note: null,
      error: 'Couldn’t undo that. Nothing changed.',
    );
  }
  final restored = batch.added.length;
  final note =
      restored > 0 && batch.removed.isEmpty
          ? 'Restored ${_openings(restored)}'
          : _batchNote(restored, batch.removed.length);
  final left = batch.limited;
  if (left.isEmpty) {
    return (back: const [], out: const [], note: note, error: null);
  }
  return (
    back: left,
    out: const [],
    note: null,
    error:
        '${note == null ? '' : '$note. '}'
        'Couldn’t restore ${_openings(left.length)}.',
  );
}

/// "3 openings added", "Opening removed", "2 openings added, 1 opening
/// removed"; null for nothing.
String? _batchNote(int added, int removed) {
  final parts = [
    if (added > 0) '${_openings(added)} added',
    if (removed > 0) '${_openings(removed)} removed',
  ];
  if (parts.isEmpty) return null;
  final text = parts.join(', ');
  return '${text[0].toUpperCase()}${text.substring(1)}'
      .replaceFirst(RegExp(r'^1 opening added$'), 'Opening added')
      .replaceFirst(RegExp(r'^1 opening removed$'), 'Opening removed');
}

/// Saves one batch: the openings to [add] and the saved ones to [remove].
/// Null when nothing was saved and every tick stays. An [undo] takes the
/// last batch back.
typedef SaveOpeningBatch =
    Future<OpeningBatchResult?> Function(
      List<OpeningSearchSelection> add,
      List<OpeningSearchSelection> remove, {
      bool undo,
    });

/// Picks openings, as many as the reader ticks. With the field empty it
/// browses the whole opening tree ([ecoFilterBrowseTree], the phone's
/// Opening filter tree), every family collapsed; typing filters that tree
/// with the same search the field always had ([searchOpeningSuggestions]),
/// opening the branches that lead to each match.
///
/// The picker is an editing session over the reader's saved openings, which
/// it follows [live], another device's changes included, with the room that
/// caps a free reader's selection: they are listed first and read ticked, unticking one marks it
/// for removal, and the save button applies every tick and untick at once
/// and leaves the picker open to keep choosing. Only Done, Cancel, Esc or
/// Back close it.
Future<void> showRepertoireOpeningPicker(
  BuildContext context, {
  required ValueListenable<RepertoireRoom> live,
  required SaveOpeningBatch onSave,
}) async {
  final compact = isCompactWebLayout(context);
  await showDesktopDialog<void>(
    context,
    builder:
        (_) => CompactWebLayout(
          enabled: compact,
          child: RepertoireOpeningPicker(live: live, onSave: onSave),
        ),
  );
}

/// The body of [showRepertoireOpeningPicker].
class RepertoireOpeningPicker extends StatefulWidget {
  const RepertoireOpeningPicker({
    super.key,
    required this.live,
    required this.onSave,
  });

  final ValueListenable<RepertoireRoom> live;
  final SaveOpeningBatch onSave;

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

/// The section of the reader's saved openings, above the volumes.
const String _savedSection = 'saved';

String _sectionName(String section) =>
    section == _savedSection
        ? 'In your Repertoire'
        : EcoOpenings.getCategory(section)?.name ?? section;

/// "1 opening", "3 openings".
String _openings(int count) => count == 1 ? '1 opening' : '$count openings';

class _RepertoireOpeningPickerState extends State<RepertoireOpeningPicker> {
  final _field = TextEditingController();
  final _fieldFocus = FocusNode(debugLabel: 'Opening search');
  final _treeFocus = FocusNode(debugLabel: 'Opening tree');
  final _scroll = ScrollController();
  final _phoneSearch = GlobalKey();
  final _phoneLine = PhoneRepertoireLine();
  final _collapsedVolumes = <String>{};

  /// Ticked openings to add, by [RepertoireOpening.id], in the order they
  /// were ticked.
  final _selected = <String, OpeningSearchSuggestion>{};

  /// Saved openings the reader unticked, by [RepertoireOpening.id]: the
  /// next save removes them.
  final _removing = <String, OpeningSearchSuggestion>{};

  /// The row a shift-click extends a range from.
  String? _anchorId;

  /// Branches the reader opened while browsing.
  final _expanded = <String>{};

  /// While searching: branches the reader closed, and branches opened to all
  /// their children rather than only the ones leading to a match.
  final _searchClosed = <String>{};
  final _searchOpened = <String>{};

  late List<OpeningSearchSelection> _saved = widget.live.value.saved;
  late Set<String> _savedIds = _idsOf(_saved);
  late int? _room = widget.live.value.room;
  bool _saving = false;

  /// What the last save did ("3 openings added"), until the next change.
  String? _note;

  /// Why the last save left picks unsaved.
  String? _error;

  /// Picks the last save could not keep, marked on their rows.
  var _failedIds = const <String>{};

  /// What the last save added and removed, for its Undo.
  var _lastAdded = const <OpeningSearchSelection>[];
  var _lastRemoved = const <OpeningSearchSelection>[];
  final _repIds = <String, String>{};
  final _savedRows = <String, OpeningSearchSuggestion>{};

  bool get _canUndo => _lastAdded.isNotEmpty || _lastRemoved.isNotEmpty;
  bool get _pending => _selected.isNotEmpty || _removing.isNotEmpty;

  static Set<String> _idsOf(List<OpeningSearchSelection> saved) => {
    for (final selection in saved) RepertoireOpening(selection).id,
  };

  /// The [RepertoireOpening.id] a row saves as.
  String _repId(OpeningSearchSuggestion suggestion) =>
      _repIds[suggestion.id] ??= RepertoireOpening(suggestion.selection).id;

  /// A saved opening as a row of its own section.
  OpeningSearchSuggestion _savedRow(OpeningSearchSelection selection) {
    final id = RepertoireOpening(selection).id;
    return _savedRows[id] ??= OpeningSearchSuggestion(
      id: 'saved:$id',
      filter: selection.filter,
      title: selection.hierarchyLabel.split(' › ').first,
      fullTitle: selection.hierarchyLabel,
      subtitle: '',
      hierarchyLabel: selection.hierarchyLabel,
      score: 0,
      movePath: selection.movePath,
      isAggregate: selection.isAggregate,
    );
  }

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
  void initState() {
    super.initState();
    widget.live.addListener(_follow);
  }

  /// The repertoire changed under the picker: another device, or a plan that
  /// changed. What is saved by now needs no tick, what is gone no removal.
  void _follow() {
    if (!mounted || _saving) return;
    setState(() {
      _land(widget.live.value);
      _selected.removeWhere((id, _) => _savedIds.contains(id));
      _removing.removeWhere((id, _) => !_savedIds.contains(id));
      // Above the limit with nothing ticked is no fault of this session.
      _roomFull = _selected.isNotEmpty && (_roomLeft ?? 0) < 0;
    });
  }

  void _land(RepertoireRoom now) {
    _saved = now.saved;
    _savedIds = _idsOf(_saved);
    _room = now.room;
    _rebuildInPlace();
  }

  @override
  void dispose() {
    widget.live.removeListener(_follow);
    _field.dispose();
    _fieldFocus.dispose();
    _treeFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool _isSaved(OpeningSearchSuggestion suggestion) =>
      _savedIds.contains(_repId(suggestion));

  /// Whether the row's box is ticked: a saved opening until the reader
  /// unticks it, any other once ticked.
  bool _ticked(OpeningSearchSuggestion suggestion) {
    final id = _repId(suggestion);
    return _savedIds.contains(id)
        ? !_removing.containsKey(id)
        : _selected.containsKey(id);
  }

  bool _isRemoving(OpeningSearchSuggestion suggestion) =>
      _removing.containsKey(_repId(suggestion));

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
      if (_saved.isNotEmpty) {
        rows.add(const _Row.volume(_savedSection));
        if (!_collapsedVolumes.contains(_savedSection)) {
          for (final selection in _saved) {
            final suggestion = _savedRow(selection);
            rows.add(
              _Row.opening(
                suggestion: suggestion,
                depth: 0,
                hasChildren: false,
                expanded: false,
                matched: false,
                label: _labelUnder(suggestion, null),
                parentIndex: -1,
              ),
            );
          }
        }
      }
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

  /// Room left for new ticks: the free room plus what the ticked removals
  /// give back. Null for Premium.
  int? get _roomLeft {
    final room = _room;
    return room == null ? null : room + _removing.length - _selected.length;
  }

  bool get _fits => repertoireFits(
    _room,
    adding: _selected.length,
    removing: _removing.length,
  );

  /// Ticks or unticks one row. [to] forces a state (a range or select-all);
  /// returns whether the row changed. Does not rebuild the rows.
  bool _setTicked(OpeningSearchSuggestion suggestion, {bool? to}) {
    final id = _repId(suggestion);
    final want = to ?? !_ticked(suggestion);
    if (want == _ticked(suggestion)) return false;
    if (_savedIds.contains(id)) {
      if (want) {
        // Keeping it again takes back the slot its removal gave, which a new
        // tick may be using.
        if (_selected.isNotEmpty && !_fits) {
          _roomFull = true;
          return false;
        }
        _removing.remove(id);
      } else {
        _removing[id] = suggestion;
      }
    } else if (want) {
      if (!_fits) {
        _roomFull = true;
        return false;
      }
      _selected[id] = suggestion;
    } else {
      _selected.remove(id);
    }
    return true;
  }

  void _changed() {
    _note = null;
    _error = null;
    _lastAdded = const [];
    _lastRemoved = const [];
  }

  void _toggleSelected(OpeningSearchSuggestion suggestion) {
    if (_saving) return;
    setState(() {
      _changed();
      _roomFull = false;
      _setTicked(suggestion);
      _anchorId = suggestion.id;
      _rows = _buildRows();
    });
  }

  /// Shift-click: ticks every selectable row from the last one clicked to
  /// [suggestion], to the state the anchor has.
  void _tickRange(OpeningSearchSuggestion suggestion) {
    final from = _rows.indexWhere((row) => row.id == _anchorId);
    final to = _rows.indexWhere((row) => row.id == suggestion.id);
    if (_saving || from < 0 || to < 0) {
      _toggleSelected(suggestion);
      return;
    }
    final anchor = _rows[from].suggestion!;
    final want = _ticked(anchor);
    setState(() {
      _changed();
      _roomFull = false;
      for (var i = math.min(from, to); i <= math.max(from, to); i++) {
        final item = _rows[i].suggestion;
        if (item != null) _setTicked(item, to: want);
      }
      _rows = _buildRows();
    });
  }

  /// The rows a Select all ticks: every search match or board match that
  /// can still be ticked.
  List<OpeningSearchSuggestion> get _selectableMatches => [
    for (final row in _rows)
      if (row.suggestion case final item?
          when (row.matched || _boardMatches != null) &&
              !_isSaved(item) &&
              !_ticked(item))
        item,
  ];

  void _selectAll([List<OpeningSearchSuggestion>? items]) {
    if (_saving) return;
    setState(() {
      _changed();
      _roomFull = false;
      for (final item in items ?? _selectableMatches) {
        if (!_setTicked(item, to: true) && _roomFull) break;
      }
      _rows = _buildRows();
    });
  }

  /// Drops every tick and untick not yet saved.
  void _clearPending() {
    if (_saving) return;
    setState(() {
      _changed();
      _selected.clear();
      _removing.clear();
      _failedIds = const {};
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
    if (row.hasChildren && !_rangeKey) {
      _toggleExpanded(row);
    } else {
      _tick(row.suggestion!);
    }
  }

  /// Shift extends a range from the last row ticked.
  static bool get _rangeKey => HardwareKeyboard.instance.isShiftPressed;

  /// A tick from a click or a key: a range with Shift held.
  void _tick(OpeningSearchSuggestion suggestion) =>
      _rangeKey && _anchorId != null
          ? _tickRange(suggestion)
          : _toggleSelected(suggestion);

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
    final start = _listStart(position, phone);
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

  /// The save button's label for what is pending.
  String get _saveLabel {
    final adds = _selected.length;
    final removes = _removing.length;
    if (removes == 0) {
      return adds == 0 ? 'Add openings' : 'Add ${_openings(adds)}';
    }
    if (adds == 0) return 'Remove ${_openings(removes)}';
    return 'Save $adds added, $removes removed';
  }

  Future<void> _submit() async {
    if (_saving || ModalRoute.of(context)?.isCurrent == false) return;
    final add = [for (final item in _selected.values) item.selection];
    final remove = [for (final item in _removing.values) item.selection];
    if (add.isEmpty && remove.isEmpty) {
      // Enter with no ticks adds the row under the cursor.
      final item = _cursorRow?.suggestion;
      if (item == null || !_fits || _isSaved(item)) return;
      add.add(item.selection);
    }
    setState(() {
      _saving = true;
      _changed();
    });
    try {
      final batch = await widget.onSave(add, remove);
      if (!mounted || batch == null) return;
      // What saved leaves the pending lists; what did not stays ticked.
      _failedIds = {for (final s in batch.failed) RepertoireOpening(s).id};
      _selected.removeWhere((id, _) => !_failedIds.contains(id));
      _removing.removeWhere((id, _) => !_failedIds.contains(id));
      _lastAdded = batch.added;
      _lastRemoved = batch.removed;
      _note = _batchNote(batch.added.length, batch.removed.length);
      _error =
          batch.failed.isEmpty
              ? null
              : 'Couldn’t save ${_openings(batch.failed.length)}. '
                  'They stay ticked: try again.';
      _roomFull = false;
      _land(batch.now);
    } finally {
      if (mounted) {
        _saving = false;
        // Nothing saved, or a change that came meanwhile.
        _follow();
      }
    }
  }

  /// Rebuilds the rows after a save changed the saved section on top,
  /// keeping the rows the reader was looking at where they were.
  void _rebuildInPlace() {
    final before = _rows;
    final position = _scroll.hasClients ? _scroll.position : null;
    final phone = _phoneSearch.currentContext != null;
    final extent = phone ? _phoneRowExtent : _rowExtent;
    final start = position == null ? 0.0 : _listStart(position, phone);
    _rows = _buildRows();
    // On a phone the board's own matches stand in for the tree.
    if (position == null ||
        before.isEmpty ||
        position.pixels <= start ||
        phone && _query.isEmpty && _phoneLine.canUndo) {
      return;
    }
    final first = ((position.pixels - start) / extent).floor();
    // The first row in view that is still there: a section's label or a row
    // of the saved section can go.
    for (var i = first.clamp(0, before.length - 1); i < before.length; i++) {
      final id = before[i].id;
      final now = id == null ? -1 : _rows.indexWhere((row) => row.id == id);
      if (now < 0) continue;
      if (now == i) return;
      final target = position.pixels + (now - i) * extent;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        _scroll.jumpTo(target.clamp(0.0, _scroll.position.maxScrollExtent));
      });
      return;
    }
  }

  /// Where the rows start in the scroll view: under the phone's board and
  /// search field, at the top otherwise.
  double _listStart(ScrollPosition position, bool phone) =>
      phone
          ? position.maxScrollExtent +
              position.viewportDimension -
              _rows.length * _phoneRowExtent -
              12
          : 0.0;

  /// Takes the last save back, as one more save: what it added leaves, what
  /// it removed returns. What could not be undone stays on offer.
  Future<void> _undo() async {
    if (!_canUndo || _saving) return;
    final back = _lastRemoved;
    final out = _lastAdded;
    setState(() => _saving = true);
    OpeningBatchResult? batch;
    try {
      batch = await widget.onSave(back, out, undo: true);
    } finally {
      if (mounted) {
        final outcome = openingUndoOutcome(back: back, out: out, batch: batch);
        _lastRemoved = outcome.back;
        _lastAdded = outcome.out;
        _note = outcome.note;
        _error = outcome.error;
        _saving = false;
        _follow();
      }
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
      if (suggestion != null) _tick(suggestion);
      return KeyEventResult.handled;
    }
    // Cmd/Ctrl+A ticks every match of the search or the board.
    if (key == LogicalKeyboardKey.keyA &&
        (HardwareKeyboard.instance.isMetaPressed ||
            HardwareKeyboard.instance.isControlPressed)) {
      _selectAll();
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
              _roomFull = false;
              if (_query.isNotEmpty) {
                _field.clear();
                _query = '';
                _results = const [];
                _rows = _buildRows();
              }
              _cursorId = null;
            }),
        choose: _toggleSelected,
        fold:
            (letter) => setState(() {
              if (!_collapsedVolumes.add(letter)) {
                _collapsedVolumes.remove(letter);
              }
              _rows = _buildRows();
            }),
      );
    }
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
                  Text(
                    _saved.isNotEmpty ? 'Edit openings' : 'Add openings',
                    style: RepertoireType.heading(context),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _saved.isNotEmpty
                        ? 'Tick openings to add them, untick saved ones to '
                            'remove them. Shift-click ticks a range. The '
                            'picker stays open until you press Done.'
                        : 'Play moves to find matching openings, or search by '
                            'name or ECO code. Select one or more lines to '
                            'save; the picker stays open to add more.',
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
                      Expanded(child: _footerNote()),
                      if (_pending) ...[
                        DesktopDialogButton(
                          key: const ValueKey('repertoire-opening-clear'),
                          label: 'Clear',
                          tone: DesktopDialogButtonTone.ghost,
                          onPress: _saving ? null : _clearPending,
                        ),
                        const SizedBox(width: 8),
                      ],
                      DesktopDialogButton(
                        key: const ValueKey('repertoire-opening-close'),
                        // Unsaved ticks are dropped on the way out.
                        label: _pending ? 'Cancel' : 'Done',
                        onPress:
                            _saving ? null : () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 8),
                      DesktopDialogButton(
                        key: const ValueKey('repertoire-save-opening'),
                        label: _saveLabel,
                        tone:
                            _selected.isEmpty && _removing.isNotEmpty
                                ? DesktopDialogButtonTone.danger
                                : DesktopDialogButtonTone.primary,
                        onPress: !_pending || _saving ? null : _submit,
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
                _selectAllButton(),
                DesktopDialogButton(
                  label: 'Browse all',
                  tone: DesktopDialogButtonTone.ghost,
                  onPress: () => _onQueryChanged(''),
                ),
              ],
            ),
          )
        else if (_searching)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text('Openings', style: RepertoireType.body(context)),
                ),
                Text(
                  '${_rows.where((row) => row.matched).length}',
                  style: RepertoireType.count(context),
                ),
                const SizedBox(width: 12),
                _selectAllButton(),
              ],
            ),
          ),
        Expanded(child: _treeView()),
      ],
    );
  }

  /// Ticks every match of the search or the board that can be ticked.
  Widget _selectAllButton() {
    final count = _selectableMatches.length;
    return DesktopDialogButton(
      key: const ValueKey('repertoire-opening-select-all'),
      label: 'Select all',
      tone: DesktopDialogButtonTone.ghost,
      onPress: count == 0 || _saving ? null : _selectAll,
    );
  }

  /// What is ticked and the room left, or what the last save did.
  String get _pendingText {
    final room = _roomLeft;
    return [
      if (_removing.isEmpty)
        '${_selected.length} selected'
      else ...[
        if (_selected.isNotEmpty) '${_selected.length} to add',
        '${_removing.length} to remove',
      ],
      if (room != null) 'room for ${math.max(room, 0)} on the free plan',
    ].join(' · ');
  }

  /// What the last save or Undo did, or why it could not.
  Widget? get _result {
    if (_error case final error?) {
      return Text(
        error,
        key: const ValueKey('repertoire-opening-error'),
        style: RepertoireType.meta(
          context,
        ).copyWith(color: context.chessColors.error),
      );
    }
    return _note == null ? null : RepertoireAddedNote(_note!);
  }

  Widget _footerNote() {
    if (_result case final result?) {
      return Row(
        children: [
          Flexible(child: result),
          if (_canUndo) ...[
            const SizedBox(width: 8),
            DesktopDialogButton(
              key: const ValueKey('repertoire-opening-undo'),
              label: 'Undo',
              tone: DesktopDialogButtonTone.ghost,
              onPress: _saving ? null : _undo,
            ),
          ],
        ],
      );
    }
    if (_roomFull && _room != null) {
      return Text(
        'The free plan keeps $freeRepertoireEntries entries. '
        'Premium keeps any number.',
        style: RepertoireType.meta(
          context,
        ).copyWith(color: context.chessColors.error),
      );
    }
    return Text(_pendingText, style: RepertoireType.count(context));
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
              ? _VolumeRow(
                letter: row.volume!,
                trailing:
                    row.volume == _savedSection ? '${_saved.length}' : null,
              )
              : _openingRow(row, cursor: index == cursor);
        },
      ),
    );
  }

  Widget _openingRow(_Row row, {required bool cursor}) {
    final suggestion = row.suggestion!;
    final saved = _isSaved(suggestion);
    final ticked = _ticked(suggestion);
    final removing = _isRemoving(suggestion);
    final status = _rowStatus(suggestion);
    void tick() {
      setState(() => _previewRow(row));
      _tick(suggestion);
    }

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
              // The gaps beside the box tick too: a near miss on a branch
              // would fold it instead.
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: tick,
                child: SizedBox(
                  height: _rowExtent,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 4, right: 10),
                    child: Center(
                      child: FCheckbox(
                        key: ValueKey(
                          'repertoire-opening-check-${suggestion.id}',
                        ),
                        value: ticked,
                        semanticsLabel:
                            saved
                                ? '${suggestion.fullTitle}, in Repertoire. '
                                    '${removing ? 'Keep' : 'Remove'} it'
                                : 'Select ${suggestion.fullTitle}',
                        onChange: (_) => tick(),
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
              Expanded(child: _label(row.label, lead: lead, struck: removing)),
              if (status != null) ...[const SizedBox(width: 10), status],
              const SizedBox(width: 12),
              Text(
                suggestion.codeLabel,
                style: RepertoireType.count(context).copyWith(
                  color:
                      lead || context.chessColors.isLight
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

  /// The words after a row's name: in Repertoire, to be removed, or not
  /// saved by the last try.
  Widget? _rowStatus(OpeningSearchSuggestion suggestion) {
    final id = _repId(suggestion);
    if (_failedIds.contains(id)) {
      return Text(
        'Not saved',
        style: RepertoireType.meta(
          context,
        ).copyWith(color: context.chessColors.error),
      );
    }
    if (_removing.containsKey(id)) {
      return Text(
        'Will be removed',
        style: RepertoireType.meta(
          context,
        ).copyWith(color: context.chessColors.error),
      );
    }
    if (_savedIds.contains(id)) {
      return Text('In Repertoire', style: RepertoireType.meta(context));
    }
    return null;
  }

  Widget _label(String label, {required bool lead, bool struck = false}) {
    final base = RepertoireType.body(context).copyWith(
      color:
          lead && !struck
              ? context.chessColors.foreground
              : context.chessColors.secondary,
      decoration: struck ? TextDecoration.lineThrough : null,
      decorationColor: context.chessColors.secondary,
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
  const _VolumeRow({required this.letter, this.trailing});

  final String letter;

  /// Replaces the code range: the saved section's count.
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final name = _sectionName(letter);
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
          Text(
            trailing ?? '${letter}00-${letter}99',
            style: RepertoireType.count(context),
          ),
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
