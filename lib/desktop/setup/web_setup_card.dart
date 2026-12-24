import 'dart:async';

import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/setup/web_setup.dart';
import 'package:chessever/desktop/setup/web_setup_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';

/// Home's way into the setup, for readers who follow nobody yet. Nothing where
/// it is not offered.
class WebSetupCard extends ConsumerWidget {
  const WebSetupCard({super.key, this.padding = EdgeInsets.zero});

  /// Around the card, and gone with it.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(webSetupOfferedProvider)) return const SizedBox.shrink();
    void open() => unawaited(showWebSetup(context));
    const tone = PremiumTone.scene;
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        const PremiumHeadline(
          'Make ChessEver yours',
          size: 27,
          color: Colors.white,
        ),
        Text(
          'Pick your country and up to $kWebSetupPlayers favorite players.',
          style: const TextStyle(
            color: Color(0xFFE3EEF4),
            fontSize: 14,
            height: 1.4,
          ),
        ),
      ],
    );
    final start = FTheme(
      data: context.chessColors.forui,
      child: FButton(
        mainAxisSize: MainAxisSize.min,
        onPress: open,
        style: FButtonStyle.primary(
          (style) => style.copyWith(
            decoration: FWidgetStateMap({
              WidgetState.hovered | WidgetState.focused: BoxDecoration(
                color: Color.lerp(tone.accent, Colors.white, .18),
                borderRadius: BorderRadius.circular(22),
              ),
              WidgetState.any: BoxDecoration(
                color: tone.accent,
                borderRadius: BorderRadius.circular(22),
              ),
            }),
            contentStyle:
                (content) => content.copyWith(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 12,
                  ),
                ),
          ),
        ),
        child: Text(
          'Get started',
          style: TextStyle(
            color: tone.onAccent,
            fontSize: 14.5,
            height: 1.3,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
    return Padding(
      padding: padding,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          children: [
            const Positioned.fill(
              child: PaywallBackdrop(
                PaywallScene(PaywallArt.dusk, PaywallSubject.lineup),
                alignment: Alignment(0, -.5),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 18, 18),
              child: LayoutBuilder(
                builder:
                    (context, box) =>
                        box.maxWidth < 560
                            ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(right: 34),
                                  child: words,
                                ),
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    start,
                                    const Spacer(),
                                    const _Faces(),
                                  ],
                                ),
                              ],
                            )
                            : Row(
                              children: [
                                const _Faces(),
                                Expanded(child: words),
                                const SizedBox(width: 20),
                                start,
                                const SizedBox(width: 44),
                              ],
                            ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              // On the scene, which is dark in both themes.
              child: Theme(
                data: AppTheme.darkTheme,
                child: DesktopDialogIconButton(
                  icon: Icons.close_rounded,
                  tooltip: 'Close',
                  onPress: ref.read(webSetupStoreProvider.notifier).closeCard,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The best three players of the reader's country: whom the setup would show
/// them first.
class _Faces extends ConsumerWidget {
  const _Faces();

  static const _size = 52.0;
  static const _step = 38.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final country = ref.watch(countryDropdownProvider).valueOrNull?.countryCode;
    if (country == null) return const SizedBox.shrink();
    final players =
        ref
            .watch(webSetupPlayersProvider((country: country, query: '')))
            .valueOrNull
            ?.take(3)
            .toList() ??
        const [];
    if (players.isEmpty) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(right: 20),
        child: SizedBox(
          width: _step * (players.length - 1) + _size,
          height: _size,
          child: Stack(
            children: [
              for (final (i, player) in players.indexed.toList().reversed)
                Positioned(
                  left: _step * i,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: _Face(player, _size - 4),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// FIDE's photos hold the face in their upper part, so a small circle comes
/// closer.
class _Face extends ConsumerWidget {
  const _Face(this.player, this.size);

  final WebSetupPlayer player;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url =
        ref.watch(playerPhotoProvider(int.tryParse(player.fideId))).valueOrNull;
    final side = url == null ? size : size * 1.6;
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: OverflowBox(
          alignment: Alignment.topCenter,
          maxWidth: side,
          maxHeight: side,
          child: PlayerInitialsAvatarCompact(
            photoUrl: url,
            initials: getPlayerInitials(player.name),
            size: side,
            borderRadius: 0,
          ),
        ),
      ),
    );
  }
}
