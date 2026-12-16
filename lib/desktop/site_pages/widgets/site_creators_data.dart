import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

import 'package:chessever/desktop/site_pages/site_page_model.dart';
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
  });

  final String name, path, title;
  final String? country;
  final SiteLink? countryRanking;
  final String? sharedNote;
  final Map<CreatorMetric, ({String label, num? value, String? description})>
  metrics;
  final List<SiteLink> live;
  final CreatorAccounts? accounts;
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
  const CreatorDirectoryData(this.rows, this.partial);

  final List<CreatorRow> rows;
  final bool partial;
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

/// The whole directory for one filter. Search is applied by the caller
/// ([searchCreators]), so a search reuses the list that is already loaded.
final siteCreatorsData = FutureProvider.autoDispose
    .family<CreatorDirectoryData, CreatorFilter>((ref, filter) async {
      final client = http.Client();
      ref.onDispose(client.close);
      return _kept(
        ref,
        () async => parseCreatorDirectory(await _readCreators(client, filter)),
      );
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

Future<Element> _readCreators(
  http.Client client,
  CreatorFilter filter, {
  String? query,
}) async {
  final languagePath =
      filter.language == 'All languages'
          ? ''
          : '/language/${filter.language.toLowerCase().replaceAll(' ', '-')}';
  final path = '/_rankings/watch/creators$languagePath';
  final uri =
      kIsWeb
          ? webOwnUrl(Uri.base, path, webMountPath)
          : SitePage.creators.webAppUri.resolve(path);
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
