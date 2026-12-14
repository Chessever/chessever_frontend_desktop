import 'dart:math' as math;

import 'package:chessever/desktop/widgets/desktop_game_points.dart';

import 'package:dartchess/dartchess.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/table_display_value.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart'
    show scrollHoverSuppressed;
import 'package:chessever/desktop/widgets/desktop_endgame_board_overlay.dart';
import 'package:chessever/desktop/widgets/desktop_like_count_heart.dart';
import 'package:chessever/desktop/widgets/desktop_locked_content.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/desktop/widgets/match_play_color_mark.dart';
import 'package:chessever/desktop/widgets/game_tab_drag_payload.dart';
import 'package:chessever/desktop/widgets/motion_card.dart';
import 'package:chessever/desktop/widgets/new_tab_modifier.dart';

import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever/desktop/widgets/desktop_eval_midpoint.dart';
import 'package:chessever/screens/chessboard/widgets/player_first_row_detail_widget.dart'
    show PlayerView;
import 'package:chessever/screens/library/utils/gamebase_pgn_builder.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart'
    show liveGameCardsPausedProvider;
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/atomic_countdown_text.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';

const String _kStartFen =
    'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

/// Inner padding of a grid card, shared by its player rows and board area.
const double _kGridCardPadding = 12;

/// View modes for the desktop game card. Each renders inside the multi-
/// column [DesktopGameCardsFlow]; the desktop look is its own thing and
/// not tied to the mobile card layouts.
enum DesktopCardLayout { compact, list, grid }

/// Reads desktop's [DesktopCardLayout] off the existing persisted
/// [GamesListViewMode] record so the in-toolbar Compact / List / Grid
/// toggle stays in sync everywhere — purely a persistence/dispatch
/// helper, not a styling contract with mobile.
extension GamesListViewModeDesktopX on GamesListViewMode {
  DesktopCardLayout get desktopLayout {
    switch (this) {
      case GamesListViewMode.gamesCard:
        return DesktopCardLayout.compact;
      case GamesListViewMode.chessBoardGrid:
        return DesktopCardLayout.grid;
      case GamesListViewMode.chessBoard:
        return DesktopCardLayout.list;
    }
  }
}

final _desktopGamebaseFinalFenProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, gameId) async {
      final normalizedGameId = gameId.trim();
      if (normalizedGameId.isEmpty) return null;

      final repo = ref.read(gamebaseRepositoryProvider);
      final gameWithPgn = await repo.getGameWithPgn(normalizedGameId);
      if (gameWithPgn == null) return null;

      final pgn =
          (gameWithPgn.pgn?.trim().isNotEmpty ?? false)
              ? gameWithPgn.pgn!.trim()
              : buildPgnFromGamebaseData(gameWithPgn.data);
      final resolvedFen = resolveFinalPositionFromPgn(pgn)?.fen;
      return isValidGameFen(resolvedFen) ? resolvedFen : null;
    });

/// One game card, used in both the list and grid game-tour layouts.
///
/// Driven by [GameCardData] so the same card renders both live tournament
/// games and saved analyses out of the Library. Board-visible layouts show a
/// real chessground preview of the FEN rather than a placeholder icon, while
/// compact mode stays metadata-only for dense scanning.
class DesktopGameCard extends ConsumerWidget {
  const DesktopGameCard({
    super.key,
    required this.data,
    required this.onTap,
    this.onDoubleTap,
    this.layout = DesktopCardLayout.list,
    this.selected = false,
    this.dragPayload,
    this.onContextMenu,
    this.allowStockfishFallback = true,
    this.lockedReason,
    this.visualPreviewOnly = false,
  });

  final GameCardData data;

  /// Non-null draws the card locked at rest: its content greyscaled and dimmed
  /// inside the card chrome (so selection keeps the brand border), results in a
  /// neutral tone, and a lock glyph explaining [lockedReason] in a spot the
  /// layout keeps clear of text, badges and the board. Purely visual; the
  /// owner re-checks access when the card is opened.
  ///
  /// Compact and grid layouts only. A locked list uses a table row with its
  /// own lock column.
  final String? lockedReason;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final DesktopCardLayout layout;
  final bool selected;
  final ValueChanged<Offset>? onContextMenu;

  /// When false, the eval bar inside this card will only display cached or
  /// server-resolved evaluations and skip the local Stockfish fallback path.
  /// Set to false while a feed is actively scrolling so the user's main
  /// thread isn't competing with engine evaluations they can't see settle.
  final bool allowStockfishFallback;

  /// Public sign-in backdrop: real card paint, no gesture/drag dispatch or
  /// evaluation work. This never grants feature access.
  final bool visualPreviewOnly;

  /// When supplied, the card becomes draggable: press-and-hold + drag
  /// onto the tab strip spawns a Board tab focused on this game (see
  /// `DesktopTabBar`'s drop target). We use a *long-press* draggable
  /// (with a deliberately short delay) so vertical drags inside a
  /// scrollable list still scroll the list — only an intentional press
  /// initiates a tab spawn. Same pattern the reorderable tab strip uses
  /// for its own drag handles.
  final GameTabDragPayload? dragPayload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Retained tabs keep their widget state, but invisible cards must not
    // submit new local engine requests while the foreground board is in use.
    final allowStockfishFallback =
        this.allowStockfishFallback && TickerMode.valuesOf(context).enabled;
    // Scope each watch to the single derived bool the card needs so unrelated
    // settings churn (board colour, piece set, engine depth/time) doesn't
    // rebuild every live card in the grid.
    final showBoardEvalBar = ref.watch(
      boardSettingsProviderNew.select(
        (s) => s.valueOrNull?.showEvaluationBar ?? true,
      ),
    );
    final showEngineGauge =
        !visualPreviewOnly &&
        ref.watch(
          engineSettingsProviderNew.select(
            (s) => shouldShowGameCardEvalBarFromSettings(s),
          ),
        );
    final showEvaluationBar =
        !visualPreviewOnly && showBoardEvalBar && showEngineGauge;
    assert(
      lockedReason == null || layout != DesktopCardLayout.list,
      'The list layout has no lock treatment; use a table row instead.',
    );
    final Widget card;
    switch (layout) {
      case DesktopCardLayout.grid:
        card = _GridLayout(
          data: data,
          selected: selected,
          allowStockfishFallback: allowStockfishFallback,
          showEvaluationBar: showEvaluationBar,
          lockedReason: lockedReason,
        );
      case DesktopCardLayout.compact:
        card =
            PhoneTournamentCards.of(context)
                ? _PhonePairing(
                  data: data,
                  selected: selected,
                  showEvaluationBar: showEvaluationBar,
                  allowStockfishFallback: allowStockfishFallback,
                  lockedReason: lockedReason,
                )
                : _CompactLayout(
                  data: data,
                  selected: selected,
                  lockedReason: lockedReason,
                );
      case DesktopCardLayout.list:
        card = _ListLayout(
          data: data,
          selected: selected,
          allowStockfishFallback: allowStockfishFallback,
          showEvaluationBar: showEvaluationBar,
        );
    }

    if (visualPreviewOnly) return card;
    final payload = dragPayload;
    final compact = isCompactWebLayout(context);
    void openInBackgroundTab() {
      final p = payload;
      if (p == null) {
        onTap?.call();
        return;
      }
      p.spawnAdmitted(ref, focus: false, surface: 'game_card_new_tab');
    }

    final tappable = ClickCursor(
      child: _DesktopGameCardGestureRegion(
        modifierOpensInBackground: payload != null,
        onOpenInBackground: openInBackgroundTab,
        onTap: onTap,
        onDoubleTap: onDoubleTap,
        onContextMenu: onContextMenu,
        openContextMenuOnLongPress: compact,
        child: card,
      ),
    );

    if (payload == null || compact) return tappable;

    // Drag feedback is a compact pill mimicking a tab chip (icon + names)
    // so the strip's drop target reads as "this becomes a tab". Sized to
    // a comfortable cursor-anchor width, not the full card — dragging a
    // 700-px card around the screen feels heavy.
    return LongPressDraggable<GameTabDragPayload>(
      data: payload,
      delay: const Duration(milliseconds: 220),
      hapticFeedbackOnStart: false,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: _GameDragFeedback(data: data),
      childWhenDragging: Opacity(opacity: 0.4, child: tappable),
      child: tappable,
    );
  }
}

class _DesktopGameCardGestureRegion extends StatefulWidget {
  const _DesktopGameCardGestureRegion({
    required this.modifierOpensInBackground,
    required this.onOpenInBackground,
    required this.onTap,
    required this.onDoubleTap,
    required this.onContextMenu,
    required this.openContextMenuOnLongPress,
    required this.child,
  });

  final bool modifierOpensInBackground;
  final VoidCallback onOpenInBackground;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final ValueChanged<Offset>? onContextMenu;
  final bool openContextMenuOnLongPress;
  final Widget child;

  @override
  State<_DesktopGameCardGestureRegion> createState() =>
      _DesktopGameCardGestureRegionState();
}

class _DesktopGameCardGestureRegionState
    extends State<_DesktopGameCardGestureRegion> {
  bool _tapDownInNewTab = false;

  void _captureGestureModifier() {
    _tapDownInNewTab =
        widget.modifierOpensInBackground && isNewTabModifierPressed();
  }

  bool _consumeNewTabIntent() {
    final openInNewTab =
        _tapDownInNewTab ||
        (widget.modifierOpensInBackground && isNewTabModifierPressed());
    _tapDownInNewTab = false;
    return openInNewTab;
  }

  void _clearGestureModifier() {
    _tapDownInNewTab = false;
  }

  void _handleTap() {
    if (_consumeNewTabIntent()) {
      widget.onOpenInBackground();
      return;
    }
    widget.onTap?.call();
  }

  void _handleDoubleTap() {
    _clearGestureModifier();
    widget.onDoubleTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final handlesSingleTap =
        widget.onTap != null || widget.modifierOpensInBackground;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (event.buttons & kPrimaryButton != 0) {
          _captureGestureModifier();
        }
        if (event.buttons & kTertiaryButton != 0) {
          widget.onOpenInBackground();
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapCancel: _clearGestureModifier,
        onSecondaryTapDown:
            widget.onContextMenu == null
                ? null
                : (details) => widget.onContextMenu!(details.globalPosition),
        onLongPressStart:
            widget.openContextMenuOnLongPress && widget.onContextMenu != null
                ? (details) => widget.onContextMenu!(details.globalPosition)
                : null,
        onTap: handlesSingleTap ? _handleTap : null,
        onDoubleTap: widget.onDoubleTap == null ? null : _handleDoubleTap,
        child: widget.child,
      ),
    );
  }
}

/// Compact cursor-anchored chip rendered while a game card is being
/// dragged. Material is required for text rendering inside an Overlay.
class _GameDragFeedback extends StatelessWidget {
  const _GameDragFeedback({required this.data});
  final GameCardData data;

  @override
  Widget build(BuildContext context) {
    final label =
        data.whiteName.isEmpty && data.blackName.isEmpty
            ? data.title
            : '${_shortName(data.whiteName)} vs ${_shortName(data.blackName)}';
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: kBlack3Color,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: kPrimaryColor.withValues(alpha: 0.6)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.4),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.grid_4x4_outlined, size: 14, color: kPrimaryColor),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: kWhiteColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _shortName(String n) => desktopPlayerSurname(n);
}

class _ListLayout extends StatefulWidget {
  const _ListLayout({
    required this.data,
    required this.selected,
    required this.allowStockfishFallback,
    required this.showEvaluationBar,
  });
  final GameCardData data;
  final bool selected;
  final bool allowStockfishFallback;
  final bool showEvaluationBar;

  @override
  State<_ListLayout> createState() => _ListLayoutState();
}

class _ListLayoutState extends State<_ListLayout>
    with DeferredPointerStateMixin<_ListLayout> {
  bool _hovered = false;

  void _setHovered(bool hovered) {
    if (_hovered != hovered) {
      setStateAfterPointerEvent(() => _hovered = hovered);
    }
  }

  @override
  Widget build(BuildContext context) {
    // A list row is a scoreboard: the two players mirrored about the
    // result, each rating hugging it and each name running outward from
    // its own flag. Then the opening, the only free-length text, taking
    // the room up to the eval, which closes the row at its right edge.
    final data = widget.data;
    final inPanel = DesktopGameListPanelScope.of(context);
    final leftIsWhite = _firstSideIsWhite(data);
    final fill =
        widget.selected
            ? kPrimaryColor.withValues(alpha: 0.10)
            : _hovered
            ? kGameListRowHoverColor
            : inPanel
            ? const Color(0x00000000)
            : kBlack2Color;
    final likes = DesktopBoardLikeBadge.maybeOf(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: _ListColumns.edge),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Every row of a list has the same width, so these column choices
          // are the same on every row and the columns line up.
          final columns = _ListColumns.forWidth(
            constraints.maxWidth -
                (likes == null ? 0 : _ListColumns.likesWidth),
            showEval: widget.showEvaluationBar,
            hasMark: data.matchPlayAnchorIsWhite != null,
          );
          Widget half(bool isWhite, {required bool mirrored}) {
            final unit = _ListPlayerUnit(
              data: data,
              isWhite: isWhite,
              columns: columns,
              mirrored: mirrored,
            );
            return columns.showOpening
                ? SizedBox(width: columns.sideWidth, child: unit)
                : Expanded(child: unit);
          }

          return Row(
            children: [
              half(leftIsWhite, mirrored: true),
              const SizedBox(width: _ListColumns.resultGap),
              SizedBox(
                width: _ListColumns.resultWidth,
                child: Center(child: _ListResult(data: data)),
              ),
              const SizedBox(width: _ListColumns.resultGap),
              half(!leftIsWhite, mirrored: false),
              if (columns.showOpening) ...[
                const SizedBox(width: _ListColumns.openingGap),
                Expanded(child: _ListOpeningCell(opening: data.openingName)),
              ],
              if (columns.showEval) ...[
                const SizedBox(width: _ListColumns.evalGap),
                SizedBox(
                  width: _ListColumns.evalWidth,
                  child:
                      data.hasStarted
                          ? _ListEval(
                            data: data,
                            allowStockfishFallback:
                                widget.allowStockfishFallback,
                          )
                          : null,
                ),
              ],
              // On the Likes ranking the board's heart has no board to sit on
              // here, so it closes the row instead.
              if (likes != null) ...[
                const SizedBox(width: 12),
                DesktopLikeCountHeart(likes: likes, size: 26),
              ],
            ],
          );
        },
      ),
    );
    return MouseRegion(
      onEnter: (_) {
        if (!scrollHoverSuppressed) _setHovered(true);
      },
      onHover: (_) {
        if (!_hovered && !scrollHoverSuppressed) _setHovered(true);
      },
      onExit: (_) => _setHovered(false),
      child: SizedBox(
        height: _kListTileHeight,
        child:
            inPanel
                // Inside a list panel the panel is the card; the row only
                // tints on hover and selection.
                ? ColoredBox(color: fill, child: row)
                // On its own the row carries the panel's card chrome.
                : DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color:
                          widget.selected
                              ? kPrimaryColor.withValues(alpha: 0.96)
                              : _hovered
                              ? kPrimaryColor.withValues(alpha: 0.45)
                              : kGameCardEdgeColor,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ColoredBox(color: fill, child: row),
                  ),
                ),
      ),
    );
  }
}

/// The one text style every figure and word in a list row starts from:
/// one size and one evenly-led line box, so names, ratings, the result,
/// clocks, the eval and the opening all centre on the same baseline.
/// Hierarchy comes from weight and tone, never size.
const TextStyle _kListText = TextStyle(
  fontSize: 12.5,
  height: 1.25,
  leadingDistribution: TextLeadingDistribution.even,
);

/// Column plan for a list row, decided from the row's width only, so every
/// row of one list makes the same choices and the columns line up.
///
/// The two player halves mirror each other about a fixed result slot. A
/// half is, from the result outward: Elo, (match-play mark), flag, then
/// the name slot (title, name, running clock). Every slot is fixed except
/// the name slot. When the row is wide
/// enough for the opening, the name slot is a step constant and the
/// opening takes the rest; below that the halves share the row flexibly.
/// Rhythm: 16 around the result, 10 from a rating to its flag, 8 from a
/// flag to its name, 28 before the opening and before the eval, 20 at the
/// row's edges. The eval closes the row at its right edge.
@immutable
class _ListColumns {
  const _ListColumns({
    required this.showElo,
    required this.showEval,
    required this.showTitle,
    required this.hasMark,
    required this.nameWidth,
  });

  static const double edge = 20;
  static const double resultGap = 16;

  /// The result slot; the finished score plate is this wide.
  static const double resultWidth = 48;
  static const double eloWidth = 32;
  static const double eloGap = 10;
  static const double markGap = 6;
  static const double markWidth = 9;
  static const double flagWidth = 20;
  static const double flagGap = 8;
  static const double evalGap = 28;

  /// The signed score, right-aligned against its bar.
  static const double evalBarWidth = 40;
  static const double evalTextGap = 8;
  static const double evalTextWidth = 36;
  static const double evalWidth = evalBarWidth + evalTextGap + evalTextWidth;
  static const double openingGap = 28;
  static const double minOpeningWidth = 160;

  /// The Likes heart and its gap, when it closes the row.
  static const double likesWidth = 38;

  /// Name slot steps for the opening tiers, widest first.
  /// Sized for a titled long name ("GM Praggnanandhaa, R.") or a name
  /// with its running clock; wider steps only strand short names far
  /// from the opening.
  static const List<double> nameSteps = [208, 188, 168, 152];

  final bool showElo;
  final bool showEval;

  /// Phone-width rows give the title up so the name keeps room beside a
  /// running clock.
  final bool showTitle;
  final bool hasMark;

  /// Fixed name slot in the opening tiers; 0 when the halves flex.
  final double nameWidth;

  /// From a name to its running clock.
  static const double clockGap = 12;

  bool get showOpening => nameWidth > 0;

  /// Everything in a half except the name.
  double get sideFixed =>
      (showElo ? eloWidth + eloGap : 0) +
      (hasMark ? markWidth + markGap : 0) +
      flagWidth +
      flagGap;

  double get sideWidth => sideFixed + nameWidth;

  static _ListColumns forWidth(
    double width, {
    required bool showEval,
    bool hasMark = false,
  }) {
    if (!width.isFinite) width = 1200;
    // Narrow panes keep the players and the result; the Elo, then the
    // eval and titles, then the opening join as the row widens.
    final elo = width >= 400;
    final eval = showEval && width >= 540;
    final title = width >= 540;
    var plan = _ListColumns(
      showElo: elo,
      showEval: eval,
      showTitle: title,
      hasMark: hasMark,
      nameWidth: 0,
    );
    final fixed =
        2 * plan.sideFixed +
        2 * resultGap +
        resultWidth +
        (eval ? evalGap + evalWidth : 0) +
        openingGap +
        minOpeningWidth;
    for (final step in nameSteps) {
      if (fixed + 2 * step <= width) {
        plan = _ListColumns(
          showElo: elo,
          showEval: eval,
          showTitle: title,
          hasMark: hasMark,
          nameWidth: step,
        );
        break;
      }
    }
    return plan;
  }
}

int _ratingFor(GameCardData data, {required bool isWhite}) =>
    isWhite ? data.whiteRating : data.blackRating;

/// A player's rating in its own fixed column beside the result: aligned
/// toward the result on each side, blank when unrated.
class _ListEloCell extends StatelessWidget {
  const _ListEloCell({required this.rating, required this.alignEnd});

  final int rating;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _ListColumns.eloWidth,
      child: Text(
        rating > 0 ? '$rating' : '',
        maxLines: 1,
        softWrap: false,
        textAlign: alignEnd ? TextAlign.right : TextAlign.left,
        style: _kListText.copyWith(
          color: kWhiteColor70,
          fontWeight: FontWeight.w500,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// The middle column: "1–0" / "½–½" / "0–1" (left side first) on a small
/// tonal plate once decided, a green "Live" while it is played, a quiet
/// "vs" before it starts. The plate is a fixed 48×22, centred in the row,
/// never stretched to the row's height.
class _ListResult extends StatelessWidget {
  const _ListResult({required this.data});

  final GameCardData data;

  @override
  Widget build(BuildContext context) {
    if (data.status.isFinished) {
      final leftIsWhite = _firstSideIsWhite(data);
      return SizedBox(
        width: _ListColumns.resultWidth,
        height: 22,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: kDividerColor,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Center(
            child: Text(
              '${_resultFor(data, isWhite: leftIsWhite)}–'
              '${_resultFor(data, isWhite: !leftIsWhite)}',
              maxLines: 1,
              softWrap: false,
              textAlign: TextAlign.center,
              style: _kListText.copyWith(
                color: kWhiteColor,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      );
    }
    final live = data.hasStarted;
    return Text(
      live ? 'Live' : 'vs',
      maxLines: 1,
      softWrap: false,
      textAlign: TextAlign.center,
      style: _kListText.copyWith(
        color: live ? kGreenColor2 : kWhiteColor.withValues(alpha: 0.4),
        fontWeight: live ? FontWeight.w700 : FontWeight.w600,
      ),
    );
  }
}

/// The opening, muted, the row's last and only free-length column.
class _ListOpeningCell extends StatelessWidget {
  const _ListOpeningCell({required this.opening});

  final String? opening;

  @override
  Widget build(BuildContext context) {
    return Text(
      desktopTableDisplayValue(opening),
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: _kListText.copyWith(color: kWhiteColor.withValues(alpha: 0.5)),
    );
  }
}

/// The eval closing the row: the signed score, right-aligned against
/// a short horizontal bar with each colour's share on that player's side
/// (White perspective, as the bar's colours already read). The bar and the
/// figure read the same eval providers behind the same scroll gate, so the
/// text never starts an engine the bar would not.
class _ListEval extends StatelessWidget {
  const _ListEval({required this.data, required this.allowStockfishFallback});

  final GameCardData data;
  final bool allowStockfishFallback;

  @override
  Widget build(BuildContext context) {
    // The bar draws White's share on the left; mirror it when the left
    // player has Black (match play keeps side A on the left).
    Widget bar(bool allowFallback) {
      Widget b = _HorizontalEvalBar(
        fen: data.fen,
        height: 6,
        allowStockfishFallback: allowFallback,
        scrollGated: false,
      );
      if (!_firstSideIsWhite(data)) {
        b = Transform.flip(flipX: true, child: b);
      }
      // A faint self-coloured edge frames the whole track, so Black's
      // near-black share still reads as part of the bar on the dark row.
      return SizedBox(
        width: _ListColumns.evalBarWidth,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: kWhiteColor.withValues(alpha: 0.14)),
          ),
          child: ClipRRect(borderRadius: BorderRadius.circular(3), child: b),
        ),
      );
    }

    Widget line(Widget text, bool allowFallback) => Row(
      children: [
        SizedBox(width: _ListColumns.evalTextWidth, child: text),
        const SizedBox(width: _ListColumns.evalTextGap),
        bar(allowFallback),
      ],
    );

    final fen = data.fen?.trim() ?? '';
    if (fen.isEmpty) {
      // No position to read: the placeholder bar holds the column's
      // shape, with the score slot reserved empty beside it.
      return line(const SizedBox.shrink(), allowStockfishFallback);
    }
    return _ScrollGatedEvalFallback(
      fen: fen,
      allowed: allowStockfishFallback,
      builder:
          (context, allowFallback) => line(
            _ListEvalText(fen: fen, allowFallback: allowFallback),
            allowFallback,
          ),
    );
  }
}

/// The signed score beside the list eval bar, from the same provider the
/// bar drew from. Blank until an eval exists; its slot is reserved
/// meanwhile so the bar never moves.
class _ListEvalText extends ConsumerWidget {
  const _ListEvalText({required this.fen, required this.allowFallback});

  final String fen;
  final bool allowFallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cloud =
        ref
            .watch(
              allowFallback
                  ? gameCardEvalWithStockfishFallbackProvider(fen)
                  : gameCardEvalCacheOnlyProvider(fen),
            )
            .valueOrNull;
    final pv = cloud == null || cloud.pvs.isEmpty ? null : cloud.pvs.first;
    return Text(
      pv == null
          ? ''
          : _listEvalLabel(
            cp: pv.cp,
            mate: pv.mate,
            isMate: pv.isMate,
            whitePerspective: pv.whitePerspective,
          ),
      maxLines: 1,
      softWrap: false,
      textAlign: TextAlign.right,
      style: _kListText.copyWith(
        color: kWhiteColor70,
        fontWeight: FontWeight.w600,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// The score's label as the eval bar's own text reads it: `+1.3` /
/// `-0.8` centipawns, `#3` / `#-2` mate, `#` checkmate, all from White's
/// perspective.
String _listEvalLabel({
  required int cp,
  required int? mate,
  required bool isMate,
  required bool whitePerspective,
}) {
  final sign = whitePerspective ? 1 : -1;
  if (isMate && mate != null) {
    final m = mate * sign;
    return m == 0 ? '#' : '#$m';
  }
  final v = cp * sign / 100;
  final value = v.abs() < 0.05 ? 0.0 : v;
  if (value == 0) return '0.0';
  final formatted = value.toStringAsFixed(1);
  return value > 0 ? '+$formatted' : formatted;
}

class _HorizontalEvalBar extends StatelessWidget {
  const _HorizontalEvalBar({
    required this.fen,
    required this.height,
    this.allowStockfishFallback = true,
    this.scrollGated = true,
  });

  final String? fen;
  final double height;
  final bool allowStockfishFallback;

  /// Whether the bar applies its own scroll gate. False when a caller
  /// already gates once for the bar and something beside it (the list
  /// eval's score) sharing the same decision.
  final bool scrollGated;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = height;
          if (!w.isFinite || w <= 0 || !h.isFinite || h <= 0) {
            return const SizedBox.shrink();
          }
          final f = fen;
          if (f == null || f.isEmpty) {
            return const DesktopEvalMidpoint(
              axis: Axis.horizontal,
              child: Row(
                children: [
                  Expanded(child: ColoredBox(color: kWhiteColor)),
                  Expanded(child: ColoredBox(color: kPopUpColor)),
                ],
              ),
            );
          }
          Widget evalBar(bool allowFallback) => EvaluationBarWidgetForGames(
            width: h,
            height: w,
            fen: f,
            playerView: PlayerView.gridView,
            allowStockfishFallback: allowFallback,
            showText: false,
          );
          return RotatedBox(
            quarterTurns: 1,
            child: DesktopEvalMidpoint(
              child:
                  scrollGated
                      ? _ScrollGatedEvalFallback(
                        fen: f,
                        allowed: allowStockfishFallback,
                        builder:
                            (context, allowFallback) => evalBar(allowFallback),
                      )
                      : evalBar(allowStockfishFallback),
            ),
          );
        },
      ),
    );
  }
}

/// One player's half of the list row's scoreboard, mirrored about the
/// result: from the result outward it reads Elo, colour mark (match play),
/// flag, title and name, and a running clock just past the name. The left
/// half is the mirror image, its name right-aligned so it ends against its
/// own flag and rating, just as the right half's name starts against its
/// own. Every slot is fixed except the name, so flags, ratings and the
/// inner edge of every name line up down the list, whatever the title,
/// name length or game state. The winner's name is bold, the loser's
/// dimmed.
class _ListPlayerUnit extends StatelessWidget {
  const _ListPlayerUnit({
    required this.data,
    required this.isWhite,
    required this.columns,
    required this.mirrored,
  });

  final GameCardData data;
  final bool isWhite;
  final _ListColumns columns;

  /// True for the left half: its parts run toward the result on the right.
  final bool mirrored;

  @override
  Widget build(BuildContext context) {
    final name = desktopTablePlayerValue(
      isWhite ? data.whiteName : data.blackName,
    );
    final title = (isWhite ? data.whiteTitle : data.blackTitle).trim();
    final result = _resultFor(data, isWhite: isWhite);
    final lost = data.status.isFinished && result == '0';
    final won = data.status.isFinished && result == '1';
    final clock = _listClock(data, isWhite: isWhite, base: _kListText);

    // The clock rides on the name's outer side, so it belongs to its
    // player and stays clear of the rating. It never moves a column: the
    // name gives way to it inside the fixed name slot.
    final clockParts = <Widget>[
      if (clock != null) ...[
        if (!mirrored) const SizedBox(width: _ListColumns.clockGap),
        clock,
        if (mirrored) const SizedBox(width: _ListColumns.clockGap),
      ],
    ];
    final identity = Row(
      mainAxisAlignment:
          mirrored ? MainAxisAlignment.end : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        if (mirrored) ...clockParts,
        if (columns.showTitle && title.isNotEmpty) ...[
          DesktopPlainPlayerTitle(
            title: title,
            compact: true,
            color: kPrimaryColor,
          ),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: DesktopCompactPlayerNameText(
            name: name,
            textAlign: mirrored ? TextAlign.right : TextAlign.left,
            style: _kListText.copyWith(
              color: lost ? kWhiteColor.withValues(alpha: 0.55) : kWhiteColor,
              fontWeight: won ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
        ),
        if (!mirrored) ...clockParts,
      ],
    );

    // Listed from the result outward; the left half reverses it.
    final outward = <Widget>[
      if (columns.showElo) ...[
        _ListEloCell(
          rating: _ratingFor(data, isWhite: isWhite),
          alignEnd: mirrored,
        ),
        const SizedBox(width: _ListColumns.eloGap),
      ],
      if (columns.hasMark) ...[
        MatchPlayColorMark(isWhite: isWhite),
        const SizedBox(width: _ListColumns.markGap),
      ],
      BackfilledFederationFlag(
        federation: isWhite ? data.whiteFederation : data.blackFederation,
        fideId: isWhite ? data.whiteFideId : data.blackFideId,
        width: _ListColumns.flagWidth,
        height: 14,
        borderRadius: BorderRadius.circular(2),
      ),
      const SizedBox(width: _ListColumns.flagGap),
      Expanded(child: identity),
    ];
    return Row(children: mirrored ? outward.reversed.toList() : outward);
  }
}

/// A running game's clock for one side, as plain figures: the side to move
/// in the accent, the other muted. Null when the game is not running.
/// [base] sets the size and line metrics (the list row passes its shared
/// text style so the figures sit on the row's baseline).
Widget? _listClock(
  GameCardData data, {
  required bool isWhite,
  TextStyle base = const TextStyle(fontSize: 12),
}) {
  if (data.status.isFinished || !data.hasStarted) return null;
  final clockSeconds =
      isWhite ? data.whiteClockSeconds : data.blackClockSeconds;
  final clockCentiseconds =
      isWhite ? data.whiteClockCentiseconds : data.blackClockCentiseconds;
  if (clockSeconds == null &&
      clockCentiseconds <= 0 &&
      data.lastMoveTime == null) {
    return null;
  }
  final onMove =
      data.activePlayer != null &&
      ((isWhite && data.activePlayer == Side.white) ||
          (!isWhite && data.activePlayer == Side.black));
  final running = onMove && data.lastMoveTime != null;
  return RepaintBoundary(
    child: AtomicCountdownText(
      clockSeconds: clockSeconds,
      clockCentiseconds: clockCentiseconds,
      lastMoveTime: data.lastMoveTime,
      isActive: running,
      style: base.copyWith(
        color: running ? kPrimaryColor : kWhiteColor.withValues(alpha: 0.55),
        fontWeight: FontWeight.w700,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
  );
}

class _CompactLayout extends StatefulWidget {
  const _CompactLayout({
    required this.data,
    required this.selected,
    this.lockedReason,
  });
  final GameCardData data;
  final bool selected;
  final String? lockedReason;

  @override
  State<_CompactLayout> createState() => _CompactLayoutState();
}

class _CompactLayoutState extends State<_CompactLayout>
    with DeferredPointerStateMixin<_CompactLayout> {
  bool _hovered = false;

  void _setHovered(bool hovered) {
    if (_hovered != hovered) {
      setStateAfterPointerEvent(() => _hovered = hovered);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Card view: the pairing read at a glance, with what the list cannot
    // fit in one line. The two players stacked (top as on the board), each
    // result pinned to the card's right edge, and the opening underneath.
    // No eval rail: at card size its dark half vanished into the fill and
    // left a stray white sliver on the edge. The list's eval column and the
    // grid's board rail carry the evaluation.
    final data = widget.data;
    final locked = widget.lockedReason != null;
    final topIsWhite = _gridTopIsWhite(data);
    final edge =
        widget.selected
            ? kPrimaryColor.withValues(alpha: 0.96)
            : _hovered
            ? kWhiteColor.withValues(alpha: 0.16)
            : kGameCardEdgeColor;
    final fill =
        widget.selected
            ? Color.alphaBlend(
              kPrimaryColor.withValues(alpha: 0.06),
              kBlack2Color,
            )
            : _hovered
            ? kGameListRowHoverColor
            : kBlack2Color;
    final opening = desktopTableDisplayValue(data.openingName);
    return MouseRegion(
      onEnter: (_) {
        if (!scrollHoverSuppressed) _setHovered(true);
      },
      onHover: (_) {
        if (!_hovered && !scrollHoverSuppressed) _setHovered(true);
      },
      onExit: (_) => _setHovered(false),
      child: SizedBox(
        height: _kCompactTileHeight,
        child: DecoratedBox(
          // The edge is a foreground stroke over a constant inset, so the
          // 2 px selected ring never shifts the content.
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: edge, width: widget.selected ? 2 : 1),
          ),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Padding(
              // One inset on every side, so text never runs to the edge.
              padding: const EdgeInsets.symmetric(
                horizontal: _kCompactCardInsetX,
                vertical: _kCompactCardPadding,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: DesktopDesaturated(
                      enabled: locked,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _CardPlayerLine(
                            data: data,
                            isWhite: topIsWhite,
                            locked: locked,
                          ),
                          const SizedBox(height: 7),
                          _CardPlayerLine(
                            data: data,
                            isWhite: !topIsWhite,
                            locked: locked,
                          ),
                          const Spacer(),
                          // The slot is held when there is no opening, so
                          // the players sit at the same height in every card.
                          SizedBox(
                            height: 14,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    opening,
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: kWhiteColor.withValues(alpha: 0.5),
                                      fontSize: 11,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                                if (!data.status.isFinished &&
                                    data.hasStarted) ...[
                                  const SizedBox(width: 8),
                                  const Text(
                                    'Live',
                                    style: TextStyle(
                                      color: kGreenColor2,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      height: 1.2,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (widget.lockedReason case final reason?) ...[
                    const SizedBox(width: 10),
                    DesktopLockGlyph(reason: reason),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One player in the card view: flag, title, name and a muted rating, then
/// the clock while it runs or the result as a plain figure in a fixed slot
/// pinned to the right edge, so the figures of both lines, and of every
/// card in a column, share one right edge. The winner reads
/// bright and bold, the loser dims; no coloured badges.
class _CardPlayerLine extends StatelessWidget {
  const _CardPlayerLine({
    required this.data,
    required this.isWhite,
    required this.locked,
  });

  final GameCardData data;
  final bool isWhite;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final name = desktopTablePlayerValue(
      isWhite ? data.whiteName : data.blackName,
    );
    final title = isWhite ? data.whiteTitle : data.blackTitle;
    final rating = _ratingFor(data, isWhite: isWhite);
    final result = _resultFor(data, isWhite: isWhite);
    final finished = data.status.isFinished;
    final won = finished && result == '1';
    final lost = finished && result == '0';
    final clock = _listClock(data, isWhite: isWhite);
    final nameColor = lost ? kWhiteColor.withValues(alpha: 0.55) : kWhiteColor;
    final resultColor =
        won
            ? kWhiteColor
            : lost
            ? kWhiteColor.withValues(alpha: 0.4)
            : kWhiteColor70;
    return SizedBox(
      height: 18,
      child: Row(
        children: [
          if (data.matchPlayAnchorIsWhite != null) ...[
            MatchPlayColorMark(isWhite: isWhite),
            const SizedBox(width: 6),
          ],
          BackfilledFederationFlag(
            federation: isWhite ? data.whiteFederation : data.blackFederation,
            fideId: isWhite ? data.whiteFideId : data.blackFideId,
            width: 18,
            height: 12,
            borderRadius: BorderRadius.circular(2),
          ),
          const SizedBox(width: 8),
          if (title.isNotEmpty) ...[
            DesktopPlainPlayerTitle(
              title: title,
              compact: true,
              color: locked ? kWhiteColor70 : kPrimaryColor,
            ),
            const SizedBox(width: 5),
          ],
          // Name and rating share one Expanded slot, so whatever their
          // length the clock and result after it sit on the card's right
          // edge. (A Flexible name beside a Spacer split the free space
          // between them and moved the result with every name.)
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: DesktopCompactPlayerNameText(
                    name: name,
                    style: TextStyle(
                      color: nameColor,
                      fontSize: 13,
                      fontWeight: won ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ),
                // A running clock needs the room; the rating yields to it.
                if (rating > 0 && clock == null) ...[
                  const SizedBox(width: 6),
                  Text(
                    '$rating',
                    maxLines: 1,
                    style: TextStyle(
                      color: kWhiteColor.withValues(alpha: 0.45),
                      fontSize: 11.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (clock != null) ...[const SizedBox(width: 8), clock],
          if (result.isNotEmpty) ...[
            const SizedBox(width: 8),
            SizedBox(
              width: 18,
              child: Text(
                result,
                maxLines: 1,
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: resultColor,
                  fontSize: 13,
                  fontWeight: won ? FontWeight.w800 : FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Limit the phone pairing and large-board typography to tournament Games.
/// The board's game rail and the Home preview have their own sizing.
class PhoneTournamentCards extends InheritedWidget {
  const PhoneTournamentCards({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PhoneTournamentCards>() !=
      null;

  @override
  bool updateShouldNotify(PhoneTournamentCards oldWidget) => false;
}

/// The phone card's 60-point player strip and 24-point clock strip.
/// The same result, eval, match identity and clock sources feed all modes.
class _PhonePairing extends StatelessWidget {
  const _PhonePairing({
    required this.data,
    required this.selected,
    required this.showEvaluationBar,
    required this.allowStockfishFallback,
    this.lockedReason,
  });

  final GameCardData data;
  final bool selected;
  final bool showEvaluationBar;
  final bool allowStockfishFallback;
  final String? lockedReason;

  Widget _player(bool white) {
    final name = desktopTablePlayerValue(
      white ? data.whiteName : data.blackName,
    );
    final title = white ? data.whiteTitle : data.blackTitle;
    final rating = _ratingFor(data, isWhite: white);
    return Expanded(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            name.isEmpty
                ? 'Unknown'
                : desktopCompactPlayerNameParts(name).displayLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: kWhiteColor,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 5,
              children: [
                if (data.matchPlayAnchorIsWhite != null)
                  MatchPlayColorMark(isWhite: white),
                BackfilledFederationFlag(
                  federation:
                      white ? data.whiteFederation : data.blackFederation,
                  fideId: white ? data.whiteFideId : data.blackFideId,
                  width: 16,
                  height: 12,
                  borderRadius: BorderRadius.circular(2),
                ),
                if (title.isNotEmpty)
                  DesktopPlainPlayerTitle(
                    title: title,
                    compact: true,
                    color: kPrimaryColor,
                  ),
                if (rating > 0)
                  Text(
                    '$rating',
                    style: const TextStyle(fontSize: 12, color: kWhiteColor70),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final left = _firstSideIsWhite(data);
    final move = data.lastMove?.trim() ?? '';
    final running = data.hasStarted && !data.status.isFinished;
    final opening = desktopTableDisplayValue(data.openingName);
    final footer =
        (running || opening.isEmpty) && move.isNotEmpty
            ? move
            : opening.isNotEmpty
            ? opening
            : data.status.isFinished
            ? 'Finished'
            : 'Upcoming';
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: kBlack2Color,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? kPrimaryColor : kDividerColor),
        ),
        child: DesktopDesaturated(
          enabled: lockedReason != null,
          child: Column(
            children: [
              Expanded(
                child: Container(
                  margin: const EdgeInsets.all(1),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: const BoxDecoration(
                    color: kBlack3Color,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(9),
                    ),
                  ),
                  child: Row(
                    children: [
                      _player(left),
                      Expanded(
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child:
                                lockedReason != null
                                    ? DesktopLockGlyph(reason: lockedReason!)
                                    : running && showEvaluationBar
                                    ? _ListEval(
                                      data: data,
                                      allowStockfishFallback:
                                          allowStockfishFallback,
                                    )
                                    : _ListResult(data: data),
                          ),
                        ),
                      ),
                      _player(!left),
                    ],
                  ),
                ),
              ),
              SizedBox(
                height: 24,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (running)
                      Expanded(
                        child: Center(child: _listClock(data, isWhite: left)),
                      ),
                    Expanded(
                      child: Text(
                        footer,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                        style: const TextStyle(
                          color: kWhiteColor70,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (running)
                      Expanded(
                        child: Center(child: _listClock(data, isWhite: !left)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Today's miniature boards and tournament grid share half-phone identities.
class PhonePreviewGrid extends InheritedWidget {
  const PhonePreviewGrid({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PhonePreviewGrid>() != null;

  @override
  bool updateShouldNotify(PhonePreviewGrid oldWidget) => false;
}

class _GridLayout extends StatelessWidget {
  const _GridLayout({
    required this.data,
    required this.selected,
    required this.allowStockfishFallback,
    required this.showEvaluationBar,
    this.lockedReason,
  });
  final GameCardData data;
  final bool selected;
  final bool allowStockfishFallback;
  final bool showEvaluationBar;
  final String? lockedReason;

  @override
  Widget build(BuildContext context) {
    final miniature = PhonePreviewGrid.of(context);
    final largePhone = !miniature && PhoneTournamentCards.of(context);
    final inset = miniature ? 6.0 : _kGridCardPadding;
    return MotionCard(
      borderRadius: 12,
      // Hover eases fill and border from the [MotionCard]'s own 140 ms
      // easeOutCubic intensity, the one that drives its shadow, so it reads as
      // one motion and needs no second hover region or tween. Selection stays
      // immediate.
      hoverBuilder:
          (context, hover, content) => Container(
            decoration: BoxDecoration(
              color:
                  selected
                      ? kBlack3Color
                      : Color.lerp(kBlack2Color, kBlack3Color, hover),
              borderRadius: BorderRadius.circular(12),
              // Selection keeps a persistent shadow; hover/press shadow is
              // owned by the [MotionCard] dock.
              boxShadow:
                  selected
                      ? [
                        BoxShadow(
                          color: kPrimaryColor.withValues(alpha: 0.18),
                          blurRadius: 8,
                          spreadRadius: 0.5,
                        ),
                      ]
                      : null,
              border: Border.all(
                color:
                    selected
                        ? kPrimaryColor.withValues(alpha: 0.96)
                        : Color.lerp(
                          kDividerColor,
                          kPrimaryColor.withValues(alpha: 0.16),
                          hover,
                        )!,
                width: selected ? 2 : 1,
              ),
            ),
            // Only the shell eases per frame; [content] is the card body in
            // the MotionCard's repaint boundary, so it stays cached.
            child: content,
          ),
      child: Padding(
        // Vertical only: the rows pad themselves, and the board area spans
        // the card's full inner width so a lock can sit centred in the
        // gutter beside the board.
        padding: EdgeInsets.symmetric(vertical: inset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: DesktopDesaturated(
                enabled: lockedReason != null,
                child: _PlayerRow(
                  data: data,
                  isWhite: _gridTopIsWhite(data),
                  result: _resultFor(data, isWhite: _gridTopIsWhite(data)),
                  compact: !largePhone,
                  locked: lockedReason != null,
                ),
              ),
            ),
            SizedBox(height: miniature ? 5 : 10),
            Expanded(
              // Build the eval-bar + board-preview square *off the cell
              // width*, not via AspectRatio inside the Expanded. The
              // AspectRatio approach NaN'd during GridView.shrinkWrap's
              // intrinsic-sizing pass: the parent column hands its
              // Expanded child unbounded height for intrinsic-dry
              // layout, AspectRatio of 1 then returns infinity ×
              // infinity, the inner LayoutBuilder receives
              // maxHeight=infinity, the eval bar's `whiteHeight = ratio
              // × infinity` collapses to NaN, and every constraint
              // downstream goes NaN. Reading `maxWidth` first (always
              // finite for a grid cell from
              // SliverGridDelegateWithFixedCrossAxisCount) and forcing
              // a square via SizedBox keeps the chain finite.
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // The board still fits inside the side padding the
                  // player rows use.
                  final w = constraints.maxWidth - 2 * inset;
                  final h = constraints.maxHeight;
                  if (!w.isFinite || w <= 0) {
                    return const SizedBox.shrink();
                  }
                  // Defensive: if maxHeight isn't finite (shrink-wrap
                  // intrinsic pass), fall back to the cell width so
                  // the square still has a valid size. The parent
                  // re-lays-out with finite constraints on the next
                  // pass; this just keeps us from emitting NaN.
                  final hSafe = h.isFinite ? h : w;
                  final side = math.min(w, hSafe);
                  if (!side.isFinite || side <= 0) {
                    return const SizedBox.shrink();
                  }
                  final railWidth = showEvaluationBar ? 14.0 : 0.0;
                  final boardSide = math.min(w - railWidth, hSafe);
                  if (!boardSide.isFinite || boardSide <= 0) {
                    return const SizedBox.shrink();
                  }
                  final board = Center(
                    child: SizedBox(
                      width: boardSide + railWidth,
                      height: boardSide,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (showEvaluationBar)
                              // Give the mini-board eval rail enough
                              // left-side width for readable numeric
                              // labels. The earlier 8px sliver made the
                              // top readout effectively disappear in dense
                              // tournament grids.
                              SizedBox(
                                width: railWidth,
                                height: boardSide,
                                child: _EvalRail(
                                  fen: data.fen,
                                  width: railWidth,
                                  height: boardSide,
                                  view: PlayerView.gridView,
                                  flipped: _gridTopIsWhite(data),
                                  allowStockfishFallback:
                                      allowStockfishFallback,
                                ),
                              ),
                            Expanded(
                              child: _BoardPreview(
                                data: data,
                                // The names sit on the board's edges, so
                                // the board turns with them.
                                flipped: _gridTopIsWhite(data),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                  final reason = lockedReason;
                  if (reason == null) return board;
                  // Centred in the empty gutter between the board and the
                  // card's right edge: no text, badge or square is there.
                  final gutter =
                      (constraints.maxWidth - boardSide - railWidth) / 2;
                  const lockSize = 14.0;
                  return Stack(
                    children: [
                      DesktopDesaturated(enabled: true, child: board),
                      if (gutter >= lockSize + 6)
                        Positioned(
                          top: 0,
                          bottom: 0,
                          right: 0,
                          width: gutter,
                          child: Center(
                            child: DesktopLockGlyph(
                              reason: reason,
                              size: lockSize,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            SizedBox(height: miniature ? 5 : 10),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: DesktopDesaturated(
                enabled: lockedReason != null,
                child: _PlayerRow(
                  data: data,
                  isWhite: !_gridTopIsWhite(data),
                  result: _resultFor(data, isWhite: !_gridTopIsWhite(data)),
                  compact: !largePhone,
                  locked: lockedReason != null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Side-rail eval bar that gracefully degrades when no FEN is available
/// (50/50 placeholder split, matching the in-board eval bar).
class _EvalRail extends StatelessWidget {
  const _EvalRail({
    required this.fen,
    required this.width,
    required this.height,
    required this.view,
    this.flipped = false,
    this.allowStockfishFallback = true,
  });

  final String? fen;
  final double width;
  final double height;
  final PlayerView view;

  /// White's share on top, matching a board drawn from Black's side.
  final bool flipped;

  /// When false, the evaluation bar suppresses local Stockfish fallback while
  /// keeping cached / server-resolved evaluations. Used to avoid kicking off
  /// engine analyses for cards the user is rapidly scrolling past.
  final bool allowStockfishFallback;

  @override
  Widget build(BuildContext context) {
    final f = fen;
    // Defensive: an invalid (NaN / non-positive / infinite) height fed
    // to EvaluationBarWidgetForGames cascades NaN through the inner
    // Stack's `whiteHeight = ratio × height` math. Bail to the static
    // placeholder split so the layout pass never emits NaN constraints.
    final hOk = width.isFinite && width > 0 && height.isFinite && height > 0;
    if (!hOk || f == null || f.isEmpty) {
      return const DesktopEvalMidpoint(child: _NoEvalSplit());
    }
    return _ScrollGatedEvalFallback(
      fen: f,
      allowed: allowStockfishFallback,
      builder:
          (context, allowFallback) => EvaluationBarWidgetForGames(
            width: width,
            height: height,
            fen: f,
            playerView: view,
            isFlipped: flipped,
            allowStockfishFallback: allowFallback,
            railDecorationBuilder: DesktopEvalMidpoint.behindLabel,
          ),
    );
  }
}

/// Applies the app-wide "a feed is scrolling" pause to one eval leaf.
///
/// Feeds pause live cards while they scroll so cards flying past do not start
/// local Stockfish work. That pause used to be part of every card's build
/// input, so each scroll start and stop rebuilt every mounted card in the
/// grid: players, clocks, mini board and all. It is read here instead, at the
/// eval leaf, and only changes what this leaf shows when it matters:
///
///  * an eval that already resolved through the Stockfish fallback keeps
///    showing it while scrolling, so the bar neither flickers nor rebuilds;
///  * a position with no eval yet waits for the scroll to settle before it
///    may start the engine, then this leaf alone rebuilds.
///
/// [allowed] is the card's own permission (visible tab, streaming on, not a
/// static preview); the pause can only narrow it.
class _ScrollGatedEvalFallback extends ConsumerStatefulWidget {
  const _ScrollGatedEvalFallback({
    required this.fen,
    required this.allowed,
    required this.builder,
  });

  final String fen;
  final bool allowed;
  final Widget Function(BuildContext context, bool allowFallback) builder;

  @override
  ConsumerState<_ScrollGatedEvalFallback> createState() =>
      _ScrollGatedEvalFallbackState();
}

class _ScrollGatedEvalFallbackState
    extends ConsumerState<_ScrollGatedEvalFallback> {
  bool _allowFallback = false;

  bool _decide({required bool paused}) {
    if (!widget.allowed) return false;
    if (!paused) return true;
    final provider = gameCardEvalWithStockfishFallbackProvider(widget.fen);
    // Only look at a fallback eval that already exists; reading one that
    // does not would create it and start the engine mid-scroll.
    return ref.exists(provider) && ref.read(provider).hasValue;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(liveGameCardsPausedProvider, (_, paused) {
      if (_decide(paused: paused) != _allowFallback) setState(() {});
    });
    _allowFallback = _decide(paused: ref.read(liveGameCardsPausedProvider));
    return widget.builder(context, _allowFallback);
  }
}

/// Static (non-interactive) chessground preview of a FEN. Used inside grid
/// game cards as the "second visual cue" beside the eval bar.
class _BoardPreview extends ConsumerWidget {
  const _BoardPreview({required this.data, required this.flipped});

  final GameCardData data;
  final bool flipped;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final localFen = data.fen?.trim();
    final hasLocalFen = isValidGameFen(localFen);
    final remoteFen =
        !hasLocalFen && data.canResolveRemoteFen
            ? ref
                .watch(_desktopGamebaseFinalFenProvider(data.id))
                .valueOrNull
                ?.trim()
            : null;
    // No played position yet (e.g. an upcoming round's pairings) → render the
    // natural starting position instead of an empty placeholder, matching the
    // mobile game card. A gamebase game still resolves its real final FEN above.
    final resolvedFen =
        isValidGameFen(remoteFen)
            ? remoteFen!
            : (hasLocalFen ? localFen! : _kStartFen);

    if (resolvedFen.isEmpty) {
      return Container(
        color: kBackgroundColor,
        alignment: Alignment.center,
        child: const Icon(
          Icons.hourglass_empty_rounded,
          color: kLightGreyColor,
          size: 18,
        ),
      );
    }
    // Pull the same colour scheme + piece set the main board uses so a
    // theme change in Settings re-skins these grid previews too.
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final likes = DesktopBoardLikeBadge.maybeOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Chessground takes a fixed `size` and renders square. Use the
        // shorter side so it always fits, and center inside the parent so
        // any extra vertical space stays balanced.
        final side = constraints.biggest.shortestSide;
        // Finished games get the toppled-king / dove endgame treatment;
        // ongoing games fall through to a plain board inside this widget.
        final board = DesktopEndgameBoard(
          size: side,
          fen: resolvedFen,
          orientation: flipped ? Side.black : Side.white,
          status: data.status,
          settings: settings,
          lastMove: _uciToMove(data.lastMove ?? ''),
        );
        if (likes == null) return Center(child: board);
        // The Likes ranking sets each game's count on its board's top-left
        // corner, as the phone does.
        final inset = (side * 0.025).clamp(2.0, 6.0);
        return Center(
          child: SizedBox.square(
            dimension: side,
            child: Stack(
              children: [
                board,
                Positioned(
                  top: inset,
                  left: inset,
                  child: DesktopLikeCountHeart(
                    likes: likes,
                    size: desktopLikeHeartSizeFor(side),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

Move? _uciToMove(String uci) {
  if (uci.length != 4 && uci.length != 5) {
    return null;
  }
  try {
    final from = Square.fromName(uci.substring(0, 2));
    final to = Square.fromName(uci.substring(2, 4));
    final promotion = uci.length == 5 ? Role.fromChar(uci[4]) : null;
    return NormalMove(from: from, to: to, promotion: promotion);
  } catch (_) {
    return null;
  }
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({
    required this.data,
    required this.isWhite,
    required this.result,
    this.compact = false,
    this.locked = false,
  });

  final GameCardData data;
  final bool isWhite;
  final String result; // '1', '0', '½', or empty while ongoing/unknown.
  final bool compact;

  /// Drawn inside a locked card: colour-coded title and result take the
  /// neutral tone, since their greyscaled hues fall below readable contrast.
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final name = isWhite ? data.whiteName : data.blackName;
    final fed = isWhite ? data.whiteFederation : data.blackFederation;
    final fideId = isWhite ? data.whiteFideId : data.blackFideId;
    final title = isWhite ? data.whiteTitle : data.blackTitle;
    final rating = isWhite ? data.whiteRating : data.blackRating;
    final displayName = desktopTablePlayerValue(name);
    final clockSeconds =
        isWhite ? data.whiteClockSeconds : data.blackClockSeconds;
    final clockCentiseconds =
        isWhite ? data.whiteClockCentiseconds : data.blackClockCentiseconds;
    final hasClockData =
        clockSeconds != null ||
        clockCentiseconds > 0 ||
        data.lastMoveTime != null;
    final isOngoing = !data.status.isFinished;
    final isOnMove =
        data.activePlayer != null &&
        ((isWhite && data.activePlayer == Side.white) ||
            (!isWhite && data.activePlayer == Side.black));
    final isClockRunning = isOngoing && isOnMove && data.lastMoveTime != null;

    if (PhonePreviewGrid.of(context)) {
      return MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.15,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (data.matchPlayAnchorIsWhite != null) ...[
                  MatchPlayColorMark(isWhite: isWhite),
                  const SizedBox(width: 4),
                ],
                BackfilledFederationFlag(
                  federation: fed,
                  fideId: fideId,
                  width: 15,
                  height: 11,
                  borderRadius: BorderRadius.circular(2),
                ),
                const SizedBox(width: 4),
                if (title.isNotEmpty) ...[
                  DesktopPlainPlayerTitle(
                    title: title,
                    compact: true,
                    color: kPrimaryColor,
                  ),
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: Text(
                    displayName.isEmpty
                        ? 'Unknown'
                        : desktopCompactPlayerNameParts(
                          displayName,
                        ).displayLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.2,
                      color: kWhiteColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(
              height: 20,
              child: Row(
                children: [
                  if (rating > 0)
                    Text(
                      '$rating',
                      style: const TextStyle(
                        color: kWhiteColor70,
                        fontSize: 11,
                      ),
                    ),
                  const Spacer(),
                  if (hasClockData && isOngoing)
                    _ClockPill(
                      clockSeconds: clockSeconds,
                      clockCentiseconds: clockCentiseconds,
                      lastMoveTime: data.lastMoveTime,
                      isActive: isClockRunning,
                      compact: true,
                    )
                  else if (result.isNotEmpty)
                    _ResultBadge(
                      label: result,
                      compact: true,
                      color: _resultBadgeColor(data.status, isWhite),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Row(
      children: [
        if (data.matchPlayAnchorIsWhite != null) ...[
          MatchPlayColorMark(isWhite: isWhite),
          const SizedBox(width: 6),
        ],
        BackfilledFederationFlag(
          federation: fed,
          fideId: fideId,
          width: compact ? 16 : 22,
          height: compact ? 11 : 15,
          borderRadius: BorderRadius.circular(3),
        ),
        const SizedBox(width: 8),
        if (title.isNotEmpty) ...[
          DesktopPlainPlayerTitle(
            title: title,
            compact: compact,
            color: locked ? kWhiteColor70 : kPrimaryColor,
          ),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Row(
            children: [
              // Board cards have room for the source's full player name.
              // Only the name yields when a narrow card needs space for the
              // adjacent recorded rating and the trailing clock/result.
              Flexible(
                child: Text(
                  displayName.isEmpty ? 'Unknown' : displayName,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: kWhiteColor,
                    fontSize: compact ? 11.5 : 14,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.05,
                  ),
                ),
              ),
              if (rating > 0) ...[
                const SizedBox(width: 4),
                Text(
                  '($rating)',
                  style: TextStyle(
                    color: kWhiteColor70,
                    fontSize: compact ? 10.5 : 12,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (hasClockData && isOngoing) ...[
          const SizedBox(width: 10),
          _ClockPill(
            clockSeconds: clockSeconds,
            clockCentiseconds: clockCentiseconds,
            lastMoveTime: data.lastMoveTime,
            isActive: isClockRunning,
            compact: compact,
          ),
        ],
        if (result.isNotEmpty) ...[
          const SizedBox(width: 10),
          _ResultBadge(
            label: result,
            compact: compact,
            color:
                locked
                    ? kWhiteColor70
                    : _resultBadgeColor(data.status, isWhite),
          ),
        ],
      ],
    );
  }
}

class _ClockPill extends StatelessWidget {
  const _ClockPill({
    required this.clockSeconds,
    required this.clockCentiseconds,
    required this.lastMoveTime,
    required this.isActive,
    required this.compact,
  });
  final int? clockSeconds;
  final int clockCentiseconds;
  final DateTime? lastMoveTime;
  final bool isActive;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final fg = isActive ? kPrimaryColor : kWhiteColor70;
    final pill = Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 7,
        vertical: compact ? 1.5 : 2.5,
      ),
      decoration: BoxDecoration(
        color:
            isActive
                ? kPrimaryColor.withValues(alpha: 0.08)
                : kBlack3Color.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color:
              isActive ? kPrimaryColor.withValues(alpha: 0.42) : kDividerColor,
          width: 0.7,
        ),
      ),
      child: AtomicCountdownText(
        clockSeconds: clockSeconds,
        clockCentiseconds: clockCentiseconds,
        lastMoveTime: lastMoveTime,
        isActive: isActive,
        style: TextStyle(
          color: fg,
          fontSize: compact ? 10 : 11.5,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
    // The running clock repaints every second. Its own layer keeps that
    // from repainting the whole card body (names, ratings, badges) with it;
    // an idle clock never repaints, so it adds no layer.
    return isActive ? RepaintBoundary(child: pill) : pill;
  }
}

class _ResultBadge extends StatelessWidget {
  const _ResultBadge({
    required this.label,
    required this.compact,
    required this.color,
  });
  final Color color;
  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: compact ? 24 : 30,
      height: compact ? 18 : 22,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.09),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: color.withValues(alpha: 0.28), width: 0.8),
        ),
        child: Center(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: color,
              fontSize: compact ? 11 : 13,
              fontWeight: FontWeight.w800,
              height: 1.0,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

Color _resultBadgeColor(GameStatus status, bool isWhite) {
  if (status == GameStatus.draw) return kLightGreyColor;
  final won =
      isWhite ? status == GameStatus.whiteWins : status == GameStatus.blackWins;
  return won ? kPrimaryColor : kRedColor;
}

class _NoEvalSplit extends StatelessWidget {
  const _NoEvalSplit();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        Expanded(child: ColoredBox(color: kPopUpColor)),
        Expanded(child: ColoredBox(color: kWhiteColor)),
      ],
    );
  }
}

String _resultFor(GameCardData data, {required bool isWhite}) =>
    desktopGamePointsLabel(
      data.status,
      isWhite: isWhite,
      customPoints: isWhite ? data.whiteCustomPoints : data.blackCustomPoints,
    );

/// Whether the first side of a card (left / top line) is White. Always true
/// except for a match-play card whose side A has Black in this game.
bool _firstSideIsWhite(GameCardData data) =>
    data.matchPlayAnchorIsWhite ?? true;

/// Grid cards put names on the board's edges: Black on top as always, side A
/// on top in match play (with the board turned to match).
bool _gridTopIsWhite(GameCardData data) => data.matchPlayAnchorIsWhite ?? false;

/// Per-layout tile sizing for [DesktopGameCardsFlow].
///
/// Compact and list render in a responsive multi-column grid instead of
/// full-width vertical strips. The available pane width determines how many
/// readable cards fit, including a single column in narrow panes.
/// List rows span the full width: one column at any pane size.
const double _kListTileTargetWidth = 1e6;
const double _kListTileHeight = 40;

/// Card view tiles: at least 280 px wide, two stacked player lines and the
/// opening underneath.
const double _kCompactTileTargetWidth = 280;
const double _kCompactTileHeight = 84;
const double _kCompactCardPadding = 11;
const double _kCompactCardInsetX = 14;

/// Card edge and list-row hover, shared by the card and list views.
const Color kGameCardEdgeColor = Color(0xFF2A2A2D);
const Color kGameListRowHoverColor = Color(0xFF202023);
const Color _kGameListDividerColor = Color(0xFF222225);

/// Vertical padding inside a list panel, above the first row and below the
/// last.
const double kGameListPanelPadding = 4;

/// Marks a subtree whose list rows sit inside one shared panel, so each row
/// draws flat (the panel is the card) instead of as its own card.
class DesktopGameListPanelScope extends InheritedWidget {
  const DesktopGameListPanelScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<DesktopGameListPanelScope>() !=
      null;

  @override
  bool updateShouldNotify(DesktopGameListPanelScope oldWidget) => false;
}

/// The list view's panel: one card holding every row (Home v3).
const BoxDecoration kDesktopGameListPanelDecoration = BoxDecoration(
  color: kBlack2Color,
  borderRadius: BorderRadius.all(Radius.circular(12)),
  border: Border.fromBorderSide(BorderSide(color: kGameCardEdgeColor)),
);

/// A hairline above every list row but the first.
Widget desktopGameListRowDivider(int index, Widget row) {
  if (index == 0) return row;
  return DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: _kGameListDividerColor)),
    ),
    child: row,
  );
}

const double _kGridTileTargetWidth = 280;

/// Responsive multi-column flow for [DesktopGameCard]s. Replaces the legacy
/// full-width `ListView.builder` host that all compact/list panes used to
/// share — game cards now sit in tile rows whose column count adapts to the
/// container's max width.
///
/// Grid mode keeps the original square-aspect tiles. List and compact modes
/// switch to fixed `mainAxisExtent` rows whose tile width is driven by
/// [_kListTileTargetWidth] / [_kCompactTileTargetWidth]. When [embedded] is
/// true the flow is rendered inside a parent scrollable (e.g. the rounds
/// list in `TournamentGamesView`) and shrink-wraps with a no-op scroll
/// physics; otherwise it owns its own scroll position.
/// Sizing knobs the flow uses internally — also exposed so a caller
/// with bounded vertical space (e.g. the tournament For You strip)
/// can compute its own cols × rows capacity and pre-truncate the
/// itemCount it hands the flow.
@immutable
class DesktopGameCardsFlowMetrics {
  const DesktopGameCardsFlowMetrics({
    required this.targetWidth,
    required this.tileHeight,
    required this.spacing,
  });

  final double targetWidth;
  final double tileHeight;
  final double spacing;
}

class DesktopGameCardsFlow extends StatelessWidget {
  const DesktopGameCardsFlow({
    super.key,
    required this.layout,
    required this.itemCount,
    required this.itemBuilder,
    this.padding,
    this.scrollController,
    this.embedded = false,
    this.onColumnsResolved,
  });

  final DesktopCardLayout layout;
  final int itemCount;
  final Widget Function(BuildContext context, int index) itemBuilder;
  final EdgeInsetsGeometry? padding;
  final ScrollController? scrollController;

  /// When true, render inside a parent scrollable: shrink-wrap and disable
  /// our own scroll physics so the outer view drives scrolling.
  final bool embedded;

  /// Fired during layout with the column count this flow resolved for the
  /// current width. Keyboard-focus hosts point this at a mutable field so
  /// ArrowUp/ArrowDown can stride by exactly the on-screen column count —
  /// the callback runs in the layout phase, so it must only stash the value,
  /// never call setState.
  final ValueChanged<int>? onColumnsResolved;

  /// Column count this flow would render at [width] for [layout]. Mirrors the
  /// `crossAxisCount` math in [build] so callers can compute the same grid
  /// stride without waiting for a layout pass.
  static int columnCountForWidth(DesktopCardLayout layout, double width) {
    final metrics = metricsFor(layout);
    if (!width.isFinite || width <= 0) return 1;
    return math.max(
      1,
      ((width + metrics.spacing) / (metrics.targetWidth + metrics.spacing))
          .floor(),
    );
  }

  static DesktopGameCardsFlowMetrics metricsFor(DesktopCardLayout layout) {
    switch (layout) {
      case DesktopCardLayout.compact:
        return const DesktopGameCardsFlowMetrics(
          targetWidth: _kCompactTileTargetWidth,
          tileHeight: _kCompactTileHeight,
          spacing: 10,
        );
      case DesktopCardLayout.list:
        // Rows share one panel; dividers, not gaps, separate them.
        return const DesktopGameCardsFlowMetrics(
          targetWidth: _kListTileTargetWidth,
          tileHeight: _kListTileHeight,
          spacing: 0,
        );
      case DesktopCardLayout.grid:
        return const DesktopGameCardsFlowMetrics(
          targetWidth: _kGridTileTargetWidth,
          tileHeight: _kGridTileTargetWidth, // square-ish; aspect handles it
          spacing: 8,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth =
            constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : MediaQuery.of(context).size.width;

        final padInsets = padding?.resolve(Directionality.of(context));
        final innerWidth =
            (maxWidth - (padInsets?.left ?? 0) - (padInsets?.right ?? 0))
                .clamp(0.0, double.infinity)
                .toDouble();

        final metrics = metricsFor(layout);
        final double? mainAxisExtent =
            layout == DesktopCardLayout.grid ? null : metrics.tileHeight;
        const aspect = 0.95;

        final columns = columnCountForWidth(layout, innerWidth);
        onColumnsResolved?.call(columns);

        final delegate =
            mainAxisExtent != null
                ? SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: metrics.spacing,
                  crossAxisSpacing: metrics.spacing,
                  mainAxisExtent: mainAxisExtent,
                )
                : SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: metrics.spacing,
                  crossAxisSpacing: metrics.spacing,
                  childAspectRatio: aspect,
                );

        // Embedded grids sit inside an outer scroll view and never scroll
        // themselves. Plain rows lay out the same cells without a second
        // viewport and sliver grid per section, which made every section
        // scrolled into view expensive (web profile: ~10% of a feed scroll).
        if (embedded) {
          final spacing = metrics.spacing;
          final cellWidth =
              ((innerWidth - spacing * (columns - 1)) / columns)
                  .clamp(0.0, double.infinity)
                  .toDouble();
          final cellHeight = mainAxisExtent ?? cellWidth / aspect;
          final rows = (itemCount / columns).ceil();
          if (layout == DesktopCardLayout.list) {
            // One panel holds every row; hairlines separate them. The
            // panel wraps its rows instead of filling a tight-height
            // host: Home's event row is sized for five rows, and a
            // one-game section must collapse to its single row rather
            // than stretch the panel into a tall empty box.
            return Padding(
              padding: padding ?? EdgeInsets.zero,
              child: DesktopGameListPanelScope(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: DecoratedBox(
                    decoration: kDesktopGameListPanelDecoration,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: kGameListPanelPadding,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        // Rows span the panel's full width.
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < itemCount; i++)
                            SizedBox(
                              height: cellHeight,
                              child: desktopGameListRowDivider(
                                i,
                                itemBuilder(context, i),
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
          return Padding(
            padding: padding ?? EdgeInsets.zero,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var row = 0; row < rows; row++) ...[
                  if (row > 0) SizedBox(height: spacing),
                  SizedBox(
                    height: cellHeight,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var col = 0; col < columns; col++) ...[
                          if (col > 0) SizedBox(width: spacing),
                          Expanded(
                            child:
                                row * columns + col < itemCount
                                    ? itemBuilder(context, row * columns + col)
                                    : const SizedBox.shrink(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          );
        }

        if (layout == DesktopCardLayout.list) {
          return DesktopGameListPanelScope(
            child: DecoratedBox(
              decoration: kDesktopGameListPanelDecoration,
              child: ListView.builder(
                controller: scrollController,
                padding: (padding ?? EdgeInsets.zero).add(
                  const EdgeInsets.symmetric(vertical: kGameListPanelPadding),
                ),
                itemExtent: metrics.tileHeight,
                itemCount: itemCount,
                itemBuilder:
                    (context, i) =>
                        desktopGameListRowDivider(i, itemBuilder(context, i)),
              ),
            ),
          );
        }
        return GridView.builder(
          controller: embedded ? null : scrollController,
          padding: padding,
          shrinkWrap: embedded,
          physics:
              embedded
                  ? const NeverScrollableScrollPhysics()
                  : (scrollController != null
                      ? const AlwaysScrollableScrollPhysics()
                      : null),
          itemCount: itemCount,
          gridDelegate: delegate,
          itemBuilder: itemBuilder,
        );
      },
    );
  }
}

/// Sliver form of an embedded [DesktopGameCardsFlow], for card sections that
/// live directly in a [CustomScrollView].
///
/// The embedded flow lays a section out as plain rows, so a section scrolled
/// into view mounted every one of its cards (mini board, live subscription,
/// eval reads, hover state) in a single frame. This builds only the cards in
/// and near the viewport, with the same column math, spacing and cell size.
class DesktopGameCardsSliverFlow extends StatelessWidget {
  const DesktopGameCardsSliverFlow({
    super.key,
    required this.layout,
    required this.itemCount,
    required this.itemBuilder,
    this.padding,
    this.onColumnsResolved,
  });

  final DesktopCardLayout layout;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final EdgeInsetsGeometry? padding;

  /// See [DesktopGameCardsFlow.onColumnsResolved]; runs during layout, so it
  /// must only stash the value.
  final ValueChanged<int>? onColumnsResolved;

  @override
  Widget build(BuildContext context) {
    final resolvedPadding =
        padding?.resolve(Directionality.of(context)) ?? EdgeInsets.zero;
    // Scrolling reruns the layout builder. Keep its delegate stable until
    // the parent rebuilds with a new item builder, count, or layout.
    final children = SliverChildBuilderDelegate(
      layout == DesktopCardLayout.list
          ? (context, i) =>
              desktopGameListRowDivider(i, itemBuilder(context, i))
          : itemBuilder,
      childCount: itemCount,
      // Only cards in the cache window should keep live subscriptions.
      addAutomaticKeepAlives: false,
    );
    return SliverPadding(
      padding: resolvedPadding,
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final metrics = DesktopGameCardsFlow.metricsFor(layout);
          final columns = DesktopGameCardsFlow.columnCountForWidth(
            layout,
            constraints.crossAxisExtent,
          );
          onColumnsResolved?.call(columns);
          final gridDelegate =
              layout == DesktopCardLayout.grid
                  ? SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: metrics.spacing,
                    crossAxisSpacing: metrics.spacing,
                    childAspectRatio: 0.95,
                  )
                  : SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: metrics.spacing,
                    crossAxisSpacing: metrics.spacing,
                    mainAxisExtent: metrics.tileHeight,
                  );
          if (layout == DesktopCardLayout.list) {
            // One panel holds every row; hairlines separate them.
            return DesktopGameListPanelScope(
              child: DecoratedSliver(
                decoration: kDesktopGameListPanelDecoration,
                sliver: SliverPadding(
                  padding: const EdgeInsets.symmetric(
                    vertical: kGameListPanelPadding,
                  ),
                  sliver: SliverFixedExtentList(
                    itemExtent: metrics.tileHeight,
                    delegate: children,
                  ),
                ),
              ),
            );
          }
          return SliverGrid(gridDelegate: gridDelegate, delegate: children);
        },
      ),
    );
  }
}
