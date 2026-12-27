import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:forui/forui.dart' show FIcons;

import 'package:chessever/desktop/events/phone_event_header.dart'
    show PhoneEventButton;
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart'
    show PhoneWebActions;
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/widgets/player_profile_view.dart';
import 'package:chessever/theme/app_theme.dart';

/// Desktop pane that hosts a player's full profile.
///
/// Resolves the per-tab `PlayerProfileArgs` and renders the desktop-native
/// [PlayerProfileView] (left identity column + right tabs). Replaces the
/// previous shim that embedded the mobile `PlayerProfileScreen` verbatim.
class PlayerProfilePane extends ConsumerWidget {
  const PlayerProfilePane({super.key, required this.tabId});

  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final args = ref.watch(playerProfileByTabIdProvider)[tabId];
    if (args == null) return const _EmptyState();

    // Re-key the view on player identity so the IndexedStack tab bodies
    // (and their preserved scroll positions) reset cleanly on tab swap.
    return PlayerProfileView(
      key: ValueKey<String>(
        '${args.playerName}|${args.fideId ?? ''}|'
        '${args.memorialSourceIdentity ?? ''}|${args.dataSource.name}',
      ),
      tabId: tabId,
      args: args,
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final back =
        isCompactWebLayout(context)
            ? PhoneWebActions.maybeOf(context)?.onBack
            : null;
    final message = Container(
      color: context.chessColors.background,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(32),
      child: Text(
        'No player profile open.',
        style: TextStyle(color: context.chessColors.secondary, fontSize: 13),
      ),
    );
    if (back == null) return message;
    // The compact shell leaves Back to the pane, even for a restored tab
    // whose player data is no longer available.
    return Stack(
      fit: StackFit.expand,
      children: [
        message,
        PositionedDirectional(
          top: 4,
          start: 0,
          child: PhoneEventButton(
            label: 'Back',
            icon: const Icon(FIcons.chevronLeft, size: 26),
            onPress: back,
          ),
        ),
      ],
    );
  }
}
