import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/about/event_about_page.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/events/event_past_winners.dart';
import 'package:chessever/utils/event_dates.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/panes/tournament_detail_pane.dart'
    show tournamentDetailAboutScrollByTabIdProvider;
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/widgets/collections/collection_reading_views.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/screens/group_event/model/about_tour_model.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/location_service_provider.dart';
import 'package:chessever/utils/past_winners.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/logo_pattern_fallback.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

final desktopTournamentAboutModelProvider =
    Provider<AsyncValue<AboutTourModel?>>((ref) {
      final detail = ref.watch(tourDetailScreenProvider);
      return detail.whenData((data) {
        final about = data.aboutTourModel;
        return about.id.isEmpty ? null : about;
      });
    });

/// Desktop About sub-view for the focused event.
///
/// Uses the same mobile-shared [tourDetailScreenProvider] as the Games and
/// Standings tabs so category switches surface the selected tour's real image,
/// roster, time control, dates, location, and official links.
class TournamentAboutView extends ConsumerWidget {
  const TournamentAboutView({
    super.key,
    required this.tabId,
    required this.tournamentId,
  });

  final String tabId;
  final String tournamentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tournament = ref.watch(activeTournamentProvider);
    if (tournament == null || tournament.id != tournamentId) {
      return const _LoadingAbout();
    }

    final detail = ref.watch(desktopTournamentAboutModelProvider);
    final locationService = ref.read(locationServiceProvider);
    final winners = watchPastWinners(
      ref,
      query: (event: tournament.id, title: tournament.title),
      section: detail.valueOrNull?.name ?? tournament.title,
      sections: [
        for (final model
            in ref.watch(tourDetailScreenProvider).valueOrNull?.tours ??
                const [])
          model.tour.name,
      ],
      start: tournament.startDate,
      end: tournament.endDate,
      finished: tournament.tourEventCategory == TourEventCategory.completed,
    );

    return detail.when(
      data: (aboutModel) {
        final about =
            aboutModel == null
                ? _EventAboutData.fromEvent(tournament, locationService)
                : _EventAboutData.fromAbout(aboutModel, locationService);
        return _AboutContent(
          tabId: tabId,
          eventId: tournamentId,
          tourId: aboutModel?.id,
          about: about,
          winners: winners,
        );
      },
      loading:
          () => _AboutContent(
            tabId: tabId,
            eventId: tournamentId,
            about: _EventAboutData.fromEvent(tournament, locationService),
            winners: winners,
            loading: true,
          ),
      error:
          (_, __) => _AboutContent(
            tabId: tabId,
            eventId: tournamentId,
            about: _EventAboutData.fromEvent(tournament, locationService),
            winners: winners,
          ),
    );
  }
}

class _EventAboutData {
  const _EventAboutData({
    required this.title,
    required this.description,
    required this.imageUrl,
    required this.players,
    required this.timeControl,
    required this.date,
    required this.locationTitle,
    required this.locationDescription,
    required this.countryCode,
    required this.isOnlineLocation,
    required this.websiteUrl,
    required this.websiteDomain,
    required this.standingsUrl,
    required this.tourUrl,
  });

  final String title;
  final String description;
  final String imageUrl;
  final List<String> players;
  final String timeControl;
  final String date;
  final String locationTitle;
  final String locationDescription;
  final String countryCode;
  final bool isOnlineLocation;
  final String websiteUrl;
  final String websiteDomain;
  final String standingsUrl;
  final String tourUrl;

  factory _EventAboutData.fromAbout(
    AboutTourModel about,
    LocationService locationService,
  ) {
    final ratedPlayers =
        about.players.where((p) => p.rating != null).toList()
          ..sort((a, b) => b.rating!.compareTo(a.rating!));
    final location = _LocationDisplay.from(about.location, locationService);

    return _EventAboutData(
      title: about.name,
      description: about.description.trim(),
      imageUrl: about.imageUrl.trim(),
      players: ratedPlayers.take(4).map((p) => p.displayName).toList(),
      timeControl: about.timeControl.trim(),
      date: about.date.trim(),
      locationTitle: location.title,
      locationDescription: location.description,
      countryCode: location.countryCode,
      isOnlineLocation: location.isOnline,
      websiteUrl: about.websiteUrl.trim(),
      websiteDomain: about.extractDomain(),
      standingsUrl: about.standingsUrl.trim(),
      tourUrl: about.tourUrl.trim(),
    );
  }

  factory _EventAboutData.fromEvent(
    GroupEventCardModel event,
    LocationService locationService,
  ) {
    final location = _LocationDisplay.from(
      event.location ?? '',
      locationService,
    );
    return _EventAboutData(
      title: event.title,
      description: '',
      imageUrl: '',
      players: const <String>[],
      timeControl: event.timeControl.trim(),
      date: groupEventDatesLabel(event),
      locationTitle: location.title,
      locationDescription: location.description,
      countryCode: location.countryCode,
      isOnlineLocation: location.isOnline,
      websiteUrl: '',
      websiteDomain: '',
      standingsUrl: '',
      tourUrl: '',
    );
  }

  bool get hasImage => imageUrl.isNotEmpty;
  bool get hasDescription => description.isNotEmpty;
  bool get hasPlayers => players.isNotEmpty;
  bool get hasTimeControl => timeControl.isNotEmpty;
  bool get hasDate => date.isNotEmpty;
  bool get hasLocation => locationDescription.isNotEmpty;

  Uri? get tourLink => eventAboutLink(tourUrl);
  Uri? get websiteLink => eventAboutLink(websiteUrl);
  Uri? get standingsLink => eventAboutLink(standingsUrl);
}

/// The address behind one of an event's links; null when there is none, or
/// when the Mac App Store edition would not open it.
@visibleForTesting
Uri? eventAboutLink(String url) {
  url = url.trim();
  if (url.isEmpty) return null;
  final uri = Uri.tryParse(url.contains('://') ? url : 'https://$url');
  if (uri == null || uri.host.isEmpty) return null;
  if (!kIsWeb && isMacAppStore && isBlockedInStoreEdition(uri)) return null;
  return uri;
}

/// Who broadcasts the event, read from the address of its broadcast.
@visibleForTesting
String eventBroadcasterName(Uri uri) {
  final host = uri.host.toLowerCase();
  if (host == 'lichess.org' || host.endsWith('.lichess.org')) return 'Lichess';
  if (isChesseverHost(host)) return 'ChessEver';
  return host.startsWith('www.') ? host.substring(4) : host;
}

class _LocationDisplay {
  const _LocationDisplay({
    required this.title,
    required this.description,
    required this.countryCode,
    required this.isOnline,
  });

  final String title;
  final String description;
  final String countryCode;
  final bool isOnline;

  factory _LocationDisplay.from(
    String rawLocation,
    LocationService locationService,
  ) {
    final location = rawLocation.trim();
    if (location.isEmpty) {
      return const _LocationDisplay(
        title: 'Location',
        description: '',
        countryCode: '',
        isOnline: false,
      );
    }

    final isOnline = locationService.isOnlinePlatform(location);
    if (isOnline) {
      return _LocationDisplay(
        title: 'Online',
        description: locationService.prettifyPlatformName(location),
        countryCode: '',
        isOnline: true,
      );
    }

    return _LocationDisplay(
      title: 'Location',
      description: location,
      countryCode: locationService.getCountryCode(location),
      isOnline: false,
    );
  }
}

class _AboutContent extends ConsumerStatefulWidget {
  const _AboutContent({
    required this.tabId,
    required this.eventId,
    required this.about,
    required this.winners,
    this.tourId,
    this.loading = false,
  });

  final String tabId;

  /// The section on screen, once the event is read.
  final String? tourId;

  /// The event's group broadcast id: what collections are bound to.
  final String eventId;
  final _EventAboutData about;
  final ({PastWinnersHistory history, String? section})? winners;
  final bool loading;

  @override
  ConsumerState<_AboutContent> createState() => _AboutContentState();
}

class _AboutContentState extends ConsumerState<_AboutContent> {
  late final ScrollController _controller;
  late final StateController<double> _savedOffsetController;
  double _lastOffset = 0;

  @override
  void initState() {
    super.initState();
    _savedOffsetController = ref.read(
      tournamentDetailAboutScrollByTabIdProvider(widget.tabId).notifier,
    );
    final initial = ref.read(
      tournamentDetailAboutScrollByTabIdProvider(widget.tabId),
    );
    _lastOffset = initial;
    _controller = DesktopScrollController(initialScrollOffset: initial);
  }

  void _persistOffset(double offset) {
    _lastOffset = offset;
    if (!_savedOffsetController.mounted) return;
    if ((_savedOffsetController.state - offset).abs() < 0.5) return;
    _savedOffsetController.state = offset;
  }

  @override
  void dispose() {
    final finalOffset =
        _controller.hasClients ? _controller.offset : _lastOffset;
    final notifier = _savedOffsetController;
    scheduleMicrotask(() {
      if (notifier.mounted && (notifier.state - finalOffset).abs() >= 0.5) {
        notifier.state = finalOffset;
      }
    });
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final about = widget.about;
    void open(TournamentDetailSegment segment) =>
        ref
            .read(tournamentDetailSegmentByTabIdProvider(widget.tabId).notifier)
            .state = segment;
    return NotificationListener<ScrollEndNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) {
          _persistOffset(notification.metrics.pixels);
        }
        return false;
      },
      child: CollapsingHeaderScrollView(
        controller: _controller,
        physics: const DesktopScrollPhysics(),
        padding: PageGrid.sides(context, top: 24, bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.tourId case final tour?)
              EventAboutPicture(
                tabId: widget.tabId,
                about: (event: widget.eventId, tour: tour),
                broadcast: switch (ref.watch(selectedBroadcastModelProvider)) {
                  final broadcast? when broadcast.id == widget.eventId =>
                    broadcast,
                  _ => null,
                },
                onStandings: () => open(TournamentDetailSegment.standings),
                onGames: (_) => open(TournamentDetailSegment.games),
                onBracket: () => open(TournamentDetailSegment.bracket),
              ),
            _words(about),
          ],
        ),
      ),
    );
  }

  /// What is written about the event, at a readable width.
  Widget _words(_EventAboutData about) => Align(
    alignment: Alignment.topLeft,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 940),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _HeroImage(about: about, loading: widget.loading),
          const SizedBox(height: 22),
          if (about.hasDescription) ...[
            Text(
              about.description,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 14,
                height: 1.55,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 20),
          ],
          _DetailsPanel(about: about),
          if (about.tourLink != null ||
              about.websiteLink != null ||
              about.standingsLink != null)
            Padding(
              padding: const EdgeInsets.only(top: 18),
              child: _EventLinks(about: about),
            ),
          if (widget.winners case final winners?)
            Padding(
              padding: const EdgeInsets.only(top: 28),
              child: EventPastWinners(
                key: ValueKey(('past-winners', widget.eventId)),
                history: winners.history,
                section: winners.section,
              ),
            ),
          // The published collections about this event, when there are
          // any. Drawn at the reading width of a collection's own page.
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: CollectionsBoundToEvent(
              anchors: CollectionEventAnchors(groups: [widget.eventId]),
            ),
          ),
        ],
      ),
    ),
  );
}

class _HeroImage extends StatelessWidget {
  const _HeroImage({required this.about, required this.loading});

  final _EventAboutData about;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: AspectRatio(
        aspectRatio: 3.1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.chessColors.panel,
            border: Border.all(color: context.chessColors.divider),
          ),
          child:
              loading
                  ? const _HeroFallback()
                  : (about.hasImage
                      ? LayoutBuilder(
                        builder: (context, constraints) {
                          final dpr = MediaQuery.devicePixelRatioOf(context);
                          final logicalWidth =
                              constraints.maxWidth.isFinite
                                  ? constraints.maxWidth
                                  : MediaQuery.sizeOf(context).width;
                          final logicalHeight =
                              constraints.maxHeight.isFinite
                                  ? constraints.maxHeight
                                  : logicalWidth / 3.1;
                          final cacheWidth =
                              (logicalWidth * dpr)
                                  .round()
                                  .clamp(240, 1200)
                                  .toInt();
                          final cacheHeight =
                              (logicalHeight * dpr)
                                  .round()
                                  .clamp(120, 480)
                                  .toInt();
                          return CachedNetworkImage(
                            imageUrl: about.imageUrl,
                            fit: BoxFit.cover,
                            alignment: Alignment.topCenter,
                            memCacheWidth: cacheWidth,
                            memCacheHeight: cacheHeight,
                            imageRenderMethodForWeb:
                                ImageRenderMethodForWeb.HttpGet,
                            fadeInDuration: const Duration(milliseconds: 220),
                            fadeOutDuration: const Duration(milliseconds: 120),
                            placeholder: (_, __) => const _HeroFallback(),
                            errorWidget: (_, __, ___) => const _HeroFallback(),
                          );
                        },
                      )
                      : const _HeroFallback()),
        ),
      ),
    );
  }
}

class _HeroFallback extends StatelessWidget {
  const _HeroFallback();

  @override
  Widget build(BuildContext context) {
    return const LogoPatternFallback(
      logoSize: 42,
      opacity: 0.7,
      borderRadius: BorderRadius.all(Radius.circular(8)),
    );
  }
}

class _DetailsPanel extends StatelessWidget {
  const _DetailsPanel({required this.about});

  final _EventAboutData about;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[
      if (about.hasPlayers)
        _DetailRow(
          title: 'Top rated players',
          description: about.players.join(', '),
        ),
      if (about.hasTimeControl)
        _DetailRow(title: 'Time Control', description: about.timeControl),
      if (about.hasDate) _DetailRow(title: 'Date', description: about.date),
      if (about.hasLocation)
        _DetailRow(
          title: about.locationTitle,
          description: about.locationDescription,
          leading:
              about.isOnlineLocation
                  ? Icon(
                    Icons.language_rounded,
                    size: 15,
                    color: context.chessColors.muted,
                  )
                  : (about.countryCode.isEmpty
                      ? null
                      : FederationFlag(
                        federation: about.countryCode,
                        width: 18,
                        height: 13,
                        borderRadius: BorderRadius.circular(2),
                      )),
        ),
    ];

    if (rows.isEmpty) {
      return _DetailRow(title: 'Event', description: about.title);
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: context.chessColors.divider),
          bottom: BorderSide(color: context.chessColors.divider),
        ),
      ),
      child: Column(children: rows),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.title,
    required this.description,
    this.leading,
  });

  final String title;
  final String description;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.chessColors.divider)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 124,
            child: Text(
              title,
              style: TextStyle(
                color: context.chessColors.muted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 8)],
                Expanded(
                  child: Text(
                    description,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 13,
                      height: 1.45,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EventLinks extends StatelessWidget {
  const _EventLinks({required this.about});

  final _EventAboutData about;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      runSpacing: 10,
      spacing: 22,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (about.tourLink case final link?)
          _InlineLinkRow(
            prefix: 'Powered by:',
            label: eventBroadcasterName(link),
            onTap: () => unawaited(launchContentUrl(link)),
          ),
        if (about.websiteLink case final link?)
          _InlineLink(
            label:
                about.websiteDomain.isEmpty
                    ? 'Official website'
                    : about.websiteDomain,
            semanticsLabel: 'Open official website',
            onTap: () => unawaited(launchContentUrl(link)),
          ),
        if (about.standingsLink case final link?)
          _InlineLink(
            label: 'Official Standings',
            semanticsLabel: 'Open official standings',
            onTap: () => unawaited(launchContentUrl(link)),
          ),
      ],
    );
  }
}

class _InlineLinkRow extends StatelessWidget {
  const _InlineLinkRow({
    required this.prefix,
    required this.label,
    required this.onTap,
  });

  final String prefix;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '$prefix ',
          style: TextStyle(
            color: context.chessColors.secondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        _InlineLink(label: label, onTap: onTap),
      ],
    );
  }
}

class _InlineLink extends StatefulWidget {
  const _InlineLink({
    required this.label,
    required this.onTap,
    this.semanticsLabel,
  });

  final String label;
  final VoidCallback onTap;
  final String? semanticsLabel;

  @override
  State<_InlineLink> createState() => _InlineLinkState();
}

class _InlineLinkState extends State<_InlineLink> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final active = _hovered || _focused || _pressed;
    final color =
        _pressed
            ? context.chessColors.accent.withValues(alpha: 0.78)
            : context.chessColors.accent;

    return Semantics(
      button: true,
      link: true,
      label: widget.semanticsLabel ?? widget.label,
      child: Focus(
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: (node, event) {
          if (event is! KeyDownEvent) {
            return KeyEventResult.ignored;
          }
          final key = event.logicalKey;
          if (key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.space) {
            widget.onTap();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: ClickCursor(
          child: MouseRegion(
            onEnter: (_) => setState(() => _hovered = true),
            onExit:
                (_) => setState(() {
                  _hovered = false;
                  _pressed = false;
                }),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              onTapDown: (_) => setState(() => _pressed = true),
              onTapUp: (_) => setState(() => _pressed = false),
              onTapCancel: () => setState(() => _pressed = false),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.label,
                    style: TextStyle(
                      color: color,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      decoration:
                          active
                              ? TextDecoration.underline
                              : TextDecoration.none,
                      decorationColor: context.chessColors.accent,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.open_in_new_rounded, size: 13, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadingAbout extends StatelessWidget {
  const _LoadingAbout();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox(
        width: 18,
        height: 18,
        child: DesktopSpinner(
          strokeWidth: 2,
          valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
        ),
      ),
    );
  }
}
