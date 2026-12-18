import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:forui/forui.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/widgets/desktop_collection_cards.dart'
    show DesktopCountryFlagBackground;
import 'package:chessever/desktop/widgets/desktop_favorites_mosaic.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/screens/group_event/widget/premium_collection_cards.dart'
    show FavoritePlayersGridBackground, FlagFullBackground;
import 'package:chessever/theme/app_theme.dart';

/// The two collection shortcuts at the beginning of the phone's Today list.
/// The host owns the list gutter, row spacing and web workspace navigation.
class PhoneTodayCards extends StatelessWidget {
  const PhoneTodayCards({
    super.key,
    required this.onFavorites,
    required this.onCountrymen,
    this.readOnly = false,
  });

  final VoidCallback onFavorites;
  final VoidCallback onCountrymen;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return FTheme(
      data: colors.forui,
      child: Row(
        children: [
          Expanded(
            child: _TodayTile(
              title: 'Favorites',
              onPress: readOnly ? null : onFavorites,
              artwork:
                  colors.isLight
                      ? DesktopFavoritesMosaic(
                        useFavorites: !readOnly,
                        animate: false,
                        featherColor: colors.navigationSurface,
                      )
                      : FavoritePlayersGridBackground(
                        readOnlyPresentation: readOnly,
                      ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _TodayTile(
              title: 'Countrymen',
              onPress: readOnly ? null : onCountrymen,
              artwork:
                  colors.isLight
                      ? DesktopCountryFlagBackground(
                        readOnlyPresentation: readOnly,
                      )
                      : FlagFullBackground(readOnlyPresentation: readOnly),
            ),
          ),
        ],
      ),
    );
  }
}

class _TodayTile extends StatelessWidget {
  const _TodayTile({
    required this.title,
    required this.onPress,
    required this.artwork,
  });

  final String title;
  final VoidCallback? onPress;
  final Widget artwork;

  // HubTileFace and SpaceGlyphKind.arrowUpRight on the native phone.
  static const _radius = BorderRadius.all(Radius.circular(14));
  static const _arrow = '''
<svg viewBox="0 0 14 14" fill="none" xmlns="http://www.w3.org/2000/svg">
<path d="M4 10 10 4M5 3.5h5.5V9" stroke="#D9D9D9" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/>
</svg>''';

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return FTappable.static(
      semanticsLabel: title,
      excludeSemantics: true,
      onPress: onPress,
      builder:
          (context, states, child) => SingleMotionBuilder(
            motion: DesktopMotion.tap,
            value:
                !reduceMotion && states.contains(WidgetState.pressed)
                    ? 0.96
                    : 1.0,
            builder:
                (context, scale, child) => Transform.scale(
                  scale: (scale - 1).abs() < 0.001 ? 1.0 : scale,
                  child: child,
                ),
            child: child,
          ),
      child: Container(
        // A minimum lets larger accessibility type grow the row.
        constraints: const BoxConstraints(minHeight: 108),
        decoration: BoxDecoration(
          color:
              colors.isLight
                  ? colors.navigationSurface
                  : const Color(0xFF0C0C0E),
          borderRadius: _radius,
          border: Border.all(color: colors.navigationEdge),
        ),
        child: ClipRRect(
          borderRadius: _radius,
          child: Stack(
            alignment: Alignment.bottomLeft,
            children: [
              Positioned.fill(child: artwork),
              if (colors.isLight)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomLeft,
                        end: Alignment.topRight,
                        colors: [
                          const Color(0xFFF6FBFF),
                          colors.navigationSurface,
                          colors.navigationSurface.withAlpha(0),
                        ],
                        stops: const [0, .48, .85],
                      ),
                    ),
                  ),
                )
              else
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x00000000),
                          Color(0x99000000),
                          Color(0xF2000000),
                        ],
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color:
                            colors.isLight
                                ? colors.navigationTitle
                                : kWhiteColor,
                        fontSize: 16,
                        height: 24 / 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                        shadows:
                            colors.isLight
                                ? null
                                : const [
                                  Shadow(
                                    color: Color(0x73000000),
                                    blurRadius: 4,
                                    offset: Offset(0, 1),
                                  ),
                                ],
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Tap to view',
                            maxLines: 1,
                            style: TextStyle(
                              color:
                                  colors.isLight
                                      ? colors.navigationLabel
                                      : const Color(0xD9FFFFFF),
                              fontSize: 12,
                              height: 20 / 12,
                              fontWeight: FontWeight.w400,
                              shadows:
                                  colors.isLight
                                      ? null
                                      : const [
                                        Shadow(
                                          color: Color(0x66000000),
                                          blurRadius: 3,
                                        ),
                                      ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          SvgPicture.string(
                            _arrow,
                            width: 10,
                            height: 10,
                            colorFilter:
                                colors.isLight
                                    ? ColorFilter.mode(
                                      colors.navigationLabel,
                                      BlendMode.srcIn,
                                    )
                                    : null,
                          ),
                        ],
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
  }
}
