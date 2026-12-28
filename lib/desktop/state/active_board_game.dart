import 'dart:async';

import 'package:flutter/foundation.dart';
import 'event_player_board_scope.dart';
export 'event_player_board_scope.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/web_prep_access.dart';
import 'package:chessever/desktop/auth/web_prep_source_access.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/services/player_opening_tree_builder.dart';
import 'package:chessever/desktop/state/board_explorer_scope.dart';
import 'package:chessever/desktop/state/board_tab_fen.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/desktop/state/collection_game_videos.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/repository/gamebase/collections/collection_copy_rules.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_providers.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// Args for a Board tab focused on a *specific game*. The plain Board tab
/// (the default scratch board the user can play freely on) carries no
/// args; per-game Board tabs each carry their own copy in
/// [boardTabGameArgsByTabIdProvider] so swapping tabs swaps the game.
enum BoardTabLibrarySaveOriginKind { cloudSavedAnalysis, localPgnFile }

@immutable
class BoardTabLibrarySaveOrigin {
  const BoardTabLibrarySaveOrigin.cloudSavedAnalysis({
    required this.analysisId,
    required this.title,
  }) : kind = BoardTabLibrarySaveOriginKind.cloudSavedAnalysis,
       sourcePath = null,
       sourceIndex = null,
       sourceFileGameCount = null,
       sourcePgnFingerprint = null,
       sourceRecordRevision = null;

  const BoardTabLibrarySaveOrigin.localPgnFile({
    required this.sourcePath,
    required this.sourceIndex,
    required this.sourceFileGameCount,
    this.sourcePgnFingerprint = '',
    this.sourceRecordRevision = '',
    required this.title,
  }) : kind = BoardTabLibrarySaveOriginKind.localPgnFile,
       analysisId = null;

  final BoardTabLibrarySaveOriginKind kind;
  final String? analysisId;
  final String? sourcePath;
  final int? sourceIndex;
  final int? sourceFileGameCount;
  final String? sourcePgnFingerprint;
  final String? sourceRecordRevision;
  final String title;
}

/// Provenance of a game opened from the Favorites feed.
///
/// The feed is free (its saves still spend storage quota), so the feature
/// stays the broadcast content the game is and only the origin records where
/// it was found. The favourite-players quota is not a game action and must
/// never be derived from a board's context.
const DesktopAccessContext desktopFavoritesFeedAccessContext =
    DesktopAccessContext(
      feature: DesktopFeature.broadcast,
      action: DesktopAction.openContent,
      origin: DesktopDiscoveryOrigin.favorites,
    );

class BoardTabGameArgs {
  const BoardTabGameArgs({
    this.gameId,
    required this.pgn,
    required this.label,
    required this.whiteName,
    required this.blackName,
    this.whiteFederation = '',
    this.blackFederation = '',
    this.whiteTitle = '',
    this.blackTitle = '',
    this.whiteRating = 0,
    this.blackRating = 0,
    this.whiteFideId,
    this.blackFideId,
    this.archivePlayerIds,
    this.initialBoardFlipped = false,
    this.fenSeed,
    this.initialFen,
    this.revealReportOnOpen = false,
    this.reportStoryPlies = const <String, int>{},
    this.gameEndingPlyIndex,
    this.sourceGame,
    String? timeControlText,
    this.viewSource = ChessboardView.tour,
    this.eventBroadcastId,
    this.tournamentTitle = '',
    this.eventGames = const <TournamentGameSummary>[],
    this.eventGamesLoading = false,
    this.eventGamesKey,
    this.eventPlayerScope,
    this.routeTitle = '',
    this.routeGames = const <TournamentGameSummary>[],
    this.routeGamesContinuation,
    this.databaseTitle = '',
    this.databaseGames = const <TournamentGameSummary>[],
    this.databaseGamesPagination,
    this.databaseGamesContinuation,
    this.localOpeningTreeIndex,
    this.localOpeningTreeTitle = '',
    this.enableLocalOpeningTreePicker = false,
    this.hideLocalOpeningTreePicker = false,
    this.eventGamesContinuation,
    this.gameListSelectedId,
    this.librarySaveOrigin,
    this.retainedSeedIdentity,
    this.accessContext,
    this.allowGameCopy,
    this.allowGameSave,
    this.gameCopyLevels = const <String, CollectionCopyLevel>{},
    this.collectionVideos,
  }) : _timeControlText = timeControlText;

  /// Supabase game id, when this tab is bound to a tournament game. Null
  /// for drag-dropped PGNs and saved-analysis opens — those have no live
  /// stream to subscribe to.
  final String? gameId;

  /// Initial PGN movetext seeded into the board pane on mount.
  final String pgn;

  /// Caller-supplied debug label / breadcrumb (e.g. "Chess Olympiad /
  /// Carlsen vs Nepo, R5"). Currently used as the tab tooltip.
  final String label;

  final String whiteName;
  final String blackName;
  final String whiteFederation;
  final String blackFederation;
  final String whiteTitle;
  final String blackTitle;
  final int whiteRating;
  final int blackRating;
  final int? whiteFideId;
  final int? blackFideId;

  /// Direct archive links can lack a source game and both PGN FIDE tags.
  final ({String? white, String? black})? archivePlayerIds;

  /// Initial board orientation for callers that know the user's point of view.
  /// User/session state wins after the Board pane has mounted.
  final bool initialBoardFlipped;

  /// Last-known FEN at open time, used to drive the tab chip's mini
  /// eval bar before the live stream pushes its first update.
  final String? fenSeed;

  /// Optional position the Board tab should seek to once the PGN has been
  /// loaded. Used by Opening Explorer / position-game rows so opening a
  /// game lands on the explored position instead of the PGN root.
  final String? initialFen;

  /// Show the game's stamped report as soon as the game loads, as if Report
  /// were pressed. Set by Discovery › Reports, whose open path already passed
  /// the report gate.
  final bool revealReportOnOpen;

  /// One-based story plies by game id for Reports types that open at their
  /// featured moment (Missed Chance, Brilliant). Retained on the tab so
  /// previous/next navigation keeps landing on each game's own moment even
  /// when filtered or detached from the feed provider.
  final Map<String, int> reportStoryPlies;

  /// The mainline index of the move that ended the game, when moves after
  /// it in [pgn] are the reader's analysis rather than the game (a finished
  /// Play game opened with the lines played past its end). A PGN cannot say
  /// where the game ended, so the Board would show the result at the end of
  /// the analysis. Null: the PGN's last mainline move ended it.
  final int? gameEndingPlyIndex;

  /// Original tournament/live game row that opened this board tab.
  ///
  /// Kept so player-header taps can open a scorecard with the same event
  /// context mobile supplies from `ChessBoardScreenNew`. Detached PGNs and
  /// saved analyses intentionally leave this null.
  final GamesTourModel? sourceGame;

  /// When this game's round started. An event page keeps the start with its
  /// rounds, not with each game, so the game's own row can lack it.
  DateTime? get roundStartsAt {
    if (sourceGame?.roundStartsAt case final start?) return start;
    for (final game in eventGames) {
      if (game.id == gameId) return game.roundStartsAt;
    }
    return null;
  }

  // Small immutable context survives detach without serializing the whole DTO.
  final String? _timeControlText;
  String? get timeControlText {
    final source = sourceGame;
    if (source?.gameId == gameId &&
        (source?.timeControlText?.trim().isNotEmpty ?? false)) {
      return source!.timeControlText;
    }
    if (_timeControlText?.trim().isNotEmpty ?? false) return _timeControlText;
    for (final game in eventGames) {
      if (game.id == gameId &&
          (game.timeControlText?.trim().isNotEmpty ?? false)) {
        return game.timeControlText;
      }
    }
    return null;
  }

  /// Mobile board source this tab came from. Used when the desktop board
  /// needs to reproduce mobile's scorecard context rules.
  final ChessboardView viewSource;

  /// Parent broadcast identity for event-derived Board tabs.
  ///
  /// Smart/For You rows may belong to a child tour while their standings and
  /// sibling categories belong to a parent broadcast. Keeping that identity
  /// on the tab avoids mutating the global Tournament Detail selection while
  /// an asynchronous Board open is still hydrating.
  final String? eventBroadcastId;

  /// Event context for Board tabs opened from a tournament game list.
  ///
  /// Keeping this on the tab args makes the "other games in this event"
  /// table stable even after the tab navigates away from the Tournament
  /// Detail pane that originally supplied the list.
  final String tournamentTitle;
  final List<TournamentGameSummary> eventGames;
  final bool eventGamesLoading;

  /// Lightweight server-backed event rail for tournament Board tabs.
  ///
  /// The selected row remains in [eventGames] as an immediate fallback, while
  /// the rail loads bounded metadata pages around it. Detached, Favorites,
  /// and database tabs leave this null and keep their existing local context.
  final BoardTabEventGamesKey? eventGamesKey;

  /// Ordinary event-player subset, not a Premium player database source.
  final EventPlayerBoardScope? eventPlayerScope;

  /// Route/source context that produced the Board tab.
  ///
  /// For example, when a player-profile Games tab is filtered down to 129
  /// games and the user opens one of them, this list preserves those 129
  /// games even if the active game also belongs to a broader event.
  final String routeTitle;
  final List<TournamentGameSummary> routeGames;
  final BoardTabGamesContinuation? routeGamesContinuation;

  /// Database/library context for Board tabs opened from a game database.
  ///
  /// Mirrors [eventGames], but represents the source database, folder, import
  /// preview, or position-search result set rather than a live event.
  final String databaseTitle;
  final List<TournamentGameSummary> databaseGames;
  final BoardTabDatabaseGamesPagination? databaseGamesPagination;
  final BoardTabGamesContinuation? databaseGamesContinuation;

  /// Local PGN database tree available to the in-board explorer for tabs opened
  /// from an imported local database. Null means the explorer should use the
  /// normal Gamebase / player-tree query paths.
  final PlayerOpeningTreeIndex? localOpeningTreeIndex;
  final String localOpeningTreeTitle;

  /// Allows a Board tab opened from a local database surface to choose among
  /// other built local trees even when this tab was not opened with one.
  final bool enableLocalOpeningTreePicker;

  /// Keeps a fixed Player Build Tree on its selected data source.
  final bool hideLocalOpeningTreePicker;

  /// Provider-backed continuation for event/favorites context.
  final BoardTabGamesContinuation? eventGamesContinuation;

  /// Selection key for [eventGames] / [databaseGames] rows when [gameId] is
  /// intentionally null (for example local saved analyses should not subscribe
  /// the Board pane to a Supabase live game stream).
  final String? gameListSelectedId;

  /// Original user-library record, when this board tab came from the user's own
  /// cloud library or local PGN database. Save can then update that record
  /// instead of treating the edited game as a detached import.
  final BoardTabLibrarySaveOrigin? librarySaveOrigin;

  /// Only retained-list publication carries this identity forward. Ordinary
  /// game replacement/copyWith starts a new seed lifetime, even for equal PGN.
  final Object? retainedSeedIdentity;

  /// Where this game was discovered, carried through tabs, rails, drag
  /// payloads, detached windows and restored state. Null on args built before
  /// provenance existed; [admissionContext] then infers it conservatively.
  final DesktopAccessContext? accessContext;

  /// Whether the board offers copying this game out (Copy PGN, Save PGN to
  /// file, the PGN in Share, copying rail games). Null: the board's own
  /// default, which allows it everywhere but a game read from a published
  /// collection. A collection caller passes the server's `canCopy`
  /// (CONTRACT §8). A client affordance; the server decides who reads the
  /// PGN.
  final bool? allowGameCopy;

  /// Whether the board offers keeping this game (Like, Save to library).
  /// Null keeps the board's own default, as for [allowGameCopy]; a
  /// collection caller passes the server's `canSave`.
  final bool? allowGameSave;

  /// What a copy of each game of a published collection carries, by game id
  /// (the collection game id, which is [gameListSelectedId] and the rail
  /// rows' id), CONTRACT §10. Resolved per game when the collection opens
  /// and kept whole, so every game the board, its rail or a detached window
  /// steps to reads its own level. Empty everywhere else.
  final Map<String, CollectionCopyLevel> gameCopyLevels;

  /// The author's videos of a published collection's games, by collection
  /// game id like [gameCopyLevels]: every game the board steps to reads its
  /// own, or none. Null everywhere else.
  final CollectionGameVideos? collectionVideos;

  /// The copy level of the game [id]: its entry in [gameCopyLevels], else
  /// `full` (an older server, or a game that is not a collection's).
  CollectionCopyLevel copyLevelForGame(String? id) =>
      (id == null ? null : gameCopyLevels[id]) ?? CollectionCopyLevel.full;

  /// The copy level of the game on this board.
  CollectionCopyLevel get gameCopyLevel =>
      copyLevelForGame(gameListSelectedId ?? gameId);

  /// Whether the board offers copying this game out: [allowGameCopy], else
  /// everywhere but a game read from a published collection; never for a
  /// game whose copy level is `none`.
  bool get offersGameCopy =>
      (allowGameCopy ?? !(accessContext?.isCollectionContent ?? false)) &&
      gameCopyLevel != CollectionCopyLevel.none;

  /// Whether the board offers keeping this game: [allowGameSave], else
  /// everywhere but a game read from a published collection; never for a
  /// game whose copy level is `none`.
  bool get offersGameSave =>
      (allowGameSave ?? !(accessContext?.isCollectionContent ?? false)) &&
      gameCopyLevel != CollectionCopyLevel.none;

  /// The request opening this board makes: [accessContext] (or the
  /// conservative inference for legacy args) as an `openContent` action, with
  /// ownership granted only by an explicit retained personal row.
  DesktopAccessContext get admissionContext {
    final base = (accessContext ?? _inferredAccessContext()).copyWith(
      action: DesktopAction.openContent,
    );
    final origin = librarySaveOrigin;
    if (origin == null) return base;
    if (origin.kind == BoardTabLibrarySaveOriginKind.localPgnFile) {
      // A free Prep download is not a personal import. Carry that source
      // through the board and its next-game rail instead of laundering it
      // into ordinary owned-file access.
      if (base.feature == DesktopFeature.prepare) return base;
      return base.copyWith(
        feature: DesktopFeature.localFiles,
        ownedDocument: true,
        retainedSaveId: '${origin.sourcePath}#${origin.sourceIndex}',
      );
    }
    final analysisId = origin.analysisId?.trim();
    return base.copyWith(
      ownedDocument: true,
      retainedSaveId:
          analysisId == null || analysisId.isEmpty ? null : analysisId,
    );
  }

  /// Provenance for the NEXT game a rail, continuation or insert pulls from
  /// this board's source. Ownership of the current document never carries:
  /// fetching the next game of a saved copy asks the paid source again.
  DesktopAccessContext get sourceAccessContext =>
      (accessContext ?? _inferredAccessContext()).copyWith(
        action: DesktopAction.openContent,
        ownedDocument: false,
        clearRetainedSaveId: true,
      );

  /// Legacy inference, erring toward the gated source. Only the shapes that
  /// can ONLY come from a paid surface are gated; an ordinary broadcast board
  /// stays free.
  DesktopAccessContext _inferredAccessContext() {
    DesktopAccessContext source(
      DesktopFeature feature,
      DesktopDiscoveryOrigin origin,
    ) => DesktopAccessContext(
      feature: feature,
      action: DesktopAction.openContent,
      origin: origin,
    );

    final continuations = <BoardTabGamesContinuation?>[
      eventGamesContinuation,
      routeGamesContinuation,
      databaseGamesContinuation,
    ];
    if (viewSource == ChessboardView.countryman ||
        continuations.any(
          (c) => c?.kind == BoardTabGamesContinuationKind.countrymen,
        )) {
      return DesktopAccessContext(
        feature: DesktopFeature.countrymen,
        action: DesktopAction.openContent,
        origin: DesktopDiscoveryOrigin.countrymen,
        rankingGame:
            routeGamesContinuation?.kind ==
                    BoardTabGamesContinuationKind.countrymen
                ? rankingGameTarget(routeGamesContinuation?.argument, gameId)
                : null,
      );
    }
    if (viewSource == ChessboardView.playerProfile ||
        continuations.any(
          (c) => c?.kind == BoardTabGamesContinuationKind.playerProfile,
        )) {
      return source(
        DesktopFeature.playerProfile,
        DesktopDiscoveryOrigin.playerProfile,
      );
    }
    if (continuations.any(
      (c) => c?.kind == BoardTabGamesContinuationKind.smartGames,
    )) {
      return source(
        DesktopFeature.smartCollection,
        DesktopDiscoveryOrigin.smartCollection,
      );
    }
    if (continuations.any(
      (c) => c?.kind == BoardTabGamesContinuationKind.twicDatabase,
    )) {
      return source(DesktopFeature.twic, DesktopDiscoveryOrigin.twic);
    }
    if (continuations.any(
      (c) => c?.kind == BoardTabGamesContinuationKind.favorites,
    )) {
      return desktopFavoritesFeedAccessContext;
    }
    if (hideLocalOpeningTreePicker && localOpeningTreeIndex != null) {
      return source(
        DesktopFeature.openingTree,
        DesktopDiscoveryOrigin.localFile,
      );
    }
    if (databaseGamesPagination != null && localOpeningTreeIndex == null) {
      return source(DesktopFeature.gamebase, DesktopDiscoveryOrigin.gamebase);
    }
    if (gameId == null &&
        eventBroadcastId == null &&
        eventGamesKey == null &&
        sourceGame == null) {
      return source(
        DesktopFeature.localFiles,
        DesktopDiscoveryOrigin.localFile,
      );
    }
    return source(DesktopFeature.broadcast, DesktopDiscoveryOrigin.broadcast);
  }

  BoardTabGameArgs copyWith({
    String? gameId,
    String? pgn,
    String? label,
    String? whiteName,
    String? blackName,
    String? whiteFederation,
    String? blackFederation,
    String? whiteTitle,
    String? blackTitle,
    int? whiteRating,
    int? blackRating,
    int? whiteFideId,
    int? blackFideId,
    bool? initialBoardFlipped,
    String? fenSeed,
    bool clearFenSeed = false,
    String? initialFen,
    bool? revealReportOnOpen,
    Map<String, int>? reportStoryPlies,
    int? gameEndingPlyIndex,
    GamesTourModel? sourceGame,
    String? timeControlText,
    ChessboardView? viewSource,
    String? eventBroadcastId,
    String? tournamentTitle,
    List<TournamentGameSummary>? eventGames,
    bool? eventGamesLoading,
    BoardTabEventGamesKey? eventGamesKey,
    EventPlayerBoardScope? eventPlayerScope,
    bool clearEventGamesKey = false,
    String? routeTitle,
    List<TournamentGameSummary>? routeGames,
    BoardTabGamesContinuation? routeGamesContinuation,
    String? databaseTitle,
    List<TournamentGameSummary>? databaseGames,
    BoardTabDatabaseGamesPagination? databaseGamesPagination,
    BoardTabGamesContinuation? databaseGamesContinuation,
    PlayerOpeningTreeIndex? localOpeningTreeIndex,
    String? localOpeningTreeTitle,
    bool? enableLocalOpeningTreePicker,
    bool? hideLocalOpeningTreePicker,
    BoardTabGamesContinuation? eventGamesContinuation,
    String? gameListSelectedId,
    BoardTabLibrarySaveOrigin? librarySaveOrigin,
    Object? retainedSeedIdentity,
    bool clearRetainedSeedIdentity = false,
    DesktopAccessContext? accessContext,
    bool? allowGameCopy,
    bool? allowGameSave,
    Map<String, CollectionCopyLevel>? gameCopyLevels,
    CollectionGameVideos? collectionVideos,
  }) {
    return BoardTabGameArgs(
      gameId: gameId ?? this.gameId,
      pgn: pgn ?? this.pgn,
      label: label ?? this.label,
      whiteName: whiteName ?? this.whiteName,
      blackName: blackName ?? this.blackName,
      whiteFederation: whiteFederation ?? this.whiteFederation,
      blackFederation: blackFederation ?? this.blackFederation,
      whiteTitle: whiteTitle ?? this.whiteTitle,
      blackTitle: blackTitle ?? this.blackTitle,
      whiteRating: whiteRating ?? this.whiteRating,
      blackRating: blackRating ?? this.blackRating,
      whiteFideId: whiteFideId ?? this.whiteFideId,
      blackFideId: blackFideId ?? this.blackFideId,
      archivePlayerIds:
          gameId == null || gameId == this.gameId ? archivePlayerIds : null,
      initialBoardFlipped: initialBoardFlipped ?? this.initialBoardFlipped,
      fenSeed: clearFenSeed ? null : fenSeed ?? this.fenSeed,
      initialFen: initialFen ?? this.initialFen,
      revealReportOnOpen: revealReportOnOpen ?? this.revealReportOnOpen,
      reportStoryPlies: reportStoryPlies ?? this.reportStoryPlies,
      // Belongs to this PGN only: a replaced game must not inherit it.
      gameEndingPlyIndex:
          gameEndingPlyIndex ??
          (pgn == null || pgn == this.pgn ? this.gameEndingPlyIndex : null),
      sourceGame: sourceGame ?? this.sourceGame,
      // A same-tab replacement must never inherit the previous game's control.
      timeControlText:
          timeControlText ??
          (gameId == null || gameId == this.gameId ? _timeControlText : null),
      viewSource: viewSource ?? this.viewSource,
      eventBroadcastId: eventBroadcastId ?? this.eventBroadcastId,
      tournamentTitle: tournamentTitle ?? this.tournamentTitle,
      eventGames: eventGames ?? this.eventGames,
      eventPlayerScope: eventPlayerScope ?? this.eventPlayerScope,
      eventGamesLoading: eventGamesLoading ?? this.eventGamesLoading,
      eventGamesKey:
          clearEventGamesKey ? null : eventGamesKey ?? this.eventGamesKey,
      routeTitle: routeTitle ?? this.routeTitle,
      routeGames: routeGames ?? this.routeGames,
      routeGamesContinuation:
          routeGamesContinuation ?? this.routeGamesContinuation,
      databaseTitle: databaseTitle ?? this.databaseTitle,
      databaseGames: databaseGames ?? this.databaseGames,
      databaseGamesPagination:
          databaseGamesPagination ?? this.databaseGamesPagination,
      databaseGamesContinuation:
          databaseGamesContinuation ?? this.databaseGamesContinuation,
      localOpeningTreeIndex:
          localOpeningTreeIndex ?? this.localOpeningTreeIndex,
      localOpeningTreeTitle:
          localOpeningTreeTitle ?? this.localOpeningTreeTitle,
      enableLocalOpeningTreePicker:
          enableLocalOpeningTreePicker ?? this.enableLocalOpeningTreePicker,
      hideLocalOpeningTreePicker:
          hideLocalOpeningTreePicker ?? this.hideLocalOpeningTreePicker,
      eventGamesContinuation:
          eventGamesContinuation ?? this.eventGamesContinuation,
      gameListSelectedId: gameListSelectedId ?? this.gameListSelectedId,
      librarySaveOrigin: librarySaveOrigin ?? this.librarySaveOrigin,
      // Metadata-only copies (pagination, tree selection, live score ticks)
      // must keep the committed save identity. Only explicit clears or fresh
      // constructors start a new seed lifetime.
      retainedSeedIdentity:
          clearRetainedSeedIdentity
              ? null
              : retainedSeedIdentity ?? this.retainedSeedIdentity,
      // Provenance is never dropped by a copy; a rail step that changes
      // source passes a new context explicitly.
      accessContext: accessContext ?? this.accessContext,
      // The collection's verdicts travel with its provenance.
      allowGameCopy: allowGameCopy ?? this.allowGameCopy,
      allowGameSave: allowGameSave ?? this.allowGameSave,
      // Keyed by game, so a copy that changes the game reads the new one's.
      gameCopyLevels: gameCopyLevels ?? this.gameCopyLevels,
      collectionVideos: collectionVideos ?? this.collectionVideos,
    );
  }
}

/// What may leave the board, resolved once for the pane: the args' own
/// verdicts, or — when the tab has no args at all (a pane restored without
/// its opener's verdicts) — nothing leaves. A missing verdict must never
/// read as permission (CONTRACT §12). A positively identified clipboard
/// draft has its own verdict only when no source args are bound.
({bool offersCopy, bool offersSave, CollectionCopyLevel copyLevel})
boardPaneEgress(BoardTabGameArgs? args, {bool ownsClipboardPgn = false}) =>
    args == null
        ? (
          offersCopy: ownsClipboardPgn,
          offersSave: ownsClipboardPgn,
          copyLevel:
              ownsClipboardPgn
                  ? CollectionCopyLevel.full
                  : CollectionCopyLevel.none,
        )
        : (
          offersCopy: args.offersGameCopy,
          offersSave: args.offersGameSave,
          copyLevel: args.gameCopyLevel,
        );

@immutable
class BoardTabEventGamesKey {
  const BoardTabEventGamesKey({
    required this.tourId,
    this.selectedGameId = '',
    this.selectedRoundId = '',
    this.selectedBoardNumber,
  });

  final String tourId;
  final String selectedGameId;
  final String selectedRoundId;
  final int? selectedBoardNumber;

  BoardTabEventGamesKey copyWith({
    String? tourId,
    String? selectedGameId,
    String? selectedRoundId,
    int? selectedBoardNumber,
  }) {
    return BoardTabEventGamesKey(
      tourId: tourId ?? this.tourId,
      selectedGameId: selectedGameId ?? this.selectedGameId,
      selectedRoundId: selectedRoundId ?? this.selectedRoundId,
      selectedBoardNumber: selectedBoardNumber ?? this.selectedBoardNumber,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is BoardTabEventGamesKey &&
            other.tourId == tourId &&
            other.selectedGameId == selectedGameId &&
            other.selectedRoundId == selectedRoundId &&
            other.selectedBoardNumber == selectedBoardNumber;
  }

  @override
  int get hashCode =>
      Object.hash(tourId, selectedGameId, selectedRoundId, selectedBoardNumber);

  @override
  String toString() =>
      'BoardTabEventGamesKey($tourId, $selectedRoundId, '
      '$selectedBoardNumber, $selectedGameId)';
}

enum BoardTabGamesContinuationKind {
  smartGames,
  favorites,
  countrymen,
  playerProfile,
  twicDatabase,
  localPgn,
  reports,
}

@immutable
class BoardTabGamesContinuation {
  const BoardTabGamesContinuation({required this.kind, this.argument});

  const BoardTabGamesContinuation.smartGames(Object premiumGamesType)
    : kind = BoardTabGamesContinuationKind.smartGames,
      argument = premiumGamesType;

  const BoardTabGamesContinuation.favorites()
    : kind = BoardTabGamesContinuationKind.favorites,
      argument = null;

  /// A ranking page keeps the board on its exact FIDE federation. The
  /// ordinary Countrymen pane follows the viewer's effective selection.
  const BoardTabGamesContinuation.countrymen([String? federation])
    : kind = BoardTabGamesContinuationKind.countrymen,
      argument = federation;

  const BoardTabGamesContinuation.playerProfile(Object playerKey)
    : kind = BoardTabGamesContinuationKind.playerProfile,
      argument = playerKey;

  const BoardTabGamesContinuation.twicDatabase()
    : kind = BoardTabGamesContinuationKind.twicDatabase,
      argument = null;

  const BoardTabGamesContinuation.localPgn(Object source)
    : kind = BoardTabGamesContinuationKind.localPgn,
      argument = source;

  const BoardTabGamesContinuation.reports(ReportsQuery query)
    : kind = BoardTabGamesContinuationKind.reports,
      argument = query;

  final BoardTabGamesContinuationKind kind;

  /// Provider-family argument for keyed sources. Kept intentionally loose so
  /// this desktop state object does not depend on every source pane's provider
  /// type; the rail casts it at the load boundary.
  final Object? argument;

  String get signature => switch (kind) {
    BoardTabGamesContinuationKind.smartGames => 'smartGames:$argument',
    BoardTabGamesContinuationKind.favorites => 'favorites',
    BoardTabGamesContinuationKind.countrymen =>
      argument == null ? 'countrymen' : 'countrymen:$argument',
    BoardTabGamesContinuationKind.playerProfile => 'playerProfile:$argument',
    BoardTabGamesContinuationKind.twicDatabase => 'twicDatabase',
    BoardTabGamesContinuationKind.localPgn => 'localPgn:$argument',
    BoardTabGamesContinuationKind.reports => 'reports:$argument',
  };
}

enum BoardTabPositionGamesApi { indexedPosition, exactFen }

@immutable
class BoardTabDatabaseGamesPagination {
  const BoardTabDatabaseGamesPagination({
    required this.query,
    required this.nextPageNumber,
    required this.hasMore,
    required this.exactFenSearch,
    this.resolvedApi,
    this.totalCount,
    this.firstPageAskedAt,
    this.firstPageIsSavedCopy = false,
  });

  final GamebasePositionGamesQuery query;
  final int nextPageNumber;
  final bool hasMore;
  final bool exactFenSearch;
  final BoardTabPositionGamesApi? resolvedApi;
  final int? totalCount;

  /// When the page 0 these games were listed from was asked for. A later
  /// page asked for before that moment (held from an earlier visit) is asked
  /// for again rather than appended, so its offsets line up. Null for local
  /// sources.
  final DateTime? firstPageAskedAt;

  /// The page 0 these games were listed from was a saved copy still being
  /// checked against the server when the tab opened. Before any later page
  /// is stacked on it, page 0 is asked for again and its answer listed
  /// instead: a later page asked for now would sit on offsets that may have
  /// moved since the copy was saved.
  final bool firstPageIsSavedCopy;

  BoardTabDatabaseGamesPagination copyWith({
    GamebasePositionGamesQuery? query,
    int? nextPageNumber,
    bool? hasMore,
    bool? exactFenSearch,
    BoardTabPositionGamesApi? resolvedApi,
    int? totalCount,
    DateTime? firstPageAskedAt,
    bool? firstPageIsSavedCopy,
  }) {
    return BoardTabDatabaseGamesPagination(
      query: query ?? this.query,
      nextPageNumber: nextPageNumber ?? this.nextPageNumber,
      hasMore: hasMore ?? this.hasMore,
      exactFenSearch: exactFenSearch ?? this.exactFenSearch,
      resolvedApi: resolvedApi ?? this.resolvedApi,
      totalCount: totalCount ?? this.totalCount,
      firstPageAskedAt: firstPageAskedAt ?? this.firstPageAskedAt,
      firstPageIsSavedCopy: firstPageIsSavedCopy ?? this.firstPageIsSavedCopy,
    );
  }
}

/// Per-tab Board-game args, keyed by [DesktopTab.id]. The plain Board tab
/// has no entry here — its absence is what marks the tab as "scratch".
final boardTabGameArgsByTabIdProvider =
    StateProvider<Map<String, BoardTabGameArgs>>(
      (_) => const <String, BoardTabGameArgs>{},
    );

/// A direct link previews only the current visit. Changing tabs, navigating
/// in place or replacing the game resets this state, even on Back. PGN and
/// position updates keep the same key. Never serialize or latch this grant.
final directGamePreviewProvider = StateProvider<({String tabId, String key})?>(
  _untilGameChanges,
);

/// A locked game the reader just picked from a list on one of our web pages.
/// The board opens its paywall by itself, once, and ends the offer. It also
/// ends like [directGamePreviewProvider], so no paywall opens over another
/// tab or over a game the reader comes back to later.
final pickedGameOfferProvider = StateProvider<({String tabId, String key})?>(
  _untilGameChanges,
);

/// Null again as soon as another tab or another game is on screen.
({String tabId, String key})? _untilGameChanges(Ref ref) {
  final active = ref.watch(
    desktopTabsProvider.select((tabs) => (tabs.activeId, tabs.active?.kind)),
  );
  ref.watch(
    boardTabGameArgsByTabIdProvider.select((games) {
      final args = games[active.$1];
      return args == null ? null : boardAdmissionKey(args);
    }),
  );
  return null;
}

/// Sticky board admission: tab id -> [boardAdmissionKey] of the game that was
/// admitted in it. Once a game is admitted its board stays mounted for that
/// game's lifetime, so an entitlement poll, a routine refresh or an expiry
/// can never unmount an unsaved draft. New requests (a different game, the
/// next rail game, an explorer query) are admitted individually.
final boardTabAdmissionByTabIdProvider = StateProvider<Map<String, String>>(
  (_) => const <String, String>{},
);

/// Identity of the game a board tab holds, stable across live PGN updates.
String boardAdmissionKey(BoardTabGameArgs args) {
  final origin = args.librarySaveOrigin;
  final parts = <String>[
    args.gameId ?? '',
    args.gameListSelectedId ?? '',
    origin?.analysisId ?? '',
    origin == null ? '' : '${origin.sourcePath}#${origin.sourceIndex}',
  ];
  final identity = parts.join('|');
  return identity == '|||' ? 'label:${args.label}' : identity;
}

void _latchBoardAdmission(
  ProviderContainer container,
  String tabId,
  BoardTabGameArgs args,
) {
  final key = boardAdmissionKey(args);
  final notifier = container.read(boardTabAdmissionByTabIdProvider.notifier);
  if (notifier.state[tabId] == key) return;
  notifier.update((m) => <String, String>{...m, tabId: key});
}

/// How [openBoardGameTabFromContainer] admits the game it opens.
enum DesktopBoardAdmission {
  /// An explicit user action in this window. A known denial opens no tab and
  /// presents the decision; an unknown entitlement opens the tab un-admitted
  /// so the board shows progress or Retry without loading the game.
  interactive,

  /// Boot, restore or a hand-off from another window. The tab always opens;
  /// the board admits it, or shows a locked surface, without a paywall.
  deferred,

  /// External game link on browser arrival or OS delivery.
  directLink,

  /// A game picked from a list on one of our web pages. The tab always opens,
  /// since the page the reader came from is not in it, and a locked board
  /// opens its paywall by itself.
  pickedLink,
}

/// Mutable save identity attached after a scratch/detached Board tab saves
/// one game to one local PGN or cloud row, or after an existing local game is
/// updated. Keeping this separate from [BoardTabGameArgs] avoids rewriting the
/// immutable open-time args after a durable save.
final boardTabAttachedLibrarySaveOriginByTabIdProvider =
    StateProvider<Map<String, BoardTabLibrarySaveOrigin>>(
      (_) => const <String, BoardTabLibrarySaveOrigin>{},
    );

bool shouldAttachLocalPgnIdentityAfterSave({
  required BoardTabLibrarySaveOrigin? sourceOrigin,
  required BoardTabLibrarySaveOrigin? attachedOrigin,
  required bool hasLocalUpdateTarget,
}) => hasLocalUpdateTarget && sourceOrigin == null && attachedOrigin == null;

bool shouldAttachLocalPgnIdentityAfterSaveCompletion({
  required bool tabStillExists,
  required bool gameStillMatches,
  required BoardTabGameArgs? savingArgs,
  required BoardTabGameArgs? currentArgs,
  required BoardTabLibrarySaveOrigin? savingAttachedOrigin,
  required BoardTabLibrarySaveOrigin? currentAttachedOrigin,
  required bool hasLocalUpdateTarget,
}) =>
    tabStillExists &&
    gameStillMatches &&
    identical(
      currentArgs?.retainedSeedIdentity ?? currentArgs,
      savingArgs?.retainedSeedIdentity ?? savingArgs,
    ) &&
    identical(currentAttachedOrigin, savingAttachedOrigin) &&
    shouldAttachLocalPgnIdentityAfterSave(
      sourceOrigin: savingArgs?.librarySaveOrigin,
      attachedOrigin: savingAttachedOrigin,
      hasLocalUpdateTarget: hasLocalUpdateTarget,
    );

/// First-save attachment uses the same compare-and-set for local and cloud.
bool shouldAttachLibraryIdentityAfterSaveCompletion({
  required bool tabStillExists,
  required bool gameStillMatches,
  required BoardTabGameArgs? savingArgs,
  required BoardTabGameArgs? currentArgs,
  required BoardTabLibrarySaveOrigin? savingAttachedOrigin,
  required BoardTabLibrarySaveOrigin? currentAttachedOrigin,
  required bool hasUpdateTarget,
}) => shouldAttachLocalPgnIdentityAfterSaveCompletion(
  tabStillExists: tabStillExists,
  gameStillMatches: gameStillMatches,
  savingArgs: savingArgs,
  currentArgs: currentArgs,
  savingAttachedOrigin: savingAttachedOrigin,
  currentAttachedOrigin: currentAttachedOrigin,
  hasLocalUpdateTarget: hasUpdateTarget,
);

BoardTabLibrarySaveOrigin? resolveBoardTabLibrarySaveOrigin({
  required BoardTabLibrarySaveOrigin? sourceOrigin,
  required BoardTabLibrarySaveOrigin? attachedOrigin,
}) => attachedOrigin ?? sourceOrigin;

bool shouldAcceptRefreshedLocalPgnOrigin({
  required BoardTabLibrarySaveOrigin updatingOrigin,
  required BoardTabLibrarySaveOrigin? currentSourceOrigin,
  required BoardTabLibrarySaveOrigin? currentAttachedOrigin,
}) {
  final currentOrigin = resolveBoardTabLibrarySaveOrigin(
    sourceOrigin: currentSourceOrigin,
    attachedOrigin: currentAttachedOrigin,
  );
  if (updatingOrigin.kind != BoardTabLibrarySaveOriginKind.localPgnFile ||
      currentOrigin?.kind != BoardTabLibrarySaveOriginKind.localPgnFile) {
    return false;
  }
  return currentOrigin!.sourcePath?.trim() ==
          updatingOrigin.sourcePath?.trim() &&
      currentOrigin.sourceIndex == updatingOrigin.sourceIndex &&
      currentOrigin.sourceFileGameCount == updatingOrigin.sourceFileGameCount &&
      currentOrigin.sourcePgnFingerprint?.trim() ==
          updatingOrigin.sourcePgnFingerprint?.trim() &&
      currentOrigin.sourceRecordRevision == updatingOrigin.sourceRecordRevision;
}

/// [updatingArgs] is nullable so scratch/detached Board tabs — which legitimately
/// carry no open-time args — can still adopt the post-write fingerprint. Both
/// sides being null is a valid identity match.
bool shouldAttachRefreshedLocalPgnOriginAfterUpdate({
  required bool tabStillExists,
  required BoardTabGameArgs? updatingArgs,
  required BoardTabGameArgs? currentArgs,
  required BoardTabLibrarySaveOrigin updatingOrigin,
  required BoardTabLibrarySaveOrigin? currentAttachedOrigin,
}) =>
    tabStillExists &&
    identical(
      currentArgs?.retainedSeedIdentity ?? currentArgs,
      updatingArgs?.retainedSeedIdentity ?? updatingArgs,
    ) &&
    shouldAcceptRefreshedLocalPgnOrigin(
      updatingOrigin: updatingOrigin,
      currentSourceOrigin: currentArgs?.librarySaveOrigin,
      currentAttachedOrigin: currentAttachedOrigin,
    );

extension BoardTabAttachedLibrarySaveOriginWriter
    on StateController<Map<String, BoardTabLibrarySaveOrigin>> {
  void attachCloudSavedAnalysis({
    required String tabId,
    required BoardTabLibrarySaveOrigin origin,
  }) {
    assert(origin.kind == BoardTabLibrarySaveOriginKind.cloudSavedAnalysis);
    state = {...state, tabId: origin};
  }

  void attachLocalPgn({
    required String tabId,
    required String sourcePath,
    required int sourceIndex,
    required int sourceFileGameCount,
    required String sourcePgnFingerprint,
    String sourceRecordRevision = '',
    required String title,
  }) {
    state = <String, BoardTabLibrarySaveOrigin>{
      ...state,
      tabId: BoardTabLibrarySaveOrigin.localPgnFile(
        sourcePath: sourcePath,
        sourceIndex: sourceIndex,
        sourceFileGameCount: sourceFileGameCount,
        sourcePgnFingerprint: sourcePgnFingerprint,
        sourceRecordRevision: sourceRecordRevision,
        title: title,
      ),
    };
  }

  void clear(String tabId) {
    if (!state.containsKey(tabId)) return;
    state = <String, BoardTabLibrarySaveOrigin>{...state}..remove(tabId);
  }
}

/// Board player-name taps can show event score cards only when the tab still
/// carries a tournament/live source game with a usable tour id.
GamesTourModel? boardPlayerTapEventContextGame(GamesTourModel? sourceGame) {
  if (sourceGame == null || sourceGame.tourId.trim().isEmpty) {
    return null;
  }
  return sourceGame;
}

@immutable
class BoardGameInsertRequest {
  const BoardGameInsertRequest({
    required this.id,
    required this.pgn,
    required this.sourceLabel,
    this.keepCurrentPosition = false,
  });

  final int id;
  final String pgn;
  final String sourceLabel;

  /// Insert without using the imported tail as the Board's landing position.
  final bool keepCurrentPosition;
}

final boardGameInsertRequestProvider = StateProvider<BoardGameInsertRequest?>(
  (ref) => null,
);

/// Open a Board tab focused on a specific game. Without [replaceActive],
/// [reuseExisting] controls whether another tab with the same `gameId` can
/// be activated instead of creating a duplicate.
/// Set [replaceActive] for browser-style plain-link navigation: the active
/// tab is converted into a Board tab and receives its own copy of [args],
/// even if another tab is already showing the same game.
/// The label is used as the tab title (the rich chip pulls fields out
/// of the args to render flags + names + ELO).
///
/// [reuseExisting] (default true) honours the "click an already-open
/// game → activate that tab" semantics. Pass false to always spawn a
/// fresh tab — used by Cmd/Ctrl+T's duplicate path.
///
/// [focus] (default true) controls whether the freshly opened tab
/// becomes the active one. Setting it to false appends the tab in the
/// background — the user stays on whatever they were looking at. Has
/// no effect when an existing tab is reused.
String openBoardGameTab(
  WidgetRef ref,
  BoardTabGameArgs args, {
  bool reuseExisting = true,
  bool focus = true,
  bool replaceActive = false,
}) {
  return openBoardGameTabFromContainer(
    ProviderScope.containerOf(ref.context, listen: false),
    args,
    reuseExisting: reuseExisting,
    focus: focus,
    replaceActive: replaceActive,
  );
}

/// Whether [args] may be opened right now, without opening anything.
/// Callers that fetch before opening check this FIRST, so a denied open never
/// starts the fetch. When [interactive], a denial presents the decision.
bool admitBoardGameOpen(
  ProviderContainer container,
  BoardTabGameArgs args, {
  bool interactive = true,
  String surface = 'board_open',
}) {
  args = _withWebPrepSourceContext(container, args);
  final path = args.librarySaveOrigin?.sourcePath;
  final sourceDecision =
      path == null
          ? null
          : container.read(webPrepSourceAccessDecisionProvider(path));
  if (sourceDecision != null && !sourceDecision.isAllowed) {
    if (interactive) {
      unawaited(
        presentDesktopAccessDecision(
          container,
          sourceDecision,
          context: webPrepContentAccess,
          surface: surface,
        ),
      );
    }
    return false;
  }
  return admitDesktopAction(
    container,
    args.admissionContext,
    surface: surface,
    interactive: interactive,
  );
}

BoardTabGameArgs _withWebPrepSourceContext(
  ProviderContainer container,
  BoardTabGameArgs args,
) {
  final path = args.librarySaveOrigin?.sourcePath;
  if (path == null ||
      container.read(webPrepSourceIdentityProvider(path)).valueOrNull != true) {
    return args;
  }
  return args.copyWith(accessContext: webPrepContentAccess);
}

/// [admitBoardGameOpen] for a context that has not been folded into args yet
/// (a fetch that will BUILD the args). Unknown entitlement admits nothing.
bool admitBoardSourceOpen(
  ProviderContainer container,
  DesktopAccessContext context, {
  bool interactive = true,
  String surface = 'board_open',
}) => admitDesktopAction(
  container,
  context.copyWith(action: DesktopAction.openContent),
  surface: surface,
  interactive: interactive,
);

/// Container-flavored variant of [openBoardGameTab] for callers that need
/// to survive widget disposal — e.g. async tap handlers whose source
/// `WidgetRef` (a live-game card) can be unmounted mid-await. The
/// [ProviderContainer] is owned by the surrounding `ProviderScope`, so
/// reads remain valid even after the originating widget is gone.
String openBoardGameTabFromContainer(
  ProviderContainer container,
  BoardTabGameArgs args, {
  bool reuseExisting = true,
  bool focus = true,
  bool replaceActive = false,
  DesktopBoardAdmission admission = DesktopBoardAdmission.interactive,
}) {
  args = _withWebPrepSourceContext(container, args);
  final path = args.librarySaveOrigin?.sourcePath;
  final sourceDecision =
      path == null
          ? null
          : container.read(webPrepSourceAccessDecisionProvider(path));
  final decision =
      sourceDecision ??
      readDesktopAccess(container.read, args.admissionContext);
  if (admission == DesktopBoardAdmission.interactive &&
      (decision.mayOfferPurchase ||
          decision.outcome == DesktopAccess.accountRequired)) {
    // A known denial: no tab, no replacement of the active board (its draft
    // stays), no fetch. The window that took the click presents it.
    unawaited(
      presentDesktopAccessDecision(
        container,
        decision,
        context:
            sourceDecision == null
                ? args.admissionContext
                : webPrepContentAccess,
        surface: 'board_open',
      ),
    );
    return '';
  }
  final tabId = _openBoardGameTabUnchecked(
    container,
    args,
    reuseExisting: reuseExisting,
    focus: focus,
    replaceActive: replaceActive,
  );
  if (admission == DesktopBoardAdmission.directLink &&
      focus &&
      tabId.isNotEmpty) {
    container.read(directGamePreviewProvider.notifier).state = (
      tabId: tabId,
      key: boardAdmissionKey(args),
    );
  } else if (decision.isAllowed && tabId.isNotEmpty) {
    _latchBoardAdmission(container, tabId, args);
  } else if (admission == DesktopBoardAdmission.pickedLink &&
      focus &&
      tabId.isNotEmpty) {
    container.read(pickedGameOfferProvider.notifier).state = (
      tabId: tabId,
      key: boardAdmissionKey(args),
    );
  }
  return tabId;
}

String _openBoardGameTabUnchecked(
  ProviderContainer container,
  BoardTabGameArgs args, {
  required bool reuseExisting,
  required bool focus,
  required bool replaceActive,
}) {
  final eventPlayerScope = args.eventPlayerScope;
  if (eventPlayerScope is EventPlayerBoardScope) {
    args = args.copyWith(
      label: eventPlayerScope.title,
      clearEventGamesKey: true,
    );
  }
  final tabsNotifier = container.read(desktopTabsProvider.notifier);
  final byTab = container.read(boardTabGameArgsByTabIdProvider);

  if (replaceActive && focus) {
    final activeId =
        tabsNotifier.navigateActive(TabKind.board, title: args.label) ??
        tabsNotifier.open(
          TabKind.board,
          title: args.label,
          reuseExisting: false,
        );
    tabsNotifier.rename(activeId, title: args.label);
    _putBoardGameArgs(container, activeId, args, previous: byTab[activeId]);
    return activeId;
  }

  if (reuseExisting && args.gameId != null) {
    for (final entry in byTab.entries) {
      if (entry.value.gameId == args.gameId &&
          entry.value.eventGamesContinuation?.signature ==
              args.eventGamesContinuation?.signature &&
          entry.value.eventPlayerScope?.toString() ==
              args.eventPlayerScope?.toString()) {
        if (focus) tabsNotifier.activate(entry.key);
        // Refresh args so changing PGN (live update arrived since first
        // open) sticks. Keeps the tab chip + board synced.
        _putBoardGameArgs(container, entry.key, args, previous: entry.value);
        return entry.key;
      }
    }
  }

  final tabId = tabsNotifier.open(
    TabKind.board,
    title: args.label,
    reuseExisting: false,
    focus: focus,
  );
  _putBoardGameArgs(container, tabId, args);
  return tabId;
}

void _putBoardGameArgs(
  ProviderContainer container,
  String tabId,
  BoardTabGameArgs args, {
  BoardTabGameArgs? previous,
}) {
  final previousGameId = previous?.gameId;
  final hasExistingFen = container.read(boardTabFenProvider).containsKey(tabId);
  final hasExistingSession = container
      .read(boardPaneSessionByTabIdProvider)
      .containsKey(tabId);
  if ((previous != null && previousGameId != args.gameId) ||
      (previous == null && (hasExistingFen || hasExistingSession))) {
    container.read(boardTabFenProvider.notifier).clear(tabId);
    container.read(boardPaneSessionByTabIdProvider.notifier).clear(tabId);
  }
  container.read(boardExplorerScopeByTabIdProvider.notifier).update((m) {
    if (!m.containsKey(tabId)) return m;
    final next = Map<String, BoardExplorerScope>.of(m)..remove(tabId);
    return next;
  });
  container
      .read(boardTabAttachedLibrarySaveOriginByTabIdProvider.notifier)
      .clear(tabId);
  container
      .read(boardTabGameArgsByTabIdProvider.notifier)
      .update((m) => <String, BoardTabGameArgs>{...m, tabId: args});
}

/// Opens a detached PGN (file picker, file drop, import preview) in its own
/// Board tab. Detached PGNs deliberately carry no `gameId`, so the Board pane
/// never subscribes them to a live broadcast row and repeated opens create
/// independent analysis tabs.
String openDetachedPgnTab(
  WidgetRef ref, {
  required String label,
  required String pgn,
  bool focus = true,
}) {
  final title = label.trim().isEmpty ? 'PGN' : label.trim();
  return openBoardGameTab(
    ref,
    BoardTabGameArgs(pgn: pgn, label: title, whiteName: '', blackName: ''),
    reuseExisting: false,
    focus: focus,
  );
}
