import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_blocks.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/web_mount.dart';

bool hasPublicSiteDirectory(SitePage page) => switch (page) {
  SitePage.watch ||
  SitePage.creators ||
  SitePage.chesscomEvents ||
  SitePage.learn => true,
  _ => false,
};

class _DirectoryRow {
  const _DirectoryRow(
    this.title,
    this.summary,
    this.links, {
    this.details = const [],
    this.detailsLabel = 'Reported awards',
    this.category,
  });

  final String title;
  final String summary;
  final List<SiteLink> links;
  final List<String> details;
  final String detailsLabel;
  final String? category;
}

final _directoryProvider = StreamProvider.autoDispose
    .family<List<_DirectoryRow>, SitePage>((ref, page) async* {
      switch (page) {
        case SitePage.chesscomEvents:
          yield await _loadChesscomEvents();
        case SitePage.learn:
          yield await _loadLearnGuides();
        case SitePage.watch:
        case SitePage.creators:
          final client = http.Client();
          ref.onDispose(client.close);
          if (page == SitePage.watch) {
            yield* _loadWatch(client);
          } else {
            yield await _loadCreators(client);
          }
        default:
          yield const [];
      }
    });

Future<http.Response> _read(http.Client client, Uri uri) async {
  final response = await client.get(uri).timeout(const Duration(seconds: 30));
  if (response.statusCode != 200) {
    throw StateError('Directory request failed (${response.statusCode})');
  }
  return response;
}

Future<List<_DirectoryRow>> _loadCreators(http.Client client) async {
  const path = '/_rankings/watch/creators';
  final uri =
      kIsWeb
          ? webOwnUrl(Uri.base, path, webMountPath)
          : SitePage.creators.webAppUri.resolve(path);
  final response = await _read(client, uri);
  final directory = html.parse(utf8.decode(response.bodyBytes));
  final rows = <_DirectoryRow>[];
  for (final row in directory.querySelectorAll('.sr-directory .sr-row')) {
    final profile = row.querySelector('a.sr-player');
    final path = profile?.attributes['href'];
    final name = profile?.attributes['title']?.trim() ?? '';
    if (path == null || !_creatorPath.hasMatch(path) || name.isEmpty) continue;
    String? metric(String key, String label) {
      final value = row.querySelector('[data-metric="$key"]')?.text.trim();
      if (value == null || value.isEmpty || value == '—') return null;
      return '$label $value';
    }

    rows.add(
      _DirectoryRow(
        name,
        [
          if (metric('youtube', 'YouTube') case final youtube?) youtube,
          if (metric('twitch', 'Twitch') case final twitch?) twitch,
          if (metric('rating', 'FIDE') case final fide?) fide,
        ].join('  ·  '),
        [
          SiteLink(label: 'View player profile', href: path),
          for (final channel in row.querySelectorAll('a.sr-live-channel'))
            if (_streamLink(channel.attributes['href']) case final href?)
              SiteLink(label: 'Watch live', href: href),
        ],
      ),
    );
  }
  if (rows.isEmpty &&
      directory.querySelector('.sr-directory .wh-empty') == null) {
    throw StateError('Creator profiles are unavailable');
  }
  return rows;
}

final _creatorPath = RegExp(r'^/player/[a-zA-Z0-9%_-]+/[0-9]+(?:-reused)?$');
final _watchPath = RegExp(
  r'^/watch/(group|tour|round)/([a-zA-Z0-9_-]{1,200})/[a-zA-Z0-9_-]{1,80}$',
);

String? _streamLink(Object? value) {
  final uri = value is String ? Uri.tryParse(value) : null;
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort) {
    return null;
  }
  return const {
        'www.youtube.com',
        'youtube.com',
        'youtu.be',
        'www.twitch.tv',
        'twitch.tv',
        'www.kick.com',
        'kick.com',
      }.contains(uri.host)
      ? uri.toString()
      : null;
}

class _WatchEvent {
  _WatchEvent(this.title);

  final String title;
  final languages = <String>{};
  final videos = <String, SiteLink>{};

  _DirectoryRow toRow() => _DirectoryRow(
    title,
    [
      '${videos.length} ${videos.length == 1 ? 'video' : 'videos'}',
      ...languages,
    ].join('  ·  '),
    [
      SiteLink(label: 'Watch with boards', href: videos.keys.first),
      ...videos.values,
    ],
  );
}

Stream<List<_DirectoryRow>> _loadWatch(http.Client client) async* {
  final base = broadcastApiDefaultBase(inBrowser: kIsWeb);
  final events = <String, _WatchEvent>{};
  var after = 0;
  for (var page = 0; page < 3; page++) {
    try {
      final response = await _read(
        client,
        base.replace(
          path: '${base.path}/api/broadcast/watch-index',
          queryParameters: {'after': '$after'},
        ),
      );
      final index = jsonDecode(utf8.decode(response.bodyBytes));
      if (index is! Map || index['entries'] is! List) {
        throw const FormatException('Invalid Watch index');
      }
      for (final entry in (index['entries'] as List).whereType<Map>()) {
        final path = entry['path'];
        final match = path is String ? _watchPath.firstMatch(path) : null;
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
        final event = events.putIfAbsent(
          '${match[1]}/${match[2]}',
          () => _WatchEvent(title),
        );
        if (video['inLanguage'] case final String language
            when language.isNotEmpty) {
          event.languages.add(language);
        }
        event.videos.putIfAbsent(
          match[0]!,
          () => SiteLink(
            label: name,
            href: _watchProviderLink(video['embedUrl']) ?? match[0]!,
          ),
        );
      }
      if (events.isNotEmpty) {
        yield [for (final event in events.values) event.toRow()];
      }
      final next = index['next'];
      if (next is! int || next <= after) break;
      after = next;
    } catch (_) {
      if (events.isEmpty) rethrow;
      // Keep the published videos available if a later index page times out.
      return;
    }
  }
  if (events.isEmpty) yield const [];
}

String? _watchProviderLink(Object? value) {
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
      Uri.https('www.youtube.com', '/watch', {'v': segments.last}).toString(),
    'player.twitch.tv'
        when RegExp(
          r'^[A-Za-z0-9_]{1,25}$',
        ).hasMatch(uri.queryParameters['channel'] ?? '') =>
      Uri.https(
        'www.twitch.tv',
        '/${uri.queryParameters['channel']}',
      ).toString(),
    'player.kick.com'
        when segments.length == 1 &&
            RegExp(r'^[A-Za-z0-9_-]{1,50}$').hasMatch(segments.single) =>
      Uri.https('kick.com', '/${segments.single}').toString(),
    _ => null,
  };
}

Future<List<_DirectoryRow>> _loadChesscomEvents() async {
  final data =
      jsonDecode(
            await rootBundle.loadString(
              'assets/site_pages/chesscom_events.json',
            ),
          )
          as Map<String, dynamic>;
  final editions =
      (data['editions'] as List).cast<Map<String, dynamic>>()
        ..sort((a, b) => (b['date'] as String).compareTo(a['date'] as String));
  return [
    for (final edition in editions)
      _DirectoryRow(
        edition['name'] as String,
        "${edition['date']}  ·  ${edition['series'].toString().replaceAll('-', ' ')}",
        [
          SiteLink(
            label: 'Sources and event details',
            href: '/events/chesscom/editions/${edition['id']}',
          ),
        ],
        details: [
          if (edition['coverageNote'] case final String note) note,
          for (final award
              in (edition['awards'] as List).cast<Map<String, dynamic>>())
            "${award['name']} · ${NumberFormat.simpleCurrency(name: award['currency'] as String, decimalDigits: 0).format(award['amount'])}",
        ],
        category: edition['series'].toString().replaceAll('-', ' '),
      ),
  ];
}

Future<List<_DirectoryRow>> _loadLearnGuides() async {
  final guides =
      (jsonDecode(
                await rootBundle.loadString(
                  'assets/site_pages/learn_guides.json',
                ),
              )
              as List)
          .cast<Map<String, dynamic>>();
  List<String> steps(List<dynamic> items) => [
    for (final (index, item) in items.indexed) '${index + 1}. $item',
  ];
  return [
    for (final guide in guides)
      _DirectoryRow(
        guide['title'] as String,
        guide['description'] as String,
        [SiteLink(label: 'Watch how it works', href: guide['video'] as String)],
        category: guide['category'] as String,
        detailsLabel: 'Written steps',
        details: [
          if (guide['stepGroups'] case final List groups)
            for (final group in groups.cast<Map<String, dynamic>>()) ...[
              group['title'] as String,
              ...steps(group['steps'] as List),
            ]
          else
            ...steps(guide['steps'] as List),
          if (guide['note'] case final String note) note,
        ],
      ),
  ];
}

class SitePublicDirectory extends HookConsumerWidget {
  const SitePublicDirectory({
    super.key,
    required this.page,
    required this.onLink,
    required this.onOpenWebsite,
  });

  final SitePage page;
  final SiteHrefHandler onLink;
  final VoidCallback onOpenWebsite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(_directoryProvider(page));
    final query = useState('');
    final category = useState<String?>(null);
    final limit = useState(20);
    return data.when(
      loading: () => const Text('Loading…', style: kSiteBodyStyle),
      error:
          (_, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              const Text(
                'This directory is temporarily unavailable.',
                style: kSiteBodyStyle,
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  DesktopDialogButton(
                    label: 'Retry',
                    onPress: () => ref.invalidate(_directoryProvider(page)),
                  ),
                  if (page == SitePage.watch || page == SitePage.creators)
                    DesktopDialogButton(
                      label: 'Open on chessever.com',
                      onPress: onOpenWebsite,
                    ),
                ],
              ),
            ],
          ),
      data: (rows) {
        final categories =
            rows.map((row) => row.category).whereType<String>().toSet();
        final filtered =
            rows
                .where(
                  (row) =>
                      (category.value == null ||
                          row.category == category.value) &&
                      '${row.title} ${row.summary}'.toLowerCase().contains(
                        query.value,
                      ),
                )
                .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 18,
          children: [
            if (page == SitePage.learn)
              Center(
                child: Image.asset(
                  'assets/site_pages/learn-hero.jpg',
                  width: 180,
                  cacheWidth: 480,
                  cacheHeight: 958,
                  semanticLabel:
                      'ChessEver app with Favorites, Countrymen, events, and game boards',
                ),
              ),
            FTheme(
              data: FThemes.zinc.dark,
              child: FTextField(
                hint: 'Search ${page.label}',
                onChange: (value) {
                  query.value = value.trim().toLowerCase();
                  limit.value = 20;
                },
              ),
            ),
            if (categories.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final choice in [null, ...categories])
                    DesktopDialogButton(
                      label: choice ?? 'All',
                      tone:
                          choice == category.value
                              ? DesktopDialogButtonTone.primary
                              : DesktopDialogButtonTone.secondary,
                      onPress: () {
                        category.value = choice;
                        limit.value = 20;
                      },
                    ),
                ],
              ),
            if (filtered.isEmpty)
              const Text('No results found.', style: kSiteBodyStyle),
            for (final row in filtered.take(limit.value))
              DecoratedBox(
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: kDividerColor)),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 5,
                    children: [
                      SiteHeadingText(text: row.title, level: 3),
                      if (row.summary.isNotEmpty)
                        Text(row.summary, style: kSiteBodyStyle),
                      SiteInlineLinks(
                        links: row.links,
                        resolve: page.websiteUri.resolve,
                        onLink: onLink,
                      ),
                      if (row.details.isNotEmpty)
                        SiteFaqItem(
                          faq: SiteFaq(row.detailsLabel, [
                            SiteSpan(row.details.join('\n')),
                          ]),
                          onLink: onLink,
                        ),
                    ],
                  ),
                ),
              ),
            if (filtered.length > limit.value)
              DesktopDialogButton(
                label: 'Show more',
                onPress: () => limit.value += 20,
              ),
          ],
        );
      },
    );
  }
}
