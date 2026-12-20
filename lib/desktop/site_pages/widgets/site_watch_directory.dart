import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/events/event_artwork.dart';
import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/site_pages/content/directories.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_page_frame.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/site_pages/widgets/site_watch_controls.dart';
import 'package:chessever/desktop/site_pages/widgets/site_watch_library.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/raster_country_flag.dart';

export 'package:chessever/desktop/site_pages/widgets/site_watch_library.dart'
    show watchGroupIdsProvider;

/// Placeholder cards shown while the library loads, in the list's layout.
const _placeholderCards = 6;
const _cardGap = 14.0;
const _cardRadius = BorderRadius.all(Radius.circular(12));

class SiteWatchDirectory extends HookConsumerWidget {
  const SiteWatchDirectory({
    super.key,
    required this.onLink,
    required this.onOpenWebsite,
    this.tabs,
    this.scroll,
  });

  final SiteHrefHandler onLink;
  final VoidCallback onOpenWebsite;

  /// The Watch tabs, on the title row.
  final WidgetBuilder? tabs;
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(watchLibraryProvider);
    final library = result.valueOrNull;
    final controller = useTextEditingController();
    final searchFocus = useFocusNode(debugLabel: 'watch-search');
    final query = useState('');
    final language = useState('all');
    final filterReset = useState(0);
    final openId = useState<String?>(null);
    final events = library?.events ?? const <WatchEvent>[];
    final languages = library?.languages ?? const <WatchLanguage>[];
    final filtered = filterWatchLibrary(events, query.value, language.value);
    final filtering = query.value.isNotEmpty || language.value != 'all';
    void clearFilters() {
      controller.clear();
      query.value = '';
      language.value = 'all';
      filterReset.value++;
    }

    // The Watch tabs, a language select and search on one toolbar row; the
    // count heads the list.
    final search = Semantics(
      container: true,
      label: 'Search',
      child: DesktopSearchField(
        controller: controller,
        focusNode: searchFocus,
        hintText: 'Events or channels',
        inputFormatters: [LengthLimitingTextInputFormatter(100)],
        onChanged: (value) => query.value = value.trim().toLowerCase(),
        onClear: () => query.value = '',
      ),
    );
    final languageSelect = SizedBox(
      width: 200,
      child: Semantics(
        container: true,
        label: 'Language',
        child: FTheme(
          data: sitePageControlsTheme(context),
          child: FSelect<String>.rich(
            key: ValueKey(filterReset.value),
            initialValue: language.value,
            enabled: languages.isNotEmpty,
            format:
                (code) =>
                    languages
                        .where((choice) => choice.code == code)
                        .firstOrNull
                        ?.label ??
                    'All languages',
            popoverConstraints: const FPortalConstraints(
              maxWidth: 260,
              maxHeight: 280,
            ),
            children: [
              const FSelectItem(value: 'all', title: Text('All languages')),
              for (final option in languages)
                FSelectItem(value: option.code, title: Text(option.label)),
            ],
            onChange: (value) => language.value = value ?? 'all',
          ),
        ),
      ),
    );
    final live = filtered.where((event) => event.live).length;
    final count = Text(
      [
        '${filtered.length} ${filtered.length == 1 ? 'event' : 'events'}'
            '${filtering ? ' matching your filters' : ''}',
        if (live > 0) '$live live',
      ].join(' · '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: context.chessColors.secondary,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );

    Widget note(String text) => Padding(
      padding: const EdgeInsets.only(bottom: PageGrid.space3),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, color: context.chessColors.secondary),
      ),
    );

    return SitePageFrame(
      title: 'Watch',
      subtitle: kWatchPage.description,
      tabs: tabs,
      controls: [languageSelect],
      search: search,
      scroll: scroll,
      searchFocus: searchFocus,
      searchTooltip: 'Search events or channels',
      revealLabel: 'Show Watch filters',
      body: LayoutBuilder(
        builder: (context, bounds) {
          final twoColumns = bounds.maxWidth >= 760;
          final cardWidth =
              twoColumns ? (bounds.maxWidth - _cardGap) / 2 : bounds.maxWidth;
          Widget grid(List<Widget> children) =>
              Wrap(spacing: _cardGap, runSpacing: _cardGap, children: children);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (library != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: PageGrid.space3),
                  child: count,
                )
              else if (!result.hasError)
                // The count line's place, so the list does not move when
                // the library arrives.
                const Padding(
                  padding: EdgeInsets.only(bottom: PageGrid.space3),
                  child: SizedBox(
                    height: 16,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _Bar(width: 72, height: 10),
                    ),
                  ),
                ),
              if (library != null && result.hasError)
                note(
                  'Couldn’t refresh the library. Showing the videos already loaded.',
                ),
              if (library?.outdated ?? false)
                note('Showing the last complete library while videos refresh.'),
              if (library?.partial ?? false)
                note(
                  'Some event videos could not be loaded. Try again shortly.',
                ),
              if (library == null && result.hasError)
                SiteWatchUnavailable(
                  message: 'Event videos are temporarily unavailable.',
                  detail:
                      'We couldn’t read the library. Check your connection and try again.',
                  onRetry: () => ref.invalidate(watchLibraryProvider),
                  onOpenWebsite: onOpenWebsite,
                )
              else if (library == null)
                Semantics(
                  label: 'Loading event videos',
                  child: grid([
                    for (var index = 0; index < _placeholderCards; index++)
                      SizedBox(
                        width: cardWidth,
                        child: _WatchCardPlaceholder(seed: index),
                      ),
                  ]),
                )
              else if (filtered.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: PageGrid.space4,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: PageGrid.space2,
                    children: [
                      Text(
                        events.isEmpty
                            ? 'No published event videos right now'
                            : 'No matching videos',
                        style: kSiteBodyStyle(context),
                      ),
                      if (events.isEmpty)
                        SiteRichText(
                          spans: const [
                            SiteSpan('Explore current tournaments in '),
                            SiteSpan('Broadcasts', href: '/?tab=current'),
                            SiteSpan('.'),
                          ],
                          onLink: onLink,
                        )
                      else ...[
                        Text(
                          'Try another event, channel or language.',
                          style: kSiteBodyStyle(context),
                        ),
                        sitePagePill(
                          label: 'Clear filters',
                          icon: FIcons.x,
                          onPress: clearFilters,
                        ),
                      ],
                    ],
                  ),
                )
              else
                grid([
                  for (final event in filtered)
                    SizedBox(
                      key: ValueKey(event.id),
                      width:
                          openId.value == event.id
                              ? bounds.maxWidth
                              : cardWidth,
                      child: _WatchCard(
                        event: event,
                        expanded: openId.value == event.id,
                        onToggle:
                            () =>
                                openId.value =
                                    openId.value == event.id ? null : event.id,
                        onLink: onLink,
                      ),
                    ),
                ]),
            ],
          );
        },
      ),
    );
  }
}

class _WatchCard extends StatelessWidget {
  const _WatchCard({
    required this.event,
    required this.expanded,
    required this.onToggle,
    required this.onLink,
  });

  final WatchEvent event;
  final bool expanded;
  final VoidCallback onToggle;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) {
    final count = event.videoCount;
    final summary = [
      '$count ${count == 1 ? 'video' : 'videos'}',
      if (event.languageContext.isNotEmpty) event.languageContext,
    ].join('  ·  ');
    final edge =
        expanded
            ? context.chessColors.accent.withValues(alpha: .45)
            : context.chessColors.edge;
    // The Events card's chrome: the card surface, a quiet resting edge, an
    // accent edge on hover or focus, and the accent edge while open.
    final header = FButton.raw(
      onPress: onToggle,
      style: FButtonStyle.ghost(
        (style) => style.copyWith(
          decoration: FWidgetStateMap({
            WidgetState.hovered | WidgetState.focused: BoxDecoration(
              color: context.chessColors.panel,
              borderRadius: _cardRadius,
              border: Border.all(
                color: context.chessColors.accent.withValues(alpha: .45),
              ),
            ),
            WidgetState.any: BoxDecoration(
              color: context.chessColors.panel,
              borderRadius: _cardRadius,
              border: Border.all(color: edge),
            ),
          }),
        ),
      ),
      child: LayoutBuilder(
        builder:
            (context, bounds) => Container(
              constraints: const BoxConstraints(minHeight: 90),
              padding: const EdgeInsets.all(10),
              child: Row(
                spacing: 14,
                children: [
                  ExcludeSemantics(
                    child: _EventPoster(
                      event: event,
                      width: bounds.maxWidth < 600 ? 92 : 128,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Text(
                          event.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            height: 1.25,
                          ),
                        ),
                        Text(
                          summary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: context.chessColors.secondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (event.live)
                          const _LiveLine()
                        else if (event.sessionContext.isNotEmpty)
                          Text(
                            event.sessionContext,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: context.chessColors.secondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 26,
                    child: Icon(
                      expanded ? FIcons.chevronUp : FIcons.chevronDown,
                      size: 20,
                      color:
                          expanded
                              ? context.chessColors.accent
                              : context.chessColors.secondary,
                    ),
                  ),
                ],
              ),
            ),
      ),
    );
    return Semantics(
      expanded: expanded,
      label: 'Browse commentary for ${event.name}',
      child:
          expanded
              ? DecoratedBox(
                decoration: BoxDecoration(
                  color: context.chessColors.panel,
                  borderRadius: _cardRadius,
                  border: Border.all(color: edge),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    _WatchDetails(event: event, onLink: onLink),
                  ],
                ),
              )
              : header,
    );
  }
}

/// The Events card's live line: accent, bold, capitals.
class _LiveLine extends StatelessWidget {
  const _LiveLine();

  @override
  Widget build(BuildContext context) => Text(
    'LIVE NOW',
    style: TextStyle(
      color: context.chessColors.accent,
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: .35,
      height: 1.4,
    ),
  );
}

class _WatchDetails extends HookWidget {
  const _WatchDetails({required this.event, required this.onLink});

  final WatchEvent event;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) {
    final picked = useState<String?>(null);
    final videos = event.videos;
    // A live video opens first; otherwise the catalog's first.
    final video =
        videos.where((video) => video.path == picked.value).firstOrNull ??
        videos.where((video) => video.live).firstOrNull ??
        videos.first;
    // The website's sessions, newest first; undated last.
    final sessions = <String, List<WatchVideo>>{};
    for (final item in videos) {
      sessions.putIfAbsent(item.sessionKey, () => []).add(item);
    }
    final ordered =
        sessions.values.toList()..sort((a, b) {
          final left = a.first.sessionTime, right = b.first.sessionTime;
          if (left == null || right == null) {
            return left == right ? 0 : (left == null ? 1 : -1);
          }
          return right.compareTo(left);
        });
    final sessionItems = sessions[video.sessionKey]!;
    final sameLanguage = sessionItems.where(
      (item) => item.language.code == video.language.code,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.chessColors.divider)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(
            _sessionTitle(video),
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 12,
            ),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry
                  in {
                    for (final item in sessionItems.reversed)
                      item.language.code: item,
                  }.values)
                DesktopDialogButton(
                  label: entry.language.label,
                  tone:
                      video.language.code == entry.language.code
                          ? DesktopDialogButtonTone.primary
                          : DesktopDialogButtonTone.secondary,
                  prefix:
                      entry.language.countryCode == null
                          ? null
                          : RasterCountryFlag(
                            entry.language.countryCode!,
                            width: 20,
                            height: 14,
                          ),
                  onPress: () => picked.value = entry.path,
                ),
            ],
          ),
          if (sameLanguage.length > 1)
            FSelect<String>(
              key: ValueKey(video.path),
              label: const Text('Channel'),
              initialValue: video.path,
              items: {
                for (final item in sameLanguage)
                  item.live ? '${item.title} · Live' : item.title: item.path,
              },
              onChange: (value) => picked.value = value,
            ),
          LayoutBuilder(
            builder: (context, bounds) {
              final frameWidth = math.min(
                bounds.maxWidth,
                math.max(
                  320.0,
                  MediaQuery.sizeOf(context).height * .62 * 16 / 9,
                ),
              );
              return Align(
                alignment: Alignment.centerLeft,
                child: DesktopKeyboardAction(
                  label: video.title,
                  focusRingRadius: 8,
                  onPress: () => onLink(video.path),
                  child: _VideoPoster(
                    image: video.thumbnail,
                    width: frameWidth,
                    live: video.live,
                  ),
                ),
              );
            },
          ),
          Text(
            video.title,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (video.description case final description?)
            Text(description, style: kSiteBodyStyle(context)),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              DesktopDialogButton(
                label: 'Watch with boards',
                onPress: () => onLink(video.path),
              ),
              if (video.url case final url?)
                DesktopDialogButton(
                  label: 'Open on ${video.provider.displayName}',
                  icon: FIcons.arrowUpRight,
                  onPress: () => onLink(url.toString()),
                ),
            ],
          ),
          if (ordered.length > 1)
            FSelect<String>(
              key: ValueKey(sessionItems.first.path),
              label: const Text('Other sessions'),
              initialValue: sessionItems.first.path,
              items: {
                for (final items in ordered)
                  _sessionTitle(items.first): items.first.path,
              },
              onChange: (value) => picked.value = value,
            ),
        ],
      ),
    );
  }
}

String _sessionTitle(WatchVideo video) {
  final time = video.sessionTime;
  if (time == null) {
    return video.sessionLabel.isEmpty
        ? 'Session date not recorded'
        : video.sessionLabel;
  }
  final day = DateFormat.yMMMMEEEEd().format(time);
  return video.sessionKey.startsWith('round:') && video.sessionLabel.isNotEmpty
      ? '${video.sessionLabel} · $day'
      : day;
}

/// The event's artwork, else its first video's thumbnail, else its initial.
class _EventPoster extends StatelessWidget {
  const _EventPoster({required this.event, required this.width});

  final WatchEvent event;
  final double width;

  @override
  Widget build(BuildContext context) {
    final artwork = eventArtworkUrl(event.image);
    final fallback = Center(
      child: Text(
        event.name.characters.first,
        style: TextStyle(
          color: context.chessColors.accent,
          fontSize: 25,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    final thumbnail =
        event.videos.map((video) => video.thumbnail).nonNulls.firstOrNull;
    return _Frame(
      width: width,
      child:
          artwork != null
              ? Image(
                image: eventBannerImage(
                  artwork,
                  desktopEventBannerDecodeWidth(
                    width * MediaQuery.devicePixelRatioOf(context),
                  ),
                ),
                fit: BoxFit.cover,
                errorBuilder:
                    (_, _, _) =>
                        thumbnail == null
                            ? fallback
                            : _Thumbnail(thumbnail, fallback),
              )
              : thumbnail != null
              ? _Thumbnail(thumbnail, fallback)
              : fallback,
    );
  }
}

class _VideoPoster extends StatelessWidget {
  const _VideoPoster({
    required this.image,
    required this.width,
    required this.live,
  });

  final Uri? image;
  final double width;
  final bool live;

  @override
  Widget build(BuildContext context) => _Frame(
    width: width,
    child: Stack(
      alignment: Alignment.center,
      children: [
        if (image case final uri?)
          Positioned.fill(child: _Thumbnail(uri, const SizedBox.shrink())),
        const Icon(FIcons.circlePlay, size: 58, color: kWhiteColor),
        if (live)
          Positioned(
            left: 10,
            top: 10,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.chessColors.accent,
                borderRadius: BorderRadius.all(Radius.circular(4)),
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                child: Text(
                  'LIVE',
                  style: TextStyle(
                    color: context.chessColors.background,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: .35,
                    height: 1,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// A provider thumbnail (YouTube's host sends no CORS headers, so the web
/// build may show it as an <img> element).
class _Thumbnail extends StatelessWidget {
  const _Thumbnail(this.uri, this.fallback);

  final Uri uri;
  final Widget fallback;

  @override
  Widget build(BuildContext context) => Image.network(
    uri.toString(),
    fit: BoxFit.cover,
    webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
    errorBuilder: (_, _, _) => fallback,
  );
}

/// A 16:9 poster frame on the card's raised surface.
class _Frame extends StatelessWidget {
  const _Frame({required this.width, required this.child});

  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: width * 9 / 16,
    child: Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        border: Border.all(color: context.chessColors.divider),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [context.chessColors.hover, context.chessColors.panel],
        ),
      ),
      child: child,
    ),
  );
}

/// A card's shape (poster, title, two detail lines) while the library loads.
class _WatchCardPlaceholder extends StatelessWidget {
  const _WatchCardPlaceholder({required this.seed});

  /// Varies the title widths, so the list does not read as one block.
  final int seed;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: _cardRadius,
        border: Border.all(color: context.chessColors.edge),
      ),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final poster = bounds.maxWidth < 600 ? 92.0 : 128.0;
          final text = math.max(0.0, bounds.maxWidth - poster - 74);
          return Container(
            constraints: const BoxConstraints(minHeight: 90),
            padding: const EdgeInsets.all(10),
            child: Row(
              spacing: 14,
              children: [
                _Frame(width: poster, child: const SizedBox.shrink()),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      _Bar(width: text * (.55 + seed % 3 * .15), height: 13),
                      _Bar(width: text * .45, height: 9),
                      _Bar(width: text * .35, height: 9),
                    ],
                  ),
                ),
                const SizedBox(width: 26),
              ],
            ),
          );
        },
      ),
    ),
  );
}

/// A grey block standing in for text, as the News and Creators placeholders.
class _Bar extends StatelessWidget {
  const _Bar({required this.width, required this.height});

  final double width, height;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        borderRadius: BorderRadius.all(Radius.circular(3)),
      ),
    ),
  );
}
