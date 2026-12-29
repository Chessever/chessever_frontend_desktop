import 'package:flutter/material.dart';

import 'package:chessever/desktop/services/local_chess_game_filter.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';

/// The filters of a player's games that are one click away: colour, time
/// control, date and online. The rest is behind "More filters".
class PlayerGamesQuickFilters extends StatelessWidget {
  const PlayerGamesQuickFilters({
    super.key,
    required this.filter,
    required this.onChanged,
  });

  final LocalChessGameFilter filter;
  final ValueChanged<LocalChessGameFilter> onChanged;

  static const _timeControls = <(String?, String)>[
    (null, 'All'),
    ('classical', 'Classical'),
    ('rapid', 'Rapid'),
    ('blitz', 'Blitz'),
    ('bullet', 'Bullet'),
  ];

  /// The lengths match the Overview's 1Y and 6M.
  static const _periods = <(int?, String)>[
    (null, 'All time'),
    (1826, '5Y'),
    (365, '1Y'),
    (180, '6M'),
  ];

  @override
  Widget build(BuildContext context) {
    final base = filter.base;
    final timeControl = filter.selectedTimeControl;
    final otbOnly = base.online == GameOnlineFilter.otb;
    return Wrap(
      spacing: PageGrid.space3,
      runSpacing: PageGrid.space2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        DesktopFilterGroup(
          label: 'Color',
          child: DesktopSegmentedTabs<GameColorFilter>(
            selected: base.color,
            onChanged:
                (color) => onChanged(
                  filter.copyWith(base: base.copyWith(color: color)),
                ),
            tabs: const [
              DesktopSegmentedTab(value: GameColorFilter.all, label: 'Both'),
              DesktopSegmentedTab(
                value: GameColorFilter.white,
                label: 'White',
                mark: _SideDot(white: true),
              ),
              DesktopSegmentedTab(
                value: GameColorFilter.black,
                label: 'Black',
                mark: _SideDot(white: false),
              ),
            ],
          ),
        ),
        DesktopFilterGroup(
          label: 'Time control',
          child: DesktopSegmentedTabs<String?>(
            selected: timeControl,
            onChanged: (value) => onChanged(filter.withTimeControl(value)),
            tabs: [
              for (final (value, label) in _timeControls)
                DesktopSegmentedTab(value: value, label: label),
            ],
          ),
        ),
        DesktopFilterGroup(
          label: 'Date range',
          child: DesktopSegmentedTabs<int?>(
            selected: filter.recentDays,
            onChanged: (days) => onChanged(filter.withRecentDays(days)),
            tabs: [
              for (final (days, label) in _periods)
                DesktopSegmentedTab(value: days, label: label),
            ],
          ),
        ),
        DesktopSegmentButton(
          label: 'Hide online',
          toggle: true,
          selected: otbOnly,
          onPress:
              () => onChanged(
                filter.copyWith(
                  base: base.copyWith(
                    online:
                        otbOnly ? GameOnlineFilter.all : GameOnlineFilter.otb,
                  ),
                ),
              ),
        ),
      ],
    );
  }
}

class _SideDot extends StatelessWidget {
  const _SideDot({required this.white});

  final bool white;

  @override
  Widget build(BuildContext context) => Container(
    width: 11,
    height: 11,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: white ? Colors.white : Colors.black,
      border: Border.all(color: context.chessColors.secondary),
    ),
  );
}
