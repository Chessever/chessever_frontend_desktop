import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:intl/intl.dart';
import 'package:skeletonizer/skeletonizer.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/event_artwork.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/desktop/widgets/live_indicator.dart';

/// One event of the Events list: its poster over its name in the wide page's
/// grid ([posterWidth]), or a small cover beside it on a phone. All cards share
/// the directory clock and its one data fetch.
class EventDirectoryCard extends StatelessWidget {
  const EventDirectoryCard({
    super.key,
    required this.card,
    required this.onOpen,
    required this.compact,
    required this.now,
    this.live,
    this.posterWidth,
    this.spreadWidth,
  });

  /// The shape broadcast posters are made in, so they show whole.
  static const posterAspect = 2.0;

  /// The width of a grid card. Null draws the row with a small cover.
  final double? posterWidth;

  /// The width of a card across two columns of the grid, with the name beside
  /// the poster. Null keeps it to one.
  final double? spreadWidth;

  final EventCardData card;

  /// The shared Live rule's answer ([EventCardData.isLiveAmong]); null reads
  /// the server's state alone.
  final bool? live;
  final VoidCallback onOpen;
  final bool compact;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final location = eventLocationLabel(card.location);
    final meta = [
      if (_dateRange(card, now) case final dates?) dates,
      if (location.isNotEmpty) location,
    ].join(' · ');
    final isLive = live ?? card.state == 'live';
    final status = isLive ? null : _roundLine(card, now);
    if (posterWidth case final width?) {
      return _surface(
        context,
        spreadWidth == null
            ? _poster(context, width, isLive, status)
            : _spread(context, width, isLive, status),
      );
    }
    final enlarged = MediaQuery.textScalerOf(context).scale(14) > 18;
    final titleSize = compact ? 14.0 : 16.0;
    final cover =
        !compact
            ? 200.0
            : enlarged || MediaQuery.sizeOf(context).width < 360
            ? 104.0
            : 128.0;
    return _surface(
      context,
      Padding(
        padding: EdgeInsets.all(compact ? 6 : 10),
        child: Row(
          children: [
            ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  width: cover,
                  height: cover / posterAspect,
                  child: _posterPicture(context, cover),
                ),
              ),
            ),
            SizedBox(width: compact ? 10 : 14),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    card.title,
                    maxLines: enlarged ? 3 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: titleSize,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      meta,
                      maxLines: enlarged ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 12,
                        height: 1.3,
                      ),
                    ),
                  ],
                  if (isLive) ...[
                    const SizedBox(height: 4),
                    LiveIndicator.label(
                      fontSize: compact ? 11 : 12,
                      detail: card.round,
                      ellipsize: true,
                    ),
                  ] else if (card.winner case final winner?) ...[
                    const SizedBox(height: 5),
                    _WinnerLine(winner, fontSize: compact ? 11 : 12),
                  ] else if (status != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      status,
                      maxLines: enlarged ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.active,
                        fontSize: compact ? 11 : 12,
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Home's event card chrome: the card surface, a quiet resting edge and an
  // edge-only hover, so a card reads the same in both lists.
  Widget _surface(BuildContext context, Widget child) {
    const radius = BorderRadius.all(Radius.circular(12));
    return FButton.raw(
      onPress: onOpen,
      style: FButtonStyle.ghost(
        (style) => style.copyWith(
          decoration: FWidgetStateMap({
            WidgetState.hovered | WidgetState.focused: BoxDecoration(
              color: context.chessColors.panel,
              borderRadius: radius,
              border: Border.all(
                color: context.chessColors.accent.withValues(alpha: .45),
              ),
            ),
            WidgetState.any: BoxDecoration(
              color: context.chessColors.panel,
              borderRadius: radius,
              border: Border.all(color: context.chessColors.edge),
            ),
          }),
        ),
      ),
      child: child,
    );
  }

  Widget _poster(
    BuildContext context,
    double width,
    bool isLive,
    String? status,
  ) {
    final colors = context.chessColors;
    final location = eventLocationLabel(card.location);
    final level = _datesAndLevel(card, now);
    final quiet = TextStyle(color: colors.secondary, fontSize: 12, height: 1.4);
    return Padding(
      // Inside the card's own edge, which the poster must not cover.
      padding: const EdgeInsets.all(1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(11),
              ),
              child: AspectRatio(
                aspectRatio: posterAspect,
                child: ColoredBox(
                  color: colors.hover,
                  child: _posterPicture(context, width),
                ),
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(13, 11, 13, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    card.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.foreground,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 5),
                  if (level.isNotEmpty) Text(level, style: quiet),
                  if (location.isNotEmpty)
                    Text(
                      location,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: quiet,
                    ),
                  if (isLive) ...[
                    const SizedBox(height: 4),
                    LiveIndicator.label(detail: card.round, ellipsize: true),
                  ] else if (card.winner case final winner?) ...[
                    const SizedBox(height: 4),
                    _WinnerLine(winner, fontSize: 12),
                  ] else if (status != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      status,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: quiet.copyWith(
                        color: colors.active,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _spread(
    BuildContext context,
    double width,
    bool isLive,
    String? status,
  ) {
    final colors = context.chessColors;
    final height = (width - 2) / posterAspect;
    return Padding(
      padding: const EdgeInsets.all(1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(11),
              ),
              // One poster tall whatever the picture's own shape; taller only
              // when large text needs it.
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: width - 1,
                  maxWidth: width - 1,
                  minHeight: height,
                ),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ColoredBox(
                        color: colors.hover,
                        child: _posterPicture(context, width),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: _SpreadWords(
              card: card,
              level: _datesAndLevel(card, now),
              // What the edge and the poster leave.
              width: spreadWidth! - 2 - (width - 1),
              height: height,
              status:
                  isLive
                      ? LiveIndicator.chip(detail: card.round)
                      : switch (card.winner) {
                        final winner? => _WinnerLine(winner, fontSize: 13),
                        null when status != null => Text(
                          status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.active,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            height: 1.4,
                          ),
                        ),
                        null => null,
                      },
            ),
          ),
        ],
      ),
    );
  }

  Widget _posterPicture(BuildContext context, double width) {
    final fallback = EventFallbackArtwork(
      location: card.location ?? card.venue,
      width: width,
      height: width / posterAspect,
    );
    final url = eventArtworkUrl(card.image);
    return url == null
        ? fallback
        : eventBanner(
          eventBannerImage(
            url,
            desktopEventBannerDecodeWidth(
              width * MediaQuery.devicePixelRatioOf(context),
            ),
          ),
          // A 3:2 flag or photograph still fills the box.
          wholeBelow: 1.45,
          fadeIn: true,
          failed: fallback,
        );
  }
}

/// The words beside the poster of a double-width card. They keep to the
/// poster's [height], which would otherwise grow and crop the picture: a long
/// name takes up to three lines, and the place what the name leaves.
class _SpreadWords extends StatelessWidget {
  const _SpreadWords({
    required this.card,
    required this.level,
    required this.width,
    required this.height,
    this.status,
  });

  final EventCardData card;
  final String level;
  final double width;
  final double height;
  final Widget? status;

  static const _inset = EdgeInsets.symmetric(horizontal: 18, vertical: 10);

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final place = eventLocationLabel(card.location);
    final name = TextStyle(
      color: colors.foreground,
      fontSize: 16,
      fontWeight: FontWeight.w700,
      height: 1.25,
    );
    final quiet = TextStyle(color: colors.secondary, fontSize: 13, height: 1.4);
    final scaler = MediaQuery.textScalerOf(context);
    double line(TextStyle style) =>
        scaler.scale(style.fontSize!) * style.height!;
    // At a normal text size, count what fits; larger text grows the card.
    var (nameLines, placeLines) = (3, 2);
    if (scaler.scale(14) <= 18) {
      final words = TextPainter(
        text: TextSpan(
          text: card.title,
          style: DefaultTextStyle.of(context).style.merge(name),
        ),
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout(maxWidth: width - _inset.horizontal);
      final room =
          height -
          _inset.vertical -
          (level.isEmpty ? 0 : 6 + line(quiet)) -
          (status == null ? 0 : 28);
      final forName = room - (place.isEmpty ? 0 : line(quiet));
      nameLines = math.min(
        words.computeLineMetrics().length,
        (forName ~/ line(name)).clamp(1, 3),
      );
      placeLines = ((room - nameLines * line(name)) ~/ line(quiet)).clamp(1, 2);
      words.dispose();
    }
    return Padding(
      padding: _inset,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            card.title,
            maxLines: nameLines,
            overflow: TextOverflow.ellipsis,
            style: name,
          ),
          if (level.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(level, style: quiet),
          ],
          if (place.isNotEmpty)
            Text(
              place,
              maxLines: placeLines,
              overflow: TextOverflow.ellipsis,
              style: quiet,
            ),
          if (status case final status?) ...[const SizedBox(height: 8), status],
        ],
      ),
    );
  }
}

/// A card while the list is on its way, in the shape it will take: the poster's
/// plate and the name, dates and round under or beside it.
class EventDirectoryCardPending extends StatelessWidget {
  const EventDirectoryCardPending({
    super.key,
    required this.compact,
    this.posterWidth,
  });

  final bool compact;

  /// As [EventDirectoryCard.posterWidth].
  final double? posterWidth;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    const lines = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Bone(width: 168, height: 15, uniRadius: 4),
        SizedBox(height: 9),
        Bone(width: 112, height: 11, uniRadius: 4),
        SizedBox(height: 8),
        Bone(width: 136, height: 11, uniRadius: 4),
      ],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.panel,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        border: Border.all(color: colors.edge),
      ),
      child:
          posterWidth == null
              ? Padding(
                padding: EdgeInsets.all(compact ? 6 : 10),
                child: Row(
                  children: [
                    Bone(
                      width: compact ? 128 : 200,
                      height: compact ? 64 : 100,
                      uniRadius: 6,
                    ),
                    SizedBox(width: compact ? 10 : 14),
                    const Flexible(child: lines),
                  ],
                ),
              )
              : const Padding(
                padding: EdgeInsets.all(1),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AspectRatio(
                      aspectRatio: EventDirectoryCard.posterAspect,
                      child: Bone(
                        width: double.infinity,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(11),
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(13, 13, 13, 16),
                      child: lines,
                    ),
                  ],
                ),
              ),
    );
  }
}

/// "Winner" with the player's flag, title and name, on a finished edition.
class _WinnerLine extends StatelessWidget {
  const _WinnerLine(this.winner, {required this.fontSize});

  final ({String name, String? title, String? federation}) winner;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: context.chessColors.secondary,
      fontSize: fontSize,
      height: 1.4,
    );
    return Row(
      children: [
        Text('Winner', style: style),
        const SizedBox(width: 6),
        if (winner.federation case final code? when code.isNotEmpty) ...[
          FederationFlag(federation: code, width: 16, height: 11),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                if (winner.title case final title? when title.isNotEmpty)
                  TextSpan(
                    text: '$title ',
                    style: TextStyle(color: context.chessColors.accent),
                  ),
                TextSpan(text: winner.name),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(
              color: context.chessColors.foreground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

/// "Dec 19–24 · Avg 2442", as Home's event cards put it.
String _datesAndLevel(EventCardData card, DateTime now) => [
  if (_dateRange(card, now) case final dates?) dates,
  if (card.maxAvgElo > 0) 'Avg ${card.maxAvgElo}',
].join(' · ');

// The directory supplies calendar days. Converting midnight UTC to local
// time would show the previous date for much of the Americas. Days of this
// year go without the year, as on Home.
String? _dateRange(EventCardData card, DateTime now) {
  DateTime? calendarDay(String? raw) =>
      raw == null ? null : DateTime.tryParse(raw.split('T').first);
  final first = calendarDay(card.start);
  final last = calendarDay(card.end);
  final day = first ?? last;
  if (day == null) return null;
  final thisYear =
      day.year == now.year && (last == null || last.year == now.year);
  final full = thisYear ? DateFormat.MMMd('en_US') : DateFormat.yMMMd('en_US');
  if (last == null || day == last) return full.format(day);
  if (day.year != last.year) return '${full.format(day)}–${full.format(last)}';
  final left = DateFormat.MMMd('en_US').format(day);
  if (day.month == last.month) {
    return thisYear ? '$left–${last.day}' : '$left–${last.day}, ${last.year}';
  }
  return '$left–${full.format(last)}';
}

String? _roundLine(EventCardData card, DateTime now) {
  if (card.state == 'past') return null;
  final round = card.round?.trim() ?? '';
  final time =
      card.nextRoundAt ?? (card.state == 'upcoming' ? card.startsAt : null);
  if (time == null) return null;
  final next = DateTime.tryParse(time);
  if (next == null || !next.isAfter(now)) return null;
  // A day without a time is a calendar day, never moved to local time.
  if (card.nextRoundDateOnly) {
    final day = DateFormat.MMMd('en_US').format(next.toUtc());
    return round.isEmpty ? 'Next round · $day' : '$round · $day';
  }
  final remaining = next.difference(now);
  final local = next.toLocal();
  final label = switch (remaining.inMinutes) {
    >= 1440 => DateFormat.MMMd('en_US').add_Hm().format(local),
    >= 60 => 'in ${remaining.inHours}h ${remaining.inMinutes % 60}m',
    > 0 => 'in ${remaining.inMinutes}m',
    _ => 'in <1m',
  };
  final when =
      remaining.inMinutes < 1440
          ? "${DateFormat.Hm('en_US').format(local)} · $label"
          : label;
  if (round.isNotEmpty) return '$round · $when';
  return card.state == 'current' ? 'Next round · $when' : 'Starts $when';
}
