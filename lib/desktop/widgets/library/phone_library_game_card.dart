import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/services/time_control_classifier.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/tempo_icon.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
import 'package:chessever/screens/chessboard/models/like_tag.dart';
import 'package:chessever/screens/library/utils/saved_analysis_converters.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/chess_title_utils.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';

/// Shared by saved games, My Likes and the master database. The pane owns
/// admission and actions, including the long-press menu for read-only games.
class PhoneLibraryGameCard extends StatelessWidget {
  const PhoneLibraryGameCard({
    super.key,
    this.analysis,
    this.game,
    this.eventName,
    this.eco,
    this.date,
    this.tagCounts = const {},
    this.locked = false,
    required this.onTap,
    required this.onMore,
  }) : assert(analysis != null || game != null);

  final SavedAnalysis? analysis;
  final GamesTourModel? game;
  final String? eventName;
  final String? eco;
  final DateTime? date;
  final Map<String, int> tagCounts;
  final bool locked;
  final VoidCallback onTap;
  final VoidCallback onMore;

  static final _tagOrder = {
    for (int i = 0; i < kLikeTags.length; i++) kLikeTags[i].label: i,
  };

  List<String> _orderedTags() {
    final tags = normalizeLikeTagLabels(analysis?.tags ?? const []).toList();
    tags.sort((a, b) {
      final byCount = (tagCounts[b] ?? 0).compareTo(tagCounts[a] ?? 0);
      if (byCount != 0) return byCount;
      final byOrder = (_tagOrder[a] ?? _tagOrder.length).compareTo(
        _tagOrder[b] ?? _tagOrder.length,
      );
      return byOrder == 0 ? a.compareTo(b) : byOrder;
    });
    return tags;
  }

  @override
  Widget build(BuildContext context) {
    final row = game ?? savedAnalysisToCardGame(analysis!);
    final event = [
          eventName,
          analysis?.chessGame.metadata['BroadcastName']?.toString(),
          row.eventName,
          row.tourName,
          analysis?.chessGame.metadata['Site']?.toString(),
          analysis?.title,
          'Library',
        ]
        .whereType<String>()
        .map((s) => s.trim())
        .firstWhere((s) => s.isNotEmpty && s != '?' && s != '-');
    final code = (eco ?? row.eco ?? '').trim();
    final played = date ?? row.bucketDate;
    final score = row.gameStatus.displayText;
    final tags = _orderedTags();
    // Tags and the lock get a line of their own; without them the menu sits
    // on the event line instead of holding an empty one open.
    final secondLine = tags.isNotEmpty || (analysis != null && locked);
    const radius = Radius.circular(12);
    final more = DesktopTappable(
      onPress: onMore,
      semanticsLabel: 'Game actions',
      child: SizedBox(
        width: 44,
        height: 30,
        child: Center(
          child: Icon(
            FIcons.ellipsis,
            color: context.chessColors.secondary,
            size: 17,
          ),
        ),
      ),
    );
    return GestureDetector(
      onLongPress: onMore,
      onSecondaryTap: onMore,
      child: DesktopTappable(
        onPress: onTap,
        borderRadius: const BorderRadius.all(radius),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.all(radius),
            color: context.chessColors.panel,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment(-1, .26),
                    end: Alignment(1, -.26),
                    colors: [Color(0xFFDDDDE0), Color(0xFFADAEB3)],
                  ),
                  borderRadius: BorderRadius.vertical(top: radius),
                ),
                child: Row(
                  children: [
                    Expanded(child: _Player(row.whitePlayer)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        score.isEmpty ? '*' : score.replaceAll('-', ' - '),
                        style: const TextStyle(
                          color: kBlackColor,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Expanded(child: _Player(row.blackPlayer, right: true)),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  7,
                  secondLine ? 4 : 0,
                  secondLine ? 7 : 0,
                  0,
                ),
                child: DefaultTextStyle.merge(
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 12,
                    height: 1.3,
                  ),
                  child: Row(
                    children: [
                      TempoIcon(
                        category: classifyTimeControlCategory(
                          row.timeControl,
                          event: event,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(child: Text(event)),
                      if (code.isNotEmpty && code != '?') ...[
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 44),
                          child: Text(code),
                        ),
                      ],
                      if (played != null) ...[
                        const SizedBox(width: 6),
                        Text(
                          '${played.day.toString().padLeft(2, '0')}/${played.month.toString().padLeft(2, '0')}/${played.year}',
                        ),
                      ],
                      if (!secondLine) more,
                    ],
                  ),
                ),
              ),
              if (secondLine)
                Padding(
                  padding: const EdgeInsets.only(left: 7, bottom: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 5,
                          runSpacing: 5,
                          children: [for (final label in tags) _Tag(label)],
                        ),
                      ),
                      if (locked)
                        Icon(
                          FIcons.lock,
                          size: 14,
                          color: context.chessColors.secondary,
                          semanticLabel: 'Locked',
                        ),
                      more,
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

class _Player extends StatelessWidget {
  const _Player(this.player, {this.right = false});
  final PlayerCard player;
  final bool right;

  @override
  Widget build(BuildContext context) {
    final flag = BackfilledFederationFlag(
      federation:
          player.countryCode.isEmpty ? player.federation : player.countryCode,
      fideId: player.fideId,
      width: 14,
      height: 10,
      borderRadius: BorderRadius.circular(2),
    );
    final title = ChessTitleUtils.normalize(player.title);
    return Column(
      crossAxisAlignment:
          right ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment:
              right ? MainAxisAlignment.end : MainAxisAlignment.start,
          children: [
            if (!right) ...[flag, const SizedBox(width: 6)],
            Flexible(
              child: Text(
                player.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF0E1A1C),
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (right) ...[const SizedBox(width: 6), flag],
          ],
        ),
        const SizedBox(height: 2),
        Text(
          [
            if (title.isNotEmpty) title,
            if (player.rating > 0) player.displayRating,
          ].join(' '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Color(0xFF4A5259), fontSize: 12),
        ),
      ],
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.label);
  final String label;
  @override
  Widget build(BuildContext context) {
    final color = likeTagByLabel(label)?.color ?? context.chessColors.secondary;
    return Container(
      constraints: const BoxConstraints(maxWidth: 160),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .16),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: .35)),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: 10,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class PhoneLibraryTagFilter extends StatelessWidget {
  const PhoneLibraryTagFilter({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.onPress,
  });
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final color = likeTagByLabel(label)?.color ?? context.chessColors.secondary;
    return Semantics(
      selected: selected,
      child: DesktopTappable(
        onPress: onPress,
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          constraints: const BoxConstraints(minHeight: 38, maxWidth: 202),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: color.withValues(alpha: selected ? .22 : .08),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: color.withValues(alpha: selected ? .85 : .32),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color:
                        selected
                            ? context.chessColors.foreground
                            : context.chessColors.secondary,
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$count',
                style: TextStyle(
                  color:
                      selected
                          ? context.chessColors.foreground
                          : context.chessColors.secondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
