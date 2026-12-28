import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/state/signed_out_events_presentation.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/providers/event_favorite_players_provider.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/services/analytics/analytics_service.dart';
import 'package:chessever/theme/app_theme.dart';

class DesktopEventFavoriteIconButton extends ConsumerWidget {
  const DesktopEventFavoriteIconButton({
    super.key,
    required this.event,
    this.compact = false,
  });

  final GroupEventCardModel event;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final readOnly = SignedOutEventsPresentationScope.maybeOf(context) != null;
    final selected = !readOnly && ref.watch(isEventFavoritedProvider(event.id));
    final cachedFavoritePlayers = ref.watch(
      eventFavoritePlayersCacheProvider.select((cache) => cache[event.id]),
    );
    // The mobile card warms this cache from the per-event provider when no
    // prefetched count exists. Without that fallback a card outside the For You
    // prefetch (Current/Past, or a cold cache after resume) never showed its
    // heart at all.
    final resolvedFavoritePlayers =
        cachedFavoritePlayers == null && !readOnly
            ? ref.watch(eventFavoritePlayersProvider(event.id)).valueOrNull
            : null;
    if (cachedFavoritePlayers == null && resolvedFavoritePlayers != null) {
      Future.microtask(() {
        if (!context.mounted) return;
        ref
            .read(eventFavoritePlayersCacheProvider.notifier)
            .updateCache(event.id, resolvedFavoritePlayers);
      });
    }
    final favoritePlayers =
        cachedFavoritePlayers ??
        resolvedFavoritePlayers ??
        const EventFavoritePlayers.empty();
    final favoritePlayerCount = readOnly ? 0 : favoritePlayers.count;
    return FTheme(
      data: context.chessColors.forui,
      child: DesktopTooltip(
        message:
            favoritePlayerCount > 0
                ? '${selected ? 'Unstar event' : 'Star event'} - $favoritePlayerCount favorite player${favoritePlayerCount == 1 ? '' : 's'}'
                : selected
                ? 'Unstar event'
                : 'Star event',
        child: FButton.icon(
          style: _eventFavoriteIconStyle(
            context,
            selected: selected,
            compact: compact,
          ),
          selected: selected,
          onPress: () {
            if (readOnly) return;
            unawaited(
              toggleDesktopEventFavorite(
                context: context,
                ref: ref,
                event: event,
              ),
            );
          },
          child: Semantics(
            label: [
              '${selected ? 'Unstar' : 'Star'} ${event.title}',
              if (favoritePlayerCount > 0)
                '$favoritePlayerCount favorite player${favoritePlayerCount == 1 ? '' : 's'}',
            ].join(', '),
            excludeSemantics: true,
            child: _FavoriteIconWithPlayerCount(
              selected: selected,
              favoritePlayerCount: favoritePlayerCount,
            ),
          ),
        ),
      ),
    );
  }
}

/// The event star's own button, for anything else starred the same way (a
/// smart event): the same plate, gold while [selected].
class DesktopStarIconButton extends StatelessWidget {
  const DesktopStarIconButton({
    super.key,
    required this.selected,
    required this.tooltip,
    required this.semanticLabel,
    required this.onPress,
    this.compact = true,
  });

  final bool selected;
  final String tooltip;
  final String semanticLabel;

  /// Null while a write is on the wire: the button waits.
  final VoidCallback? onPress;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return FTheme(
      data: context.chessColors.forui,
      child: DesktopTooltip(
        message: tooltip,
        child: FButton.icon(
          style: _eventFavoriteIconStyle(
            context,
            selected: selected,
            compact: compact,
          ),
          selected: selected,
          onPress: onPress,
          child: Semantics(
            label: semanticLabel,
            excludeSemantics: true,
            child: Icon(
              selected ? Icons.star_rounded : Icons.star_border_rounded,
            ),
          ),
        ),
      ),
    );
  }
}

Future<bool?> toggleDesktopEventFavorite({
  required BuildContext context,
  required WidgetRef ref,
  required GroupEventCardModel event,
}) async {
  final allowed = await requestVisitorGate(
    context,
    VisitorGateAction.favoriteEvent,
    about: VisitorGateAbout(event: event),
  );
  if (!allowed || !context.mounted) return null;

  final favoritesCount =
      ref.read(favoriteEventsProvider).valueOrNull?.length ?? 0;

  try {
    final isFavorited = await ref
        .read(favoriteEventsProvider.notifier)
        .toggleFavorite(
          eventId: event.id,
          eventName: event.title,
          timeControl: event.timeControl,
          maxAvgElo: event.maxAvgElo > 0 ? event.maxAvgElo : null,
          dates: event.dates.isNotEmpty ? event.dates : null,
        );

    final nextCount =
        isFavorited
            ? favoritesCount + 1
            : (favoritesCount - 1).clamp(0, favoritesCount);
    AnalyticsService.instance.trackEventDetached(
      'Event Favorite Toggled',
      properties: {
        'event_id': event.id,
        'event_name': event.title,
        'time_control': event.timeControl,
        'event_source': event.eventSource.name,
        'tour_category': event.tourEventCategory.name,
        'is_favorited': isFavorited,
        'new_favorites_total': nextCount,
        if (event.location != null && event.location!.isNotEmpty)
          'location': event.location,
        if (event.maxAvgElo > 0) 'max_avg_elo': event.maxAvgElo,
      },
    );
    return isFavorited;
  } catch (error, stackTrace) {
    debugPrint('[DesktopEventFavorite] Error toggling favorite: $error');
    debugPrint('$stackTrace');
    return null;
  }
}

FBaseButtonStyle Function(FButtonStyle style) _eventFavoriteIconStyle(
  BuildContext context, {
  required bool selected,
  required bool compact,
}) {
  return FButtonStyle.ghost(
    (style) => style.copyWith(
      decoration: _eventFavoriteDecoration(context, selected: selected),
      iconContentStyle:
          (content) => content.copyWith(
            padding: EdgeInsets.all(compact ? 5 : 13.5),
            iconStyle: _eventFavoriteIconTheme(context, selected: selected),
          ),
    ),
  );
}

FWidgetStateMap<BoxDecoration> _eventFavoriteDecoration(
  BuildContext context, {
  required bool selected,
}) {
  final colors = context.chessColors;
  if (colors.isLight) {
    BoxDecoration plate(Color fill) => BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(7),
      border: Border.all(color: selected ? colors.highlight : colors.divider),
    );
    return FWidgetStateMap({
      WidgetState.hovered | WidgetState.pressed: plate(colors.hover),
      WidgetState.any: plate(colors.panel),
    });
  }
  final idleFill =
      selected
          ? const Color(0xFFFFC857).withValues(alpha: 0.13)
          : kBlackColor.withValues(alpha: 0.32);
  final idleBorder =
      selected
          ? const Color(0xFFFFC857).withValues(alpha: 0.34)
          : context.chessColors.foreground.withValues(alpha: 0.12);

  return FWidgetStateMap({
    WidgetState.hovered | WidgetState.pressed: BoxDecoration(
      color:
          selected
              ? const Color(0xFFFFC857).withValues(alpha: 0.2)
              : context.chessColors.foreground.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(7),
      border: Border.all(
        color:
            selected
                ? const Color(0xFFFFC857).withValues(alpha: 0.58)
                : context.chessColors.foreground.withValues(alpha: 0.22),
      ),
    ),
    WidgetState.any: BoxDecoration(
      color: idleFill,
      borderRadius: BorderRadius.circular(7),
      border: Border.all(color: idleBorder),
    ),
  });
}

class _FavoriteIconWithPlayerCount extends StatelessWidget {
  const _FavoriteIconWithPlayerCount({
    required this.selected,
    required this.favoritePlayerCount,
  });

  final bool selected;
  final int favoritePlayerCount;

  @override
  Widget build(BuildContext context) {
    final star = Icon(
      selected ? Icons.star_rounded : Icons.star_border_rounded,
    );

    if (favoritePlayerCount <= 0) {
      return star;
    }

    return SizedBox.square(
      dimension: 23,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          star,
          Positioned(
            right: -7,
            bottom: -7,
            child: _FavoritePlayerHeartBadge(count: favoritePlayerCount),
          ),
        ],
      ),
    );
  }
}

class _FavoritePlayerHeartBadge extends StatelessWidget {
  const _FavoritePlayerHeartBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final displayCount = count > 9 ? '9+' : '$count';
    return SizedBox.square(
      dimension: 18,
      child: Stack(
        alignment: Alignment.center,
        children: [
          const Icon(
            Icons.favorite_rounded,
            size: 18,
            color: Color(0xFFFF3B5C),
          ),
          Text(
            displayCount,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 8,
              fontWeight: FontWeight.w900,
              height: 1,
              letterSpacing: 0,
            ),
          ),
        ],
      ),
    );
  }
}

FWidgetStateMap<IconThemeData> _eventFavoriteIconTheme(
  BuildContext context, {
  required bool selected,
}) {
  return FWidgetStateMap({
    WidgetState.disabled: IconThemeData(
      color: context.chessColors.muted.withValues(alpha: 0.45),
      size: 17,
    ),
    WidgetState.any: IconThemeData(
      color:
          selected
              ? (context.chessColors.isLight
                  ? context.chessColors.highlight
                  : const Color(0xFFFFC857))
              : context.chessColors.secondary,
      size: 17,
    ),
  });
}
