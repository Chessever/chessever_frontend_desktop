import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_player_title_chip.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/fide_photo_rendition.dart';
import 'package:chessever/desktop/widgets/motion_card.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/services/fide_photo_service.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/country_utils.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';

enum _PlayerCardAction { profile, favorite }

/// The players of Favorites and Countrymen as a grid of cards: as many
/// columns as [minCardWidth] allows, one on a phone.
class DesktopPlayerCardSliverGrid extends StatelessWidget {
  const DesktopPlayerCardSliverGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  static const double minCardWidth = 300;
  static const double cardHeight = 76;

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) {
      const gap = PageGrid.space3;
      final columns = math.max(
        1,
        ((constraints.crossAxisExtent + gap) / (minCardWidth + gap)).floor(),
      );
      return SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: gap,
          crossAxisSpacing: gap,
          mainAxisExtent:
              cardHeight +
              (MediaQuery.textScalerOf(context).scale(28) - 28).clamp(0, 40),
        ),
        itemCount: itemCount,
        itemBuilder: itemBuilder,
      );
    },
  );
}

/// One player: the photo, the name over the title, federation and rating,
/// and the heart that follows or unfollows. A click opens the profile.
class DesktopPlayerCard extends ConsumerStatefulWidget {
  const DesktopPlayerCard({
    super.key,
    required this.player,
    required this.isFavorite,
    required this.onFavoriteTap,
  });

  final PlayerStandingModel player;
  final bool isFavorite;
  final FutureOr<void> Function() onFavoriteTap;

  @override
  ConsumerState<DesktopPlayerCard> createState() => _DesktopPlayerCardState();
}

class _DesktopPlayerCardState extends ConsumerState<DesktopPlayerCard> {
  void _openProfile() {
    final p = widget.player;
    openPlayerProfile(
      ref,
      PlayerProfileArgs(
        playerName: p.name,
        fideId: p.fideId,
        title: p.title,
        federation: p.countryCode.trim().isEmpty ? null : p.countryCode.trim(),
        rating: p.score > 0 ? p.score : null,
        gamebasePlayerId: p.gamebasePlayerId,
        memorialSourceIdentity: p.memorialSourceIdentity,
        memorialRouteId: p.memorialRouteId,
      ),
    );
  }

  String get _favoriteLabel =>
      widget.isFavorite ? 'Remove from favorites' : 'Add favorite';

  Future<void> _showContextMenu(Offset position) async {
    final picked = await showDesktopContextMenu<_PlayerCardAction>(
      context: context,
      position: position,
      width: 238,
      entries: [
        const DesktopContextMenuItem(
          value: _PlayerCardAction.profile,
          icon: Icons.person_outline_rounded,
          label: 'Open profile',
        ),
        const DesktopContextMenuDivider(),
        DesktopContextMenuItem(
          value: _PlayerCardAction.favorite,
          icon:
              widget.isFavorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
          label: _favoriteLabel,
          destructive: widget.isFavorite,
        ),
      ],
    );
    if (picked == null || !mounted) return;
    switch (picked) {
      case _PlayerCardAction.profile:
        _openProfile();
      case _PlayerCardAction.favorite:
        await widget.onFavoriteTap();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    final colors = context.chessColors;
    final federation = p.countryCode.trim();
    final hasFederation =
        federation.isNotEmpty && !CountryUtils.isWithoutCountry(federation);
    final matchScore = p.matchScore ?? '';
    final radius = BorderRadius.circular(12);
    return ClickCursor(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _openProfile,
        onSecondaryTapDown:
            (details) => unawaited(_showContextMenu(details.globalPosition)),
        child: MotionCard(
          borderRadius: 12,
          hoverBuilder:
              (context, hover, child) => DecoratedBox(
                decoration: BoxDecoration(
                  color: Color.lerp(colors.panel, colors.hover, hover),
                  borderRadius: radius,
                  border: Border.all(
                    color:
                        Color.lerp(
                          colors.divider,
                          colors.accent.withValues(alpha: 0.4),
                          hover,
                        )!,
                  ),
                ),
                child: child,
              ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(1, 1, 4, 1),
            child: Row(
              children: [
                // The photo fills the card's start, edge to edge.
                ClipRRect(
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(11),
                  ),
                  child: LayoutBuilder(
                    builder:
                        (context, constraints) => DesktopPlayerPhoto(
                          player: p,
                          size: constraints.maxHeight,
                          radius: 0,
                        ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.foreground,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          if (p.title case final title? when title.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: DesktopPlayerTitleChip(
                                title: title,
                                compact: true,
                              ),
                            ),
                          if (hasFederation) ...[
                            FederationFlag(
                              federation: federation,
                              width: 18,
                              height: 12,
                              borderRadius: BorderRadius.circular(2),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              federation.toUpperCase(),
                              style: TextStyle(
                                color: colors.metadata,
                                fontSize: 13,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          if (p.shownRating > 0) ...[
                            Text(
                              '${p.shownRating}',
                              style: TextStyle(
                                color: colors.foreground,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                height: 1.2,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                          if (matchScore.isNotEmpty) ...[
                            const SizedBox(width: 10),
                            Text(
                              matchScore,
                              style: TextStyle(
                                color: colors.metadata,
                                fontSize: 13,
                                height: 1.2,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                DesktopTooltip(
                  message: _favoriteLabel,
                  child: _Heart(
                    active: widget.isFavorite,
                    label: _favoriteLabel,
                    onTap: () => unawaited(Future.sync(widget.onFavoriteTap)),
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

/// A player's FIDE photo, or their initials.
class DesktopPlayerPhoto extends StatelessWidget {
  const DesktopPlayerPhoto({
    super.key,
    required this.player,
    required this.size,
    this.radius,
  });

  final PlayerStandingModel player;
  final double size;

  /// Null is a circle.
  final double? radius;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: FutureBuilder<String?>(
      future: FidePhotoService.getPhotoUrlOrNull(player.fideId?.toString()),
      builder:
          (context, snap) => PlayerInitialsAvatar(
            photoUrl: fidePhotoRendition(
              snap.data,
              (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
            ),
            initials: _initials(player.name),
            size: size,
            borderRadius: radius ?? size / 2,
            plainInitials: true,
          ),
    ),
  );
}

class _Heart extends StatefulWidget {
  const _Heart({
    required this.active,
    required this.label,
    required this.onTap,
  });

  final bool active;
  final String label;
  final VoidCallback onTap;

  @override
  State<_Heart> createState() => _HeartState();
}

class _HeartState extends State<_Heart> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return Semantics(
      button: true,
      toggled: widget.active,
      label: widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: SizedBox.square(
            dimension: 44,
            child: Icon(
              widget.active
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              size: 19,
              color:
                  widget.active
                      ? colors.error
                      : _hovered
                      ? colors.foreground
                      : colors.metadata,
            ),
          ),
        ),
      ),
    );
  }
}

String _initials(String name) {
  final parts = name.split(',');
  final words =
      parts.length > 1
          ? [parts[0].trim(), parts[1].trim()]
          : name.trim().split(RegExp(r'\s+'));
  return words
      .take(2)
      .map((word) => word.isEmpty ? '' : word[0])
      .join()
      .toUpperCase();
}
