import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import 'package:chessever/desktop/widgets/fide_photo_rendition.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/services/fide_photo_service.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/awarded_points.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';

/// The player and team lists share a rank gutter and a score anchored to the
/// trailing edge. Only the identity column gives up space to a long score.
class PhoneStandingFrame extends StatelessWidget {
  const PhoneStandingFrame({
    super.key,
    required this.rank,
    required this.semanticsLabel,
    required this.onOpen,
    required this.avatar,
    required this.identity,
    required this.score,
  });

  final int rank;
  final String semanticsLabel;
  final VoidCallback onOpen;
  final Widget Function(double size) avatar;
  final Widget identity;
  final Widget score;

  @override
  Widget build(BuildContext context) => DesktopTappable(
    onPress: onOpen,
    semanticsLabel: semanticsLabel,
    hoverColor: context.chessColors.hover,
    child: ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, bounds) {
          final narrow = bounds.maxWidth < 360;
          final gap = narrow ? 8.0 : 12.0;
          return Container(
            padding: EdgeInsets.all(gap),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: context.chessColors.divider),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '$rank',
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                SizedBox(width: gap),
                avatar(narrow ? 48 : 56),
                SizedBox(width: gap),
                Expanded(child: identity),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: bounds.maxWidth * .24),
                  child: FittedBox(fit: BoxFit.scaleDown, child: score),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

/// Mirrors the phone app's standings card using the web event snapshot.
class PhoneStandingRow extends HookWidget {
  const PhoneStandingRow({
    super.key,
    required this.player,
    required this.rank,
    required this.onOpenScoreCard,
    this.photoResolver,
    this.trailing,
    this.semanticsLabel,
  });

  final PlayerStandingModel player;

  /// A different numeric ranking, such as a community like count.
  final Widget? trailing;
  final String? semanticsLabel;
  final int rank;
  final VoidCallback onOpenScoreCard;
  final Future<String?> Function(String? fideId)? photoResolver;

  @override
  Widget build(BuildContext context) {
    final fideId = player.fideId?.toString();
    final photo = useFuture(
      useMemoized(
        () =>
            fideId == null
                ? null
                : (photoResolver ?? FidePhotoService.getPhotoUrlOrNull)(fideId),
        [fideId, photoResolver],
      ),
      preserveState: false,
    );
    final title = player.title?.trim() ?? '';
    final federation = player.countryCode.trim();
    final showFlag = federation.isNotEmpty && federation != '?';
    final rating = player.shownRating;
    final change = player.shownRatingChange;
    final delta = change > 0 ? '+$change' : '$change';
    final raw = player.matchScore?.split('/').first.trim() ?? '';
    final numeric = double.tryParse(raw);
    final points =
        numeric != null && numeric.isFinite
            ? formatAwardedPoints(numeric)
            : raw;

    return PhoneStandingFrame(
      rank: rank,
      semanticsLabel:
          semanticsLabel ??
          [
            'Rank $rank',
            if (title.isNotEmpty) title,
            player.name,
            if (showFlag) federation,
            if (rating > 0) 'Rating $rating',
            if (change != 0) 'Rating change $delta',
            if (points.isNotEmpty) '$points points',
            'Open scorecard',
          ].join(', '),
      onOpen: onOpenScoreCard,
      avatar:
          (size) => MediaQuery.withNoTextScaling(
            child: Stack(
              children: [
                PlayerInitialsAvatar(
                  photoUrl: fidePhotoRendition(
                    photo.data,
                    (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
                  ),
                  initials: getPlayerInitials(player.name),
                  size: size,
                  borderRadius: 8,
                ),
                // The shared title badge scales to the viewport height. Size this
                // band to the avatar so it stays legible in short browser windows.
                if (title.isNotEmpty)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      height: 14,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: getTitleBadgeColor(title),
                        borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(8),
                        ),
                      ),
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: context.chessColors.foreground,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      identity: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            player.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (showFlag || rating > 0 || change != 0) ...[
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showFlag) ...[
                    FederationFlag(
                      federation: federation,
                      width: 18,
                      height: 12,
                      borderRadius: BorderRadius.circular(2),
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (rating > 0)
                    Text(
                      '$rating',
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 14,
                      ),
                    ),
                  if (change != 0) ...[
                    if (rating > 0) const SizedBox(width: 4),
                    Text(
                      delta,
                      style: TextStyle(
                        color:
                            change > 0
                                ? context.chessColors.success
                                : context.chessColors.error,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
      score:
          trailing ??
          Text(
            points.isEmpty ? '–' : points,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
    );
  }
}
