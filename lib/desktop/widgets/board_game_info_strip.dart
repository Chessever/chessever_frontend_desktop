import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/board_tab_sound_mute.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/theme/app_theme.dart';

import 'board_3d/desktop_board_3d.dart';
import 'desktop_header_icon_button.dart';
import 'desktop_tooltip.dart';

/// The identity and controls of the active game, outside the board capture.
class BoardGameInfoStrip extends ConsumerWidget {
  const BoardGameInfoStrip({
    super.key,
    required this.tabId,
    required this.title,
    this.round,
    this.boardNumber,
  });

  static const double height = 32;

  final String tabId;
  final String title;
  final String? round;
  final int? boardNumber;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final soundEnabled = ref.watch(
      boardSettingsProviderNew.select(
        (settings) => settings.valueOrNull?.soundEnabled ?? true,
      ),
    );
    final muted = ref.watch(isBoardTabSoundMutedProvider(tabId));
    final muteTooltip =
        !soundEnabled
            ? 'Move sounds are off in Board Settings'
            : muted
            ? 'Unmute move sounds'
            : 'Mute move sounds';
    final info = [
      title,
      if (round case final label?) label,
      if (boardNumber case final number?) 'Board $number',
    ].join(' / ');

    return boardViewControlRegion(
      SizedBox(
        height: height,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: kDividerColor)),
          ),
          child: Padding(
            padding: const EdgeInsets.only(left: 6, right: 2, bottom: 3),
            child: Row(
              children: [
                Expanded(
                  child: DesktopTooltip(
                    message: info,
                    child: Text.rich(
                      TextSpan(
                        text: title,
                        style: const TextStyle(
                          color: kWhiteColor,
                          fontWeight: FontWeight.w600,
                        ),
                        children: [
                          if (round case final label?)
                            TextSpan(
                              text: '  /  $label',
                              style: const TextStyle(
                                color: kWhiteColor70,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          if (boardNumber case final number?)
                            TextSpan(
                              text: '  /  Board $number',
                              style: const TextStyle(
                                color: kWhiteColor70,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                DesktopBoardViewSelector(
                  workspace: 'board:$tabId',
                  inStrip: true,
                ),
                const SizedBox(width: 4),
                SizedBox.square(
                  dimension: 26,
                  child: DesktopHeaderIconButton(
                    icon:
                        soundEnabled && !muted
                            ? Icons.volume_up_outlined
                            : Icons.volume_off_outlined,
                    message: muteTooltip,
                    disabled: !soundEnabled,
                    unboxed: true,
                    onPress:
                        () => ref
                            .read(boardTabSoundMuteProvider.notifier)
                            .toggle(tabId),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
