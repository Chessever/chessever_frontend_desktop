// Ported from the phone app's `providers/local_game_videos_provider.dart`
// (chessever-frontend stable). A video the reader adds to a game is on the
// game on this device at once, in the phone's storage shape and key rules,
// so a video added on the phone plays here and the other way round where
// device storage is shared. The phone's helpers take a GamesTourModel; the
// desktop board carries the same facts on its tab args, so the key and
// lookup helpers here take those facts directly.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/services/game_video_source.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// A video the reader added to a game: a YouTube video or live stream, or a
/// Twitch or Kick channel's live stream. It is on the game on this device at
/// once, exactly like every other video there. A YouTube video on a game
/// ChessEver provides ([desktopGameVideoSendsForReview]) is also sent to
/// ChessEver for review; once approved it is on the game for everyone
/// (ChessEver's review takes YouTube only). Everything else never leaves
/// the device.
@immutable
class LocalGameVideo {
  const LocalGameVideo({
    required this.videoId,
    required this.url,
    required this.authorName,
    required this.addedAt,
    this.unsent = false,
  });

  /// The video on its platform ([localVideoIdOf]): a YouTube video's id, or
  /// `twitch-<channel>` / `kick-<channel>`.
  final String videoId;

  /// The normalized watch URL, playback settings included.
  final String url;

  /// The channel's name: as YouTube gives it (else "YouTube"), or a Twitch
  /// or Kick channel's own name.
  final String authorName;
  final DateTime addedAt;

  /// Still to be sent to ChessEver for review: the first send failed (no
  /// account yet, offline, a live game with no moves yet). The board sends
  /// it again, quietly, the next time the game is open.
  final bool unsent;

  LocalGameVideo copyWith({bool? unsent}) => LocalGameVideo(
    videoId: videoId,
    url: url,
    authorName: authorName,
    addedAt: addedAt,
    unsent: unsent ?? this.unsent,
  );

  /// Where the video plays: YouTube, Twitch or Kick.
  VideoPlatform get platform => VideoSource.parse(url).platform;

  /// Whether ChessEver's review takes this video: YouTube only.
  bool get reviewable => platform == VideoPlatform.youtube;

  /// The stream the board shows, in the shape the desktop broadcast panel
  /// reads. No language: like a Gamebase video with none, it reads as
  /// English.
  Map<String, dynamic> toStream() => {
    'id': '$_localIdPrefix$videoId',
    'kind': 'analysis',
    'provider': platform.name,
    'sourceId': videoId,
    'url': url,
    'label': authorName,
    'authorName': authorName,
    'publishedAt': addedAt.toUtc().toIso8601String(),
  };

  Map<String, dynamic> toJson() => {
    'url': url,
    'authorName': authorName,
    'addedAt': addedAt.toUtc().toIso8601String(),
    if (unsent) 'unsent': true,
  };

  static LocalGameVideo? tryParse(Object? json) {
    if (json is! Map) return null;
    final url = json['url'];
    final name = json['authorName'];
    final at = DateTime.tryParse('${json['addedAt']}');
    if (url is! String ||
        name is! String ||
        name.trim().isEmpty ||
        at == null) {
      return null;
    }
    try {
      final source = VideoSource.parse(url, strict: true);
      return LocalGameVideo(
        videoId: localVideoIdOf(source),
        url: source.url.toString(),
        authorName: name.trim(),
        addedAt: at,
        unsent: json['unsent'] == true,
      );
    } on FormatException {
      return null;
    }
  }
}

const _localIdPrefix = 'local-';

/// A video's id among the reader's added ones: a YouTube video's own id (as
/// every build before Twitch and Kick stored it), `twitch-<channel>` or
/// `kick-<channel>`.
String localVideoIdOf(VideoSource source) => switch (source.platform) {
  VideoPlatform.youtube => source.id,
  VideoPlatform.twitch ||
  VideoPlatform.kick => '${source.platform.name}-${source.id}',
};

/// Whether the stream [id] is a video the reader added on this device
/// ([LocalGameVideo.toStream]).
bool isLocalGameVideoId(String id) => id.startsWith(_localIdPrefix);

/// Extracts the stored [LocalGameVideo.videoId] from a local stream [id], or
/// null when [id] is not a reader-added local stream.
String? localGameVideoIdFromStreamId(String id) =>
    isLocalGameVideoId(id) ? id.substring(_localIdPrefix.length) : null;

/// Whether a board tab represents private study material (a collection,
/// Prep workspace, local PGN file, personal library/saved analysis, likes,
/// shared book, opening tree or Play game) whose locally attached videos
/// must stay on this device and never be sent to ChessEver as requests.
bool isPrivateDesktopVideoContext({
  required DesktopAccessContext? accessContext,
  required bool hasLibrarySaveOrigin,
  required bool hasLocalOpeningTree,
}) {
  if (hasLibrarySaveOrigin || hasLocalOpeningTree) return true;
  if (accessContext == null) return false;
  if (accessContext.isCollectionContent) return true;
  if (const {
    DesktopFeature.collection,
    DesktopFeature.prepare,
    DesktopFeature.localFiles,
    DesktopFeature.ownedDocument,
    DesktopFeature.likes,
    DesktopFeature.sharedBook,
    DesktopFeature.openingTree,
    DesktopFeature.play,
  }.contains(accessContext.feature)) {
    return true;
  }
  return const {
    DesktopDiscoveryOrigin.collection,
    DesktopDiscoveryOrigin.localFile,
    DesktopDiscoveryOrigin.ownedDocument,
    DesktopDiscoveryOrigin.likes,
    DesktopDiscoveryOrigin.sharedBook,
  }.contains(accessContext.origin);
}

/// Whether a video added to a game is also sent to ChessEver for review.
/// Only public games, which ChessEver itself provides: broadcasts and the
/// Gamebase / TWIC archive (event, home, explorer and player pages). Private
/// study games (collections, Prep downloads and trees, imported PGN, Library
/// databases, likes and saved copies, shared books, Play games, the board
/// editor, scratch lines) keep their videos persistently on this device and
/// never send requests to ChessEver ([desktopGameVideoRemoteLookup] keeps the
/// board's video lookup off them too).
bool desktopGameVideoSendsForReview({
  required bool isCollectionContent,
  required String gameId,
  required GameSource? source,
  bool isPrivateWorkspace = false,
  DesktopDiscoveryOrigin? accessOrigin,
}) {
  if (isCollectionContent || isPrivateWorkspace) return false;
  return switch (source) {
    GameSource.supabase => gameId.isNotEmpty,
    GameSource.gamebase || GameSource.twic => true,
    GameSource.openingExplorer ||
    GameSource.boardEditor ||
    GameSource.savedAnalysis ||
    GameSource.localAnalysis => false,
    null =>
      gameId.isNotEmpty &&
      (accessOrigin == DesktopDiscoveryOrigin.gamebase ||
          accessOrigin == DesktopDiscoveryOrigin.twic),
  };
}

/// What the board asks Gamebase for when it looks up a game's videos. A
/// ChessEver game is named by its id (and its PGN once finished, or for an
/// archive game). A private game (including collections and Prep) sends
/// nothing: no lookup at all, except a saved copy of a ChessEver game, which
/// asks by that game's public id only.
({String gameId, String? pgn}) desktopGameVideoRemoteLookup({
  required bool sendsForReview,
  required String gameId,
  required String? pgn,
  required bool finished,
  required GameSource? source,
  String? sourceGameId,
  bool isCollectionContent = false,
}) {
  if (sendsForReview) {
    return (
      gameId: gameId,
      pgn:
          finished || source != GameSource.supabase
              ? pgn
              : null,
    );
  }
  if (isCollectionContent) return (gameId: '', pgn: null);
  final savedId = sourceGameId?.trim() ?? '';
  if (source == GameSource.savedAnalysis && savedId.isNotEmpty) {
    return (gameId: savedId, pgn: null);
  }
  return (gameId: '', pgn: null);
}

/// Where a game's added videos are kept on the device. A ChessEver game:
/// its id. A private game: its players and its moves
/// ([privateGameVideoKey]), which hold when its list is rebuilt, its row
/// renumbered or it is opened again later, and which a reader's notes and
/// variations do not change. A game with no moves yet: its id. Mirrors the
/// phone's `localGameVideoKeyFor`.
String desktopLocalGameVideoKey({
  required bool sendsForReview,
  required String gameId,
  String? pgn,
}) {
  if (sendsForReview) return gameId;
  if (pgn != null) {
    final key = privateGameVideoKey(pgn);
    if (key != null) return key;
  }
  return gameId;
}

final _comment = RegExp(r'\{[^}]*\}|;[^\n]*');
final _nag = RegExp(r'\$\d+');
final _number = RegExp(r'^\d+\.+$|^\d+\.+');
final _result = RegExp(r'^(1-0|0-1|1/2-1/2|\*)$');
final _tag = RegExp(r'^\[(\w+)\s+"((?:[^"\\]|\\.)*)"\]\s*$', multiLine: true);

/// `pgn:<sha1>` of a game's players, start and main-line moves; null when
/// the PGN has no move.
@visibleForTesting
String? privateGameVideoKey(String pgn) {
  final tags = <String, String>{};
  for (final match in _tag.allMatches(pgn)) {
    tags.putIfAbsent(match.group(1)!, () => match.group(2)!.trim());
  }
  final body = pgn.replaceAll(_tag, '').replaceAll(_comment, ' ');
  // The main line: everything outside parentheses (variations nest).
  final main = StringBuffer();
  var depth = 0;
  for (final char in body.split('')) {
    if (char == '(') {
      depth++;
    } else if (char == ')') {
      if (depth > 0) depth--;
    } else if (depth == 0) {
      main.write(char);
    }
  }
  final moves = [
    for (final raw
        in main.toString().replaceAll(_nag, ' ').split(RegExp(r'\s+')))
      if (raw.isNotEmpty && !_result.hasMatch(raw))
        raw.replaceFirst(_number, ''),
  ].where((move) => move.isNotEmpty).toList();
  if (moves.isEmpty) return null;
  final identity = [
    tags['White'] ?? '',
    tags['Black'] ?? '',
    tags['FEN'] ?? '',
    moves.join(' '),
  ].join('\n');
  return 'pgn:${sha1.convert(utf8.encode(identity))}';
}

/// The reader's added videos by game ([desktopLocalGameVideoKey]), newest
/// first, kept in SharedPreferences.
class LocalGameVideosNotifier
    extends StateNotifier<Map<String, List<LocalGameVideo>>> {
  LocalGameVideosNotifier() : super(const {}) {
    _load();
  }

  static const storageKey = 'local_game_videos_v1';

  /// At most this many games keep added videos; the oldest go first.
  static const maxGames = 300;
  static const maxPerGame = 20;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null || !mounted) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final loaded = <String, List<LocalGameVideo>>{};
      for (final entry in decoded.entries) {
        if (entry.key is! String || entry.value is! List) continue;
        final videos = <LocalGameVideo>[];
        for (final item in entry.value as List) {
          final video = LocalGameVideo.tryParse(item);
          if (video != null) videos.add(video);
        }
        if (videos.isNotEmpty) loaded[entry.key as String] = videos;
      }
      // An add made before the file was read wins.
      if (mounted) state = {...loaded, ...state};
    } catch (_) {
      /* A broken file starts empty; adds still work. */
    }
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        storageKey,
        jsonEncode({
          for (final entry in state.entries)
            entry.key: [for (final video in entry.value) video.toJson()],
        }),
      );
    } catch (_) {
      /* Kept for this session; the next change tries again. */
    }
  }

  /// Adds [video] to [gameKey]; adding the same video again moves it first.
  Future<void> add(String gameKey, LocalGameVideo video) async {
    if (gameKey.isEmpty) return;
    final current = state[gameKey] ?? const <LocalGameVideo>[];
    final videos = [
      video,
      for (final other in current)
        if (other.videoId != video.videoId) other,
    ].take(maxPerGame).toList();
    final next = {...state}..remove(gameKey);
    next[gameKey] = videos;
    // Games most recently added to are last; trim from the front.
    while (next.length > maxGames) {
      next.remove(next.keys.first);
    }
    state = next;
    await _save();
  }

  /// Records whether [videoId] on [gameKey] still has to be sent.
  Future<void> setUnsent(String gameKey, String videoId, bool unsent) async {
    final current = state[gameKey];
    if (current == null) return;
    var changed = false;
    final videos = [
      for (final video in current)
        if (video.videoId == videoId && video.unsent != unsent)
          () {
            changed = true;
            return video.copyWith(unsent: unsent);
          }()
        else
          video,
    ];
    if (!changed) return;
    state = {...state, gameKey: videos};
    await _save();
  }

  /// Removes [videoId] from [gameKey] on this device.
  Future<void> remove(String gameKey, String videoId) async {
    final current = state[gameKey];
    if (current == null) return;
    final videos = [
      for (final video in current)
        if (video.videoId != videoId) video,
    ];
    if (videos.length == current.length) return;
    final next = {...state};
    if (videos.isEmpty) {
      next.remove(gameKey);
    } else {
      next[gameKey] = videos;
    }
    state = next;
    await _save();
  }
}

final localGameVideosProvider =
    StateNotifierProvider<
      LocalGameVideosNotifier,
      Map<String, List<LocalGameVideo>>
    >((ref) => LocalGameVideosNotifier());

/// Gamebase's videos for a game with the reader's added ones in. An added
/// video Gamebase also sends (theirs pending review, or approved) is shown
/// once, as the one added here, so it never changes under the reader.
List<Map<String, dynamic>> withLocalGameVideos(
  List<Map<String, dynamic>> remote,
  List<LocalGameVideo>? local,
) {
  if (local == null || local.isEmpty) return remote;
  final ids = {for (final video in local) video.videoId};
  String? idOf(Object? url) {
    if (url is! String) return null;
    try {
      return localVideoIdOf(VideoSource.parse(url));
    } on FormatException {
      return null;
    }
  }

  return [
    for (final video in local) video.toStream(),
    for (final stream in remote)
      if (!ids.contains(idOf(stream['url']))) stream,
  ];
}
