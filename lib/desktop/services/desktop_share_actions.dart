import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import 'package:chessever/utils/event_title.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/widgets/board_share_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/utils/game_share_utils.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/library/utils/gamebase_pgn_builder.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/provider/tour_selection_logic.dart';

final _uuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);
final _lichessShortIdPattern = RegExp(r'^[A-Za-z0-9]{8}$');
final _namespacedCanonicalIdPattern = RegExp(
  r'^[A-Za-z0-9][A-Za-z0-9._-]*:[^\s/?#]+$',
);

/// ChessEver Direct fallback game id (`<8-char round id>-<base36 hash>`).
/// Stored in `games.id`, so it deep-links exactly like a UUID.
final _directGameIdPattern = RegExp(r'^[A-Za-z0-9]{8}-[A-Za-z0-9]+$');

/// Portable PGN tags for ChessEver's canonical public routes. Keeping them in
/// the PGN lets a copied or saved broadcast game retain links back to the app
/// without leaking the upstream broadcast provider's URLs.
const chessEverEventUrlPgnTag = 'ChessEverEventUrl';
const chessEverGameUrlPgnTag = 'ChessEverGameUrl';

/// Smart Event rows can originate from Gamebase while retaining the canonical
/// ChessEver game UUID. Those rows resolve through the same public game route
/// and Supabase PGN endpoint as a normal broadcast game, so their share link
/// keeps the plain UUID form (with tour/round context) instead of the
/// src=gamebase form buildGameShareUrl gives plain Gamebase rows. Every
/// other Gamebase/TWIC row (the player-profile Games tab reads TWIC) gets
/// its link from buildGameShareUrl: the Lichess id its PGN carries when it
/// has one, else its gamebase UUID tagged src=gamebase, which the deep
/// link resolves through the Gamebase API.
bool isDesktopCanonicalGamebaseGame(GamesTourModel game) {
  return game.source == GameSource.gamebase &&
      _uuidPattern.hasMatch(game.gameId.trim());
}

String? buildDesktopGameShareUrl({
  GamesTourModel? game,
  String? gameId,
  String? tourSlug,
  String? roundSlug,
  bool collectionContent = false,
}) {
  // A game read from a published collection is the author's work, read
  // inside that collection: a public game address would open it outside
  // the collection's copy rules, so it has none (CONTRACT §8).
  if (collectionContent) return null;
  // Canonical Smart Event rows keep the plain Supabase form below; asking
  // buildGameShareUrl first would tag their UUID src=gamebase and drop the
  // tour/round context.
  final canonicalGamebase =
      game != null && isDesktopCanonicalGamebaseGame(game);
  final modelUrl =
      canonicalGamebase || game == null ? null : buildGameShareUrl(game: game);
  if (modelUrl != null && modelUrl.trim().isNotEmpty) return modelUrl;
  if (game != null &&
      !canonicalGamebase &&
      game.source != GameSource.supabase &&
      game.source != GameSource.savedAnalysis) {
    return null;
  }

  final id = (gameId ?? game?.gameId)?.trim();
  if (id == null || !_isResolvableSharedGameId(id)) return null;

  final encodedId = Uri.encodeComponent(id);
  final uri = Uri.parse('https://chessever.com/games/$encodedId');
  final queryParams = <String, String>{};
  final tour = (tourSlug ?? game?.tourSlug)?.trim();
  final round = (roundSlug ?? game?.roundSlug)?.trim();
  if (tour != null && tour.isNotEmpty) queryParams['tour'] = tour;
  if (round != null && round.isNotEmpty) queryParams['round'] = round;

  return queryParams.isEmpty
      ? uri.toString()
      : uri.replace(queryParameters: queryParams).toString();
}

/// Adds canonical ChessEver links to an in-memory board PGN before it is
/// copied, saved, or shared. Only games whose public game route can resolve
/// receive the event route too; local and catalogue-only games remain
/// unmodified rather than gaining a dead event link.
void applyDesktopChessEverPgnLinks(
  Map<String, dynamic> headers, {
  GamesTourModel? game,
  String? gameId,
  bool collectionContent = false,
}) {
  final gameUrl = buildDesktopGameShareUrl(
    game: game,
    gameId: gameId,
    collectionContent: collectionContent,
  );
  if (gameUrl == null) return;

  headers[chessEverGameUrlPgnTag] = gameUrl;
  headers['ChessEverSourceUrl'] = gameUrl;

  final site = headers['Site']?.toString().trim() ?? '';
  if (_isWebUrl(site)) headers['Site'] = gameUrl;
  final source = headers['Source']?.toString().trim() ?? '';
  if (_isWebUrl(source)) headers['Source'] = gameUrl;

  final eventUrl = _desktopEventShareUrlForGame(game);
  if (eventUrl != null) headers[chessEverEventUrlPgnTag] = eventUrl;

  // These upstream-specific tags are redundant once the canonical links are
  // present and otherwise keep third-party URLs in copied/saved PGN files.
  for (final key in _upstreamPgnLinkTags) {
    headers.remove(key);
  }
}

const _upstreamPgnLinkTags = <String>{
  'BroadcastURL',
  'BroadcastUrl',
  'broadcastUrl',
  'GameURL',
  'GameUrl',
  'gameUrl',
  'LichessURL',
  'LichessUrl',
};

String? _desktopEventShareUrlForGame(GamesTourModel? game) {
  if (game == null || game.tourId.trim().isEmpty) return null;
  // Archive rows carry their event name/ECO as tour labels, not real tour
  // ids or slugs, so a broadcast link built from them would be a dead
  // address stamped into the PGN. Only broadcast-backed rows have one.
  if (game.source == GameSource.twic ||
      (game.source == GameSource.gamebase &&
          !isDesktopCanonicalGamebaseGame(game))) {
    return null;
  }
  final title =
      game.tourName?.trim().isNotEmpty == true
          ? game.tourName!.trim()
          : game.eventName?.trim().isNotEmpty == true
          ? game.eventName!.trim()
          : game.tourSlug?.trim().isNotEmpty == true
          ? game.tourSlug!.trim()
          : game.tourId;
  return buildDesktopEventShareUrl(
    id: game.tourId,
    title: title,
    tourId: game.tourId,
    tourSlug: game.tourSlug,
  );
}

bool _isWebUrl(String value) {
  final uri = Uri.tryParse(value);
  return uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
}

/// Resolves export/share PGN for the desktop game dialog.
///
/// Canonical Smart Event games are represented as [GameSource.gamebase] in
/// some list payloads, but their UUID belongs to the ChessEver `games` table.
/// Prefer that full canonical PGN before falling back to the ordinary Gamebase
/// resolver, so the board and exported PGN do not stop at the partial list
/// row.
Future<String> resolveDesktopGameSharePgn({
  required GamesTourModel game,
  SharePgnFetcher? fetchSupabasePgn,
  SharePgnFetcher? fetchGamebasePgn,
}) async {
  if (isDesktopCanonicalGamebaseGame(game) && fetchSupabasePgn != null) {
    final canonicalPgn = await resolveGameSharePgn(
      game: game.copyWith(source: GameSource.supabase, pgn: ''),
      analysisGame: null,
      savedAnalysisData: null,
      fetchSupabasePgn: fetchSupabasePgn,
    );
    if (pgnHasMoves(canonicalPgn)) return canonicalPgn;
  }

  return resolveGameSharePgn(
    game: game,
    analysisGame: null,
    savedAnalysisData: null,
    fetchSupabasePgn: fetchSupabasePgn,
    fetchGamebasePgn: fetchGamebasePgn,
  );
}

String? buildSavedAnalysisShareUrl(SavedAnalysis analysis) {
  return buildDesktopGameShareUrl(gameId: analysis.sourceGameId);
}

String buildDesktopEventShareUrl({
  required String id,
  required String title,
  String? tourId,
  String? tourSlug,
}) {
  final resolvedTourId = tourId?.trim();
  final resolvedTourSlug = tourSlug?.trim();
  if (resolvedTourId != null &&
      resolvedTourId.isNotEmpty &&
      resolvedTourSlug != null &&
      resolvedTourSlug.isNotEmpty) {
    return 'https://chessever.com/broadcast/$resolvedTourSlug/$resolvedTourId';
  }

  final slug = _slugify(title);
  return 'https://chessever.com/broadcast/$slug/$id';
}

Future<String?> resolveDesktopEventShareUrl({
  required WidgetRef ref,
  required GroupEventCardModel event,
}) async {
  if (event.eventSource == EventSource.communityEvent) return null;

  final container = ProviderScope.containerOf(ref.context, listen: false);
  OpenableSection? tour;
  try {
    tour = await sectionForLink(
      container,
      event,
    ).timeout(const Duration(seconds: 3));
  } catch (_) {
    tour = null;
  }

  if (tour != null) {
    try {
      final canonical = await container
          .read(desktopEventsReaderProvider)
          .resolveBroadcast(tour.slug, tour.id)
          .timeout(const Duration(seconds: 3));
      if (canonical != null) {
        return Uri.https(
          'chessever.com',
        ).resolveUri(eventLocationUri(canonical)).toString();
      }
    } catch (_) {
      // The established broadcast URL still identifies this event.
    }
  }

  return buildDesktopEventShareUrl(
    id: event.id,
    title: event.title,
    tourId: tour?.id,
    tourSlug: tour?.slug,
  );
}

Future<void> shareDesktopEvent({
  required BuildContext context,
  required WidgetRef ref,
  required GroupEventCardModel event,
}) async {
  WebEvent.shareClick.track(WebPlacement.event);
  final url = await resolveDesktopEventShareUrl(ref: ref, event: event);
  if (!context.mounted) return;
  if (url == null || url.isEmpty) {
    _toast(context, 'This event has no shareable broadcast link.', error: true);
    return;
  }
  final result = await SharePlus.instance.share(
    ShareParams(text: url, sharePositionOrigin: _shareOrigin(context)),
  );
  if (result.status == ShareResultStatus.success) {
    WebEvent.shareComplete.track(WebPlacement.event);
  }
}

/// `https://chessever.com/collections/<slug>`. The web page there previews
/// the collection and hands visitors to the apps, which open it by the same
/// link. Null without a slug.
String? buildDesktopCollectionShareUrl(String? slug) {
  final value = slug?.trim();
  if (value == null || value.isEmpty) return null;
  return 'https://chessever.com/collections/${Uri.encodeComponent(value)}';
}

/// The system share sheet with [slug]'s collection link.
Future<void> shareDesktopCollection(BuildContext context, String slug) async {
  WebEvent.shareClick.track(WebPlacement.collection);
  final url = buildDesktopCollectionShareUrl(slug);
  if (url == null) {
    _toast(context, 'This collection has no shareable link.', error: true);
    return;
  }
  final result = await SharePlus.instance.share(
    ShareParams(text: url, sharePositionOrigin: _shareOrigin(context)),
  );
  if (result.status == ShareResultStatus.success) {
    WebEvent.shareComplete.track(WebPlacement.collection);
  }
}

Future<void> copyDesktopShareUrl(
  BuildContext context,
  String? url, {
  String copiedLabel = 'Link copied to clipboard',
  String missingLabel = 'No shareable link available',
}) async {
  final text = url?.trim();
  if (text == null || text.isEmpty) {
    _toast(context, missingLabel, error: true);
    return;
  }
  await Clipboard.setData(ClipboardData(text: text));
  WebEvent.copyLink.track(WebPlacement.shell);
  if (!context.mounted) return;
  _toast(context, copiedLabel);
}

Future<String> _resolveDesktopSharePgn({
  required WidgetRef ref,
  required GamesTourModel game,
}) {
  return resolveDesktopGameSharePgn(
    game: game,
    fetchSupabasePgn: (gameId) async {
      try {
        return await ref.read(gameRepositoryProvider).getGamePgn(gameId);
      } catch (_) {
        return null;
      }
    },
    fetchGamebasePgn: (gameId) async {
      try {
        final resolved = await ref
            .read(gamebaseRepositoryProvider)
            .getGameWithPgn(gameId);
        if (resolved == null) return null;
        final direct = resolved.pgn?.trim();
        if (direct != null && direct.isNotEmpty) return direct;
        return buildPgnFromGamebaseData(resolved.data);
      } catch (_) {
        return null;
      }
    },
  );
}

/// The game's public link, resolved from its full PGN when the list row
/// alone cannot produce one. A player-profile/TWIC row carries only a
/// header PGN, so the Lichess id its full PGN's Site header names is
/// invisible until the PGN is fetched; the phone's archive share builds
/// its link the same way (`game.copyWith(pgn: fetchedPgn)`).
Future<String?> resolveDesktopGameShareUrl({
  required WidgetRef ref,
  required GamesTourModel game,
}) async {
  final direct = buildDesktopGameShareUrl(game: game);
  if (direct != null) return direct;
  final pgn = await _resolveDesktopSharePgn(ref: ref, game: game);
  return buildDesktopGameShareUrl(game: game.copyWith(pgn: pgn));
}

/// Copies the game's public link, resolving it from the full PGN when
/// the list row cannot produce one yet.
Future<void> copyResolvedDesktopGameShareUrl(
  BuildContext context, {
  required WidgetRef ref,
  required GamesTourModel game,
  String copiedLabel = 'Game link copied to clipboard',
  String missingLabel = 'This game has no shareable link yet.',
}) async {
  final url = await resolveDesktopGameShareUrl(ref: ref, game: game);
  if (!context.mounted) return;
  await copyDesktopShareUrl(
    context,
    url,
    copiedLabel: copiedLabel,
    missingLabel: missingLabel,
  );
}

Future<void> showDesktopGameShareDialog({
  required BuildContext context,
  required WidgetRef ref,
  required GamesTourModel game,
  bool flipped = false,
}) async {
  try {
    final pgn = await _resolveDesktopSharePgn(ref: ref, game: game);

    // The link is built from the fetched PGN, not the list row: a
    // player-profile/TWIC row carries only a header PGN, so the Lichess
    // id in the full PGN's Site header is invisible until it is fetched
    // (the phone's archive share does the same).
    final fetchedGame = game.copyWith(pgn: pgn);
    final shareUrl = buildDesktopGameShareUrl(game: fetchedGame);
    final chessGame = ChessGame.fromPgn(game.gameId, pgn);
    final snapshot = buildGameShareSnapshot(game: game, pgn: pgn);
    final headers = _headersForGame(chessGame, fetchedGame, shareUrl: shareUrl);
    final shareGame = chessGame.copyWith(metadata: headers);

    if (!context.mounted) return;
    await showBoardShareDialog(
      context,
      chessGame: shareGame,
      headers: headers,
      position: _positionFromFen(snapshot.positionFen),
      lastMove: snapshot.lastMove,
      pointer: const <int>[],
      flipped: flipped,
      shareUrl: shareUrl,
    );
  } catch (_) {
    if (!context.mounted) return;
    _toast(context, 'Failed to prepare share dialog.', error: true);
  }
}

Future<void> showSavedAnalysisShareDialog({
  required BuildContext context,
  required SavedAnalysis analysis,
  bool flipped = false,
}) async {
  final game = analysis.chessGame;
  final shareUrl = buildSavedAnalysisShareUrl(analysis);
  final headers = _stringHeaders(game.metadata);
  _applyChesseverPgnSource(headers, shareUrl);
  final shareGame = game.copyWith(metadata: headers);
  final mainline = game.mainline;
  final fen = mainline.isEmpty ? game.startingFen : mainline.last.fen;
  final lastMove = mainline.isEmpty ? null : Move.parse(mainline.last.uci);

  await showBoardShareDialog(
    context,
    chessGame: shareGame,
    headers: headers,
    position: _positionFromFen(fen),
    lastMove: lastMove,
    pointer: const <int>[],
    flipped: flipped,
    shareUrl: shareUrl,
  );
}

Map<String, String> _headersForGame(
  ChessGame chessGame,
  GamesTourModel game, {
  String? shareUrl,
}) {
  final headers = _stringHeaders(chessGame.metadata);

  void putIfEmpty(String key, String? value) {
    final text = value?.trim();
    if (text == null || text.isEmpty) return;
    final current = headers[key]?.trim() ?? '';
    if (current.isEmpty || current == '?') headers[key] = text;
  }

  putIfEmpty('White', game.whitePlayer.name);
  putIfEmpty('Black', game.blackPlayer.name);
  putIfEmpty('WhiteFed', game.whitePlayer.federation);
  putIfEmpty('BlackFed', game.blackPlayer.federation);
  putIfEmpty('WhiteTitle', game.whitePlayer.title);
  putIfEmpty('BlackTitle', game.blackPlayer.title);
  if ((game.whitePlayer.fideId ?? 0) > 0) {
    putIfEmpty('WhiteFideId', game.whitePlayer.fideId.toString());
  }
  if ((game.blackPlayer.fideId ?? 0) > 0) {
    putIfEmpty('BlackFideId', game.blackPlayer.fideId.toString());
  }
  if (game.whitePlayer.rating > 0) {
    putIfEmpty('WhiteElo', game.whitePlayer.rating.toString());
  }
  if (game.blackPlayer.rating > 0) {
    putIfEmpty('BlackElo', game.blackPlayer.rating.toString());
  }
  putIfEmpty('Event', gameEventTitle(game) ?? game.tourId);
  putIfEmpty('Round', game.roundSlug);
  putIfEmpty('Result', game.gameStatus.displayText);
  _applyChesseverPgnSource(headers, shareUrl);
  applyDesktopChessEverPgnLinks(headers, game: game, gameId: game.gameId);

  return headers;
}

Map<String, String> _stringHeaders(Map<String, dynamic> metadata) {
  return metadata.map((key, value) => MapEntry(key, value?.toString() ?? ''));
}

void _applyChesseverPgnSource(Map<String, String> headers, String? shareUrl) {
  final url = shareUrl?.trim();
  if (url == null || url.isEmpty) return;
  headers['Site'] = url;
  headers['Source'] = url;
  headers['ChessEverSourceUrl'] = url;
  headers[chessEverGameUrlPgnTag] = url;
  for (final key in _upstreamPgnLinkTags) {
    headers.remove(key);
  }
}

Position _positionFromFen(String fen) {
  try {
    return Chess.fromSetup(Setup.parseFen(fen));
  } catch (_) {
    return Chess.initial;
  }
}

Rect _shareOrigin(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null) return const Rect.fromLTWH(0, 0, 1, 1);
  return box.localToGlobal(Offset.zero) & box.size;
}

void _toast(BuildContext context, String message, {bool error = false}) {
  if (!context.mounted) return;
  showDesktopToast(context, message, error: error);
}

bool _isResolvableSharedGameId(String id) {
  final trimmed = id.trim();
  return _uuidPattern.hasMatch(trimmed) ||
      _lichessShortIdPattern.hasMatch(trimmed) ||
      _namespacedCanonicalIdPattern.hasMatch(trimmed) ||
      _directGameIdPattern.hasMatch(trimmed);
}

String _slugify(String input) {
  final lower = input.toLowerCase();
  final dashed = lower.replaceAll(RegExp(r'[^a-z0-9]+'), '-');
  final trimmed = dashed.replaceAll(RegExp(r'^-+|-+$'), '');
  return trimmed.isEmpty ? 'event' : trimmed;
}
