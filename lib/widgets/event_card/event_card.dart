import 'package:cached_network_image/cached_network_image.dart';
import 'package:chessever/providers/event_favorite_players_provider.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/services/analytics/analytics_service.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/app_typography.dart';
import 'package:chessever/utils/haptic_feedback_service.dart';
import 'package:chessever/utils/location_service_provider.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:chessever/utils/svg_asset.dart';
import 'package:chessever/utils/time_utils.dart';
import 'package:chessever/widgets/app_button.dart';
import 'package:chessever/widgets/auth/auth_upgrade_sheet.dart';
import 'package:chessever/widgets/event_card/event_context_menu.dart';
import 'package:chessever/widgets/event_card/event_image_provider.dart';
import 'package:chessever/widgets/event_card/event_next_round_provider.dart';
import 'package:chessever/widgets/heroine/no_padding_fade_shuttle_builder.dart';
import 'package:chessever/widgets/logo_pattern_fallback.dart';
import 'package:chessever/widgets/svg_widget.dart';
import 'package:country_flags/country_flags.dart';
import 'package:flutter/material.dart';
import 'package:heroine/heroine.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:skeletonizer/skeletonizer.dart';

enum EventFavoritePlayersSource { automatic, cacheOnly }

class EventCard extends ConsumerWidget {
  final GroupEventCardModel tourEventCardModel;
  final VoidCallback? onTap;
  final bool showHeartIndicator;
  final EventFavoritePlayersSource favoritePlayersSource;

  /// Optional suffix to make hero tag unique when same event appears in multiple lists
  final String? heroTagSuffix;

  const EventCard({
    required this.tourEventCardModel,
    this.onTap,
    this.showHeartIndicator = false,
    this.favoritePlayersSource = EventFavoritePlayersSource.automatic,
    this.heroTagSuffix,
    super.key,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (onTap == null) {
      return _buildCard(context, ref);
    }

    return TappableScale(
      onTap: () {
        HapticFeedbackService.cardTap();
        onTap!();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPressStart: (details) {
          onEventCardLongPress(
            context: context,
            ref: ref,
            model: tourEventCardModel,
            globalPosition: details.globalPosition,
          );
        },
        child: _buildCard(context, ref),
      ),
    );
  }

  Widget _buildCard(BuildContext context, WidgetRef ref) {
    // Card renders shimmer until the next-round data is resolved, so the
    // layout lands in its final shape in one pass (no two-stage grow/shrink).
    // Completed, live, and calendar events don't render the countdown line,
    // so they skip the fetch entirely.
    final needsRound =
        tourEventCardModel.eventSource == EventSource.lichessBroadcast &&
        tourEventCardModel.tourEventCategory != TourEventCategory.completed &&
        tourEventCardModel.tourEventCategory != TourEventCategory.live;
    // Asked again later, the line keeps its last answer meanwhile.
    final nextRoundLoading =
        needsRound &&
        ref.watch(
          eventNextRoundProvider(
            tourEventCardModel.id,
          ).select((next) => next.isLoading && !next.hasValue),
        );

    final body =
        ResponsiveHelper.isTablet
            ? _buildTabletGridCard(context, ref)
            : _buildPhoneCard(context, ref);

    return Skeletonizer(
      enabled: nextRoundLoading,
      effect: const ShimmerEffect(
        baseColor: Color(0xFF2A2A2A),
        highlightColor: Color(0xFF3A3A3A),
        duration: Duration(seconds: 1),
      ),
      child: body,
    );
  }

  /// Tablet grid layout: photo-led card with a solid information panel.
  /// Text used to sit directly over the image, which made bright tournament
  /// photos and flags compete with the title/meta. Keeping copy on a stable
  /// surface makes the card readable regardless of the event artwork.
  Widget _buildTabletGridCard(BuildContext context, WidgetRef ref) {
    final eventInfo = _eventInfo(ref);

    return LayoutBuilder(
      builder: (context, constraints) {
        final hasBoundedHeight =
            constraints.hasBoundedHeight && constraints.maxHeight.isFinite;
        final card = Container(
          decoration: BoxDecoration(
            color: kBlack2Color,
            borderRadius: BorderRadius.circular(12.br),
            border: Border.all(color: kWhiteColor.withValues(alpha: 0.05)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _TabletEventBackground(
                      event: tourEventCardModel,
                      heroTagSuffix: heroTagSuffix,
                    ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.black.withValues(alpha: 0.22),
                              Colors.transparent,
                            ],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 10.sp,
                      right: 10.sp,
                      child: _TabletMediaControlSurface(
                        child: _StarWidget(
                          tourEventCardModel: tourEventCardModel,
                          showHeartIndicator: showHeartIndicator,
                          favoritePlayersSource: favoritePlayersSource,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _TabletEventInfoPanel(
                title: tourEventCardModel.title,
                dates: _compactDates(tourEventCardModel),
                timeControlSpan: _timeControlSpan(
                  context,
                  AppTypography.textXsMedium.copyWith(color: kWhiteColor70),
                ),
                location: eventInfo.location,
                elo: tourEventCardModel.maxAvgElo,
                playerCount: eventInfo.playerCount,
                eventId: tourEventCardModel.id,
                category: tourEventCardModel.tourEventCategory,
              ),
            ],
          ),
        );

        if (hasBoundedHeight) {
          return card;
        }

        return SizedBox(
          height: ResponsiveHelper.isLandscape ? 210.h : 240.h,
          child: card,
        );
      },
    );
  }

  /// Phone layout: Horizontal row with image on left
  Widget _buildPhoneCard(BuildContext context, WidgetRef ref) {
    final imageHeight = _EventImage.phoneImageHeight(context);
    final eventInfo = _eventInfo(ref);

    return Container(
      decoration: BoxDecoration(
        color: kBlack2Color,
        borderRadius: BorderRadius.circular(8.br),
      ),
      padding: EdgeInsets.all(6.sp),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: imageHeight),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Event Image on the left
            _EventImage(
              event: tourEventCardModel,
              heroTagSuffix: heroTagSuffix,
            ),
            SizedBox(width: 10.w),

            // Content in the middle — hard-capped at 4 lines total:
            // title (2) + meta (1) + countdown/LIVE (1). Longer values
            // ellipsize so card height stays uniform across the list.
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tourEventCardModel.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.textSmMedium.copyWith(
                      color: kWhiteColor,
                      fontSize: 14.sp,
                      height: 1.2,
                    ),
                  ),

                  SizedBox(height: 4.h),

                  // Meta (dates · time-control · location/ELO) on a single line.
                  _MetaLine(
                    dates: _compactDates(tourEventCardModel),
                    timeControlSpan: _timeControlSpan(
                      context,
                      AppTypography.textXsMedium.copyWith(color: kWhiteColor70),
                    ),
                    location: eventInfo.location,
                    elo: tourEventCardModel.maxAvgElo,
                    playerCount: eventInfo.playerCount,
                  ),
                  _NextRoundLine(
                    eventId: tourEventCardModel.id,
                    category: tourEventCardModel.tourEventCategory,
                  ),
                ],
              ),
            ),

            // Star icon on the right — relies on its own horizontal padding
            // for spacing, which keeps more room for title/meta to breathe.
            _StarWidget(
              tourEventCardModel: tourEventCardModel,
              showHeartIndicator: showHeartIndicator,
              favoritePlayersSource: favoritePlayersSource,
            ),
          ],
        ),
      ),
    );
  }

  String _compactDates(GroupEventCardModel model) {
    if (model.startDate != null || model.endDate != null) {
      return TimeUtils.formatDateRange(model.startDate, model.endDate);
    }
    return model.dates;
  }

  _EventInfo _eventInfo(WidgetRef ref) {
    if (tourEventCardModel.eventSource == EventSource.communityEvent) {
      return _EventInfo(location: _cleanLocation(tourEventCardModel.location));
    }

    final imageData = ref.watch(eventImageProvider(tourEventCardModel.id));
    final value = imageData.valueOrNull;
    return _EventInfo(
      location: _cleanLocation(value?.location),
      playerCount: value?.playerCount ?? 0,
    );
  }

  String? _cleanLocation(String? location) {
    final trimmed = location?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed.replaceFirst(RegExp(r'\.$'), '');
  }

  /// Inline time-control glyph for the [_MetaLine] [Text.rich] — lets the
  /// icon participate in ellipsizing so meta always fits one line.
  InlineSpan _timeControlSpan(BuildContext context, TextStyle fallbackStyle) {
    final timeControl = tourEventCardModel.timeControl.toLowerCase();
    String? assetPath;
    if (timeControl.contains('blitz')) {
      assetPath = 'assets/pngs/blitz.png';
    } else if (timeControl.contains('rapid')) {
      assetPath = 'assets/pngs/rapid.png';
    } else if (timeControl.contains('classic') ||
        timeControl.contains('standard')) {
      assetPath = 'assets/pngs/classical.png';
    }

    if (assetPath == null) {
      return TextSpan(
        text: tourEventCardModel.timeControl,
        style: fallbackStyle,
      );
    }

    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Image.asset(
        assetPath,
        width: 14.sp,
        height: 14.sp,
        fit: BoxFit.contain,
        cacheWidth: (14.sp * MediaQuery.devicePixelRatioOf(context)).round(),
        cacheHeight: (14.sp * MediaQuery.devicePixelRatioOf(context)).round(),
      ),
    );
  }
}

class _EventInfo {
  const _EventInfo({this.location, this.playerCount = 0});

  final String? location;
  final int playerCount;
}

class _TabletMediaControlSurface extends StatelessWidget {
  const _TabletMediaControlSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(10.br);
    return ClipRRect(
      borderRadius: radius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: kBlackColor.withValues(alpha: 0.68),
          borderRadius: radius,
          border: Border.all(color: kWhiteColor.withValues(alpha: 0.16)),
          boxShadow: [
            BoxShadow(
              color: kBlackColor.withValues(alpha: 0.28),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: 34.sp, minHeight: 34.sp),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

class _TabletEventInfoPanel extends StatelessWidget {
  const _TabletEventInfoPanel({
    required this.title,
    required this.dates,
    required this.timeControlSpan,
    required this.location,
    required this.elo,
    required this.playerCount,
    required this.eventId,
    required this.category,
  });

  final String title;
  final String dates;
  final InlineSpan timeControlSpan;
  final String? location;
  final int elo;
  final int playerCount;
  final String eventId;
  final TourEventCategory category;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: kBlack2Color,
        border: Border(
          top: BorderSide(color: kWhiteColor.withValues(alpha: 0.08)),
        ),
        boxShadow: [
          BoxShadow(
            color: kBlackColor.withValues(alpha: 0.16),
            blurRadius: 18,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(12.sp, 10.sp, 12.sp, 11.sp),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.textSmMedium.copyWith(
                color: kWhiteColor,
                fontSize: 15.sp,
                height: 1.22,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 4.h),
            _MetaLine(
              dates: dates,
              timeControlSpan: timeControlSpan,
              location: location,
              elo: elo,
              playerCount: playerCount,
            ),
            _NextRoundLine(eventId: eventId, category: category),
          ],
        ),
      ),
    );
  }
}

/// Single-line meta row (dates · time-control · location/ELO). Using
/// [Text.rich] with inline widget spans lets the whole line ellipsize at the
/// end instead of wrapping and breaking the 4-line card budget.
class _MetaLine extends StatelessWidget {
  const _MetaLine({
    required this.dates,
    required this.timeControlSpan,
    required this.location,
    required this.elo,
    required this.playerCount,
  });

  final String dates;
  final InlineSpan timeControlSpan;
  final String? location;
  final int elo;
  final int playerCount;

  @override
  Widget build(BuildContext context) {
    const baseColor = kWhiteColor70;
    final style = AppTypography.textXsMedium.copyWith(color: baseColor);

    final spans = <InlineSpan>[];
    if (dates.isNotEmpty) {
      spans.add(TextSpan(text: dates));
      spans.add(_dotSpan(baseColor));
    }
    spans.add(timeControlSpan);
    if (elo > 0) {
      spans.add(_dotSpan(baseColor));
      spans.add(TextSpan(text: 'Ø $elo'));
    }
    if (location != null && location!.isNotEmpty) {
      spans.add(_dotSpan(baseColor));
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Icon(
            Icons.location_on_outlined,
            size: 12.sp,
            color: baseColor,
          ),
        ),
      );
      spans.add(WidgetSpan(child: SizedBox(width: 2.w)));
      spans.add(TextSpan(text: location!));
    } else if (elo <= 0 && playerCount > 0) {
      spans.add(_dotSpan(baseColor));
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Icon(Icons.groups_2_outlined, size: 12.sp, color: baseColor),
        ),
      );
      spans.add(WidgetSpan(child: SizedBox(width: 2.w)));
      spans.add(TextSpan(text: '$playerCount players'));
    }

    return Text.rich(
      TextSpan(style: style, children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  InlineSpan _dotSpan(Color color) {
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 4.w),
        height: 6.h,
        width: 6.w,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      ),
    );
  }
}

// Event Image Widget with cached network image or country flag for community events
class _EventImage extends ConsumerWidget {
  final GroupEventCardModel event;
  final String? heroTagSuffix;

  const _EventImage({required this.event, this.heroTagSuffix});

  /// Fixed phone image sizing avoids LayoutBuilder/intrinsic sizing conflicts
  /// inside scrolling lists while keeping the image visually dominant.
  static double phoneImageWidth(BuildContext context) {
    double baseWidth = 108.w;
    if (MediaQuery.sizeOf(context).width < 360) {
      baseWidth = baseWidth.clamp(70.0, 90.0);
    }
    return baseWidth;
  }

  static double phoneImageHeight(BuildContext context) {
    return phoneImageWidth(context) * 4 / 5;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Include suffix to prevent duplicate hero tags when same event appears in multiple lists
    final suffix = heroTagSuffix != null ? '-$heroTagSuffix' : '';
    final heroTag = 'event-image-${event.id}$suffix';
    final isCommunity = event.eventSource == EventSource.communityEvent;
    final shouldUseHero = heroTagSuffix == null;

    if (isCommunity) {
      final countryCode = _extractCountryCode(ref, event.location);
      final flag = _FlagEventImage(countryCode: countryCode);
      if (!shouldUseHero) return flag;
      return Heroine(
        tag: heroTag,
        flightShuttleBuilder: const NoPaddingFadeShuttleBuilder(),
        child: flag,
      );
    }

    final imageAsync = ref.watch(eventImageProvider(event.id));

    final imageWidth = phoneImageWidth(context);
    final imageHeight = phoneImageHeight(context);
    // Only the width is given to ResizeImage. Passing both width and height
    // makes Flutter decode the bitmap to that exact box (ResizeImagePolicy
    // .exact), squashing the source image to the card's aspect ratio before
    // BoxFit.cover ever runs — the actual cause of "distorted" event photos.
    // One axis left free preserves the source aspect on decode; cover then
    // crops it cleanly into the (unchanged) card footprint.
    final cacheWidth =
        (imageWidth * MediaQuery.devicePixelRatioOf(context)).toInt();

    final image = SizedBox(
      width: imageWidth,
      height: imageHeight,
      child: Container(
        decoration: BoxDecoration(
          color: kBlack2Color,
          borderRadius: BorderRadius.circular(6.br),
        ),
        clipBehavior: Clip.antiAlias,
        child: imageAsync.when(
          data: (imageData) {
            if (imageData.hasImage) {
              return CachedNetworkImage(
                imageUrl: imageData.imageUrl!,
                fit: BoxFit.cover,
                memCacheWidth: cacheWidth,
                fadeInDuration: const Duration(milliseconds: 300),
                fadeOutDuration: const Duration(milliseconds: 200),
                placeholder:
                    (context, url) => Skeletonizer(
                      enabled: true,
                      effect: const ShimmerEffect(
                        baseColor: Color(0xFF2A2A2A),
                        highlightColor: Color(0xFF3A3A3A),
                        duration: Duration(seconds: 1),
                      ),
                      child: Container(color: kBlack2Color),
                    ),
                errorWidget:
                    (context, url, error) =>
                        _buildFallbackFlag(imageData.fallbackCountryCode),
              );
            }
            return _buildFallbackFlag(imageData.fallbackCountryCode);
          },
          loading:
              () => Skeletonizer(
                enabled: true,
                effect: const ShimmerEffect(
                  baseColor: Color(0xFF2A2A2A),
                  highlightColor: Color(0xFF3A3A3A),
                  duration: Duration(seconds: 1),
                ),
                child: Container(color: kBlack2Color),
              ),
          error: (_, __) => const LogoPatternFallback(),
        ),
      ),
    );

    if (!shouldUseHero) return image;

    return Heroine(
      tag: heroTag,
      flightShuttleBuilder: const NoPaddingFadeShuttleBuilder(),
      child: image,
    );
  }

  /// Builds a fallback widget - country flag if available, otherwise generic icon
  Widget _buildFallbackFlag(String? countryCode) {
    if (countryCode != null && countryCode.isNotEmpty) {
      // Use the same flag style as community events
      return Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF1F1C2C), Color(0xFF2C5364)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
          CountryFlag.fromCountryCode(
            countryCode,
            theme: ImageTheme(height: double.infinity, width: double.infinity),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.black.withValues(alpha: 0.35),
                    Colors.black.withValues(alpha: 0.6),
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),
        ],
      );
    }

    // No country code available - show logo pattern
    return const LogoPatternFallback();
  }

  String? _extractCountryCode(WidgetRef ref, String? location) {
    if (location == null || location.trim().isEmpty) return null;
    final locationService = ref.read(locationServiceProvider);

    // Try direct matches first
    final direct = locationService.getValidCountryCode(location.trim());
    if (direct.isNotEmpty) return direct.toUpperCase();

    // Try breaking down the location parts
    for (final part in location.split(RegExp(r'[,|/]'))) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;

      final fromCode = locationService.getValidCountryCode(trimmed);
      if (fromCode.isNotEmpty) return fromCode.toUpperCase();

      final fromName = locationService.getValidCountryCodeFromName(trimmed);
      if (fromName.isNotEmpty) return fromName.toUpperCase();
    }

    return null;
  }
}

class _FlagEventImage extends StatelessWidget {
  const _FlagEventImage({required this.countryCode});

  final String? countryCode;

  @override
  Widget build(BuildContext context) {
    final imageWidth = _EventImage.phoneImageWidth(context);
    final imageHeight = _EventImage.phoneImageHeight(context);

    return SizedBox(
      width: imageWidth,
      height: imageHeight,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6.br),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF1F1C2C), Color(0xFF2C5364)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
            if (countryCode != null)
              CountryFlag.fromCountryCode(
                countryCode!,
                theme: ImageTheme(
                  height: double.infinity,
                  width: double.infinity,
                ),
              ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.black.withValues(alpha: 0.35),
                      Colors.black.withValues(alpha: 0.6),
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),
            ),
            if (countryCode == null) const LogoPatternFallback(),
          ],
        ),
      ),
    );
  }
}

/// Background image widget for tablet grid layout - fills entire card
class _TabletEventBackground extends ConsumerWidget {
  final GroupEventCardModel event;
  final String? heroTagSuffix;

  const _TabletEventBackground({required this.event, this.heroTagSuffix});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isCommunity = event.eventSource == EventSource.communityEvent;

    if (isCommunity) {
      final countryCode = _extractCountryCode(ref, event.location);
      return _buildFlagBackground(countryCode);
    }

    final imageAsync = ref.watch(eventImageProvider(event.id));

    return LayoutBuilder(
      builder: (context, constraints) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final logicalWidth =
            constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
        // Width-only: giving ResizeImage both width and height forces an
        // exact-box decode that squashes the source photo to match before
        // BoxFit.cover ever runs. One free axis preserves source aspect.
        final cacheWidth = (logicalWidth * dpr).round().clamp(160, 900).toInt();

        return imageAsync.when(
          data: (imageData) {
            if (imageData.hasImage) {
              return CachedNetworkImage(
                imageUrl: imageData.imageUrl!,
                fit: BoxFit.cover,
                memCacheWidth: cacheWidth,
                fadeInDuration: const Duration(milliseconds: 300),
                fadeOutDuration: const Duration(milliseconds: 200),
                placeholder: (context, url) => _buildLoadingBackground(),
                errorWidget:
                    (context, url, error) =>
                        _buildFlagBackground(imageData.fallbackCountryCode),
              );
            }
            return _buildFlagBackground(imageData.fallbackCountryCode);
          },
          loading: () => _buildLoadingBackground(),
          error: (_, __) => const LogoPatternFallback(),
        );
      },
    );
  }

  Widget _buildLoadingBackground() {
    return Skeletonizer(
      enabled: true,
      effect: const ShimmerEffect(
        baseColor: Color(0xFF2A2A2A),
        highlightColor: Color(0xFF3A3A3A),
        duration: Duration(seconds: 1),
      ),
      child: Container(color: kLightBlack),
    );
  }

  Widget _buildFlagBackground(String? countryCode) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF1F1C2C), Color(0xFF2C5364)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
        if (countryCode != null && countryCode.isNotEmpty)
          CountryFlag.fromCountryCode(
            countryCode,
            theme: ImageTheme(height: double.infinity, width: double.infinity),
          ),
        if (countryCode == null || countryCode.isEmpty)
          const LogoPatternFallback(),
      ],
    );
  }

  String? _extractCountryCode(WidgetRef ref, String? location) {
    if (location == null || location.trim().isEmpty) return null;
    final locationService = ref.read(locationServiceProvider);

    final direct = locationService.getValidCountryCode(location.trim());
    if (direct.isNotEmpty) return direct.toUpperCase();

    for (final part in location.split(RegExp(r'[,|/]'))) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;

      final fromCode = locationService.getValidCountryCode(trimmed);
      if (fromCode.isNotEmpty) return fromCode.toUpperCase();

      final fromName = locationService.getValidCountryCodeFromName(trimmed);
      if (fromName.isNotEmpty) return fromName.toUpperCase();
    }

    return null;
  }
}

/// "LIVE" label shown on the third line of the card while an event is
/// actively running — replaces the next-round countdown for live events.
class _LiveLabel extends StatelessWidget {
  const _LiveLabel();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: 3.h),
      child: Text(
        'LIVE',
        style: AppTypography.textXxsMedium.copyWith(
          color: kPrimaryColor,
          fontSize: 11.sp,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _StarWidget extends ConsumerWidget {
  const _StarWidget({
    required this.tourEventCardModel,
    required this.showHeartIndicator,
    required this.favoritePlayersSource,
  });

  final GroupEventCardModel tourEventCardModel;
  final bool showHeartIndicator;
  final EventFavoritePlayersSource favoritePlayersSource;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Use new unified favorites system with Supabase + local cache
    // skipLoadingOnRefresh prevents flickering when refreshing from Supabase
    final favoritesAsync = ref.watch(favoriteEventsProvider);

    final isStarred = favoritesAsync.maybeWhen(
      data: (events) => events.any((e) => e.eventId == tourEventCardModel.id),
      orElse: () => false,
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
    );
    final favoritesCount = favoritesAsync.valueOrNull?.length ?? 0;

    final shouldResolveFavoritePlayers =
        !isStarred &&
        (favoritePlayersSource == EventFavoritePlayersSource.automatic ||
            showHeartIndicator);
    final eventFavoritePlayers =
        shouldResolveFavoritePlayers
            ? _watchEventFavoritePlayers(context, ref)
            : const EventFavoritePlayers.empty();

    // Priority: Star icon (user favorited) always takes precedence
    // Heart icon shows ONLY when NOT starred but has favorite players
    final bool showHeart =
        showHeartIndicator && !isStarred && eventFavoritePlayers.hasFavorites;
    final bool showFilledStar = isStarred;

    // Heart icon is NOT tappable - it's just informational
    if (showHeart) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: 5.w),
        child: _HeartIconWithCount(count: eventFavoritePlayers.count),
      );
    }
    return InkWell(
      onTap: () async {
        final allowed = await requireFullAuthGuard(context);
        if (!allowed) return;

        HapticFeedbackService.pin();

        ref
            .read(favoriteEventsProvider.notifier)
            .toggleFavorite(
              eventId: tourEventCardModel.id,
              eventName: tourEventCardModel.title,
              timeControl: tourEventCardModel.timeControl,
              maxAvgElo:
                  tourEventCardModel.maxAvgElo > 0
                      ? tourEventCardModel.maxAvgElo
                      : null,
              dates:
                  tourEventCardModel.dates.isNotEmpty
                      ? tourEventCardModel.dates
                      : null,
            )
            .then((isFavorited) {
              final nextCount =
                  isFavorited
                      ? favoritesCount + 1
                      : (favoritesCount - 1).clamp(0, favoritesCount);
              AnalyticsService.instance.trackEventDetached(
                'Event Favorite Toggled',
                properties: {
                  'event_id': tourEventCardModel.id,
                  'event_name': tourEventCardModel.title,
                  'time_control': tourEventCardModel.timeControl,
                  'event_source': tourEventCardModel.eventSource.name,
                  'tour_category': tourEventCardModel.tourEventCategory.name,
                  'is_favorited': isFavorited,
                  'new_favorites_total': nextCount,
                  if (tourEventCardModel.location != null &&
                      tourEventCardModel.location!.isNotEmpty)
                    'location': tourEventCardModel.location,
                  if (tourEventCardModel.maxAvgElo > 0)
                    'max_avg_elo': tourEventCardModel.maxAvgElo,
                },
              );
              return isFavorited;
            })
            .catchError((e) {
              debugPrint('[EventCard] Error toggling favorite: $e');
              // Silently handle error - state will be corrected on next refresh
              return false;
            });
      },
      child: Padding(
        padding: EdgeInsets.fromLTRB(6.w, 6.h, 2.w, 6.h),
        child: SvgWidget(
          showFilledStar ? SvgAsset.starFilledIcon : SvgAsset.starIcon,
          semanticsLabel: 'Favorite Icon',
          height: 20.h,
          width: 20.w,
        ),
      ),
    );
  }

  EventFavoritePlayers _watchEventFavoritePlayers(
    BuildContext context,
    WidgetRef ref,
  ) {
    final cached = ref.watch(
      eventFavoritePlayersCacheProvider.select(
        (cache) => cache[tourEventCardModel.id],
      ),
    );

    if (cached != null ||
        favoritePlayersSource == EventFavoritePlayersSource.cacheOnly) {
      return cached ?? const EventFavoritePlayers.empty();
    }

    final eventFavoritePlayersAsync = ref.watch(
      eventFavoritePlayersProvider(tourEventCardModel.id),
    );

    return eventFavoritePlayersAsync.maybeWhen(
      data: (data) {
        Future.microtask(() {
          if (!context.mounted) return;
          ref
              .read(eventFavoritePlayersCacheProvider.notifier)
              .updateCache(tourEventCardModel.id, data);
        });
        return data;
      },
      orElse: () => const EventFavoritePlayers.empty(),
    );
  }
}

class _HeartIconWithCount extends StatelessWidget {
  const _HeartIconWithCount({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        // Heart icon
        SvgWidget(
          SvgAsset.favouriteRedIcon,
          semanticsLabel: 'Has Favorite Players',
          height: 20.h,
          width: 20.w,
        ),
        // Count text centered in the middle (only show if > 1)
        if (count > 1)
          Text(
            count > 9 ? '9+' : count.toString(),
            style: AppTypography.textXsBold.copyWith(
              color: kWhiteColor,
              fontSize: 10.sp,
              height: 1,
              fontWeight: FontWeight.w900,
              shadows: [
                Shadow(
                  offset: Offset(0.5, 0.5),
                  blurRadius: 1.5,
                  color: kBlackColor.withValues(alpha: 0.7),
                ),
                Shadow(
                  offset: Offset(-0.5, -0.5),
                  blurRadius: 1.5,
                  color: kBlackColor.withValues(alpha: 0.7),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Shared 1Hz ticker that drives sub-24h round countdowns. Using a single
/// periodic stream across every visible card avoids spawning N timers in a
/// long event list.
final _eventCountdownTickProvider = StreamProvider.autoDispose<DateTime>((ref) {
  return Stream<DateTime>.periodic(
    const Duration(seconds: 1),
    (_) => DateTime.now(),
  );
});

/// Third line of the event card: "Round N · {when}" for the nearest upcoming
/// round. Hidden for completed events, community/calendar events, and when no
/// next round has a known `starts_at`. A late round says "starting soon".
class _NextRoundLine extends ConsumerWidget {
  const _NextRoundLine({required this.eventId, required this.category});

  final String eventId;
  final TourEventCategory category;

  static const Duration _countdownThreshold = Duration(hours: 24);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (category == TourEventCategory.completed) {
      return const SizedBox.shrink();
    }
    if (eventId.startsWith('cal_event_')) {
      return const SizedBox.shrink();
    }

    if (category == TourEventCategory.live) {
      return const _LiveLabel();
    }

    final nextRoundAsync = ref.watch(eventNextRoundProvider(eventId));
    final nextRound = nextRoundAsync.valueOrNull;
    final isLoading = nextRoundAsync.isLoading && !nextRoundAsync.hasValue;

    // Once the fetch has settled with no next round, hide the line.
    if (!isLoading && nextRound == null) return const SizedBox.shrink();

    // Placeholder values keep the shimmer skeleton the same shape/size as the
    // eventually-rendered line so the card doesn't reflow when data lands.
    final now = DateTime.now();
    if (nextRound != null && !nextRound.isNextAt(now)) {
      return const SizedBox.shrink();
    }
    final resolvedStartsAt =
        nextRound?.startsAt ?? now.add(const Duration(hours: 4));
    final remaining = resolvedStartsAt.difference(now);

    final isLate = nextRound != null && remaining <= Duration.zero;
    final isCountdown = !isLate && remaining < _countdownThreshold;

    // Only subscribe to the 1Hz ticker when we're actually rendering a real
    // live countdown — far-out rounds and placeholder/shimmer states don't
    // need per-second rebuilds.
    if (isCountdown && nextRound != null) {
      ref.watch(_eventCountdownTickProvider);
    } else if (nextRound != null) {
      // The words still change: "tomorrow", the countdown, the end of a late
      // round.
      ref.watch(
        _eventCountdownTickProvider.select((tick) => tick.valueOrNull?.minute),
      );
    }

    final label =
        isLate
            ? lateRoundLabel
            : _formatTrailing(resolvedStartsAt, isCountdown);
    final roundName = (nextRound?.name ?? 'Round 1').trim();
    final showName = roundName.isNotEmpty;

    final textStyle = AppTypography.textXxsMedium.copyWith(
      color: kWhiteColor70,
      fontSize: 11.sp,
      letterSpacing: 0.1,
    );

    return Padding(
      padding: EdgeInsets.only(top: 3.h),
      child:
          showName
              ? Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(
                    child: Text(
                      roundName,
                      style: textStyle.copyWith(fontWeight: FontWeight.w600),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text('  ·  ', style: textStyle),
                  Text(label, style: textStyle, maxLines: 1, softWrap: false),
                ],
              )
              : Text(
                label,
                style: textStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
    );
  }

  String _formatTrailing(DateTime startsAt, bool isCountdown) {
    if (isCountdown) {
      final remaining = startsAt.difference(DateTime.now());
      return 'starts in ${_formatCountdown(remaining)}';
    }
    return 'starts ${_formatAbsolute(startsAt)}';
  }

  /// Countdown formatter. Shows at most two units so the line stays scannable:
  /// - ≥ 1h → "Xh Ym"    (drop seconds — noise at that scale)
  /// - ≥ 1m → "Xm Ys"
  /// - < 1m → "Ys"
  String _formatCountdown(Duration d) {
    final total = d.inSeconds.clamp(0, 24 * 3600);
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;

    if (hours > 0) {
      return '${hours}h ${minutes}m';
    }
    if (minutes > 0) {
      return '${minutes}m ${seconds}s';
    }
    return '${seconds}s';
  }

  String _formatAbsolute(DateTime startsAt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final startDay = DateTime(startsAt.year, startsAt.month, startsAt.day);
    final dayDelta = startDay.difference(today).inDays;

    final time = '${_twoDigit(startsAt.hour)}:${_twoDigit(startsAt.minute)}';

    if (dayDelta == 1) return 'tomorrow $time';

    final weekday = _weekdayShort(startsAt.weekday);
    final month = _monthShort(startsAt.month);
    if (startsAt.year == now.year) {
      return '$weekday $month ${startsAt.day}, $time';
    }
    return '$weekday $month ${startsAt.day}, ${startsAt.year}';
  }

  static String _twoDigit(int n) => n.toString().padLeft(2, '0');

  static String _weekdayShort(int weekday) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return names[(weekday - 1).clamp(0, 6)];
  }

  static String _monthShort(int month) {
    const names = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return names[(month - 1).clamp(0, 11)];
  }
}
