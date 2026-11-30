import 'dart:math' as math;

import 'package:chessever/desktop/widgets/desktop_game_points.dart';

import 'package:dartchess/dartchess.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/consultation_pair_name.dart';
import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/desktop/widgets/table_display_value.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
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
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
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
        card = _CompactLayout(
          data: data,
          selected: selected,
          allowStockfishFallback: allowStockfishFallback,
          showEvaluationBar: showEvaluationBar,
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
        child: card,
      ),
    );

    if (payload == null) return tappable;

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
    required this.child,
  });

  final bool modifierOpensInBackground;
  final VoidCallback onOpenInBackground;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final ValueChanged<Offset>? onContextMenu;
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
            : '${data.whitePair?.shortLabel ?? _shortName(data.whiteName)} vs '
                '${data.blackPair?.shortLabel ?? _shortName(data.blackName)}';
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

  @override
  Widget build(BuildContext context) {
    // Editorial list card. Three pieces of furniture only: the position
    // (board + horizontal eval gauge), two clean player rows separated
    // by a hairline, and a tiny live pulse in the top-right corner when
    // the game is in play. No status text, no ECO chip, no footer.
    // Ambient state tint on the tile surface carries finished/live so
    // the eye sorts a flow without reading a single chip.
    // [hover] is the eased 0..1 hover progress; selection is never eased.
    final restFill = _tileBaseFill(data: widget.data, highlight: false);
    final hotFill = _tileBaseFill(data: widget.data, highlight: true);
    Color fillAt(double hover) =>
        widget.selected ? hotFill : Color.lerp(restFill, hotFill, hover)!;
    Color borderAt(double hover) =>
        widget.selected
            ? kPrimaryColor.withValues(alpha: 0.96)
            : Color.lerp(
              kDividerColor,
              kPrimaryColor.withValues(alpha: 0.14),
              hover,
            )!;
    final isLive = widget.data.hasStarted && !widget.data.status.isFinished;

    return MouseRegion(
      onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
      onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
      child: MotionCard(
        borderRadius: 12,
        // Hover eases fill and border on the same 140 ms easeOutCubic as
        // the [MotionCard] shadow, so it reads as one motion instead of a
        // snap beside a fade. Selection stays immediate.
        child: TweenAnimationBuilder<double>(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          tween: Tween<double>(end: _hovered ? 1 : 0),
          builder:
              (context, hover, content) => Container(
                decoration: BoxDecoration(
                  color: fillAt(hover),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: borderAt(hover),
                    width: widget.selected ? 2 : 1,
                  ),
                  // Selection keeps a persistent shadow; the hover/press shadow is
                  // now owned by the [MotionCard] dock above.
                  boxShadow:
                      widget.selected
                          ? [
                            BoxShadow(
                              color: kPrimaryColor.withValues(alpha: 0.16),
                              blurRadius: 8,
                              spreadRadius: 0.5,
                            ),
                          ]
                          : null,
                ),
                // Only the shell fill eases per frame; the card body stays cached.
                child: RepaintBoundary(child: content),
              ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(12, isLive ? 14 : 12, 12, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: SizedBox(
                          width: 88,
                          height: 88,
                          child: _BoardPreview(
                            data: widget.data,
                            flipped: false,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _CleanPlayerRow(
                              data: widget.data,
                              isWhite: _firstSideIsWhite(widget.data),
                            ),
                            const _TileHairline(),
                            _CleanPlayerRow(
                              data: widget.data,
                              isWhite: !_firstSideIsWhite(widget.data),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (isLive) ...[
                  if (widget.showEvaluationBar)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: _HorizontalEvalBar(
                        fen: widget.data.fen,
                        height: 3,
                        allowStockfishFallback: widget.allowStockfishFallback,
                      ),
                    ),
                  Positioned(
                    top: 8,
                    right: 10,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const _Pulse(color: kPrimaryColor),
                        const SizedBox(width: 6),
                        _LiveEvalScoreText(
                          fen: widget.data.fen,
                          allowStockfishFallback: widget.allowStockfishFallback,
                        ),
                      ],
                    ),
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

/// Tile background fill. Picks a subtle state-aware ambient tint on top
/// of the base kBlack2/kBlack3 surfaces — green for LIVE, primary for
/// finished — so cards advertise their state without a billboard pill.
/// The tints are 4–7% opacity so they read as atmosphere, not a stamp.
Color _tileBaseFill({required GameCardData data, required bool highlight}) {
  final base = highlight ? kBlack3Color : kBlack2Color;
  if (data.hasStarted && !data.status.isFinished) {
    return Color.alphaBlend(
      kPrimaryColor.withValues(alpha: highlight ? 0.045 : 0.025),
      base,
    );
  }
  if (data.status.isFinished) {
    return Color.alphaBlend(
      kPrimaryColor.withValues(alpha: highlight ? 0.025 : 0.012),
      base,
    );
  }
  return base;
}

/// Hairline divider with a transparent → divider → transparent gradient so
/// it reads as a typographic seam rather than a hard rule. Used between
/// the white/black player rows.
class _TileHairline extends StatelessWidget {
  const _TileHairline();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 1,
      margin: const EdgeInsets.symmetric(vertical: 3),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.transparent,
            kDividerColor.withValues(alpha: 0.65),
            kDividerColor.withValues(alpha: 0.65),
            Colors.transparent,
          ],
          stops: const [0.0, 0.18, 0.82, 1.0],
        ),
      ),
    );
  }
}

/// Editorial player row on list tiles. Three columns, generously
/// spaced: player name (large, white), rating (small, muted, tabular),
/// result digit (right-aligned, color-coded). No title chip,
/// no clock — they cluttered the tile and the user already has the
/// board to identify the position. Hairline divider between the two
/// rows is handled by the caller via [_TileHairline].
class _CleanPlayerRow extends StatelessWidget {
  const _CleanPlayerRow({required this.data, required this.isWhite});

  final GameCardData data;
  final bool isWhite;

  @override
  Widget build(BuildContext context) {
    final name = isWhite ? data.whiteName : data.blackName;
    final rating = isWhite ? data.whiteRating : data.blackRating;
    final fed = isWhite ? data.whiteFederation : data.blackFederation;
    final fideId = isWhite ? data.whiteFideId : data.blackFideId;
    final title = isWhite ? data.whiteTitle : data.blackTitle;
    final result = _resultFor(data, isWhite: isWhite);
    const nameColor = kWhiteColor;
    const nameStyle = TextStyle(
      color: nameColor,
      fontSize: 13.5,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.05,
      height: 1.15,
    );
    final pair = data.pairFor(isWhite: isWhite);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          if (data.matchPlayAnchorIsWhite != null) ...[
            MatchPlayColorMark(isWhite: isWhite),
            const SizedBox(width: 6),
          ],
          if (pair != null)
            // A consultation pair: every member with their own flag and
            // title, the last member's name the one that gives way.
            Expanded(
              child: DesktopConsultationPairName(
                pair: pair,
                style: nameStyle,
                titleStyle: desktopPlainPlayerTitleStyle(compact: true),
                flag: const ConsultationPairFlagSize(width: 18, height: 12),
              ),
            )
          else ...[
            BackfilledFederationFlag(
              federation: fed,
              fideId: fideId,
              width: 18,
              height: 12,
              borderRadius: BorderRadius.circular(2),
            ),
            if (title.isNotEmpty) ...[
              const SizedBox(width: 6),
              DesktopPlainPlayerTitle(title: title, compact: true),
            ],
            const SizedBox(width: 8),
            Expanded(
              child: DesktopCompactPlayerNameText(name: name, style: nameStyle),
            ),
          ],
          if (rating > 0) ...[
            const SizedBox(width: 8),
            Text(
              '$rating',
              style: const TextStyle(
                color: kLightGreyColor,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
          if (result.isNotEmpty) ...[
            const SizedBox(width: 10),
            _ResultBadge(
              label: result,
              compact: false,
              color: _resultBadgeColor(data.status, isWhite),
            ),
          ],
        ],
      ),
    );
  }
}

/// One side of the compact face-off tile. Name on top (large, white,
/// flips to kPrimaryColor when on move). Below the name sits a tight
/// meta line: federation flag, optional title chip, and rating in
/// small muted tabular numerals. Black mirrors right-aligned so the
/// two sides read as opposing teams.
class _CleanFaceOffBlock extends StatelessWidget {
  const _CleanFaceOffBlock({
    required this.data,
    required this.isWhite,
    required this.leading,
    this.locked = false,
  });

  final GameCardData data;
  final bool isWhite;

  /// The left block (aligned to the start). It is White's block except in
  /// match play, where it belongs to side A whatever colour A has.
  final bool leading;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final name = isWhite ? data.whiteName : data.blackName;
    final rating = isWhite ? data.whiteRating : data.blackRating;
    final fed = isWhite ? data.whiteFederation : data.blackFederation;
    final fideId = isWhite ? data.whiteFideId : data.blackFideId;
    final title = isWhite ? data.whiteTitle : data.blackTitle;
    const nameColor = kWhiteColor;
    final alignment =
        leading ? CrossAxisAlignment.start : CrossAxisAlignment.end;
    final textAlign = leading ? TextAlign.start : TextAlign.end;
    final mainAlign = leading ? MainAxisAlignment.start : MainAxisAlignment.end;
    final showColorMark = data.matchPlayAnchorIsWhite != null;
    final pair = data.pairFor(isWhite: isWhite);

    final meta = <Widget>[
      if (pair != null)
        // Each member's flag, in the order the names above read; the titles
        // sit with the names.
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, member) in pair.members.indexed) ...[
              if (index > 0) const SizedBox(width: 4),
              BackfilledFederationFlag(
                federation: member.fed ?? '',
                fideId: member.fideId,
                width: 16,
                height: 11,
                borderRadius: BorderRadius.circular(2),
              ),
            ],
          ],
        )
      else
        BackfilledFederationFlag(
          federation: fed,
          fideId: fideId,
          width: 16,
          height: 11,
          borderRadius: BorderRadius.circular(2),
        ),
      if (pair == null && title.isNotEmpty) ...[
        const SizedBox(width: 5),
        DesktopPlainPlayerTitle(
          title: title,
          compact: true,
          color: locked ? kWhiteColor70 : kPrimaryColor,
        ),
      ],
      if (rating > 0) ...[
        const SizedBox(width: 6),
        Text(
          '$rating',
          style: const TextStyle(
            color: kWhiteColor70,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ];

    const nameStyle = TextStyle(
      color: nameColor,
      fontSize: 14,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.05,
      height: 1.15,
    );
    final Widget nameText =
        pair != null
            ? DesktopConsultationPairName(
              pair: pair,
              style: nameStyle,
              titleStyle: desktopPlainPlayerTitleStyle(
                compact: true,
                color: locked ? kWhiteColor70 : kPrimaryColor,
              ),
              alignEnd: !leading,
            )
            : DesktopCompactPlayerNameText(
              name: name,
              textAlign: textAlign,
              style: nameStyle,
            );
    return Column(
      crossAxisAlignment: alignment,
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!showColorMark)
          nameText
        else
          // The mark mirrors with the block: on the outer edge of each side.
          Row(
            mainAxisAlignment: mainAlign,
            mainAxisSize: MainAxisSize.max,
            children: [
              if (leading) ...[
                MatchPlayColorMark(isWhite: isWhite),
                const SizedBox(width: 6),
              ],
              Flexible(child: nameText),
              if (!leading) ...[
                const SizedBox(width: 6),
                MatchPlayColorMark(isWhite: isWhite),
              ],
            ],
          ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: mainAlign,
          mainAxisSize: MainAxisSize.max,
          children: leading ? meta : meta.reversed.toList(growable: false),
        ),
      ],
    );
  }
}

/// Score panel anchored to the right edge of compact tiles. Renders the
/// composite final score ("1 – 0", "½ – ½") for finished games and a quiet
/// face-off placeholder before a game starts. Ongoing games leave this slot
/// blank because the top-right pulse/eval strip already carries live state;
/// showing a dash/minus there reads like a wrong result while play is active.
class _CompactScorePanel extends StatelessWidget {
  const _CompactScorePanel({required this.data, this.locked = false});
  final GameCardData data;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    if (data.status.isFinished) {
      // A greyscaled primary is too dim to read on a locked card, so the score
      // there is drawn in the neutral tone.
      final winning =
          locked
              ? kWhiteColor70
              : data.status == GameStatus.draw
              ? kLightGreyColor
              : kPrimaryColor;
      return _ScorePlate(label: _resultLabel(data), color: winning);
    }
    if (data.hasStarted) {
      return const SizedBox(width: 60);
    }
    return _ScorePlate(
      label: 'vs',
      color: kLightGreyColor.withValues(alpha: 0.55),
    );
  }
}

/// Standalone score readout used as the center column of the compact
/// face-off card. No box, no border, no background — just the text
/// (or dot) sitting on the tile surface. Constrained to a 60 px
/// minimum width so the score column stays visually stable down a
/// flow of mixed finished / live / unstarted rows.
class _ScorePlate extends StatelessWidget {
  const _ScorePlate({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 60),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: color,
          fontSize: 14,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.7,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Passive lightweight eval readout shown next to the live pulse:
/// e.g. "+0.34", "-1.2", or "M5". Watches the same provider chain as
/// [_HorizontalEvalBar] so there is no second engine call; loading /
/// error states collapse to an empty box (the pulse alone carries
/// the "this game is live" signal in that case).
class _LiveEvalScoreText extends ConsumerWidget {
  const _LiveEvalScoreText({
    required this.fen,
    this.allowStockfishFallback = true,
  });

  final String? fen;
  final bool allowStockfishFallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = fen?.trim();
    if (f == null || f.isEmpty) return const SizedBox.shrink();
    return _ScrollGatedEvalFallback(
      fen: f,
      allowed: allowStockfishFallback,
      builder: (context, allowFallback) => _score(ref, f, allowFallback),
    );
  }

  Widget _score(WidgetRef ref, String f, bool allowFallback) {
    final async =
        allowFallback
            ? ref.watch(gameCardEvalWithStockfishFallbackProvider(f))
            : ref.watch(gameCardEvalCacheOnlyProvider(f));
    return async.maybeWhen(
      data: (cloud) {
        final pv = cloud.pvs.firstOrNull;
        if (pv == null) return const SizedBox.shrink();
        final label = _formatEvalLabel(pv);
        if (label == null) return const SizedBox.shrink();
        return Text(
          label,
          style: const TextStyle(
            color: kLightGreyColor,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        );
      },
      orElse: () => const SizedBox.shrink(),
    );
  }
}

/// Passive centered eval-score strip pinned just under the top-edge
/// eval bar on compact tiles. Mirrored at the bottom edge by
/// [_LiveLastMoveStrip], so the two read as a paired top/bottom
/// supplemental annotation.
class _LiveTopInfoStrip extends StatelessWidget {
  const _LiveTopInfoStrip({
    required this.fen,
    this.allowStockfishFallback = true,
  });

  final String? fen;
  final bool allowStockfishFallback;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 12,
      child: Center(
        child: _LiveEvalScoreText(
          fen: fen,
          allowStockfishFallback: allowStockfishFallback,
        ),
      ),
    );
  }
}

/// Passive centered last-move strip pinned right above the bottom
/// edge of compact tiles. Pairs with [_LiveTopInfoStrip] so the two
/// supplemental lines sit mirrored — eval at the top, move at the
/// bottom — and stay clear of the central face-off row.
class _LiveLastMoveStrip extends StatelessWidget {
  const _LiveLastMoveStrip({required this.lastMove, required this.fen});
  final String? lastMove;
  final String? fen;

  @override
  Widget build(BuildContext context) {
    final raw = lastMove?.trim();
    if (raw == null || raw.isEmpty) return const SizedBox.shrink();
    final move = _lastMoveNotation(raw, fen);
    return SizedBox(
      height: 12,
      child: Center(
        child: Text(
          move,
          style: const TextStyle(
            color: kLightGreyColor,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.4,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

String? _formatEvalLabel(Pv pv) {
  if (pv.isMate) {
    final m = pv.mate;
    if (m == null) return null;
    final sign = m >= 0 ? '+' : '−';
    return '${sign}M${m.abs()}';
  }
  final whiteCp = pv.whitePerspective ? pv.cp : -pv.cp;
  final magnitude = (whiteCp.abs() / 100).toStringAsFixed(1);
  // A few centipawns either way round to an even position, not "−0.0".
  if (magnitude == '0.0') return '0.0';
  final sign = whiteCp >= 0 ? '+' : '−';
  return '$sign$magnitude';
}

/// Readable notation for a live card's last move, which arrives as UCI
/// ("e1d1"). Only the position after the move is known, so captures are not
/// marked; the piece, destination, castling, promotion and check are.
String _lastMoveNotation(String uci, String? fenAfter) {
  final move = _uciToMove(uci);
  if (move is! NormalMove || fenAfter == null) return uci;
  try {
    final position = Chess.fromSetup(Setup.parseFen(fenAfter));
    final piece = position.board.pieceAt(move.to);
    if (piece == null) return uci;
    final fileDelta = move.to.file - move.from.file;
    final String body;
    if (piece.role == Role.king && fileDelta.abs() == 2) {
      body = fileDelta > 0 ? 'O-O' : 'O-O-O';
    } else if (move.promotion != null) {
      body = '${move.to.name}=${move.promotion!.uppercaseLetter}';
    } else if (piece.role == Role.pawn) {
      // A pawn only changes file when it captures.
      body =
          fileDelta == 0
              ? move.to.name
              : '${move.from.name[0]}x${move.to.name}';
    } else {
      body = '${piece.role.uppercaseLetter}${move.to.name}';
    }
    final suffix = position.isCheckmate ? '#' : (position.isCheck ? '+' : '');
    return '$body$suffix';
  } catch (_) {
    return uci;
  }
}

/// Horizontal evaluation bar. Used at the bottom of list-tile board
/// columns and across the top edge of compact tiles. Implemented by
/// rotating the canonical [EvaluationBarWidgetForGames] 90° so the
/// engine-cached / Stockfish-fallback math reuses the same provider
/// path as the vertical rail — no parallel display logic to drift.
class _HorizontalEvalBar extends StatelessWidget {
  const _HorizontalEvalBar({
    required this.fen,
    required this.height,
    this.allowStockfishFallback = true,
  });

  final String? fen;
  final double height;
  final bool allowStockfishFallback;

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
          return RotatedBox(
            quarterTurns: 1,
            child: DesktopEvalMidpoint(
              child: _ScrollGatedEvalFallback(
                fen: f,
                allowed: allowStockfishFallback,
                builder:
                    (context, allowFallback) => EvaluationBarWidgetForGames(
                      width: h,
                      height: w,
                      fen: f,
                      playerView: PlayerView.gridView,
                      allowStockfishFallback: allowFallback,
                      showText: false,
                    ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Densest layout — no board preview, thin eval rail, both player rows
/// stacked. Use when the user is skimming a long folder and wants signal
/// per pixel; the chessground previews on `_ListLayout` and `_GridLayout`
/// are heavier than they look (one per row), and dropping them lets us
/// pack ~50% more rows on a 1440p screen.
class _CompactLayout extends StatefulWidget {
  const _CompactLayout({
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
  State<_CompactLayout> createState() => _CompactLayoutState();
}

class _CompactLayoutState extends State<_CompactLayout>
    with DeferredPointerStateMixin<_CompactLayout> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    // Editorial scorecard. One row: White (name / rating) — score —
    // Black (rating / name, mirrored). No flags, no titles, no clocks,
    // no opening, no eval bar across the top. A tiny live pulse in the
    // top-right corner is the only state chrome; ambient tint handles
    // the rest. Designed to read clearly even at 220 px tile width.
    const cardHeight = 82.0;
    final locked = widget.lockedReason != null;

    // [hover] is the eased 0..1 hover progress; selection is never eased.
    final restFill = _tileBaseFill(data: widget.data, highlight: false);
    final hotFill = _tileBaseFill(data: widget.data, highlight: true);
    Color fillAt(double hover) =>
        widget.selected ? hotFill : Color.lerp(restFill, hotFill, hover)!;
    Color borderAt(double hover) =>
        widget.selected
            ? kPrimaryColor.withValues(alpha: 0.96)
            : Color.lerp(
              kDividerColor,
              kPrimaryColor.withValues(alpha: 0.14),
              hover,
            )!;
    final isLive = widget.data.hasStarted && !widget.data.status.isFinished;

    return MouseRegion(
      onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
      onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
      child: MotionCard(
        borderRadius: 10,
        // Hover eases fill and border on the same 140 ms easeOutCubic as
        // the [MotionCard] shadow, so it reads as one motion instead of a
        // snap beside a fade. Selection stays immediate.
        child: TweenAnimationBuilder<double>(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          tween: Tween<double>(end: _hovered ? 1 : 0),
          builder:
              (context, hover, content) => Container(
                height: cardHeight,
                decoration: BoxDecoration(
                  color: fillAt(hover),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: borderAt(hover),
                    width: widget.selected ? 2 : 1,
                  ),
                  // Selection keeps a persistent shadow; hover/press shadow is
                  // now owned by the [MotionCard] dock above.
                  boxShadow:
                      widget.selected
                          ? [
                            BoxShadow(
                              color: kPrimaryColor.withValues(alpha: 0.16),
                              blurRadius: 8,
                              spreadRadius: 0.5,
                            ),
                          ]
                          : null,
                ),
                // Only the shell fill eases per frame; the card body stays cached.
                child: RepaintBoundary(child: content),
              ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Stack(
              alignment: Alignment.center,
              children: [
                DesktopDesaturated(
                  enabled: locked,
                  child: Padding(
                    // When live, top padding clears the 3 px top-edge
                    // eval bar plus the 12 px centered eval-score strip
                    // beneath it; bottom padding clears the mirrored
                    // 12 px last-move strip pinned at the bottom edge.
                    // Non-live tiles keep the calmer 10 px both ways.
                    padding: EdgeInsets.fromLTRB(
                      14,
                      isLive ? 22 : 10,
                      14,
                      isLive ? 18 : 10,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: _CleanFaceOffBlock(
                            data: widget.data,
                            isWhite: _firstSideIsWhite(widget.data),
                            leading: true,
                            locked: locked,
                          ),
                        ),
                        const SizedBox(width: 12),
                        _CompactScorePanel(data: widget.data, locked: locked),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _CleanFaceOffBlock(
                            data: widget.data,
                            isWhite: !_firstSideIsWhite(widget.data),
                            leading: false,
                            locked: locked,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (isLive) ...[
                  if (widget.showEvaluationBar)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: _HorizontalEvalBar(
                        fen: widget.data.fen,
                        height: 3,
                        allowStockfishFallback: widget.allowStockfishFallback,
                      ),
                    ),
                  Positioned(
                    top: 5,
                    left: 12,
                    right: 12,
                    child: _LiveTopInfoStrip(
                      fen: widget.data.fen,
                      allowStockfishFallback: widget.allowStockfishFallback,
                    ),
                  ),
                  Positioned(
                    bottom: 4,
                    left: 12,
                    right: 12,
                    child: _LiveLastMoveStrip(
                      lastMove: widget.data.lastMove,
                      fen: widget.data.fen,
                    ),
                  ),
                ],
                // The face-off row hugs the top padding, so a finished tile
                // keeps an empty band under the names: the lock sits there,
                // right-aligned with Black's name. A live tile fills that band
                // with the last-move strip, so its lock moves beside the
                // centred eval strip at the top instead.
                if (widget.lockedReason case final reason?)
                  Positioned(
                    top: isLive ? 5 : null,
                    bottom: isLive ? null : 10,
                    right: 14,
                    child: DesktopLockGlyph(reason: reason),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GridLayout extends StatefulWidget {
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
  State<_GridLayout> createState() => _GridLayoutState();
}

class _GridLayoutState extends State<_GridLayout>
    with DeferredPointerStateMixin<_GridLayout> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
      onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
      child: MotionCard(
        borderRadius: 12,
        // Hover eases fill and border on the same 140 ms easeOutCubic as
        // the [MotionCard] shadow, so it reads as one motion instead of a
        // snap beside a fade. Selection stays immediate.
        child: TweenAnimationBuilder<double>(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          tween: Tween<double>(end: _hovered ? 1 : 0),
          builder:
              (context, hover, content) => Container(
                decoration: BoxDecoration(
                  color:
                      widget.selected
                          ? kBlack3Color
                          : Color.lerp(kBlack2Color, kBlack3Color, hover),
                  borderRadius: BorderRadius.circular(12),
                  // Selection keeps a persistent shadow; hover/press shadow is
                  // now owned by the [MotionCard] dock above.
                  boxShadow:
                      widget.selected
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
                        widget.selected
                            ? kPrimaryColor.withValues(alpha: 0.96)
                            : Color.lerp(
                              kDividerColor,
                              kPrimaryColor.withValues(alpha: 0.16),
                              hover,
                            )!,
                    width: widget.selected ? 2 : 1,
                  ),
                ),
                // Only the shell fill eases per frame; the card body stays cached.
                child: RepaintBoundary(child: content),
              ),
          child: Padding(
            // Vertical only: the rows pad themselves, and the board area spans
            // the card's full inner width so a lock can sit centred in the
            // gutter beside the board.
            padding: const EdgeInsets.symmetric(vertical: _kGridCardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: _kGridCardPadding,
                  ),
                  child: DesktopDesaturated(
                    enabled: widget.lockedReason != null,
                    child: _PlayerRow(
                      data: widget.data,
                      isWhite: _gridTopIsWhite(widget.data),
                      result: _resultFor(
                        widget.data,
                        isWhite: _gridTopIsWhite(widget.data),
                      ),
                      compact: true,
                      locked: widget.lockedReason != null,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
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
                      final w = constraints.maxWidth - 2 * _kGridCardPadding;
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
                      final railWidth = widget.showEvaluationBar ? 14.0 : 0.0;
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
                                if (widget.showEvaluationBar)
                                  // Give the mini-board eval rail enough
                                  // left-side width for readable numeric
                                  // labels. The earlier 8px sliver made the
                                  // top readout effectively disappear in dense
                                  // tournament grids.
                                  SizedBox(
                                    width: railWidth,
                                    height: boardSide,
                                    child: _EvalRail(
                                      fen: widget.data.fen,
                                      width: railWidth,
                                      height: boardSide,
                                      view: PlayerView.gridView,
                                      flipped: _gridTopIsWhite(widget.data),
                                      allowStockfishFallback:
                                          widget.allowStockfishFallback,
                                    ),
                                  ),
                                Expanded(
                                  child: _BoardPreview(
                                    data: widget.data,
                                    // The names sit on the board's edges, so
                                    // the board turns with them.
                                    flipped: _gridTopIsWhite(widget.data),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                      final lockedReason = widget.lockedReason;
                      if (lockedReason == null) return board;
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
                                  reason: lockedReason,
                                  size: lockSize,
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: _kGridCardPadding,
                  ),
                  child: DesktopDesaturated(
                    enabled: widget.lockedReason != null,
                    child: _PlayerRow(
                      data: widget.data,
                      isWhite: !_gridTopIsWhite(widget.data),
                      result: _resultFor(
                        widget.data,
                        isWhite: !_gridTopIsWhite(widget.data),
                      ),
                      compact: true,
                      locked: widget.lockedReason != null,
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
    final pair = data.pairFor(isWhite: isWhite);
    final nameStyle = TextStyle(
      color: kWhiteColor,
      fontSize: compact ? 11.5 : 14,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.05,
    );

    return Row(
      children: [
        if (data.matchPlayAnchorIsWhite != null) ...[
          MatchPlayColorMark(isWhite: isWhite),
          const SizedBox(width: 6),
        ],
        if (pair == null) ...[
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
        ],
        Expanded(
          child: Row(
            children: [
              // Board cards have room for the source's full player name.
              // Only the name yields when a narrow card needs space for the
              // adjacent recorded rating and the trailing clock/result.
              // A consultation pair shows every member, each with their own
              // flag and title; the last member's name gives way first.
              Flexible(
                child:
                    pair != null
                        ? DesktopConsultationPairName(
                          pair: pair,
                          style: nameStyle,
                          titleStyle: desktopPlainPlayerTitleStyle(
                            compact: compact,
                            color: locked ? kWhiteColor70 : kPrimaryColor,
                          ),
                          flag: ConsultationPairFlagSize(
                            width: compact ? 16 : 22,
                            height: compact ? 11 : 15,
                            radius: 3,
                          ),
                        )
                        : Text(
                          displayName.isEmpty ? 'Unknown' : displayName,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: nameStyle,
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
    return Container(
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

class _Pulse extends StatefulWidget {
  const _Pulse({required this.color});
  final Color color;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Isolate the 1.4 s repeating glow on its own layer: with many live cards
    // on screen, the per-frame shadow repaint stays an 8×8 px raster instead
    // of dirtying the card around it.
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeInOut.transform(_c.value);
          return Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: widget.color,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: widget.color.withValues(alpha: 0.18 + 0.18 * t),
                  blurRadius: 4 + 2 * t,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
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

String _resultLabel(GameCardData data) {
  if (data.status.isFinished) {
    final firstIsWhite = _firstSideIsWhite(data);
    return '${_resultFor(data, isWhite: firstIsWhite)} – ${_resultFor(data, isWhite: !firstIsWhite)}';
  }
  return data.status == GameStatus.ongoing ? 'Underway' : '';
}

/// Per-layout tile sizing for [DesktopGameCardsFlow].
///
/// Compact and list render in a responsive multi-column grid instead of
/// full-width vertical strips. The available pane width determines how many
/// readable cards fit, including a single column in narrow panes.
const double _kListTileTargetWidth = 360;
const double _kListTileHeight = 138;
const double _kCompactTileTargetWidth = 300;
const double _kCompactTileHeight = 82;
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
          spacing: 6,
        );
      case DesktopCardLayout.list:
        return const DesktopGameCardsFlowMetrics(
          targetWidth: _kListTileTargetWidth,
          tileHeight: _kListTileHeight,
          spacing: 8,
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
