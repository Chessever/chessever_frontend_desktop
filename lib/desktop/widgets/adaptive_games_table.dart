import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/game_drag_source.dart';
import 'package:chessever/desktop/widgets/game_tab_drag_payload.dart';
import 'package:chessever/desktop/widgets/new_tab_modifier.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/theme/app_theme.dart';

/// Per-column sort spec passed to [AdaptiveGamesTable].
///
/// Clicking the column header issues `onChanged` with the next state:
///   * inactive  → active asc
///   * active asc → active desc
///   * active desc → inactive (back to caller's default)
class AdaptiveSortState {
  const AdaptiveSortState({required this.field, required this.direction});

  final GamebaseSortField field;
  final GamebaseSortDirection direction;
}

/// Column spec for [AdaptiveGamesTable]. Widths come from Flutter's
/// [IntrinsicColumnWidth] over the actual cell content — nothing in the
/// spec encodes pixels.
///
/// `flex` (rare) opts a column into [FlexColumnWidth] so it expands into
/// horizontal slack remaining after every intrinsic column has consumed
/// its content width. Useful for a "notation" / "opening" column that
/// should grow into rail slack but never force the table narrower than
/// its content.
class AdaptiveColumn<T> {
  const AdaptiveColumn({
    required this.id,
    required this.label,
    required this.cellBuilder,
    this.headerAlignment = Alignment.centerLeft,
    this.cellAlignment = Alignment.centerLeft,
    this.flex,
    this.minWidth,
    this.resizeMinWidth = 44,
    this.tooltip,
    this.sortField,
  });

  /// When set, the column header becomes clickable and toggles the active
  /// sort. The table only renders the click affordance + arrow when both
  /// this and `AdaptiveGamesTable.onSortChanged` are non-null.
  final GamebaseSortField? sortField;

  /// Stable identifier — used as the storage key for per-column UI state
  /// (sort, visibility) the caller may layer on top.
  final String id;

  /// Header label. Empty string renders no header glyph (useful for icon-
  /// only columns); whitespace alone is rendered.
  final String label;

  /// Builds the cell for a given row. Receives a [BuildContext] so cells
  /// can reach theme/Riverpod via inherited widgets. Return type is `Widget`
  /// and rendering details (padding, vertical alignment) are owned by
  /// [AdaptiveGamesTable]; cells should focus on content only.
  final Widget Function(BuildContext context, T row) cellBuilder;

  final Alignment headerAlignment;
  final Alignment cellAlignment;

  /// If non-null, the column uses [FlexColumnWidth(flex)] instead of
  /// [IntrinsicColumnWidth]. Flex columns share leftover horizontal slack
  /// after the intrinsic columns are sized.
  final double? flex;

  /// Optional floor for the measured column width. This is most useful for
  /// flex columns whose cells must remain readable even when later intrinsic
  /// columns are present; without a floor, a flex column can collapse to
  /// zero once the non-flex columns consume the table's minimum width.
  final double? minWidth;

  /// Smallest width the user can reach by dragging this column's trailing
  /// divider. This is intentionally separate from [minWidth]: [minWidth]
  /// controls automatic table measurement, while this value controls the
  /// explicit width selected by the user.
  final double resizeMinWidth;

  /// Optional hover-tooltip rendered on the header label.
  final String? tooltip;
}

/// Games table whose header, every row, and every subline live inside a
/// single [Table] — column widths are therefore measured against the union
/// of all visible content and align exactly across rows.
///
/// Previously this widget rendered each row in its own per-row [Table]
/// with [IntrinsicColumnWidth]. Per-row Tables sized columns independently
/// from each row's local content, which caused visible column drift as
/// rows with longer player names / longer Elo digits / longer titles
/// pushed their column wider. The single-Table design fixes that by
/// construction: the framework runs `IntrinsicColumnWidth` once over the
/// entire content set.
///
/// Dense, internally scrolled callers can instead supply [lazyRowExtent] and
/// [lazyColumnWidths]. That path uses slivers and one fixed-width Table per
/// visible row, sharing the exact column grid without measuring hidden cells.
///
/// Layout
/// ```
/// LayoutBuilder
/// └─ Scrollbar (horizontal)
///    └─ SingleChildScrollView (horizontal)
///       └─ ConstrainedBox(minWidth: effectiveMinWidth)
///          └─ (SingleChildScrollView vertical, optional)
///             └─ Table
///                ├─ headerRow                ← visible header row
///                ├─ for each data row:
///                │   ├─ cellRow              ← visible cells
///                │   └─ sublineRow?          ← optional subline, full-width
///                └─ footerRow?               ← optional footer
/// ```
///
/// **Sublines** render as a separate TableRow following their data row's
/// cell row. To avoid bloating column 0's intrinsic width with the long
/// notation continuation, the subline cell uses a custom render object
/// (`_SublineCellRender`) that reports 0 intrinsic width but lays out and
/// paints its child at `sublineTargetWidth` — the row's full width. The
/// other columns of the subline row collapse to zero width, so the
/// subline visually spans the entire row without disturbing column
/// alignment.
///
/// **Sticky header**: not provided. The whole Table is the unit of
/// vertical scroll — the header scrolls with the body. The trade-off is
/// deliberate: with separate header / body Tables, column widths drift;
/// with measurement-row tricks they align but produce duplicate widgets
/// in the tree (breaking `find.text(..., findsOneWidget)` semantics and
/// any caller-level introspection). For our games tables, all current
/// callers stack a rail header (count + filter chips) outside the table
/// — that header remains sticky.
class AdaptiveGamesTable<T> extends StatelessWidget {
  const AdaptiveGamesTable({
    super.key,
    required this.columns,
    required this.rows,
    required this.scrollController,
    this.horizontalScrollController,
    this.headerHeight = 28,
    this.showHeader = true,
    this.rowMinHeight = 38,
    this.padding = const EdgeInsets.symmetric(horizontal: 10),
    this.rowSeparator = true,
    this.useFixedRowAlignment = false,
    this.minTableWidth,
    this.onRowTap,
    this.onRowDoubleTap,
    this.onRowSecondaryTap,
    this.openContextMenuOnLongPress = false,
    this.onRowHover,
    this.rowDragPayload,
    this.rowSublineBuilder,
    this.rowDecorationBuilder,
    this.rowKeyBuilder,
    this.enableRowHover = true,
    this.footer,
    this.emptyState,
    this.sortState,
    this.onSortChanged,
    this.enableColumnResizing = false,
    this.lazyRowExtent,
    this.lazyColumnWidths,
  });

  /// Opts an internally scrolled, single-line table into viewport-only rows.
  /// Every column needs a shared width so off-screen cells never participate
  /// in intrinsic layout. Sublines and externally scrolled tables keep the
  /// content-measured layout.
  final double? lazyRowExtent;
  final Map<String, double>? lazyColumnWidths;

  /// Active sort. When null, the table reads as the caller's default.
  final AdaptiveSortState? sortState;

  /// Header click handler. When null, headers are not interactive even when
  /// their column declares a `sortField`. The table passes the *next* state
  /// (or null when cycling back to default) — callers translate that into a
  /// query parameter.
  final void Function(AdaptiveSortState? next)? onSortChanged;

  /// Adds draggable dividers to the header. Dragging a divider changes the
  /// column immediately; double-clicking it returns that column to its
  /// default width (content-derived, or supplied in [lazyColumnWidths]).
  final bool enableColumnResizing;

  final List<AdaptiveColumn<T>> columns;
  final List<T> rows;

  /// Owned by the caller. Lets the caller drive pagination, prefetch on
  /// scroll-near-bottom, "jump to top on FEN change" etc.
  final ScrollController scrollController;

  /// Optional explicit horizontal scroll controller. Provide one if the
  /// caller wants to sync the table's h-scroll with another widget
  /// (rare). Defaults to a fresh internal controller per build.
  final ScrollController? horizontalScrollController;

  final double headerHeight;
  final bool showHeader;
  final double rowMinHeight;
  final EdgeInsetsGeometry padding;
  final bool rowSeparator;

  /// When true, the table doesn't wrap itself in an internal vertical
  /// scroll view — use when an outer scroll view owns the vertical axis
  /// (e.g. a round-grouped games rail). Column alignment is identical
  /// either way; this flag only changes scroll ownership.
  final bool useFixedRowAlignment;

  /// Minimum horizontal content width before the table starts scrolling.
  /// Leave null to fill the host rail exactly. Set this for resizable rails
  /// where the default width should show all columns, but dragging narrower
  /// should keep the table readable via horizontal scroll.
  final double? minTableWidth;

  /// Single-click row handler. The caller decides whether to select or open
  /// the row.
  final void Function(
    T row, {
    required bool inNewTab,
    required bool shiftPressed,
  })?
  onRowTap;

  /// Double-click row handler. Use this for opening games from table view.
  final void Function(T row, {required bool inNewTab})? onRowDoubleTap;
  final void Function(T row, Offset globalPosition)? onRowSecondaryTap;
  final bool openContextMenuOnLongPress;

  /// Called when the mouse enters a data row. Keyboard-driven selection is
  /// still owned by callers; this hook lets a host mirror mouse hover into
  /// that same single selection/focus model.
  final void Function(T row, int rowIndex)? onRowHover;

  /// When it returns a payload, the row can be dragged onto the tab strip or
  /// the Board workspace, where the drop opens that game beside the board.
  final GameTabDragPayload? Function(T row)? rowDragPayload;

  /// Optional full-width line rendered below each row's column cells. The
  /// builder may return null to keep that row single-line. This is useful for
  /// dense chess continuations where the text should consume the visible rail
  /// width instead of competing with metadata columns.
  final Widget? Function(BuildContext context, T row)? rowSublineBuilder;

  /// Hook for hover / selected-state row backgrounds. Receives the row and
  /// must return a [BoxDecoration] (or null for the default).
  final BoxDecoration? Function(T row, bool hovered)? rowDecorationBuilder;

  /// When false, pointer movement over rows remains passive: no hover
  /// background and no [onRowHover] callback.
  final bool enableRowHover;

  /// Optional key placed on the row host. Useful for callers that need to
  /// keep the selected row scrolled into view.
  final Key? Function(T row)? rowKeyBuilder;

  final Widget? footer;
  final Widget? emptyState;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty && emptyState != null) return emptyState!;

    // Auto-append an invisible flex spacer when no caller-supplied column
    // claims slack. The Table widget doesn't stretch its intrinsic columns
    // to fill the host rail; without a flex column, sums of intrinsic
    // widths < rail width leave dead space on the right. The spacer column
    // absorbs that slack so the table always reads as edge-to-edge.
    final hasFlex = columns.any((c) => c.flex != null);
    final effectiveColumns =
        hasFlex ? columns : <AdaptiveColumn<T>>[...columns, _spacerColumn<T>()];

    final colWidths = <int, TableColumnWidth>{
      for (var i = 0; i < effectiveColumns.length; i++)
        i: _columnWidthFor(effectiveColumns[i]),
    };

    return _FallbackScrollController(
      controller: horizontalScrollController,
      builder:
          (hCtrl) => LayoutBuilder(
            builder: (context, constraints) {
              final effectiveMinWidth =
                  minTableWidth == null ||
                          constraints.maxWidth >= minTableWidth!
                      ? constraints.maxWidth
                      : minTableWidth!;
              return Scrollbar(
                controller: hCtrl,
                thumbVisibility: false,
                // Horizontal scrollbar is opt-in: we only want it visible while
                // the user is actively scrolling sideways. Default thumbVisibility
                // off + interactive on = matches macOS Finder's column view.
                interactive: true,
                child: SingleChildScrollView(
                  controller: hCtrl,
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: effectiveMinWidth),
                    child: _SingleTableBody<T>(
                      columns: effectiveColumns,
                      rows: rows,
                      colWidths: colWidths,
                      headerHeight: headerHeight,
                      showHeader: showHeader,
                      rowMinHeight: rowMinHeight,
                      padding: padding,
                      rowSeparator: rowSeparator,
                      onRowTap: onRowTap,
                      onRowDoubleTap: onRowDoubleTap,
                      onRowSecondaryTap: onRowSecondaryTap,
                      openContextMenuOnLongPress: openContextMenuOnLongPress,
                      onRowHover: onRowHover,
                      rowDragPayload: rowDragPayload,
                      rowSublineBuilder: rowSublineBuilder,
                      rowDecorationBuilder: rowDecorationBuilder,
                      rowKeyBuilder: rowKeyBuilder,
                      enableRowHover: enableRowHover,
                      footer: footer,
                      sublineTargetWidth: effectiveMinWidth,
                      scrollController: scrollController,
                      useInternalVerticalScroll: !useFixedRowAlignment,
                      maxHeight: constraints.maxHeight,
                      sortState: sortState,
                      onSortChanged: onSortChanged,
                      enableColumnResizing: enableColumnResizing,
                      lazyRowExtent: lazyRowExtent,
                      lazyColumnWidths: lazyColumnWidths,
                    ),
                  ),
                ),
              );
            },
          ),
    );
  }
}

/// Supplies [controller], or a controller owned for this widget's lifetime
/// when it is null. Creating the fallback inside a LayoutBuilder made a new
/// controller on every resize frame, which leaked it and reset the
/// horizontal scroll position.
class _FallbackScrollController extends StatefulWidget {
  const _FallbackScrollController({
    required this.controller,
    required this.builder,
  });

  final ScrollController? controller;
  final Widget Function(ScrollController controller) builder;

  @override
  State<_FallbackScrollController> createState() =>
      _FallbackScrollControllerState();
}

class _FallbackScrollControllerState extends State<_FallbackScrollController> {
  ScrollController? _owned;

  @override
  void dispose() {
    _owned?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    widget.controller ?? (_owned ??= DesktopScrollController()),
  );
}

TableColumnWidth _columnWidthFor<T>(AdaptiveColumn<T> column) {
  final minWidth = column.minWidth;
  if (column.flex != null) {
    final flex = FlexColumnWidth(column.flex!);
    if (minWidth == null) return flex;
    return MaxColumnWidth(FixedColumnWidth(minWidth), flex);
  }
  if (minWidth == null) return const IntrinsicColumnWidth();
  return MaxColumnWidth(
    FixedColumnWidth(minWidth),
    const IntrinsicColumnWidth(),
  );
}

/// Owns hover and column sizing for the content-measured or lazy row layout.
/// Externally scrolled callers always retain the single combined [Table].
class _SingleTableBody<T> extends StatefulWidget {
  const _SingleTableBody({
    required this.columns,
    required this.rows,
    required this.colWidths,
    required this.headerHeight,
    required this.showHeader,
    required this.rowMinHeight,
    required this.padding,
    required this.rowSeparator,
    required this.onRowTap,
    required this.onRowDoubleTap,
    required this.onRowSecondaryTap,
    required this.openContextMenuOnLongPress,
    required this.onRowHover,
    required this.rowDragPayload,
    required this.rowSublineBuilder,
    required this.rowDecorationBuilder,
    required this.rowKeyBuilder,
    required this.enableRowHover,
    required this.footer,
    required this.sublineTargetWidth,
    required this.scrollController,
    required this.useInternalVerticalScroll,
    required this.maxHeight,
    required this.sortState,
    required this.onSortChanged,
    required this.enableColumnResizing,
    required this.lazyRowExtent,
    required this.lazyColumnWidths,
  });

  final List<AdaptiveColumn<T>> columns;
  final List<T> rows;
  final Map<int, TableColumnWidth> colWidths;
  final double headerHeight;
  final bool showHeader;
  final double rowMinHeight;
  final EdgeInsetsGeometry padding;
  final bool rowSeparator;
  final void Function(
    T row, {
    required bool inNewTab,
    required bool shiftPressed,
  })?
  onRowTap;
  final void Function(T row, {required bool inNewTab})? onRowDoubleTap;
  final void Function(T row, Offset globalPosition)? onRowSecondaryTap;
  final bool openContextMenuOnLongPress;
  final void Function(T row, int rowIndex)? onRowHover;
  final GameTabDragPayload? Function(T row)? rowDragPayload;
  final Widget? Function(BuildContext context, T row)? rowSublineBuilder;
  final BoxDecoration? Function(T row, bool hovered)? rowDecorationBuilder;
  final Key? Function(T row)? rowKeyBuilder;
  final bool enableRowHover;
  final Widget? footer;
  final double sublineTargetWidth;
  final ScrollController scrollController;
  final bool useInternalVerticalScroll;
  final double maxHeight;
  final AdaptiveSortState? sortState;
  final void Function(AdaptiveSortState? next)? onSortChanged;
  final bool enableColumnResizing;
  final double? lazyRowExtent;
  final Map<String, double>? lazyColumnWidths;

  @override
  State<_SingleTableBody<T>> createState() => _SingleTableBodyState<T>();
}

class _SingleTableBodyState<T> extends State<_SingleTableBody<T>> {
  int? _hoveredIndex;
  bool _lastPointerDownInNewTab = false;
  bool _lastPointerDownShiftPressed = false;
  final Map<String, double> _resizedWidths = <String, double>{};
  final Map<String, GlobalKey> _headerCellKeys = <String, GlobalKey>{};

  /// Every content-sized column's width while a column drag is in progress.
  /// Without it each pointer move re-measured every other intrinsic column
  /// over all rows.
  Map<String, double>? _dragFrozenWidths;

  /// Body rows of the non-lazy table. A window resize or sidebar animation
  /// only changes [_SingleTableBody.maxHeight] and the subline width, so the
  /// rows are reused and only re-laid out instead of rebuilt every frame.
  List<TableRow>? _bodyRowsCache;

  /// Body sliver of the lazy table, and the column layout it was built for.
  /// A new [SliverChildBuilderDelegate] rebuilds every visible row, so a
  /// resize frame that leaves the rows and column widths alone reuses it.
  Widget? _lazyBodyCache;
  Object? _lazyBodyCacheKey;

  /// Cells and sublines of each row. Hover changes only a row's
  /// decoration, so it rebuilds the [TableRow]s around these same widget
  /// instances and Flutter skips every cell; rebuilding them all on each
  /// hovered-row change was a full table rebuild per mouse move across rows.
  final Map<(int, double?), List<Widget>> _rowCellsCache = {};
  Map<int, Widget>? _sublinesCache;

  void _dropBodyCaches() {
    _dropRowShells();
    _rowCellsCache.clear();
    _sublinesCache = null;
  }

  void _dropRowShells() {
    _bodyRowsCache = null;
    _lazyBodyCache = null;
  }

  @override
  void didUpdateWidget(covariant _SingleTableBody<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameBodyRowInputs(oldWidget, widget)) _dropBodyCaches();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Cells may read inherited values (theme, text scale) through this context.
    _dropBodyCaches();
  }

  bool _sameBodyRowInputs(_SingleTableBody<T> a, _SingleTableBody<T> b) =>
      identical(a.columns, b.columns) &&
      identical(a.rows, b.rows) &&
      a.rowMinHeight == b.rowMinHeight &&
      a.padding == b.padding &&
      a.rowSeparator == b.rowSeparator &&
      identical(a.onRowTap, b.onRowTap) &&
      identical(a.onRowDoubleTap, b.onRowDoubleTap) &&
      identical(a.onRowSecondaryTap, b.onRowSecondaryTap) &&
      a.openContextMenuOnLongPress == b.openContextMenuOnLongPress &&
      identical(a.onRowHover, b.onRowHover) &&
      identical(a.rowDragPayload, b.rowDragPayload) &&
      identical(a.rowSublineBuilder, b.rowSublineBuilder) &&
      identical(a.rowDecorationBuilder, b.rowDecorationBuilder) &&
      identical(a.rowKeyBuilder, b.rowKeyBuilder) &&
      a.enableRowHover == b.enableRowHover &&
      (a.rowSublineBuilder == null ||
          a.sublineTargetWidth == b.sublineTargetWidth);

  void _captureGestureModifiers(TapDownDetails _) {
    _lastPointerDownInNewTab = isNewTabModifierPressed();
    _lastPointerDownShiftPressed = HardwareKeyboard.instance.isShiftPressed;
  }

  bool _newTabForGesture() {
    final inNewTab = _lastPointerDownInNewTab || isNewTabModifierPressed();
    _lastPointerDownInNewTab = false;
    return inNewTab;
  }

  bool _shiftForGesture() {
    final shiftPressed =
        _lastPointerDownShiftPressed ||
        HardwareKeyboard.instance.isShiftPressed;
    _lastPointerDownShiftPressed = false;
    return shiftPressed;
  }

  /// Row hover-enter. While content scrolls under a resting cursor the
  /// stale highlight clears once instead of chasing every passing row (each
  /// change rebuilds the table); the next pointer move restores it.
  void _enterRowHover(int rowIndex) {
    if (scrollHoverSuppressed) {
      if (_hoveredIndex != null) _setHover(null);
      return;
    }
    _setHover(rowIndex);
  }

  void _restoreRowHover(int rowIndex) {
    if (_hoveredIndex == rowIndex || scrollHoverSuppressed) return;
    _setHover(rowIndex);
  }

  void _setHover(int? next) {
    if (!widget.enableRowHover) return;
    if (_hoveredIndex == next) return;
    _dropRowShells();
    setState(() => _hoveredIndex = next);
    if (next == null || next < 0 || next >= widget.rows.length) return;
    widget.onRowHover?.call(widget.rows[next], next);
  }

  // ---------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final lazyExtent = widget.lazyRowExtent;
    final lazyWidths = widget.lazyColumnWidths;
    if (lazyExtent != null &&
        lazyWidths != null &&
        widget.useInternalVerticalScroll &&
        widget.maxHeight.isFinite &&
        widget.rowSublineBuilder == null &&
        widget.columns.every(
          (column) =>
              lazyWidths.containsKey(column.id) ||
              column.id == '__adaptive_spacer__',
        )) {
      return _buildLazyRows(lazyExtent, lazyWidths);
    }
    final bodyRows = _bodyRowsCache ??= _buildBodyRows(context);
    final frozen = _dragFrozenWidths;
    final effectiveColumnWidths = <int, TableColumnWidth>{
      ...widget.colWidths,
      for (var i = 0; i < widget.columns.length; i++)
        if (_resizedWidths[widget.columns[i].id] ??
                frozen?[widget.columns[i].id]
            case final width?)
          i: FixedColumnWidth(width),
    };

    final table = Table(
      columnWidths: effectiveColumnWidths,
      border:
          widget.enableColumnResizing
              ? TableBorder(
                verticalInside: BorderSide(
                  color: context.chessColors.divider,
                  width: 0.5,
                ),
              )
              : null,
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        if (widget.showHeader) _headerRow(),
        ...bodyRows,
        if (widget.footer != null) _footerRow(),
      ],
    );

    Widget content =
        widget.enableRowHover
            ? MouseRegion(onExit: (_) => _setHover(null), child: table)
            : table;
    // A Table paints every cell with no viewport culling. Its own layer lets
    // a scroll (internal or an ancestor's) move a cached picture instead of
    // repainting every row on every scroll frame.
    content = RepaintBoundary(child: content);

    if (widget.useInternalVerticalScroll) {
      final double maxBodyHeight =
          widget.maxHeight.isFinite ? widget.maxHeight : 600.0;
      content = ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxBodyHeight),
        child: SingleChildScrollView(
          controller: widget.scrollController,
          physics: const DesktopScrollPhysics(),
          child: content,
        ),
      );
    }

    return content;
  }

  List<TableRow> _buildBodyRows(BuildContext context) {
    // Pre-resolve sublines so we don't ask the builder twice per row.
    final sublines =
        _sublinesCache ??= () {
          final resolved = <int, Widget>{};
          if (widget.rowSublineBuilder != null) {
            for (var i = 0; i < widget.rows.length; i++) {
              final s = widget.rowSublineBuilder!(context, widget.rows[i]);
              if (s != null) resolved[i] = s;
            }
          }
          return resolved;
        }();
    return [
      for (var i = 0; i < widget.rows.length; i++) ...[
        _bodyRow(i, hasSubline: sublines.containsKey(i)),
        if (sublines.containsKey(i)) _sublineRow(i, sublines[i]!),
      ],
    ];
  }

  Widget _buildLazyRows(double extent, Map<String, double> widths) {
    final resolved = <double>[
      for (final column in widget.columns)
        _resizedWidths[column.id] ?? widths[column.id] ?? 0,
    ];
    final naturalWidth = resolved.fold(0.0, (sum, width) => sum + width);
    final tableWidth =
        naturalWidth < widget.sublineTargetWidth
            ? widget.sublineTargetWidth
            : naturalWidth;
    final flexibleColumns = <int>[
      for (var i = 0; i < widget.columns.length; i++)
        if (widget.columns[i].flex != null &&
            !_resizedWidths.containsKey(widget.columns[i].id))
          i,
    ];
    // A lone flexible column gets exactly `tableWidth - fixed columns`, which
    // the Table works out at layout time from MaxColumnWidth(base, flex). That
    // keeps the column widths independent of the table width, so a resize
    // frame can reuse the body sliver below. Several flexible columns share
    // the slack by flex on top of their base widths, which Table's own flex
    // split does not reproduce, so they keep resolving here.
    final singleFlexIndex =
        flexibleColumns.length == 1 ? flexibleColumns.single : null;
    if (singleFlexIndex == null) {
      final flexTotal = flexibleColumns.fold(
        0.0,
        (sum, index) => sum + widget.columns[index].flex!,
      );
      for (final index in flexibleColumns) {
        resolved[index] +=
            (tableWidth - naturalWidth) *
            widget.columns[index].flex! /
            flexTotal;
      }
    }
    final columnWidths = <int, TableColumnWidth>{
      for (var i = 0; i < resolved.length; i++)
        i:
            i == singleFlexIndex
                ? MaxColumnWidth(
                  FixedColumnWidth(resolved[i]),
                  FlexColumnWidth(widget.columns[i].flex!),
                )
                : FixedColumnWidth(resolved[i]),
    };
    final border =
        widget.enableColumnResizing
            ? TableBorder(
              verticalInside: BorderSide(
                color: context.chessColors.divider,
                width: 0.5,
              ),
            )
            : null;
    final bodyKey = (
      extent,
      singleFlexIndex,
      widget.enableColumnResizing,
      resolved.join(','),
    );
    if (_lazyBodyCache == null || _lazyBodyCacheKey != bodyKey) {
      _lazyBodyCacheKey = bodyKey;
      _lazyBodyCache = SliverFixedExtentList(
        itemExtent: extent,
        delegate: SliverChildBuilderDelegate(
          (context, index) => Table(
            columnWidths: columnWidths,
            border: border,
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [_bodyRow(index, hasSubline: false, height: extent)],
          ),
          childCount: widget.rows.length,
          addAutomaticKeepAlives: false,
        ),
      );
    }
    final content = SizedBox(
      width: tableWidth,
      height: widget.maxHeight,
      child: CustomScrollView(
        controller: widget.scrollController,
        physics: const DesktopScrollPhysics(),
        // A short cache keeps notation controls bounded by the viewport,
        // even when many pages have been loaded into the table.
        scrollCacheExtent: ScrollCacheExtent.pixels(extent * 2),
        slivers: [
          if (widget.showHeader)
            SliverToBoxAdapter(
              child: Table(
                columnWidths: columnWidths,
                border: border,
                children: [_headerRow()],
              ),
            ),
          _lazyBodyCache!,
          if (widget.footer != null) SliverToBoxAdapter(child: widget.footer!),
        ],
      ),
    );
    return widget.enableRowHover
        ? MouseRegion(onExit: (_) => _setHover(null), child: content)
        : content;
  }

  // ---------------------------------------------------------------------
  // TableRow builders
  // ---------------------------------------------------------------------

  TableRow _headerRow() {
    return TableRow(
      decoration: BoxDecoration(
        color: context.chessColors.background,
        border: Border(
          bottom: BorderSide(color: context.chessColors.divider, width: 1),
        ),
      ),
      children: [for (final col in widget.columns) _headerCell(col)],
    );
  }

  Widget _headerCell(AdaptiveColumn<T> col) {
    final canResize =
        widget.enableColumnResizing && col.id != '__adaptive_spacer__';
    final key = _headerCellKeys.putIfAbsent(col.id, GlobalKey.new);
    return SizedBox(
      key: key,
      height: widget.headerHeight,
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          Padding(
            padding: widget.padding,
            child: Align(
              alignment: col.headerAlignment,
              child: _buildHeaderCell(col),
            ),
          ),
          if (canResize)
            Positioned(
              top: 0,
              right: 0,
              bottom: 0,
              width: 9,
              child: _ColumnResizeHandle(
                key: ValueKey<String>('adaptive-column-resizer-${col.id}'),
                active: _resizedWidths.containsKey(col.id),
                onDragStart: () => _startColumnResize(col),
                onDragUpdate: (delta) => _updateColumnResize(col, delta),
                onDragEnd: _endColumnResize,
                onReset: () => _resetColumnResize(col),
              ),
            ),
        ],
      ),
    );
  }

  void _startColumnResize(AdaptiveColumn<T> col) {
    // Flex columns (the trailing spacer included) are cheap and keep
    // absorbing slack; only content-measured columns are frozen.
    _dragFrozenWidths = {
      for (final column in widget.columns)
        if (column.flex == null)
          if (_headerWidth(column) case final width?) column.id: width,
    };
    if (_resizedWidths.containsKey(col.id)) return;
    final width = _headerWidth(col);
    if (width == null) return;
    _resizedWidths[col.id] = width;
  }

  double? _headerWidth(AdaptiveColumn<T> col) {
    final renderObject =
        _headerCellKeys[col.id]?.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;
    return renderObject.size.width;
  }

  void _endColumnResize() {
    if (_dragFrozenWidths == null) return;
    // The other columns go back to sizing by their content.
    setState(() => _dragFrozenWidths = null);
  }

  void _updateColumnResize(AdaptiveColumn<T> col, double delta) {
    final current = _resizedWidths[col.id];
    if (current == null) return;
    final next = (current + delta).clamp(col.resizeMinWidth, 2400.0);
    if (next == current) return;
    setState(() => _resizedWidths[col.id] = next);
  }

  void _resetColumnResize(AdaptiveColumn<T> col) {
    if (!_resizedWidths.containsKey(col.id)) return;
    setState(() => _resizedWidths.remove(col.id));
  }

  Widget _buildHeaderCell(AdaptiveColumn<T> col) {
    final canSort = col.sortField != null && widget.onSortChanged != null;
    final active = canSort && widget.sortState?.field == col.sortField;
    final direction = active ? widget.sortState!.direction : null;
    final label = _HeaderLabel(label: col.label, emphasized: active);

    Widget headerContent;
    if (!canSort) {
      headerContent = label;
    } else {
      headerContent = _SortableHeader(
        label: label,
        direction: direction,
        alignment: col.headerAlignment,
        onTap: () => _cycleSort(col.sortField!),
      );
    }

    if (col.tooltip == null) return headerContent;
    return DesktopTooltip(message: col.tooltip!, child: headerContent);
  }

  void _cycleSort(GamebaseSortField field) {
    final cb = widget.onSortChanged;
    if (cb == null) return;
    final current = widget.sortState;
    if (current == null || current.field != field) {
      cb(
        AdaptiveSortState(field: field, direction: GamebaseSortDirection.desc),
      );
      return;
    }
    if (current.direction == GamebaseSortDirection.desc) {
      cb(AdaptiveSortState(field: field, direction: GamebaseSortDirection.asc));
      return;
    }
    cb(null);
  }

  TableRow _bodyRow(int rowIndex, {required bool hasSubline, double? height}) {
    final row = widget.rows[rowIndex];
    final hovered = _hoveredIndex == rowIndex;
    final decoration = _decorationFor(
      row: row,
      hovered: hovered,
      // When the row has a subline, the bottom separator lives on the
      // subline row instead — keeping the divider snug under the subline.
      includeBottomSeparator: !hasSubline && rowIndex < widget.rows.length - 1,
    );

    return TableRow(
      decoration: decoration,
      children:
          _rowCellsCache[(rowIndex, height)] ??= [
            for (var colIndex = 0; colIndex < widget.columns.length; colIndex++)
              _buildInteractiveCell(
                row: row,
                rowIndex: rowIndex,
                col: widget.columns[colIndex],
                rowKey: colIndex == 0 ? widget.rowKeyBuilder?.call(row) : null,
                height: height,
              ),
          ],
    );
  }

  TableRow _sublineRow(int rowIndex, Widget subline) {
    final row = widget.rows[rowIndex];
    final hovered = _hoveredIndex == rowIndex;
    final decoration = _decorationFor(
      row: row,
      hovered: hovered,
      includeBottomSeparator: rowIndex < widget.rows.length - 1,
    );

    final Widget sublineContent = _draggableRow(
      row,
      MouseRegion(
        onEnter: widget.enableRowHover ? (_) => _enterRowHover(rowIndex) : null,
        onHover:
            widget.enableRowHover ? (_) => _restoreRowHover(rowIndex) : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown:
              widget.onRowTap == null && widget.onRowDoubleTap == null
                  ? null
                  : _captureGestureModifiers,
          onTap:
              widget.onRowTap == null
                  ? null
                  : () => widget.onRowTap!(
                    row,
                    inNewTab: _newTabForGesture(),
                    shiftPressed: _shiftForGesture(),
                  ),
          onDoubleTap:
              widget.onRowDoubleTap == null
                  ? null
                  : () => widget.onRowDoubleTap!(
                    row,
                    inNewTab: _newTabForGesture(),
                  ),
          onSecondaryTapUp:
              widget.onRowSecondaryTap == null
                  ? null
                  : (d) => widget.onRowSecondaryTap!(row, d.globalPosition),
          onLongPressStart:
              widget.openContextMenuOnLongPress &&
                      widget.onRowSecondaryTap != null
                  ? (d) => widget.onRowSecondaryTap!(row, d.globalPosition)
                  : null,
          child: Padding(
            padding: widget.padding.add(const EdgeInsets.only(bottom: 7)),
            child: subline,
          ),
        ),
      ),
    );

    return TableRow(
      decoration: decoration,
      children: [
        // Column 0 paints the subline at full row width via a custom
        // RenderObject whose intrinsic width is 0 — so the subline never
        // bloats column 0's measurement — but whose paint footprint spans
        // `sublineTargetWidth`. Other columns collapse to zero width.
        _SublineCell(
          targetWidth: widget.sublineTargetWidth,
          child: sublineContent,
        ),
        for (var i = 1; i < widget.columns.length; i++) const SizedBox.shrink(),
      ],
    );
  }

  TableRow _footerRow() {
    // Footer paints across the full row via _SublineCell (zero intrinsic
    // width) so pagination footers ("Load more" / spinner) never inflate
    // column 0's IntrinsicColumnWidth — that used to shift every column
    // whenever the footer widget swapped mid-scroll.
    return TableRow(
      children: [
        _SublineCell(
          targetWidth: widget.sublineTargetWidth,
          child: Padding(
            padding: widget.padding.add(
              const EdgeInsets.symmetric(vertical: 6),
            ),
            child: widget.footer!,
          ),
        ),
        for (var i = 1; i < widget.columns.length; i++) const SizedBox.shrink(),
      ],
    );
  }

  BoxDecoration _decorationFor({
    required T row,
    required bool hovered,
    required bool includeBottomSeparator,
  }) {
    final override = widget.rowDecorationBuilder?.call(row, hovered);
    if (override != null) return override;
    return BoxDecoration(
      color: hovered ? context.chessColors.hover : Colors.transparent,
      border:
          includeBottomSeparator && widget.rowSeparator
              ? Border(
                bottom: BorderSide(
                  color: context.chessColors.divider,
                  width: 0.5,
                ),
              )
              : null,
    );
  }

  // ---------------------------------------------------------------------
  // Cell builders
  // ---------------------------------------------------------------------

  Widget _buildInteractiveCell({
    required T row,
    required int rowIndex,
    required AdaptiveColumn<T> col,
    required Key? rowKey,
    double? height,
  }) {
    Widget child = ConstrainedBox(
      constraints: BoxConstraints(minHeight: height ?? widget.rowMinHeight),
      child: Padding(
        padding: widget.padding.add(const EdgeInsets.symmetric(vertical: 6)),
        child: Align(
          alignment: col.cellAlignment,
          child: col.cellBuilder(context, row),
        ),
      ),
    );
    if (rowKey != null) {
      child = KeyedSubtree(key: rowKey, child: child);
    }

    return MouseRegion(
      onEnter: widget.enableRowHover ? (_) => _enterRowHover(rowIndex) : null,
      onHover: widget.enableRowHover ? (_) => _restoreRowHover(rowIndex) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown:
            widget.onRowTap == null && widget.onRowDoubleTap == null
                ? null
                : _captureGestureModifiers,
        onTap:
            widget.onRowTap == null
                ? null
                : () => widget.onRowTap!(
                  row,
                  inNewTab: _newTabForGesture(),
                  shiftPressed: _shiftForGesture(),
                ),
        onDoubleTap:
            widget.onRowDoubleTap == null
                ? null
                : () =>
                    widget.onRowDoubleTap!(row, inNewTab: _newTabForGesture()),
        onSecondaryTapUp:
            widget.onRowSecondaryTap == null
                ? null
                : (d) => widget.onRowSecondaryTap!(row, d.globalPosition),
        onLongPressStart:
            widget.openContextMenuOnLongPress &&
                    widget.onRowSecondaryTap != null
                ? (d) => widget.onRowSecondaryTap!(row, d.globalPosition)
                : null,
        child: _draggableRow(row, child),
      ),
    );
  }

  /// Wraps one cell of [row] so pressing anywhere on the row and dragging
  /// lifts its game. Every cell carries the same payload: a table row has no
  /// single widget of its own to wrap.
  Widget _draggableRow(T row, Widget cell) {
    final payload = widget.rowDragPayload?.call(row);
    if (payload == null) return cell;
    return GameDragSource(payload: payload, child: cell);
  }
}

/// Narrow hit target centered on a column boundary. The one-pixel rule stays
/// visible at rest so the table reads as resizable before the first hover;
/// hover and active states use the shell accent for immediate feedback.
class _ColumnResizeHandle extends StatefulWidget {
  const _ColumnResizeHandle({
    super.key,
    required this.active,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onReset,
  });

  final bool active;
  final VoidCallback onDragStart;
  final ValueChanged<double> onDragUpdate;
  final VoidCallback onDragEnd;
  final VoidCallback onReset;

  @override
  State<_ColumnResizeHandle> createState() => _ColumnResizeHandleState();
}

class _ColumnResizeHandleState extends State<_ColumnResizeHandle> {
  bool _hovered = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final highlighted = _hovered || _dragging || widget.active;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: widget.onReset,
        onHorizontalDragStart: (_) {
          widget.onDragStart();
          setState(() => _dragging = true);
        },
        onHorizontalDragUpdate:
            (details) => widget.onDragUpdate(details.delta.dx),
        onHorizontalDragEnd: (_) {
          widget.onDragEnd();
          setState(() => _dragging = false);
        },
        onHorizontalDragCancel: () {
          widget.onDragEnd();
          setState(() => _dragging = false);
        },
        child: Align(
          alignment: Alignment.centerRight,
          // Eased over a readable span: the old 80 ms linear step read as
          // the rule blinking between widths rather than thickening.
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            width: highlighted ? 2 : 1,
            color:
                highlighted
                    ? context.chessColors.accent
                    : context.chessColors.divider,
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// Subline cell — zero intrinsic width, paints child at row-width.
// =====================================================================

/// Cell widget whose render object reports `0` for intrinsic width but
/// lays out its child at `targetWidth` and paints it from the cell's
/// origin. The other cells in the subline row collapse to 0 width, so the
/// child visually spans the entire row without inflating column 0's
/// measured width.
class _SublineCell extends SingleChildRenderObjectWidget {
  const _SublineCell({required this.targetWidth, required Widget child})
    : super(child: child);

  final double targetWidth;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _SublineCellRender(targetWidth: targetWidth);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _SublineCellRender renderObject,
  ) {
    renderObject.targetWidth = targetWidth;
  }
}

class _SublineCellRender extends RenderProxyBox {
  _SublineCellRender({required double targetWidth})
    : _targetWidth = targetWidth;

  double _targetWidth;
  double get targetWidth => _targetWidth;
  set targetWidth(double value) {
    if (value == _targetWidth) return;
    _targetWidth = value;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;
  @override
  double computeMaxIntrinsicWidth(double height) => 0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      child?.getMinIntrinsicHeight(_targetWidth) ?? 0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      child?.getMaxIntrinsicHeight(_targetWidth) ?? 0;

  @override
  void performLayout() {
    final c = child;
    if (c == null) {
      size = Size.zero;
      return;
    }
    c.layout(
      BoxConstraints(
        minWidth: 0,
        maxWidth: _targetWidth,
        minHeight: 0,
        maxHeight: double.infinity,
      ),
      parentUsesSize: true,
    );
    // Intrinsic width stays zero via compute*IntrinsicWidth above; the
    // laid-out box still has to satisfy the table cell's tight width
    // constraint on recent Flutter builds.
    final cellWidth =
        constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : constraints.minWidth;
    size = constraints.constrain(Size(cellWidth, c.size.height));
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    // Default hitTest clips to size (0, height); the child paints across
    // the full row width, so we hand-roll a hit test that delegates to
    // the child within its painted bounds.
    final c = child;
    if (c == null) return false;
    if (position.dx < 0 ||
        position.dx > _targetWidth ||
        position.dy < 0 ||
        position.dy > size.height) {
      return false;
    }
    final hit = result.addWithPaintOffset(
      offset: Offset.zero,
      position: position,
      hitTest: (BoxHitTestResult childResult, Offset transformed) {
        return c.hitTest(childResult, position: transformed);
      },
    );
    if (hit) {
      result.add(BoxHitTestEntry(this, position));
    }
    return hit;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final c = child;
    if (c == null) return;
    context.paintChild(c, offset);
  }
}

/// Invisible flex column auto-appended when no caller column claims slack.
/// Keeps every TableRow at the rail's full width so the table reads as
/// edge-to-edge instead of left-aligned with empty space on the right.
AdaptiveColumn<T> _spacerColumn<T>() {
  return AdaptiveColumn<T>(
    id: '__adaptive_spacer__',
    label: '',
    flex: 1,
    cellBuilder: (_, __) => const SizedBox.shrink(),
  );
}

class _HeaderLabel extends StatelessWidget {
  const _HeaderLabel({required this.label, this.emphasized = false});

  final String label;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color:
            emphasized ? context.chessColors.accent : context.chessColors.muted,
        fontSize: 10,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.55,
      ),
    );
  }
}

/// Clickable header with sort-direction indicator. Hover affordance is a
/// faint underline + cursor change; active sort tints the label and shows
/// the arrow inline. Click cycles desc → asc → off.
class _SortableHeader extends StatefulWidget {
  const _SortableHeader({
    required this.label,
    required this.direction,
    required this.alignment,
    required this.onTap,
  });

  final Widget label;
  final GamebaseSortDirection? direction;
  final Alignment alignment;
  final VoidCallback onTap;

  @override
  State<_SortableHeader> createState() => _SortableHeaderState();
}

class _SortableHeaderState extends State<_SortableHeader> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final dir = widget.direction;
    final arrow =
        dir == null
            ? null
            : Icon(
              dir == GamebaseSortDirection.asc
                  ? Icons.arrow_drop_up_rounded
                  : Icons.arrow_drop_down_rounded,
              size: 14,
              color: context.chessColors.accent,
            );
    // Hover-only arrow so users can see the affordance before they commit
    // to a sort. The faint outlined glyph hints that the column is
    // sortable without competing with the active sort's filled arrow.
    final hoverHint =
        (dir == null && _hovered)
            ? Padding(
              padding: EdgeInsets.only(left: 2),
              child: Icon(
                Icons.unfold_more_rounded,
                size: 12,
                color: context.chessColors.secondary,
              ),
            )
            : null;

    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment:
                widget.alignment.x > 0
                    ? MainAxisAlignment.end
                    : MainAxisAlignment.start,
            children: [
              Flexible(child: widget.label),
              if (arrow != null) arrow,
              if (hoverHint != null) hoverHint,
            ],
          ),
        ),
      ),
    );
  }
}
