import 'package:flutter/widgets.dart';

import 'package:chessever/theme/app_theme.dart';

/// Labels a group of games without adding a keyboard stop.
class DesktopGameSectionHeading extends StatelessWidget {
  const DesktopGameSectionHeading({
    super.key,
    required this.label,
    required this.gameCount,
    this.liveCount = 0,
    this.details = const [],
  });

  final String label;

  /// Omit the count while the feed only has part of a section.
  final int? gameCount;
  final int liveCount;
  final List<String> details;

  static TextStyle _detailStyle(BuildContext context) => TextStyle(
    color: context.chessColors.secondary,
    fontSize: 13,
    fontWeight: FontWeight.w500,
    height: 1.35,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      heightFactor: 1,
      child: Semantics(
        container: true,
        header: true,
        child: Wrap(
          spacing: 10,
          runSpacing: 3,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              label,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
            if (gameCount case final count?)
              Text(
                count == 1 ? '1 game' : '$count games',
                style: _detailStyle(context),
              ),
            if (liveCount > 0)
              Text(
                '$liveCount live',
                style: _detailStyle(context).copyWith(
                  color: context.chessColors.active,
                  fontWeight: FontWeight.w600,
                ),
              ),
            for (final detail in details)
              Text(detail, style: _detailStyle(context)),
          ],
        ),
      ),
    );
  }
}
