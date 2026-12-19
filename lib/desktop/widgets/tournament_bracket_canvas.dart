import 'package:flutter/material.dart';

import 'package:chessever/utils/placeholder_player_name.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever/screens/tour_detail/bracket/widgets/bracket_graph_layout.dart';
import 'package:chessever/screens/tour_detail/bracket/widgets/bracket_connector_painter.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';

/// Desktop rendering of a normalized knockout bracket.
///
/// Placement and connector evidence come from the shared phone-parity graph
/// model; only the visual treatment and interaction vocabulary are Desktop
/// specific.
class DesktopKnockoutBracketCanvas extends StatelessWidget {
  const DesktopKnockoutBracketCanvas({
    super.key,
    required this.bracket,
    required this.onMatchActivate,
    this.focusedMatchKey,
  });

  final KnockoutBracket bracket;
  final String? focusedMatchKey;
  final ValueChanged<KnockoutMatch> onMatchActivate;

  @override
  Widget build(BuildContext context) {
    final layout = buildBracketGraphLayout(bracket);
    final stages = List<KnockoutStage>.of(bracket.stages)
      ..sort((a, b) => a.order.compareTo(b.order));

    final hasSeededRoutes = stages.any(
      (stage) => stage.matches.any((match) => match.feederMatchKeys.isNotEmpty),
    );
    final plannedSources =
        layout.connections
            .where((c) => !c.isConfirmed)
            .map((c) => c.sourceMatchKey)
            .toSet();
    return RepaintBoundary(
      child: SizedBox.fromSize(
        key: const ValueKey('desktop-knockout-bracket-canvas'),
        size: layout.size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: BracketConnectorPainter(
                  connections: layout.connections,
                  arrowheads: hasSeededRoutes,
                  matchRects: layout.matchRects,
                  focusedMatchKey: focusedMatchKey,
                  futureColor: context.chessColors.foreground.withValues(
                    alpha: 0.4,
                  ),
                  confirmedColor: context.chessColors.foreground.withValues(
                    alpha: hasSeededRoutes ? 0.75 : 0.24,
                  ),
                  focusedColor: context.chessColors.accent.withValues(
                    alpha: hasSeededRoutes ? 0.9 : 0.82,
                  ),
                ),
              ),
            ),
            for (final stage in stages)
              if (layout.stageHeaderRects[stage.key] case final rect?)
                Positioned.fromRect(
                  rect: rect,
                  child: _DesktopBracketStageHeader(
                    stage: stage,
                    isCurrent: bracket.currentStageKey == stage.key,
                    isPlacement: rect.top > BracketGraphMetrics.headerTop,
                  ),
                ),
            for (final stage in stages)
              for (final match in stage.matches)
                if (layout.matchRects[match.key] case final rect?)
                  Positioned.fromRect(
                    rect: rect,
                    child: _DesktopBracketMatchCard(
                      key: ValueKey('desktop-bracket-match-${match.key}'),
                      match: match,
                      focused: focusedMatchKey == match.key,
                      upcoming:
                          match.isUpcoming &&
                          (match.isProjected ||
                              match.feederMatchKeys.isNotEmpty ||
                              plannedSources.contains(match.key)),
                      onActivate: () => onMatchActivate(match),
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}

class _DesktopBracketStageHeader extends StatelessWidget {
  const _DesktopBracketStageHeader({
    required this.stage,
    required this.isCurrent,
    this.isPlacement = false,
  });

  final KnockoutStage stage;
  final bool isCurrent;
  final bool isPlacement;

  @override
  Widget build(BuildContext context) {
    final matchLabel = stage.matches.length == 1 ? 'match' : 'matches';
    return Semantics(
      header: true,
      label:
          '${stage.label}${isPlacement ? ', semifinal losers' : ''}, ${stage.matches.length} $matchLabel',
      child: Row(
        children: [
          Container(
            width: 3,
            height: 18,
            decoration: BoxDecoration(
              color:
                  isCurrent
                      ? context.chessColors.accent
                      : context.chessColors.divider,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isPlacement ? '${stage.label} (losers)' : stage.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 13,
                height: 1.1,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (stage.isLive) ...[
            const SizedBox(width: 7),
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: context.chessColors.accent,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: context.chessColors.accent.withValues(alpha: 0.4),
                    blurRadius: 5,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Text(
              'LIVE',
              style: TextStyle(
                color: context.chessColors.accent,
                fontSize: 9.5,
                height: 1,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.35,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DesktopBracketMatchCard extends StatelessWidget {
  const _DesktopBracketMatchCard({
    super.key,
    required this.match,
    required this.focused,
    required this.upcoming,
    required this.onActivate,
  });

  final KnockoutMatch match;
  final bool focused;
  final bool upcoming;
  final VoidCallback onActivate;

  @override
  Widget build(BuildContext context) {
    final winnerId = match.winner?.id;
    final semantics =
        StringBuffer()
          ..write(match.isLive ? 'Live match. ' : 'Match. ')
          ..write(
            match.isProjected
                ? '${match.participant1.displayName}, ${match.participant2.displayName}. Not played yet'
                : '${match.participant1.displayName} '
                    '${_formatBracketScore(match.participant1Score)}, '
                    '${match.participant2.displayName} '
                    '${_formatBracketScore(match.participant2Score)}',
          );
    if (match.winner != null) {
      semantics.write('. ${match.winner!.displayName} advances');
    }

    return DesktopTappable(
      onPress: match.isProjected ? null : onActivate,
      semanticsLabel: semantics.toString(),
      borderRadius: BorderRadius.circular(10),
      hoverColor: context.chessColors.accent.withValues(alpha: 0.055),
      // The border is painted as a foreground decoration over a fixed
      // 1 px inset, so blending its width 1 -> 1.4 on focus is paint-only:
      // as a layout border it shrank the rows by a fraction of a pixel
      // every frame and the names wobbled while focus moved.
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(1),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color:
                focused
                    ? context.chessColors.accent.withValues(alpha: 0.78)
                    : context.chessColors.divider.withValues(
                      alpha: upcoming ? 0.55 : 1,
                    ),
            width: focused ? 1.4 : 1,
          ),
        ),
        decoration: BoxDecoration(
          color:
              focused
                  ? context.chessColors.hover
                  : context.chessColors.panel.withValues(
                    alpha: upcoming ? 0.55 : 1,
                  ),
          borderRadius: BorderRadius.circular(10),
          boxShadow:
              focused
                  ? [
                    BoxShadow(
                      color: context.chessColors.accent.withValues(alpha: 0.13),
                      blurRadius: 12,
                    ),
                  ]
                  : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: Stack(
            children: [
              Column(
                children: [
                  Expanded(
                    child: _DesktopBracketParticipantRow(
                      participant: match.participant1,
                      upcoming: upcoming,
                      score: match.isProjected ? null : match.participant1Score,
                      winner: winnerId == match.participant1.id,
                      eliminated:
                          winnerId != null && winnerId != match.participant1.id,
                      leader: match.leader?.id == match.participant1.id,
                    ),
                  ),
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: context.chessColors.divider,
                  ),
                  Expanded(
                    child: _DesktopBracketParticipantRow(
                      participant: match.participant2,
                      upcoming: upcoming,
                      score: match.isProjected ? null : match.participant2Score,
                      winner: winnerId == match.participant2.id,
                      eliminated:
                          winnerId != null && winnerId != match.participant2.id,
                      leader: match.leader?.id == match.participant2.id,
                    ),
                  ),
                ],
              ),
              if (match.isLive)
                Positioned(
                  left: 0,
                  top: 10,
                  bottom: 10,
                  child: Container(
                    width: 3,
                    decoration: BoxDecoration(
                      color: context.chessColors.accent,
                      borderRadius: BorderRadius.horizontal(
                        right: Radius.circular(2),
                      ),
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

class _DesktopBracketParticipantRow extends StatelessWidget {
  const _DesktopBracketParticipantRow({
    required this.participant,
    required this.score,
    required this.winner,
    required this.eliminated,
    required this.leader,
    required this.upcoming,
  });

  final BracketParticipant participant;
  final double? score;
  final bool winner;
  final bool eliminated;
  final bool leader;
  final bool upcoming;

  @override
  Widget build(BuildContext context) {
    final foreground =
        eliminated
            ? context.chessColors.muted
            : upcoming
            ? context.chessColors.secondary
            : context.chessColors.foreground;
    final metadata = <String>[
      if ((participant.title ?? '').trim().isNotEmpty)
        participant.title!.trim(),
      if (participant.rating != null && participant.rating! > 0)
        participant.rating.toString(),
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 5, 10, 5),
      child: Row(
        children: [
          BackfilledFederationFlag(
            federation: participant.federation,
            fideId: participant.fideId,
            // A pending slot ("TBD") is nobody to look up by name.
            playerName:
                isPlaceholderPlayerName(participant.name)
                    ? null
                    : participant.name,
            width: 17,
            height: 12,
            borderRadius: BorderRadius.circular(2),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        participant.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: foreground,
                          fontSize: 12.5,
                          height: 1.1,
                          fontWeight:
                              winner ? FontWeight.w700 : FontWeight.w600,
                        ),
                      ),
                    ),
                    if (winner) ...[
                      const SizedBox(width: 3),
                      Icon(
                        Icons.check_rounded,
                        size: 13,
                        color: context.chessColors.accent,
                      ),
                    ],
                  ],
                ),
                if (metadata.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    metadata,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color:
                          eliminated
                              ? context.chessColors.muted.withValues(
                                alpha: 0.72,
                              )
                              : context.chessColors.secondary,
                      fontSize: 10,
                      height: 1,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (score != null)
            Text(
              _formatBracketScore(score!),
              textAlign: TextAlign.right,
              style: TextStyle(
                color:
                    winner || leader
                        ? context.chessColors.accent
                        : eliminated
                        ? context.chessColors.muted
                        : upcoming
                        ? context.chessColors.secondary
                        : context.chessColors.foreground,
                fontSize: 15,
                height: 1,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}

String _formatBracketScore(double score) =>
    score == score.roundToDouble()
        ? score.toInt().toString()
        : score.toStringAsFixed(1);
