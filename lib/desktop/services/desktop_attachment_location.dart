import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:chessever/desktop/head_to_head/featured_matchups.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/services/chesscom_archive.dart';
import 'package:chessever/desktop/services/desktop_build_identity.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/state/prepare_location.dart';
import 'package:chessever/web/web_mount.dart';

final _shortIdSegment = RegExp(r'^[A-Za-z0-9]{8}$');

/// An attachment is either a workspace location or a page on the public site.
/// Mobile-only links keep their /app path so the website can offer the exact
/// destination on a phone. Stripping it produced dead pages such as /feed.
typedef DesktopAttachment = ({Uri location, bool website});

bool isDesktopAttachmentOrigin(Uri uri) {
  if (uri.userInfo.isNotEmpty) return false;
  if (uri.scheme == DesktopBuildIdentity.current.urlScheme ||
      uri.scheme == 'com.chessever.app') {
    return !uri.hasPort;
  }
  return uri.scheme == 'https' &&
      uri.port == 443 &&
      const {
        'chessever.com',
        'www.chessever.com',
        'app.chessever.com',
      }.contains(uri.host);
}

DesktopAttachment? desktopAttachmentLocation(Uri original) {
  // Uri decodes path segments and query values lazily; malformed UTF-8 in
  // a published link must not interrupt the next delivered URI.
  try {
    return _attachmentLocation(original);
  } on FormatException {
    return null;
  }
}

DesktopAttachment? _attachmentLocation(Uri original) {
  if (!isDesktopAttachmentOrigin(original)) return null;
  final uri = normalizeChesseverComWebAppUri(original);
  final schemeLink = uri.scheme != 'https';
  final segments = [
    if (schemeLink && uri.host.isNotEmpty) uri.host,
    ...uri.pathSegments,
  ];
  if (segments.lastOrNull == '') segments.removeLast();
  if (segments.any(
    (s) =>
        s.isEmpty ||
        s == '.' ||
        s == '..' ||
        s.contains(RegExp(r'[/\\\x00-\x1f\x7f]')),
  )) {
    return null;
  }
  final prefixed = segments.firstOrNull == 'app';
  final path = prefixed ? segments.sublist(1) : segments;
  final query = uri.queryParameters;
  final root = path.firstOrNull;
  final sub = path.elementAtOrNull(1);
  final page = path.join('/');
  Uri target(List<String> parts, Map<String, String> params) => Uri(
    scheme: 'https',
    host: 'chessever.com',
    pathSegments: parts,
    queryParameters: params.isEmpty ? null : params,
    fragment: uri.hasFragment ? uri.fragment : null,
  );
  DesktopAttachment local(String path, [Map<String, String>? params]) => (
    location: target(path.split('/'), params ?? query),
    website: false,
  );
  DesktopAttachment handoff([List<String>? parts]) => (
    location: target(parts ?? ['app', ...path], query),
    website: true,
  );

  if (parseRankingsLocation(uri.replace(pathSegments: ['', ...path])) != null) {
    return local(page);
  }

  // The opening pages are the website's own documents. An ECO code alone is
  // also the phone's Explorer link, which opens on a board here.
  if (!prefixed &&
      (root == 'openings' || root == 'opening') &&
      !(path.length == 2 && RegExp(r'^[A-E][0-9]{2}$').hasMatch(sub!))) {
    return handoff(['openings', ...path.skip(1)]);
  }

  // Public account and checkout pages stay on the website. The explicit
  // /app/profile attachment opens the signed-in workspace profile.
  if (!prefixed &&
      root == 'account' &&
      uri.host != 'app.chessever.com' &&
      !schemeLink) {
    // The store edition manages the membership in its own Settings.
    return !kIsWeb && isMacAppStore ? local('settings') : null;
  }
  // News and Reports are workspace tabs; the path keeps the article or the
  // report type for the navigator to select.
  if (root == 'news' || root == 'auxnews') {
    return local(page);
  }
  // The website's content pages (About, FAQ, legal, marketing) open in a
  // site-page tab.
  if (!prefixed && SitePage.ofPath('/$page') != null) {
    final storePage = !kIsWeb && isMacAppStore && isWebsitePurchasePage(uri);
    return SitePage.usesWebsite(uri) && !storePage
        ? handoff(path)
        : local(page);
  }
  if (root == 'reports') return local(['app', ...path].join('/'));
  if (root == 'repertoire') return local(['app', ...path].join('/'));
  if (page == 'home/my-space') return handoff(['app', 'my-space']);
  if (page == 'my-space/prep') return local('players');
  if (page == 'my-space/library') return local('databases');
  if (page == 'my-space/likes') return local('my-likes');
  if (page == 'favorites/events') return local('favorites/list');
  if (root == 'calendar') {
    if (!prefixed && (path.length == 1 || path.length == 3)) return local(page);
    return query.containsKey('date') ? handoff() : handoff(path);
  }
  if (page == 'home/discovery' || page == 'discovery') {
    return local('home');
  }
  if (const {'versus', 'head-to-head'}.contains(root)) {
    // A famous matchup keeps its own address.
    final matchup = featuredMatchupAt(uri)?.path ?? '/head-to-head';
    return local(matchup.substring(1));
  }
  if (const {'feed', 'my-space', 'streaks'}.contains(root)) {
    return handoff();
  }
  if (page == 'profile/account') {
    return handoff();
  }
  if (path.isEmpty || page == 'home' || page == 'home/today') {
    return local('home', query);
  }
  if (root == 'event' && !prefixed) return local(page);
  if (root == 'events' && sub == 'chesscom') {
    return parseChesscomArchivePath('/$page') == null
        ? handoff(path)
        : local(page);
  }
  if (root == 'events' &&
      !prefixed &&
      !(schemeLink && const {'current', 'past', 'upcoming'}.contains(sub))) {
    return local(page);
  }
  if (const {
    'events',
    'events/current',
    'events/past',
    'events/upcoming',
  }.contains(page)) {
    return local('events', {
      ...query,
      if (sub != null) 'filter': 'all',
      if (sub == 'past') 'status': 'past',
      if (sub == 'upcoming') 'status': 'upcoming',
    });
  }
  if (page == 'referrals/year-end') return local(page);
  if (page == 'board') return local('analysis');
  if (prefixed && (page == 'points' || page == 'referrals')) {
    return local('app/$page');
  }
  if (root == 'r' &&
      path.length == 2 &&
      RegExp(r'^[a-f0-9]{32}$').hasMatch(path.last)) {
    return local(page);
  }
  if (page == 'profile') return local('app/profile');
  if (page == 'prep' || page == 'my-prep') {
    return query.isEmpty || query['tab'] == 'profiles'
        ? local('players')
        : handoff();
  }
  // Settings is the phone's /app/settings[/<section>] on every host.
  if (root == 'settings' &&
      (path.length == 1 ||
          path.length == 2 &&
              const {
                'board',
                'engine',
                'botvinnik',
                'notifications',
                'customization',
              }.contains(sub))) {
    return local(
      path.length == 1 && query['section'] == 'board'
          ? 'app/settings/board'
          : 'app/$page',
      const {},
    );
  }
  if (page == 'favorites/players') return local('rankings');
  if (page == 'library/database' && query.isEmpty) {
    return local('databases/twic');
  }
  if (root == 'players' &&
      sub != null &&
      RegExp(r'^[1-9]\d{0,11}$').hasMatch(sub) &&
      (path.length == 2 ||
          path.length == 3 &&
              const {
                'about',
                'overview',
                'games',
                'events',
                'news',
              }.contains(path[2]))) {
    return (
      location: target(['player', sub, ...path.skip(2)], query),
      website: false,
    );
  }
  if (root == 'likes' &&
      (path.length == 1 ||
          path.length == 2 &&
              const {
                'about',
                'games',
                'players',
                'today',
                'week',
                'month',
                'year',
              }.contains(sub))) {
    return local('app/$page');
  }
  if (root == 'miniatures' &&
      (path.length == 1 ||
          path.length == 2 &&
              const {'about', 'games', 'players'}.contains(sub))) {
    return local('app/$page');
  }
  if (root == 'inbox' && path.length <= 2) return local('app/$page');

  if (parsePrepareLocation(uri.replace(pathSegments: path)) != null) {
    return local(page);
  }
  if (root == 'my-prep' && path.length == 2 && !query.containsKey('account')) {
    return local(page);
  }
  if (root == 'collection-authors' &&
      path.length == 2 &&
      RegExp(r'^(account|credit):[a-f0-9]{32}$').hasMatch(sub!)) {
    return local(page);
  }
  if (root == 'smart-events' &&
      path.length == 2 &&
      const {
        'super-gm',
        'gm',
        'im',
        'fm',
        'cm',
        'classical',
        'rapid',
        'blitz',
      }.contains(sub)) {
    return local(page);
  }

  // Broadcast pages the app has no screen for open on the website, as the
  // phone does: the editor and sign-in hubs, a hub page (a lone
  // kebab-case slug, where event ids are short ids or snake_case), and an
  // event's team list. Classifying them workspace would resolve a bogus
  // event id and fail where the web page itself would have opened. Hubs
  // and settings keep their workspace routes: desktopWebListKind parses
  // /broadcast/hubs and /broadcast/settings as tabs before any of this.
  if (root == 'broadcast' && sub != null) {
    if (const {'editor', 'signin'}.contains(sub)) {
      return handoff();
    }
    if (path.length == 2 && sub.contains('-')) return handoff();
    if (path.length == 3 && path[2] == 'teams') return handoff();
  }
  // Lichess-shaped broadcast paths are workspace links: five segments
  // with two short ids at the end name a game, four ending in a short id
  // after a round-like slug name a round. The router reads them.
  if (root == 'broadcast' &&
      ((path.length == 5 &&
              _shortIdSegment.hasMatch(path[3]) &&
              _shortIdSegment.hasMatch(path[4])) ||
          (path.length == 4 &&
              _shortIdSegment.hasMatch(path[3]) &&
              path[2] != 'player' &&
              path[2] != 'team' &&
              (RegExp('round', caseSensitive: false).hasMatch(path[2]) ||
                  !_shortIdSegment.hasMatch(path[2]))))) {
    return (location: target(path, query), website: false);
  }

  final workspace = switch (path) {
    [
      'account' ||
          'analysis' ||
          'botvinnik' ||
          'books' ||
          'broadcast' ||
          'broadcasts' ||
          'chess-players' ||
          'collections' ||
          'countrymen' ||
          'databases' ||
          'explorer' ||
          'favorites' ||
          'folders' ||
          'how-to-use' ||
          'learn' ||
          'library' ||
          'my-likes' ||
          'play' ||
          'players' ||
          'positions' ||
          'rankings' ||
          'search' ||
          'settings',
    ] =>
      true,
    ['favorites', 'games' || 'list'] => true,
    ['countrymen', 'events' || 'games' || 'rankings'] => true,
    [
      'books' ||
          'broadcast' ||
          'collections' ||
          'databases' ||
          'folders' ||
          'games' ||
          'openings' ||
          'player',
      _,
    ] =>
      true,
    ['broadcast', _, _] => true,
    ['broadcast', _, _, 'player' || 'team' || 'round', _] => true,
    ['player', _, _] ||
    [
      'player',
      _,
      _,
      'about' || 'games' || 'overview' || 'events' || 'news',
    ] => true,
    ['analysis', ...] => !prefixed,
    _ => false,
  };
  if (workspace) return (location: target(path, query), website: false);
  return prefixed ? handoff() : null;
}
