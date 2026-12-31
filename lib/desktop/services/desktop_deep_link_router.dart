import 'package:chessever/desktop/services/player_games_location.dart';
import 'friend_attribution.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/screens/library/utils/gamebase_pgn_builder.dart';
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_past_event_access.dart';
import 'package:chessever/desktop/desktop_app.dart'
    show desktopRootNavigatorKey;
import 'package:chessever/desktop/panes/library_pane.dart'
    show DatabaseWorkspaceArgs, openDatabaseWorkspaceTabForContainer;
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/services/desktop_build_identity.dart';
import 'package:chessever/utils/event_title.dart';
import 'package:chessever/web/web_mount.dart';
import 'package:chessever/desktop/services/likes/community_likes_link.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/active_team.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart'
    show openCollectionWorkspaceTabFromContainer;
import 'package:chessever/desktop/widgets/collections/collection_text.dart'
    show collectionKindLabel;
import 'package:chessever/desktop/widgets/desktop_team_standings_view.dart'
    show DesktopTeamStandingsMode, teamStandingsModeByTabIdProvider;
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/library/shared_book_dialogs.dart'
    show showSharedBookPreviewDialog;
import 'package:chessever/repository/gamebase/memorial_player_local_search.dart';
import 'package:chessever/repository/library/library_repository.dart';
import 'package:chessever/repository/library/models/library_folder.dart';
import 'package:chessever/repository/supabase/chess_player/chess_player_repository.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/standings/score_card_screen.dart'
    show
        scoreCardGamesContextProvider,
        scoreCardPlayerProfileDataSourceProvider;
import 'package:chessever/screens/standings/team_standing_model.dart';
import 'package:chessever/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart'
    show playerTourScreenProvider;
import 'package:chessever/screens/tour_detail/team_tour/team_tour_screen_provider.dart'
    show teamStandingsProvider;
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/services/analytics/analytics_service.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:dartchess/dartchess.dart';

@visibleForTesting
class DesktopBroadcastDeepLink {
  const DesktopBroadcastDeepLink({
    required this.id,
    this.slug,
    this.roundId,
    this.tabSegment,
  });

  /// Tail identifier from `/broadcast/<slug>/<id>`.
  ///
  /// For current share URLs this is usually a tours.id; legacy links may
  /// carry a group_broadcasts.id. The repository can resolve both shapes.
  /// Empty only for a round-only Lichess-shaped link, whose event is
  /// resolved from roundId instead.
  final String id;
  final String? slug;

  /// Round named by a `/round/<roundId>` segment (or a round-only
  /// Lichess-shaped path), preselected when the event opens.
  final String? roundId;

  /// Detail segment named by the tab query parameter, when the link
  /// carries a recognised one.
  final TournamentDetailSegment? tabSegment;

  /// Official pairings belong to a section. A player without any broadcast
  /// boards has no game from which to recover that section later.
  String? scoreCardTourId({
    required String? groupId,
    required String? selectedTourId,
  }) {
    final linked = id.trim();
    if (linked.isNotEmpty && linked != groupId) return linked;
    final selected = selectedTourId?.trim();
    return selected == null || selected.isEmpty ? null : selected;
  }
}

@visibleForTesting
class DesktopGameDeepLink {
  const DesktopGameDeepLink({
    required this.id,
    this.tour,
    this.round,
    this.fromGamebase = false,
    this.fromList = false,
    this.fen,
  });
  final bool fromGamebase;

  /// A row in a game list of an opening page, not a game somebody shared. The
  /// board admits it like a row in the app's own lists, paywall included.
  final bool fromList;

  /// Focused-move position from a pinned-game link (the fen query
  /// parameter), already validated. The board opens on that move when it
  /// is one of the game's positions, like the phone.
  final String? fen;

  /// Tail identifier from `/games/<id>`.
  ///
  /// Phone/web links commonly carry a Lichess short id, while some internal
  /// links can carry a Supabase UUID. The game repository resolves both.
  final String id;
  final String? tour;
  final String? round;
}

bool _isChesseverWebUri(Uri uri) {
  return (uri.scheme == 'https' || uri.scheme == 'http') &&
      (uri.host == 'chessever.com' ||
          uri.host == 'www.chessever.com' ||
          uri.host == 'app.chessever.com');
}

bool _isChesseverSchemeUri(Uri uri) {
  return uri.scheme == DesktopBuildIdentity.current.urlScheme ||
      uri.scheme == 'com.chessever.app';
}

String? _nonEmptyQueryValue(Uri uri, String key) {
  final value = uri.queryParameters[key]?.trim();
  return value == null || value.isEmpty ? null : value;
}

/// The focused-move position a pinned-game link carries (the fen query
/// parameter), normalised and validated the way browser navigation
/// validates it. Null when absent or not a real position; the board's
/// initialFen seek is itself a no-op for a FEN the game never reaches.
String? _deepLinkFen(Uri uri) {
  final raw =
      uri.queryParameters['fen']?.replaceAll(RegExp(r'[_+\s]+'), ' ').trim();
  if (raw == null || raw.isEmpty || raw.length > 200) return null;
  try {
    Chess.fromSetup(Setup.parseFen(raw), ignoreImpossibleCheck: true);
    return raw;
  } catch (_) {
    return null;
  }
}

final _shortIdSegment = RegExp(r'^[A-Za-z0-9]{8}$');

/// The game or round a Lichess-shaped broadcast path names, as the phone
/// and the web legacy redirect read it: five segments with two short ids
/// at the end are a game, four segments ending in a short id after a
/// round-like (or non-id) slug are a round. Null for every ChessEver
/// shape (player, team and round pages carry a literal segment instead).
({String? gameId, String? roundId})? _lichessShapedBroadcastTarget(
  List<String> segs,
) {
  final parts = [
    for (final s in segs)
      if (s.isNotEmpty) s,
  ];
  if (parts.isEmpty || parts.first != 'broadcast') return null;
  if (parts.length == 5 &&
      _shortIdSegment.hasMatch(parts[3]) &&
      _shortIdSegment.hasMatch(parts[4])) {
    return (gameId: parts[4], roundId: parts[3]);
  }
  if (parts.length == 4 &&
      _shortIdSegment.hasMatch(parts[3]) &&
      parts[2] != 'player' &&
      parts[2] != 'team' &&
      (RegExp('round', caseSensitive: false).hasMatch(parts[2]) ||
          !_shortIdSegment.hasMatch(parts[2]))) {
    return (gameId: null, roundId: parts[3]);
  }
  return null;
}

/// The detail segment a broadcast link names with its tab query
/// parameter. Standings answers to both spellings the senders use
/// (standings on the phone, players in this app's web addresses).
TournamentDetailSegment? _broadcastTabSegment(String? raw) {
  final value = raw?.trim().toLowerCase();
  if (value == null || value.isEmpty) return null;
  if (value == 'standings' || value == 'players') {
    return TournamentDetailSegment.standings;
  }
  for (final segment in TournamentDetailSegment.values) {
    if (segment.name == value) return segment;
  }
  return null;
}

@visibleForTesting
DesktopGameDeepLink? parseDesktopGameDeepLink(Uri uri) {
  // chessever.com/webapp/<path> is the web app at app.chessever.com/<path>.
  uri = normalizeChesseverComWebAppUri(uri);
  final isChesseverWeb = _isChesseverWebUri(uri);
  final isChesseverScheme = _isChesseverSchemeUri(uri);

  if (!isChesseverWeb && !isChesseverScheme) return null;

  if (isChesseverWeb) {
    if (uri.pathSegments.length < 2 || uri.pathSegments.first != 'games') {
      return null;
    }
    return DesktopGameDeepLink(
      id: uri.pathSegments[1],
      fromGamebase: uri.queryParameters['src'] == 'gamebase',
      fromList: uri.queryParameters['from'] == 'openings',
      tour: _nonEmptyQueryValue(uri, 'tour'),
      round: _nonEmptyQueryValue(uri, 'round'),
      fen: _deepLinkFen(uri),
    );
  }

  if (uri.host != 'games' || uri.pathSegments.isEmpty) return null;
  return DesktopGameDeepLink(
    id: uri.pathSegments.first,
    fromGamebase: uri.queryParameters['src'] == 'gamebase',
    fromList: uri.queryParameters['from'] == 'openings',
    tour: _nonEmptyQueryValue(uri, 'tour'),
    round: _nonEmptyQueryValue(uri, 'round'),
    fen: _deepLinkFen(uri),
  );
}

@visibleForTesting
DesktopBroadcastDeepLink? parseDesktopBroadcastDeepLink(Uri uri) {
  // chessever.com/webapp/<path> is the web app at app.chessever.com/<path>.
  uri = normalizeChesseverComWebAppUri(uri);
  final isChesseverWeb = _isChesseverWebUri(uri);
  final isChesseverScheme = _isChesseverSchemeUri(uri);

  if (!isChesseverWeb && !isChesseverScheme) return null;

  if (isChesseverWeb) {
    if (uri.pathSegments.isEmpty || uri.pathSegments.first != 'broadcast') {
      return null;
    }
    if (uri.pathSegments.length >= 3) {
      return DesktopBroadcastDeepLink(
        slug: uri.pathSegments[1],
        id: uri.pathSegments[2],
      );
    }
    if (uri.pathSegments.length == 2) {
      return DesktopBroadcastDeepLink(id: uri.pathSegments[1]);
    }
    return null;
  }

  if (uri.host != 'broadcast') return null;
  if (uri.pathSegments.length >= 2) {
    return DesktopBroadcastDeepLink(
      slug: uri.pathSegments[0],
      id: uri.pathSegments[1],
    );
  }
  if (uri.pathSegments.length == 1) {
    return DesktopBroadcastDeepLink(id: uri.pathSegments[0]);
  }
  return null;
}

/// Destinations an incoming link can open, in mobile dispatch priority:
/// game, book, folder, collection, player scorecard, team scorecard,
/// broadcast, player profile.
enum DesktopIncomingLinkTarget {
  inbox,

  /// The community Likes ranking (`/app/likes/<period>?date=&view=`), as the
  /// phone shares it.
  likes,
  game,
  book,
  folder,
  collection,
  playerScoreCard,
  teamScoreCard,
  broadcast,
  playerProfile,
}

/// One parsed incoming link. Only the fields of [target] are meaningful.
@immutable
class DesktopIncomingLink {
  const DesktopIncomingLink._(
    this.target, {
    this.game,
    this.broadcast,
    this.shareToken,
    this.folderId,
    this.collectionSlug,
    this.fideId,
    this.teamName,
    this.profileId,
    this.profileSection,
    this.likes,
  });

  final DesktopIncomingLinkTarget target;

  /// The ranking a Likes link names.
  final CommunityLikesLink? likes;
  final DesktopGameDeepLink? game;
  final DesktopBroadcastDeepLink? broadcast;
  final String? shareToken;
  final String? folderId;

  /// A published collection's slug (`/collections/<slug>`), percent-decoded.
  final String? collectionSlug;
  final int? fideId;

  /// Already percent-decoded (`Uri.pathSegments` decodes).
  final String? teamName;

  /// Player identity: always the LAST path segment, so both
  /// `/player/<fideId>` and the SEO form `/player/<name-slug>/<identity>`
  /// resolve to the same identity.
  final String? profileId;
  final PlayerProfileSection? profileSection;
}

String? _trimmedOrNull(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// Parses every link shape the desktop app routes, following the phone's
/// parser and dispatch priority exactly.
DesktopIncomingLink? parseDesktopIncomingLink(Uri uri) {
  // chessever.com/webapp/<path> is the web app at app.chessever.com/<path>.
  uri = normalizeChesseverComWebAppUri(uri);
  final isWeb = _isChesseverWebUri(uri);
  final isScheme = _isChesseverSchemeUri(uri);
  if (!isWeb && !isScheme) return null;

  if (uri.userInfo.isEmpty &&
      ((isWeb &&
              const [
                '/inbox',
                '/inbox/',
                '/app/inbox',
                '/app/inbox/',
              ].contains(uri.path)) ||
          (isScheme &&
              uri.host == 'inbox' &&
              (uri.path.isEmpty || uri.path == '/')))) {
    return const DesktopIncomingLink._(DesktopIncomingLinkTarget.inbox);
  }

  final likes = parseCommunityLikesLink(uri, isWeb: isWeb);
  if (likes != null) {
    return DesktopIncomingLink._(DesktopIncomingLinkTarget.likes, likes: likes);
  }

  // A Lichess-shaped broadcast path is a game link wearing a broadcast
  // path (rebranded PGN Site headers travel this way); the phone routes
  // it to the game before every broadcast shape.
  final lichess =
      isWeb ? _lichessShapedBroadcastTarget(uri.pathSegments) : null;
  if (lichess?.gameId != null) {
    return DesktopIncomingLink._(
      DesktopIncomingLinkTarget.game,
      game: DesktopGameDeepLink(id: lichess!.gameId!, fen: _deepLinkFen(uri)),
    );
  }

  final segs = uri.pathSegments;
  String? shareToken;
  String? folderId;
  String? collectionSlug;
  String? broadcastId;
  String? broadcastSlug;
  String? broadcastRoundId;
  int? fideId;
  String? teamName;
  String? profileId;
  PlayerProfileSection? profileSection;
  final identityPattern = RegExp(
    r'^(?:\d+(?:(?:-\d+)|-reused)?|memorial-[0-9a-f]{16})$',
  );
  String profileIdentity(List<String> path) {
    // The phone's rule: the first identity-looking segment wins, an
    // accidental -NN suffix on a FIDE id is dropped, and the segment
    // after the identity is the view (unknown views open About).
    final start = path.isNotEmpty && path.first == 'player' ? 1 : 0;
    for (var i = start; i < path.length; i++) {
      final segment = path[i].trim();
      if (!identityPattern.hasMatch(segment)) continue;
      if (i + 1 < path.length) {
        profileSection = switch (path[i + 1].trim()) {
          'games' => PlayerProfileSection.games,
          'events' => PlayerProfileSection.events,
          'news' => PlayerProfileSection.news,
          'overview' => PlayerProfileSection.overview,
          _ => PlayerProfileSection.about,
        };
      }
      // Only the historical slug refers to Karakas. The number was reassigned.
      if (segment == '704660' && i > 0 && path[i - 1] == 'eva-karakas') {
        return '704660-reused';
      }
      if (segment.startsWith('memorial-') || segment.endsWith('-reused')) {
        return segment;
      }
      return RegExp(r'^(\d+)').firstMatch(segment)!.group(1)!;
    }
    // Desktop fallback for bundled memorial route ids that are plain
    // slugs: the last segment, with the historical view-suffix handling.
    final suffix = path.last;
    if (path.length >= 3 &&
        const [
          'about',
          'overview',
          'games',
          'events',
          'news',
        ].contains(suffix)) {
      profileSection = switch (suffix) {
        'games' => PlayerProfileSection.games,
        'events' => PlayerProfileSection.events,
        'news' => PlayerProfileSection.news,
        'overview' => PlayerProfileSection.overview,
        _ => PlayerProfileSection.about,
      };
      return path[path.length - 2];
    }
    return suffix;
  }

  if (isWeb) {
    if (segs.length >= 2 && segs[0] == 'books') shareToken = segs[1];
    if (segs.length >= 2 && (segs[0] == 'databases' || segs[0] == 'folders')) {
      folderId = segs[1];
    }
    if (segs.length >= 2 && segs[0] == 'collections') {
      collectionSlug = _trimmedOrNull(segs[1]);
    }
    if (segs.isNotEmpty && segs[0] == 'broadcast' && lichess == null) {
      if (segs.length >= 3) {
        broadcastSlug = segs[1];
        broadcastId = segs[2];
      } else if (segs.length == 2) {
        broadcastId = segs[1];
      }
      if (segs.length >= 5 && segs[3] == 'player') {
        fideId = int.tryParse(segs[4]);
      } else if (segs.length >= 5 && segs[3] == 'team') {
        teamName = _trimmedOrNull(segs[4]);
      } else if (segs.length >= 5 && segs[3] == 'round') {
        broadcastRoundId = _trimmedOrNull(segs[4]);
      }
    }
    if (segs.length >= 2 && segs[0] == 'player') {
      profileId = _trimmedOrNull(profileIdentity(segs));
    }
  } else {
    if (uri.host == 'player' && segs.isNotEmpty) {
      profileId = _trimmedOrNull(profileIdentity(['player', ...segs]));
    }
    if (uri.host == 'books' && segs.isNotEmpty) shareToken = segs[0];
    if ((uri.host == 'databases' || uri.host == 'folders') && segs.isNotEmpty) {
      folderId = segs[0];
    }
    if (uri.host == 'collections' && segs.isNotEmpty) {
      collectionSlug = _trimmedOrNull(segs[0]);
    }
    if (uri.host == 'broadcast' && segs.isNotEmpty) {
      final playerIdx = segs.indexOf('player');
      final teamIdx = segs.indexOf('team');
      final roundIdx = segs.indexOf('round');
      if (playerIdx > 0) {
        broadcastId = segs[playerIdx - 1];
        if (playerIdx >= 2) broadcastSlug = segs[playerIdx - 2];
        if (playerIdx + 1 < segs.length) {
          fideId = int.tryParse(segs[playerIdx + 1]);
        }
      } else if (teamIdx > 0) {
        broadcastId = segs[teamIdx - 1];
        if (teamIdx >= 2) broadcastSlug = segs[teamIdx - 2];
        if (teamIdx + 1 < segs.length) {
          teamName = _trimmedOrNull(segs[teamIdx + 1]);
        }
      } else if (roundIdx > 0) {
        broadcastId = segs[roundIdx - 1];
        if (roundIdx >= 2) broadcastSlug = segs[roundIdx - 2];
        if (roundIdx + 1 < segs.length) {
          broadcastRoundId = _trimmedOrNull(segs[roundIdx + 1]);
        }
      } else {
        broadcastId = segs.last;
        if (segs.length >= 2) broadcastSlug = segs[segs.length - 2];
      }
    }
  }

  final game = parseDesktopGameDeepLink(uri);
  if (game != null && game.id.isNotEmpty) {
    return DesktopIncomingLink._(DesktopIncomingLinkTarget.game, game: game);
  }
  if (shareToken != null && shareToken.isNotEmpty) {
    return DesktopIncomingLink._(
      DesktopIncomingLinkTarget.book,
      shareToken: shareToken,
    );
  }
  if (folderId != null && folderId.isNotEmpty) {
    return DesktopIncomingLink._(
      DesktopIncomingLinkTarget.folder,
      folderId: folderId,
    );
  }
  if (collectionSlug != null) {
    return DesktopIncomingLink._(
      DesktopIncomingLinkTarget.collection,
      collectionSlug: collectionSlug,
    );
  }
  final tabSegment = _broadcastTabSegment(uri.queryParameters['tab']);
  final lichessRoundId = lichess?.roundId;
  final broadcast =
      broadcastId != null && broadcastId.isNotEmpty
          ? DesktopBroadcastDeepLink(
            id: broadcastId,
            slug: _trimmedOrNull(broadcastSlug),
            roundId: broadcastRoundId,
            tabSegment: tabSegment,
          )
          : lichessRoundId != null
          ? DesktopBroadcastDeepLink(
            id: '',
            roundId: lichessRoundId,
            tabSegment: tabSegment,
          )
          : null;
  if (broadcast != null && fideId != null) {
    return DesktopIncomingLink._(
      DesktopIncomingLinkTarget.playerScoreCard,
      broadcast: broadcast,
      fideId: fideId,
    );
  }
  if (broadcast != null && teamName != null) {
    return DesktopIncomingLink._(
      DesktopIncomingLinkTarget.teamScoreCard,
      broadcast: broadcast,
      teamName: teamName,
    );
  }
  if (broadcast != null) {
    return DesktopIncomingLink._(
      DesktopIncomingLinkTarget.broadcast,
      broadcast: broadcast,
    );
  }
  if (profileId != null) {
    return DesktopIncomingLink._(
      DesktopIncomingLinkTarget.playerProfile,
      profileId: profileId,
      profileSection: profileSection,
    );
  }
  return null;
}

List<Uri> desktopDeepLinkUrisFromArguments(Iterable<String> arguments) {
  final uris = <Uri>[];
  final seen = <String>{};
  for (final raw in arguments) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || desktopAttachmentLocation(uri) == null) {
      continue;
    }
    final key = uri.toString();
    if (seen.add(key)) uris.add(uri);
  }
  return uris;
}

/// True when [uri] is a web link the desktop app can open or hand off to the public site.
bool isDesktopRoutableWebDeepLink(Uri uri) {
  return _isChesseverWebUri(uri) && desktopAttachmentLocation(uri) != null;
}

const _linkFetchTimeout = Duration(seconds: 12);

/// Gamebase archive ids and canonical games-table ids are both UUIDs, so a
/// plain `/games/<uuid>` miss in one store is worth one lookup in the other
/// (the phone deep link's fallback, mirrored).
final _sharedGameUuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);
const _standingsTimeout = Duration(seconds: 20);

class DesktopDeepLinkRouter {
  DesktopDeepLinkRouter._();
  static final DesktopDeepLinkRouter instance = DesktopDeepLinkRouter._();

  Uri? _lastHandledUri;
  DateTime? _lastHandledAt;
  bool _routing = false;

  Future<bool> handle(
    Uri uri,
    ProviderContainer container, {
    bool browserNavigation = false,
    bool directEntry = false,
    void Function(String tabId)? onContentOpened,
  }) async {
    // Browser history is an explicit revisit, including a tab just closed.
    // Keep the native duplicate-delivery guard for app links and OS events.
    if (browserNavigation) {
      _lastHandledUri = null;
    }
    if (!browserNavigation && FriendAttribution.capture(uri)) {
      container.read(desktopTabsProvider.notifier).open(TabKind.userProfile);
      return true;
    }
    final link = parseDesktopIncomingLink(uri);
    if (link == null) {
      _trackDeepLink(
        'Desktop Deep Link Ignored',
        uri,
        properties: {'reason': 'unsupported_route'},
      );
      return false;
    }
    switch (link.target) {
      case DesktopIncomingLinkTarget.inbox:
        container.read(desktopTabsProvider.notifier).open(TabKind.inbox);
        return true;
      case DesktopIncomingLinkTarget.likes:
        openCommunityLikesLink(link.likes!, container);
        return true;
      case DesktopIncomingLinkTarget.game:
        return _handleGame(
          uri,
          link.game!,
          container,
          onContentOpened,
          directEntry: directEntry,
        );
      case DesktopIncomingLinkTarget.broadcast:
        return _handleBroadcast(
          uri,
          link.broadcast!,
          container,
          onContentOpened,
        );
      case DesktopIncomingLinkTarget.book:
        return _route(
          uri,
          'book',
          () => _openSharedBook(link.shareToken!, container),
        );
      case DesktopIncomingLinkTarget.folder:
        return _route(
          uri,
          'folder',
          () => _openFolder(link.folderId!, container),
        );
      case DesktopIncomingLinkTarget.collection:
        return _route(
          uri,
          'collection',
          () => _openCollection(link.collectionSlug!, container),
        );
      case DesktopIncomingLinkTarget.playerScoreCard:
        return _route(
          uri,
          'player_scorecard',
          () => _openPlayerScoreCard(link.broadcast!, link.fideId!, container),
        );
      case DesktopIncomingLinkTarget.teamScoreCard:
        return _route(
          uri,
          'team_scorecard',
          () => _openTeamScoreCard(link.broadcast!, link.teamName!, container),
        );
      case DesktopIncomingLinkTarget.playerProfile:
        return _route(uri, 'player_profile', () async {
          final miss = await _openPlayerProfile(link.profileId!, container);
          final id = container.read(desktopTabsProvider).activeId;
          if (miss == null && id != null && link.profileSection != null) {
            if (link.profileSection == PlayerProfileSection.games) {
              container
                  .read(playerGamesByTabProvider.notifier)
                  .update(
                    (tabs) => {...tabs, id: parsePlayerGamesLocation(uri)},
                  );
            }
            container
                .read(playerProfileSectionByTabIdProvider.notifier)
                .update((sections) => {...sections, id: link.profileSection!});
          }
          return miss;
        });
    }
  }

  /// Shared duplicate guard, analytics and failure reporting for the link
  /// targets added after game and broadcast. [open] returns a miss reason
  /// (the link landed somewhere sane but not on its target) or null.
  Future<bool> _route(
    Uri uri,
    String linkType,
    Future<String?> Function() open,
  ) async {
    if (_shouldIgnoreDuplicateOrBusy(uri)) {
      _trackDeepLink(
        'Desktop Deep Link Ignored',
        uri,
        properties: {'link_type': linkType, 'reason': 'duplicate_or_busy'},
      );
      return true;
    }
    _trackDeepLink(
      'Desktop Deep Link Opened',
      uri,
      properties: {'link_type': linkType},
    );
    _markRouting(uri);
    try {
      final missReason = await open();
      _trackDeepLink(
        missReason == null
            ? 'Desktop Deep Link Completed'
            : 'Desktop Deep Link Missed',
        uri,
        properties: {
          'link_type': linkType,
          if (missReason != null) 'reason': missReason,
        },
      );
      return true;
    } catch (e, stack) {
      if (kDebugMode) {
        debugPrint('[desktop deeplink] failed to open $uri: $e\n$stack');
      }
      _trackDeepLink(
        'Desktop Deep Link Failed',
        uri,
        properties: {'link_type': linkType},
      );
      _notify("Couldn't open that link.", error: true);
      return true;
    } finally {
      _routing = false;
    }
  }

  BuildContext? get _uiContext => desktopRootNavigatorKey.currentContext;

  void _notify(String message, {bool error = false}) {
    final context = _uiContext;
    if (context == null || !context.mounted) return;
    showDesktopToast(context, message, error: error);
  }

  Future<String?> _openSharedBook(
    String shareToken,
    ProviderContainer container,
  ) async {
    final context = _uiContext;
    if (context == null || !context.mounted) {
      throw StateError('No desktop window to show the shared book in');
    }
    // The preview handles a revoked or unknown token itself.
    unawaited(showSharedBookPreviewDialog(context, shareToken: shareToken));
    return null;
  }

  Future<String?> _openFolder(
    String folderId,
    ProviderContainer container,
  ) async {
    final repo = container.read(libraryRepositoryProvider);
    LibraryFolder? folder;
    try {
      folder = await repo.getFolder(folderId).timeout(_linkFetchTimeout);
    } catch (_) {
      folder = null;
    }
    // Not owned: a subscribed shared book is also reachable by id.
    if (folder == null) {
      try {
        final subscribed = await repo.getSubscribedBooks().timeout(
          _linkFetchTimeout,
        );
        for (final book in subscribed) {
          if (book.id == folderId) {
            folder = book;
            break;
          }
        }
      } catch (_) {
        folder = null;
      }
    }
    if (folder == null) {
      container.read(desktopTabsProvider.notifier).open(TabKind.library);
      _notify("That database isn't in your library.", error: true);
      return 'folder_not_found';
    }
    openDatabaseWorkspaceTabForContainer(
      container,
      DatabaseWorkspaceArgs.folder(
        folderId: folder.id,
        title: folder.name,
        isSubscribed: folder.isSubscribed,
      ),
    );
    return null;
  }

  /// Opens the collection in its own tab, as the catalog does (a locked
  /// Premium one opens on its About, with the unlock). One that is
  /// unpublished (or unreadable right now) lands on the catalog.
  Future<String?> _openCollection(
    String slug,
    ProviderContainer container,
  ) async {
    Collection? collection;
    try {
      collection = await container
          .read(collectionsReaderProvider)
          .fetchCollection(slug)
          .timeout(_linkFetchTimeout);
    } catch (_) {
      collection = null;
    }
    if (collection == null) {
      container.read(desktopTabsProvider.notifier).open(TabKind.collections);
      _notify("That collection isn't available.", error: true);
      return 'collection_not_found';
    }
    openCollectionWorkspaceTabFromContainer(
      container,
      slug: collection.slug,
      title: collection.title,
      subtitle: collectionKindLabel(collection.kind),
    );
    return null;
  }

  Future<String?> _openPlayerScoreCard(
    DesktopBroadcastDeepLink broadcastLink,
    int fideId,
    ProviderContainer container,
  ) async {
    final tabId = await _openBroadcast(
      broadcastLink,
      container,
      segment: TournamentDetailSegment.standings,
    );
    if (tabId == null) return 'access_denied';
    final player = await _awaitInStandings<PlayerStandingModel>(
      container,
      playerTourScreenProvider,
      (standing) => standing.fideId == fideId,
    );
    if (player == null) {
      _notify("Couldn't find that player in this event.", error: true);
      return 'player_not_in_standings';
    }
    container.read(scoreCardGamesContextProvider.notifier).state = null;
    container.read(scoreCardPlayerProfileDataSourceProvider.notifier).state =
        PlayerProfileDataSource.supabase;
    openPlayerScoreCardFromContainer(
      container,
      player,
      fromTournamentContext: true,
      tourId: broadcastLink.scoreCardTourId(
        groupId: container.read(selectedBroadcastModelProvider)?.id,
        selectedTourId:
            container
                .read(tourDetailScreenProvider)
                .valueOrNull
                ?.aboutTourModel
                .id,
      ),
    );
    return null;
  }

  Future<String?> _openTeamScoreCard(
    DesktopBroadcastDeepLink broadcastLink,
    String teamName,
    ProviderContainer container,
  ) async {
    final tabId = await _openBroadcast(
      broadcastLink,
      container,
      segment: TournamentDetailSegment.standings,
    );
    if (tabId == null) return 'access_denied';
    container.read(teamStandingsModeByTabIdProvider(tabId).notifier).state =
        DesktopTeamStandingsMode.teams;
    final target = teamName.trim().toLowerCase();
    final team = await _awaitInStandings<TeamStandingModel>(
      container,
      teamStandingsProvider,
      (standing) => standing.teamName.trim().toLowerCase() == target,
    );
    // Like the phone, open the score card even when standings have not
    // produced the team yet: it resolves to the full standing once they do.
    openTeamScoreCardFromContainer(
      container,
      TeamScoreCardTabArgs(
        teamName: team?.teamName ?? teamName,
        selectedBroadcast: container.read(selectedBroadcastModelProvider),
      ),
    );
    return team == null ? 'team_not_in_standings' : null;
  }

  Future<String?> _openPlayerProfile(
    String profileId,
    ProviderContainer container,
  ) async {
    final memorial = await findBundledMemorialPlayerByRouteId(profileId);
    if (memorial != null) {
      openPlayerProfileFromContainer(
        container,
        PlayerProfileArgs(
          playerName: memorial.name,
          fideId: int.tryParse(memorial.fideId ?? ''),
          title: memorial.title,
          federation: memorial.fed,
          rating:
              memorial.ratingClassical > 0 ? memorial.ratingClassical : null,
          gamebasePlayerId: memorial.gamebasePlayerId,
          memorialSourceIdentity: memorial.sourceIdentity,
          memorialRouteId: memorial.routeId,
        ),
      );
      return null;
    }

    final fideId = int.tryParse(profileId);
    final player =
        fideId == null || fideId <= 0
            ? null
            : await container
                .read(chessPlayerRepositoryProvider)
                .getPlayerByFideId(fideId)
                .timeout(_linkFetchTimeout);
    if (player == null || player.name.trim().isEmpty) {
      container.read(desktopTabsProvider.notifier).open(TabKind.players);
      _notify("Couldn't find that player.", error: true);
      return 'player_profile_not_found';
    }
    openPlayerProfileFromContainer(
      container,
      PlayerProfileArgs(
        playerName: player.name,
        fideId: player.fideid,
        title: player.title,
        federation: player.country,
        rating: player.rating,
      ),
    );
    return null;
  }

  /// Waits until [provider] emits non-empty standings, then returns the
  /// first row matching [matches], or null once loaded-but-absent or after
  /// [_standingsTimeout]. A one-shot read is unsafe: standings start empty
  /// while the event is still loading.
  Future<T?> _awaitInStandings<T>(
    ProviderContainer container,
    ProviderListenable<AsyncValue<List<T>>> provider,
    bool Function(T row) matches,
  ) async {
    final completer = Completer<T?>();
    void inspect(AsyncValue<List<T>> value) {
      if (completer.isCompleted) return;
      final rows = value.valueOrNull;
      if (rows == null || rows.isEmpty) return;
      for (final row in rows) {
        if (matches(row)) {
          completer.complete(row);
          return;
        }
      }
      completer.complete(null);
    }

    final subscription = container.listen<AsyncValue<List<T>>>(
      provider,
      (_, next) => inspect(next),
      fireImmediately: true,
    );
    final timer = Timer(_standingsTimeout, () {
      if (!completer.isCompleted) completer.complete(null);
    });
    try {
      return await completer.future;
    } finally {
      timer.cancel();
      subscription.close();
    }
  }

  Future<bool> _handleBroadcast(
    Uri uri,
    DesktopBroadcastDeepLink broadcast,
    ProviderContainer container,
    void Function(String tabId)? onOpened,
  ) async {
    if (_shouldIgnoreDuplicateOrBusy(uri)) {
      _trackDeepLink(
        'Desktop Deep Link Ignored',
        uri,
        properties: {'link_type': 'broadcast', 'reason': 'duplicate_or_busy'},
      );
      return true;
    }
    _trackDeepLink(
      'Desktop Deep Link Opened',
      uri,
      properties: {'link_type': 'broadcast'},
    );
    _markRouting(uri);

    try {
      final id = await _openBroadcast(
        broadcast,
        container,
        segment: broadcast.tabSegment ?? TournamentDetailSegment.games,
      );
      if (id != null) onOpened?.call(id);
      _trackDeepLink(
        'Desktop Deep Link Completed',
        uri,
        properties: {'link_type': 'broadcast'},
      );
      return true;
    } catch (e, stack) {
      if (kDebugMode) {
        debugPrint('[desktop deeplink] failed to open $uri: $e\n$stack');
      }
      _trackDeepLink(
        'Desktop Deep Link Failed',
        uri,
        properties: {'link_type': 'broadcast'},
      );
      // A failed lookup must say so, not leave the user on Home guessing.
      _notify("Couldn't open that event.", error: true);
      return true;
    } finally {
      _routing = false;
    }
  }

  Future<bool> _handleGame(
    Uri uri,
    DesktopGameDeepLink game,
    ProviderContainer container,
    void Function(String tabId)? onOpened, {
    required bool directEntry,
  }) async {
    if (_shouldIgnoreDuplicateOrBusy(uri)) {
      _trackDeepLink(
        'Desktop Deep Link Ignored',
        uri,
        properties: {'link_type': 'game', 'reason': 'duplicate_or_busy'},
      );
      return true;
    }
    _trackDeepLink(
      'Desktop Deep Link Opened',
      uri,
      properties: {'link_type': 'game'},
    );
    _markRouting(uri);

    try {
      final id = await _openGame(game, container, directEntry: directEntry);
      if (id != null && id.isNotEmpty) onOpened?.call(id);
      _trackDeepLink(
        'Desktop Deep Link Completed',
        uri,
        properties: {'link_type': 'game'},
      );
      return true;
    } catch (e, stack) {
      if (kDebugMode) {
        debugPrint('[desktop deeplink] failed to open $uri: $e\n$stack');
      }
      _trackDeepLink(
        'Desktop Deep Link Failed',
        uri,
        properties: {'link_type': 'game'},
      );
      // A failed lookup must say so, not leave the user on Home guessing.
      _notify("Couldn't open that game.", error: true);
      return true;
    } finally {
      _routing = false;
    }
  }

  bool _shouldIgnoreDuplicateOrBusy(Uri uri) {
    final now = DateTime.now();
    if (_lastHandledUri == uri &&
        _lastHandledAt != null &&
        now.difference(_lastHandledAt!) < const Duration(seconds: 2)) {
      return true;
    }
    return _routing;
  }

  void _markRouting(Uri uri) {
    _lastHandledUri = uri;
    _lastHandledAt = DateTime.now();
    _routing = true;
  }

  /// Resolves a round-only link to its event: round -> tour -> broadcast
  /// group, the same chain the phone walks for a roundId-only target.
  /// Null when any step misses.
  Future<String?> _resolveBroadcastIdFromRound(
    ProviderContainer container,
    String roundId,
  ) async {
    try {
      final round = await container
          .read(roundRepositoryProvider)
          .getRoundById(roundId)
          .timeout(_linkFetchTimeout);
      final tourId = round.tourId.trim();
      if (tourId.isEmpty) return null;
      final tours = await container
          .read(tourRepositoryProvider)
          .getToursByIds([tourId])
          .timeout(_linkFetchTimeout);
      if (tours.isEmpty) return null;
      final broadcastId = tours.first.groupBroadcastId?.trim();
      return broadcastId == null || broadcastId.isEmpty ? null : broadcastId;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _openBroadcast(
    DesktopBroadcastDeepLink link,
    ProviderContainer container, {
    TournamentDetailSegment segment = TournamentDetailSegment.games,
  }) async {
    var resolvedLink = link;
    if (resolvedLink.id.trim().isEmpty) {
      // Round-only link: its event is whatever tournament the round
      // belongs to.
      final roundId = resolvedLink.roundId?.trim() ?? '';
      final broadcastId =
          roundId.isEmpty
              ? null
              : await _resolveBroadcastIdFromRound(container, roundId);
      if (broadcastId == null) {
        throw Exception('No event found for that round.');
      }
      resolvedLink = DesktopBroadcastDeepLink(
        id: broadcastId,
        slug: resolvedLink.slug,
        roundId: resolvedLink.roundId,
        tabSegment: resolvedLink.tabSegment,
      );
    }
    final broadcast = await container
        .read(groupBroadcastRepositoryProvider)
        .getGroupBroadcastById(resolvedLink.id)
        .timeout(const Duration(seconds: 12));

    final linkedTour = await _sectionOfLink(
      container,
      linkId: resolvedLink.id,
      groupBroadcastId: broadcast.id,
    );

    final tournament = GroupEventCardModel.fromGroupBroadcast(
      broadcast,
      const <String>[],
    );
    final tabs = container.read(desktopTabsProvider.notifier);
    final tabId = tabs.open(
      TabKind.tournamentDetail,
      title: tournament.title,
      reuseExisting: false,
      focus: true,
    );

    container.read(tournamentByTabIdProvider.notifier).update((existing) {
      return <String, GroupEventCardModel>{...existing, tabId: tournament};
    });
    container
        .read(tournamentDetailSegmentByTabIdProvider(tabId).notifier)
        .state = segment;
    container.read(selectedBroadcastModelProvider.notifier).state = broadcast;
    // For this visit only: a link is not the reader's own pick.
    if (linkedTour != null) {
      container
          .read(tourDetailScreenProvider.notifier)
          .selectLinkedTour(linkedTour);
    }
    container.read(selectedTourModeProvider.notifier).state =
        segment == TournamentDetailSegment.standings
            ? TournamentDetailScreenMode.standings
            : TournamentDetailScreenMode.games;
    // A round named by the link opens preselected, the same sticky
    // selection browser navigation writes, so the tab's own address
    // (which carries the round) round-trips.
    final linkRoundId = resolvedLink.roundId?.trim();
    if (linkRoundId != null && linkRoundId.isNotEmpty) {
      container.read(userSelectedRoundProvider.notifier).state = (
        id: linkRoundId,
        userSelected: true,
      );
      container
          .read(desktopWebRoundByTabIdProvider.notifier)
          .update(
            (rounds) => {
              ...rounds,
              tabId: (eventId: broadcast.id, roundId: linkRoundId),
            },
          );
    }
    return tabId;
  }

  /// The section a link names, when it names one and not the event.
  Future<String?> _sectionOfLink(
    ProviderContainer container, {
    required String linkId,
    required String groupBroadcastId,
  }) async {
    try {
      final tours = await container
          .read(tourRepositoryProvider)
          .getToursByIds([linkId])
          .timeout(const Duration(seconds: 8));
      final tour = tours.firstOrNull;
      return tour?.groupBroadcastId == groupBroadcastId ? tour?.id : null;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[desktop deeplink] tour preselect skipped: $e');
      }
      return null;
    }
  }

  Future<String?> _openGame(
    DesktopGameDeepLink link,
    ProviderContainer container, {
    required bool directEntry,
  }) async {
    if (link.fromGamebase) {
      final gamebase = await _tryOpenGamebaseGame(
        link,
        container,
        directEntry: directEntry,
      );
      if (gamebase.tabId != null || gamebase.accessDenied) {
        return gamebase.tabId;
      }
      // A Gamebase miss is not final: a canonical broadcast UUID shared
      // with a src=gamebase tag (or whose Gamebase row has gone) may only
      // exist in the games table, so try that before telling the reader no.
      try {
        return await _openBroadcastGame(
          link,
          container,
          directEntry: directEntry,
        );
      } catch (_) {
        _notify("Couldn't find that game.", error: true);
        return null;
      }
    }
    try {
      return await _openBroadcastGame(
        link,
        container,
        directEntry: directEntry,
      );
    } catch (e) {
      // The mirror case: an archive UUID shared without its src tag (or
      // with the tag stripped) has no games-table row, but the Gamebase
      // API resolves the same UUID.
      if (!_sharedGameUuidPattern.hasMatch(link.id.trim())) rethrow;
      final gamebase = await _tryOpenGamebaseGame(
        link,
        container,
        directEntry: directEntry,
      );
      if (gamebase.tabId != null || gamebase.accessDenied) {
        return gamebase.tabId;
      }
      rethrow;
    }
  }

  /// Opens a src=gamebase link through the Gamebase API. A miss (no such
  /// archive game, or no notation for it) comes back as a null tabId with
  /// accessDenied false so the caller can fall back to the games table;
  /// a refused gate is final and never falls back.
  Future<({String? tabId, bool accessDenied})> _tryOpenGamebaseGame(
    DesktopGameDeepLink link,
    ProviderContainer container, {
    required bool directEntry,
  }) async {
    const access = DesktopAccessContext(
      feature: DesktopFeature.gamebase,
      action: DesktopAction.openContent,
      origin: DesktopDiscoveryOrigin.gamebase,
    );
    if (!directEntry &&
        !await requireDesktopAction(container, access, surface: 'game_link')) {
      return (tabId: null, accessDenied: true);
    }
    final game = await container
        .read(gamebaseRepositoryProvider)
        .getGameWithPgn(link.id)
        .timeout(_linkFetchTimeout);
    final pgn = game?.pgn?.trim();
    final notation =
        pgn == null || pgn.isEmpty ? buildPgnFromGamebaseData(game?.data) : pgn;
    if (game == null || notation == null || notation.isEmpty) {
      return (tabId: null, accessDenied: false);
    }
    final white = game.whiteName ?? 'White';
    final black = game.blackName ?? 'Black';
    final tabId = openBoardGameTabFromContainer(
      container,
      BoardTabGameArgs(
        gameId: game.id,
        pgn: notation,
        label: '$white vs $black',
        whiteName: white,
        blackName: black,
        whiteRating: game.whiteElo ?? 0,
        blackRating: game.blackElo ?? 0,
        whiteFideId: game.whiteFideId,
        blackFideId: game.blackFideId,
        archivePlayerIds: (
          white: game.whitePlayerId,
          black: game.blackPlayerId,
        ),
        tournamentTitle: game.event ?? '',
        accessContext: access,
        initialFen: link.fen,
      ),
      admission:
          directEntry
              ? link.fromList
                  ? DesktopBoardAdmission.pickedLink
                  : DesktopBoardAdmission.directLink
              : DesktopBoardAdmission.interactive,
    );
    return (tabId: tabId, accessDenied: false);
  }

  Future<String?> _openBroadcastGame(
    DesktopGameDeepLink link,
    ProviderContainer container, {
    required bool directEntry,
  }) async {
    final gameRow = await container
        .read(gameRepositoryProvider)
        .getGameByAnyId(link.id)
        .timeout(const Duration(seconds: 12));
    final game = GamesTourModel.fromGame(gameRow);
    final pgn = game.pgn?.trim() ?? '';
    final access = await resolveDesktopGameEventAccess(
      container,
      game: game,
      access: const DesktopAccessContext(
        feature: DesktopFeature.broadcast,
        action: DesktopAction.openContent,
        origin: DesktopDiscoveryOrigin.deepLink,
      ),
    );
    if (!directEntry &&
        !await requireDesktopAction(container, access, surface: 'game_link')) {
      return null;
    }

    final args = BoardTabGameArgs(
      gameId: game.gameId,
      pgn: pgn,
      label: '${game.whitePlayer.name} vs ${game.blackPlayer.name}',
      whiteName: game.whitePlayer.name,
      blackName: game.blackPlayer.name,
      whiteFederation: game.whitePlayer.federation,
      blackFederation: game.blackPlayer.federation,
      whiteTitle: game.whitePlayer.title,
      blackTitle: game.blackPlayer.title,
      whiteRating: game.whitePlayer.rating,
      blackRating: game.blackPlayer.rating,
      whiteFideId: game.whitePlayer.fideId,
      blackFideId: game.blackPlayer.fideId,
      fenSeed: game.fen,
      initialFen: link.fen,
      sourceGame: game.copyWith(pgn: pgn.isEmpty ? game.pgn : pgn),
      viewSource: ChessboardView.tour,
      tournamentTitle:
          gameEventTitle(game) ?? readableEventTitle(link.tour) ?? game.tourId,
      eventGames: [TournamentGameSummary.fromGamesTourModel(game)],
      // Round context for the rail, like a tournament open: the server
      // rail loads the round's games around this one instead of leaving
      // the board with a single-game rail.
      eventGamesKey:
          game.tourId.trim().isEmpty
              ? null
              : BoardTabEventGamesKey(
                tourId: game.tourId,
                selectedGameId: game.gameId,
                selectedRoundId: game.roundId,
                selectedBoardNumber: game.boardNr,
              ),
      gameListSelectedId: game.gameId,
      // Archived links retain their gate through restored tabs and rails.
      accessContext: access,
    );

    container.read(chessboardViewFromProviderNew.notifier).state =
        ChessboardView.tour;
    return openBoardGameTabFromContainer(
      container,
      args,
      admission:
          directEntry
              ? DesktopBoardAdmission.directLink
              : DesktopBoardAdmission.interactive,
      focus: true,
      reuseExisting: true,
      replaceActive: false,
    );
  }
}

void _trackDeepLink(
  String eventName,
  Uri uri, {
  Map<String, Object?> properties = const <String, Object?>{},
}) {
  AnalyticsService.instance.trackEventDetached(
    eventName,
    properties: {
      'scheme': uri.scheme,
      'host': uri.host,
      'path_segment_count': uri.pathSegments.length,
      ...properties,
    },
  );
}
