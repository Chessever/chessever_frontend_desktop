import 'package:chessever/desktop/widgets/compact_board_workspace.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/auth/web_pgn_access.dart';
import 'package:chessground/chessground.dart' show PieceAssets;
import 'package:flutter/foundation.dart'
    show ValueListenable, kIsWeb, listEquals, mapEquals, setEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart' show useEffect;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/shell/desktop_nav_icons.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/services/local_pgn_performance_log.dart';
import 'package:chessever/desktop/widgets/commentary_symbol_shortcuts.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_header_icon_button.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/utils/notation_vertical_navigation.dart';
import 'package:chessever/desktop/utils/notation_variation_placement.dart';
import 'package:chessever/desktop/utils/notation_move_timing.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/services/board_cut_previous_moves.dart';
import 'package:chessever/repository/gamebase/collections/collection_copy_pgn.dart';
import 'package:chessever/repository/gamebase/collections/collection_copy_rules.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:chessever/screens/chessboard/notation/notation_pointer.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever/screens/chessboard/game_review/classification_style.dart';
import 'package:chessever/screens/chessboard/utils/chessever_annotation.dart';
import 'package:chessever/screens/chessboard/utils/pgn_external_compat.dart';
import 'package:chessever/screens/chessboard/utils/pgn_source_credit.dart';
import 'package:chessever/screens/chessboard/widgets/nag_display.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show GamesTourModel;
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart'
    show baseGameProvider;
import 'package:chessever/services/lichess_move_annotations_service.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/date_time_provider.dart';
import 'package:chessever/utils/eco_openings.dart';
import 'package:chessever/utils/figurine_notation.dart';

enum NotationLayoutMode { ladder, inline }

class NotationVariationCollapseController {
  Object? _owner;
  VoidCallback? _collapseAll;
  VoidCallback? _expandAll;

  void collapseAll() => _collapseAll?.call();
  void expandAll() => _expandAll?.call();

  void _attach({
    required Object owner,
    required VoidCallback collapseAll,
    required VoidCallback expandAll,
  }) {
    _owner = owner;
    _collapseAll = collapseAll;
    _expandAll = expandAll;
  }

  void _detach(Object owner) {
    if (!identical(_owner, owner)) return;
    _owner = null;
    _collapseAll = null;
    _expandAll = null;
  }
}

typedef _TranspositionIndex = Map<String, List<ChessMovePointer>>;
typedef _NotationPositionAspect = ({String pointer, String position});

class _NotationPositionMarkers extends InheritedModel<_NotationPositionAspect> {
  const _NotationPositionMarkers({
    required this.phone,
    required this.positionArrowKeys,
    required this.repertoireKeys,
    required this.timings,
    required this.transpositions,
    required this.onJump,
    required super.child,
  });

  final Set<String> positionArrowKeys;
  final Set<String> repertoireKeys;
  final bool phone;
  final NotationMoveTimingIndex timings;
  final _TranspositionIndex transpositions;
  final ValueChanged<ChessMovePointer> onJump;

  static _NotationPositionMarkers? forMove(
    BuildContext context,
    ChessMovePointer pointer,
    String position,
  ) => InheritedModel.inheritFrom<_NotationPositionMarkers>(
    context,
    aspect: (pointer: NotationPointer.encode(pointer), position: position),
  );

  @override
  bool updateShouldNotify(covariant _NotationPositionMarkers oldWidget) {
    return phone != oldWidget.phone ||
        timings != oldWidget.timings ||
        !setEquals(positionArrowKeys, oldWidget.positionArrowKeys) ||
        !setEquals(repertoireKeys, oldWidget.repertoireKeys) ||
        transpositions != oldWidget.transpositions ||
        onJump != oldWidget.onJump;
  }

  @override
  bool updateShouldNotifyDependent(
    covariant _NotationPositionMarkers oldWidget,
    Set<_NotationPositionAspect> dependencies,
  ) {
    if (phone != oldWidget.phone || onJump != oldWidget.onJump) return true;
    for (final aspect in dependencies) {
      final pointer = NotationPointer.decode(aspect.pointer);
      final before = oldWidget.timings.at(pointer);
      final after = timings.at(pointer);
      if (before?.elapsed != after?.elapsed ||
          before?.remaining != after?.remaining ||
          before?.isRecorded != after?.isRecorded ||
          oldWidget.positionArrowKeys.contains(aspect.position) !=
              positionArrowKeys.contains(aspect.position) ||
          oldWidget.repertoireKeys.contains(aspect.position) !=
              repertoireKeys.contains(aspect.position) ||
          !notationPointerListsEqual(
            oldWidget.transpositions[aspect.position] ?? const [],
            transpositions[aspect.position] ?? const [],
          )) {
        return true;
      }
    }
    return false;
  }
}

String _notationFenPositionKey(String fen) {
  final parts = fen.trim().split(RegExp(r'\s+'));
  if (parts.length < 4) return fen.trim();
  return parts.take(4).join(' ');
}

_TranspositionIndex _buildTranspositionIndex(ChessGame game) {
  final all = <String, List<ChessMovePointer>>{};

  void visit(ChessLine line, ChessMovePointer prefix) {
    for (var i = 0; i < line.length; i++) {
      final move = line[i];
      final pointer = <int>[...prefix, i];
      final key = _notationFenPositionKey(move.fen);
      all.putIfAbsent(key, () => <ChessMovePointer>[]).add(pointer);
      final variations = move.variations;
      if (variations == null) continue;
      for (var v = 0; v < variations.length; v++) {
        visit(variations[v], <int>[...pointer, v]);
      }
    }
  }

  visit(game.mainline, const <int>[]);
  return Map<String, List<ChessMovePointer>>.unmodifiable({
    for (final entry in all.entries)
      if (entry.value.length > 1)
        entry.key: List<ChessMovePointer>.unmodifiable(entry.value),
  });
}

bool _samePointer(ChessMovePointer a, ChessMovePointer b) =>
    a.length == b.length &&
    Iterable<int>.generate(a.length).every((i) => a[i] == b[i]);

ChessMovePointer? _nextTranspositionPointer(
  List<ChessMovePointer>? pointers,
  ChessMovePointer current,
) {
  if (pointers == null || pointers.length < 2) return null;
  final index = pointers.indexWhere((p) => _samePointer(p, current));
  if (index < 0) return pointers.first;
  return pointers[(index + 1) % pointers.length];
}

@visibleForTesting
class NotationHeaderMetadata {
  const NotationHeaderMetadata({
    this.event,
    this.round,
    this.date,
    this.eco,
    this.opening,
  });

  final String? event;
  final String? round;
  final String? date;
  final String? eco;
  final String? opening;

  bool get hasAny =>
      event != null ||
      round != null ||
      date != null ||
      eco != null ||
      opening != null;

  /// In a broadcast "3.5" identifies board five of round three. Keep the
  /// full PGN tag for exports, commentary and game information.
  String? get roundLabel {
    final source = round;
    if (source == null) return null;
    final number = _roundWithBoard.firstMatch(source)?.group(1);
    return number == null ? source : 'Rd $number';
  }
}

@visibleForTesting
NotationHeaderMetadata notationHeaderMetadataFromPgn(
  Map<String, Object?> metadata, {
  String? fallbackEvent,
  String? fallbackRound,
}) {
  String? header(String key) {
    final raw = metadata[key]?.toString().trim();
    if (raw == null || raw.isEmpty || raw == '?') return null;
    return raw;
  }

  final broadcastName =
      header('BroadcastName') ??
      header('Broadcast Name') ??
      header('GroupBroadcastName') ??
      header('Group Broadcast Name');

  final eco = header('ECO');
  return NotationHeaderMetadata(
    event: broadcastName ?? header('Event') ?? fallbackEvent,
    round: header('Round') ?? fallbackRound,
    date: _notationDateLabel(header('Date')),
    eco: eco,
    opening: header('Opening') ?? EcoOpenings.getOpeningName(eco),
  );
}

final _roundWithBoard = RegExp(
  r'^(?:r(?:ound|d\.?)?\s*)?([0-9]+)(?:\.[0-9]+)?$',
  caseSensitive: false,
);
final _partialNotationDateYear = RegExp(r'^([0-9]{4})[.-]');

String? _notationDateLabel(String? date) {
  if (date == null || !date.contains('?')) return date;
  return _partialNotationDateYear.firstMatch(date)?.group(1);
}

/// Whether the notation under this scope may hand out the game's PGN.
///
/// A game read from a published collection is the author's work: it is
/// replayed and never copied out, so its notation (in the Collections
/// preview and on the board) offers "Copy FEN" but not "Copy PGN". Without a
/// scope the notation behaves as it always has.
class NotationExportScope extends InheritedWidget {
  const NotationExportScope({
    super.key,
    required this.allowPgnCopy,
    this.copyLevel = CollectionCopyLevel.full,
    required super.child,
  });

  final bool allowPgnCopy;

  /// What "Copy PGN" carries for a collection game (CONTRACT §10): at
  /// `moves`, the headers and main line only.
  final CollectionCopyLevel copyLevel;

  static bool allowsPgnCopy(BuildContext context) =>
      context
          .getInheritedWidgetOfExactType<NotationExportScope>()
          ?.allowPgnCopy ??
      true;

  static CollectionCopyLevel copyLevelOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<NotationExportScope>()?.copyLevel ??
      CollectionCopyLevel.full;

  /// Whether the game's own comments may be handed to the reader, as the
  /// text a comment editor opens with: only where a copy carries them.
  static bool textMayLeave(BuildContext context) => collectionTextMayLeave(
    allowCopy: allowsPgnCopy(context),
    level: copyLevelOf(context),
  );

  @override
  bool updateShouldNotify(NotationExportScope oldWidget) =>
      oldWidget.allowPgnCopy != allowPgnCopy ||
      oldWidget.copyLevel != copyLevel;
}

/// Vertical ladder rendering of a [ChessGame] tree with arbitrary-depth
/// expand/collapse — the same mental model the mobile token-builder uses
/// (`shouldCollapseByDefault` + `_collapsedVariationIds` /
/// `_expandedVariationIds`), adapted to the desktop's indented layout.
///
/// Click any move chip ⇒ [onJump] receives that pointer.
/// Click a variation chevron ⇒ that variation toggles between expanded
/// and a one-line `… N moves` placeholder. Variations on the path to the
/// active pointer are always force-expanded so the cursor can never hide
/// inside a collapsed branch.
class NotationLadderView extends StatefulWidget {
  const NotationLadderView({
    super.key,
    required this.game,
    required this.activePointer,
    required this.onJump,
    this.showActiveHighlight = true,
    this.lichessAnnotations = const <int, LichessMoveAnnotation>{},
    this.fetchedCommentText,
    this.userNags = const <int, List<int>>{},
    this.onSetUserQualityNag,
    this.onToggleUserNag,
    this.onClearUserNags,
    this.onToggleMoveNag,
    this.onClearMoveNags,
    this.onClearMoveQualityAnnotation,
    this.onClearAllCommentary,
    this.onSetMoveComment,
    this.onEditPositionedComment,
    this.onClearMoveTextComments,
    this.beforeMoveCommentShortcutLabel,
    this.afterMoveCommentShortcutLabel,
    this.onPromoteVariation,
    this.onDeleteVariation,
    this.onTrimContinuation,
    this.onCutPreviousMoves,
    this.cutPreviousMovesShortcutLabel = '[',
    this.autoCollapseDepth = 1 << 30,
    this.autoCollapseMoveThreshold = 1 << 30,
    this.scrollController,
    this.useFigurine = false,
    this.rawPgnMode = false,
    this.onToggleRawPgnMode,
    this.rawPgnModeShortcutLabel,
    this.pieceAssets,
    this.layoutModeController,
    this.onSwitchLayout,
    this.visibleMoveOrderController,
    this.variationCollapseController,
    this.showHeader = true,
    this.phoneLayout = false,
    this.headerTrailing,
    this.fallbackEvent,
    this.fallbackRound,
    this.onOpenEvent,
    this.onOpenOpening,
    this.liveGameId,
    this.liveSourceGame,
    this.positionArrowKeys = const <String>{},
    this.repertoireKeys = const <String>{},
    this.movesOnly = false,
    this.keepParentScrollPosition = false,
    this.footer,
  });

  /// Optional external controller for the ladder/inline toggle. When
  /// supplied, the view's mode follows the notifier and any internal
  /// toggle (header switch) writes back to it. Lets the host wire a
  /// keyboard shortcut (`Tab`) without the host having to mirror layout
  /// state itself.
  final ValueNotifier<NotationLayoutMode>? layoutModeController;

  /// Use the same persisted setting as the board's keyboard shortcut.
  final VoidCallback? onSwitchLayout;
  final NotationVariationCollapseController? variationCollapseController;

  /// Whether to show the notation header chrome (title, collapse/expand, help).
  /// Compact previews can hide it while keeping the same move rendering.
  final bool showHeader;
  final bool phoneLayout;

  /// Optional caller-owned action at the far right of the metadata/ECO row.
  final Widget? headerTrailing;
  final String? fallbackEvent;
  final String? fallbackRound;

  /// Opens the game's event from its name in the header.
  final VoidCallback? onOpenEvent;

  /// Opens the page about the game's opening from its ECO code or its name.
  final VoidCallback? onOpenOpening;

  /// A visible broadcast keeps its real pending move during replay. The
  /// selected game provides the initial clock as the live subscription starts.
  final String? liveGameId;
  final GamesTourModel? liveSourceGame;

  /// Normalized position keys that have user-drawn arrows/circles.
  final Set<String> positionArrowKeys;

  /// Keys (`repertoirePositionKey`) of positions saved in the Repertoire:
  /// every move that reaches one carries a small mark.
  final Set<String> repertoireKeys;

  /// For a host that edits lines but keeps no comments or symbols and binds
  /// none of the Board's editing keys: the move menu leaves those out.
  final bool movesOnly;

  /// A move arriving in one of several boards must not scroll the page.
  final bool keepParentScrollPosition;

  /// Shown inside the moves' scroll, right after the last move, so it
  /// scrolls with them. The board supplies Report, plus Like on phones.
  final Widget? footer;

  /// Optional sink for the exact visible move-token traversal order rendered
  /// by this widget after expand/collapse state is applied. Board-level
  /// Arrow Up/Down navigation reads this so keyboard highlight movement
  /// matches the user's current notation view.
  final ValueNotifier<List<ChessMovePointer>>? visibleMoveOrderController;

  /// Optional externally-owned scroll controller. When provided, callers
  /// can drive notation scrolling from outside (e.g. the PageUp/PageDown
  /// keyboard shortcut wired on the board pane). When null, the widget
  /// creates and disposes its own controller.
  final ScrollController? scrollController;

  final ChessGame game;
  final ChessMovePointer activePointer;
  final ValueChanged<ChessMovePointer> onJump;
  final bool showActiveHighlight;

  /// Lichess analysis annotations keyed by zero-based mainline half-move
  /// index (`0` == move #1 white, `1` == move #1 black, ...). Only consulted
  /// for moves on the original mainline path; variation moves never have
  /// entries here.
  final Map<int, LichessMoveAnnotation> lichessAnnotations;

  /// Editable fetched text, separate from the merged symbol/report annotation.
  final Map<int, String>? fetchedCommentText;

  /// User-applied NAGs (`!`/`?`/...) keyed by the same zero-based mainline
  /// half-move index. Same scope as [lichessAnnotations] — mainline only.
  /// Sideline NAGs are stored directly on the selected [ChessMove].
  final Map<int, List<int>> userNags;

  /// Set or clear the user's quality NAG for a mainline half-move index.
  /// Hooked to the right-click menu on a mainline chip; null hides those
  /// entries.
  final void Function(int ply, int? nag)? onSetUserQualityNag;

  /// Toggle any supported NAG for a mainline half-move. Used by the desktop
  /// annotation toolbar; one active user glyph per NAG category is enforced
  /// by the caller's state layer.
  final void Function(int ply, int nag)? onToggleUserNag;

  /// Clear every user-applied NAG for a mainline half-move.
  final void Function(int ply)? onClearUserNags;

  /// Toggle/clear a NAG on any selected move pointer. Used for sidelines,
  /// where the symbol should live on that variation move, not on the
  /// zero-based mainline NAG overlay.
  final void Function(ChessMovePointer pointer, int nag)? onToggleMoveNag;
  final void Function(ChessMovePointer pointer)? onClearMoveNags;

  /// Clears quality symbols stored on the PGN move itself. Unlike
  /// [onClearUserNags], this works for imported mainline NAGs and variation
  /// moves as well as the transient mainline overlay.
  final void Function(ChessMovePointer pointer)? onClearMoveQualityAnnotation;
  final VoidCallback? onClearAllCommentary;

  /// Set or clear a comment attached to a move pointer. Passing null or an
  /// empty string clears the rendered comment block.
  final void Function(ChessMovePointer pointer, String? comment)?
  onSetMoveComment;
  final Future<void> Function(ChessMovePointer pointer, bool before)?
  onEditPositionedComment;
  final ValueChanged<ChessMovePointer>? onClearMoveTextComments;
  final String? beforeMoveCommentShortcutLabel;
  final String? afterMoveCommentShortcutLabel;

  /// Promote a variation to the mainline. Pointer is the head move of
  /// the variation (depth ≥ 3, i.e. `[…, varIdx, 0]`).
  final void Function(ChessMovePointer variationHeadPointer)?
  onPromoteVariation;

  /// Delete a variation outright. Same pointer shape as promote.
  final void Function(ChessMovePointer variationHeadPointer)? onDeleteVariation;

  /// Trim everything after [pointer] in the current line.
  final void Function(ChessMovePointer pointer)? onTrimContinuation;

  /// Keep the continuation after this exact move's position.
  final void Function(ChessMovePointer pointer)? onCutPreviousMoves;
  final String? cutPreviousMovesShortcutLabel;

  /// Variations are unfolded by default on desktop; callers may pass finite
  /// thresholds to opt back into mobile-style auto-collapse.
  final int autoCollapseDepth;
  final int autoCollapseMoveThreshold;

  /// Render K/Q/R/B/N as piece-set figurines when enabled in board settings.
  final bool useFigurine;

  /// Raw PGN mode (board settings): mainline moves only. Variations are not
  /// rendered and every annotation (comments, NAGs, source labels,
  /// classification badges) is hidden, as on the phone. A display filter
  /// only; it never widens what may be copied out of the game.
  final bool rawPgnMode;

  /// Flips the reader's raw PGN setting. When set, and while raw PGN mode is
  /// on, the move menu's annotations item turns it off (the per-view hide
  /// toggle could not show what the setting hides). The notation header has
  /// no raw PGN control: the board menu and Settings carry it.
  final VoidCallback? onToggleRawPgnMode;

  /// The bound key for [onToggleRawPgnMode], shown beside that menu item.
  final String? rawPgnModeShortcutLabel;
  final PieceAssets? pieceAssets;

  @override
  State<NotationLadderView> createState() => _NotationLadderViewState();
}

class _NotationLadderViewState extends State<NotationLadderView> {
  ScrollController? _ownedScroll;
  ScrollController get _scroll =>
      widget.scrollController ?? (_ownedScroll ??= DesktopScrollController());

  // Manual collapse/expand state, keyed by NotationPointer.encode of the
  // variation's head pointer (`[…, varIdx, 0]`). We track them as two
  // separate sets so we can apply the right resolution rule against the
  // per-variation auto-collapse default (see `_resolveCollapsed`).
  final Set<String> _collapsed = <String>{};
  final Set<String> _expanded = <String>{};

  // Active row key — re-allocated whenever the active pointer changes so
  // `Scrollable.ensureVisible` always finds a fresh widget to scroll to.
  GlobalKey _activeKey = GlobalKey();

  // Root of the rendered inline notation paragraph. Inline Arrow Up/Down must
  // follow Flutter's actual wrapped rows, so after layout we walk this subtree
  // and publish an active-relative row order from each `_InlineMove` box.
  final GlobalKey _inlineNotationKey = GlobalKey();

  // Reset manual collapse state when the underlying tree changes shape
  // (PGN reloaded, mainline length grew, etc.). We can't use ChessGame
  // identity because callers may rebuild the same logical game.
  String? _lastTreeSignature;
  ChessLine? _treeSignatureMainline;
  int _collapseEpoch = 0;
  ChessGame? _visibleOrderGame;
  int _visibleOrderCollapseEpoch = -1;
  Set<String> _visibleOrderForcedOpenIds = const <String>{};
  int? _visibleOrderAutoCollapseDepth;
  int? _visibleOrderAutoCollapseThreshold;
  bool? _visibleOrderRawPgnMode;
  List<ChessMovePointer> _cachedVisibleMoveOrder = const <ChessMovePointer>[];
  List<RenderedNotationMovePosition>? _cachedRenderedPositions;
  Size? _cachedRenderedRootSize;
  String? _cachedRenderedSignature;
  int _cachedRenderedCollapseEpoch = -1;
  bool? _cachedRenderedAnnotationsHidden;
  bool _renderedOrderPublishScheduled = false;
  List<ChessMovePointer> _pendingRenderedFallbackOrder =
      const <ChessMovePointer>[];
  NotationLayoutMode _layoutMode = NotationLayoutMode.ladder;
  bool _annotationsHidden = false;

  /// The per-view hide-annotations toggle, or raw PGN mode pinned on by
  /// board settings.
  bool get _effectiveAnnotationsHidden =>
      widget.rawPgnMode || _annotationsHidden;
  ChessLine? _indexedMainline;
  String? _indexedStartingFen;
  String? _indexedSignature;
  _TranspositionIndex _cachedTranspositions = const {};
  ChessGame? _timingGame;
  String? _timingControl;
  NotationMoveTimingIndex? _cachedTimings;

  /// Inline move widgets from the previous build, by pointer. A ply step
  /// changes two moves; reusing the other instances lets Flutter skip their
  /// subtrees and keeps the paragraph's spans identical, so it neither
  /// rebuilds every move nor lays the paragraph out again.
  final Map<String, (_InlineMoveSignature, Widget)> _inlineMoveCache = {};

  /// Ladder pair rows from the previous build, as [_inlineMoveCache].
  final Map<String, (_RowSignature, Widget)> _rowCache = {};

  /// The highlighted move, for [_InlineMoveSlot]s: a ply step re-renders the
  /// two slots whose highlight changed instead of the paragraph holding them.
  /// Stable key of the highlighted [_InlineMoveSlot], the scroll target.
  /// A per-step key would reparent the move and lay its paragraph out again.
  GlobalKey? _activeSlotKey;

  void _setActiveSlot(GlobalKey key, {required bool active}) {
    if (active) {
      _activeSlotKey = key;
    } else if (identical(_activeSlotKey, key)) {
      _activeSlotKey = null;
    }
  }

  final ValueNotifier<_ActiveInlineMove> _activeInlineMove = ValueNotifier(
    const _ActiveInlineMove('', null),
  );

  // Stable stand-ins for the widget's callbacks. Hosts pass fresh closures on
  // every build; cached moves call through these to reach the latest ones.
  void _forwardJump(ChessMovePointer pointer) => widget.onJump(pointer);
  void _forwardSetUserQualityNag(int ply, int? nag) =>
      widget.onSetUserQualityNag?.call(ply, nag);
  void _forwardToggleUserNag(int ply, int nag) =>
      widget.onToggleUserNag?.call(ply, nag);
  void _forwardToggleMoveNag(ChessMovePointer pointer, int nag) =>
      widget.onToggleMoveNag?.call(pointer, nag);
  void _forwardClearUserNags(int ply) => widget.onClearUserNags?.call(ply);
  void _forwardClearMoveNags(ChessMovePointer pointer) =>
      widget.onClearMoveNags?.call(pointer);
  void _forwardSetMoveComment(ChessMovePointer pointer, String? comment) =>
      widget.onSetMoveComment?.call(pointer, comment);
  void _forwardPromoteVariation(ChessMovePointer pointer) =>
      widget.onPromoteVariation?.call(pointer);
  void _forwardDeleteVariation(ChessMovePointer pointer) =>
      widget.onDeleteVariation?.call(pointer);
  void _forwardTrimContinuation(ChessMovePointer pointer) =>
      widget.onTrimContinuation?.call(pointer);

  @override
  void initState() {
    super.initState();
    final controller = widget.layoutModeController;
    if (controller != null) {
      _layoutMode = controller.value;
      controller.addListener(_onLayoutControllerChanged);
    }
    widget.variationCollapseController?._attach(
      owner: this,
      collapseAll: _collapseAllVariations,
      expandAll: _expandAllVariations,
    );
    // Opened on a move: a live game stands on its last one, and the list
    // stayed at move 1.
    if (widget.activePointer.isNotEmpty) _scrollActiveIntoView();
  }

  /// The list still stands where it opened: nobody scrolled it or took a move.
  bool _asOpened = true;

  /// Panels around the list settle after its first frame, and one that takes
  /// its lower half would cover the move it opened on.
  bool _onScrollNotification(Notification notification) {
    if (notification is UserScrollNotification) _asOpened = false;
    if (_asOpened &&
        notification is ScrollMetricsNotification &&
        widget.activePointer.isNotEmpty) {
      _scrollActiveIntoView();
    }
    return false;
  }

  @override
  void didUpdateWidget(covariant NotationLadderView old) {
    super.didUpdateWidget(old);
    if (!identical(old.layoutModeController, widget.layoutModeController)) {
      old.layoutModeController?.removeListener(_onLayoutControllerChanged);
      final next = widget.layoutModeController;
      if (next != null) {
        _layoutMode = next.value;
        next.addListener(_onLayoutControllerChanged);
      }
    }
    if (!identical(
      old.variationCollapseController,
      widget.variationCollapseController,
    )) {
      old.variationCollapseController?._detach(this);
      widget.variationCollapseController?._attach(
        owner: this,
        collapseAll: _collapseAllVariations,
        expandAll: _expandAllVariations,
      );
    }
    if (!_pointersEqual(old.activePointer, widget.activePointer)) {
      _activeKey = GlobalKey();
      _asOpened = false;
      _scrollActiveIntoView();
    }
    if (old.game.gameId != widget.game.gameId ||
        old.game.startingFen != widget.game.startingFen) {
      _inlineMoveCache.clear();
      _cachedRenderedPositions = null;
      _rowCache.clear();
      _activeSlotKey = null;
    }
  }

  @override
  void dispose() {
    _activeInlineMove.dispose();
    widget.layoutModeController?.removeListener(_onLayoutControllerChanged);
    widget.variationCollapseController?._detach(this);
    _ownedScroll?.dispose();
    super.dispose();
  }

  void _onLayoutControllerChanged() {
    final controller = widget.layoutModeController;
    if (controller == null) return;
    if (controller.value == _layoutMode) return;
    setState(() {
      _layoutMode = controller.value;
      _activeKey = GlobalKey();
      _cachedRenderedPositions = null;
    });
    _scrollActiveIntoView();
  }

  void _toggleCollapsed(String id, bool defaultCollapsed) {
    setState(() {
      _collapseEpoch++;
      if (defaultCollapsed) {
        // Default state is collapsed → toggle "manually expanded".
        if (_expanded.remove(id)) {
          // was expanded → collapse (back to default)
        } else {
          _expanded.add(id);
          _collapsed.remove(id);
        }
      } else {
        // Default state is expanded → toggle "manually collapsed".
        if (_collapsed.remove(id)) {
          // was collapsed → expand (back to default)
        } else {
          _collapsed.add(id);
          _expanded.remove(id);
        }
      }
    });
  }

  void _collapseAllVariations() {
    setState(() {
      _collapseEpoch++;
      _expanded.clear();
      _collapsed.clear();
      _collapsed.addAll(_allCollapsibleVariationIds(widget.game.mainline));
    });
  }

  void _expandAllVariations() {
    setState(() {
      _collapseEpoch++;
      _collapsed.clear();
      _expanded.clear();
      _expanded.addAll(_allCollapsibleVariationIds(widget.game.mainline));
    });
  }

  bool get _hasCollapsibleVariations =>
      _allCollapsibleVariationIds(widget.game.mainline).isNotEmpty;

  bool get _allVariationsManuallyCollapsed {
    final ids = _allCollapsibleVariationIds(widget.game.mainline);
    return ids.isNotEmpty && ids.every(_collapsed.contains);
  }

  Future<void> _copyPgnToClipboard() async {
    if (!await ensureWebPgnAccess(context, importing: false)) return;
    if (!mounted) return;
    final level = NotationExportScope.copyLevelOf(context);
    await Clipboard.setData(
      ClipboardData(
        text: toExternalCompatiblePgn(
          collectionCopyPgn(exportGameToPgn(widget.game), level),
        ),
      ),
    );
  }

  void _toggleAllVariationsFromMenu() {
    if (_allVariationsManuallyCollapsed) {
      _expandAllVariations();
    } else {
      _collapseAllVariations();
    }
  }

  /// The move menu's annotations item turns raw PGN mode off rather than
  /// flipping a per-view toggle the setting would keep overriding.
  bool get _annotationsItemTurnsOffRawPgn =>
      widget.rawPgnMode && widget.onToggleRawPgnMode != null;

  void _toggleAllAnnotationsFromMenu() {
    if (_annotationsItemTurnsOffRawPgn) {
      widget.onToggleRawPgnMode!();
      return;
    }
    setState(() {
      _annotationsHidden = !_annotationsHidden;
    });
  }

  // The pending half-move is decoration only. It has no notation pointer,
  // exported PGN, selection state, or entry in keyboard navigation.
  Widget? _thinkingSlot(int ply, {required bool inline}) {
    final id = widget.liveGameId;
    final line = widget.game.mainline;
    final pointer = widget.activePointer;
    if (id == null || line.isEmpty) return null;
    return _ThinkingSlot(
      key: ValueKey((id, ply)),
      gameId: id,
      source: widget.liveSourceGame,
      lastMove: line.last,
      ply: ply,
      inline: inline,
      followLive: pointer.length == 1 && pointer.first == line.length - 1,
    );
  }

  void _scrollActiveIntoView() {
    if (widget.activePointer.isEmpty) {
      _scrollToTop();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || CompactBoardWorkspace.usesPageScrollOf(context)) return;
      final ctx = _activeSlotKey?.currentContext ?? _activeKey.currentContext;
      if (ctx == null) return;
      // Stepping through moves used to start a 180 ms centering scroll on
      // every step, alongside the board's piece animation. Leave the list
      // still while the move stays clear of the edges; center it otherwise.
      if (_isComfortablyVisible(ctx)) return;
      final duration =
          !widget.phoneLayout && MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : _asOpened
              ? Duration.zero
              : const Duration(milliseconds: 180);
      // Opening never moves the page around the list.
      if (widget.keepParentScrollPosition || _asOpened) {
        final box = ctx.findRenderObject();
        if (box != null && box.attached && _scroll.hasClients) {
          _scroll.position.ensureVisible(
            box,
            duration: duration,
            curve: Curves.easeOutCubic,
            alignment: 0.5,
          );
        }
        return;
      }
      Scrollable.ensureVisible(
        ctx,
        duration: duration,
        curve: Curves.easeOutCubic,
        alignment: 0.5,
      );
    });
  }

  /// Whether [ctx]'s move sits inside its scroll view, at least 15% of the
  /// viewport away from either edge.
  bool _isComfortablyVisible(BuildContext ctx) {
    final box = ctx.findRenderObject();
    final position = Scrollable.maybeOf(ctx)?.position;
    if (box == null || !box.attached || position == null) return false;
    if (!position.hasPixels || !position.hasViewportDimension) return false;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return false;
    // Scroll offsets at which the move's top meets the viewport's top, and
    // its bottom meets the viewport's bottom.
    final topAligned = viewport.getOffsetToReveal(box, 0.0).offset;
    final bottomAligned = viewport.getOffsetToReveal(box, 1.0).offset;
    final margin = position.viewportDimension * 0.15;
    return position.pixels >= bottomAligned + margin &&
        position.pixels <= topAligned - margin;
  }

  void _scrollToTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          CompactBoardWorkspace.usesPageScrollOf(context) ||
          !_scroll.hasClients) {
        return;
      }
      final minExtent = _scroll.position.minScrollExtent;
      if ((_scroll.offset - minExtent).abs() < 0.5) return;
      if (!widget.phoneLayout && MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(minExtent);
        return;
      }
      _scroll.animateTo(
        minExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _publishVisibleMoveOrder(List<ChessMovePointer> order) {
    final controller = widget.visibleMoveOrderController;
    if (controller == null) return;
    if (notationPointerListsEqual(controller.value, order)) return;
    controller.value = order;
  }

  void _scheduleRenderedInlineMoveOrderPublish(
    List<ChessMovePointer> fallbackOrder,
  ) {
    final controller = widget.visibleMoveOrderController;
    if (controller == null) return;
    _pendingRenderedFallbackOrder = fallbackOrder;
    if (_renderedOrderPublishScheduled) return;
    _renderedOrderPublishScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _renderedOrderPublishScheduled = false;
      if (!mounted || _layoutMode != NotationLayoutMode.inline) return;
      final fallback = _pendingRenderedFallbackOrder;
      final rootContext = _inlineNotationKey.currentContext;
      if (rootContext == null) {
        _cachedRenderedPositions = null;
        _publishVisibleMoveOrder(fallback);
        return;
      }
      final rootBox = rootContext.findRenderObject();
      if (rootBox is! RenderBox || !rootBox.hasSize) {
        _cachedRenderedPositions = null;
        _publishVisibleMoveOrder(fallback);
        return;
      }

      // Reuse the measured inline move coordinates while the tree shape,
      // collapse state, annotation visibility, and root box size are unchanged:
      // stepping through plies never moves any chip's (x, y) coordinates and
      // shouldn't walk the entire Element tree + call localToGlobal 200 times.
      final size = rootBox.size;
      final annotationsHidden = _effectiveAnnotationsHidden;
      List<RenderedNotationMovePosition> positions;
      if (_cachedRenderedPositions != null &&
          _cachedRenderedRootSize == size &&
          _cachedRenderedSignature == _lastTreeSignature &&
          _cachedRenderedCollapseEpoch == _collapseEpoch &&
          _cachedRenderedAnnotationsHidden == annotationsHidden) {
        positions = _cachedRenderedPositions!;
      } else {
        positions = <RenderedNotationMovePosition>[];
        void visit(Element element) {
          final elementWidget = element.widget;
          if (elementWidget is _InlineMove) {
            final box = element.renderObject;
            if (box is RenderBox && box.hasSize) {
              final topLeft = box.localToGlobal(Offset.zero, ancestor: rootBox);
              final center = topLeft + box.size.center(Offset.zero);
              positions.add(
                RenderedNotationMovePosition(
                  pointer: elementWidget.pointer,
                  centerX: center.dx,
                  centerY: center.dy,
                ),
              );
            }
          }
          element.visitChildElements(visit);
        }

        rootContext.visitChildElements(visit);
        _cachedRenderedPositions = positions;
        _cachedRenderedRootSize = size;
        _cachedRenderedSignature = _lastTreeSignature;
        _cachedRenderedCollapseEpoch = _collapseEpoch;
        _cachedRenderedAnnotationsHidden = annotationsHidden;
      }

      final renderedOrder = renderedNotationVerticalMoveOrder(
        positions: positions,
        activePointer: widget.activePointer,
      );
      _publishVisibleMoveOrder(
        renderedOrder.isEmpty ? fallback : renderedOrder,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final mainline = widget.game.mainline;
    final timeControl = widget.game.metadata['TimeControl']?.toString();
    if (!identical(_timingGame, widget.game) || _timingControl != timeControl) {
      _timingGame = widget.game;
      _timingControl = timeControl;
      _cachedTimings = NotationMoveTimingIndex.fromGame(widget.game);
    }
    // Variations open expanded by default. Only a caller that passes
    // finite auto-collapse thresholds opts into folding on open.
    final autoCollapseDepth = widget.autoCollapseDepth;
    final startingPly = _startingPlyFromFen(widget.game.startingFen);
    final gameResult = _formatGameResult(
      widget.game.metadata['Result'] as String?,
    );

    // Drop manual collapse state when the tree shape changes. Cache by
    // mainline identity so stepping plies doesn't re-walk the entire tree.
    final String signature;
    if (identical(_treeSignatureMainline, mainline) &&
        _lastTreeSignature != null) {
      signature = _lastTreeSignature!;
    } else {
      signature = _treeSignature(mainline);
      _treeSignatureMainline = mainline;
      if (signature != _lastTreeSignature) {
        _lastTreeSignature = signature;
        _collapseEpoch++;
        _collapsed.clear();
        _expanded.clear();
        _cachedRenderedPositions = null;
      }
    }
    if (!identical(_indexedMainline, mainline) ||
        _indexedStartingFen != widget.game.startingFen ||
        signature != _indexedSignature) {
      _indexedMainline = mainline;
      _indexedStartingFen = widget.game.startingFen;
      _indexedSignature = signature;
      final indexClock = Stopwatch()..start();
      _cachedTranspositions = _buildTranspositionIndex(widget.game);
      if (indexClock.elapsedMilliseconds >= 16) {
        LocalPgnPerformanceLog.event(
          'notation_index',
          'elapsedMs=${indexClock.elapsedMilliseconds} '
              'positions=${_cachedTranspositions.length}',
        );
      }
    }

    // Variations whose head-pointer-id is on the active pointer's path
    // are always force-expanded so the user's cursor cannot hide inside
    // a collapsed branch. Reuse the cached move order when neither the game
    // tree nor the effective collapse set changed (true on every mainline ply).
    final forcedOpenIds = _ancestorVariationIds(widget.activePointer);
    final List<ChessMovePointer> visibleMoveOrder;
    if (identical(_visibleOrderGame, widget.game) &&
        _visibleOrderCollapseEpoch == _collapseEpoch &&
        _visibleOrderAutoCollapseDepth == autoCollapseDepth &&
        _visibleOrderAutoCollapseThreshold ==
            widget.autoCollapseMoveThreshold &&
        _visibleOrderRawPgnMode == widget.rawPgnMode &&
        setEquals(_visibleOrderForcedOpenIds, forcedOpenIds)) {
      visibleMoveOrder = _cachedVisibleMoveOrder;
    } else {
      visibleMoveOrder = visibleNotationMoveOrder(
        game: widget.game,
        activePointer: widget.activePointer,
        forcedOpenIds: forcedOpenIds,
        collapsedIds: _collapsed,
        expandedIds: _expanded,
        autoCollapseDepth: autoCollapseDepth,
        autoCollapseMoveThreshold: widget.autoCollapseMoveThreshold,
        mainlineOnly: widget.rawPgnMode,
      );
      _visibleOrderGame = widget.game;
      _visibleOrderCollapseEpoch = _collapseEpoch;
      _visibleOrderForcedOpenIds = forcedOpenIds;
      _visibleOrderAutoCollapseDepth = autoCollapseDepth;
      _visibleOrderAutoCollapseThreshold = widget.autoCollapseMoveThreshold;
      _visibleOrderRawPgnMode = widget.rawPgnMode;
      _cachedVisibleMoveOrder = visibleMoveOrder;
    }
    if (_layoutMode == NotationLayoutMode.inline) {
      _scheduleRenderedInlineMoveOrderPublish(visibleMoveOrder);
    } else {
      _publishVisibleMoveOrder(visibleMoveOrder);
    }
    final displayActivePointer =
        widget.showActiveHighlight ? widget.activePointer : const <int>[];
    // Descendant slots listen; marking them during this build is allowed.
    _activeInlineMove.value = _ActiveInlineMove(
      NotationPointer.encode(displayActivePointer),
      displayActivePointer.isEmpty ? null : _activeKey,
    );
    final transpositions = _cachedTranspositions;
    final pageScroll = CompactBoardWorkspace.usesPageScrollOf(context);

    Widget moveList({
      required EdgeInsets padding,
      required Widget child,
      ScrollPhysics physics = const DesktopScrollPhysics(),
    }) =>
        pageScroll
            ? Padding(padding: padding, child: child)
            : NotificationListener<Notification>(
              onNotification: _onScrollNotification,
              child: SingleChildScrollView(
                controller: _scroll,
                physics: physics,
                padding: padding,
                child: child,
              ),
            );

    final rootComments =
        _effectiveAnnotationsHidden
            ? const <String>[]
            : _cleanPgnComments(widget.game.rootComments);
    final emptyGameComments = _MoveComments(depth: 0, comments: rootComments);

    return _NotationPositionMarkers(
      phone: widget.phoneLayout,
      positionArrowKeys: widget.positionArrowKeys,
      repertoireKeys: widget.repertoireKeys,
      timings: _cachedTimings!,
      transpositions: transpositions,
      // Stable, so a host's fresh closure does not notify every move chip.
      onJump: _forwardJump,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.bracketLeft, control: true):
              _collapseAllVariations,
          const SingleActivator(LogicalKeyboardKey.bracketLeft, meta: true):
              _collapseAllVariations,
          const SingleActivator(LogicalKeyboardKey.bracketRight, control: true):
              _expandAllVariations,
          const SingleActivator(LogicalKeyboardKey.bracketRight, meta: true):
              _expandAllVariations,
        },
        child: Container(
          color: context.chessColors.panel,
          child: _NotationPanel(
            header:
                widget.showHeader
                    ? (height) => _Header(
                      availableHeight: height,
                      metadata: notationHeaderMetadataFromPgn(
                        widget.game.metadata,
                        fallbackEvent: widget.fallbackEvent,
                        fallbackRound: widget.fallbackRound,
                      ),
                      onOpenEvent: widget.onOpenEvent,
                      onOpenOpening: widget.onOpenOpening,
                      trailing: widget.headerTrailing,
                      layout: _layoutMode,
                      onSwitchLayout: widget.onSwitchLayout,
                    )
                    : null,
            child: Flexible(
              flex: pageScroll ? 0 : 1,
              fit: FlexFit.tight,
              child:
                  mainline.isEmpty
                      ? pageScroll
                          ? _WithNotationFooter(
                            footer: widget.footer,
                            child:
                                widget.game.rootComments.isEmpty
                                    ? const _EmptyLadderHint()
                                    : emptyGameComments,
                          )
                          : widget.game.rootComments.isEmpty
                          ? widget.footer == null
                              ? const _EmptyLadderHint()
                              : SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const _EmptyLadderHint(),
                                    widget.footer!,
                                  ],
                                ),
                              )
                          : DesktopScrollHost(
                            child: SingleChildScrollView(
                              child: _WithNotationFooter(
                                footer: widget.footer,
                                child: _MoveComments(
                                  depth: 0,
                                  comments:
                                      _effectiveAnnotationsHidden
                                          ? const []
                                          : _cleanPgnComments(
                                            widget.game.rootComments,
                                          ),
                                ),
                              ),
                            ),
                          )
                      : _layoutMode == NotationLayoutMode.inline
                      ? moveList(
                        physics:
                            widget.phoneLayout
                                ? const ClampingScrollPhysics(
                                  parent: AlwaysScrollableScrollPhysics(),
                                )
                                : const DesktopScrollPhysics(),
                        padding:
                            widget.phoneLayout
                                ? const EdgeInsets.fromLTRB(12, 4, 12, 4)
                                : const EdgeInsets.fromLTRB(12, 10, 12, 18),
                        // Scrolling (the active move is brought into view
                        // on every step) then moves a recorded layer
                        // instead of repainting every move in the list.
                        child: _WithNotationFooter(
                          footer: widget.footer,
                          child: RepaintBoundary(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (rootComments.isNotEmpty) emptyGameComments,
                                KeyedSubtree(
                                  key: _inlineNotationKey,
                                  child: _InlineNotationBlock(
                                    line: mainline,
                                    pointerPrefix: const <int>[],
                                    depth: 0,
                                    isMainlineRoot: true,
                                    startPly: startingPly,
                                    activePointer: displayActivePointer,
                                    activeKey: _activeKey,
                                    onJump: widget.onJump,
                                    lichessAnnotations:
                                        widget.lichessAnnotations,
                                    userNags: widget.userNags,
                                    onSetUserQualityNag:
                                        widget.onSetUserQualityNag,
                                    onToggleUserNag: widget.onToggleUserNag,
                                    onToggleMoveNag: widget.onToggleMoveNag,
                                    onClearUserNags: widget.onClearUserNags,
                                    onClearMoveNags: widget.onClearMoveNags,
                                    onSetMoveComment: widget.onSetMoveComment,
                                    onPromoteVariation:
                                        widget.onPromoteVariation,
                                    onDeleteVariation: widget.onDeleteVariation,
                                    onTrimContinuation:
                                        widget.onTrimContinuation,
                                    forcedOpenIds: forcedOpenIds,
                                    collapsedIds: _collapsed,
                                    expandedIds: _expanded,
                                    onToggleCollapsed: _toggleCollapsed,
                                    autoCollapseDepth: autoCollapseDepth,
                                    autoCollapseMoveThreshold:
                                        widget.autoCollapseMoveThreshold,
                                    useFigurine: widget.useFigurine,
                                    pieceAssets: widget.pieceAssets,
                                    trailingResult: gameResult,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                      : moveList(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: _WithNotationFooter(
                          footer: widget.footer,
                          child: RepaintBoundary(
                            child: _LineBlock(
                              line: mainline,
                              pointerPrefix: const <int>[],
                              depth: 0,
                              isMainlineRoot: true,
                              startPly: startingPly,
                              activePointer: displayActivePointer,
                              activeKey: _activeKey,
                              onJump: widget.onJump,
                              lichessAnnotations: widget.lichessAnnotations,
                              userNags: widget.userNags,
                              onSetUserQualityNag: widget.onSetUserQualityNag,
                              onToggleUserNag: widget.onToggleUserNag,
                              onToggleMoveNag: widget.onToggleMoveNag,
                              onClearUserNags: widget.onClearUserNags,
                              onClearMoveNags: widget.onClearMoveNags,
                              onSetMoveComment: widget.onSetMoveComment,
                              onPromoteVariation: widget.onPromoteVariation,
                              onDeleteVariation: widget.onDeleteVariation,
                              onTrimContinuation: widget.onTrimContinuation,
                              forcedOpenIds: forcedOpenIds,
                              collapsedIds: _collapsed,
                              expandedIds: _expanded,
                              onToggleCollapsed: _toggleCollapsed,
                              autoCollapseDepth: autoCollapseDepth,
                              autoCollapseMoveThreshold:
                                  widget.autoCollapseMoveThreshold,
                              useFigurine: widget.useFigurine,
                              pieceAssets: widget.pieceAssets,
                              gameResult: gameResult,
                            ),
                          ),
                        ),
                      ),
            ),
          ),
        ),
      ),
    );
  }
}

// ignore: unused_element
class _NotationAnnotationToolbar extends StatelessWidget {
  const _NotationAnnotationToolbar({
    required this.activePointer,
    required this.activeMove,
    required this.fallbackMainlinePly,
    required this.userNags,
    required this.onToggleUserNag,
    required this.onClearUserNags,
    required this.onToggleMoveNag,
    required this.onClearMoveNags,
    required this.onSetMoveComment,
    required this.onPromoteVariation,
    required this.onDeleteVariation,
    required this.onTrimContinuation,
  });

  // ignore: unused_field
  static const List<int> _qualityNags = [3, 1, 5, 6, 2, 4, 7];
  // ignore: unused_field
  static const List<int> _evaluationNags = [
    18,
    16,
    14,
    10,
    13,
    44,
    15,
    17,
    19,
    132,
  ];
  // ignore: unused_field
  static const List<int> _observationNags = [146, 140, 36, 40, 32, 138, 22];

  final ChessMovePointer activePointer;
  final ChessMove? activeMove;
  final int? fallbackMainlinePly;
  final Map<int, List<int>> userNags;
  final void Function(int ply, int nag)? onToggleUserNag;
  final void Function(int ply)? onClearUserNags;
  final void Function(ChessMovePointer pointer, int nag)? onToggleMoveNag;
  final void Function(ChessMovePointer pointer)? onClearMoveNags;
  final void Function(ChessMovePointer pointer, String? comment)?
  onSetMoveComment;
  final void Function(ChessMovePointer variationHeadPointer)?
  onPromoteVariation;
  final void Function(ChessMovePointer variationHeadPointer)? onDeleteVariation;
  final void Function(ChessMovePointer pointer)? onTrimContinuation;

  int? get _targetMainlinePly {
    if (activePointer.length == 1 && activeMove != null) {
      return activePointer.last;
    }
    // A fresh Board tab can have moves in notation while the cursor is still
    // at the root. In that common "open board → make moves" flow, make the
    // toolbar annotate the latest mainline move instead of looking inert.
    if (activePointer.isEmpty) return fallbackMainlinePly;
    return null;
  }

  bool get _isMainlineTarget => _targetMainlinePly != null;

  bool get _canClearMoveNags {
    if (_isMainlineTarget) return onClearUserNags != null;
    return activePointer.isNotEmpty &&
        activeMove != null &&
        onClearMoveNags != null;
  }

  bool get _canComment =>
      activePointer.isNotEmpty &&
      activeMove != null &&
      onSetMoveComment != null;

  bool get _canTrimContinuation =>
      activePointer.isNotEmpty &&
      activeMove != null &&
      onTrimContinuation != null;

  Set<int> get _activeNagSet {
    final ply = _targetMainlinePly;
    if (ply != null) return (userNags[ply] ?? const <int>[]).toSet();
    return (activeMove?.nags ?? const <int>[]).toSet();
  }

  void _clearNags() {
    final ply = _targetMainlinePly;
    if (ply != null) {
      onClearUserNags?.call(ply);
      return;
    }
    if (activePointer.isNotEmpty) onClearMoveNags?.call(activePointer);
  }

  Future<void> _editComment(BuildContext context) async {
    if (!_canComment || activeMove == null) return;
    final textMayLeave = NotationExportScope.textMayLeave(context);
    final existing = _firstPgnComment(activeMove!.comments);
    final next = await showMoveCommentEditor(
      context,
      initialComment: moveCommentEditorSeed(
        existing,
        textMayLeave: textMayLeave,
      ),
    );
    if (!context.mounted || next == null) return;
    final comment = next.trim();
    // Empty over a comment the reader was not shown keeps that comment.
    if (!textMayLeave &&
        comment.isEmpty &&
        (existing ?? '').trim().isNotEmpty) {
      return;
    }
    onSetMoveComment!(activePointer, comment.isEmpty ? null : comment);
  }

  @override
  Widget build(BuildContext context) {
    final activeSet = _activeNagSet;
    final hasUserNags = activeSet.isNotEmpty;
    final commentActive =
        (_firstPgnComment(activeMove?.comments) ?? '').trim().isNotEmpty;
    final variationHead = _activeVariationHead(activePointer);
    final canPromoteVariation =
        variationHead != null && onPromoteVariation != null;
    final canDeleteVariation =
        variationHead != null && onDeleteVariation != null;

    return FTheme(
      data: context.chessColors.forui,
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          border: Border(top: BorderSide(color: context.chessColors.divider)),
        ),
        child: DesktopScrollHost(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              children: [
                _ToolbarIconButton(
                  icon: Icons.arrow_upward_rounded,
                  tooltip:
                      canPromoteVariation
                          ? 'Promote variation'
                          : 'Select a variation move to promote',
                  active: false,
                  foreground: context.chessColors.success,
                  onPress:
                      canPromoteVariation
                          ? () => onPromoteVariation!(variationHead)
                          : null,
                ),
                const SizedBox(width: 6),
                _ToolbarIconButton(
                  icon: Icons.close_rounded,
                  tooltip:
                      canDeleteVariation
                          ? 'Delete variation'
                          : 'Select a variation move to delete',
                  active: false,
                  foreground: context.chessColors.error,
                  onPress:
                      canDeleteVariation
                          ? () => onDeleteVariation!(variationHead)
                          : null,
                ),
                const SizedBox(width: 6),
                _ToolbarGlyphButton(
                  label: ']',
                  tooltip:
                      _canTrimContinuation
                          ? 'Trim continuation after this move'
                          : 'Select a move to trim the continuation',
                  active: false,
                  onPress:
                      _canTrimContinuation
                          ? () => onTrimContinuation!(activePointer)
                          : null,
                ),
                const SizedBox(width: 6),
                _ToolbarIconButton(
                  icon: Icons.add_comment_outlined,
                  tooltip: commentActive ? 'Edit comment' : 'Add comment',
                  active: commentActive,
                  onPress: _canComment ? () => _editComment(context) : null,
                ),

                if (hasUserNags) ...[
                  const SizedBox(width: 6),
                  _ToolbarIconButton(
                    icon: Icons.clear_rounded,
                    tooltip: 'Clear move annotation',
                    active: false,
                    onPress: _canClearMoveNags ? _clearNags : null,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolbarIconButton extends StatelessWidget {
  const _ToolbarIconButton({
    required this.icon,
    required this.tooltip,
    required this.active,
    required this.onPress,
    this.foreground,
  });

  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback? onPress;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    return DesktopTooltip(
      message: tooltip,
      child: FButton.icon(
        style: desktopDialogIconButtonStyle(
          context,
          tone:
              active
                  ? DesktopDialogButtonTone.primary
                  : DesktopDialogButtonTone.ghost,
          padding: const EdgeInsets.all(7),
          radius: 6,
        ),
        onPress: onPress,
        child: Icon(icon, size: 15, color: foreground),
      ),
    );
  }
}

class _ToolbarGlyphButton extends StatelessWidget {
  const _ToolbarGlyphButton({
    required this.label,
    required this.tooltip,
    required this.active,
    required this.onPress,
  });

  final String label;
  final String tooltip;
  final bool active;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) {
    return DesktopTooltip(
      message: tooltip,
      child: FButton(
        style: desktopDialogButtonStyle(
          context,
          tone:
              active
                  ? DesktopDialogButtonTone.primary
                  : DesktopDialogButtonTone.ghost,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          radius: 6,
        ),
        onPress: onPress,
        child: Text(
          label,
          style: TextStyle(
            color:
                onPress == null
                    ? context.chessColors.foreground.withValues(alpha: 0.28)
                    : context.chessColors.secondary,
            fontSize: 15,
            fontWeight: FontWeight.w900,
            height: 1,
          ),
        ),
      ),
    );
  }
}

String _nagMenuLabel(int nag, NagDisplay display) {
  return switch (nag) {
    1 => 'Good move',
    2 => 'Mistake',
    3 => 'Brilliant',
    4 => 'Blunder',
    5 => 'Interesting',
    6 => 'Dubious',
    7 => 'Only move',
    10 => 'Equal',
    13 => 'Unclear',
    14 => 'White slight advantage',
    15 => 'Black slight advantage',
    16 => 'White advantage',
    17 => 'Black advantage',
    18 => 'White winning',
    19 => 'Black winning',
    22 => 'Zugzwang',
    44 => 'Compensation',
    32 => 'Initiative',
    36 => 'Attack',
    40 => 'With idea',
    132 => 'Counterplay',
    138 => 'Time trouble',
    140 => 'With idea',
    146 => 'Novelty',
    _ => display.symbol,
  };
}

DesktopContextMenuCustom<Object> _ladderNagPaletteEntry({
  required Set<int> activeNags,
  required bool canQualityAnnotate,
  required bool canToggleNag,
}) {
  return DesktopContextMenuCustom<Object>(
    height: 142,
    builder:
        (context, onSelect, onHover) => _LadderNagPalette(
          activeNags: activeNags,
          canQualityAnnotate: canQualityAnnotate,
          canToggleNag: canToggleNag,
          onSelect: onSelect,
          onHover: onHover,
        ),
  );
}

class _LadderNagPalette extends StatelessWidget {
  const _LadderNagPalette({
    required this.activeNags,
    required this.canQualityAnnotate,
    required this.canToggleNag,
    required this.onSelect,
    required this.onHover,
  });

  static const _rows = <List<_PaletteNag>>[
    [
      _PaletteNag(3, _LadderNagKind.quality, '!!'),
      _PaletteNag(1, _LadderNagKind.quality, '!'),
      _PaletteNag(5, _LadderNagKind.quality, '!?'),
      _PaletteNag(6, _LadderNagKind.quality, '?!'),
      _PaletteNag(2, _LadderNagKind.quality, '?'),
      _PaletteNag(4, _LadderNagKind.quality, '??'),
    ],
    [
      _PaletteNag(18, _LadderNagKind.evaluation, '+-'),
      _PaletteNag(16, _LadderNagKind.evaluation, '±'),
      _PaletteNag(14, _LadderNagKind.evaluation, '+='),
      _PaletteNag(10, _LadderNagKind.evaluation, '='),
      _PaletteNag(13, _LadderNagKind.evaluation, '∞'),
      _PaletteNag(15, _LadderNagKind.evaluation, '=+'),
    ],
    [
      _PaletteNag(17, _LadderNagKind.evaluation, '∓'),
      _PaletteNag(19, _LadderNagKind.evaluation, '-+'),
      _PaletteNag(44, _LadderNagKind.evaluation, '=/∞'),
      _PaletteNag(32, _LadderNagKind.idea, '↑'),
      _PaletteNag(36, _LadderNagKind.idea, '→'),
      _PaletteNag(132, _LadderNagKind.idea, '⇆'),
    ],
    [
      _PaletteNag.classification(
        242,
        LichessMoveAnnotationType.bestMove,
        'Best move',
      ),
      _PaletteNag.classification(
        247,
        LichessMoveAnnotationType.bookMove,
        'Book move',
      ),
      _PaletteNag.classification(
        243,
        LichessMoveAnnotationType.missedWin,
        'Missed move',
      ),
      _PaletteNag(7, _LadderNagKind.quality, '□'),
      _PaletteNag(146, _LadderNagKind.idea, 'N'),
      _PaletteNag(140, _LadderNagKind.idea, '∆'),
      _PaletteNag(138, _LadderNagKind.idea, '⏱'),
    ],
  ];

  final Set<int> activeNags;
  final bool canQualityAnnotate;
  final bool canToggleNag;
  final ValueChanged<Object> onSelect;
  final VoidCallback? onHover;

  bool _enabled(_PaletteNag item) {
    return switch (item.kind) {
      _LadderNagKind.quality => canQualityAnnotate,
      _LadderNagKind.evaluation || _LadderNagKind.idea => canToggleNag,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final row in _rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                mainAxisAlignment:
                    row.length < 6
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.spaceBetween,
                children: [
                  for (final item in row)
                    _LadderNagPaletteCell(
                      item: item,
                      compact: row.length > 6,
                      active: activeNags.contains(item.nag),
                      enabled: _enabled(item),
                      onSelect: onSelect,
                      onHover: onHover,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _PaletteNag {
  const _PaletteNag(this.nag, this.kind, this.symbol)
    : classificationType = null,
      tooltip = null;

  const _PaletteNag.classification(
    this.nag,
    this.classificationType,
    this.tooltip,
  ) : kind = _LadderNagKind.quality,
      symbol = '';

  final int nag;
  final _LadderNagKind kind;
  final String symbol;
  final LichessMoveAnnotationType? classificationType;
  final String? tooltip;
}

class _LadderNagPaletteCell extends StatefulWidget {
  const _LadderNagPaletteCell({
    required this.item,
    required this.compact,
    required this.active,
    required this.enabled,
    required this.onSelect,
    required this.onHover,
  });

  final _PaletteNag item;
  final bool compact;
  final bool active;
  final bool enabled;
  final ValueChanged<Object> onSelect;
  final VoidCallback? onHover;

  @override
  State<_LadderNagPaletteCell> createState() => _LadderNagPaletteCellState();
}

class _LadderNagPaletteCellState extends State<_LadderNagPaletteCell>
    with DeferredPointerStateMixin<_LadderNagPaletteCell> {
  bool _hovered = false;

  void _handleEnter() {
    runAfterPointerEvent(() {
      if (!mounted) return;
      widget.onHover?.call();
      if (!mounted) return;
      setState(() => _hovered = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final display = getNagDisplay(widget.item.nag);
    final classificationType = widget.item.classificationType;
    final iconAsset =
        classificationType != null
            ? moveAnnotationIconAsset(classificationType)
            : kIsWeb && widget.item.kind == _LadderNagKind.quality
            ? manualQualityIconAsset(widget.item.symbol)
            : null;
    final tooltip =
        widget.item.tooltip ??
        (display == null
            ? widget.item.symbol
            : _nagMenuLabel(widget.item.nag, display));
    final enabled =
        widget.enabled && (display != null || classificationType != null);
    final active = widget.active;
    final foreground =
        !enabled
            ? context.chessColors.foreground.withValues(alpha: 0.25)
            : active
            ? context.chessColors.foreground
            : _hovered
            ? context.chessColors.foreground
            : (display?.color ?? context.chessColors.foreground);
    final background =
        active
            ? context.chessColors.foreground.withValues(alpha: 0.14)
            : _hovered && enabled
            ? context.chessColors.foreground.withValues(alpha: 0.075)
            : Colors.transparent;
    final border =
        active
            ? context.chessColors.foreground.withValues(alpha: 0.22)
            : Colors.transparent;
    final cell = AnimatedContainer(
      key: ValueKey('notation-nag-${widget.item.nag}'),
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOutCubic,
      width: widget.compact ? 24 : 34,
      height: 26,
      margin: EdgeInsets.symmetric(horizontal: widget.compact ? 0 : 1),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border),
      ),
      child:
          iconAsset == null
              // The glyph colour eases with the fill above instead of
              // snapping while the background is still fading.
              ? TweenAnimationBuilder<Color?>(
                duration: const Duration(milliseconds: 110),
                curve: Curves.easeOutCubic,
                tween: ColorTween(end: foreground),
                builder:
                    (context, color, _) => Text(
                      widget.item.symbol,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: color,
                        fontSize:
                            widget.compact
                                ? (widget.item.symbol.length > 1 ? 11.5 : 13)
                                : (widget.item.symbol.length > 1 ? 13 : 15),
                        fontWeight: FontWeight.w800,
                        height: 1,
                        letterSpacing: -0.2,
                      ),
                    ),
              )
              : Padding(
                padding: const EdgeInsets.all(2),
                child: SvgPicture.asset(
                  iconAsset,
                  fit: BoxFit.contain,
                  semanticsLabel: kIsWeb ? tooltip : null,
                  colorFilter:
                      kIsWeb && !enabled
                          ? const ColorFilter.mode(
                            Colors.white38,
                            BlendMode.modulate,
                          )
                          : null,
                ),
              ),
    );

    final wrapped = DesktopTooltip(message: tooltip, child: cell);
    if (!enabled) return wrapped;

    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => _handleEnter(),
        onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap:
              () => widget.onSelect(
                _LadderNagAction(widget.item.kind, widget.item.nag),
              ),
          child: wrapped,
        ),
      ),
    );
  }
}

/// Renders one [ChessLine] (mainline OR a variation), indenting every
/// nested sub-variation it contains. Variations come with a header
/// (chevron + summary) so the user can collapse / expand them.
class _LineBlock extends StatelessWidget {
  const _LineBlock({
    required this.line,
    required this.pointerPrefix,
    required this.depth,
    required this.isMainlineRoot,
    required this.startPly,
    required this.activePointer,
    required this.activeKey,
    required this.onJump,
    required this.lichessAnnotations,
    required this.userNags,
    required this.onSetUserQualityNag,
    required this.onToggleUserNag,
    required this.onToggleMoveNag,
    required this.onClearUserNags,
    required this.onClearMoveNags,
    required this.onSetMoveComment,
    required this.onPromoteVariation,
    required this.onDeleteVariation,
    required this.onTrimContinuation,
    required this.forcedOpenIds,
    required this.collapsedIds,
    required this.expandedIds,
    required this.onToggleCollapsed,
    required this.autoCollapseDepth,
    required this.autoCollapseMoveThreshold,
    required this.useFigurine,
    required this.pieceAssets,
    this.gameResult,
  });

  /// Decisive game result text (e.g., `1–0`). Rendered only at the bottom
  /// of the mainline; nested `_LineBlock`s leave this null.
  final String? gameResult;

  final ChessLine line;
  final ChessMovePointer pointerPrefix;
  final int depth;
  final bool isMainlineRoot;
  final int startPly;
  final ChessMovePointer activePointer;
  final GlobalKey activeKey;
  final ValueChanged<ChessMovePointer> onJump;
  final Map<int, LichessMoveAnnotation> lichessAnnotations;
  final Map<int, List<int>> userNags;
  final void Function(int ply, int? nag)? onSetUserQualityNag;
  final void Function(int ply, int nag)? onToggleUserNag;
  final void Function(ChessMovePointer pointer, int nag)? onToggleMoveNag;
  final void Function(int ply)? onClearUserNags;
  final void Function(ChessMovePointer pointer)? onClearMoveNags;
  final void Function(ChessMovePointer pointer, String? comment)?
  onSetMoveComment;
  final void Function(ChessMovePointer)? onPromoteVariation;
  final void Function(ChessMovePointer)? onDeleteVariation;
  final void Function(ChessMovePointer)? onTrimContinuation;

  /// Variation IDs whose subtrees contain the active pointer. These get
  /// force-expanded regardless of manual / default state.
  final Set<String> forcedOpenIds;
  final Set<String> collapsedIds;
  final Set<String> expandedIds;
  final void Function(String id, bool defaultCollapsed) onToggleCollapsed;
  final int autoCollapseDepth;
  final int autoCollapseMoveThreshold;
  final bool useFigurine;
  final PieceAssets? pieceAssets;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    final owner = context.findAncestorStateOfType<_NotationLadderViewState>();
    final annotationsHidden = owner?._effectiveAnnotationsHidden ?? false;
    final rawPgnMode = owner?.widget.rawPgnMode ?? false;
    final mainlineRoot = depth == 0 && isMainlineRoot;
    if (mainlineRoot && !annotationsHidden) {
      final roots = _cleanPgnComments(owner?.widget.game.rootComments);
      if (roots.isNotEmpty) {
        children.add(_MoveComments(depth: 0, comments: roots));
      }
    }
    var i = 0;
    var ply = startPly;
    var resultShown = false;
    final pending =
        mainlineRoot && gameResult == null
            ? owner?._thinkingSlot(startPly + line.length, inline: false)
            : null;
    while (i < line.length) {
      final isWhiteFirst = ply.isEven;

      ChessMove? whiteMove;
      ChessMovePointer? whitePointer;
      ChessMove? blackMove;
      ChessMovePointer? blackPointer;
      bool showLeadingEllipsis = false;

      if (isWhiteFirst) {
        whiteMove = line[i];
        whitePointer = [...pointerPrefix, i];
        if (i + 1 < line.length &&
            (rawPgnMode || notationVariationsAfterMove(line, i).isEmpty) &&
            (annotationsHidden ||
                _cleanPgnComments(line[i + 1].startingComments).isEmpty)) {
          blackMove = line[i + 1];
          blackPointer = [...pointerPrefix, i + 1];
        }
      } else {
        // Variation begins on a black half-move (e.g. 1...c5 alt to 1...e5).
        showLeadingEllipsis = true;
        blackMove = line[i];
        blackPointer = [...pointerPrefix, i];
      }

      final moveNumber = (ply ~/ 2) + 1;
      final pairChildren = <Widget>[];
      final isLastPair =
          i + (isWhiteFirst && blackMove != null ? 2 : 1) >= line.length;
      final showResultInBlackSlot =
          isMainlineRoot &&
          depth == 0 &&
          gameResult != null &&
          isLastPair &&
          blackMove == null;
      final whiteIsActive =
          whitePointer != null && _pointersEqual(whitePointer, activePointer);
      final blackIsActive =
          blackPointer != null && _pointersEqual(blackPointer, activePointer);

      final whiteNags =
          (depth == 0 && isMainlineRoot && whitePointer != null)
              ? _mergedMainlineNagsFor(
                ply: whitePointer.last,
                baseNags: whiteMove?.nags ?? const [],
                lichessAnnotations: lichessAnnotations,
                userNags: userNags,
              )
              : (whiteMove?.nags ?? const <int>[]);
      final whiteAnnotation =
          (depth == 0 && isMainlineRoot && whitePointer != null)
              ? lichessAnnotations[whitePointer.last]
              : null;
      final whiteUserHasQuality =
          depth == 0 &&
          isMainlineRoot &&
          whitePointer != null &&
          _hasUserQualityOverride(
            baseNags: whiteMove?.nags ?? const <int>[],
            userNags: userNags[whitePointer.last] ?? const <int>[],
          );
      final blackNags =
          (depth == 0 && isMainlineRoot && blackPointer != null)
              ? _mergedMainlineNagsFor(
                ply: blackPointer.last,
                baseNags: blackMove?.nags ?? const [],
                lichessAnnotations: lichessAnnotations,
                userNags: userNags,
              )
              : (blackMove?.nags ?? const <int>[]);
      final blackAnnotation =
          (depth == 0 && isMainlineRoot && blackPointer != null)
              ? lichessAnnotations[blackPointer.last]
              : null;
      final blackUserHasQuality =
          depth == 0 &&
          isMainlineRoot &&
          blackPointer != null &&
          _hasUserQualityOverride(
            baseNags: blackMove?.nags ?? const <int>[],
            userNags: userNags[blackPointer.last] ?? const <int>[],
          );
      final result = showResultInBlackSlot ? gameResult : null;
      final pendingBlack = isLastPair && blackMove == null ? pending : null;
      final variationHeadPointer =
          depth > 0 ? <int>[...pointerPrefix, 0] : null;

      // Same reuse as the inline paragraph: stable callbacks, a value
      // signature, and a slot that follows the highlight on its own.
      var cacheable = owner != null;
      F? stable<F extends Function>(F? given, F? ownerValue, F forwarder) {
        if (given == null) return null;
        if (owner != null && identical(given, ownerValue)) return forwarder;
        cacheable = false;
        return given;
      }

      final ownerWidget = owner?.widget;
      final jump =
          stable(onJump, ownerWidget?.onJump, owner?._forwardJump ?? onJump)!;
      final setUserQualityNag = stable(
        mainlineRoot ? onSetUserQualityNag : null,
        ownerWidget?.onSetUserQualityNag,
        owner?._forwardSetUserQualityNag ?? _noUserQualityNag,
      );
      final toggleUserNag = stable(
        mainlineRoot ? onToggleUserNag : null,
        ownerWidget?.onToggleUserNag,
        owner?._forwardToggleUserNag ?? _noToggleUserNag,
      );
      final toggleMoveNag = stable(
        (depth > 0 || !isMainlineRoot) ? onToggleMoveNag : null,
        ownerWidget?.onToggleMoveNag,
        owner?._forwardToggleMoveNag ?? _noToggleMoveNag,
      );
      final clearUserNags = stable(
        mainlineRoot ? onClearUserNags : null,
        ownerWidget?.onClearUserNags,
        owner?._forwardClearUserNags ?? _noClearUserNags,
      );
      final clearMoveNags = stable(
        onClearMoveNags,
        ownerWidget?.onClearMoveNags,
        owner?._forwardClearMoveNags ?? _noPointerAction,
      );
      final setMoveComment = stable(
        onSetMoveComment,
        ownerWidget?.onSetMoveComment,
        owner?._forwardSetMoveComment ?? _noSetMoveComment,
      );
      final promoteVariation = stable(
        depth > 0 ? onPromoteVariation : null,
        ownerWidget?.onPromoteVariation,
        owner?._forwardPromoteVariation ?? _noPointerAction,
      );
      final deleteVariation = stable(
        depth > 0 ? onDeleteVariation : null,
        ownerWidget?.onDeleteVariation,
        owner?._forwardDeleteVariation ?? _noPointerAction,
      );
      final trimContinuation = stable(
        onTrimContinuation,
        ownerWidget?.onTrimContinuation,
        owner?._forwardTrimContinuation ?? _noPointerAction,
      );

      final whiteKey =
          whitePointer == null ? null : NotationPointer.encode(whitePointer);
      final blackKey =
          blackPointer == null ? null : NotationPointer.encode(blackPointer);
      Widget buildRow(String? selectedKey, GlobalKey? key) {
        final white = whiteKey != null && selectedKey == whiteKey;
        final black = blackKey != null && selectedKey == blackKey;
        final wp = whitePointer;
        final bp = blackPointer;
        return _PairRow(
          moveNumber: moveNumber,
          showLeadingEllipsis: showLeadingEllipsis,
          depth: depth,
          whiteMove: whiteMove,
          whitePointer: whitePointer,
          blackMove: blackMove,
          blackPointer: blackPointer,
          whiteIsActive: white,
          blackIsActive: black,
          activeKey: (white || black) ? key : null,
          onJump: jump,
          whiteNags: whiteNags,
          whiteAnnotation: whiteAnnotation,
          whiteUserHasQuality: whiteUserHasQuality,
          blackNags: blackNags,
          blackAnnotation: blackAnnotation,
          blackUserHasQuality: blackUserHasQuality,
          onSetUserQualityNag: setUserQualityNag,
          onToggleUserNag: toggleUserNag,
          onToggleMoveNag: toggleMoveNag,
          onClearUserNags: clearUserNags,
          onClearMoveNags: clearMoveNags,
          onSetWhiteComment:
              (wp != null && setMoveComment != null)
                  ? (comment) => setMoveComment(wp, comment)
                  : null,
          onSetBlackComment:
              (bp != null && setMoveComment != null)
                  ? (comment) => setMoveComment(bp, comment)
                  : null,
          onPromoteVariation: promoteVariation,
          onDeleteVariation: deleteVariation,
          onTrimContinuation: trimContinuation,
          variationHeadPointer: variationHeadPointer,
          useFigurine: useFigurine,
          pieceAssets: pieceAssets,
          result: result,
          pendingBlack: pendingBlack,
        );
      }

      final rowKeys = <String>[
        if (whiteKey != null) whiteKey,
        if (blackKey != null) blackKey,
      ];
      final rowCacheKey = 'pair:${rowKeys.join('|')}';
      final rowSignature = _RowSignature(<Object?>[
        moveNumber,
        showLeadingEllipsis,
        depth,
        whiteMove,
        blackMove,
        whiteNags,
        blackNags,
        whiteAnnotation,
        blackAnnotation,
        whiteUserHasQuality,
        blackUserHasQuality,
        setUserQualityNag != null,
        toggleUserNag != null,
        toggleMoveNag != null,
        clearUserNags != null,
        clearMoveNags != null,
        setMoveComment != null,
        promoteVariation != null,
        deleteVariation != null,
        trimContinuation != null,
        variationHeadPointer,
        useFigurine,
        pieceAssets,
        result,
        pendingBlack,
        owner?._effectiveAnnotationsHidden ?? false,
      ]);
      final cachedRow = cacheable ? owner!._rowCache[rowCacheKey] : null;
      final Widget row;
      if (cachedRow != null && cachedRow.$1 == rowSignature) {
        row = cachedRow.$2;
      } else if (cacheable) {
        row = _InlineMoveSlot(
          pointerKeys: rowKeys,
          active: owner!._activeInlineMove,
          onActiveChanged: owner._setActiveSlot,
          builder: buildRow,
        );
        if (owner._rowCache.length >= 2048) {
          owner._rowCache.remove(owner._rowCache.keys.first);
        }
        owner._rowCache[rowCacheKey] = (rowSignature, row);
      } else {
        final activeNow =
            whiteIsActive ? whiteKey : (blackIsActive ? blackKey : null);
        row = buildRow(activeNow, activeKey);
      }
      if (!annotationsHidden) {
        final before = _cleanPgnComments(
          (whiteMove ?? blackMove)?.startingComments,
        );
        if (before.isNotEmpty) {
          pairChildren.add(_MoveComments(depth: depth, comments: before));
        }
      }
      pairChildren.add(row);
      if (showResultInBlackSlot) resultShown = true;

      void appendMoveComments(
        ChessMove? move,
        LichessMoveAnnotation? annotation,
      ) {
        if (move == null || annotationsHidden) return;
        final sourceLabel = _sourceLabelFromComments(move.comments);
        if (sourceLabel != null) {
          pairChildren.add(
            _MoveSourceMetadata(depth: depth, sourceLabel: sourceLabel),
          );
        }
        final comments = _notationMoveComments(move, annotation);
        if (comments.isEmpty) return;
        pairChildren.add(_MoveComments(depth: depth, comments: comments));
      }

      appendMoveComments(whiteMove, whiteAnnotation);
      appendMoveComments(blackMove, blackAnnotation);

      // Display after the replaced move, but retain the original owner and
      // pointer for clicks, editing, collapse state and saved PGN identity.
      void appendVariations(int renderedMoveIndex) {
        if (rawPgnMode) return;
        for (final placement in notationVariationsAfterMove(
          line,
          renderedMoveIndex,
        )) {
          final move = line[placement.ownerIndex];
          final movePointer = <int>[...pointerPrefix, placement.ownerIndex];
          final movePly = startPly + placement.ownerIndex;
          final v = placement.variationIndex;
          final variationLine = placement.line;
          final variationPrefix = [...movePointer, v];
          final variationHeadId = NotationPointer.encode(<int>[
            ...variationPrefix,
            0,
          ]);
          final defaultCollapsed = _shouldCollapseByDefault(
            depth: depth + 1,
            moveCount: variationLine.length,
          );
          final forcedOpen = forcedOpenIds.contains(variationHeadId);
          final manuallyCollapsed = collapsedIds.contains(variationHeadId);
          final manuallyExpanded = expandedIds.contains(variationHeadId);
          final collapsed =
              forcedOpen
                  ? false
                  : (defaultCollapsed ? !manuallyExpanded : manuallyCollapsed);

          // Ladder variations render Lichess-style: indented inline run
          // under the parent pair row, no heavy box / chevron / branch
          // label — just a tiny `[+]/[−]` toggle, dimmer color, depth indent.
          pairChildren.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 1),
              child: _InlineVariationBlock(
                variationLine: variationLine,
                pointerPrefix: variationPrefix,
                depth: depth + 1,
                startPly: _variationStartPly(
                  parentMove: move,
                  parentPly: movePly,
                  variationLine: variationLine,
                ),
                branchLabel: _branchLabel(v),
                collapsed: collapsed,
                defaultCollapsed: defaultCollapsed,
                onToggle:
                    () => onToggleCollapsed(variationHeadId, defaultCollapsed),
                lichessStyle: true,
                activePointer: activePointer,
                activeKey: activeKey,
                onJump: onJump,
                lichessAnnotations: lichessAnnotations,
                userNags: userNags,
                onSetUserQualityNag: onSetUserQualityNag,
                onToggleUserNag: onToggleUserNag,
                onToggleMoveNag: onToggleMoveNag,
                onClearUserNags: onClearUserNags,
                onClearMoveNags: onClearMoveNags,
                onSetMoveComment: onSetMoveComment,
                onPromoteVariation: onPromoteVariation,
                onDeleteVariation: onDeleteVariation,
                onTrimContinuation: onTrimContinuation,
                forcedOpenIds: forcedOpenIds,
                collapsedIds: collapsedIds,
                expandedIds: expandedIds,
                onToggleCollapsed: onToggleCollapsed,
                autoCollapseDepth: autoCollapseDepth,
                autoCollapseMoveThreshold: autoCollapseMoveThreshold,
                useFigurine: useFigurine,
                pieceAssets: pieceAssets,
              ),
            ),
          );
        }
      }

      if (whiteMove != null && whitePointer != null) {
        appendVariations(i);
      }
      if (blackMove != null && blackPointer != null) {
        appendVariations(isWhiteFirst ? i + 1 : i);
      }

      children.addAll(pairChildren);

      if (isWhiteFirst) {
        i += blackMove != null ? 2 : 1;
        ply += blackMove != null ? 2 : 1;
      } else {
        i += 1;
        ply += 1;
      }
    }

    // Black played the last move: the result takes the next half-move
    // slot, the white column of a fresh row, like a written scoresheet.
    if (isMainlineRoot &&
        depth == 0 &&
        gameResult != null &&
        !resultShown &&
        line.isNotEmpty) {
      children.add(_LadderResultLine(result: gameResult!));
    } else if (pending != null && ply.isEven) {
      children.add(pending);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }

  bool _shouldCollapseByDefault({required int depth, required int moveCount}) {
    if (depth >= autoCollapseDepth) return true;
    if (moveCount >= autoCollapseMoveThreshold) return true;
    return false;
  }
}

class _MoveComments extends StatelessWidget {
  const _MoveComments({required this.depth, required this.comments});

  final int depth;
  final List<String> comments;

  @override
  Widget build(BuildContext context) {
    final fg = _commentInk(context, depth);
    return Padding(
      padding: EdgeInsets.fromLTRB(depth == 0 ? 56 : 28, 2, 18, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final comment in comments)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                comment,
                style: TextStyle(
                  color: fg,
                  fontSize: 12.5,
                  height: 1.45,
                  fontStyle: FontStyle.italic,
                  letterSpacing: 0.05,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MoveSourceMetadata extends StatelessWidget {
  const _MoveSourceMetadata({required this.depth, required this.sourceLabel});

  final int depth;
  final String sourceLabel;

  @override
  Widget build(BuildContext context) {
    final meta = _tryParseGameSourceMetadata(sourceLabel);
    if (meta != null) {
      return Padding(
        padding: EdgeInsets.fromLTRB(depth == 0 ? 56 : 28, 6, 18, 6),
        child: _LadderGameSourceCard(metadata: meta, depth: depth),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(depth == 0 ? 56 : 28, 3, 18, 5),
      child: _SourceMetadataPill(sourceLabel: sourceLabel, depth: depth),
    );
  }
}

/// Ladder-mode game-source card. Designed as a quiet "this is where these
/// moves came from" panel under the last inserted move: result chip on
/// the left, two stacked player rows (title · name · Elo) on the right,
/// venue footer line below. The colour spine and corner radii match the
/// `kPopUpColor` cards used by the desktop chrome so it reads as part of
/// the surrounding notation pane rather than as a foreign tooltip.
class _LadderGameSourceCard extends StatelessWidget {
  const _LadderGameSourceCard({required this.metadata, required this.depth});

  final _GameSourceMetadata metadata;
  final int depth;

  @override
  Widget build(BuildContext context) {
    final result = metadata.resultChip;
    final accent =
        depth == 0
            ? _resultChipTint(context, result)
            : _depthBaseColor(context, depth);
    final venue = <String>[
      if (metadata.event != null) metadata.event!,
      if (metadata.site != null && metadata.site != metadata.event)
        metadata.site!,
      if (metadata.round != null) 'Round ${metadata.round}',
      if (metadata.year != null) metadata.year!,
    ];
    final pliesText = metadata.plies == null ? null : '${metadata.plies} ply';

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Container(
        decoration: BoxDecoration(
          color: context.chessColors.popup.withValues(alpha: 0.78),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: context.chessColors.divider.withValues(alpha: 0.55),
          ),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Left colour spine — same tint as the result badge so the card
              // looks decisive at a glance even before reading the text.
              Container(
                width: 3,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.85),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(10),
                    bottomLeft: Radius.circular(10),
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (result != null)
                            Padding(
                              padding: const EdgeInsets.only(right: 10, top: 2),
                              child: _ResultBadge(label: result, tint: accent),
                            ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _PlayerLine(
                                  swatch: const Color(0xFFF1F3F7),
                                  name: metadata.whiteName,
                                  elo: metadata.whiteElo,
                                  title: metadata.whiteTitle,
                                  federation: metadata.whiteFed,
                                ),
                                if (metadata.whiteName != null &&
                                    metadata.blackName != null)
                                  const SizedBox(height: 4),
                                _PlayerLine(
                                  swatch: const Color(0xFF3C4047),
                                  name: metadata.blackName,
                                  elo: metadata.blackElo,
                                  title: metadata.blackTitle,
                                  federation: metadata.blackFed,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (venue.isNotEmpty || pliesText != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          height: 1,
                          color: context.chessColors.divider.withValues(
                            alpha: 0.4,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            if (venue.isNotEmpty)
                              Expanded(
                                child: _VenueRow(parts: venue, accent: accent),
                              )
                            else
                              const Spacer(),
                            if (pliesText != null) ...[
                              const SizedBox(width: 8),
                              _PliesPill(text: pliesText, accent: accent),
                            ],
                          ],
                        ),
                      ],
                    ],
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

class _PlayerLine extends StatelessWidget {
  const _PlayerLine({
    required this.swatch,
    required this.name,
    required this.elo,
    required this.title,
    required this.federation,
  });

  final Color swatch;
  final String? name;
  final int? elo;
  final String? title;
  final String? federation;

  @override
  Widget build(BuildContext context) {
    if (name == null) return const SizedBox.shrink();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // King-square swatch — white for top row, near-black for bottom.
        // The contrast between the two side-by-side swatches says "this is
        // a head-to-head" without needing a "White / Black" label.
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: swatch,
            borderRadius: BorderRadius.circular(2),
            border: Border.all(
              color: context.chessColors.divider.withValues(alpha: 0.55),
              width: 0.8,
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (title != null && title!.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: _notationLink(context).withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              title!,
              style: TextStyle(
                color: _notationLink(context).withValues(alpha: 0.95),
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                height: 1.0,
                letterSpacing: 0.4,
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            name!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              height: 1.15,
              letterSpacing: 0.05,
            ),
          ),
        ),
        if (federation != null && federation!.isNotEmpty) ...[
          const SizedBox(width: 6),
          Text(
            federation!,
            style: TextStyle(
              color: context.chessColors.muted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              height: 1.0,
              letterSpacing: 0.5,
            ),
          ),
        ],
        if (elo != null) ...[
          const SizedBox(width: 8),
          Text(
            '$elo',
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              height: 1.0,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }
}

class _VenueRow extends StatelessWidget {
  const _VenueRow({required this.parts, required this.accent});

  final List<String> parts;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.event_outlined,
          size: 12,
          color: accent.withValues(alpha: 0.85),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            parts.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 11.3,
              fontWeight: FontWeight.w600,
              height: 1.1,
              letterSpacing: 0.05,
            ),
          ),
        ),
      ],
    );
  }
}

class _PliesPill extends StatelessWidget {
  const _PliesPill({required this.text, required this.accent});

  final String text;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: context.chessColors.foreground.withValues(alpha: 0.78),
          fontSize: 10,
          fontWeight: FontWeight.w700,
          height: 1.0,
          letterSpacing: 0.5,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Inline notation rendered reference-style: continuous horizontal flow
/// of moves inside a "run", broken into separate vertical blocks at every
/// variation. The mainline (depth 0) sits as the dominant top-level run;
/// each sub-variation becomes an indented, depth-tinted box with a [+]/[−]
/// collapse handle at its head — never a flat PGN blob.
class _InlineNotationBlock extends StatelessWidget {
  const _InlineNotationBlock({
    required this.line,
    required this.pointerPrefix,
    required this.depth,
    required this.isMainlineRoot,
    required this.startPly,
    required this.activePointer,
    required this.activeKey,
    required this.onJump,
    required this.lichessAnnotations,
    required this.userNags,
    required this.onSetUserQualityNag,
    required this.onToggleUserNag,
    required this.onToggleMoveNag,
    required this.onClearUserNags,
    required this.onClearMoveNags,
    required this.onSetMoveComment,
    required this.onPromoteVariation,
    required this.onDeleteVariation,
    required this.onTrimContinuation,
    required this.forcedOpenIds,
    required this.collapsedIds,
    required this.expandedIds,
    required this.onToggleCollapsed,
    required this.autoCollapseDepth,
    required this.autoCollapseMoveThreshold,
    required this.useFigurine,
    required this.pieceAssets,
    this.lichessStyle = false,
    this.closingBracketGlyph,
    this.closingBracketStyle,
    this.trailingResult,
  });

  final ChessLine line;
  final ChessMovePointer pointerPrefix;
  final int depth;
  final bool isMainlineRoot;
  final int startPly;
  final ChessMovePointer activePointer;
  final GlobalKey activeKey;
  final ValueChanged<ChessMovePointer> onJump;
  final Map<int, LichessMoveAnnotation> lichessAnnotations;
  final Map<int, List<int>> userNags;
  final void Function(int ply, int? nag)? onSetUserQualityNag;
  final void Function(int ply, int nag)? onToggleUserNag;
  final void Function(ChessMovePointer pointer, int nag)? onToggleMoveNag;
  final void Function(int ply)? onClearUserNags;
  final void Function(ChessMovePointer pointer)? onClearMoveNags;
  final void Function(ChessMovePointer pointer, String? comment)?
  onSetMoveComment;
  final void Function(ChessMovePointer)? onPromoteVariation;
  final void Function(ChessMovePointer)? onDeleteVariation;
  final void Function(ChessMovePointer)? onTrimContinuation;
  final Set<String> forcedOpenIds;
  final Set<String> collapsedIds;
  final Set<String> expandedIds;
  final void Function(String id, bool defaultCollapsed) onToggleCollapsed;
  final int autoCollapseDepth;
  final int autoCollapseMoveThreshold;
  final bool useFigurine;
  final PieceAssets? pieceAssets;

  /// When true, renders variations Lichess-style: no `[ ]`/`( )` bracket
  /// glyphs, no branch-letter chip, smaller `[+]/[−]` toggle, dimmer color.
  /// Used by the ladder layout so variations appear as indented inline
  /// runs under the parent pair row rather than as bracketed blocks.
  final bool lichessStyle;

  /// Optional bracket suffix supplied by `_InlineVariationBlock` so expanded
  /// reference-style variations close next to the last rendered move instead
  /// of reserving a standalone bracket-only row.
  final String? closingBracketGlyph;
  final TextStyle? closingBracketStyle;

  /// Game result (`1–0`, `0–1`, `½–½`) written right after the last
  /// mainline half-move, like a printed scoresheet, instead of a banner row.
  final String? trailingResult;

  @override
  Widget build(BuildContext context) {
    // Single flowing paragraph: moves, comments, source labels, and
    // variations all share one `Text.rich`. Mainline reads as one stream
    // that Flutter wraps naturally on word boundaries; variation blocks
    // sit inline as `WidgetSpan`s carrying their own depth-tinted cluster
    // so the eye can bind every row inside a `[ ... ]` or `( ... )` to
    // the analyst's authored group without any forced extra line break
    // between mainline runs.
    final spans = <InlineSpan>[];
    final owner = context.findAncestorStateOfType<_NotationLadderViewState>();
    final annotationsHidden = owner?._effectiveAnnotationsHidden ?? false;
    final rawPgnMode = owner?.widget.rawPgnMode ?? false;

    final commentColor = _commentInk(context, depth);
    final commentStyle = TextStyle(
      color: commentColor,
      fontSize: depth == 0 ? 12.5 : 11.5,
      fontStyle: FontStyle.italic,
      height: 1.32,
      letterSpacing: 0.05,
    );

    var ply = startPly;
    for (var i = 0; i < line.length; i++) {
      final move = line[i];
      final pointer = <int>[...pointerPrefix, i];
      if (!annotationsHidden) {
        for (final comment in _cleanPgnComments(move.startingComments)) {
          spans.add(TextSpan(text: '$comment ', style: commentStyle));
        }
      }
      final selected = _pointersEqual(pointer, activePointer);
      final isMainlineMove = depth == 0 && isMainlineRoot;
      final variationHeadPointer =
          depth > 0 ? <int>[...pointerPrefix, 0] : null;

      // Inside a variation, the first move is the "blue clickable link"
      // that database users scan for to locate the branch entry point.
      final isVariationHead = depth > 0 && i == 0;

      final separatesPreviousWhiteMove =
          !rawPgnMode &&
          i > 0 &&
          ply.isOdd &&
          notationVariationsAfterMove(line, i - 1).isNotEmpty;
      final prefix = _inlineMovePrefix(
        ply,
        isLineStart: i == 0,
        forceBlackMoveNumber: separatesPreviousWhiteMove,
      );
      final nags =
          isMainlineMove
              ? _mergedMainlineNagsFor(
                ply: pointer.last,
                baseNags: move.nags ?? const <int>[],
                lichessAnnotations: lichessAnnotations,
                userNags: userNags,
              )
              : (move.nags ?? const <int>[]);
      final annotation =
          isMainlineMove ? lichessAnnotations[pointer.last] : null;
      final userHasQualityNag =
          isMainlineMove &&
          _hasUserQualityOverride(
            baseNags: move.nags ?? const <int>[],
            userNags: userNags[pointer.last] ?? const <int>[],
          );

      // Route each callback through the owner's stable forwarder when it is
      // the owner's own callback (it always is inside the notation view), so
      // an unchanged move can keep its widget instance across builds.
      var cacheable = owner != null;
      F? stable<F extends Function>(F? given, F? ownerValue, F forwarder) {
        if (given == null) return null;
        if (owner != null && identical(given, ownerValue)) return forwarder;
        cacheable = false;
        return given;
      }

      final ownerWidget = owner?.widget;
      final jump =
          stable(onJump, ownerWidget?.onJump, owner?._forwardJump ?? onJump)!;
      final setUserQualityNag = stable(
        isMainlineMove ? onSetUserQualityNag : null,
        ownerWidget?.onSetUserQualityNag,
        owner?._forwardSetUserQualityNag ?? _noUserQualityNag,
      );
      final toggleUserNag = stable(
        isMainlineMove ? onToggleUserNag : null,
        ownerWidget?.onToggleUserNag,
        owner?._forwardToggleUserNag ?? _noToggleUserNag,
      );
      final toggleMoveNag = stable(
        isMainlineMove ? null : onToggleMoveNag,
        ownerWidget?.onToggleMoveNag,
        owner?._forwardToggleMoveNag ?? _noToggleMoveNag,
      );
      final clearUserNags = stable(
        isMainlineMove ? onClearUserNags : null,
        ownerWidget?.onClearUserNags,
        owner?._forwardClearUserNags ?? _noClearUserNags,
      );
      final clearMoveNags = stable(
        onClearMoveNags,
        ownerWidget?.onClearMoveNags,
        owner?._forwardClearMoveNags ?? _noPointerAction,
      );
      final setMoveComment = stable(
        onSetMoveComment,
        ownerWidget?.onSetMoveComment,
        owner?._forwardSetMoveComment ?? _noSetMoveComment,
      );
      final promoteVariation = stable(
        depth > 0 ? onPromoteVariation : null,
        ownerWidget?.onPromoteVariation,
        owner?._forwardPromoteVariation ?? _noPointerAction,
      );
      final deleteVariation = stable(
        depth > 0 ? onDeleteVariation : null,
        ownerWidget?.onDeleteVariation,
        owner?._forwardDeleteVariation ?? _noPointerAction,
      );
      final trimContinuation = stable(
        onTrimContinuation,
        ownerWidget?.onTrimContinuation,
        owner?._forwardTrimContinuation ?? _noPointerAction,
      );

      final signature = _InlineMoveSignature(
        prefix: prefix,
        move: move,
        // A slot follows the highlight itself (see [_InlineMoveSlot]).
        selected: cacheable ? false : selected,
        activeKey: cacheable ? null : (selected ? activeKey : null),
        depth: depth,
        isVariationHead: isVariationHead,
        nags: nags,
        annotation: annotation,
        userHasQualityNag: userHasQualityNag,
        callbacks: [
          setUserQualityNag,
          toggleUserNag,
          toggleMoveNag,
          clearUserNags,
          clearMoveNags,
          setMoveComment,
          promoteVariation,
          deleteVariation,
          trimContinuation,
        ].map((c) => c != null).toList(growable: false),
        useFigurine: useFigurine,
        pieceAssets: pieceAssets,
        // Chips read this from the view's state, not from an inherited widget.
        annotationsHidden: annotationsHidden,
      );
      final cacheKey = NotationPointer.encode(pointer);
      final cached = cacheable ? owner!._inlineMoveCache[cacheKey] : null;
      final Widget spanChild;
      if (cached != null && cached.$1 == signature) {
        spanChild = cached.$2;
      } else {
        Widget buildMove(bool isSelected, GlobalKey? key) => Padding(
          padding: const EdgeInsets.only(right: 4),
          child: KeyedSubtree(
            key: isSelected ? key : null,
            child: _InlineMove(
              prefix: prefix,
              move: move,
              pointer: pointer,
              selected: isSelected,
              depth: depth,
              isVariationHead: isVariationHead,
              onJump: jump,
              nags: nags,
              annotation: annotation,
              userHasQualityNag: userHasQualityNag,
              onSetUserQualityNag: setUserQualityNag,
              onToggleUserNag: toggleUserNag,
              onToggleMoveNag: toggleMoveNag,
              onClearUserNags: clearUserNags,
              onClearMoveNags: clearMoveNags,
              onSetComment:
                  setMoveComment == null
                      ? null
                      : (comment) => setMoveComment(pointer, comment),
              onPromoteVariation: promoteVariation,
              onDeleteVariation: deleteVariation,
              onTrimContinuation: trimContinuation,
              variationHeadPointer: variationHeadPointer,
              useFigurine: useFigurine,
              pieceAssets: pieceAssets,
            ),
          ),
        );
        if (cacheable) {
          spanChild = _InlineMoveSlot(
            pointerKeys: [cacheKey],
            active: owner!._activeInlineMove,
            onActiveChanged: owner._setActiveSlot,
            builder: (selectedKey, key) => buildMove(selectedKey != null, key),
          );
          if (owner._inlineMoveCache.length >= 4096) {
            owner._inlineMoveCache.remove(owner._inlineMoveCache.keys.first);
          }
          owner._inlineMoveCache[cacheKey] = (signature, spanChild);
        } else {
          spanChild = buildMove(selected, activeKey);
        }
      }
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          baseline: TextBaseline.alphabetic,
          child: spanChild,
        ),
      );

      if (!annotationsHidden) {
        for (final comment in _notationMoveComments(move, annotation)) {
          // Bare text — flows with the move stream and breaks at word
          // boundaries when the column wraps, instead of forcing its own row.
          spans.add(TextSpan(text: '$comment ', style: commentStyle));
        }
      }

      final sourceLabel = _sourceLabelFromComments(move.comments);
      if (sourceLabel != null && !annotationsHidden) {
        // Credit is the readable tail of its owning move/branch, not a pill.
        // A real TextSpan wraps fully and keeps the closing bracket after it.
        // It precedes this move's sub-variations so it never reads as part
        // of their block.
        spans.add(
          TextSpan(
            text: '${sourceCreditText(sourceLabel)} ',
            style: commentStyle,
          ),
        );
      }

      final vars =
          rawPgnMode
              ? const <NotationVariationPlacement>[]
              : notationVariationsAfterMove(line, i).toList(growable: false);
      if (vars.isNotEmpty) {
        // Variations slot directly into the parent run as a WidgetSpan,
        // so Flutter can flow the closing-bracket cluster back into the
        // mainline without forcing a Column break either side. Each
        // variation widget owns its own depth-tinted background so the
        // analyst's group binding stays legible inside the continuous
        // paragraph.
        for (final placement in vars) {
          final v = placement.variationIndex;
          final variationLine = placement.line;
          final variationPrefix = <int>[
            ...pointerPrefix,
            placement.ownerIndex,
            v,
          ];
          final variationHeadId = NotationPointer.encode(<int>[
            ...variationPrefix,
            0,
          ]);
          final defaultCollapsed = _shouldCollapseByDefaultInline(
            depth: depth + 1,
            moveCount: variationLine.length,
            autoCollapseDepth: autoCollapseDepth,
            autoCollapseMoveThreshold: autoCollapseMoveThreshold,
          );
          final forcedOpen = forcedOpenIds.contains(variationHeadId);
          final manuallyCollapsed = collapsedIds.contains(variationHeadId);
          final manuallyExpanded = expandedIds.contains(variationHeadId);
          final collapsed =
              forcedOpen
                  ? false
                  : (defaultCollapsed ? !manuallyExpanded : manuallyCollapsed);
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.top,
              child: _InlineVariationBlock(
                variationLine: variationLine,
                pointerPrefix: variationPrefix,
                depth: depth + 1,
                startPly: _variationStartPly(
                  parentMove: line[placement.ownerIndex],
                  parentPly: startPly + placement.ownerIndex,
                  variationLine: variationLine,
                ),
                branchLabel: _branchLabel(v),
                collapsed: collapsed,
                defaultCollapsed: defaultCollapsed,
                onToggle:
                    () => onToggleCollapsed(variationHeadId, defaultCollapsed),
                activePointer: activePointer,
                activeKey: activeKey,
                onJump: onJump,
                lichessAnnotations: lichessAnnotations,
                userNags: userNags,
                onSetUserQualityNag: onSetUserQualityNag,
                onToggleUserNag: onToggleUserNag,
                onToggleMoveNag: onToggleMoveNag,
                onClearUserNags: onClearUserNags,
                onClearMoveNags: onClearMoveNags,
                onSetMoveComment: onSetMoveComment,
                onPromoteVariation: onPromoteVariation,
                onDeleteVariation: onDeleteVariation,
                onTrimContinuation: onTrimContinuation,
                forcedOpenIds: forcedOpenIds,
                collapsedIds: collapsedIds,
                expandedIds: expandedIds,
                onToggleCollapsed: onToggleCollapsed,
                autoCollapseDepth: autoCollapseDepth,
                autoCollapseMoveThreshold: autoCollapseMoveThreshold,
                useFigurine: useFigurine,
                pieceAssets: pieceAssets,
                lichessStyle: lichessStyle,
              ),
            ),
          );
        }
      }

      ply += 1;
    }

    final closeGlyph = closingBracketGlyph;
    final closeStyle = closingBracketStyle;
    if (closeGlyph != null && closeGlyph.isNotEmpty && closeStyle != null) {
      spans.add(TextSpan(text: '$closeGlyph ', style: closeStyle));
    }

    final result = trailingResult;
    if (result != null && spans.isNotEmpty) {
      spans.add(
        TextSpan(text: ' $result', style: _resultTextStyle(context, result)),
      );
    } else if (depth == 0 && isMainlineRoot && spans.isNotEmpty) {
      final pending = owner?._thinkingSlot(ply, inline: true);
      if (pending != null) {
        spans.add(
          WidgetSpan(alignment: PlaceholderAlignment.middle, child: pending),
        );
      }
    }

    if (spans.isEmpty) return const SizedBox.shrink();
    return Text.rich(
      TextSpan(children: spans),
      // Comment TextSpans set their own color/italic; mainline chips bring
      // their own typography. Base style only matters when nothing overrides
      // it, which in practice means orphan whitespace.
      style: commentStyle,
    );
  }
}

/// One indented, depth-tinted variation block. Header carries the [+]/[−]
/// collapse handle, the branch letter (`A`, `B`, `C`...), and — when
/// collapsed — the first move SAN in cyan as a "blue clickable link" the
/// user can jump to directly. When expanded, body is a nested
/// `_InlineNotationBlock` flowing inside the box.
class _InlineVariationBlock extends StatelessWidget {
  const _InlineVariationBlock({
    required this.variationLine,
    required this.pointerPrefix,
    required this.depth,
    required this.startPly,
    required this.branchLabel,
    required this.collapsed,
    required this.defaultCollapsed,
    required this.onToggle,
    required this.activePointer,
    required this.activeKey,
    required this.onJump,
    required this.lichessAnnotations,
    required this.userNags,
    required this.onSetUserQualityNag,
    required this.onToggleUserNag,
    required this.onToggleMoveNag,
    required this.onClearUserNags,
    required this.onClearMoveNags,
    required this.onSetMoveComment,
    required this.onPromoteVariation,
    required this.onDeleteVariation,
    required this.onTrimContinuation,
    required this.forcedOpenIds,
    required this.collapsedIds,
    required this.expandedIds,
    required this.onToggleCollapsed,
    required this.autoCollapseDepth,
    required this.autoCollapseMoveThreshold,
    required this.useFigurine,
    required this.pieceAssets,
    this.lichessStyle = false,
  });

  final ChessLine variationLine;
  final ChessMovePointer pointerPrefix;
  final int depth;
  final int startPly;
  final String branchLabel;
  final bool collapsed;
  final bool defaultCollapsed;
  final VoidCallback onToggle;

  final ChessMovePointer activePointer;
  final GlobalKey activeKey;
  final ValueChanged<ChessMovePointer> onJump;
  final Map<int, LichessMoveAnnotation> lichessAnnotations;
  final Map<int, List<int>> userNags;
  final void Function(int ply, int? nag)? onSetUserQualityNag;
  final void Function(int ply, int nag)? onToggleUserNag;
  final void Function(ChessMovePointer pointer, int nag)? onToggleMoveNag;
  final void Function(int ply)? onClearUserNags;
  final void Function(ChessMovePointer pointer)? onClearMoveNags;
  final void Function(ChessMovePointer pointer, String? comment)?
  onSetMoveComment;
  final void Function(ChessMovePointer)? onPromoteVariation;
  final void Function(ChessMovePointer)? onDeleteVariation;
  final void Function(ChessMovePointer)? onTrimContinuation;
  final Set<String> forcedOpenIds;
  final Set<String> collapsedIds;
  final Set<String> expandedIds;
  final void Function(String id, bool defaultCollapsed) onToggleCollapsed;
  final int autoCollapseDepth;
  final int autoCollapseMoveThreshold;
  final bool useFigurine;
  final PieceAssets? pieceAssets;

  /// Lichess look: drop reference database `[ ]`/`( )` brackets + branch chip; use a
  /// compact `[+]/[−]` toggle prefix, dimmer per-depth color, tighter
  /// indent. Variations recurse with the same flag so nested branches stay
  /// Lichess-styled all the way down.
  final bool lichessStyle;

  @override
  Widget build(BuildContext context) {
    if (lichessStyle) return _buildLichess(context);
    return _buildReferenceStyle(context);
  }

  Widget _buildLichess(BuildContext context) {
    final firstMove = variationLine.isEmpty ? null : variationLine.first;
    final firstPointer = <int>[...pointerPrefix, 0];
    final firstSelected =
        firstMove != null && _pointersEqual(firstPointer, activePointer);
    final firstMoveNumber = (startPly ~/ 2) + 1;
    final firstPrefix =
        startPly.isEven ? '$firstMoveNumber.' : '$firstMoveNumber...';

    // Compact `[+]`/`[−]` text toggle — no bordered chip, no branch label.
    // Cyan when collapsed (the actionable expand affordance Lichess users
    // scan for); dim when expanded.
    final toggleColor =
        collapsed
            ? _notationLink(context)
            : context.chessColors.secondary.withValues(alpha: 0.55);
    final toggle = ClickCursor(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onToggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 24, minHeight: 20),
          child: Center(
            child: Text(
              collapsed ? '[+]' : '[−]',
              style: TextStyle(
                color: toggleColor,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                height: 1.0,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );

    if (collapsed && firstMove != null) {
      final remaining = variationLine.length - 1;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          toggle,
          const SizedBox(width: 4),
          _InlineMove(
            prefix: firstPrefix,
            move: firstMove,
            pointer: firstPointer,
            selected: firstSelected,
            depth: depth,
            isVariationHead: true,
            onJump: onJump,
            nags: firstMove.nags ?? const <int>[],
            annotation: null,
            userHasQualityNag: false,
            onSetUserQualityNag: null,
            onToggleUserNag: null,
            onToggleMoveNag: onToggleMoveNag,
            onClearUserNags: null,
            onClearMoveNags: onClearMoveNags,
            onSetComment:
                onSetMoveComment == null
                    ? null
                    : (comment) => onSetMoveComment!(firstPointer, comment),
            onPromoteVariation: onPromoteVariation,
            onDeleteVariation: onDeleteVariation,
            onTrimContinuation: onTrimContinuation,
            variationHeadPointer: firstPointer,
            useFigurine: useFigurine,
            pieceAssets: pieceAssets,
          ),
          if (remaining > 0) ...[
            const SizedBox(width: 6),
            Text(
              '+$remaining',
              style: TextStyle(
                color: context.chessColors.muted,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      );
    }

    // Bind every row of the sub-variation under one subtle depth-tinted
    // background so the analyst's grouping reads at a glance. Container is
    // intentionally thin (no border, low-alpha bg) — clusters without
    // shouting.
    return Container(
      decoration: BoxDecoration(
        color: _depthBgColor(context, depth),
        borderRadius: BorderRadius.circular(3),
      ),
      padding: const EdgeInsets.fromLTRB(2, 0, 4, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: toggle),
          const SizedBox(width: 4),
          Expanded(
            child: _InlineNotationBlock(
              line: variationLine,
              pointerPrefix: pointerPrefix,
              depth: depth,
              isMainlineRoot: false,
              startPly: startPly,
              activePointer: activePointer,
              activeKey: activeKey,
              onJump: onJump,
              lichessAnnotations: lichessAnnotations,
              userNags: userNags,
              onSetUserQualityNag: onSetUserQualityNag,
              onToggleUserNag: onToggleUserNag,
              onToggleMoveNag: onToggleMoveNag,
              onClearUserNags: onClearUserNags,
              onClearMoveNags: onClearMoveNags,
              onSetMoveComment: onSetMoveComment,
              onPromoteVariation: onPromoteVariation,
              onDeleteVariation: onDeleteVariation,
              onTrimContinuation: onTrimContinuation,
              forcedOpenIds: forcedOpenIds,
              collapsedIds: collapsedIds,
              expandedIds: expandedIds,
              onToggleCollapsed: onToggleCollapsed,
              autoCollapseDepth: autoCollapseDepth,
              autoCollapseMoveThreshold: autoCollapseMoveThreshold,
              useFigurine: useFigurine,
              pieceAssets: pieceAssets,
              lichessStyle: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReferenceStyle(BuildContext context) {
    final base = _depthBaseColor(context, depth);

    // Reference delimiter convention: depth-1 wraps in [ ], depth ≥ 2 wraps
    // in ( ). Toggle character `+`/`−` is glued to the opening bracket so
    // the pair reads as one reference-style affordance: `[+ 5...Bc5]`
    // (collapsed), `[− 5...d6? 6.Nc3 Bg4 ...]` (expanded). No branch letter —
    // the reference notation doesn't show one and adding it adds visual noise.
    final useSquare = depth <= 1;
    final openGlyph = useSquare ? '[' : '(';
    final closeGlyph = useSquare ? ']' : ')';

    final firstMove = variationLine.isEmpty ? null : variationLine.first;
    final firstPointer = <int>[...pointerPrefix, 0];
    final firstSelected =
        firstMove != null && _pointersEqual(firstPointer, activePointer);
    final firstMoveNumber = (startPly ~/ 2) + 1;
    final firstPrefix =
        startPly.isEven ? '$firstMoveNumber.' : '$firstMoveNumber...';

    final bracketStyle = TextStyle(
      color: base,
      fontSize: depth <= 1 ? 15 : 14,
      fontWeight: FontWeight.w800,
      height: 1.0,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    final toggleGlyph = collapsed ? '+' : '−';
    // `[+ ` / `[− ` (or `(+ `, `(− `) as one tappable bracket+toggle glyph.
    final openBracketWithToggle = ClickCursor(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onToggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 24, minHeight: 20),
          child: Center(
            child: Text('$openGlyph$toggleGlyph', style: bracketStyle),
          ),
        ),
      ),
    );

    Widget content;
    if (collapsed && firstMove != null) {
      final remaining = variationLine.length - 1;
      content = Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          openBracketWithToggle,
          _InlineMove(
            prefix: firstPrefix,
            move: firstMove,
            pointer: firstPointer,
            selected: firstSelected,
            depth: depth,
            isVariationHead: true,
            onJump: onJump,
            nags: firstMove.nags ?? const <int>[],
            annotation: null,
            userHasQualityNag: false,
            onSetUserQualityNag: null,
            onToggleUserNag: null,
            onToggleMoveNag: onToggleMoveNag,
            onClearUserNags: null,
            onClearMoveNags: onClearMoveNags,
            onSetComment:
                onSetMoveComment == null
                    ? null
                    : (comment) => onSetMoveComment!(firstPointer, comment),
            onPromoteVariation: onPromoteVariation,
            onDeleteVariation: onDeleteVariation,
            onTrimContinuation: onTrimContinuation,
            variationHeadPointer: firstPointer,
            useFigurine: useFigurine,
            pieceAssets: pieceAssets,
          ),
          if (remaining > 0) ...[
            const SizedBox(width: 6),
            Text(
              '+$remaining',
              style: TextStyle(
                color: context.chessColors.muted,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
          const SizedBox(width: 2),
          Text(closeGlyph, style: bracketStyle),
        ],
      );
    } else {
      // Expanded: bracket+toggle prefix glued to the FIRST line of the body
      // (so `[− 5...d6? Leniart-Warakomski 2020 6.Nc3 ...` reads as one
      // paragraph). The closing bracket is appended by `_InlineNotationBlock`,
      // so it stays next to the final move as the variation grows instead of
      // consuming its own bracket-only row.
      content = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: openBracketWithToggle,
          ),
          Expanded(
            child: _InlineNotationBlock(
              line: variationLine,
              pointerPrefix: pointerPrefix,
              depth: depth,
              isMainlineRoot: false,
              startPly: startPly,
              activePointer: activePointer,
              activeKey: activeKey,
              onJump: onJump,
              lichessAnnotations: lichessAnnotations,
              userNags: userNags,
              onSetUserQualityNag: onSetUserQualityNag,
              onToggleUserNag: onToggleUserNag,
              onToggleMoveNag: onToggleMoveNag,
              onClearUserNags: onClearUserNags,
              onClearMoveNags: onClearMoveNags,
              onSetMoveComment: onSetMoveComment,
              onPromoteVariation: onPromoteVariation,
              onDeleteVariation: onDeleteVariation,
              onTrimContinuation: onTrimContinuation,
              forcedOpenIds: forcedOpenIds,
              collapsedIds: collapsedIds,
              expandedIds: expandedIds,
              onToggleCollapsed: onToggleCollapsed,
              autoCollapseDepth: autoCollapseDepth,
              autoCollapseMoveThreshold: autoCollapseMoveThreshold,
              useFigurine: useFigurine,
              pieceAssets: pieceAssets,
              closingBracketGlyph: closeGlyph,
              closingBracketStyle: bracketStyle,
            ),
          ),
        ],
      );
    }

    // Indent each depth level so nested brackets read as a tree. 14 px per
    // level lines up with the closing bracket's column. Subtle depth-tinted
    // bg binds every row in the variation into a single eye-group so
    // sub-vars, NAGs, comments — everything between `[` and `]` — reads as
    // one cluster the analyst authored together.
    return Padding(
      padding: EdgeInsets.fromLTRB(14.0 * (depth - 1).clamp(0, 8), 1, 0, 1),
      child: Container(
        decoration: BoxDecoration(
          color: _depthBgColor(context, depth),
          borderRadius: BorderRadius.circular(3),
        ),
        padding: const EdgeInsets.fromLTRB(4, 1, 6, 1),
        child: Align(alignment: Alignment.topLeft, child: content),
      ),
    );
  }
}

class _InlineMove extends StatelessWidget {
  const _InlineMove({
    required this.prefix,
    required this.move,
    required this.pointer,
    required this.selected,
    required this.depth,
    required this.onJump,
    required this.nags,
    required this.annotation,
    required this.userHasQualityNag,
    required this.onSetUserQualityNag,
    required this.onToggleUserNag,
    required this.onToggleMoveNag,
    required this.onClearUserNags,
    required this.onClearMoveNags,
    required this.onSetComment,
    required this.onPromoteVariation,
    required this.onDeleteVariation,
    required this.onTrimContinuation,
    required this.variationHeadPointer,
    required this.useFigurine,
    required this.pieceAssets,
    this.isVariationHead = false,
  });

  final String prefix;
  final ChessMove move;
  final ChessMovePointer pointer;
  final bool selected;
  final int depth;
  final ValueChanged<ChessMovePointer> onJump;
  final List<int> nags;
  final LichessMoveAnnotation? annotation;
  final bool userHasQualityNag;
  final void Function(int ply, int? nag)? onSetUserQualityNag;
  final void Function(int ply, int nag)? onToggleUserNag;
  final void Function(ChessMovePointer pointer, int nag)? onToggleMoveNag;
  final void Function(int ply)? onClearUserNags;
  final void Function(ChessMovePointer pointer)? onClearMoveNags;
  final void Function(String? comment)? onSetComment;
  final void Function(ChessMovePointer)? onPromoteVariation;
  final void Function(ChessMovePointer)? onDeleteVariation;
  final void Function(ChessMovePointer)? onTrimContinuation;
  final ChessMovePointer? variationHeadPointer;
  final bool useFigurine;
  final PieceAssets? pieceAssets;

  /// True for the first move of any variation. Renders the SAN in cyan
  /// (kPrimaryColor) so it reads as a clickable "branch entry" link —
  /// the affordance Vasif specifically asked for after the dark-theme
  /// reference image.
  final bool isVariationHead;

  @override
  Widget build(BuildContext context) {
    final prefixColor =
        selected
            ? _notationLink(context)
            : (depth == 0
                ? context.chessColors.muted
                : context.chessColors.secondary);

    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (prefix.isNotEmpty) ...[
            Text(
              prefix,
              style: TextStyle(
                color: prefixColor,
                fontSize: depth == 0 ? 12 : 11,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 2),
          ],
          _LadderChip(
            pointer: pointer,
            san: move.san,
            fen: move.fen,
            uci: move.uci,
            selected: selected,
            depth: depth,
            onTap: () => onJump(pointer),
            nags: nags,
            annotation: annotation,
            annotationComment: annotation?.comment,
            commentText: _firstPgnComment(move.comments),
            userHasQualityNag: userHasQualityNag,
            hasStoredQualityNag: (move.nags ?? const <int>[]).any(
              _isMoveQualityNag,
            ),
            clockText: _formatClockChip(move.clockTime),
            clockSeconds: _clockSeconds(move.clockTime),
            onSetUserQualityNag:
                onSetUserQualityNag == null
                    ? null
                    : (nag) => onSetUserQualityNag!(pointer.last, nag),
            onToggleUserNag:
                onToggleUserNag != null
                    ? (nag) => onToggleUserNag!(pointer.last, nag)
                    : depth > 0 && onToggleMoveNag != null
                    ? (nag) => onToggleMoveNag!(pointer, nag)
                    : null,
            onClearNags:
                depth == 0 &&
                        (onClearUserNags != null || onClearMoveNags != null)
                    ? () {
                      onClearUserNags?.call(pointer.last);
                      onClearMoveNags?.call(pointer);
                    }
                    : onClearMoveNags != null
                    ? () => onClearMoveNags!(pointer)
                    : null,
            onSetComment: onSetComment,
            onPromoteVariation:
                onPromoteVariation == null || variationHeadPointer == null
                    ? null
                    : () => onPromoteVariation!(variationHeadPointer!),
            onDeleteVariation:
                onDeleteVariation == null || variationHeadPointer == null
                    ? null
                    : () => onDeleteVariation!(variationHeadPointer!),
            onTrimFromHere:
                onTrimContinuation == null
                    ? null
                    : () => onTrimContinuation!(pointer),
            useFigurine: useFigurine,
            pieceAssets: pieceAssets,
            compact: true,
            variationHead: isVariationHead,
            mainlineDominant: depth == 0,
          ),
        ],
      ),
    );
  }
}

/// Result badge inside a ladder source card; inline credits use plain text.
class _ResultBadge extends StatelessWidget {
  const _ResultBadge({required this.label, required this.tint});

  final String label;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: tint.withValues(alpha: 0.55), width: 1),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: tint,
          fontSize: 13,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
          height: 1.0,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _SourceMetadataPill extends StatelessWidget {
  const _SourceMetadataPill({required this.sourceLabel, required this.depth});

  final String sourceLabel;
  final int depth;

  @override
  Widget build(BuildContext context) {
    final accent =
        depth == 0
            ? _notationLink(context)
            : _depthBaseColor(context, depth).withValues(alpha: 0.95);
    final display = _sourceMetadataDisplay(sourceLabel);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 460),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: accent.withValues(alpha: 0.22)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.article_outlined,
              size: 13,
              color: accent.withValues(alpha: 0.95),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                display,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.chessColors.foreground.withValues(alpha: 0.82),
                  fontSize: 11.4,
                  height: 1.05,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.05,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotationPanel extends StatelessWidget {
  const _NotationPanel({required this.header, required this.child});

  final Widget Function(double height)? header;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder:
          (context, bounds) => _LadderSpacing(
            narrow: bounds.maxWidth < 360,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (header != null && bounds.maxHeight >= 48)
                  header!(bounds.maxHeight),
                child,
              ],
            ),
          ),
    );
  }
}

/// The fixed headings, scrolling rows and result share the same column edges.
class _LadderSpacing extends InheritedWidget {
  const _LadderSpacing({required this.narrow, required super.child});

  final bool narrow;
  double get margin => narrow ? 5 : 10;
  double get numberWidth => narrow ? 34 : 52;
  double get inset => narrow ? 6 : 12;
  static const gap = SizedBox(width: 4);

  static _LadderSpacing of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LadderSpacing>()!;

  @override
  bool updateShouldNotify(_LadderSpacing oldWidget) =>
      oldWidget.narrow != narrow;
}

Color _commentInk(BuildContext context, int depth) {
  if (context.chessColors.isLight) return context.chessColors.positive;
  return depth == 0 ? kCommentaryGreen : kCommentaryGreenDim;
}

Color _notationLink(BuildContext context) =>
    context.chessColors.isLight
        ? context.chessColors.active
        : context.chessColors.accent;

Color _notationAccent(BuildContext context) =>
    context.chessColors.isLight
        ? context.chessColors.active
        : const Color(0xFF2BBBD4);
Color _notationMuted(BuildContext context) =>
    context.chessColors.isLight
        ? context.chessColors.muted
        : const Color(0xFF969CA7);

class _Header extends StatelessWidget {
  const _Header({
    required this.availableHeight,
    required this.metadata,
    required this.layout,
    this.onOpenEvent,
    this.onOpenOpening,
    this.onSwitchLayout,
    this.trailing,
  });

  final double availableHeight;
  final Widget? trailing;
  final NotationHeaderMetadata metadata;
  final NotationLayoutMode layout;
  final VoidCallback? onOpenEvent;
  final VoidCallback? onOpenOpening;
  final VoidCallback? onSwitchLayout;

  @override
  Widget build(BuildContext context) {
    final inline = layout == NotationLayoutMode.inline;
    final compact = _LadderSpacing.of(context).narrow;
    // Keep the layout control accessible when the explorer, engine
    // or report leaves only a few lines of space for notation.
    final dense = availableHeight < 330;
    final singleLine = availableHeight < 122;
    final showTitle =
        metadata.hasAny || trailing != null || onSwitchLayout != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showTitle)
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 10 : 18,
              vertical:
                  singleLine
                      ? 2
                      : dense
                      ? 6
                      : 16,
            ),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: context.chessColors.divider),
              ),
            ),
            child: Row(
              spacing: 5,
              children: [
                Expanded(
                  child: _PgnMetadataHeader(
                    metadata: metadata,
                    dense: dense,
                    singleLine: singleLine,
                    onOpenEvent: metadata.event == null ? null : onOpenEvent,
                    onOpenOpening: onOpenOpening,
                  ),
                ),
                if (trailing != null) trailing!,
                if (onSwitchLayout != null)
                  DesktopHeaderIconButton(
                    key: const ValueKey('notation-layout-toggle'),
                    icon:
                        inline
                            ? Icons.view_column_outlined
                            : Icons.notes_rounded,
                    message: inline ? 'Column notation' : 'Inline notation',
                    unboxed: true,
                    onPress: onSwitchLayout,
                  ),
              ],
            ),
          ),
        if (!inline && availableHeight >= 190) _LadderHeadings(dense: dense),
      ],
    );
  }
}

class _PgnMetadataHeader extends StatelessWidget {
  const _PgnMetadataHeader({
    required this.metadata,
    required this.dense,
    required this.singleLine,
    this.onOpenEvent,
    this.onOpenOpening,
  });

  final NotationHeaderMetadata metadata;
  final bool dense;
  final bool singleLine;
  final VoidCallback? onOpenEvent;
  final VoidCallback? onOpenOpening;

  @override
  Widget build(BuildContext context) {
    final round = metadata.roundLabel;
    final title =
        metadata.event ??
        metadata.date ??
        metadata.opening ??
        metadata.eco ??
        round;
    if (title == null) return const SizedBox.shrink();
    final opening = metadata.opening;
    final showRound = round != null && title != round;
    final showDate = metadata.date != null && metadata.event != null;
    final showEco = metadata.eco != null && metadata.eco != title;
    final showOpening = opening != null && opening != title;
    final tags = <Widget>[
      if (showRound) _MetadataChip(label: round, emphasized: true),
      if (showDate)
        Text(
          metadata.date!,
          style: TextStyle(
            color: context.chessColors.secondary,
            fontSize: 12,
            fontWeight: FontWeight.w500,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      if ((showEco || showOpening) && (showRound || showDate))
        SizedBox(
          width: 1,
          height: 14,
          child: ColoredBox(color: context.chessColors.divider),
        ),
      if (showEco)
        _OpeningLink(
          key: const ValueKey('notation-eco'),
          onOpen: onOpenOpening,
          builder:
              (hovered) =>
                  _MetadataChip(label: metadata.eco!, hovered: hovered),
        ),
    ];
    // A game without an event or a date is headed by its opening.
    final openTitle =
        onOpenEvent ??
        (title == opening || title == metadata.eco ? onOpenOpening : null);
    final name = DesktopTooltip(
      message: openTitle == null ? title : 'Open $title',
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: dense ? 14 : 16,
          fontWeight: FontWeight.w700,
          letterSpacing: -.15,
          height: 1.25,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: dense ? 5 : 9,
      children: [
        if (openTitle == null)
          name
        else
          Semantics(
            link: true,
            child: ClickCursor(
              child: GestureDetector(onTap: openTitle, child: name),
            ),
          ),
        if (!singleLine && (tags.isNotEmpty || showOpening))
          LayoutBuilder(
            builder: (context, bounds) {
              final includeName =
                  showOpening && (tags.isEmpty || bounds.maxWidth >= 224);
              return Row(
                spacing: 6,
                children: [
                  if (tags.isNotEmpty)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: bounds.maxWidth - (includeName ? 42 : 0),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 8,
                          children: tags,
                        ),
                      ),
                    ),
                  if (includeName)
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _OpeningLink(
                          key: const ValueKey('notation-opening'),
                          opening: opening,
                          onOpen: onOpenOpening,
                          builder: (hovered) {
                            final color =
                                hovered
                                    ? context.chessColors.foreground
                                    : context.chessColors.secondary;
                            return Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 3,
                              children: [
                                Flexible(
                                  child: Text(
                                    opening,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: color,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      decoration:
                                          hovered
                                              ? TextDecoration.underline
                                              : null,
                                      decorationColor: color,
                                    ),
                                  ),
                                ),
                                if (onOpenOpening != null)
                                  Icon(
                                    Icons.north_east_rounded,
                                    size: 12,
                                    color: color,
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}

/// The game's ECO code or opening name. With [onOpen] it is a link to the page
/// about that opening.
class _OpeningLink extends StatefulWidget {
  const _OpeningLink({
    super.key,
    this.opening,
    required this.onOpen,
    required this.builder,
  });

  /// The full name, for the tooltip.
  final String? opening;
  final VoidCallback? onOpen;
  final Widget Function(bool hovered) builder;

  @override
  State<_OpeningLink> createState() => _OpeningLinkState();
}

class _OpeningLinkState extends State<_OpeningLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final open = widget.onOpen;
    final opening = widget.opening;
    final link =
        open == null
            ? widget.builder(false)
            : Semantics(
              link: true,
              child: ClickCursor(
                child: MouseRegion(
                  onEnter: (_) => setState(() => _hovered = true),
                  onExit: (_) => setState(() => _hovered = false),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: open,
                    child: widget.builder(_hovered),
                  ),
                ),
              ),
            );
    return opening == null
        ? link
        : DesktopTooltip(
          message: open == null ? opening : 'Open $opening',
          child: link,
        );
  }
}

class _MetadataChip extends StatelessWidget {
  const _MetadataChip({
    required this.label,
    this.emphasized = false,
    this.hovered = false,
  });

  final String label;
  final bool emphasized;
  final bool hovered;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: BoxDecoration(
        color:
            emphasized
                ? _notationAccent(context).withValues(alpha: 0.13)
                : context.chessColors.hover,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color:
              emphasized
                  ? context.chessColors.isLight
                      ? context.chessColors.active
                      : const Color(0xFF64DEF1)
                  : hovered
                  ? context.chessColors.foreground
                  : context.chessColors.secondary,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          height: 1,
        ),
      ),
    );
  }
}

class _LadderHeadings extends StatelessWidget {
  const _LadderHeadings({required this.dense});

  final bool dense;

  @override
  Widget build(BuildContext context) {
    final spacing = _LadderSpacing.of(context);
    Widget heading(bool white) => Expanded(
      child: Padding(
        padding: EdgeInsets.only(left: spacing.inset),
        child: Row(
          spacing: 7,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color:
                    white ? const Color(0xFFEDEEF0) : const Color(0xFF0A0B0E),
                border:
                    white ? null : Border.all(color: _notationMuted(context)),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Flexible(
              child: Text(
                white ? 'White' : 'Black',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
    return Container(
      height: dense ? 28 : 36,
      padding: EdgeInsets.symmetric(horizontal: spacing.margin),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.chessColors.divider)),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(
          color: context.chessColors.secondary,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
        child: Row(
          children: [
            SizedBox(
              width: spacing.numberWidth,
              child: Text(
                '#',
                textAlign: TextAlign.center,
                style: TextStyle(color: _notationMuted(context)),
              ),
            ),
            heading(true),
            _LadderSpacing.gap,
            heading(false),
          ],
        ),
      ),
    );
  }
}

class _PairRow extends StatelessWidget {
  const _PairRow({
    required this.moveNumber,
    required this.showLeadingEllipsis,
    required this.depth,
    required this.whiteMove,
    required this.whitePointer,
    required this.blackMove,
    required this.blackPointer,
    required this.whiteIsActive,
    required this.blackIsActive,
    required this.activeKey,
    required this.onJump,
    required this.whiteNags,
    required this.whiteAnnotation,
    required this.whiteUserHasQuality,
    required this.blackNags,
    required this.blackAnnotation,
    required this.blackUserHasQuality,
    required this.onSetUserQualityNag,
    required this.onToggleUserNag,
    required this.onToggleMoveNag,
    required this.onClearUserNags,
    required this.onClearMoveNags,
    required this.onSetWhiteComment,
    required this.onSetBlackComment,
    required this.onPromoteVariation,
    required this.onDeleteVariation,
    required this.onTrimContinuation,
    required this.variationHeadPointer,
    required this.useFigurine,
    required this.pieceAssets,
    this.result,
    this.pendingBlack,
  });

  final int moveNumber;
  final bool showLeadingEllipsis;
  final int depth;
  final ChessMove? whiteMove;
  final ChessMovePointer? whitePointer;
  final ChessMove? blackMove;
  final ChessMovePointer? blackPointer;
  final bool whiteIsActive;
  final bool blackIsActive;
  final GlobalKey? activeKey;
  final ValueChanged<ChessMovePointer> onJump;

  final List<int> whiteNags;
  final LichessMoveAnnotation? whiteAnnotation;
  final bool whiteUserHasQuality;
  final List<int> blackNags;
  final LichessMoveAnnotation? blackAnnotation;
  final bool blackUserHasQuality;

  final void Function(int ply, int? nag)? onSetUserQualityNag;
  final void Function(int ply, int nag)? onToggleUserNag;
  final void Function(ChessMovePointer pointer, int nag)? onToggleMoveNag;
  final void Function(int ply)? onClearUserNags;
  final void Function(ChessMovePointer pointer)? onClearMoveNags;
  final void Function(String? comment)? onSetWhiteComment;
  final void Function(String? comment)? onSetBlackComment;
  final void Function(ChessMovePointer)? onPromoteVariation;
  final void Function(ChessMovePointer)? onDeleteVariation;
  final void Function(ChessMovePointer)? onTrimContinuation;
  final ChessMovePointer? variationHeadPointer;
  final bool useFigurine;
  final PieceAssets? pieceAssets;

  /// Game result shown in the empty black slot when white made the last
  /// mainline move.
  final String? result;
  final Widget? pendingBlack;

  @override
  Widget build(BuildContext context) {
    final spacing = _LadderSpacing.of(context);
    final mainline = depth == 0;
    return Padding(
      key: activeKey,
      padding: EdgeInsets.symmetric(horizontal: mainline ? spacing.margin : 2),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 1),
        decoration: BoxDecoration(
          color:
              mainline && moveNumber.isEven
                  ? const Color(0x04FFFFFF)
                  : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          children: [
            SizedBox(
              width: mainline ? spacing.numberWidth : 30,
              child: Text(
                '$moveNumber.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _notationMuted(context),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Expanded(
              child:
                  showLeadingEllipsis
                      ? Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          '…',
                          style: TextStyle(
                            color: context.chessColors.muted,
                            fontSize: 12,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      )
                      : whiteMove == null
                      ? const SizedBox.shrink()
                      : _LadderChip(
                        pointer: whitePointer!,
                        san: whiteMove!.san,
                        fen: whiteMove!.fen,
                        uci: whiteMove!.uci,
                        selected: whiteIsActive,
                        depth: depth,
                        onTap: () => onJump(whitePointer!),
                        nags: whiteNags,
                        annotation: whiteAnnotation,
                        annotationComment: whiteAnnotation?.comment,
                        commentText: _firstPgnComment(whiteMove!.comments),
                        userHasQualityNag: whiteUserHasQuality,
                        hasStoredQualityNag: (whiteMove!.nags ?? const <int>[])
                            .any(_isMoveQualityNag),
                        clockText: _formatClockChip(whiteMove!.clockTime),
                        clockSeconds: _clockSeconds(whiteMove!.clockTime),
                        onSetUserQualityNag:
                            onSetUserQualityNag == null
                                ? null
                                : (nag) => onSetUserQualityNag!(
                                  whitePointer!.last,
                                  nag,
                                ),
                        onToggleUserNag:
                            onToggleUserNag != null
                                ? (nag) =>
                                    onToggleUserNag!(whitePointer!.last, nag)
                                : onToggleMoveNag == null
                                ? null
                                : (nag) => onToggleMoveNag!(whitePointer!, nag),
                        onClearNags:
                            onClearUserNags != null || onClearMoveNags != null
                                ? () {
                                  onClearUserNags?.call(whitePointer!.last);
                                  onClearMoveNags?.call(whitePointer!);
                                }
                                : null,
                        onSetComment: onSetWhiteComment,
                        onPromoteVariation:
                            onPromoteVariation == null ||
                                    variationHeadPointer == null
                                ? null
                                : () =>
                                    onPromoteVariation!(variationHeadPointer!),
                        onDeleteVariation:
                            onDeleteVariation == null ||
                                    variationHeadPointer == null
                                ? null
                                : () =>
                                    onDeleteVariation!(variationHeadPointer!),
                        onTrimFromHere:
                            onTrimContinuation == null
                                ? null
                                : () => onTrimContinuation!(whitePointer!),
                        useFigurine: useFigurine,
                        pieceAssets: pieceAssets,
                      ),
            ),
            _LadderSpacing.gap,
            Expanded(
              child:
                  blackMove == null
                      ? (result == null
                          ? pendingBlack ?? const SizedBox.shrink()
                          : _LadderResultText(result: result!))
                      : _LadderChip(
                        pointer: blackPointer!,
                        san: blackMove!.san,
                        fen: blackMove!.fen,
                        uci: blackMove!.uci,
                        selected: blackIsActive,
                        depth: depth,
                        onTap: () => onJump(blackPointer!),
                        nags: blackNags,
                        annotation: blackAnnotation,
                        annotationComment: blackAnnotation?.comment,
                        commentText: _firstPgnComment(blackMove!.comments),
                        userHasQualityNag: blackUserHasQuality,
                        hasStoredQualityNag: (blackMove!.nags ?? const <int>[])
                            .any(_isMoveQualityNag),
                        clockText: _formatClockChip(blackMove!.clockTime),
                        clockSeconds: _clockSeconds(blackMove!.clockTime),
                        onSetUserQualityNag:
                            onSetUserQualityNag == null
                                ? null
                                : (nag) => onSetUserQualityNag!(
                                  blackPointer!.last,
                                  nag,
                                ),
                        onToggleUserNag:
                            onToggleUserNag != null
                                ? (nag) =>
                                    onToggleUserNag!(blackPointer!.last, nag)
                                : onToggleMoveNag == null
                                ? null
                                : (nag) => onToggleMoveNag!(blackPointer!, nag),
                        onClearNags:
                            onClearUserNags != null || onClearMoveNags != null
                                ? () {
                                  onClearUserNags?.call(blackPointer!.last);
                                  onClearMoveNags?.call(blackPointer!);
                                }
                                : null,
                        onSetComment: onSetBlackComment,
                        onPromoteVariation:
                            onPromoteVariation == null ||
                                    variationHeadPointer == null
                                ? null
                                : () =>
                                    onPromoteVariation!(variationHeadPointer!),
                        onDeleteVariation:
                            onDeleteVariation == null ||
                                    variationHeadPointer == null
                                ? null
                                : () =>
                                    onDeleteVariation!(variationHeadPointer!),
                        onTrimFromHere:
                            onTrimContinuation == null
                                ? null
                                : () => onTrimContinuation!(blackPointer!),
                        useFigurine: useFigurine,
                        pieceAssets: pieceAssets,
                      ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LadderChip extends StatefulWidget {
  const _LadderChip({
    required this.pointer,
    required this.san,
    required this.fen,
    required this.uci,
    required this.selected,
    required this.depth,
    required this.onTap,
    required this.nags,
    required this.annotation,
    required this.annotationComment,
    required this.commentText,
    required this.userHasQualityNag,
    required this.hasStoredQualityNag,
    required this.onSetUserQualityNag,
    required this.onToggleUserNag,
    required this.onClearNags,
    required this.onSetComment,
    required this.onPromoteVariation,
    required this.onDeleteVariation,
    required this.onTrimFromHere,
    required this.useFigurine,
    required this.pieceAssets,
    this.compact = false,
    this.clockText,
    this.clockSeconds,
    this.variationHead = false,
    this.mainlineDominant = false,
  });

  final ChessMovePointer pointer;
  final String san;
  final String fen;
  final String uci;
  final bool selected;
  final int depth;
  final VoidCallback onTap;
  final List<int> nags;
  final LichessMoveAnnotation? annotation;
  final String? annotationComment;
  final String? commentText;
  final bool userHasQualityNag;
  final bool hasStoredQualityNag;
  final void Function(int? nag)? onSetUserQualityNag;
  final void Function(int nag)? onToggleUserNag;
  final VoidCallback? onClearNags;
  final void Function(String? comment)? onSetComment;
  final VoidCallback? onPromoteVariation;
  final VoidCallback? onDeleteVariation;
  final VoidCallback? onTrimFromHere;
  final bool useFigurine;
  final PieceAssets? pieceAssets;
  final bool compact;

  /// True when this chip renders the first move of a variation — paints
  /// the SAN in cyan so it reads as a "blue clickable link" entry point
  /// (the dark-theme reference image asked for this).
  final bool variationHead;

  /// True for mainline (depth-0) chips in the inline layout — bumps SAN
  /// size and weight so the mainline visually dominates sub-variations,
  /// matching the reference hierarchy.
  final bool mainlineDominant;

  /// Compact `M:SS` from a `[%clk]` PGN extension, shown only when the move
  /// has no elapsed time. Null hides the clock pill.
  final String? clockText;

  /// Total seconds remaining at the clock annotation; used to colour
  /// the badge red when under 30s (time-pressure indicator).
  final int? clockSeconds;

  @override
  State<_LadderChip> createState() => _LadderChipState();
}

class _LadderChipState extends State<_LadderChip>
    with DeferredPointerStateMixin<_LadderChip> {
  bool _hovered = false;

  Future<void> _showContextMenu(BuildContext context, Offset globalPos) async {
    final canSetQuality = widget.onSetUserQualityNag != null;
    final canToggleNag = widget.onToggleUserNag != null;
    final canQualityAnnotate = canSetQuality || canToggleNag;
    final canComment = widget.onSetComment != null;
    final canPromote = widget.onPromoteVariation != null;
    final canDeleteVariation = widget.onDeleteVariation != null;
    final canTrim = widget.onTrimFromHere != null;
    final notationState =
        context.findAncestorStateOfType<_NotationLadderViewState>();
    final cutGame = notationState?.widget.game;
    final cutPointer = widget.pointer;
    final positionedEditor = notationState?.widget.onEditPositionedComment;
    final clearTextComments = notationState?.widget.onClearMoveTextComments;
    final fetchedComments = notationState?.widget.fetchedCommentText;
    final fetchedText =
        cutPointer.length != 1
            ? null
            : fetchedComments == null
            ? widget.annotationComment?.trim()
            : fetchedComments[cutPointer.single];
    final hasFetchedComment = fetchedText?.isNotEmpty == true;
    final editorText = hasFetchedComment ? fetchedText : widget.commentText;
    final commentActions = <DesktopContextMenuItem<Object>>[
      if (positionedEditor != null) ...[
        DesktopContextMenuItem<Object>(
          value: _LadderAction.editCommentBefore,
          icon: Icons.add_comment_outlined,
          label: 'Comment before move',
          shortcut: notationState?.widget.beforeMoveCommentShortcutLabel,
        ),
        DesktopContextMenuItem<Object>(
          value: _LadderAction.editComment,
          icon: Icons.add_comment_outlined,
          label: hasFetchedComment ? 'Edit comment' : 'Comment after move',
          shortcut: notationState?.widget.afterMoveCommentShortcutLabel,
        ),
      ] else if (canComment)
        DesktopContextMenuItem<Object>(
          value: _LadderAction.editComment,
          icon: Icons.add_comment_outlined,
          label:
              (editorText ?? '').trim().isEmpty
                  ? 'Add comment'
                  : 'Edit comment',
        ),
    ];
    final canCutPrevious =
        notationState?.widget.onCutPreviousMoves != null &&
        cutGame != null &&
        canCutBoardPreviousMoves(cutGame, cutPointer);
    final clearStoredQuality =
        notationState?.widget.onClearMoveQualityAnnotation;
    final canClearQuality =
        (widget.userHasQualityNag &&
            (canSetQuality || clearStoredQuality != null)) ||
        (clearStoredQuality != null &&
            (widget.hasStoredQualityNag ||
                widget.nags.any(_isMoveQualityNag) ||
                widget.annotation?.useClassificationIcon == true));
    final canAnnotate = canQualityAnnotate || canClearQuality;
    final canClearAllCommentary =
        notationState?.widget.onClearAllCommentary != null;
    final movesOnly = notationState?.widget.movesOnly ?? false;

    final selected = await showDesktopContextMenu<Object>(
      context: context,
      position: globalPos,
      width: 252,
      entries: [
        if (notationState?._hasCollapsibleVariations ?? false)
          DesktopContextMenuItem<Object>(
            value: _LadderAction.toggleAllVariations,
            icon:
                (notationState?._allVariationsManuallyCollapsed ?? false)
                    ? Icons.unfold_more_rounded
                    : Icons.unfold_less_rounded,
            label:
                (notationState?._allVariationsManuallyCollapsed ?? false)
                    ? 'Unfold all'
                    : 'Fold all',
          ),
        if (NotationExportScope.allowsPgnCopy(context))
          const DesktopContextMenuItem<Object>(
            value: _LadderAction.copyPgn,
            icon: Icons.copy_all_rounded,
            label: 'Copy PGN',
          ),
        const DesktopContextMenuItem<Object>(
          value: _LadderAction.copyFen,
          icon: Icons.format_quote_rounded,
          label: 'Copy FEN',
        ),
        if (canTrim ||
            canCutPrevious ||
            canDeleteVariation ||
            canComment ||
            canAnnotate ||
            canClearAllCommentary) ...[
          const DesktopContextMenuDivider<Object>(),
          DesktopContextSubmenu<Object>(
            icon: Icons.delete_outline_rounded,
            label: 'Delete',
            destructive: true,
            entries: [
              DesktopContextMenuItem<Object>(
                value: _LadderAction.deleteVariation,
                icon: Icons.account_tree_outlined,
                label: 'Delete Variation',
                shortcut: movesOnly ? null : 'Ctrl+Y',
                enabled: canDeleteVariation,
                destructive: true,
              ),
              DesktopContextMenuItem<Object>(
                value: _LadderAction.deleteRemainingMoves,
                icon: Icons.content_cut_rounded,
                label: 'Delete Remaining Moves',
                shortcut: movesOnly ? null : ']',
                enabled: canTrim,
                destructive: true,
              ),
              if (!movesOnly) ...[
                DesktopContextMenuItem<Object>(
                  value: _LadderAction.deletePreviousMoves,
                  icon: Icons.keyboard_tab_rounded,
                  label: 'Delete Previous Moves',
                  shortcut: notationState?.widget.cutPreviousMovesShortcutLabel,
                  enabled: canCutPrevious,
                  destructive: true,
                ),
                const DesktopContextMenuDivider<Object>(),
                DesktopContextMenuItem<Object>(
                  value: _LadderAction.deleteAllCommentary,
                  icon: Icons.comments_disabled_outlined,
                  label: 'Delete All Commentary',
                  shortcut: 'Shift+Ctrl+Y',
                  enabled: canClearAllCommentary || canComment || canAnnotate,
                  destructive: true,
                ),
                DesktopContextMenuItem<Object>(
                  value: _LadderAction.deleteTextCommentary,
                  icon: Icons.subject_rounded,
                  label: 'Delete Text Commentary',
                  enabled: canComment || clearTextComments != null,
                  destructive: true,
                ),
              ],
            ],
          ),
        ],
        if (canPromote) ...[
          const DesktopContextMenuDivider<Object>(),
          const DesktopContextMenuItem<Object>(
            value: _LadderAction.promote,
            icon: Icons.arrow_upward_rounded,
            label: 'Promote to mainline',
          ),
        ],
        if (canAnnotate || commentActions.isNotEmpty) ...[
          const DesktopContextMenuDivider<Object>(),
          ...commentActions,
          if (notationState?._annotationsItemTurnsOffRawPgn ?? false)
            DesktopContextMenuItem<Object>(
              value: _LadderAction.toggleAllAnnotations,
              icon: Icons.data_object_rounded,
              label: 'Turn Off Raw PGN',
              shortcut: notationState?.widget.rawPgnModeShortcutLabel,
            )
          else
            DesktopContextMenuItem<Object>(
              value: _LadderAction.toggleAllAnnotations,
              icon:
                  (notationState?._effectiveAnnotationsHidden ?? false)
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
              label:
                  (notationState?._effectiveAnnotationsHidden ?? false)
                      ? 'Show All Annotations'
                      : 'Hide All Annotations',
            ),
          if (canQualityAnnotate)
            _ladderNagPaletteEntry(
              activeNags: widget.nags.toSet(),
              canQualityAnnotate: canQualityAnnotate,
              canToggleNag: canToggleNag,
            ),
          if (canClearQuality)
            const DesktopContextMenuItem<Object>(
              value: _LadderAction.clearAnnotation,
              icon: Icons.clear_rounded,
              label: 'Clear move symbol',
            ),
        ],
      ],
    );

    if (selected == null) return;
    if (!mounted) return;
    if (selected is _LadderNagAction) {
      if (selected.kind == _LadderNagKind.quality &&
          widget.onSetUserQualityNag != null) {
        widget.onSetUserQualityNag?.call(selected.nag);
      } else {
        widget.onToggleUserNag?.call(selected.nag);
      }
      return;
    }
    if (selected is! _LadderAction) return;

    switch (selected) {
      case _LadderAction.toggleAllVariations:
        notationState?._toggleAllVariationsFromMenu();
      case _LadderAction.copyPgn:
        if (!context.mounted || !NotationExportScope.allowsPgnCopy(context)) {
          return;
        }
        await notationState?._copyPgnToClipboard();
      case _LadderAction.copyFen:
        if (widget.fen.isNotEmpty) {
          await Clipboard.setData(ClipboardData(text: widget.fen));
        }
      case _LadderAction.deleteRemainingMoves:
        widget.onTrimFromHere?.call();
      case _LadderAction.promote:
        widget.onPromoteVariation?.call();
      case _LadderAction.deleteVariation:
        widget.onDeleteVariation?.call();
      case _LadderAction.deleteAllCommentary:
        final clearAll = notationState?.widget.onClearAllCommentary;
        if (clearAll != null) {
          clearAll();
        } else {
          widget.onSetComment?.call(null);
          widget.onClearNags?.call();
        }
      case _LadderAction.deleteTextCommentary:
        if (clearTextComments == null) {
          widget.onSetComment?.call(null);
        } else if (identical(notationState?.widget.game, cutGame)) {
          clearTextComments(cutPointer);
        }
      case _LadderAction.clearAnnotation:
        if (!identical(notationState?.widget.game, cutGame)) return;
        if (clearStoredQuality != null) {
          clearStoredQuality(cutPointer);
        } else {
          widget.onSetUserQualityNag?.call(null);
        }
      case _LadderAction.toggleAllAnnotations:
        notationState?._toggleAllAnnotationsFromMenu();
      case _LadderAction.editCommentBefore:
      case _LadderAction.editComment:
        if (!context.mounted ||
            !identical(notationState?.widget.game, cutGame)) {
          return;
        }
        if (positionedEditor != null) {
          await positionedEditor(
            cutPointer,
            selected == _LadderAction.editCommentBefore,
          );
          return;
        }
        final textMayLeave = NotationExportScope.textMayLeave(context);
        final next = await showMoveCommentEditor(
          context,
          initialComment: moveCommentEditorSeed(
            editorText,
            textMayLeave: textMayLeave,
          ),
        );
        if (mounted &&
            next != null &&
            identical(notationState?.widget.game, cutGame)) {
          // Empty over a comment the reader was not shown keeps it.
          if (!textMayLeave &&
              next.trim().isEmpty &&
              (editorText ?? '').trim().isNotEmpty) {
            return;
          }
          widget.onSetComment?.call(next.trim().isEmpty ? null : next.trim());
        }
      case _LadderAction.deletePreviousMoves:
        // The originating tree may have changed while the menu was open.
        if (canCutPrevious && identical(notationState?.widget.game, cutGame)) {
          notationState?.widget.onCutPreviousMoves?.call(cutPointer);
        }
    }
  }

  List<NagDisplay> _resolvedNags() {
    final out = <NagDisplay>[];
    final seen = <int>{};
    for (final code in widget.nags) {
      if (!seen.add(code)) continue;
      if (isChesseverClassificationNag(code)) continue;
      final d = getNagDisplay(code);
      if (d != null) out.add(d);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final isVariation = widget.depth > 0;
    final positionKey = _notationFenPositionKey(widget.fen);
    final markers = _NotationPositionMarkers.forMove(
      context,
      widget.pointer,
      positionKey,
    );
    final phone = markers?.phone ?? false;
    final timing = phone ? null : markers?.timings.at(widget.pointer);
    final ladder = !widget.compact && !phone;
    final spacing = _LadderSpacing.of(context);
    final elapsedLabel = ladder ? timing?.columnLabel : timing?.label;
    final fg =
        widget.selected
            ? context.chessColors.background
            : (isVariation
                ? context.chessColors.secondary
                : context.chessColors.foreground);
    final bg =
        widget.selected
            ? (ladder ? _notationAccent(context) : _notationLink(context))
            : (_hovered ? context.chessColors.hover : Colors.transparent);
    final annotationsHidden =
        context
            .findAncestorStateOfType<_NotationLadderViewState>()
            ?._effectiveAnnotationsHidden ??
        false;
    final nags = annotationsHidden ? const <NagDisplay>[] : _resolvedNags();
    final classificationType =
        annotationsHidden
            ? null
            : annotationTypeFromClassificationNags(widget.nags) ??
                annotationTypeFromQualityNags(widget.nags);
    final firstQualityNag = nags.cast<NagDisplay?>().firstWhere(
      (d) => d?.isQuality == true,
      orElse: () => null,
    );
    final reportBadgeVisible =
        !annotationsHidden &&
        !widget.userHasQualityNag &&
        widget.annotation?.useClassificationIcon == true;
    final manualQualityBadge =
        classificationType == null &&
                !reportBadgeVisible &&
                firstQualityNag != null &&
                manualQualityIconAsset(firstQualityNag.symbol) != null
            ? firstQualityNag
            : null;
    final hasClassificationBadge =
        classificationType != null ||
        reportBadgeVisible ||
        manualQualityBadge != null;
    final sanColor =
        widget.selected
            ? context.chessColors.background
            : widget.variationHead
            ? _notationLink(context)
            : (firstQualityNag?.color ?? fg);

    // Typography hierarchy: mainline = upright bold and visually dominant,
    // depth-1 = upright medium-weight, depth-2+ = italic, slightly smaller.
    final isDeepVariation = widget.depth >= 2;
    final double sanFontSize;
    if (phone) {
      sanFontSize =
          isDeepVariation
              ? 12
              : isVariation
              ? 12.5
              : 13;
    } else if (widget.compact) {
      if (widget.mainlineDominant) {
        sanFontSize = 13.5;
      } else if (isDeepVariation) {
        sanFontSize = 11.5;
      } else {
        sanFontSize = 12.0;
      }
    } else {
      sanFontSize = isDeepVariation ? 11.5 : (isVariation ? 12.0 : 14.0);
    }
    final FontWeight sanWeight;
    if (widget.selected) {
      sanWeight = FontWeight.w800;
    } else if ((phone || ladder) && !isVariation) {
      sanWeight = FontWeight.w700;
    } else if (widget.mainlineDominant) {
      sanWeight = FontWeight.w800;
    } else if (widget.variationHead) {
      sanWeight = FontWeight.w700;
    } else if (isDeepVariation) {
      sanWeight = FontWeight.w500;
    } else {
      sanWeight = FontWeight.w600;
    }

    final sanText = RichText(
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      text: TextSpan(
        children: _sanSpans(
          widget.san,
          style: TextStyle(
            color: sanColor,
            // RichText inherits nothing; without this the moves fall back to
            // the engine font (Roboto on the web) beside the app's own.
            fontFamily: DefaultTextStyle.of(context).style.fontFamily,
            fontSize: sanFontSize,
            fontWeight: sanWeight,
            fontStyle: isDeepVariation ? FontStyle.italic : FontStyle.normal,
            // Variation entry moves carry a cyan underline so the eye
            // groups them as the "clickable branch link" — same color cue
            // the dark-theme database reference uses to bind every new
            // sub-line to its expand affordance.
            decoration:
                widget.variationHead && !widget.selected
                    ? TextDecoration.underline
                    : TextDecoration.none,
            decorationColor: _notationLink(context).withValues(alpha: 0.85),
            decorationThickness: 1.4,
          ),
          useFigurine: widget.useFigurine,
          pieceAssets: widget.pieceAssets,
          pieceSize: widget.compact ? 13 : 14,
        ),
      ),
    );

    final hasPositionArrows =
        markers?.positionArrowKeys.contains(positionKey) ?? false;
    final inRepertoire = markers?.repertoireKeys.contains(positionKey) ?? false;
    final transpositionPointers = markers?.transpositions[positionKey];
    final transpositionTarget = _nextTranspositionPointer(
      transpositionPointers,
      widget.pointer,
    );
    final transpositionCount = transpositionPointers?.length ?? 0;

    // Timing is presentation-only; stored remaining clocks stay unchanged.
    // Do not switch units halfway through a game when bonus timing is unclear.
    final clockText =
        !phone && elapsedLabel == null && timing?.isPeriodTransition != true
            ? widget.clockText
            : null;
    final children = <Widget>[
      sanText,
      if (classificationType != null) ...[
        const SizedBox(width: 4),
        _NotationClassificationIcon(
          annotation: LichessMoveAnnotation(
            type: classificationType,
            comment: '',
            useClassificationIcon: true,
          ),
        ),
      ] else if (reportBadgeVisible) ...[
        const SizedBox(width: 4),
        _NotationClassificationIcon(annotation: widget.annotation!),
      ] else if (manualQualityBadge != null) ...[
        const SizedBox(width: 4),
        _NotationClassificationIcon.manual(manualQualityBadge),
      ],
      if (hasPositionArrows) ...[
        const SizedBox(width: 4),
        _BoardMarksBadge(selected: widget.selected),
      ],
      if (transpositionTarget != null) ...[
        const SizedBox(width: 4),
        _TranspositionBadge(
          selected: widget.selected,
          count: transpositionCount,
          onTap: () => markers?.onJump(transpositionTarget),
        ),
      ],
      // Portable quality NAGs remain stored and still supply SAN styling/menu
      // state, but the visible classification badge already conveys them.
      for (final d in nags.where(
        (d) => !hasClassificationBadge || !d.isQuality,
      )) ...[
        const SizedBox(width: 3),
        DesktopTooltip(
          message: d.description ?? d.symbol,
          child: Text(
            d.symbol,
            style: TextStyle(
              color: widget.selected ? context.chessColors.background : d.color,
              fontSize: d.isQuality ? 13 : 12,
              fontWeight: d.isQuality ? FontWeight.w800 : FontWeight.w600,
              height: 1.0,
              letterSpacing: -0.2,
            ),
          ),
        ),
      ],
    ];
    final time =
        elapsedLabel != null
            ? _ElapsedTimeBadge(
              text: elapsedLabel,
              selected: widget.selected,
              tooltip: timing!.tooltip,
              column: ladder,
            )
            : clockText != null
            ? _ClockBadge(
              text: clockText,
              selected: widget.selected,
              totalSeconds: widget.clockSeconds,
              column: ladder,
            )
            : null;
    // A long SAN or multiple annotations can compete with the clock in
    // narrow panels. Scale that group only when it cannot fit the column.
    final contents =
        widget.compact
            ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ...children,
                if (time != null) ...[const SizedBox(width: 6), time],
              ],
            )
            : Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ...children,
                          if (inRepertoire) ...[
                            const SizedBox(width: 5),
                            _RepertoireMark(selected: widget.selected),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (time != null) ...[
                  const SizedBox(width: 4),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: spacing.narrow || isVariation ? 46 : 72,
                    ),
                    child: FittedBox(fit: BoxFit.scaleDown, child: time),
                  ),
                ],
              ],
            );

    Widget chip = ClickCursor(
      child: MouseRegion(
        onEnter: (_) {
          if (!scrollHoverSuppressed && !_hovered) {
            setStateAfterPointerEvent(() => _hovered = true);
          }
        },
        onHover: (_) {
          if (!scrollHoverSuppressed && !_hovered) {
            setStateAfterPointerEvent(() => _hovered = true);
          }
        },
        onExit: (_) {
          if (_hovered) setStateAfterPointerEvent(() => _hovered = false);
        },
        child: GestureDetector(
          onTap: widget.onTap,
          onLongPressStart:
              phone
                  ? (details) =>
                      _showContextMenu(context, details.globalPosition)
                  : null,
          onSecondaryTapUp:
              (details) => _showContextMenu(context, details.globalPosition),
          behavior: HitTestBehavior.opaque,
          child: Container(
            height:
                phone
                    ? 26
                    : isVariation
                    ? 22
                    : ladder
                    ? 26
                    : 24,
            padding: EdgeInsets.symmetric(
              horizontal: widget.compact || isVariation ? 6 : spacing.inset,
            ),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(4),
            ),
            child: contents,
          ),
        ),
      ),
    );

    // In running text the mark sits in the chip's own corner, so adding or
    // removing one never moves the moves after it.
    if (inRepertoire && widget.compact) {
      // Larger on a phone, reaching into the space over the move, except in
      // the highlight, whose edge would cut it.
      final larger = phone && !widget.selected;
      chip = Stack(
        clipBehavior: Clip.none,
        children: [
          chip,
          Positioned(
            top: larger ? -2 : 0,
            right: larger ? -1 : 0,
            child: IgnorePointer(
              child: _RepertoireMark(
                selected: widget.selected,
                size: larger ? 11 : 9,
              ),
            ),
          ),
        ],
      );
    }

    // One Tab stop follows the selected move. Arrow keys can then continue
    // from there without tabbing through every half-move in a long game.
    if (!phone && widget.selected) {
      chip = DesktopGestureFocus(
        onActivate: widget.onTap,
        selected: true,
        child: chip,
      );
    }

    // Main notation hover must stay passive: do not preview or jump the
    // board until the user explicitly clicks a move. Engine PVs own their
    // fixed preview board separately in the analysis panel.
    final comment = annotationsHidden ? null : widget.annotationComment;
    if (comment != null && comment.trim().isNotEmpty) {
      return DesktopTooltip(message: comment, child: chip);
    }
    // On a phone the long press opens the move menu.
    if (inRepertoire && !phone) {
      return DesktopTooltip(message: 'In Repertoire', child: chip);
    }
    return chip;
  }
}

class _NotationClassificationIcon extends StatelessWidget {
  const _NotationClassificationIcon({required this.annotation}) : manual = null;
  const _NotationClassificationIcon.manual(this.manual) : annotation = null;

  final LichessMoveAnnotation? annotation;
  final NagDisplay? manual;

  @override
  Widget build(BuildContext context) {
    final type = annotation?.type;
    if (type == LichessMoveAnnotationType.bookMove) {
      return DesktopTooltip(
        message: _annotationLabel(type!),
        child: const Icon(
          Icons.menu_book_rounded,
          size: 13,
          color: Color(0xFFADA78F),
        ),
      );
    }
    // A selected badge suppresses the portable NAG text in the chip. Keep that
    // mark readable while browser assets load, and if fetching/decoding fails.
    // The successful SVG path (including native Desktop) stays unchanged.
    final fallbackGlyph =
        manual?.symbol ??
        switch (type!) {
          LichessMoveAnnotationType.brilliant => '!!',
          LichessMoveAnnotationType.goodMove ||
          LichessMoveAnnotationType.bestMove => '!',
          LichessMoveAnnotationType.inaccuracy => '?!',
          LichessMoveAnnotationType.mistake => '?',
          LichessMoveAnnotationType.blunder ||
          LichessMoveAnnotationType.missedWin => '??',
          LichessMoveAnnotationType.forced => '□',
          LichessMoveAnnotationType.bookMove => null,
        };
    // Keep the failure mark high-contrast on the dark notation surface; the
    // normal good-move navy is intended for a badge, not tiny bare text.
    Widget fallback(BuildContext context) => Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child:
            fallbackGlyph == null
                ? Icon(
                  Icons.menu_book,
                  size: 16,
                  color: context.chessColors.foreground,
                )
                : Text(
                  fallbackGlyph,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    height: 1,
                  ),
                ),
      ),
    );
    // Badge SVG already carries its own coloured disc — render bare, no circle.
    return DesktopTooltip(
      message:
          type == null
              ? manualQualityIconLabel(manual!.symbol)
              : _annotationLabel(type),
      child: SizedBox(
        width: 17,
        height: 17,
        child: SvgPicture.asset(
          type == null
              ? manualQualityIconAsset(manual!.symbol)!
              : moveAnnotationIconAsset(type),
          fit: BoxFit.contain,
          placeholderBuilder: fallback,
          errorBuilder: (context, error, stackTrace) => fallback(context),
        ),
      ),
    );
  }
}

String _annotationLabel(LichessMoveAnnotationType type) => switch (type) {
  LichessMoveAnnotationType.brilliant => 'Brilliant',
  LichessMoveAnnotationType.goodMove => 'Good Move',
  LichessMoveAnnotationType.bestMove => 'Best move',
  LichessMoveAnnotationType.forced => 'Forced',
  LichessMoveAnnotationType.inaccuracy => 'Inaccuracy',
  LichessMoveAnnotationType.mistake => 'Mistake',
  LichessMoveAnnotationType.blunder => 'Blunder',
  LichessMoveAnnotationType.missedWin => 'Missed Win',
  LichessMoveAnnotationType.bookMove => 'Book move',
};

class _BoardMarksBadge extends StatelessWidget {
  const _BoardMarksBadge({required this.selected});

  static const _colors = <Color>[
    Color(0xFF4EA1FF),
    Color(0xFF6AD66F),
    Color(0xFFFFD166),
    Color(0xFFFF9F43),
  ];

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final borderColor =
        selected ? context.chessColors.background : _notationLink(context);
    return DesktopTooltip(
      message: 'Board marks saved for this position',
      child: Container(
        key: const ValueKey('board-marks-badge'),
        width: 14,
        height: 14,
        padding: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(
          color:
              selected
                  ? context.chessColors.background.withValues(alpha: 0.10)
                  : _notationLink(context).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: borderColor.withValues(alpha: 0.70)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var row = 0; row < 2; row++) ...[
              if (row > 0) const SizedBox(height: 1),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var col = 0; col < 2; col++) ...[
                    if (col > 0) const SizedBox(width: 1),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color:
                            selected
                                ? context.chessColors.background.withValues(
                                  alpha: 0.78,
                                )
                                : _colors[row * 2 + col],
                        borderRadius: BorderRadius.circular(1),
                      ),
                      child: const SizedBox(width: 4, height: 4),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The position after this move is saved in the Repertoire.
class _RepertoireMark extends StatelessWidget {
  const _RepertoireMark({required this.selected, this.size = 11});

  final bool selected;
  final double size;

  @override
  Widget build(BuildContext context) => Icon(
    DesktopNavIcons.repertoireMark,
    size: size,
    color: selected ? context.chessColors.background : _notationLink(context),
    semanticLabel: 'In Repertoire',
  );
}

class _TranspositionBadge extends StatelessWidget {
  const _TranspositionBadge({
    required this.selected,
    required this.count,
    required this.onTap,
  });

  final bool selected;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color =
        selected
            ? context.chessColors.background
            : context.chessColors.isLight
            ? const Color(0xFF643AA3)
            : const Color(0xFFB38CFF);
    return DesktopTooltip(
      message:
          count > 2
              ? 'Transposition: $count occurrences. Click to cycle.'
              : 'Transposition: jump to other occurrence',
      child: ClickCursor(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: color.withValues(alpha: selected ? 0.10 : 0.14),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: color.withValues(alpha: 0.55)),
            ),
            child: Text(
              'Tr',
              style: TextStyle(
                color: color,
                fontSize: 9.5,
                height: 1.0,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _LadderAction {
  toggleAllVariations,
  copyPgn,
  copyFen,
  promote,
  deleteVariation,
  deleteRemainingMoves,
  deletePreviousMoves,
  deleteAllCommentary,
  deleteTextCommentary,
  clearAnnotation,
  toggleAllAnnotations,
  editComment,
  editCommentBefore,
}

enum _LadderNagKind { quality, evaluation, idea }

class _LadderNagAction {
  const _LadderNagAction(this.kind, this.nag);

  final _LadderNagKind kind;
  final int nag;
}

Future<String?> showMoveCommentEditor(
  BuildContext context, {
  required String initialComment,
  String title = 'Move comment',
}) {
  return showDesktopModal<String>(
    context,
    title: title,
    maxWidth: 520,
    builder: (_) => _MoveCommentEditor(initialComment: initialComment),
  );
}

class _MoveCommentEditor extends StatefulWidget {
  const _MoveCommentEditor({required this.initialComment});

  final String initialComment;

  @override
  State<_MoveCommentEditor> createState() => _MoveCommentEditorState();
}

class _MoveCommentEditorState extends State<_MoveCommentEditor> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialComment);
    _focusNode = FocusNode();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusNode.requestFocus();
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _controller.text.length,
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text);
  void _clear() => Navigator.of(context).pop('');
  void _cancel() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    return FTheme(
      data: context.chessColors.forui,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Comment',
              style: TextStyle(
                color: context.chessColors.muted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 8),
            CommentarySymbolShortcuts(
              controller: _controller,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: context.chessColors.hover,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.chessColors.divider),
                ),
                child: TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  minLines: 4,
                  maxLines: 8,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 13,
                    height: 1.35,
                  ),
                  cursorColor: _notationLink(context),
                  decoration: InputDecoration(
                    hintText: 'Add a note for this move',
                    hintStyle: TextStyle(
                      color: context.chessColors.muted,
                      fontSize: 13,
                    ),
                    border: InputBorder.none,
                    counterText: '',
                    contentPadding: EdgeInsets.symmetric(vertical: 10),
                  ),
                  onSubmitted: (_) => _submit(),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                if (widget.initialComment.trim().isNotEmpty)
                  DesktopDialogButton(label: 'Clear', onPress: _clear),
                const Spacer(),
                DesktopDialogButton(label: 'Cancel', onPress: _cancel),
                const SizedBox(width: 8),
                DesktopDialogButton(
                  label: 'Save',
                  tone: DesktopDialogButtonTone.primary,
                  onPress: _submit,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Tiny `M:SS` pill rendered to the right of a move chip when the PGN
/// supplied a `[%clk]` extension but no elapsed time. Inverts color when the
/// chip is selected so it stays readable on the cyan active background. Goes
/// red under 30s remaining as a time-pressure cue chess masters scan for.
class _ClockBadge extends StatelessWidget {
  const _ClockBadge({
    required this.column,
    required this.text,
    required this.selected,
    this.totalSeconds,
  });

  final String text;
  final bool selected;
  final int? totalSeconds;
  final bool column;

  @override
  Widget build(BuildContext context) {
    final lowOnTime = totalSeconds != null && totalSeconds! < 30;
    final Color fg;
    if (selected) {
      fg =
          (context.chessColors.isLight
              ? kWhiteColor
              : context.chessColors.background.withValues(alpha: 0.85));
    } else if (lowOnTime) {
      fg = context.chessColors.error;
    } else {
      fg = _notationMuted(context);
    }
    return Text(
      text,
      style: TextStyle(
        color: fg,
        fontSize: column ? 12 : 10,
        fontWeight: lowOnTime ? FontWeight.w700 : FontWeight.w500,
        height: 1.0,
        letterSpacing: -0.2,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// Neutral elapsed label: a quick move must never look like a low clock.
class _ElapsedTimeBadge extends StatelessWidget {
  const _ElapsedTimeBadge({
    required this.column,
    required this.text,
    required this.selected,
    required this.tooltip,
  });

  final String text;
  final bool selected;
  final String tooltip;
  final bool column;

  @override
  Widget build(BuildContext context) {
    return DesktopTooltip(
      message: tooltip,
      child: Text(
        text,
        style: TextStyle(
          color:
              selected
                  ? (context.chessColors.isLight
                      ? kWhiteColor
                      : context.chessColors.background.withValues(alpha: 0.85))
                  : _notationMuted(context),
          fontSize: column ? 12 : 10,
          fontWeight: FontWeight.w500,
          height: 1.0,
          letterSpacing: -0.2,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// A passive occupant of the next half-move. Only this leaf follows the clock,
/// so the notation tree and the move order stay untouched on every tick.
class _ThinkingSlot extends HookConsumerWidget {
  const _ThinkingSlot({
    required super.key,
    required this.gameId,
    required this.source,
    required this.lastMove,
    required this.ply,
    required this.inline,
    required this.followLive,
  });

  final String gameId;
  final GamesTourModel? source;
  final ChessMove lastMove;
  final int ply;
  final bool inline;
  final bool followLive;

  int? _elapsed(WidgetRef ref) {
    final game = ref.watch(baseGameProvider(gameId)) ?? source;
    if (game == null ||
        game.gameId != gameId ||
        !game.gameStatus.isOngoing ||
        !game.hasStarted) {
      return null;
    }
    // A position packet can arrive before its notation, or vice versa.
    // Never reuse a previous turn's elapsed time in the new move's slot.
    if (game.lastMove != lastMove.uci &&
        game.lastMove != lastMove.san &&
        _notationFenPositionKey(game.fen ?? '') !=
            _notationFenPositionKey(lastMove.fen)) {
      return null;
    }
    final movedAt = game.lastMoveTime;
    final available =
        ply.isEven ? game.whiteClockSeconds : game.blackClockSeconds;
    if (available == null ||
        available <= 0 ||
        movedAt == null ||
        game.gameDay?.isAtSameMomentAs(movedAt) == true ||
        game.dateStart?.isAtSameMomentAs(movedAt) == true) {
      return null;
    }
    final now = ref.watch(dateTimeProvider.select((tick) => tick.valueOrNull));
    if (now == null) return null;
    final elapsed = now.difference(movedAt);
    if (elapsed.inSeconds < 10 ||
        elapsed.inSeconds >= available ||
        elapsed > const Duration(hours: 2)) {
      return null;
    }
    return elapsed.inSeconds;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final elapsed = TickerMode.valuesOf(context).enabled ? _elapsed(ref) : null;
    final duration =
        elapsed == null
            ? null
            : elapsed < 60
            ? '${elapsed}s'
            : '${elapsed ~/ 60}m ${(elapsed % 60).toString().padLeft(2, '0')}s';
    final viewport =
        !followLive || CompactBoardWorkspace.usesPageScrollOf(context)
            ? null
            : Scrollable.maybeOf(context)?.position;
    useEffect(() {
      if (duration == null || viewport == null) return null;
      // A new white row or a wrapped inline move can be just below the
      // viewport. Follow only on reveal or if extra digits wrap the chip,
      // without pulling a reader back from earlier rows.
      final scrolling = viewport.isScrollingNotifier;
      var cancelled = false;
      void revealWhenSettled() {
        if (cancelled || !context.mounted) return;
        // The initial scroll to the last played move may already be headed
        // to the old bottom when the first clock snapshot arrives.
        if (scrolling.value) {
          scrolling.addListener(revealWhenSettled);
          return;
        }
        scrolling.removeListener(revealWhenSettled);
        // Finish the scroll activity before adjusting its final offset.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (cancelled ||
              !context.mounted ||
              !viewport.hasContentDimensions ||
              viewport.extentAfter > 36 ||
              scrolling.value) {
            return;
          }
          viewport.ensureVisible(
            context.findRenderObject()!,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          );
        });
        WidgetsBinding.instance.ensureVisualUpdate();
      }

      WidgetsBinding.instance.addPostFrameCallback((_) => revealWhenSettled());
      return () {
        cancelled = true;
        scrolling.removeListener(revealWhenSettled);
      };
    }, [viewport, inline ? duration?.length : duration != null]);
    if (duration == null) return const SizedBox.shrink();

    final spacing = _LadderSpacing.of(context);
    final label = Text(
      'Thinking…',
      maxLines: 1,
      style: TextStyle(
        color: context.chessColors.secondary,
        fontSize: inline ? 11 : 12,
        fontStyle: FontStyle.italic,
        fontWeight: FontWeight.w500,
      ),
    );
    final time = Text(
      duration,
      style: TextStyle(
        color: _notationAccent(context),
        fontSize: inline ? 11 : 12,
        fontWeight: FontWeight.w600,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final cell = Container(
      key: const Key('notation-live-thinking'),
      height: inline ? 24 : 26,
      padding: EdgeInsets.symmetric(horizontal: inline ? 6 : spacing.inset),
      decoration: BoxDecoration(
        color: _notationAccent(context).withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: inline ? MainAxisSize.min : MainAxisSize.max,
        children: [
          if (inline)
            label
          else
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: label,
              ),
            ),
          const SizedBox(width: 6),
          if (inline)
            time
          else
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: spacing.narrow ? 46 : 72),
              child: FittedBox(fit: BoxFit.scaleDown, child: time),
            ),
        ],
      ),
    );
    final number = Text(
      '${(ply ~/ 2) + 1}.',
      textAlign: TextAlign.center,
      style: TextStyle(
        color: _notationMuted(context),
        fontSize: 12,
        fontWeight: FontWeight.w500,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
    if (inline) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (ply.isEven) ...[number, const SizedBox(width: 2)],
            cell,
          ],
        ),
      );
    }
    if (ply.isOdd) return cell;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: spacing.margin, vertical: 1),
      child: Row(
        children: [
          SizedBox(width: spacing.numberWidth, child: number),
          Expanded(child: cell),
          _LadderSpacing.gap,
          const Spacer(),
        ],
      ),
    );
  }
}

/// Result text shared by the inline and ladder notation layouts.
TextStyle _resultTextStyle(BuildContext context, String result) => TextStyle(
  color: _resultChipTint(context, result),
  fontSize: 13,
  fontWeight: FontWeight.w700,
  fontStyle: FontStyle.normal,
  letterSpacing: 0.4,
  height: 1.32,
  fontFeatures: const [FontFeature.tabularFigures()],
);

/// Result written in a ladder half-move slot, aligned with the SAN chips.
class _LadderResultText extends StatelessWidget {
  const _LadderResultText({required this.result});

  final String result;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: _LadderSpacing.of(context).inset,
        vertical: 2,
      ),
      child: Text(result, style: _resultTextStyle(context, result)),
    );
  }
}

/// Ladder row holding only the result, in the white column, used when black
/// made the last move. Mirrors `_PairRow` padding so the column lines up.
class _LadderResultLine extends StatelessWidget {
  const _LadderResultLine({required this.result});

  final String result;

  @override
  Widget build(BuildContext context) {
    final spacing = _LadderSpacing.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: spacing.margin, vertical: 1),
      child: Row(
        children: [
          SizedBox(width: spacing.numberWidth),
          Expanded(child: _LadderResultText(result: result)),
          _LadderSpacing.gap,
          const Spacer(),
        ],
      ),
    );
  }
}

/// The moves, then [footer] right under them in the same scroll.
class _WithNotationFooter extends StatelessWidget {
  const _WithNotationFooter({required this.footer, required this.child});

  final Widget? footer;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final footer = this.footer;
    if (footer == null) return child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [child, footer],
    );
  }
}

class _EmptyLadderHint extends StatelessWidget {
  const _EmptyLadderHint();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          'No move played yet.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: context.chessColors.muted.withValues(alpha: 0.78),
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

ChessMovePointer? _activeVariationHead(ChessMovePointer pointer) {
  if (pointer.length < 3) return null;
  for (var i = pointer.length - 2; i >= 1; i--) {
    if (i.isOdd) {
      return <int>[...pointer.sublist(0, i + 1), 0];
    }
  }
  return null;
}

bool _pointersEqual(ChessMovePointer a, ChessMovePointer b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

int _startingPlyFromFen(String fen) {
  final parts = fen.split(' ');
  if (parts.length < 6) return 0;
  final turn = parts[1];
  final fullmove = int.tryParse(parts[5]) ?? 1;
  final base = (fullmove - 1) * 2;
  return turn == 'w' ? base : base + 1;
}

int _variationStartPly({
  required ChessMove parentMove,
  required int parentPly,
  required ChessLine variationLine,
}) {
  if (variationLine.isEmpty) return parentPly + 1;
  return variationLine.first.turn == parentMove.turn
      ? parentPly
      : parentPly + 1;
}

/// Muted sage green for prose-style commentary. Picked to read on the
/// kBlack2Color notation background without competing with cyan accents
/// or the bright-white mainline — the "readable on dark mode" green the
/// design brief asked for.
const Color kCommentaryGreen = Color(0xFF95CFAA);
const Color kCommentaryGreenDim = Color(0xFF7CB492);

/// Default-collapse decision shared by the ladder _LineBlock and the
/// inline _InlineNotationBlock. Keeps both layouts in lockstep so the
/// global Collapse / Expand-all toggles produce identical structure.
bool _shouldCollapseByDefaultInline({
  required int depth,
  required int moveCount,
  required int autoCollapseDepth,
  required int autoCollapseMoveThreshold,
}) {
  if (depth >= autoCollapseDepth) return true;
  if (moveCount >= autoCollapseMoveThreshold) return true;
  return false;
}

/// Base hue per variation depth at full opacity. Callers pick alpha for
/// rail (0.9), label (1.0), or background tint (0.07).
Color _depthBaseColor(BuildContext context, int depth) {
  if (context.chessColors.isLight) {
    return switch (depth) {
      1 => context.chessColors.active,
      2 => const Color(0xFF902080),
      3 => context.chessColors.highlight,
      4 => context.chessColors.positive,
      5 => const Color(0xFFA22962),
      6 => const Color(0xFF643AA3),
      _ => context.chessColors.secondary,
    };
  }
  switch (depth) {
    case 1:
      return _notationLink(context); // cyan
    case 2:
      return const Color(0xFFEA45D8); // magenta
    case 3:
      return const Color(0xFFFABE46); // amber
    case 4:
      return const Color(0xFF45C86E); // green
    case 5:
      return const Color(0xFFF39FD5); // pink
    case 6:
      return const Color(0xFF9D7BFF); // violet
    default:
      return const Color(0xFFB8C4D0); // slate
  }
}

/// Subtle depth-tinted background used to visually bind every row inside a
/// variation block. Alpha is intentionally tiny — the eye reads "this
/// paragraph cluster belongs together" without the box dominating the page.
Color _depthBgColor(BuildContext context, int depth) =>
    _depthBaseColor(context, depth).withValues(alpha: 0.045);

/// Branch label A/B/C... per variation index. Lowercase after 26, numeric
/// after 52 — keeps a single short token even in absurd trees.
String _branchLabel(int variationIndex) {
  if (variationIndex < 26) {
    return String.fromCharCode(65 + variationIndex);
  }
  if (variationIndex < 52) {
    return String.fromCharCode(97 + (variationIndex - 26));
  }
  return '${variationIndex - 51}';
}

// Elapsed-time formatting lives in notation_move_timing.dart.

/// Compact clock display from `[%clk H:MM:SS]`: drops leading zero hour,
/// shows `M:SS` under a minute. Returns null when input is null/empty.
String? _formatClockChip(String? clockTime) {
  if (clockTime == null || clockTime.isEmpty) return null;
  final parts = clockTime.trim().split(':');
  if (parts.length == 3) {
    final h = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    final s = int.tryParse(parts[2]) ?? 0;
    if (h > 0) return '$h:${m.toString().padLeft(2, '0')}';
    if (m > 0) return '$m:${s.toString().padLeft(2, '0')}';
    return '0:${s.toString().padLeft(2, '0')}';
  }
  return clockTime.trim();
}

/// Total seconds remaining at a `[%clk H:MM:SS]` annotation. Returns
/// null on parse failure. Used by the chip badge to colour clocks under
/// 30s red — the visual cue chess masters use to spot time-pressure
/// blunders when reviewing a game.
int? _clockSeconds(String? clockTime) {
  if (clockTime == null || clockTime.isEmpty) return null;
  final parts = clockTime.trim().split(':');
  if (parts.length == 3) {
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final s = int.tryParse(parts[2]);
    if (h == null || m == null || s == null) return null;
    return h * 3600 + m * 60 + s;
  }
  if (parts.length == 2) {
    final m = int.tryParse(parts[0]);
    final s = int.tryParse(parts[1]);
    if (m == null || s == null) return null;
    return m * 60 + s;
  }
  return null;
}

/// Result chip text from PGN headers. Returns "1–0", "0–1", "½–½", or
/// null when game isn't decided.
String? _formatGameResult(String? raw) {
  if (raw == null) return null;
  switch (raw.trim()) {
    case '1-0':
      return '1–0';
    case '0-1':
      return '0–1';
    case '1/2-1/2':
      return '½–½';
    case '*':
      return null;
    default:
      return null;
  }
}

List<int> _mergedMainlineNagsFor({
  required int ply,
  required List<int> baseNags,
  required Map<int, LichessMoveAnnotation> lichessAnnotations,
  required Map<int, List<int>> userNags,
}) {
  final lichess = lichessAnnotations[ply];
  final user = userNags[ply] ?? const <int>[];
  final userHasQuality = user.any(_isMoveQualityNag);
  final baseHasUserQualityOverride =
      baseNags.contains(kChesseverUserQualityOverrideNag) &&
      baseNags.any(_isMoveQualityNag);
  final reportOwnsMoveQuality =
      !userHasQuality &&
      !baseHasUserQualityOverride &&
      (lichess?.reportOwnsMoveQuality == true ||
          lichess?.useClassificationIcon == true);
  final lichessNag =
      lichess == null || reportOwnsMoveQuality || baseHasUserQualityOverride
          ? null
          : _nagForLichessAnnotation(lichess.type);
  final out = <int>[];
  final seen = <int>{};

  void addAll(Iterable<int> source) {
    for (final n in source) {
      if (seen.add(n)) out.add(n);
    }
  }

  addAll(
    baseNags.where(
      (nag) =>
          nag != kChesseverUserQualityOverrideNag &&
          (!(reportOwnsMoveQuality || userHasQuality) ||
              !_isMoveQualityNag(nag)),
    ),
  );
  if (lichessNag != null && !userHasQuality) {
    addAll(<int>[lichessNag]);
  }
  addAll(user);
  return out;
}

bool _hasUserQualityOverride({
  required Iterable<int> baseNags,
  required Iterable<int> userNags,
}) {
  if (userNags.any(_isMoveQualityNag)) return true;
  return baseNags.contains(kChesseverUserQualityOverrideNag) &&
      baseNags.any(_isMoveQualityNag);
}

bool _isMoveQualityNag(int nag) =>
    (nag >= 1 && nag <= 7) || isChesseverClassificationNag(nag);

int? _nagForLichessAnnotation(LichessMoveAnnotationType type) => switch (type) {
  LichessMoveAnnotationType.brilliant => 3,
  LichessMoveAnnotationType.missedWin => 4,
  LichessMoveAnnotationType.blunder => 4,
  LichessMoveAnnotationType.mistake => 2,
  LichessMoveAnnotationType.inaccuracy => 6,
  LichessMoveAnnotationType.goodMove => 1,
  LichessMoveAnnotationType.bestMove => 1,
  LichessMoveAnnotationType.forced => null,
  LichessMoveAnnotationType.bookMove => null,
};

List<InlineSpan> _sanSpans(
  String san, {
  required TextStyle style,
  required bool useFigurine,
  required PieceAssets? pieceAssets,
  required double pieceSize,
}) {
  if (!useFigurine || pieceAssets == null) {
    return <InlineSpan>[TextSpan(text: san, style: style)];
  }
  return _buildDesktopFigurineSpans(
    text: san,
    pieceAssets: pieceAssets,
    style: style,
    pieceSize: pieceSize,
  );
}

String _inlineMovePrefix(
  int ply, {
  required bool isLineStart,
  bool forceBlackMoveNumber = false,
}) {
  final moveNumber = (ply ~/ 2) + 1;
  if (ply.isEven) return '$moveNumber.';
  return isLineStart || forceBlackMoveNumber ? '$moveNumber...' : '';
}

List<InlineSpan> _buildDesktopFigurineSpans({
  required String text,
  required PieceAssets pieceAssets,
  required TextStyle style,
  required double pieceSize,
}) {
  final spans = <InlineSpan>[];
  final buffer = StringBuffer();

  void flushBuffer() {
    if (buffer.isEmpty) return;
    spans.add(TextSpan(text: buffer.toString(), style: style));
    buffer.clear();
  }

  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    final pieceKind = pieceLetterToKind[char];
    if (pieceKind == null) {
      buffer.write(char);
      continue;
    }

    flushBuffer();
    final pieceImage = pieceAssets[pieceKind];
    if (pieceImage == null) {
      buffer.write(char);
      continue;
    }

    spans.add(
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Padding(
          padding: const EdgeInsets.only(right: 1),
          child: Builder(
            builder: (context) {
              final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
              final cachePx = (pieceSize * dpr).ceil();
              return Image(
                image: ResizeImage.resizeIfNeeded(cachePx, cachePx, pieceImage),
                width: pieceSize,
                height: pieceSize,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                isAntiAlias: true,
              );
            },
          ),
        ),
      ),
    );
  }

  flushBuffer();
  return spans;
}

/// Encode a stable signature of the tree's *shape* — used to drop manual
/// collapse state when the underlying game changes (PGN reloaded, new
/// variations grown, etc). Walks every variation so any insertion or
/// deletion shifts the signature.
String _treeSignature(ChessLine mainline) {
  final buf = StringBuffer();
  void walk(ChessLine line) {
    for (final m in line) {
      buf.write(m.uci);
      buf.write('|');
      final vars = m.variations;
      if (vars != null) {
        for (var v = 0; v < vars.length; v++) {
          buf.write('[');
          walk(vars[v]);
          buf.write(']');
        }
      }
    }
  }

  walk(mainline);
  return buf.toString();
}

/// Walk the active pointer prefix and emit the encoded ID of every
/// variation we step into. These IDs name `[…, varIdx, 0]` heads so they
/// match what `_VariationBlock` registers — keeping the variation that
/// holds the cursor (and all its ancestors) force-expanded.
Set<String> _ancestorVariationIds(ChessMovePointer pointer) {
  if (pointer.length < 3) return const <String>{};
  final out = <String>{};
  for (var i = 1; i < pointer.length; i += 2) {
    // Variation index sits at odd positions; head pointer is the prefix
    // ending in [..., varIdx, 0]. If the active pointer is exactly that
    // visible head, keep the branch foldable/collapsed; only force-open
    // true ancestors that contain a deeper cursor.
    final headEnd = i + 2;
    if (headEnd == pointer.length) continue;
    final headPointer = <int>[...pointer.sublist(0, i + 1), 0];
    out.add(NotationPointer.encode(headPointer));
  }
  return out;
}

/// Enumerate every variation head id under `mainline` so the
/// "Collapse all" / "Expand all" header buttons can flip them in bulk.
Set<String> _allCollapsibleVariationIds(ChessLine mainline) {
  final out = <String>{};
  void walk(ChessLine line, ChessMovePointer prefix) {
    for (var i = 0; i < line.length; i++) {
      final move = line[i];
      final movePointer = <int>[...prefix, i];
      final vars = move.variations;
      if (vars == null) continue;
      for (var v = 0; v < vars.length; v++) {
        final variationPrefix = <int>[...movePointer, v];
        final headId = NotationPointer.encode(<int>[...variationPrefix, 0]);
        out.add(headId);
        walk(vars[v], variationPrefix);
      }
    }
  }

  walk(mainline, const <int>[]);
  return out;
}

List<String> _cleanPgnComments(List<String>? comments) {
  // Shared cleaner strips clk/eval/arrows and [%chessever_annotation …] so
  // machine tags never appear as free-text comments under the SAN.
  return cleanPgnComments(comments);
}

List<String> _notationMoveComments(
  ChessMove move,
  LichessMoveAnnotation? annotation,
) {
  final comments = _cleanPgnComments(move.comments);
  final advice = annotation?.comment;
  if (advice == null || advice.isEmpty) return comments;
  return [
    ...comments,
    for (final comment in cleanPgnComments(advice.split('\n')).toSet())
      if (!comments.contains(comment)) comment,
  ];
}

String? _sourceLabelFromComments(List<String>? comments) {
  if (comments == null || comments.isEmpty) return null;
  for (final comment in comments) {
    // Runs for every move on every step; most comments are only `[%clk]`.
    if (!_mayHoldSourceDirective(comment)) continue;
    final match = _sourceDirectiveRegex.firstMatch(comment);
    final label =
        match?.group(1)?.replaceAll(_sourceLabelWhitespace, ' ').trim();
    if (label != null && label.isNotEmpty) return label;
  }
  return null;
}

String _sourceMetadataDisplay(String sourceLabel) {
  final parts = sourceLabel
      .split(',')
      .map((part) => part.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((part) => part.isNotEmpty)
      .toList(growable: false);
  if (parts.isEmpty) return sourceLabel.trim();
  return parts.join(' · ');
}

String? _firstPgnComment(List<String>? comments) => firstPgnComment(comments);

final _sourceDirectiveRegex = pgnSourceCreditDirective;
final _sourceLabelWhitespace = RegExp(r'\s+');

/// Cheap pre-check for [_sourceDirectiveRegex]: a `%src` tag, in any case.
bool _mayHoldSourceDirective(String comment) {
  var i = comment.indexOf('%');
  while (i >= 0 && i + 3 < comment.length) {
    if (comment.substring(i + 1, i + 4).toLowerCase() == 'src') return true;
    i = comment.indexOf('%', i + 1);
  }
  return false;
}

/// Structured game-header payload encoded by the explorer/games-table when
/// it inserts a continuation into the active board. Carries the data needed
/// to render a reference-style "1-0 (38) Sindarov,J (2776) − Gukesh,D (2732)
/// Warsaw 2026" footer instead of a plain flat label.
class _GameSourceMetadata {
  const _GameSourceMetadata({
    this.result,
    this.plies,
    this.whiteName,
    this.whiteElo,
    this.whiteTitle,
    this.whiteFed,
    this.blackName,
    this.blackElo,
    this.blackTitle,
    this.blackFed,
    this.event,
    this.site,
    this.round,
    this.year,
  });

  final String? result;
  final int? plies;
  final String? whiteName;
  final int? whiteElo;
  final String? whiteTitle;
  final String? whiteFed;
  final String? blackName;
  final int? blackElo;
  final String? blackTitle;
  final String? blackFed;
  final String? event;
  final String? site;
  final String? round;
  final String? year;

  bool get hasAnyPlayer => whiteName != null || blackName != null;
  bool get hasAnyVenue => event != null || site != null || year != null;

  /// Resolve the headline result chip text. Normalises hyphen-minus to
  /// the en-dash version so the footer matches the trailing
  /// result shown after the last move in the ladder.
  String? get resultChip {
    final raw = result;
    if (raw == null) return null;
    switch (raw.trim()) {
      case '1-0':
        return '1–0';
      case '0-1':
        return '0–1';
      case '1/2-1/2':
      case '½-½':
        return '½–½';
      case '*':
        return null;
      default:
        return raw.trim();
    }
  }

  /// Plain text version a screen reader / clipboard copy can ingest. Mirrors
  /// the visual rendering as closely as possible without colour tinting.
  String toPlainText() {
    final out = StringBuffer();
    final r = resultChip;
    if (r != null) out.write(r);
    if (plies != null) {
      if (out.isNotEmpty) out.write(' ');
      out.write('(${plies!})');
    }
    final players = _playerPairLine();
    if (players.isNotEmpty) {
      if (out.isNotEmpty) out.write(' ');
      out.write(players);
    }
    final venue = _venueLine();
    if (venue.isNotEmpty) {
      if (out.isNotEmpty) out.write(' ');
      out.write(venue);
    }
    return out.toString();
  }

  String _playerPairLine() {
    String formatSide(String? name, int? elo) {
      if (name == null) return '';
      return elo == null ? name : '$name ($elo)';
    }

    final w = formatSide(whiteName, whiteElo);
    final b = formatSide(blackName, blackElo);
    if (w.isEmpty && b.isEmpty) return '';
    if (w.isEmpty) return b;
    if (b.isEmpty) return w;
    return '$w − $b';
  }

  String _venueLine() {
    final parts = <String>[
      if (event != null) event!,
      if (site != null && site != event) site!,
      if (round != null) 'Round $round',
      if (year != null) year!,
    ];
    return parts.join(' · ');
  }
}

_GameSourceMetadata? _tryParseGameSourceMetadata(String sourceLabel) {
  // Structured payload is `key=value|key=value|...`. Fall back to null when
  // the directive carries the legacy flat "white vs black, event, year"
  // string so the existing `_SourceMetadataPill` rendering still applies.
  if (!sourceLabel.contains('=')) return null;
  final map = <String, String>{};
  for (final entry in sourceLabel.split('|')) {
    final eq = entry.indexOf('=');
    if (eq <= 0 || eq == entry.length - 1) continue;
    final key = entry.substring(0, eq).trim();
    final value = entry.substring(eq + 1).trim();
    if (key.isEmpty || value.isEmpty) continue;
    map[key] = value;
  }
  if (map.isEmpty) return null;

  int? readInt(String key) {
    final raw = map[key];
    if (raw == null) return null;
    return int.tryParse(raw);
  }

  final meta = _GameSourceMetadata(
    result: map['result'],
    plies: readInt('plies'),
    whiteName: map['white'],
    whiteElo: readInt('whiteElo'),
    whiteTitle: map['whiteTitle'],
    whiteFed: map['whiteFed'],
    blackName: map['black'],
    blackElo: readInt('blackElo'),
    blackTitle: map['blackTitle'],
    blackFed: map['blackFed'],
    event: map['event'],
    site: map['site'],
    round: map['round'],
    year: map['year'],
  );
  if (!meta.hasAnyPlayer && !meta.hasAnyVenue && meta.resultChip == null) {
    return null;
  }
  return meta;
}

/// Result tint: a decisive game takes the brand primary whichever side won
/// (the score itself says who), a draw takes the passive grey the move
/// numbers use, so it reads as settled rather than as a result to notice.
Color _resultChipTint(BuildContext context, String? chip) {
  switch (chip) {
    case '1–0':
    case '0–1':
      return _notationLink(context);
    case '½–½':
      return context.chessColors.muted;
    default:
      return context.chessColors.secondary;
  }
}

// Placeholders for [_InlineNotationBlock.stable] outside a notation view; a
// null owner never returns them, they only satisfy the parameter type.
void _noUserQualityNag(int ply, int? nag) {}
void _noToggleUserNag(int ply, int nag) {}
void _noToggleMoveNag(ChessMovePointer pointer, int nag) {}
void _noClearUserNags(int ply) {}
void _noPointerAction(ChessMovePointer pointer) {}
void _noSetMoveComment(ChessMovePointer pointer, String? comment) {}

/// Move data used by a token and its menus. A live PGN refresh re-parses the
/// unchanged prefix into fresh objects. Variations are built by the enclosing
/// notation block and do not invalidate this move's presentation.
bool _sameMovePresentation(ChessMove a, ChessMove b) =>
    identical(a, b) ||
    (a.num == b.num &&
        a.fen == b.fen &&
        a.san == b.san &&
        a.uci == b.uci &&
        a.turn == b.turn &&
        a.clockTime == b.clockTime &&
        a.eval == b.eval &&
        listEquals(a.comments, b.comments) &&
        listEquals(a.startingComments, b.startingComments) &&
        listEquals(a.nags, b.nags));

/// Everything an [_InlineMove] draws, compared by value, so an unchanged move
/// keeps its widget instance from the previous build.
@immutable
class _InlineMoveSignature {
  const _InlineMoveSignature({
    required this.prefix,
    required this.move,
    required this.selected,
    required this.activeKey,
    required this.depth,
    required this.isVariationHead,
    required this.nags,
    required this.annotation,
    required this.userHasQualityNag,
    required this.callbacks,
    required this.useFigurine,
    required this.pieceAssets,
    required this.annotationsHidden,
  });

  final String prefix;
  final ChessMove move;
  final bool selected;
  final GlobalKey? activeKey;
  final int depth;
  final bool isVariationHead;
  final List<int> nags;
  final LichessMoveAnnotation? annotation;
  final bool userHasQualityNag;

  /// Which optional callbacks exist; their menu entries depend on it.
  final List<bool> callbacks;
  final bool useFigurine;
  final PieceAssets? pieceAssets;
  final bool annotationsHidden;

  static bool _sameAnnotation(
    LichessMoveAnnotation? a,
    LichessMoveAnnotation? b,
  ) =>
      identical(a, b) ||
      (a != null &&
          b != null &&
          a.type == b.type &&
          a.comment == b.comment &&
          a.useClassificationIcon == b.useClassificationIcon &&
          a.reportOwnsMoveQuality == b.reportOwnsMoveQuality);

  @override
  bool operator ==(Object other) =>
      other is _InlineMoveSignature &&
      _sameMovePresentation(move, other.move) &&
      prefix == other.prefix &&
      selected == other.selected &&
      identical(activeKey, other.activeKey) &&
      depth == other.depth &&
      isVariationHead == other.isVariationHead &&
      userHasQualityNag == other.userHasQualityNag &&
      useFigurine == other.useFigurine &&
      annotationsHidden == other.annotationsHidden &&
      listEquals(nags, other.nags) &&
      listEquals(callbacks, other.callbacks) &&
      _sameAnnotation(annotation, other.annotation) &&
      (identical(pieceAssets, other.pieceAssets) ||
          mapEquals(pieceAssets, other.pieceAssets));

  @override
  int get hashCode => Object.hash(move.fen, move.san, prefix, selected, depth);
}

@immutable
class _ActiveInlineMove {
  const _ActiveInlineMove(this.pointerKey, this.key);

  final String pointerKey;
  final GlobalKey? key;

  @override
  bool operator ==(Object other) =>
      other is _ActiveInlineMove &&
      other.pointerKey == pointerKey &&
      identical(other.key, key);

  @override
  int get hashCode => Object.hash(pointerKey, key);
}

/// One move inside the inline paragraph. Its widget instance survives ply
/// steps, so the paragraph's spans stay identical and it is not laid out
/// again; the slot rebuilds only when its own highlight changes.
class _InlineMoveSlot extends StatefulWidget {
  const _InlineMoveSlot({
    required this.pointerKeys,
    required this.active,
    required this.onActiveChanged,
    required this.builder,
  });

  /// The moves this slot draws (one inline move, or a ladder pair).
  final List<String> pointerKeys;
  final ValueListenable<_ActiveInlineMove> active;

  /// Tells the view this slot's key while it holds the highlight.
  final void Function(GlobalKey key, {required bool active}) onActiveChanged;

  /// Builds the slot with the highlighted move among [pointerKeys], if any.
  final Widget Function(String? selectedKey, GlobalKey? activeKey) builder;

  @override
  State<_InlineMoveSlot> createState() => _InlineMoveSlotState();
}

class _InlineMoveSlotState extends State<_InlineMoveSlot> {
  final GlobalKey _slotKey = GlobalKey();
  String? _selected;

  @override
  void initState() {
    super.initState();
    _selected = _selectedIn(widget.active.value);
    widget.active.addListener(_onActiveChanged);
  }

  @override
  void didUpdateWidget(covariant _InlineMoveSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.active, widget.active)) {
      oldWidget.active.removeListener(_onActiveChanged);
      widget.active.addListener(_onActiveChanged);
    }
    _selected = _selectedIn(widget.active.value);
  }

  @override
  void dispose() {
    widget.active.removeListener(_onActiveChanged);
    widget.onActiveChanged(_slotKey, active: false);
    super.dispose();
  }

  String? _selectedIn(_ActiveInlineMove active) =>
      widget.pointerKeys.contains(active.pointerKey) ? active.pointerKey : null;

  void _onActiveChanged() {
    final selected = _selectedIn(widget.active.value);
    if (selected == _selected) return;
    setState(() => _selected = selected);
  }

  @override
  Widget build(BuildContext context) {
    widget.onActiveChanged(_slotKey, active: _selected != null);
    // The key never changes, so a highlight change rebuilds this subtree in
    // place; its own layer means only this move is re-recorded.
    return KeyedSubtree(
      key: _slotKey,
      child: RepaintBoundary(child: widget.builder(_selected, null)),
    );
  }
}

/// Value equality over a ladder row's inputs: move presentation, lists and
/// maps by content, engine annotations by their fields.
@immutable
class _RowSignature {
  const _RowSignature(this.parts);

  final List<Object?> parts;

  static bool _same(Object? a, Object? b) {
    if (identical(a, b)) return true;
    if (a is List && b is List) return listEquals(a, b);
    if (a is Map && b is Map) return mapEquals(a, b);
    if (a is LichessMoveAnnotation && b is LichessMoveAnnotation) {
      return _InlineMoveSignature._sameAnnotation(a, b);
    }
    if (a is ChessMove && b is ChessMove) return _sameMovePresentation(a, b);
    return a == b;
  }

  @override
  bool operator ==(Object other) {
    if (other is! _RowSignature || other.parts.length != parts.length) {
      return false;
    }
    for (var i = 0; i < parts.length; i++) {
      if (!_same(parts[i], other.parts[i])) return false;
    }
    return true;
  }

  @override
  int get hashCode => parts.length;
}
