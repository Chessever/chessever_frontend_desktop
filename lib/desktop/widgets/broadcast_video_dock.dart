import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:chessever/desktop/widgets/game_drag_source.dart';
import 'package:chessever/desktop/widgets/resizable_split_view.dart';

/// The board's left column, used for event video and other in-context lists.
SplitChild boardGamesRailSplitChild({
  required Widget games,
  required double initialWeight,
  required bool initiallyCollapsed,
  required bool hasDockedVideo,
}) => SplitChild(
  minSize: 220,
  // Independent board/analysis minimums are the limit for a video column.
  maxSize: hasDockedVideo ? null : 520,
  initialWeight: initialWeight,
  label: 'Games',
  collapsedIcon: Icons.view_list_rounded,
  dismissible: true,
  initialCollapsed: initiallyCollapsed,
  child: MetaData(
    metaData: boardGamesRailArea,
    child: BroadcastVideoGamesColumn(games: games),
  ),
);

/// Routes the Board's single video owner into the games or analysis rail.
/// The games widget itself stays independent of per-game video updates.
class BroadcastVideoDock extends InheritedWidget {
  const BroadcastVideoDock({
    super.key,
    required this.inGamesRail,
    required this.railHeight,
    required this.buildPlayer,
    this.config,
    required super.child,
  });

  final bool inGamesRail;
  final double railHeight;
  final Widget Function(double? maxPlayerHeight) buildPlayer;

  /// Value-equatable snapshot of the inputs read by [buildPlayer]. Supplying
  /// this prevents fresh closures allocated on every `BoardPane` build (clock
  /// ticks, moves, hover previews) from rebuilding [BroadcastVideoPanel].
  final Object? config;

  @override
  bool updateShouldNotify(BroadcastVideoDock oldWidget) =>
      inGamesRail != oldWidget.inGamesRail ||
      railHeight != oldWidget.railHeight ||
      (config != null || oldWidget.config != null
          ? config != oldWidget.config
          : buildPlayer != oldWidget.buildPlayer);
}

class BroadcastVideoDockSlot extends StatelessWidget {
  const BroadcastVideoDockSlot({super.key, required this.inGamesRail});

  final bool inGamesRail;

  @override
  Widget build(BuildContext context) {
    final dock =
        context.dependOnInheritedWidgetOfExactType<BroadcastVideoDock>();
    if (dock == null || dock.inGamesRail != inGamesRail) {
      return const SizedBox.shrink();
    }
    // Keep the tabs, search field and several rows scrollable even with the
    // video enlarged. The width can now buy real 16:9 player height.
    final maxPlayerHeight =
        inGamesRail && dock.railHeight.isFinite
            ? math.max(
              0.0,
              dock.railHeight - math.max(240, dock.railHeight * .30) - 50,
            )
            : null;
    return dock.buildPlayer(maxPlayerHeight);
  }
}

/// The stream and the Games / Standings rail are siblings. The stream is not
/// part of the tabs, their focus scope, or their scrollable content.
class BroadcastVideoGamesColumn extends StatelessWidget {
  const BroadcastVideoGamesColumn({super.key, required this.games});

  final Widget games;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const BroadcastVideoDockSlot(inGamesRail: true),
      Expanded(child: games),
    ],
  );
}
