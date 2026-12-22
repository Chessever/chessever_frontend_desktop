import 'package:country_flags/country_flags.dart' show FlagCode;
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/event_artwork.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/location_service_provider.dart';
import 'package:chessever/widgets/event_card/event_image_provider.dart'
    show extractCountryFromLocation;
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/raster_country_flag.dart';
import 'package:chessever/desktop/widgets/live_indicator.dart';

/// The phone Events card uses a 5:4 cover beside the title and two compact
/// detail lines. All cards share the directory clock and its one data fetch.
class EventDirectoryCard extends StatelessWidget {
  const EventDirectoryCard({
    super.key,
    required this.card,
    required this.onOpen,
    required this.compact,
    required this.now,
    this.live,
  });

  final EventCardData card;

  /// The shared Live rule's answer ([EventCardData.isLiveAmong]); null reads
  /// the server's state alone.
  final bool? live;
  final VoidCallback onOpen;
  final bool compact;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final location = _locationLabel(card.location);
    final meta = [
      if (_dateRange(card) case final dates?) dates,
      if (location.isNotEmpty) location,
    ].join(' · ');
    final isLive = live ?? card.state == 'live';
    final status = isLive ? null : _roundLine(card, now);
    final enlarged = MediaQuery.textScalerOf(context).scale(14) > 18;
    final titleSize = compact ? 14.0 : 16.0;
    // Home's event card chrome: the card surface, a quiet resting edge and
    // an edge-only hover, so a card reads the same in both lists.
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
      child: Padding(
        padding: EdgeInsets.all(compact ? 6 : 10),
        child: Row(
          children: [
            ExcludeSemantics(
              child: _EventCover(
                card: card,
                location: location,
                width:
                    enlarged || MediaQuery.sizeOf(context).width < 360
                        ? 90
                        : 108,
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

// Online broadcasts can carry a PGN Site URL in the venue field.
String _locationLabel(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty || value == '?') return '';
  final locations = LocationService();
  if (!locations.isOnlinePlatform(value)) return value;
  final label = locations.prettifyPlatformName(value);
  return label.contains('.') && label != 'Chess.com' ? 'Online' : label;
}

// The directory supplies calendar days. Converting midnight UTC to local
// time would show the previous date for much of the Americas.
String? _dateRange(EventCardData card) {
  DateTime? calendarDay(String? raw) =>
      raw == null ? null : DateTime.tryParse(raw.split('T').first);
  final first = calendarDay(card.start);
  final last = calendarDay(card.end);
  final day = first ?? last;
  if (day == null) return null;
  final full = DateFormat.yMMMd('en_US');
  if (last == null || day == last) return full.format(day);
  if (day.year != last.year) return '${full.format(day)}–${full.format(last)}';
  final left = DateFormat.MMMd('en_US').format(day);
  if (day.month == last.month) return '$left–${last.day}, ${last.year}';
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

class _EventCover extends StatelessWidget {
  const _EventCover({
    required this.card,
    required this.location,
    required this.width,
  });

  final EventCardData card;
  final String location;
  final double width;

  /// Series logos wider than the cover, which a crop would cut mid-word.
  static final _wideLogo = RegExp(
    r'/(?:chesscom-events/(?:bullet-brawl|thursday)|events/3_0_thursday)\.\w+$',
  );

  @override
  Widget build(BuildContext context) {
    final url = eventArtworkUrl(card.image);
    final height = width * .8;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: width,
        height: height,
        child:
            url != null
                ? Stack(
                  fit: StackFit.expand,
                  children: [
                    for (final fit in [
                      BoxFit.cover,
                      // The whole logo, over its own background.
                      if (_wideLogo.hasMatch(card.image!)) BoxFit.contain,
                    ])
                      Image(
                        image: eventBannerImage(
                          url,
                          desktopEventBannerDecodeWidth(
                            width * MediaQuery.devicePixelRatioOf(context),
                          ),
                        ),
                        fit: fit,
                        errorBuilder: (_, _, _) => _fallback(context, height),
                      ),
                  ],
                )
                : _fallback(context, height),
      ),
    );
  }

  Widget _fallback(BuildContext context, double height) {
    final country = extractCountryFromLocation(location);
    if (country != null && FlagCode.fromCountryCode(country) != null) {
      return RasterCountryFlag(country, width: width, height: height);
    }
    final initials =
        RegExp(r'\p{L}+', unicode: true)
            .allMatches(card.title.split('|').first)
            .take(2)
            .map((word) => word[0]!.characters.first.toUpperCase())
            .join();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.popup,
        border: Border.all(
          color: context.chessColors.foreground.withValues(alpha: .06),
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Center(
        child:
            initials.isEmpty
                ? Image.asset(
                  'assets/pngs/chessever-logo-mark.png',
                  width: 24,
                  cacheWidth: 96,
                )
                : Text(
                  initials,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: context.chessColors.secondary,
                    letterSpacing: .6,
                  ),
                ),
      ),
    );
  }
}
