import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/database_game_label.dart';

import 'package:chessever/providers/player_backfill_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/chess_title_utils.dart';
import 'package:chessever/utils/local_pgn_metadata.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';
import 'package:chessever/widgets/skeleton_widget.dart';

const _kTitleStyle = TextStyle(
  color: kLightYellowColor,
  fontSize: 11,
  fontWeight: FontWeight.w700,
  height: 1.1,
);
const double _kLibraryPlayerFlagGap = 6;
const double _kLibraryPlayerTitleGap = 4;
const double _kLibraryPlayerRatingGap = 5;

/// Player cell for the local games table: federation flag + title + name.
///
/// Keeps local PGN player/study labels verbatim, like the database rail.
/// Flag/title geometry matches the other Library tables. TWIC-style exports carry
/// `WhiteTitle`/`WhiteFideId` but no country tag, so both the flag and the
/// title resolve on demand through the chess_players FIDE-ID lookup (repo-level
/// per-ID cache, negative hits included) while a shimmer holds the title slot.
/// Import itself never waits on this.
class LocalGamePlayerCell extends ConsumerWidget {
  const LocalGamePlayerCell({
    super.key,
    required this.metadata,
    required this.side,
    this.padding = const EdgeInsets.symmetric(horizontal: 8),
    this.rating = '',
    this.unknownSideLabel = false,
  });

  final Map<String, dynamic> metadata;
  final String side;
  final EdgeInsetsGeometry padding;

  /// Optional trailing inline rating (e.g. `1774`). Rendered like the shared
  /// [LibraryTablePlayerCell] so the compact mini-preview table — which folds
  /// the Elo into the player column instead of a separate Elo column — matches
  /// the cloud/TWIC mini previews. Blank hides it (the wide full-table view
  /// keeps its dedicated Elo columns and leaves this empty).
  final String rating;

  /// When true, a missing or placeholder name renders as `White ?` / `Black ?`
  /// instead of an empty cell, so a local database row whose players were
  /// never known is not painted as a blank row that looks broken. Off by
  /// default: cloud and mini-preview tables keep hiding unknown placeholders.
  final bool unknownSideLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rawName = metadata[side]?.toString().trim() ?? '';
    final displayName = databaseGamePlayerLabel(
      rawName,
      side,
      showUnknown: unknownSideLabel,
    );
    if (displayName.isEmpty) {
      return Padding(padding: padding, child: const SizedBox.shrink());
    }
    final fideId = localPgnFideId(metadata, side);
    final titleChip = _buildTitleChip(ref, fideId);

    return Padding(
      padding: padding,
      child: Row(
        children: [
          BackfilledFederationFlag(
            federation: localPgnFederation(metadata, side),
            fideId: fideId,
            playerName: displayName,
            width: 18,
            height: 13,
            borderRadius: BorderRadius.circular(2),
          ),
          const SizedBox(width: _kLibraryPlayerFlagGap),
          if (titleChip != null) ...[
            titleChip,
            const SizedBox(width: _kLibraryPlayerTitleGap),
          ],
          Expanded(
            child: Text(
              displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                height: 1.1,
                letterSpacing: 0,
              ),
            ),
          ),
          if (rating.trim().isNotEmpty) ...[
            const SizedBox(width: _kLibraryPlayerRatingGap),
            Text(
              rating.trim(),
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 11,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget? _buildTitleChip(WidgetRef ref, int? fideId) {
    final tagTitle = ChessTitleUtils.normalize(localPgnTitle(metadata, side));
    if (tagTitle.isNotEmpty) return _titleText(tagTitle);
    // A title tag only for the opponent means this player was untitled when
    // the game was played; today's title would be wrong.
    if (ChessTitleUtils.carriesTitles(metadata)) return null;
    if (fideId == null) return null;
    return ref
        .watch(chessPlayerByFideIdProvider(fideId))
        .when<Widget?>(
          data: (player) {
            final resolved = ChessTitleUtils.normalize(player?.title ?? '');
            return resolved.isEmpty ? null : _titleText(resolved);
          },
          error: (_, _) => null,
          loading:
              () =>
                  const SkeletonWidget(child: Text('GM', style: _kTitleStyle)),
        );
  }

  Widget _titleText(String title) {
    return Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _kTitleStyle,
    );
  }
}
