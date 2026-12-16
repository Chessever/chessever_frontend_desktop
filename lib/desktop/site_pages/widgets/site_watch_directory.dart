import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/services/broadcast_watch.dart';
import 'package:chessever/desktop/site_pages/content/directories.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_page_frame.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/site_pages/widgets/site_watch_controls.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/web_mount.dart';
import 'package:chessever/widgets/raster_country_flag.dart';

// Artwork is optional. The video index still renders while the website's
// catalog refreshes, and its video thumbnail remains a fallback.
final _watchArtwork = FutureProvider.autoDispose<Map<String, Uri>>((ref) async {
  const path = '/_rankings/watch';
  final url =
      kIsWeb
          ? webOwnUrl(Uri.base, path, webMountPath)
          : SitePage.watch.webAppUri.resolve(path);
  final client = http.Client();
  ref.onDispose(client.close);
  final response = await client.get(url).timeout(const Duration(seconds: 28));
  if (response.statusCode != 200) return const {};
  final page = html.parse(utf8.decode(response.bodyBytes));
  return {
    for (final card in page.querySelectorAll('.wh-events-browser .wh-event'))
      if (card.querySelector('.wh-event-copy > strong')?.text.trim()
          case final title?)
        if (_publicArtwork(
              card.querySelector('.wh-event-poster img')?.attributes['src'],
            )
            case final artwork?)
          title: artwork,
  };
});

Uri? _publicArtwork(Object? raw) {
  if (raw is! String || raw.isEmpty || raw.length > 2048) return null;
  final link = Uri.tryParse(raw);
  if (link == null) return null;
  final uri = SitePage.watch.websiteUri.resolveUri(link);
  return uri.scheme == 'https' &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty &&
          !uri.hasPort
      ? uri
      : null;
}

class _WatchVideo {
  const _WatchVideo({
    required this.path,
    required this.title,
    required this.description,
    required this.language,
    required this.thumbnail,
    required this.source,
    required this.session,
  });

  final String path;
  final String title;
  final String? description;
  final BroadcastStreamLanguage language;
  final Uri? thumbnail;
  final ({BroadcastVideoProvider provider, String url})? source;
  final DateTime? session;

  factory _WatchVideo.fromIndex(String path, String title, Map video) {
    final thumbnails = video['thumbnailUrl'];
    final raw = thumbnails is List ? thumbnails.firstOrNull : null;

    final publication = video['publication'];
    final session = publication is Map ? publication['startDate'] : null;
    return _WatchVideo(
      path: path,
      title: title,
      description: switch (video['description']) {
        final String text when text.trim().isNotEmpty => text.trim(),
        _ => null,
      },
      language: broadcastLanguageFromTag(
        video['inLanguage'] is String ? video['inLanguage'] as String : null,
      ),
      thumbnail: _publicArtwork(raw),
      source: _watchProviderLink(video['embedUrl']),
      session: session is String ? DateTime.tryParse(session)?.toLocal() : null,
    );
  }
}

class _WatchEvent {
  const _WatchEvent(this.id, this.title, this.videos);

  final String id;
  final String title;
  final List<_WatchVideo> videos;

  Map<String, BroadcastStreamLanguage> get languages => {
    for (final video in videos) video.language.code: video.language,
  };
  int get datedVideos => videos.where((video) => video.session != null).length;
}

final _watchEvents = StreamProvider.autoDispose<
  ({List<_WatchEvent> events, bool partial})
>((ref) async* {
  final client = http.Client();
  ref.onDispose(client.close);
  final base = broadcastApiDefaultBase(inBrowser: kIsWeb);
  final events = <String, ({String title, Map<String, _WatchVideo> videos})>{};
  List<_WatchEvent> publishedEvents() => [
    for (final MapEntry(key: id, value: event) in events.entries)
      _WatchEvent(id, event.title, event.videos.values.toList()),
  ];
  var after = 0;
  for (var page = 0; page < 3; page++) {
    try {
      final response = await client
          .get(
            base.replace(
              path: '${base.path}/api/broadcast/watch-index',
              queryParameters: {'after': '$after'},
            ),
          )
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        throw StateError('Watch request failed (${response.statusCode})');
      }
      final index = jsonDecode(utf8.decode(response.bodyBytes));
      if (index is! Map || index['entries'] is! List) {
        throw const FormatException('Invalid Watch index');
      }
      for (final entry in (index['entries'] as List).whereType<Map>()) {
        final path = entry['path'];
        final match = path is String ? parseBroadcastWatchPath(path) : null;
        final video = entry['video'];
        if (match == null || video is! Map) continue;
        final about = video['about'];
        final title = about is Map ? about['name'] : null;
        final name = video['name'];
        if (title is! String ||
            title.isEmpty ||
            name is! String ||
            name.isEmpty) {
          continue;
        }
        final key = '${match.source.scope}/${match.source.id}';
        final event = events.putIfAbsent(key, () => (title: title, videos: {}));
        event.videos.putIfAbsent(
          broadcastWatchPath(match),
          () => _WatchVideo.fromIndex(broadcastWatchPath(match), name, video),
        );
      }
      if (events.isNotEmpty) {
        yield (events: publishedEvents(), partial: false);
      }
      final next = index['next'];
      if (next is! int || next <= after) break;
      after = next;
    } catch (_) {
      if (events.isEmpty) rethrow;
      yield (events: publishedEvents(), partial: true);
      return;
    }
  }
  if (events.isEmpty) yield (events: const [], partial: false);
});

/// Reuse the shared Watch index. A matching name is never evidence that
/// two broadcasts are the same event.
final watchGroupIdsProvider = Provider.autoDispose<AsyncValue<Set<String>>>(
  (ref) => ref
      .watch(_watchEvents)
      .whenData(
        (data) => {
          for (final event in data.events)
            if (event.id.startsWith('group/'))
              event.id.substring('group/'.length),
        },
      ),
);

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
    final result = ref.watch(_watchEvents);
    final artwork =
        ref.watch(_watchArtwork).valueOrNull ?? const <String, Uri>{};
    final controller = useTextEditingController();
    final searchFocus = useFocusNode(debugLabel: 'watch-search');
    final query = useState('');
    final language = useState('all');
    final filterReset = useState(0);
    final openId = useState<String?>(null);
    final events = result.valueOrNull?.events ?? const <_WatchEvent>[];
    final languages = <String, String>{
      'all': 'All languages',
      for (final event in events)
        for (final choice in event.languages.values) choice.code: choice.label,
    };
    final options =
        languages.entries.skip(1).toList()
          ..sort((a, b) => a.value.compareTo(b.value));
    final filtered = <_WatchEvent>[];
    for (final event in events) {
      final matchesEvent = event.title.toLowerCase().contains(query.value);
      final videos =
          event.videos
              .where(
                (video) =>
                    (language.value == 'all' ||
                        video.language.code == language.value) &&
                    (matchesEvent ||
                        video.title.toLowerCase().contains(query.value)),
              )
              .toList();
      if (videos.isNotEmpty) {
        filtered.add(_WatchEvent(event.id, event.title, videos));
      }
    }
    void clearFilters() {
      controller.clear();
      query.value = '';
      language.value = 'all';
      filterReset.value++;
    }

    // The app's search field and a language select on the toolbar row, the
    // count at its end.
    Widget toolbar(BuildContext context) => LayoutBuilder(
      builder: (context, bounds) {
        // The wide row needs 524 px (search, language and their gaps).
        final narrow = bounds.maxWidth < 540;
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
        final languageSelect = Semantics(
          container: true,
          label: 'Language',
          child: FTheme(
            data: sitePageControlsTheme,
            child: FSelect<String>.rich(
              key: ValueKey(filterReset.value),
              initialValue: language.value,
              enabled: options.isNotEmpty,
              format: (code) => languages[code] ?? 'All languages',
              popoverConstraints: FPortalConstraints(
                maxWidth: math.min(bounds.maxWidth, 260),
                maxHeight: 280,
              ),
              children: [
                const FSelectItem(value: 'all', title: Text('All languages')),
                for (final option in options)
                  FSelectItem(value: option.key, title: Text(option.value)),
              ],
              onChange: (value) => language.value = value ?? 'all',
            ),
          ),
        );
        final count = Text(
          '${filtered.length} ${filtered.length == 1 ? 'event' : 'events'}'
          '${query.value.isNotEmpty || language.value != 'all' ? ' matching your filters' : ''}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: kWhiteColor70,
          ),
        );
        if (narrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PageGrid.space2,
            children: [
              search,
              Row(
                spacing: PageGrid.space3,
                children: [
                  Expanded(child: languageSelect),
                  if (result.hasValue) Flexible(child: count),
                ],
              ),
            ],
          );
        }
        return Row(
          spacing: PageGrid.space2,
          children: [
            SizedBox(width: 300, child: search),
            SizedBox(width: 200, child: languageSelect),
            const Spacer(),
            if (result.hasValue)
              Flexible(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: count,
                ),
              ),
          ],
        );
      },
    );

    return SitePageFrame(
      title: 'Watch',
      subtitle: kWatchPage.description,
      tabs: tabs,
      toolbar: toolbar,
      scroll: scroll,
      searchFocus: searchFocus,
      searchTooltip: 'Search events or channels',
      revealLabel: 'Show Watch filters',
      body: LayoutBuilder(
        builder: (context, bounds) {
          final twoColumns = bounds.maxWidth >= 760;
          const gap = 14.0;
          final cardWidth =
              twoColumns ? (bounds.maxWidth - gap) / 2 : bounds.maxWidth;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (result.valueOrNull?.partial ?? false)
                const Padding(
                  padding: EdgeInsets.only(bottom: PageGrid.space3),
                  child: Text(
                    'Some event videos could not be loaded. Try again shortly.',
                    style: kSiteBodyStyle,
                  ),
                ),
              if (result.hasError)
                SiteWatchUnavailable(
                  message: 'Event videos are temporarily unavailable.',
                  detail:
                      'We couldn’t read the library. Please try again shortly.',
                  onRetry: () => ref.invalidate(_watchEvents),
                  onOpenWebsite: onOpenWebsite,
                )
              else if (result.isLoading)
                const Text(
                  'Loading event videos…\nThe library is being refreshed.',
                  style: kSiteBodyStyle,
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
                        style: kSiteBodyStyle,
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
                      else
                        const Text(
                          'Try another event, channel or language.',
                          style: kSiteBodyStyle,
                        ),
                      if (events.isNotEmpty)
                        sitePagePill(
                          label: 'Clear filters',
                          icon: FIcons.x,
                          onPress: clearFilters,
                        ),
                    ],
                  ),
                )
              else
                Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final event in filtered)
                      SizedBox(
                        key: ValueKey(event.id),
                        width:
                            openId.value == event.id
                                ? bounds.maxWidth
                                : cardWidth,
                        child: _WatchCard(
                          event: event,
                          artwork:
                              artwork[event.title] ??
                              artwork[event.title.split(' · ').first],
                          expanded: openId.value == event.id,
                          onToggle:
                              () =>
                                  openId.value =
                                      openId.value == event.id
                                          ? null
                                          : event.id,
                          onLink: onLink,
                        ),
                      ),
                  ],
                ),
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
    required this.artwork,
    required this.expanded,
    required this.onToggle,
    required this.onLink,
  });

  final _WatchEvent event;
  final Uri? artwork;
  final bool expanded;
  final VoidCallback onToggle;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) {
    final languages =
        event.languages.values.map((language) => language.label).toList()
          ..sort();
    final count = event.videos.length;
    final dated = event.datedVideos;
    final undated = count - dated;
    final sessions = [
      if (dated > 0) '$dated dated ${dated == 1 ? 'session' : 'sessions'}',
      if (dated > 0 && undated > 0)
        '$undated ${undated == 1 ? 'video' : 'videos'} without a session date',
      if (dated == 0) 'Session dates not recorded',
    ].join(' · ');
    final summary =
        '$count ${count == 1 ? 'video' : 'videos'}  ·  '
        '${languages.length > 3 ? '${languages.length} languages' : languages.join(', ')}';
    // Home's event card chrome: the card surface on a quiet edge, the
    // accent edge while its videos are open.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: kBlack2Color,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        border: Border.all(
          color:
              expanded
                  ? kPrimaryColor.withValues(alpha: .45)
                  : kEventCardEdgeColor,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: expanded,
            child: DesktopKeyboardAction(
              onPress: onToggle,
              label: 'Browse commentary for ${event.title}',
              focusRingRadius: 12,
              child: LayoutBuilder(
                builder:
                    (context, bounds) => Container(
                      constraints: const BoxConstraints(minHeight: 90),
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        spacing: 14,
                        children: [
                          _Poster(
                            image: artwork ?? event.videos.first.thumbnail,
                            width: bounds.maxWidth < 600 ? 92 : 128,
                            fallback: Text(
                              event.title.characters.first,
                              style: const TextStyle(
                                color: kPrimaryColor,
                                fontSize: 25,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 3,
                              children: [
                                Text(
                                  event.title,
                                  style: const TextStyle(
                                    color: kWhiteColor,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    height: 1.25,
                                  ),
                                ),
                                Text(
                                  summary,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: kWhiteColor70,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  sessions,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: kWhiteColor70,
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
                              color: expanded ? kPrimaryColor : kWhiteColor70,
                            ),
                          ),
                        ],
                      ),
                    ),
              ),
            ),
          ),
          if (expanded) _WatchDetails(event: event, onLink: onLink),
        ],
      ),
    );
  }
}

class _WatchDetails extends HookWidget {
  const _WatchDetails({required this.event, required this.onLink});

  final _WatchEvent event;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) {
    final picked = useState<String?>(null);
    final eligible = event.videos;
    final video =
        eligible.where((video) => video.path == picked.value).firstOrNull ??
        eligible.first;
    final sessions = <DateTime?, List<_WatchVideo>>{};
    for (final item in eligible) {
      final time = item.session;
      final date = time == null ? null : _dateOnly(time);
      sessions.putIfAbsent(date, () => []).add(item);
    }
    final sessionItems = sessions.values.firstWhere(
      (items) => items.contains(video),
    );
    final sameLanguage = sessionItems.where(
      (item) => item.language.code == video.language.code,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: kDividerColor)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(
            video.session == null
                ? 'Session date not recorded'
                : DateFormat.yMMMMEEEEd().format(video.session!),
            style: const TextStyle(color: kWhiteColor70, fontSize: 12),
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
              items: {for (final item in sameLanguage) item.title: item.path},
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
                  child: _Poster(
                    image: video.thumbnail,
                    width: frameWidth,
                    fallback: const SizedBox.shrink(),
                    overlay: const Icon(
                      FIcons.circlePlay,
                      size: 58,
                      color: kWhiteColor,
                    ),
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
            Text(description, style: kSiteBodyStyle),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              DesktopDialogButton(
                label: 'Watch with boards',
                onPress: () => onLink(video.path),
              ),
              if (video.source case final source?)
                DesktopDialogButton(
                  label: 'Open on ${source.provider.displayName}',
                  icon: FIcons.arrowUpRight,
                  onPress: () => onLink(source.url),
                ),
            ],
          ),
          if (sessions.length > 1)
            FSelect<String>(
              key: ValueKey(sessionItems.first.path),
              label: const Text('Other sessions'),
              initialValue: sessionItems.first.path,
              items: {
                for (final MapEntry(key: date, value: items)
                    in sessions.entries)
                  date == null
                          ? 'Session date not recorded'
                          : DateFormat.yMMMMd().format(date):
                      items.first.path,
              },
              onChange: (value) => picked.value = value,
            ),
        ],
      ),
    );
  }
}

DateTime _dateOnly(DateTime time) => DateTime(time.year, time.month, time.day);

class _Poster extends StatelessWidget {
  const _Poster({
    required this.image,
    required this.width,
    required this.fallback,
    this.overlay,
  });

  final Uri? image;
  final double width;
  final Widget fallback;
  final Widget? overlay;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: width * 9 / 16,
    child: Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        border: Border.all(color: kDividerColor),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [kBlack3Color, kBlack2Color],
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (image case final uri?)
            Positioned.fill(
              child: Image.network(
                uri.toString(),
                fit: BoxFit.cover,
                webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                errorBuilder: (_, _, _) => Center(child: fallback),
              ),
            )
          else
            fallback,
          if (overlay case final widget?) widget,
        ],
      ),
    ),
  );
}

({BroadcastVideoProvider provider, String url})? _watchProviderLink(
  Object? value,
) {
  final uri = value is String ? Uri.tryParse(value) : null;
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort) {
    return null;
  }
  final segments = uri.pathSegments;
  return switch (uri.host) {
    'www.youtube.com'
        when segments.length == 2 &&
            segments.first == 'embed' &&
            RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(segments.last) =>
      (
        provider: BroadcastVideoProvider.youtube,
        url:
            Uri.https('www.youtube.com', '/watch', {
              'v': segments.last,
            }).toString(),
      ),
    'player.twitch.tv'
        when RegExp(
          r'^[A-Za-z0-9_]{1,25}$',
        ).hasMatch(uri.queryParameters['channel'] ?? '') =>
      (
        provider: BroadcastVideoProvider.twitch,
        url:
            Uri.https(
              'www.twitch.tv',
              '/${uri.queryParameters['channel']}',
            ).toString(),
      ),
    'player.kick.com'
        when segments.length == 1 &&
            RegExp(r'^[A-Za-z0-9_-]{1,50}$').hasMatch(segments.single) =>
      (
        provider: BroadcastVideoProvider.kick,
        url: Uri.https('kick.com', '/${segments.single}').toString(),
      ),
    _ => null,
  };
}
