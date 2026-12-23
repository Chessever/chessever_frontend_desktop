import 'dart:math' as math;

import 'package:chessever/desktop/shell/desktop_activity_row.dart';
import 'package:chessever/desktop/state/signed_out_events_presentation.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart'
    show scrollHoverSuppressed;
import 'package:chessever/desktop/widgets/desktop_favorites_mosaic.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/screens/premium_games/providers/premium_games_provider.dart';
import 'package:chessever/web/holiday_strip.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/raster_country_flag.dart';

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
    required this.onRepertoireTap,
    required this.onMyGamesTap,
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

  /// The reader's saved openings and positions and the games that reach
  /// them (the phone's My Space › Repertoire). Home is its only door in the
  /// shell; the sidebar no longer lists it.
  final VoidCallback onRepertoireTap;

  /// The reader's own games: the phone's My Games, which on desktop is the
  /// own prep profile under the profile tab's Prep section.
  final VoidCallback onMyGamesTap;
  final ValueChanged<PremiumGamesType> onSmartCollectionTap;

  // Head to Head is hidden for now, as on the phone. The pane, its tab and
  // its data layer stay in the tree; restore this, the `headToHead` tile and
  // the `/app/head-to-head` routes together to bring it back.
  // /// The score of two players or two countries (the phone's Discovery ›
  // /// Head to Head).
  // final VoidCallback onHeadToHeadTap;
}

/// The monochrome pieces only ship on charcoal. Subtract their luminance
/// from ice blue to give them navy outlines without filtering the whole tile.
Widget _hubArt(
  BuildContext context,
  String asset, {
  int? cacheWidth,
  int? cacheHeight,
  double? height,
  BoxFit fit = BoxFit.cover,
  Color? darkTint,
}) {
  final light = context.chessColors.isLight;
  final hasLightArt = switch (asset) {
    'assets/pngs/hub_collections_simple.webp' ||
    'assets/pngs/hub_most_liked_icon.webp' ||
    'assets/pngs/hub_news_simple.webp' ||
    'assets/pngs/hub_reports_simple.webp' ||
    'assets/pngs/hub_miniatures_icon.webp' => true,
    _ => false,
  };
  return Image.asset(
    light && hasLightArt ? asset.replaceFirst('.webp', '_light.webp') : asset,
    height: height,
    fit: fit,
    alignment: Alignment.topCenter,
    filterQuality: FilterQuality.medium,
    color:
        light
            ? (hasLightArt ? const Color(0xFFE8F6FF) : const Color(0xFFE0FAFF))
            : darkTint,
    colorBlendMode:
        light
            ? (hasLightArt ? BlendMode.modulate : BlendMode.difference)
            : BlendMode.lighten,
    cacheWidth: cacheWidth,
    cacheHeight: cacheHeight,
  );
}

/// Height of a wide tile and the gap between tiles.
const double kDiscoveryTileHeight = 100;
const double kDiscoveryTileGap = 12;

/// Space under the grid before the toolbar.
const double kDiscoveryGridBottomGap = 10;

/// A phone tile's width over its height, where the art is composed (the
/// phone's `HubSeatedSceneBackdrop.pairedAspect`). The picture keeps these
/// proportions on the tile's right, cropped as the phone crops it.
const double _kTileArtAspect = 174 / 108;

/// From this width the eight tiles share one row, in the phone's own
/// proportions, so Home opens on its events. Narrower, the grid is four by
/// two, then two by four.
const double _kOneRowFrom = 860;
const double _kTwoColumnBelow = 640;

/// How the grid lays its tiles out at [width].
({int columns, double tileWidth, double tileHeight}) _discoveryLayout(
  double width,
) {
  final columns =
      width >= _kOneRowFrom
          ? _kGridEntries.length
          : width >= _kTwoColumnBelow
          ? 4
          : 2;
  final tileWidth = (width - kDiscoveryTileGap * (columns - 1)) / columns;
  return (
    columns: columns,
    tileWidth: tileWidth,
    tileHeight:
        columns == _kGridEntries.length
            ? (tileWidth / _kTileArtAspect).clamp(68.0, kDiscoveryTileHeight)
            : kDiscoveryTileHeight,
  );
}

/// Height the grid occupies (tiles, gaps, bottom gap) at [width]. Home folds
/// it into the toolbar dock only when the list below can still scroll after
/// gaining this much room.
double desktopDiscoveryGridHeight(double width) {
  final (:columns, tileWidth: _, :tileHeight) = _discoveryLayout(width);
  final rows = (_kGridEntries.length / columns).ceil();
  return rows * tileHeight +
      (rows - 1) * kDiscoveryTileGap +
      kDiscoveryGridBottomGap;
}

/// Whether this build shows Miniatures. It is a native desktop surface only:
/// the web app has no Miniatures tile, dock chip or route.
const bool discoveryIncludesMiniatures = !kIsWeb;

/// The grid's tiles in reading order, however many rows they take.
const List<_DiscoveryEntry> _kGridEntries = [
  _DiscoveryEntry.favorites,
  _DiscoveryEntry.countrymen,
  _DiscoveryEntry.myGames,
  _DiscoveryEntry.repertoire,
  _DiscoveryEntry.collections,
  _DiscoveryEntry.likes,
  _DiscoveryEntry.news,
  _DiscoveryEntry.reports,
];

/// The folded dock's chips: the grid's, then Miniatures where the build has
/// it. The grid holds eight equal tiles; Miniatures, a native-only smart
/// collection, keeps its door in the dock, the compact Explore list and the
/// command palette.
List<_DiscoveryEntry> _dockEntries(bool includeMiniatures) => [
  ..._kGridEntries,
  if (includeMiniatures) _DiscoveryEntry.miniatures,
];

/// Home's Discovery entries. Feed is phone-only; Events is Home itself, so
/// it has no tile. Head to Head is hidden for now, as on the phone; its
/// tile is commented out below.
enum _DiscoveryEntry {
  favorites('Favorites'),
  countrymen('Countrymen'),
  likes('Likes', art: 'assets/pngs/hub_most_liked_icon.webp'),
  collections('Collections', art: 'assets/pngs/hub_collections_simple.webp'),
  // The phone's own hub art for both, from the same generated set as the
  // tiles beside them.
  myGames('My Games', art: 'assets/pngs/hub_my_games_simple.webp'),
  repertoire('Repertoire', art: 'assets/pngs/hub_repertoire_simple.webp'),
  reports('Reports', art: 'assets/pngs/hub_reports_simple.webp'),
  news('News', art: 'assets/pngs/hub_news_simple.webp'),
  miniatures('Miniatures', art: 'assets/pngs/hub_miniatures_icon.webp');

  // headToHead('Head to Head', art: 'assets/pngs/hub_versus_simple.webp');

  const _DiscoveryEntry(this.title, {this.art});

  final String title;

  /// The phone tile's artwork; null for the two live backgrounds.
  final String? art;

  VoidCallback action(DesktopDiscoveryActions actions) => switch (this) {
    favorites => actions.onFavoritesTap,
    countrymen => actions.onCountrymenTap,
    likes => actions.onLikesTap,
    collections => actions.onCollectionsTap,
    myGames => actions.onMyGamesTap,
    repertoire => actions.onRepertoireTap,
    reports => actions.onReportsTap,
    news => actions.onNewsTap,
    miniatures =>
      () => actions.onSmartCollectionTap(PremiumGamesType.miniatures),
    // headToHead => actions.onHeadToHeadTap,
  };
}

/// Home's Discovery: eight equal tiles in [_kGridEntries]' order, on one row
/// where they fit.
///
/// In one row a tile is the phone's: its art behind, the name at its foot. A
/// wider tile keeps the art on its right, faded into the tile from the left.
/// Favorites shows the reader's starred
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
          final (:columns, :tileWidth, :tileHeight) = _discoveryLayout(
            constraints.maxWidth,
          );
          const entries = _kGridEntries;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var start = 0; start < entries.length; start += columns) ...[
                if (start > 0) const SizedBox(height: kDiscoveryTileGap),
                SizedBox(
                  height: tileHeight,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = start; i < start + columns; i++) ...[
                        if (i > start) const SizedBox(width: kDiscoveryTileGap),
                        Expanded(
                          child:
                              i < entries.length
                                  ? SnowCap(
                                    seed: i,
                                    child: _DiscoveryTile(
                                      entry: entries[i],
                                      width: tileWidth,
                                      height: tileHeight,
                                      onTap: entries[i].action(actions),
                                    ),
                                  )
                                  : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Snow lying along the top edge of a tile while the season runs. It is
/// painted once and never moves, so Home stays as calm as its boards.
class SnowCap extends StatelessWidget {
  const SnowCap({super.key, required this.seed, required this.child});

  final int seed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final light = context.chessColors.isLight;
    return SeasonBuilder(
      builder:
          (context, on) => CustomPaint(
            foregroundPainter: on ? _SnowCapPainter(seed, light) : null,
            child: child,
          ),
    );
  }
}

class _SnowCapPainter extends CustomPainter {
  const _SnowCapPainter(this.seed, this.light);
  final int seed;
  final bool light;

  static const _pixel = 2.0;

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(seed * 31 + 7);
    final snow =
        Paint()
          ..color = light ? const Color(0xFFFFFFFF) : const Color(0xFFDCE8EF);
    final shade =
        Paint()
          ..color = light ? const Color(0xFFB4CAD8) : const Color(0xFF8FA6B5);
    // Clear of the rounded corners, thinning out towards both ends.
    const edge = 12.0;
    final columns = ((size.width - 2 * edge) / _pixel).floor();
    var depth = 1;
    for (var i = 0; i < columns; i++) {
      if (random.nextInt(4) == 0) {
        depth = (depth + random.nextInt(3) - 1).clamp(1, 4);
      }
      final room = math.min(i, columns - 1 - i) ~/ 3 + 1;
      final rows = math.min(depth, room);
      final x = edge + i * _pixel;
      canvas.drawRect(
        Rect.fromLTWH(x, -_pixel, _pixel, (rows + 1) * _pixel),
        snow,
      );
      canvas.drawRect(Rect.fromLTWH(x, rows * _pixel, _pixel, _pixel), shade);
    }
  }

  @override
  bool shouldRepaint(_SnowCapPainter old) =>
      old.seed != seed || old.light != light;
}

/// The phone places personal destinations in My Space and public catalogs
/// in Discovery. Use the same destination callbacks and artwork as Home.
class PhoneHomeTiles extends StatelessWidget {
  const PhoneHomeTiles({
    super.key,
    required this.personal,
    required this.actions,
    required this.onLibrary,
    required this.onPrepare,
    required this.onRankings,
    required this.onTournaments,
  });

  final bool personal;
  final DesktopDiscoveryActions actions;
  final VoidCallback onLibrary;
  final VoidCallback onPrepare;
  final VoidCallback onRankings;
  final VoidCallback onTournaments;

  @override
  Widget build(BuildContext context) {
    Widget art(String image) => _hubArt(
      context,
      'assets/pngs/hub_$image.webp',
      cacheWidth: (220 * MediaQuery.devicePixelRatioOf(context)).round(),
    );
    Widget tile(
      String name,
      String caption,
      Widget art,
      VoidCallback onTap, {
      bool myGames = false,
    }) => DesktopTappable(
      onPress: onTap,
      semanticsLabel: '$name, $caption',
      child: ExcludeSemantics(
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: context.chessColors.navigationSurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.chessColors.navigationEdge),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              art,
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      context.chessColors.navigationSurface.withAlpha(0x00),
                      context.chessColors.navigationSurface.withAlpha(0x30),
                      context.chessColors.navigationSurface,
                    ],
                    stops: [0, .35, .75],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        name,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: context.chessColors.navigationTitle,
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    SizedBox(
                      height: MediaQuery.textScalerOf(context).scale(12) * 2.5,
                      child:
                          myGames
                              ? MyGamesJobLine(
                                fallback: caption,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.2,
                                  color: context.chessColors.secondary,
                                ),
                              )
                              : Text(
                                caption,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.2,
                                  color: context.chessColors.secondary,
                                ),
                              ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    Widget rankingsArt() => Consumer(
      builder: (_, ref, _) {
        final faces = ref.watch(desktopMosaicFacesProvider(false));
        if (faces.valueOrNull?.isNotEmpty == true) {
          return const DesktopFavoritesMosaic(
            useFavorites: false,
            animate: false,
          );
        }
        return Align(
          alignment: Alignment(0.45, -0.55),
          child: Icon(
            Icons.leaderboard_rounded,
            size: 82,
            color: context.chessColors.muted,
          ),
        );
      },
    );
    final entries =
        personal
            ? [
              tile(
                'My Games',
                'Your playing history',
                art('my_games_simple'),
                actions.onMyGamesTap,
                myGames: true,
              ),
              tile(
                'Library',
                'Folders and saved games',
                art('library_simple'),
                onLibrary,
              ),
              tile(
                'Repertoire',
                'Your openings',
                art('repertoire_simple'),
                actions.onRepertoireTap,
              ),
              tile(
                'Prepare',
                'Study an opponent',
                art('my_prep_simple'),
                onPrepare,
              ),
            ]
            : [
              tile(
                'Collections',
                'Games and books',
                art('collections_simple'),
                actions.onCollectionsTap,
              ),
              tile(
                'Likes',
                'Community favorites',
                art('most_liked_icon'),
                actions.onLikesTap,
              ),
              tile(
                'News',
                'Chess headlines',
                art('news_simple'),
                actions.onNewsTap,
              ),
              tile(
                'Reports',
                'Analyzed games',
                art('reports_simple'),
                actions.onReportsTap,
              ),
              tile(
                'Tournaments',
                'Browse by date',
                art('events_simple'),
                onTournaments,
              ),
              tile('Rankings', 'FIDE rating lists', rankingsArt(), onRankings),
            ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 540 ? 3 : 2;
        const gap = 12.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        final height =
            width.clamp(162.0, 214.0) +
            (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(0.0, 30.0) *
                3;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final entry in entries)
              SizedBox(width: width, height: height, child: entry),
          ],
        );
      },
    );
  }
}

class _DiscoveryTile extends StatefulWidget {
  const _DiscoveryTile({
    required this.entry,
    required this.width,
    required this.height,
    required this.onTap,
  });

  final _DiscoveryEntry entry;
  final double width;
  final double height;
  final VoidCallback onTap;

  /// The art fills the tile, and the name stands on it.
  bool get overArt => width / height < 2.1;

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
    final overArt = widget.overArt;
    final small = widget.width < 116;
    final radius = BorderRadius.circular(overArt ? 12 : 14);
    final edge =
        _focused
            ? context.chessColors.accent
            : _hovered
            ? context.chessColors.accent.withValues(alpha: 0.45)
            : context.chessColors.navigationEdge;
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
                  color: context.chessColors.navigationSurface,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _TileArt(
                        entry: widget.entry,
                        width: widget.width,
                        height: widget.height,
                        fills: overArt,
                        hovered: _hovered,
                      ),
                      overArt
                          ? const _TileFootFade()
                          : _TileFade(highlighted: _hovered || _focused),
                      Positioned(
                        left: overArt ? (small ? 9 : 12) : 16,
                        bottom: overArt ? (small ? 7 : 9) : 13,
                        right: overArt ? 6 : 16,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.entry.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: context.chessColors.navigationTitle,
                                fontSize: overArt ? (small ? 13 : 14) : 16,
                                fontWeight: FontWeight.w700,
                                letterSpacing: overArt ? 0 : 0.2,
                              ),
                            ),
                            // Your download, while it runs (contract 5.1).
                            if (widget.entry == _DiscoveryEntry.myGames)
                              MyGamesJobLine(
                                style: TextStyle(
                                  color: context.chessColors.secondary,
                                  fontSize: 11.5,
                                  height: 1.25,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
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
  const _TileFade({required this.highlighted});
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    if (context.chessColors.isLight) {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              highlighted ? const Color(0xFFE4F5FF) : const Color(0xFFF6FBFF),
              highlighted ? const Color(0xFFD2EBFF) : const Color(0xFFEBF6FF),
              const Color(0x00E5F3FF),
            ],
            stops: const [0, .33, .78],
          ),
        ),
      );
    }
    final surface = context.chessColors.navigationSurface;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            surface,
            surface.withAlpha(0xE6),
            surface.withAlpha(0xA6),
            surface.withAlpha(0x59),
            surface.withAlpha(0x1F),
            surface.withAlpha(0x00),
          ],
          stops: [0.22, 0.32, 0.42, 0.52, 0.62, 0.72],
        ),
      ),
    );
  }
}

/// Settles the foot of a tile its art fills into the plain surface, for the
/// name to stand on (the phone's tile fade).
class _TileFootFade extends StatelessWidget {
  const _TileFootFade();

  @override
  Widget build(BuildContext context) {
    final surface = context.chessColors.navigationSurface;
    final foot = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            surface.withAlpha(0x00),
            surface.withAlpha(0x26),
            surface.withAlpha(0xD9),
            surface,
          ],
          stops: const [0.2, 0.42, 0.74, 0.92],
        ),
      ),
    );
    if (!context.chessColors.isLight) return foot;
    // The light pictures' own ground is a step darker than the tile.
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [surface, surface.withAlpha(0x00)],
          stops: const [0.1, 0.72],
        ),
      ),
      child: foot,
    );
  }
}

class _TileArt extends ConsumerWidget {
  const _TileArt({
    required this.entry,
    required this.width,
    required this.height,
    required this.fills,
    required this.hovered,
  });

  final _DiscoveryEntry entry;
  final double width;
  final double height;

  /// The art covers the tile instead of standing on its right.
  final bool fills;
  final bool hovered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final readOnly = SignedOutEventsPresentationScope.maybeOf(context) != null;
    switch (entry) {
      case _DiscoveryEntry.favorites:
        // The reader's favorites in the phone's tilted mosaic, or the rating
        // list's top players while there are none (and in the signed-out
        // preview). It drifts only under the pointer: a drift that never
        // stops would redraw the whole pane every frame, idle or not.
        return Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: width * (fills ? 1 : 0.64),
          child: DesktopFavoritesMosaic(
            useFavorites: !readOnly,
            animate: hovered,
            featherColor: context.chessColors.navigationSurface,
          ),
        );
      case _DiscoveryEntry.countrymen:
        return Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: width * (fills ? 1 : 0.66),
          child: _FeatherLeft(
            child: DesktopCountryFlagBackground(readOnlyPresentation: readOnly),
          ),
        );
      default:
        final dpr = MediaQuery.devicePixelRatioOf(context);
        // Seated on the tile's right at full height, as the phone seats it
        // on a wide card: the subject keeps the phone's scale and crop, and
        // the picture's own ground carries the rest of the tile.
        final artWidth =
            fills ? width : math.min(width, height * _kTileArtAspect);
        return Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: artWidth,
          child: _FeatherLeft(
            enabled: !fills,
            // Transform paint can extend past a Stack even when its layout
            // fits. Keep the zoom behind the stationary fade at every scale.
            child: ClipRect(
              child: AnimatedScale(
                scale: hovered ? 1.04 : 1,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                alignment: Alignment.centerRight,
                child: _hubArt(
                  context,
                  entry.art!,
                  darkTint: kBlack2Color,
                  cacheWidth: (artWidth * 1.1 * dpr).round(),
                ),
              ),
            ),
          ),
        );
    }
  }
}

/// Fades a picture into the opaque tile surface toward its left edge using
/// a foreground gradient instead of a `ShaderMask(BlendMode.dstIn)` saveLayer.
class _FeatherLeft extends StatelessWidget {
  const _FeatherLeft({required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    final surface = context.chessColors.navigationSurface;
    final gradient = LinearGradient(
      colors: [
        surface,
        surface.withAlpha(0xF2),
        surface.withAlpha(0xCC),
        surface.withAlpha(0x8C),
        surface.withAlpha(0x4D),
        surface.withAlpha(0x1A),
        surface.withAlpha(0x00),
      ],
      stops: [0, 0.08, 0.18, 0.3, 0.42, 0.54, 0.66],
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        IgnorePointer(
          child: DecoratedBox(decoration: BoxDecoration(gradient: gradient)),
        ),
      ],
    );
  }
}

/// Rasterized country flag blended onto the tile surface without an Opacity
/// saveLayer or raw vector flag replay (used in the Countrymen tile & sticky
/// toolbar dock chip).
class DesktopCountryFlagBackground extends ConsumerWidget {
  const DesktopCountryFlagBackground({
    super.key,
    this.readOnlyPresentation = false,
  });

  final bool readOnlyPresentation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (readOnlyPresentation) return const _FlagPlaceholderArt();
    final country = ref.watch(effectiveCountryProvider).valueOrNull;
    if (country == null || country.countryCode.length != 2) {
      return const _FlagPlaceholderArt();
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        FittedBox(
          fit: BoxFit.cover,
          child: RasterCountryFlag(
            country.countryCode,
            width: 120,
            height: 80,
            borderRadius: BorderRadius.zero,
          ),
        ),
        ColoredBox(
          color: context.chessColors.navigationSurface.withValues(alpha: 0.75),
        ),
      ],
    );
  }
}

class _FlagPlaceholderArt extends StatelessWidget {
  const _FlagPlaceholderArt();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            context.chessColors.foreground.withValues(alpha: 0.1),
            context.chessColors.foreground.withValues(alpha: 0.05),
          ],
        ),
      ),
      child: Center(
        child: Icon(
          Icons.public_rounded,
          size: 32,
          color: context.chessColors.foreground.withValues(alpha: 0.15),
        ),
      ),
    );
  }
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
    this.includeMiniatures = discoveryIncludesMiniatures,
  });

  final bool visible;
  final DesktopDiscoveryActions actions;

  /// Whether the dock offers Miniatures ([discoveryIncludesMiniatures]).
  final bool includeMiniatures;

  static const double chipSize = 34;
  static const double chipGap = 6;

  /// Width of the full row of chips.
  static double get width {
    final count = _dockEntries(discoveryIncludesMiniatures).length;
    return count * chipSize + (count - 1) * chipGap;
  }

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
                    for (final entry in _dockEntries(includeMiniatures)) ...[
                      if (entry != _DiscoveryEntry.values.first)
                        const SizedBox(width: chipGap),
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
            ? context.chessColors.accent
            : _hovered
            ? context.chessColors.accent.withValues(alpha: 0.6)
            : context.chessColors.navigationEdge;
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
                    color: context.chessColors.navigationSurface,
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
        return DesktopFavoritesMosaic(
          useFavorites:
              SignedOutEventsPresentationScope.maybeOf(context) == null,
          tilt: 0,
          feather: false,
          targetCell: 14,
        );
      case _DiscoveryEntry.countrymen:
        return DesktopCountryFlagBackground(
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
            child: _hubArt(
              context,
              widget.entry.art!,
              height: size,
              fit: BoxFit.fitHeight,
              darkTint: kBlack2Color,
              cacheHeight: (size * dpr).round(),
            ),
          ),
        );
    }
  }
}
