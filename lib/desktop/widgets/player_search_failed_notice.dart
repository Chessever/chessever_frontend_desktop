import 'package:flutter/material.dart';

import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/theme/app_theme.dart';

/// Says that a player search failed and offers another try, so missing
/// players are not read as "no such player".
class PlayerSearchFailedNotice extends StatelessWidget {
  const PlayerSearchFailedNotice({
    super.key,
    required this.onRetry,
    this.retrying = false,
    this.padding = EdgeInsets.zero,
  });

  final VoidCallback onRetry;
  final bool retrying;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 16,
            color: context.chessColors.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              "Player search didn't finish",
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 12.5,
              ),
            ),
          ),
          const SizedBox(width: 8),
          DesktopHeaderActionButton(
            label: 'Retry',
            icon: Icons.refresh_rounded,
            loading: retrying,
            onPress: onRetry,
          ),
        ],
      ),
    );
  }
}
