import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/tournament_bracket_canvas.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever/screens/tour_detail/bracket/utils/bracket_game_result.dart';
import 'package:chessever/screens/tour_detail/bracket/utils/knockout_bracket_builder.dart';
import 'package:chessever/screens/tour_detail/bracket/utils/knockout_round_name.dart';
import 'package:chessever/screens/tour_detail/bracket/widgets/bracket_graph_layout.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/live_indicator.dart';

final _bracketCameraProvider = StateProvider.family<Matrix4?, String>(
  (ref, key) => null,
);

final _bracketSelectionProvider = StateProvider.family<String?, String>(
  (ref, key) => null,
);

/// Explicit data-state boundary around the interactive bracket viewport.
class DesktopTournamentBracketContent extends StatelessWidget {
  const DesktopTournamentBracketContent({
    super.key,
    required this.state,
    required this.cameraKey,
    required this.onRetry,
    required this.onOpenGame,
  });

  final AsyncValue<KnockoutBracket> state;
  final String cameraKey;
  final VoidCallback onRetry;
  final ValueChanged<Games> onOpenGame;

  @override
  Widget build(BuildContext context) {
    return state.when(
      loading:
          () => Center(
            child: SizedBox.square(
              dimension: 24,
              child: DesktopSpinner(
                strokeWidth: 2.2,
                color: context.chessColors.accent,
              ),
            ),
          ),
      error:
          (error, stackTrace) => Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.account_tree_outlined,
                    size: 30,
                    color: context.chessColors.secondary,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Bracket could not be loaded',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'The tournament remains available. Retry only the bracket feed.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 14),
                  DesktopToolbarPillButton(
                    label: 'Try again',
                    icon: Icons.refresh_rounded,
                    onPress: onRetry,
                  ),
                ],
              ),
            ),
          ),
      data:
          (bracket) =>
              bracket.isEmpty
                  ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.account_tree_outlined,
                          size: 30,
                          color: context.chessColors.secondary,
                        ),
                        SizedBox(height: 10),
                        Text(
                          'No bracket has been published yet.',
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  )
                  : DesktopTournamentBracketViewport(
                    bracket: bracket,
                    cameraKey: cameraKey,
                    onOpenGame: onOpenGame,
                  ),
    );
  }
}

/// Resizable Desktop host for the static bracket graph.
///
/// Camera and selected-match state are scoped by [cameraKey], which should be a
/// stable `tab::tour` identity. Leaving Bracket and returning to it therefore
/// does not discard the user's pan/zoom position, and two event tabs never
/// share a camera.
class DesktopTournamentBracketViewport extends ConsumerStatefulWidget {
  const DesktopTournamentBracketViewport({
    super.key,
    required this.bracket,
    required this.cameraKey,
    required this.onOpenGame,
  });

  final KnockoutBracket bracket;
  final String cameraKey;
  final ValueChanged<Games> onOpenGame;

  @override
  ConsumerState<DesktopTournamentBracketViewport> createState() =>
      _DesktopTournamentBracketViewportState();
}

class _DesktopTournamentBracketViewportState
    extends ConsumerState<DesktopTournamentBracketViewport> {
  late TransformationController _camera;
  Size _viewportSize = Size.zero;
  bool _initialCameraApplied = false;

  @override
  void initState() {
    super.initState();
    _restoreCamera();
  }

  @override
  void didUpdateWidget(covariant DesktopTournamentBracketViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cameraKey == widget.cameraKey) return;
    _saveCamera(oldWidget.cameraKey);
    _camera.removeListener(_handleCameraChanged);
    _camera.dispose();
    _initialCameraApplied = false;
    _restoreCamera();
  }

  void _restoreCamera() {
    final saved = ref.read(_bracketCameraProvider(widget.cameraKey));
    _camera = TransformationController(saved?.clone() ?? Matrix4.identity())
      ..addListener(_handleCameraChanged);
    _initialCameraApplied = saved != null;
  }

  void _handleCameraChanged() => _saveCamera(widget.cameraKey);

  void _saveCamera(String key) {
    ref.read(_bracketCameraProvider(key).notifier).state =
        _camera.value.clone();
  }

  @override
  void dispose() {
    _camera.removeListener(_handleCameraChanged);
    _camera.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selectedMatchKey = ref.watch(
      _bracketSelectionProvider(widget.cameraKey),
    );
    final selectedMatch = _findMatch(widget.bracket, selectedMatchKey);

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableSize = constraints.biggest;
        final narrow = availableSize.width < 900;
        final inspectorExtent = narrow ? 194.0 : 300.0;
        final canvasSize = Size(
          availableSize.width -
              (selectedMatch != null && !narrow ? inspectorExtent + 1 : 0),
          availableSize.height -
              (selectedMatch != null && narrow ? inspectorExtent + 1 : 0),
        );
        _viewportSize = canvasSize;
        _scheduleInitialCamera();

        final canvas = _buildCanvas(selectedMatchKey);
        if (selectedMatch == null) return canvas;

        final inspector = _DesktopBracketMatchInspector(
          match: selectedMatch,
          compact: narrow,
          onClose:
              () =>
                  ref
                      .read(
                        _bracketSelectionProvider(widget.cameraKey).notifier,
                      )
                      .state = null,
          onOpenGame: widget.onOpenGame,
        );

        return narrow
            ? Column(
              children: [
                Expanded(child: canvas),
                Divider(height: 1, color: context.chessColors.divider),
                SizedBox(height: inspectorExtent, child: inspector),
              ],
            )
            : Row(
              children: [
                Expanded(child: canvas),
                VerticalDivider(width: 1, color: context.chessColors.divider),
                SizedBox(width: inspectorExtent, child: inspector),
              ],
            );
      },
    );
  }

  Widget _buildCanvas(String? selectedMatchKey) {
    return Stack(
      children: [
        Positioned.fill(
          child: Container(
            color:
                (context.chessColors.isLight
                    ? context.chessColors.background
                    : kBlackColor),
            child: InteractiveViewer(
              key: const ValueKey('desktop-bracket-viewport'),
              transformationController: _camera,
              constrained: false,
              minScale: 0.3,
              maxScale: 2.4,
              boundaryMargin: const EdgeInsets.all(180),
              // Panned or zoomed cards must stay inside the pane, never
              // over the event header and tabs above it.
              clipBehavior: Clip.hardEdge,
              panEnabled: true,
              scaleEnabled: true,
              child: DesktopKnockoutBracketCanvas(
                bracket: widget.bracket,
                focusedMatchKey: selectedMatchKey,
                onMatchActivate:
                    (match) =>
                        ref
                            .read(
                              _bracketSelectionProvider(
                                widget.cameraKey,
                              ).notifier,
                            )
                            .state = match.key,
              ),
            ),
          ),
        ),
        Positioned(
          right: 14,
          top: 14,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: context.chessColors.panel.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: context.chessColors.divider),
              boxShadow: const [
                BoxShadow(color: Colors.black38, blurRadius: 10),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    key: const ValueKey('bracket-zoom-out-button'),
                    child: DesktopHeaderIconButton(
                      icon: Icons.remove_rounded,
                      tooltip: 'Zoom out',
                      onPress: () => _zoomBy(0.82),
                    ),
                  ),
                  SizedBox(
                    key: const ValueKey('bracket-zoom-in-button'),
                    child: DesktopHeaderIconButton(
                      icon: Icons.add_rounded,
                      tooltip: 'Zoom in',
                      onPress: () => _zoomBy(1.22),
                    ),
                  ),
                  SizedBox(
                    key: const ValueKey('bracket-fit-button'),
                    child: DesktopHeaderIconButton(
                      icon: Icons.fit_screen_rounded,
                      tooltip: 'Fit bracket',
                      onPress: _fitBracket,
                    ),
                  ),
                  SizedBox(
                    key: const ValueKey('bracket-current-stage-button'),
                    child: DesktopHeaderIconButton(
                      icon: Icons.my_location_rounded,
                      tooltip: 'Jump to current stage',
                      onPress:
                          widget.bracket.currentStageKey == null
                              ? null
                              : _focusCurrentStage,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (widget.bracket.isPartial)
          Positioned(
            left: 14,
            right: 14,
            bottom: 14,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: context.chessColors.panel.withValues(alpha: 0.96),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.chessColors.divider),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: context.chessColors.secondary,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'The source feed is incomplete. Only published paths are connected.',
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  void _scheduleInitialCamera() {
    if (_initialCameraApplied ||
        _viewportSize.isEmpty ||
        !_viewportSize.width.isFinite ||
        !_viewportSize.height.isFinite) {
      return;
    }
    _initialCameraApplied = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _animateCamera(
        bracketOpeningCamera(bracket: widget.bracket, viewport: _viewportSize),
      );
    });
  }

  void _fitBracket() {
    final layout = buildBracketGraphLayout(widget.bracket);
    _animateCamera(_cameraForRect(Offset.zero & layout.size, maxScale: 1));
  }

  void _focusCurrentStage() {
    final stageKey = widget.bracket.currentStageKey;
    if (stageKey == null) return;
    final stage =
        widget.bracket.stages
            .where((candidate) => candidate.key == stageKey)
            .firstOrNull;
    if (stage == null) return;
    final rect = buildBracketGraphLayout(
      widget.bracket,
    ).readableFocusRectForStage(stage);
    if (rect == null) return;
    _animateCamera(_cameraForRect(rect, maxScale: 1.15));
  }

  Matrix4 _cameraForRect(Rect rect, {required double maxScale}) {
    final horizontalPadding = math.min(90.0, _viewportSize.width * 0.12);
    final verticalPadding = math.min(70.0, _viewportSize.height * 0.12);
    final availableWidth = math.max(
      1.0,
      _viewportSize.width - horizontalPadding * 2,
    );
    final availableHeight = math.max(
      1.0,
      _viewportSize.height - verticalPadding * 2,
    );
    final scale =
        math
            .min(availableWidth / rect.width, availableHeight / rect.height)
            .clamp(0.3, maxScale)
            .toDouble();
    final tx = _viewportSize.width / 2 - rect.center.dx * scale;
    final ty = _viewportSize.height / 2 - rect.center.dy * scale;
    return Matrix4.diagonal3Values(scale, scale, 1)
      ..setTranslationRaw(tx, ty, 0);
  }

  void _zoomBy(double factor) {
    if (_viewportSize.isEmpty) return;
    // The x scale, not getMaxScaleOnAxis: z stays 1, so the max reads 1 for
    // every zoom below 1x, and zooming out of a fitted bracket zoomed in.
    final current = _camera.value.entry(0, 0);
    final next = (current * factor).clamp(0.3, 2.4).toDouble();
    final translation = _camera.value.getTranslation();
    final center = _viewportSize.center(Offset.zero);
    final sceneCenter = Offset(
      (center.dx - translation.x) / current,
      (center.dy - translation.y) / current,
    );
    final nextMatrix = Matrix4.diagonal3Values(next, next, 1)
      ..setTranslationRaw(
        center.dx - sceneCenter.dx * next,
        center.dy - sceneCenter.dy * next,
        0,
      );
    _animateCamera(nextMatrix);
  }

  void _animateCamera(Matrix4 target) {
    _camera.value = target;
  }
}

/// Smallest opening zoom at which a card's names and scores stay readable.
const double kBracketReadableMinimumScale = 0.72;

/// The camera a bracket opens with: the whole tree scaled to the pane width,
/// never below [kBracketReadableMinimumScale] and never past 1x.
///
/// On each axis the tree is centred when it fits. When it does not, the
/// current stage's live (or middle) card is centred, held inside the canvas,
/// so the reader opens on the stage in play and pans for the rest. Opening
/// zoomed in on one stage left a tall first round off screen, and readers
/// zoomed out until nothing was legible.
@visibleForTesting
Matrix4 bracketOpeningCamera({
  required KnockoutBracket bracket,
  required Size viewport,
}) {
  final layout = buildBracketGraphLayout(bracket);
  final content = layout.size;
  const gutter = 16.0;
  final scale =
      ((viewport.width - gutter * 2) / content.width)
          .clamp(kBracketReadableMinimumScale, 1.0)
          .toDouble();

  final currentStage =
      bracket.stages
          .where((stage) => stage.key == bracket.currentStageKey)
          .firstOrNull;
  final focus =
      (currentStage == null
              ? null
              : layout.readableFocusRectForStage(currentStage))
          ?.center ??
      content.center(Offset.zero);

  double axis(double viewportExtent, double contentExtent, double focus) {
    final scaled = contentExtent * scale;
    if (scaled <= viewportExtent) return (viewportExtent - scaled) / 2;
    return (viewportExtent / 2 - focus * scale)
        .clamp(viewportExtent - scaled, 0.0)
        .toDouble();
  }

  return Matrix4.diagonal3Values(scale, scale, 1)..setTranslationRaw(
    axis(viewport.width, content.width, focus.dx),
    axis(viewport.height, content.height, focus.dy),
    0,
  );
}

class _DesktopBracketMatchInspector extends StatelessWidget {
  const _DesktopBracketMatchInspector({
    required this.match,
    required this.compact,
    required this.onClose,
    required this.onOpenGame,
  });

  final KnockoutMatch match;
  final bool compact;
  final VoidCallback onClose;
  final ValueChanged<Games> onOpenGame;

  @override
  Widget build(BuildContext context) {
    final summary =
        '${_formatScore(match.participant1Score)} – '
        '${_formatScore(match.participant2Score)}';
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Match details',
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${match.participant1.displayName} vs ${match.participant2.displayName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Text(
            summary,
            style: TextStyle(
              color: context.chessColors.accent,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 5),
          DesktopHeaderIconButton(
            icon: Icons.close_rounded,
            tooltip: 'Close match details',
            onPress: onClose,
          ),
        ],
      ),
    );

    if (match.games.isEmpty) {
      return ColoredBox(
        color: context.chessColors.panel,
        child: Column(
          children: [
            header,
            Divider(height: 1, color: context.chessColors.divider),
            Expanded(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'No game legs have been published yet.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return ColoredBox(
      color: context.chessColors.panel,
      child: Column(
        children: [
          header,
          Divider(height: 1, color: context.chessColors.divider),
          Expanded(
            child: DesktopScrollHost(
              child: ListView.builder(
                scrollDirection: compact ? Axis.horizontal : Axis.vertical,
                padding: const EdgeInsets.all(8),
                itemCount: match.games.length,
                itemBuilder: (context, index) {
                  final game = match.games[index];
                  return SizedBox(
                    width: compact ? 238 : null,
                    child: Padding(
                      padding: EdgeInsets.only(
                        right:
                            compact && index < match.games.length - 1 ? 8 : 0,
                        bottom:
                            !compact && index < match.games.length - 1 ? 6 : 0,
                      ),
                      child: _DesktopBracketLegRow(
                        game: game,
                        index: index,
                        label: knockoutMatchLegLabel(match.games, index),
                        onActivate: () => onOpenGame(game),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopBracketLegRow extends StatelessWidget {
  const _DesktopBracketLegRow({
    required this.game,
    required this.index,
    required this.label,
    required this.onActivate,
  });

  final Games game;
  final int index;

  /// [knockoutMatchLegLabel]: "Game 2", "Game 5 · Tiebreak", "Armageddon".
  final String label;
  final VoidCallback onActivate;

  @override
  Widget build(BuildContext context) {
    final players = game.players ?? const <Player>[];
    final white = players.isNotEmpty ? players.first.name : 'White';
    final black = players.length > 1 ? players[1].name : 'Black';
    final result = bracketGameResult(game).displayText;
    final board =
        game.boardNr != null ? 'Board ${game.boardNr}' : 'Game ${index + 1}';

    return DesktopTappable(
      onPress: onActivate,
      semanticsLabel:
          'Open $white versus $black, ${result.isEmpty ? board : result}',
      borderRadius: BorderRadius.circular(8),
      hoverColor: context.chessColors.hover,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color:
              (context.chessColors.isLight
                  ? context.chessColors.background
                  : kBlackColor),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: context.chessColors.divider),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$white – $black',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (result.isEmpty && (game.lastMove?.trim() ?? '').isNotEmpty)
              const LiveIndicator.label()
            else
              Text(
                result.isEmpty ? (game.status?.trim() ?? '') : result,
                style: TextStyle(
                  color:
                      result.isEmpty
                          ? context.chessColors.secondary
                          : context.chessColors.foreground,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            const SizedBox(width: 5),
            Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: context.chessColors.secondary,
            ),
          ],
        ),
      ),
    );
  }
}

/// A match leg's label in the match details (contract §5), the phone's
/// `knockoutMatchLegLabel` (knockout_match_sheet.dart) line for line.
///
/// When the match's `[Round "A.B"]` tags number its games (their first
/// parts differ), the label is "Game A", with the leg kind after it for a
/// tiebreak or decider ("Game 5 · Tiebreak"). Otherwise legs are counted by
/// kind: "Game 2", "Tiebreak 1", "Rapid tiebreak 2". The kind is read from
/// the round slug in any language ("esitlik-bozma-maclar", "desempate").
@visibleForTesting
String knockoutMatchLegLabel(List<Games> games, int index) {
  final kinds = [for (final game in games) _legKindOf(game)];
  final kind = kinds[index];
  final tags = roundTagGameOrder(games.map((game) => game.pgn));
  if (tags.firstPartIsGame) {
    final gameNumber = tags.byPgn[games[index].pgn];
    if (gameNumber != null) {
      final suffix = _legSuffix(kind);
      return suffix == null ? 'Game $gameNumber' : 'Game $gameNumber · $suffix';
    }
  }
  final sameKindBefore =
      kinds.take(index).where((candidate) => candidate == kind).length;
  return switch (kind) {
    _LegKind.game => 'Game ${sameKindBefore + 1}',
    _LegKind.rapid => 'Rapid tiebreak ${sameKindBefore + 1}',
    _LegKind.blitz => 'Blitz tiebreak ${sameKindBefore + 1}',
    _LegKind.tiebreak => 'Tiebreak ${sameKindBefore + 1}',
    _LegKind.decider => 'Armageddon',
  };
}

enum _LegKind { game, rapid, blitz, tiebreak, decider }

String? _legSuffix(_LegKind kind) => switch (kind) {
  _LegKind.game => null,
  _LegKind.rapid => 'Rapid tiebreak',
  _LegKind.blitz => 'Blitz tiebreak',
  _LegKind.tiebreak => 'Tiebreak',
  _LegKind.decider => 'Armageddon',
};

_LegKind _legKindOf(Games game) {
  for (final text in [
    game.roundSlug.replaceAll(RegExp(r'[-_]+'), ' '),
    game.name ?? '',
  ]) {
    final parsed = parseKnockoutRoundName(text);
    switch (parsed.legKind) {
      case KnockoutLegKind.decider:
        return _LegKind.decider;
      case KnockoutLegKind.tiebreak:
      case KnockoutLegKind.timeControl:
        final folded = foldKnockoutRoundName(text);
        if (RegExp(r'\b(?:rapid|hizli|rapida|rapide)\b').hasMatch(folded)) {
          return _LegKind.rapid;
        }
        if (RegExp(r'\bblitz\b').hasMatch(folded) || folded.contains('блиц')) {
          return _LegKind.blitz;
        }
        return _LegKind.tiebreak;
      case KnockoutLegKind.game:
      case KnockoutLegKind.none:
        continue;
    }
  }
  return _LegKind.game;
}

KnockoutMatch? _findMatch(KnockoutBracket bracket, String? key) {
  if (key == null) return null;
  for (final stage in bracket.stages) {
    for (final match in stage.matches) {
      if (match.key == key) return match;
    }
  }
  return null;
}

String _formatScore(double score) =>
    score == score.roundToDouble()
        ? score.toInt().toString()
        : score.toStringAsFixed(1);
