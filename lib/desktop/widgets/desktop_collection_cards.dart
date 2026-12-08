import 'dart:math' as math;

import 'package:chessever/desktop/state/signed_out_events_presentation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart'
    show scrollHoverSuppressed;
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/screens/group_event/widget/premium_collection_cards.dart'
    show FavoritePlayersGridBackground, FlagFullBackground;
import 'package:chessever/screens/premium_games/providers/premium_games_provider.dart';
import 'package:chessever/theme/app_theme.dart';

/// Where each Discovery entry on Home leads. One set of actions drives both
/// the tile grid and the toolbar dock it folds into, so they never disagree.
@immutable
class DesktopDiscoveryActions {
  const DesktopDiscoveryActions({
    required this.onFavoritesTap,
    required this.onCountrymenTap,
    required this.onCollectionsTap,
    required this.onLikesTap,
    required this.onNewsTap,
    required this.onReportsTap,
    required this.onSmartCollectionTap,
    // Head to Head is hidden for now; restore with its tile below.
    // required this.onHeadToHeadTap,
  });

  final VoidCallback onFavoritesTap;
  final VoidCallback onCountrymenTap;
  final VoidCallback onCollectionsTap;

  /// The community Likes ranking (the phone's Discovery › Likes).
  final VoidCallback onLikesTap;

  /// Chess news (the phone's Discovery › News).
  final VoidCallback onNewsTap;

  /// Games with engine reports (the phone's Discovery › Reports).
  final VoidCallback onReportsTap;
  final ValueChanged<PremiumGamesType> onSmartCollectionTap;

  // Head to Head is hidden for now, as on the phone. The pane, its tab and
  // its data layer stay in the tree; restore this, the `headToHead` tile and
  // the `/app/head-to-head` routes together to bring it back.
  // /// The score of two players or two countries (the phone's Discovery ›
  // /// Head to Head).
  // final VoidCallback onHeadToHeadTap;
}

/// The tile surface: one tonal step above the page ([kBackgroundColor]) and
/// below raised cards ([kBlack2Color]), so the tiles read as set into it.
const Color _kTileSurface = Color(0xFF141416);

/// The phone art is drawn on #0A0A0A. This lifts that ground to exactly
/// [_kTileSurface] (0x0A→0x14, 0x0A→0x16) and leaves white where it is, so
/// a picture sits on the tile with no darker rectangle behind it.
const ColorFilter _kArtOnTileSurface = ColorFilter.matrix(<double>[
  0.9592, 0, 0, 0, 10.41, //
  0, 0.9510, 0, 0, 12.49, //
  0, 0, 0.9510, 0, 12.49, //
  0, 0, 0, 1, 0, //
]);

/// Tile height and the gap between tiles (Home v3).
const double kDiscoveryTileHeight = 100;
const double kDiscoveryTileGap = 12;

/// Space under the grid before the toolbar.
const double kDiscoveryGridBottomGap = 14;

/// A phone tile's width over its height, where the art is composed (the
/// phone's `HubSeatedSceneBackdrop.pairedAspect`). The picture keeps these
/// proportions on the tile's right, cropped as the phone crops it.
const double _kTileArtAspect = 174 / 108;

/// Below this width the grid wraps to two columns.
const double _kTwoColumnBelow = 640;

/// Height the grid occupies (tiles, gaps, bottom gap) at [width]. Home folds
/// it into the toolbar dock only when the list below can still scroll after
/// gaining this much room.
double desktopDiscoveryGridHeight(double width) {
  final rows = _discoveryRowCount(width >= _kTwoColumnBelow ? 4 : 2);
  return rows * kDiscoveryTileHeight +
      (rows - 1) * kDiscoveryTileGap +
      kDiscoveryGridBottomGap;
}

/// Rows the grid takes at [columns]: Favorites spans the first two rows of
/// the first column, the others fill the cells beside it, then whole rows.
int _discoveryRowCount(int columns) {
  final beside = 2 * (columns - 1);
  final rest = math.max(0, _DiscoveryEntry.values.length - 1 - beside);
  return 2 + (rest / columns).ceil();
}

/// The phone Discovery tab's entries, in its order (Feed is phone-only;
/// Favorites and Countrymen lead, as on desktop. Events is Home itself, so it
/// has no tile. Head to Head is hidden for now, as on the phone; its tile is
/// commented out below).
enum _DiscoveryEntry {
  favorites('Favorites'),
  countrymen('Countrymen'),
  collections('Collections', art: 'assets/pngs/hub_collections_simple.webp'),
  likes('Likes', art: 'assets/pngs/hub_most_liked_icon.webp'),
  news('News', art: 'assets/pngs/hub_news_simple.webp'),
  reports('Reports', art: 'assets/pngs/hub_reports_simple.webp'),
  miniatures('Miniatures', art: 'assets/pngs/hub_miniatures_icon.webp');

  // headToHead('Head to Head', art: 'assets/pngs/hub_versus_simple.webp');

  const _DiscoveryEntry(this.title, {this.art});

  final String title;

  /// The phone tile's artwork; null for the two live backgrounds.
  final String? art;

  VoidCallback action(DesktopDiscoveryActions actions) => switch (this) {
    favorites => actions.onFavoritesTap,
    countrymen => actions.onCountrymenTap,
    collections => actions.onCollectionsTap,
    likes => actions.onLikesTap,
    news => actions.onNewsTap,
    reports => actions.onReportsTap,
    miniatures =>
      () => actions.onSmartCollectionTap(PremiumGamesType.miniatures),
    // headToHead => actions.onHeadToHeadTap,
  };
}

/// Home's Discovery: the phone tab's tiles as a four-by-two grid (Home v3),
/// with Favorites standing two rows tall in the first column.
///
/// Each tile carries the phone's art on its right, faded into the tile from
/// the left, with the name bottom-left. Favorites shows the reader's starred
/// players and Countrymen their federation's flag. When the list below
/// scrolls, Home folds this grid into [DesktopDiscoveryDock] in the toolbar.
class DesktopCollectionCards extends StatelessWidget {
  const DesktopCollectionCards({super.key, required this.actions});

  final DesktopDiscoveryActions actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: kDiscoveryGridBottomGap),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final columns = width >= _kTwoColumnBelow ? 4 : 2;
          final tileWidth =
              (width - kDiscoveryTileGap * (columns - 1)) / columns;
          final entries = _DiscoveryEntry.values;
          Widget tile(int i, {double? width}) =>
              i < entries.length
                  ? _DiscoveryTile(
                    entry: entries[i],
                    width: width ?? tileWidth,
                    onTap: entries[i].action(actions),
                  )
                  : const SizedBox.shrink();
          Widget row(int start, int count) => SizedBox(
            height: kDiscoveryTileHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = start; i < start + count; i++) ...[
                  if (i > start) const SizedBox(width: kDiscoveryTileGap),
                  Expanded(child: tile(i)),
                ],
              ],
            ),
          );
          // Favorites stands two rows tall; the next tiles fill the two
          // rows beside it, on the same column lines as the rows below.
          final beside = columns - 1;
          final rows = <Widget>[
            SizedBox(
              height: kDiscoveryTileHeight * 2 + kDiscoveryTileGap,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: tileWidth, child: tile(0)),
                  const SizedBox(width: kDiscoveryTileGap),
                  Expanded(
                    child: Column(
                      children: [
                        row(1, beside),
                        const SizedBox(height: kDiscoveryTileGap),
                        row(1 + beside, beside),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ];
          for (
            var start = 1 + 2 * beside;
            start < entries.length;
            start += columns
          ) {
            rows
              ..add(const SizedBox(height: kDiscoveryTileGap))
              ..add(row(start, columns));
          }
          return Column(mainAxisSize: MainAxisSize.min, children: rows);
        },
      ),
    );
  }
}

class _DiscoveryTile extends StatefulWidget {
  const _DiscoveryTile({
    required this.entry,
    required this.width,
    required this.onTap,
  });

  final _DiscoveryEntry entry;
  final double width;
  final VoidCallback onTap;

  @override
  State<_DiscoveryTile> createState() => _DiscoveryTileState();
}

class _DiscoveryTileState extends State<_DiscoveryTile> {
  bool _hovered = false;
  bool _focused = false;

  void _setHovered(bool hovered) {
    if (_hovered != hovered) setState(() => _hovered = hovered);
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);
    final edge =
        _focused
            ? kPrimaryColor
            : _hovered
            ? kPrimaryColor.withValues(alpha: 0.45)
            : kDividerColor;
    return Focus(
      canRequestFocus: false,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: MouseRegion(
        // Tiles sliding under a resting cursor while the page scrolls stay
        // quiet; the next pointer move restores hover.
        onEnter: (_) {
          if (!scrollHoverSuppressed) _setHovered(true);
        },
        onHover: (_) {
          if (!_hovered && !scrollHoverSuppressed) _setHovered(true);
        },
        onExit: (_) => _setHovered(false),
        child: DesktopTappable(
          onPress: widget.onTap,
          semanticsLabel: widget.entry.title,
          borderRadius: radius,
          child: ExcludeSemantics(
            child: DecoratedBox(
              // The edge paints above the art so it stays crisp at the clip.
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(color: edge),
              ),
              child: ClipRRect(
                borderRadius: radius,
                child: ColoredBox(
                  color: _kTileSurface,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _TileArt(
                        entry: widget.entry,
                        width: widget.width,
                        hovered: _hovered,
                      ),
                      const _TileFade(),
                      Positioned(
                        left: 16,
                        bottom: 13,
                        right: 16,
                        child: Text(
                          widget.entry.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kWhiteColor,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades the art into the tile from the left, so the name always sits on
/// the plain surface.
class _TileFade extends StatelessWidget {
  const _TileFade();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            _kTileSurface,
            Color(0xE6141416),
            Color(0xA6141416),
            Color(0x59141416),
            Color(0x1F141416),
            Color(0x00141416),
          ],
          stops: [0.22, 0.32, 0.42, 0.52, 0.62, 0.72],
        ),
      ),
    );
  }
}

class _TileArt extends ConsumerWidget {
  const _TileArt({
    required this.entry,
    required this.width,
    required this.hovered,
  });

  final _DiscoveryEntry entry;
  final double width;
  final bool hovered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final readOnly = SignedOutEventsPresentationScope.maybeOf(context) != null;
    switch (entry) {
      case _DiscoveryEntry.favorites:
        final hasFavorites =
            !readOnly &&
            (ref.watch(favoritePlayersProviderNew).valueOrNull?.isNotEmpty ??
                false);
        return Positioned(
          right: -6,
          top: -6,
          bottom: -6,
          width: width * 0.64,
          child: Transform.rotate(
            angle: -8 * math.pi / 180,
            // The mosaic drifts only under the pointer: a drift that never
            // stops would redraw the whole pane every frame, idle or not.
            child:
                hasFavorites
                    ? FavoritePlayersGridBackground(animate: hovered)
                    : const _AvatarDiscs(),
          ),
        );
      case _DiscoveryEntry.countrymen:
        return Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: width * 0.66,
          child: _FeatherLeft(
            child: FlagFullBackground(readOnlyPresentation: readOnly),
          ),
        );
      default:
        final dpr = MediaQuery.devicePixelRatioOf(context);
        // Seated on the tile's right at full height, as the phone seats it
        // on a wide card: the subject keeps the phone's scale and crop, and
        // the picture's own ground carries the rest of the tile.
        final artWidth = math.min(
          width,
          kDiscoveryTileHeight * _kTileArtAspect,
        );
        return Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: artWidth,
          child: _FeatherLeft(
            child: AnimatedScale(
              scale: hovered ? 1.04 : 1,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              alignment: Alignment.centerRight,
              child: ColorFiltered(
                colorFilter: _kArtOnTileSurface,
                child: Image.asset(
                  entry.art!,
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  filterQuality: FilterQuality.medium,
                  // Decoded at the drawn width, not the asset's full size.
                  cacheWidth: (artWidth * 1.1 * dpr).round(),
                ),
              ),
            ),
          ),
        );
    }
  }
}

/// Fades a picture's own pixels out toward its left edge over a long, eased
/// ramp, so it dissolves into the tile's ground with no line where it
/// begins (a mask, not a veil laid over it).
class _FeatherLeft extends StatelessWidget {
  const _FeatherLeft({required this.child});

  final Widget child;

  static const _ramp = LinearGradient(
    colors: [
      Color(0x00FFFFFF),
      Color(0x0DFFFFFF),
      Color(0x33FFFFFF),
      Color(0x73FFFFFF),
      Color(0xB3FFFFFF),
      Color(0xE6FFFFFF),
      Color(0xFFFFFFFF),
    ],
    stops: [0, 0.08, 0.18, 0.3, 0.42, 0.54, 0.66],
  );

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: _ramp.createShader,
      child: child,
    );
  }
}

/// Quiet player discs standing in for the mosaic until the reader stars
/// players (the empty Favorites tile, as in Home v3).
class _AvatarDiscs extends StatelessWidget {
  const _AvatarDiscs({this.size = 38, this.gap = 6});

  final double size;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _AvatarDiscsPainter(size: size, gap: gap));
  }
}

class _AvatarDiscsPainter extends CustomPainter {
  const _AvatarDiscsPainter({required this.size, required this.gap});

  final double size;
  final double gap;

  @override
  void paint(Canvas canvas, Size area) {
    final fill = Paint()..color = const Color(0xFF2A2A2D);
    final edge =
        Paint()
          ..color = const Color(0xFF3A3A3C)
          ..style = PaintingStyle.stroke;
    final step = size + gap;
    final radius = size / 2;
    for (var y = 0.0; y < area.height + step; y += step) {
      for (var x = 0.0; x < area.width + step; x += step) {
        final center = Offset(x + radius, y + radius);
        canvas.drawCircle(center, radius, fill);
        canvas.drawCircle(center, radius - 0.5, edge);
      }
    }
  }

  @override
  bool shouldRepaint(_AvatarDiscsPainter oldDelegate) =>
      oldDelegate.size != size || oldDelegate.gap != gap;
}

/// The Discovery grid folded into Home's toolbar: one small chip per tile,
/// shown while the list below is scrolled (Home v3 "tiles fold into the
/// toolbar dock").
///
/// The grid is the primary home of these entries; the dock only appears once
/// the grid has folded away, so hiding it hides nothing the page lacks. When
/// hidden it takes no pointer, focus or semantics.
class DesktopDiscoveryDock extends StatelessWidget {
  const DesktopDiscoveryDock({
    super.key,
    required this.visible,
    required this.actions,
  });

  final bool visible;
  final DesktopDiscoveryActions actions;

  static const double chipSize = 34;
  static const double chipGap = 6;

  /// Width of the full row of chips.
  static double get width =>
      _DiscoveryEntry.values.length * chipSize +
      (_DiscoveryEntry.values.length - 1) * chipGap;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 220);
    return ExcludeFocus(
      excluding: !visible,
      child: ExcludeSemantics(
        excluding: !visible,
        child: IgnorePointer(
          ignoring: !visible,
          child: AnimatedSlide(
            offset: visible ? Offset.zero : const Offset(0, -0.18),
            duration: duration,
            curve: Curves.easeOut,
            child: AnimatedOpacity(
              opacity: visible ? 1 : 0,
              duration: duration,
              curve: Curves.easeOut,
              child: Semantics(
                container: true,
                label: 'Discovery shortcuts',
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final entry in _DiscoveryEntry.values) ...[
                      if (entry.index > 0) const SizedBox(width: chipGap),
                      _DockChip(entry: entry, onTap: entry.action(actions)),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockChip extends StatefulWidget {
  const _DockChip({required this.entry, required this.onTap});

  final _DiscoveryEntry entry;
  final VoidCallback onTap;

  @override
  State<_DockChip> createState() => _DockChipState();
}

class _DockChipState extends State<_DockChip> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    const size = DesktopDiscoveryDock.chipSize;
    final radius = BorderRadius.circular(9);
    final edge =
        _focused
            ? kPrimaryColor
            : _hovered
            ? kPrimaryColor.withValues(alpha: 0.6)
            : kDividerColor;
    return DesktopTooltip(
      message: widget.entry.title,
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: DesktopTappable(
            onPress: widget.onTap,
            semanticsLabel: widget.entry.title,
            borderRadius: radius,
            child: SizedBox.square(
              dimension: size,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(color: edge),
                ),
                child: ClipRRect(
                  borderRadius: radius,
                  child: ColoredBox(
                    color: _kTileSurface,
                    child: _chipArt(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _chipArt(BuildContext context) {
    const size = DesktopDiscoveryDock.chipSize;
    switch (widget.entry) {
      case _DiscoveryEntry.favorites:
        return const Padding(
          padding: EdgeInsets.all(4),
          child: _AvatarDiscs(size: 12, gap: 2),
        );
      case _DiscoveryEntry.countrymen:
        return FlagFullBackground(
          readOnlyPresentation:
              SignedOutEventsPresentationScope.maybeOf(context) != null,
        );
      default:
        final dpr = MediaQuery.devicePixelRatioOf(context);
        // The art's subject sits right of centre; shift it into the chip.
        return OverflowBox(
          alignment: Alignment.centerLeft,
          maxWidth: double.infinity,
          child: Transform.translate(
            offset: const Offset(-size * 0.3, 0),
            child: ColorFiltered(
              colorFilter: _kArtOnTileSurface,
              child: Image.asset(
                widget.entry.art!,
                height: size,
                fit: BoxFit.fitHeight,
                filterQuality: FilterQuality.medium,
                cacheHeight: (size * dpr).round(),
              ),
            ),
          ),
        );
    }
  }
}
