import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/utils/country_utils.dart';
import 'package:chessever/web/web_mount.dart';

enum CreatorMetric {
  average('Avg. audience', 116),
  total('Total audience', 116),
  youtube('YouTube', 100),
  twitch('Twitch', 100),
  rating('Classical', 92);

  const CreatorMetric(this.label, this.width);
  final String label;
  final double width;
}

typedef CreatorFilter = ({String language, String gender, bool all});

class CreatorRow {
  const CreatorRow({
    required this.name,
    required this.path,
    required this.title,
    required this.country,
    this.countryRanking,
    this.sharedNote,
    required this.metrics,
    required this.live,
    required this.accounts,
    this.sex,
    this.activityStatus,
    this.languages = const [],
  });

  final String name, path, title;
  final String? country;
  final SiteLink? countryRanking;
  final String? sharedNote;
  final Map<CreatorMetric, ({String label, num? value, String? description})>
  metrics;
  final List<SiteLink> live;
  final CreatorAccounts? accounts;

  /// What the filters read (`F`/`M`, `active`/`unknown`/`inactive`, the
  /// recorded commentary languages). Rows read from the website's page carry
  /// none: that page was already filtered.
  final String? sex, activityStatus;
  final List<String> languages;
}

class CreatorAccount {
  const CreatorAccount(this.link, {this.observed, this.shared, this.audience});

  final SiteLink link;
  final String? observed, shared, audience;
}

class CreatorAccounts {
  const CreatorAccounts(this.links, {this.languages, this.watch});

  final List<CreatorAccount> links;
  final String? languages;
  final SiteLink? watch;
}

class CreatorDirectoryData {
  const CreatorDirectoryData(this.rows, this.partial, {this.languages});

  final List<CreatorRow> rows;
  final bool partial;

  /// Every language of the whole directory, for the picker. Null when the
  /// rows came from the website's page, which does not list them.
  final List<String>? languages;
}

/// The rows [filter] shows, in the given order: the website's own rules
/// (`filterStreamers` in chessever-web-frontend), run here so a filter
/// change never waits for the network.
List<CreatorRow> filterCreators(List<CreatorRow> rows, CreatorFilter filter) {
  final sex = switch (filter.gender) {
    'women' => 'F',
    'men' => 'M',
    _ => null,
  };
  final language = filter.language == 'All languages' ? null : filter.language;
  return [
    for (final row in rows)
      if ((sex == null || row.sex == sex) &&
          (filter.all || row.activityStatus != 'inactive') &&
          (language == null || row.languages.contains(language)))
        row,
  ];
}

/// How long a directory stays in memory after its page closes, so going back
/// to Creators (or between its filters) shows the rows at once. The relay's
/// edge copy is refreshed every 30 s, so this is never far behind it.
const kCreatorDirectoryMemory = Duration(minutes: 10);

/// A kept directory older than this is read again (behind its rows) when its
/// page opens, so live marks stay current.
const kCreatorDirectoryRefresh = Duration(minutes: 1);

/// The clock [kCreatorDirectoryRefresh] is measured on; tests replace it.
@visibleForTesting
DateTime Function() creatorDirectoryClock = DateTime.now;

/// Keeps [ref]'s value for [kCreatorDirectoryMemory] after its last listener
/// leaves. A failed read is let go at once, so returning retries it.
Future<T> _kept<T>(Ref ref, Future<T> Function() read) async {
  final link = ref.keepAlive();
  Timer? release;
  DateTime? loadedAt;
  var disposed = false;
  ref.onCancel(() {
    release?.cancel();
    release = Timer(kCreatorDirectoryMemory, link.close);
  });
  ref.onResume(() {
    release?.cancel();
    final loaded = loadedAt;
    if (loaded != null &&
        creatorDirectoryClock().difference(loaded) > kCreatorDirectoryRefresh) {
      // Not during the listener's build.
      Timer.run(() {
        if (!disposed) ref.invalidateSelf();
      });
    }
  });
  ref.onDispose(() {
    disposed = true;
    release?.cancel();
  });
  try {
    final value = await read();
    loadedAt = creatorDirectoryClock();
    return value;
  } catch (_) {
    link.close();
    rethrow;
  }
}

/// Rows whose name holds [query], case-insensitive: the website's own search
/// (`filterStreamers`), run here so typing never waits for the network.
List<CreatorRow> searchCreators(List<CreatorRow> rows, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return rows;
  return [
    for (final row in rows)
      if (row.name.toLowerCase().contains(needle)) row,
  ];
}

/// Every creator, active or not, in one answer: the same list for every
/// filter, so the edge keeps one copy and changing a filter reads nothing.
final siteCreatorsCatalog = FutureProvider.autoDispose<CreatorDirectoryData>((
  ref,
) async {
  final client = http.Client();
  ref.onDispose(client.close);
  return _kept(ref, () => _readCreatorsJson(client));
});

/// The website's page for one filter: read only while the JSON cannot be.
final siteCreatorsPage = FutureProvider.autoDispose
    .family<CreatorDirectoryData, CreatorFilter>((ref, filter) async {
      final client = http.Client();
      ref.onDispose(client.close);
      return _kept(
        ref,
        () async => parseCreatorDirectory(await _readCreators(client, filter)),
      );
    });

/// The directory for one filter. Search is applied by the caller
/// ([searchCreators]), so a search reuses the list that is already loaded.
///
/// A loaded list answers every filter at once, and keeps answering while a
/// re-read runs or fails behind it. Only a list that never arrived (an older
/// relay, an outage of the website's JSON, a schema this build does not know)
/// falls back to the page the app read before.
final siteCreatorsData = Provider.autoDispose
    .family<AsyncValue<CreatorDirectoryData>, CreatorFilter>((ref, filter) {
      final catalog = ref.watch(siteCreatorsCatalog);
      if (catalog.valueOrNull case final all?) {
        final shown = AsyncData(
          CreatorDirectoryData(
            filterCreators(all.rows, filter),
            all.partial,
            languages: all.languages,
          ),
        );
        if (catalog.hasError) {
          return AsyncError<CreatorDirectoryData>(
            catalog.error!,
            catalog.stackTrace ?? StackTrace.empty,
          ).copyWithPrevious(shown);
        }
        return catalog.isLoading
            ? const AsyncLoading<CreatorDirectoryData>().copyWithPrevious(shown)
            : shown;
      }
      if (!catalog.hasError) return const AsyncLoading();
      return ref.watch(siteCreatorsPage(filter));
    });

/// The `.sr-directory` section of a website Creators page, as rows.
CreatorDirectoryData parseCreatorDirectory(Element directory) {
  final rows = [
    for (final entry in directory.querySelectorAll('.sr-row'))
      if (_creatorRow(entry) case final row?) row,
  ];
  if (rows.isEmpty && directory.querySelector('.wh-empty') == null) {
    throw const FormatException('Creator profiles are unavailable');
  }
  return CreatorDirectoryData(
    rows,
    directory
        .querySelectorAll('.wh-scope-note')
        .any((node) => node.text.contains('Some event coverage')),
  );
}

// The website lists one creator's accounts only when the creator opens the
// list, so a creator without them is read once by name.
final siteCreatorAccounts = FutureProvider.autoDispose.family<
  CreatorAccounts?,
  ({CreatorFilter filter, String name, String path})
>((ref, request) async {
  final client = http.Client();
  ref.onDispose(client.close);
  return _kept(ref, () async {
    final directory = await _readCreators(
      client,
      request.filter,
      query: request.name,
    );
    for (final entry in directory.querySelectorAll('.sr-row')) {
      if (entry.querySelector('a.sr-player')?.attributes['href'] ==
          request.path) {
        return _creatorAccounts(entry.parent?.querySelector('.sr-details'));
      }
    }
    return null;
  });
});

Uri _relayUri(String path) =>
    kIsWeb
        ? webOwnUrl(Uri.base, path, webMountPath)
        : SitePage.creators.webAppUri.resolve(path);

String _languageSlug(String language) =>
    language.toLowerCase().replaceAll(' ', '-');

/// The website's Creators JSON (`/api/watch/creators`, schema 1) through the
/// app's relay: every creator with its accounts, so opening one reads
/// nothing. web/index.html starts this exact read while Flutter loads
/// (`preloadCreators`); keep the two addresses the same.
Future<CreatorDirectoryData> _readCreatorsJson(http.Client client) async {
  final uri = _relayUri(
    '/_rankings/api/watch/creators',
  ).replace(queryParameters: {'activity': 'all'});
  final response = await client.get(uri).timeout(const Duration(seconds: 30));
  if (response.statusCode != 200) {
    throw StateError('Creators JSON request failed (${response.statusCode})');
  }
  return parseCreatorsJson(jsonDecode(utf8.decode(response.bodyBytes)));
}

const _platformLabels = {
  'youtube': 'YouTube',
  'twitch': 'Twitch',
  'kick': 'Kick',
  'instagram': 'Instagram',
  'x': 'X',
  'facebook': 'Facebook',
  'tiktok': 'TikTok',
};

const _metricTitles = {
  CreatorMetric.average:
      'Average recorded YouTube subscribers and Twitch followers',
  CreatorMetric.total: 'Recorded YouTube subscribers plus Twitch followers',
  CreatorMetric.youtube: 'YouTube subscribers',
  CreatorMetric.twitch: 'Twitch followers',
  CreatorMetric.rating: 'FIDE classical rating',
};

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// A count as the website shows it: `–` when unknown, compact (`70.75K`,
/// `5.37M`) when the source rounds it, else in full with commas (`1,298,384`).
String formatCreatorCount(num? value, {bool rounded = false}) {
  if (value == null) return '–';
  if (rounded) return _compact(value);
  final digits = value.round().abs().toString();
  final grouped = digits.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return value < 0 ? '-$grouped' : grouped;
}

// `Intl.NumberFormat('en-US', {notation: 'compact', maximumFractionDigits: 2})`.
String _compact(num value) {
  const units = ['', 'K', 'M', 'B', 'T'];
  final sign = value < 0 ? '-' : '';
  var magnitude = value.abs().toDouble();
  var unit = 0;
  while (magnitude >= 1000 && unit < units.length - 1) {
    magnitude /= 1000;
    unit++;
  }
  var hundredths = (magnitude * 100).round();
  if (hundredths >= 100000 && unit < units.length - 1) {
    // 999,999 rounds to 1000K; the website writes 1M.
    hundredths = 100;
    unit++;
  }
  final whole = hundredths ~/ 100;
  final fraction = (hundredths % 100).toString().padLeft(2, '0');
  final trimmed = fraction.replaceFirst(RegExp(r'0+$'), '');
  return '$sign$whole${trimmed.isEmpty ? '' : '.$trimmed'}${units[unit]}';
}

String? _observed(String? day) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(day ?? '');
  if (match == null) return null;
  final month = int.parse(match[2]!);
  if (month < 1 || month > 12) return null;
  return 'Observed ${_months[month - 1]} ${int.parse(match[3]!)}, ${match[1]}';
}

String _joinPlatforms(List<String> labels) => switch (labels.length) {
  1 => labels.single,
  2 => '${labels[0]} and ${labels[1]}',
  _ => '${labels.sublist(0, labels.length - 1).join(', ')}, and ${labels.last}',
};

T? _as<T>(Object? value) => value is T ? value : null;

/// The account name the website shows: the display name or handle (never a
/// raw YouTube channel id), else one read from the channel's address.
String _accountHandle(String provider, Map<String, dynamic> channel) {
  bool rawYouTubeId(String value) =>
      RegExp(r'^UC[A-Za-z0-9_-]{20,}$').hasMatch(value);
  for (final key in ['displayName', 'handle']) {
    final value = _as<String>(channel[key])?.trim();
    if (value != null &&
        value.isNotEmpty &&
        !(provider == 'youtube' && rawYouTubeId(value))) {
      return value;
    }
  }
  final label = _platformLabels[provider] ?? provider;
  final url = Uri.tryParse(_as<String>(channel['url']) ?? '');
  if (url == null) return '$label channel';
  final parts = [
    for (final part in url.pathSegments)
      if (part.isNotEmpty) part,
  ];
  final first = parts.firstOrNull ?? '';
  if (provider == 'youtube') {
    return first.startsWith('@') ? first : 'YouTube channel';
  }
  if (first.isNotEmpty &&
      !const {'channel', 'c', 'user', 'profile.php'}.contains(first)) {
    return first;
  }
  if (const {'channel', 'c', 'user'}.contains(first) && parts.length > 1) {
    return parts[1];
  }
  final id = url.queryParameters['id'];
  return id == null ? '$label channel' : 'profile $id';
}

/// One schema-1 Creators JSON answer as the rows the table shows. Every value
/// is checked as the page reader checks it; a row it cannot read is left out.
CreatorDirectoryData parseCreatorsJson(Object? json) {
  if (json is! Map<String, dynamic> || json['schema'] != 1) {
    throw const FormatException('Unknown Creators JSON');
  }
  final creators = json['creators'];
  if (creators is! List) {
    throw const FormatException('Creators JSON has no rows');
  }
  return CreatorDirectoryData(
    [
      for (final creator in creators)
        if (creator is Map<String, dynamic>)
          if (_jsonCreatorRow(creator) case final row?) row,
    ],
    json['partial'] == true,
    // An answer that names no languages keeps the picker's built-in list.
    languages: switch (_as<List>(json['languages'])) {
      final list? when list.isNotEmpty => [
        for (final language in list)
          if (language is Map && language['label'] is String)
            if ((language['label'] as String).trim() case final label
                when label.isNotEmpty)
              label,
      ],
      _ => null,
    },
  );
}

CreatorRow? _jsonCreatorRow(Map<String, dynamic> creator) {
  final name = _as<String>(creator['name'])?.trim() ?? '';
  final path = _as<String>(creator['path']);
  if (path == null || !_creatorPath.hasMatch(path) || name.isEmpty) return null;
  final title = _as<String>(creator['title']) ?? '';
  final audience = _as<Map<String, dynamic>>(creator['audience']) ?? const {};
  final platformCount = _as<num>(audience['platformCount']) ?? 0;
  final knownCount = _as<num>(audience['knownCount']) ?? 0;
  final channels = [
    for (final channel in _as<List>(creator['channels']) ?? const [])
      if (channel is Map<String, dynamic>)
        if (_platformLabels.containsKey(channel['provider'])) channel,
  ];

  ({num? value, bool rounded, String? observed}) figure(CreatorMetric metric) {
    switch (metric) {
      case CreatorMetric.average || CreatorMetric.total:
        return (
          value: _as<num>(
            audience[metric == CreatorMetric.average ? 'average' : 'total'],
          ),
          rounded: audience['rounded'] == true,
          observed: null,
        );
      case CreatorMetric.youtube || CreatorMetric.twitch:
        final platform =
            _as<Map<String, dynamic>>(creator[metric.name]) ?? const {};
        return (
          value: _as<num>(platform['count']),
          rounded: platform['rounded'] == true,
          observed: _as<String>(platform['observedOn']),
        );
      case CreatorMetric.rating:
        return (
          value: _as<num>(creator['rating']),
          rounded: false,
          observed: null,
        );
    }
  }

  final metrics =
      <CreatorMetric, ({String label, num? value, String? description})>{};
  for (final metric in CreatorMetric.values) {
    final (:value, :rounded, :observed) = figure(metric);
    final label = formatCreatorCount(value, rounded: rounded);
    final heading = _metricTitles[metric]!;
    metrics[metric] = (
      label: label,
      value: value,
      description:
          (metric == CreatorMetric.average || metric == CreatorMetric.total) &&
                  value == null &&
                  platformCount > knownCount
              ? '$heading unavailable: $knownCount of $platformCount recorded primary platforms have a count'
              : '$heading: $label${rounded ? ' (approximate)' : ''}'
                  '${observed != null ? ' · observed $observed' : ''}',
    );
  }

  final shared = [
    for (final channel in channels)
      if (channel['shared'] == true) channel,
  ];
  String? sharedNote;
  if (shared.isNotEmpty) {
    final providers =
        {
          for (final channel in shared) _platformLabels[channel['provider']]!,
        }.toList();
    final owners = {
      for (final channel in shared)
        for (final owner in _as<List>(channel['sharedWith']) ?? const [])
          if (owner is String && owner.trim().isNotEmpty) owner.trim(),
    };
    final label =
        'Shared ${_joinPlatforms(providers)} channel${providers.length == 1 ? '' : 's'}';
    sharedNote =
        owners.isEmpty
            ? '$label · audience belongs to the channel, not one owner'
            : '$label · also linked to ${owners.join(', ')}';
  }

  final federation = _as<Map<String, dynamic>>(creator['federation']);
  final code = _as<String>(federation?['code']);
  final iso = code == null ? null : CountryUtils.toIso2Code(code);
  final rankingPath = _as<String>(federation?['rankingPath']);
  final federationName = _as<String>(federation?['name']);
  final watchPath = _as<String>(creator['watchPath']);
  final languages = [
    for (final language in _as<List>(creator['languages']) ?? const [])
      if (language is String && language.trim().isNotEmpty) language.trim(),
  ];

  return CreatorRow(
    name: name,
    path: path,
    title: _title.hasMatch(title) ? title : '',
    country:
        iso != null && RegExp(r'^[A-Z]{2}$').hasMatch(iso) && iso != 'XX'
            ? iso
            : null,
    countryRanking:
        rankingPath != null &&
                rankingPath.startsWith('/rankings') &&
                federationName != null
            ? SiteLink(
              label: 'Browse $federationName players',
              href: rankingPath,
            )
            : null,
    sharedNote: sharedNote,
    metrics: metrics,
    live: [
      for (final channel in channels)
        if (_as<Map<String, dynamic>>(channel['live']) case final live?)
          if (_creatorChannel(_as<String>(live['url'])) case final href?)
            SiteLink(
              label:
                  'Watch $name live on ${_platformLabels[channel['provider']]}',
              href: href,
            ),
    ],
    accounts: CreatorAccounts(
      [
        for (final channel in channels)
          if (_creatorChannel(_as<String>(channel['url'])) case final href?)
            _jsonAccount(channel, href),
      ],
      languages: languages.isEmpty ? null : languages.join(', '),
      watch:
          watchPath != null && watchPath.startsWith('/watch/')
              ? SiteLink(label: 'Watch with boards', href: watchPath)
              : null,
    ),
    sex: _as<String>(creator['sex']),
    activityStatus: _as<String>(creator['activityStatus']),
    languages: languages,
  );
}

CreatorAccount _jsonAccount(Map<String, dynamic> channel, String href) {
  final provider = channel['provider'] as String;
  final platform = _platformLabels[provider]!;
  final count = _as<num>(channel['count']);
  final rounded = channel['rounded'] == true;
  final observedOn = _as<String>(channel['observedOn']);
  final shared = channel['shared'] == true;
  final unit = provider == 'youtube' ? 'subscribers' : 'followers';
  final owners = [
    for (final owner in _as<List>(channel['sharedWith']) ?? const [])
      if (owner is String && owner.trim().isNotEmpty) owner.trim(),
  ];
  final figure =
      count == null
          ? '$unit count unavailable'
          : '${rounded ? 'Approximate ' : ''}${formatCreatorCount(count, rounded: rounded)} $unit';
  return CreatorAccount(
    SiteLink(
      label: '$platform ${_accountHandle(provider, channel)}',
      href: href,
    ),
    observed: _observed(observedOn),
    shared:
        shared
            ? 'Shared channel${owners.isEmpty ? '' : ' · also linked to ${owners.join(', ')}'}'
            : null,
    audience:
        '$platform · $figure'
        '${observedOn != null ? ' · observed $observedOn' : ''}'
        '${shared ? ' · Shared channel' : ''}',
  );
}

Future<Element> _readCreators(
  http.Client client,
  CreatorFilter filter, {
  String? query,
}) async {
  final languagePath =
      filter.language == 'All languages'
          ? ''
          : '/language/${_languageSlug(filter.language)}';
  final uri = _relayUri('/_rankings/watch/creators$languagePath');
  final params = {
    if (filter.gender != 'all') 'gender': filter.gender,
    if (filter.all) 'activity': 'all',
    if (query != null && query.isNotEmpty) 'q': query,
  };
  final response = await client
      .get(params.isEmpty ? uri : uri.replace(queryParameters: params))
      .timeout(const Duration(seconds: 30));
  if (response.statusCode != 200) {
    throw StateError(
      'Creator directory request failed (${response.statusCode})',
    );
  }
  final directory = html
      .parse(utf8.decode(response.bodyBytes))
      .querySelector('.sr-directory');
  if (directory == null) {
    throw const FormatException('Creator directory is unavailable');
  }
  return directory;
}

final _creatorPath = RegExp(r'^/player/[a-zA-Z0-9%_-]+/[0-9]+(?:-reused)?$');
final _countryFlag = RegExp(r'flagcdn\.com/([a-z]{2})(?:-[a-z]+)?\.svg');
final _title = RegExp(r'^(?:GM|IM|FM|CM|WGM|WIM|WFM|WCM)$');

CreatorRow? _creatorRow(Element entry) {
  final profile = entry.querySelector('a.sr-player');
  final path = profile?.attributes['href'];
  final name = profile?.attributes['title']?.trim() ?? '';
  if (path == null || !_creatorPath.hasMatch(path) || name.isEmpty) return null;
  final title = profile?.querySelector('span > span')?.text.trim() ?? '';
  final flag = entry.querySelector('[role="img"]')?.attributes['style'] ?? '';
  final countryRanking = entry.querySelector('a.sr-country-link');
  final metrics =
      <CreatorMetric, ({String label, num? value, String? description})>{};
  for (final metric in CreatorMetric.values) {
    final cell = entry.querySelector('[data-metric="${metric.name}"]');
    metrics[metric] = (
      label: cell?.text.trim() ?? '–',
      value: num.tryParse(cell?.attributes['data-sort-value'] ?? ''),
      description: cell?.attributes['title'],
    );
  }
  return CreatorRow(
    name: name,
    path: path,
    title: _title.hasMatch(title) ? title : '',
    country: _countryFlag.firstMatch(flag)?.group(1)?.toUpperCase(),
    countryRanking: _creatorSiteLink(countryRanking, '/rankings'),
    sharedNote: _creatorText(entry.querySelector('.sr-shared-tooltip')),
    metrics: metrics,
    live: [
      for (final channel in entry.querySelectorAll('a.sr-live-channel'))
        if (_creatorChannel(channel.attributes['href']) case final href?)
          SiteLink(
            label: channel.attributes['aria-label'] ?? 'Watch live',
            href: href,
          ),
    ],
    accounts: _creatorAccounts(entry.parent?.querySelector('.sr-details')),
  );
}

CreatorAccounts? _creatorAccounts(Element? details) {
  if (details == null) return null;
  final facts = <String, Element>{
    for (final label in details.querySelectorAll('.sr-facts dt'))
      if (label.nextElementSibling case final value?)
        if (value.localName == 'dd') label.text.trim(): value,
  };
  return CreatorAccounts(
    [
      for (final account in details.querySelectorAll('.sr-accounts li'))
        if (account.querySelector('.sr-account-link a') case final anchor?)
          if (_creatorChannel(anchor.attributes['href']) case final href?)
            CreatorAccount(
              SiteLink(
                label: anchor.attributes['aria-label'] ?? anchor.text.trim(),
                href: href,
              ),
              observed: _creatorText(
                account.querySelector('.sr-account-observed'),
              ),
              shared: _creatorText(account.querySelector('.sr-account-shared')),
              audience: anchor.attributes['title'],
            ),
    ],
    languages: _creatorText(facts['Commentary languages']),
    watch: _creatorSiteLink(facts['Watch']?.querySelector('a'), '/watch/'),
  );
}

String? _creatorText(Element? element) {
  final text = element?.text.trim();
  return text == null || text.isEmpty ? null : text;
}

SiteLink? _creatorSiteLink(Element? anchor, String pathPrefix) {
  final href = anchor?.attributes['href'];
  final uri = href == null ? null : Uri.tryParse(href);
  final label = anchor?.attributes['title'] ?? _creatorText(anchor);
  if (uri == null ||
      uri.hasScheme ||
      uri.hasAuthority ||
      !uri.path.startsWith(pathPrefix) ||
      label == null) {
    return null;
  }
  return SiteLink(label: label, href: href!);
}

String? _creatorChannel(String? value) {
  final uri = value == null ? null : Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort) {
    return null;
  }
  const hosts = {
    'youtube.com',
    'youtu.be',
    'twitch.tv',
    'kick.com',
    'instagram.com',
    'tiktok.com',
    'x.com',
    'twitter.com',
    'facebook.com',
    'lichess.org',
    'chess.com',
    'bilibili.com',
  };
  final host = uri.host.replaceFirst(RegExp(r'^www\.'), '');
  return hosts.contains(host) ? uri.toString() : null;
}
