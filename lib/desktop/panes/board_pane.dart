import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/repository/gamebase/move_count_queue.dart';
import 'package:chessever/repository/library/library_game_event.dart';
import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/state/desktop_window_role.dart';
import 'package:chessever/desktop/repertoire/repertoire_actions.dart'
    show
        addRepertoirePosition,
        removeRepertoirePosition,
        savedRepertoirePosition;
import 'package:chessever/desktop/widgets/arrow_move_eval_labels.dart';
import 'package:chessever/desktop/widgets/on_screen_tours.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/auth/web_pgn_access.dart';
import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/desktop/state/desktop_web_board_position.dart';
import 'package:chessever/desktop/widgets/library/game_video_submission.dart';

import 'dart:async';

import 'package:chessever/desktop/auth/visitor_nudge.dart';
import 'package:chessever/desktop/auth/web_game_view.dart';

import 'dart:convert';

import '../state/event_player_board_games.dart';

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:chessever/utils/awarded_points.dart';
import 'package:chessever/utils/broadcast_game_date.dart';

import 'package:chessever/desktop/services/board_report_output.dart';
import 'package:chessever/desktop/services/board_save_boundary.dart';

import 'package:chessever/desktop/services/retained_local_pgn.dart';

import 'package:chessground/chessground.dart' as cg;
import 'package:clock/clock.dart';
import 'package:file_picker/file_picker.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart'
    show ValueListenable, kDebugMode, kIsWeb, listEquals, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:chessever/desktop/widgets/pgn_attribution_editor.dart';
import 'package:chessever/utils/event_title.dart';
import 'package:chessever/utils/pgn_time_control.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';
import 'package:chessever/web/shims/window_manager.dart' show DragToMoveArea;

import 'package:chessever/desktop/auth/desktop_explorer_access.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_explorer_state.dart';
import 'package:chessever/desktop/panes/board_editor_pane.dart';
import 'package:chessever/desktop/panes/player_score_card_pane.dart';
import 'package:chessever/desktop/services/board_pgn_clipboard.dart';
import 'package:chessever/desktop/services/board_pgn_paste.dart';
import 'package:chessever/desktop/services/board_pgn_insertion.dart';
import 'package:chessever/desktop/services/board_opening_metadata.dart';
import 'package:chessever/desktop/services/opening_page_link.dart';
import 'package:chessever/desktop/services/position_board.dart';
import 'package:chessever/desktop/services/board_tab_pgn_resolver.dart';
import 'package:chessever/desktop/services/board_unsaved_analysis_guard.dart';
import 'package:chessever/desktop/services/desktop_game_library_saver.dart';
import 'package:chessever/desktop/services/desktop_board_window_payload.dart';
import 'package:chessever/desktop/services/desktop_board_window_service.dart';
import 'package:chessever/desktop/services/desktop_picture_in_picture_channel.dart';
import 'package:chessever/desktop/services/web_picture_in_picture.dart';
import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart'
    show openDesktopAttachment;
import 'package:chessever/desktop/services/desktop_window.dart';
import 'package:chessever/desktop/services/engine/game_analysis_report.dart';
import 'package:chessever/desktop/services/engine/game_report_request_coordinator.dart'
    show gameReportHasFinalResult;
import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/local_pgn_performance_log.dart';
import 'package:chessever/screens/chessboard/game_review/classification_style.dart';
import 'package:chessever/screens/chessboard/utils/chessever_annotation.dart'
    hide mergeGameReportAnnotationsForGif;
import 'package:chessever/screens/chessboard/utils/chessever_report_stamp.dart'
    show kChesseverReportStampTag, withoutChesseverReportStamp;
import 'package:chessever/desktop/services/board_generated_move_edits.dart';
import 'package:chessever/desktop/services/local_library_game_updater.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/services/board_cut_previous_moves.dart';
import 'package:chessever/desktop/state/active_board_shortcuts.dart';
import 'package:chessever/desktop/widgets/desktop_board_access_gate.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/board_annotations.dart';
import 'package:chessever/desktop/state/board_analysis_preferences.dart';
import 'package:chessever/desktop/state/toby_panel.dart';
import 'package:chessever/desktop/services/toby/toby_prediction.dart';
import 'package:chessever/desktop/state/board_eval.dart';
import 'package:chessever/desktop/state/board_explorer_scope.dart';
import 'package:chessever/desktop/state/board_focus_mode.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/desktop/services/chessconnect/chessconnect_bridge.dart';
import 'package:chessever/desktop/services/chessconnect/chessconnect_sources.dart';
import 'package:chessever/desktop/widgets/chessconnect_slot.dart';
import 'package:chessever/desktop/services/board_analysis_recovery.dart';
import 'package:chessever/desktop/state/board_picture_in_picture_mode.dart';
import 'package:chessever/desktop/shell/side_boards.dart';
import 'package:chessever/desktop/state/board_split_view.dart';
import 'package:chessever/desktop/state/board_tab_fen.dart';
import 'package:chessever/desktop/state/board_tab_sound_mute.dart';
import 'package:chessever/desktop/state/cloud_library_refresh.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';

import 'package:chessever/desktop/state/local_chess_library.dart';
import 'package:chessever/desktop/state/pgn_intake.dart';
import 'package:chessever/desktop/state/raw_pgn_mode_sync.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/state/player_hover_rounds.dart';
import 'package:chessever/desktop/state/user_move_nags.dart';
import 'package:chessever/desktop/utils/mainline_annotation_index.dart';
import 'package:chessever/desktop/utils/notation_vertical_navigation.dart';
import 'package:chessever/repository/gamebase/collections/collection_copy_pgn.dart';
import 'package:chessever/repository/gamebase/collections/collection_copy_rules.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart'
    show exportGameToPgn;
import 'package:chessever/screens/chessboard/utils/pgn_external_compat.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/chessboard/provider/live_feed_catch_up.dart';

import 'package:chessever/desktop/state/broadcast_video_streams_provider.dart'
    show BroadcastVideoPreference, broadcastVideoSessionPreferencesProvider;
import 'package:chessever/desktop/state/broadcast_video_visibility_provider.dart'
    show broadcastVideoVisibilityProvider;
import 'package:chessever/desktop/widgets/broadcast_video_dock.dart';
import 'package:chessever/desktop/widgets/broadcast_video_panel.dart';
import 'package:chessever/desktop/widgets/compact_board_workspace.dart';
import 'package:chessever/desktop/state/event_rail_games.dart';
import 'package:chessever/desktop/state/phone_recent_games.dart';
import 'package:chessever/desktop/widgets/phone_game_layout.dart';
import 'package:chessever/desktop/widgets/phone_game_peek.dart';
import 'package:chessever/desktop/widgets/phone_notation_footer.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/services/play/play_from_here.dart';
import 'package:chessever/desktop/widgets/board_context_menu.dart';
import 'package:chessever/desktop/widgets/board_share_dialog.dart';
import 'package:chessever/desktop/widgets/board_unsaved_analysis_dialog.dart';
import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/desktop/widgets/board_annotation_layer.dart';
import 'package:chessever/desktop/widgets/board_resize_handle.dart';
import 'package:chessever/desktop/widgets/board_wheel_navigation.dart';
import 'package:chessever/desktop/widgets/board_3d/desktop_board_3d.dart';
import 'package:chessever/desktop/widgets/board_like_button.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/consultation_pair_name.dart';
import 'package:chessever/desktop/state/consultation_pairs_provider.dart';
import 'package:chessever/desktop/widgets/desktop_chess_board.dart';
import 'package:chessever/desktop/widgets/desktop_eval_bar.dart';
import 'package:chessever/desktop/widgets/editable_aware_shortcut_activator.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_header_icon_button.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/engine_panel.dart';
import 'package:chessever/desktop/widgets/toby/toby_bar.dart';
import 'package:chessever/desktop/widgets/toby/what_toby_thinks.dart';
import 'package:chessever/desktop/widgets/engine_pv_arrow_palette.dart';
import 'package:chessever/desktop/widgets/event_games_table.dart';
import 'package:chessever/desktop/widgets/event_info_popover.dart';
import 'package:chessever/desktop/widgets/library/library_save_to_folder_dialog.dart';
import 'package:chessever/desktop/widgets/move_navigation_bar.dart';
import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart';
import 'package:chessever/desktop/events/event_player_marks.dart'
    show PlayerForm;
import 'package:chessever/desktop/events/what_to_watch_provider.dart'
    show openGameFormsProvider;
import 'package:chessever/desktop/widgets/player_form_marks.dart';
import 'package:chessever/desktop/widgets/player_hover_preview.dart';
import 'package:chessever/desktop/widgets/player_score_card_view.dart'
    show EventPlayerGamesKey, eventPlayerGamesProvider;
import 'package:chessever/desktop/widgets/multi_board_strip.dart';
import 'package:chessever/desktop/widgets/resizable_split_view.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show openTournamentGameTab;
import 'package:chessever/desktop/widgets/variation_fork_chooser.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/player_backfill_provider.dart';
import 'package:chessever/desktop/services/archive_board_player.dart';
import 'package:chessever/desktop/state/collection_game_videos.dart';
import 'package:chessever/desktop/state/local_game_videos.dart';
import 'package:chessever/providers/game_video_sources_provider.dart';
import 'package:chessever/e2e/e2e_ids.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/library/library_repository.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/desktop/services/direct_broadcast_reconciler.dart';
import 'package:chessever/desktop/services/direct_broadcast_stream.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/provider/live_row_check.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_providers.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/chessboard/provider/lichess_move_annotations_provider.dart';
import 'package:chessever/screens/library/providers/library_folders_provider.dart';
import 'package:chessever/screens/library/utils/gamebase_pgn_builder.dart';
import 'package:chessever/screens/chessboard/widgets/nag_display.dart';
import 'package:chessever/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/standings/score_card_screen.dart'
    show
        scoreCardGamesContextProvider,
        scoreCardHasEventContextProvider,
        scoreCardPlayerProfileDataSourceProvider;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart'
    show selectedBroadcastModelProvider;
import 'package:chessever/services/lichess_move_annotations_service.dart';
import 'package:chessever/services/fide_photo_service.dart';
import 'package:chessever/utils/audio_player_service.dart';
import 'package:chessever/utils/date_time_provider.dart';
import 'package:chessever/utils/pgn_clock_utils.dart';
import 'package:fast_immutable_collections/fast_immutable_collections.dart'
    as fic;
import 'package:chessever/widgets/persistent_tab_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/broadcast_custom_scoring.dart'
    show formatBroadcastScore;

import 'package:chessever/utils/chess_title_utils.dart';
import 'package:chessever/utils/consultation_pairs.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';
import 'package:chessever/web/text_download.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';
import 'package:chessever/desktop/widgets/board_clock_capsule.dart';

// The corner grip and its drag maths now live with the Play pane's board too.
// Re-exported so existing board-pane callers and tests keep their entry point.
export 'package:chessever/desktop/widgets/board_resize_handle.dart'
    show desktopBoardResizeDragDelta;

/// First-use proportions for contextual games: games, board, analysis.
/// [ResizableSplitView] restores the unchanged persisted context key over
/// these values once the user has customized the workspace.
@visibleForTesting
const List<double> boardPaneContextInitialWeights = <double>[0.22, 0.53, 0.25];

/// Resolves the FEN whose Stockfish PV arrows should draw on the board.
/// Threat mode is an explicit request for the engine's threat arrows, so it
/// draws red threat arrows even when the normal arrow source is Toby or off.
@visibleForTesting
String? resolveBoardEngineArrowFen({
  required bool showEngineAnalysis,
  required bool threatActive,
  required BoardAnalysisArrows arrowSource,
  required String analysisFen,
}) {
  if (!showEngineAnalysis) return null;
  if (threatActive || arrowSource == BoardAnalysisArrows.stockfish) {
    return analysisFen;
  }
  return null;
}

/// Applies a recognized broadcast status to PGN metadata.
///
/// Missing or future server status values are intentionally ignored. A
/// transient unknown value must never turn a completed game back into `*`
/// while the position stream keeps advancing.
@visibleForTesting
Map<String, dynamic>? mergeRecognizedLiveStatusMetadata({
  required Map<String, dynamic> currentMetadata,
  required String? rawStatus,
}) {
  final status = GameStatus.fromString(rawStatus);
  if (status == GameStatus.unknown) return null;

  final isLive = status.isOngoing;
  final result = switch (status) {
    GameStatus.ongoing => '*',
    GameStatus.whiteWins => '1-0',
    GameStatus.blackWins => '0-1',
    GameStatus.draw => '1/2-1/2',
    GameStatus.unknown => throw StateError('Unknown status was filtered'),
  };
  final currentResult = currentMetadata['Result']?.toString().trim() ?? '';
  final currentIsLive = currentMetadata[ChessGame.metadataIsLiveKey] == true;
  if (currentResult == result && currentIsLive == isLive) return null;

  return Map<String, dynamic>.of(currentMetadata)
    ..['Result'] = result
    ..[ChessGame.metadataAllowMainlineExtensionKey] = !isLive
    ..[ChessGame.metadataIsLiveKey] = isLive;
}

/// Finalizes freshly parsed broadcast PGN metadata with the already accepted
/// live-row status.
///
/// Broadcast PGN headers can trail the row status by one delivery (for
/// example, a terminal row with `[Result "*"]`). The row has already passed
/// freshness arbitration before this helper is used, so its recognized status
/// wins while unknown/future values leave the PGN result untouched.
@visibleForTesting
Map<String, dynamic> finalizeBroadcastPgnMetadata({
  required Map<String, dynamic> parsedMetadata,
  required String? acceptedLiveStatus,
}) {
  final acceptedStatus = GameStatus.fromString(acceptedLiveStatus);
  final metadata =
      mergeRecognizedLiveStatusMetadata(
        currentMetadata: parsedMetadata,
        rawStatus: acceptedLiveStatus,
      ) ??
      Map<String, dynamic>.of(parsedMetadata);
  // `Result "*"` only means the PGN has no decided result. It does not prove
  // that a database/file snapshot is currently owned by a live broadcast.
  // Only an accepted live-row status may protect the tail from mainline edits.
  final isLive =
      acceptedStatus != GameStatus.unknown && acceptedStatus.isOngoing;
  metadata[ChessGame.metadataAllowMainlineExtensionKey] = !isLive;
  metadata[ChessGame.metadataIsLiveKey] = isLive;
  return metadata;
}

@visibleForTesting
bool isDatabaseBoardSnapshot(BoardTabGameArgs? args) {
  if (args == null) return false;
  return args.databaseTitle.trim().isNotEmpty ||
      args.databaseGames.isNotEmpty ||
      args.databaseGamesPagination != null ||
      args.databaseGamesContinuation != null ||
      args.librarySaveOrigin != null ||
      args.localOpeningTreeIndex != null ||
      args.localOpeningTreeTitle.trim().isNotEmpty ||
      args.enableLocalOpeningTreePicker ||
      args.hideLocalOpeningTreePicker;
}

@visibleForTesting
bool shouldUsePristineEventSourceForLibrarySave({
  required bool canSaveSource,
  required bool dirtySinceLoad,
  required bool hasUserNags,
  required bool hasCompletedReport,
  bool hasCommittedSave = false,
}) =>
    canSaveSource &&
    !hasCommittedSave &&
    !dirtySinceLoad &&
    !hasUserNags &&
    !hasCompletedReport;

/// Reconciles a list row's status with the decided result of the game's own
/// PGN.
///
/// List rows can carry a result that was computed separately from the moves
/// and has gone stale. A Gamebase row, for example, can keep its `W` result
/// code after a re-import corrected the PGN to `0-1`. When both sides are
/// finished and disagree, the PGN is the game's record and wins. An ongoing
/// row still wins over a decided PGN, because it protects a live tail until
/// realtime delivers the authoritative row.
@visibleForTesting
GameStatus? resolveSourceStatusAgainstPgnResult({
  required GameStatus? sourceGameStatus,
  required Object? parsedResult,
}) {
  if (sourceGameStatus == null || !sourceGameStatus.isFinished) {
    return sourceGameStatus;
  }
  final parsedStatus = GameStatus.fromString(parsedResult?.toString());
  return parsedStatus.isFinished ? parsedStatus : sourceGameStatus;
}

@visibleForTesting
String? resolveInitialBoardPgnLiveStatus({
  required String? acceptedLiveStatus,
  required bool isDatabaseSnapshot,
  required String? gameId,
  required GameStatus? sourceGameStatus,
  required Object? parsedResult,
}) {
  final accepted = acceptedLiveStatus?.trim();
  if (accepted != null &&
      accepted.isNotEmpty &&
      GameStatus.fromString(accepted) != GameStatus.unknown) {
    return accepted;
  }
  if (isDatabaseSnapshot || gameId == null || gameId.trim().isEmpty) {
    return null;
  }
  final parsedStatus = GameStatus.fromString(parsedResult?.toString());
  final resolvedSourceStatus = resolveSourceStatusAgainstPgnResult(
    sourceGameStatus: sourceGameStatus,
    parsedResult: parsedResult,
  );
  if (resolvedSourceStatus != null &&
      resolvedSourceStatus != GameStatus.unknown) {
    return resolvedSourceStatus.displayText;
  }
  if (parsedStatus != GameStatus.unknown) return parsedStatus.displayText;
  // A bound non-database game is broadcast-owned even if its initial row failed
  // to hydrate. Protect its tail until realtime delivers an authoritative row.
  return GameStatus.ongoing.displayText;
}

@visibleForTesting
bool shouldCanonicalizeBoardArgsPgn({
  required bool isDatabaseSnapshot,
  required bool restoredGameIsLive,
  required GameStatus? sourceGameStatus,
}) {
  if (isDatabaseSnapshot) return false;
  return restoredGameIsLive || sourceGameStatus == GameStatus.ongoing;
}

/// Chooses the monotonic base snapshot for a focused Board live packet.
///
/// A still-mounted card can retain an older base while navigation has already
/// hydrated fresher Board args. Always arbitrate those seeds before merging a
/// packet, otherwise an intermediate first row can pass against the older card
/// and move the Board, tab args, and clocks backwards.
@visibleForTesting
GamesTourModel? selectFreshestBoardLiveBase({
  required GamesTourModel? currentBase,
  required GamesTourModel? argsSeed,
}) {
  if (currentBase == null) return argsSeed;
  if (argsSeed == null) return currentBase;
  return selectFreshestNavigationGame(current: currentBase, incoming: argsSeed);
}

/// Whether a polled exact row carries anything the Board does not already
/// have. The REST safety poll runs even while the broadcast is simply quiet;
/// re-feeding an identical row would make the freshness arbiter open a
/// redundant exact-read confirmation every tick.
@visibleForTesting
bool liveUpdateCarriesNewGameData(
  GamesTourModel? current,
  LiveGameUpdate update,
) {
  if (current == null) return true;

  String normalized(String? value) => value?.trim() ?? '';
  final pgn = normalized(update.pgn);
  if (pgn.isNotEmpty && pgn != normalized(current.pgn)) return true;
  final fen = normalized(update.fen);
  if (fen.isNotEmpty && fen != normalized(current.fen)) return true;
  if (normalized(update.lastMove) != normalized(current.lastMove)) return true;
  final lastMoveTime =
      update.lastMoveTime == null
          ? null
          : DateTime.tryParse(update.lastMoveTime!);
  if (!sameLiveTimestampMs(lastMoveTime, current.lastMoveTime)) return true;
  final status = GameStatus.fromString(update.status);
  if (status != GameStatus.unknown && status != current.gameStatus) return true;
  if (update.lastClockWhite != null &&
      update.lastClockWhite!.round() != current.whiteClockSeconds) {
    return true;
  }
  if (update.lastClockBlack != null &&
      update.lastClockBlack!.round() != current.blackClockSeconds) {
    return true;
  }
  return false;
}

/// Whether a light read says that the game moved on from what the Board has.
@visibleForTesting
bool liveGameStateIsNews(GamesTourModel? current, LiveGameState state) {
  if (current == null) return true;
  if ((state.lastMove?.trim() ?? '') != (current.lastMove?.trim() ?? '')) {
    return true;
  }
  if (!sameLiveTimestampMs(
    DateTime.tryParse(state.lastMoveTime ?? ''),
    current.lastMoveTime,
  )) {
    return true;
  }
  final status = GameStatus.fromString(state.status);
  return status != GameStatus.unknown && status != current.gameStatus;
}

/// Whether the focused Board's REST safety poll may run for these args.
///
/// Broadcast rows only: a local database or saved-analysis tab owns its
/// snapshot, and a Gamebase/TWIC row has no Supabase live row to read.
@visibleForTesting
bool shouldRunLiveBoardSafetyPoll({
  required bool isForegroundTab,
  required String? gameId,
  required BoardTabGameArgs? args,
}) {
  if (!isForegroundTab || gameId == null || gameId.trim().isEmpty) {
    return false;
  }
  if (isDatabaseBoardSnapshot(args)) return false;
  final source = args?.sourceGame?.source;
  return source == null || source == GameSource.supabase;
}

/// Coalesces the safety read of every on-screen live board into one batched
/// query instead of one request per board: a light one 5 s after a board
/// opens and then every 10 s, and the whole row only of games that moved on.
@visibleForTesting
class LiveBoardSafetyPoller {
  LiveBoardSafetyPoller(this._readRepository);

  final GameStreamRepository Function() _readRepository;
  final Map<
    Object,
    ({
      String gameId,
      bool Function() isDue,
      bool Function(LiveGameState) isNews,
      void Function(LiveGameUpdate) onUpdate,
    })
  >
  _entries = {};
  final Map<String, DateTime> _askedAt = {};
  Timer? _timer;
  bool _disposed = false;

  /// The games being read, each with the read it waits for. Kept per game, so
  /// a read that never answers (the computer slept, the network changed)
  /// holds up nobody else.
  final Map<String, Object> _reading = {};

  static const Duration _readLimit = Duration(seconds: 10);
  static const Duration every = Duration(seconds: 10);

  VoidCallback register({
    required String gameId,
    required bool Function() isDue,
    required bool Function(LiveGameState) isNews,
    required void Function(LiveGameUpdate) onUpdate,
  }) {
    final token = Object();
    _entries[token] = (
      gameId: gameId,
      isDue: isDue,
      isNews: isNews,
      onUpdate: onUpdate,
    );
    _timer ??= Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_tick()),
    );
    return () {
      _entries.remove(token);
      if (!_entries.values.any((entry) => entry.gameId == gameId)) {
        _reading.remove(gameId);
        _askedAt.remove(gameId);
      }
      if (_entries.isEmpty) {
        _timer?.cancel();
        _timer = null;
      }
    };
  }

  Future<void> _tick() async {
    if (_disposed || _entries.isEmpty) return;
    final due = <Object, String>{};
    final gameIds = <String>{};
    final now = clock.now();
    for (final entry in _entries.entries) {
      final asked = _askedAt[entry.value.gameId];
      if (_reading.containsKey(entry.value.gameId) ||
          (asked != null && now.difference(asked).abs() < every) ||
          !entry.value.isDue()) {
        continue;
      }
      due[entry.key] = entry.value.gameId;
      gameIds.add(entry.value.gameId);
    }
    if (gameIds.isEmpty) return;
    final read = Object();
    for (final id in gameIds) {
      _reading[id] = read;
      _askedAt[id] = now;
    }
    try {
      final repository = _readRepository();
      final states = await repository
          .fetchLiveGameStates(gameIds)
          .timeout(_readLimit);
      if (_disposed) return;
      final changed = <String>{
        for (final entry in due.entries)
          if (states[entry.value] case final state?
              when _entries[entry.key]?.isNews(state) ?? false)
            entry.value,
      };
      if (changed.isEmpty) return;
      final updates = await repository
          .fetchCurrentLiveGameUpdates(changed.toList(growable: false))
          .timeout(_readLimit);
      if (_disposed || updates.isEmpty) return;
      for (final entry in due.entries) {
        final registered = _entries[entry.key];
        if (registered == null) continue;
        final update = updates[entry.value];
        if (update == null) continue;
        try {
          registered.onUpdate(update);
        } catch (_) {
          // One board's trouble must not keep the others from their moves.
        }
      }
    } catch (_) {
      // A transient safety read must not disturb the boards; the next tick
      // retries, and Realtime may recover first.
    } finally {
      _reading.removeWhere((_, waitsFor) => identical(waitsFor, read));
    }
  }

  void dispose() {
    _disposed = true;
    _entries.clear();
    _reading.clear();
    _askedAt.clear();
    _timer?.cancel();
    _timer = null;
  }
}

final liveBoardSafetyPollerProvider = Provider<LiveBoardSafetyPoller>((ref) {
  final poller = LiveBoardSafetyPoller(
    () => ref.read(gameStreamRepositoryProvider),
  );
  ref.onDispose(poller.dispose);
  return poller;
});

/// The Supabase `games.id` a server Game Analysis report for these args may be
/// stored on, or null when the tab is not showing a `games` row.
///
/// The same provenance rule as [shouldRunLiveBoardSafetyPoll]: only a tab
/// bound to a broadcast row has one. A local database, a saved analysis and a
/// Gamebase/TWIC row carry ids from other stores, and a scratch board or a
/// detached PGN has no id at all. The analysis service checks the game behind
/// the id is the one on the board, so a tab whose moves were replaced since
/// it was opened is ignored there rather than guarded against here.
@visibleForTesting
String? boardReportDatabaseGameId(BoardTabGameArgs? args) {
  final id = args?.gameId?.trim();
  if (id == null || id.isEmpty || isDatabaseBoardSnapshot(args)) return null;
  final source = args?.sourceGame?.source;
  return source == null || source == GameSource.supabase ? id : null;
}

/// [heldPositionReset] marks a packet whose incomplete reset the merge held
/// back. Its candidate equals [current], but it must still be confirmed
/// exactly: accepting it as a no-op would skip that read, and the raw row
/// would reach the board tree unconfirmed.
@visibleForTesting
bool shouldAcceptFocusedLiveCandidate({
  required GamesTourModel current,
  required GamesTourModel incoming,
  required bool serverConfirmedRegression,
  bool heldPositionReset = false,
}) {
  return serverConfirmedRegression ||
      (!heldPositionReset &&
          (current == incoming || shouldReplaceBaseGame(current, incoming)));
}

@visibleForTesting
enum BoardLiveUpdateDecision {
  applyDirectDelta,
  dropLateForBoard,
  applyToBoardOnly,
  syncAndApply,
}

/// Decides how the open board handles [update], judging "late" strictly
/// against what THIS board has applied ([boardAppliedPly], [boardAppliedTime]),
/// never against the shared `baseGameProvider` (which cards/stream can advance
/// ahead of the board's notation).
@visibleForTesting
BoardLiveUpdateDecision classifyBoardLiveUpdate({
  required LiveGameUpdate update,
  required int boardAppliedPly,
  required DateTime? boardAppliedTime,
  required String? lastAppliedPgn,
  required GamesTourModel? sharedBase,
  required bool streamProtected,
}) {
  if (update.isDirectStream) {
    return BoardLiveUpdateDecision.applyDirectDelta;
  }
  final dbPly = liveUpdateKnownPly(update);
  final dbStatus = GameStatus.fromString(update.status);
  final sharedFinished = sharedBase?.gameStatus.isFinished ?? false;

  if (dbPly != null && dbPly < boardAppliedPly) {
    if (streamProtected) return BoardLiveUpdateDecision.dropLateForBoard;
    return BoardLiveUpdateDecision.syncAndApply;
  }
  if (dbPly != null && dbPly > boardAppliedPly) {
    if (isLateDbUpdateComparedToBase(sharedBase, update)) {
      return BoardLiveUpdateDecision.applyToBoardOnly;
    }
    return BoardLiveUpdateDecision.syncAndApply;
  }
  if (dbPly != null && dbPly == boardAppliedPly) {
    // Item 11: never drop a terminal result due to null or older timestamp.
    if (dbStatus.isFinished && !sharedFinished) {
      return BoardLiveUpdateDecision.syncAndApply;
    }
    final incomingPgn = update.pgn?.trim();
    if (incomingPgn != null &&
        incomingPgn.isNotEmpty &&
        incomingPgn != lastAppliedPgn?.trim()) {
      if (isLateDbUpdateComparedToBase(sharedBase, update)) {
        return BoardLiveUpdateDecision.applyToBoardOnly;
      }
      return BoardLiveUpdateDecision.syncAndApply;
    }
    if (streamProtected && !dbStatus.isFinished) {
      final cmp = compareLiveTimestampsMs(
        DateTime.tryParse(update.lastMoveTime ?? ''),
        boardAppliedTime,
      );
      if (cmp != null && cmp < 0) {
        return BoardLiveUpdateDecision.dropLateForBoard;
      }
    }
  }
  return BoardLiveUpdateDecision.syncAndApply;
}

/// Blocker 1b: the open board's safety poll may rest ONLY while the direct
/// stream is alive AND this board has already applied the stream's ply.
@visibleForTesting
bool shouldRestBoardSafetyPoll({
  required bool streamAlive,
  required int? streamPly,
  required int boardAppliedPly,
  required bool hasAppliedPgn,
}) {
  return streamAlive &&
      streamPly != null &&
      boardAppliedPly >= streamPly &&
      hasAppliedPgn;
}

String? _canonicalBroadcastFenAtPly(ChessGame game, int canonicalPly) {
  if (canonicalPly == 0) return game.startingFen;
  if (canonicalPly > 0 && canonicalPly <= game.mainline.length) {
    return game.mainline[canonicalPly - 1].fen;
  }
  return null;
}

String? _resolvedLiveUpdatePositionKey(LiveGameUpdate row) {
  final pgn = row.pgn?.trim();
  if (pgn != null && pgn.isNotEmpty) {
    final snap = resolveFinalPositionFromPgn(pgn);
    if (snap != null) return directPositionKey(snap.fen);
  }
  return directPositionKey(row.fen);
}

/// Refuses a gap/correction REST read that is behind the board, ahead of the
/// direct stream, or carries a pre-takeback position. A read that is behind the
/// stream yet at or ahead of [boardAppliedPly] is accepted so kept direct moves
/// can complete it immediately.
@visibleForTesting
bool shouldApplyBoardGapRead({
  required LiveGameUpdate fetchedRow,
  required int? latestStreamPly,
  required bool streamAlive,
  required bool isCorrection,
  required String? expectedCorrectionFen,
  required int boardAppliedPly,
  String? latestStreamFen,
  List<DirectStreamMoveRecord> recentStreamMoves = const [],
}) {
  final fetchedPly = liveUpdateKnownPly(fetchedRow);
  final fetchedFenKey = _resolvedLiveUpdatePositionKey(fetchedRow);
  if (streamAlive && latestStreamPly != null) {
    if (fetchedPly == null || fetchedPly > latestStreamPly) {
      return false;
    }
    if (fetchedPly == latestStreamPly &&
        latestStreamFen != null &&
        fetchedFenKey != null &&
        directPositionKey(latestStreamFen) != fetchedFenKey) {
      return false;
    }
    if (fetchedFenKey != null) {
      for (final record in recentStreamMoves) {
        if (record.ply == fetchedPly &&
            record.fen != null &&
            directPositionKey(record.fen) != fetchedFenKey) {
          return false;
        }
      }
    }
    if (isCorrection) {
      if (expectedCorrectionFen != null &&
          fetchedFenKey != null &&
          directPositionKey(expectedCorrectionFen) == fetchedFenKey) {
        return true;
      }
      if (fetchedPly == latestStreamPly) {
        return latestStreamFen != null ||
            expectedCorrectionFen == null ||
            fetchedFenKey == null ||
            directPositionKey(expectedCorrectionFen) == fetchedFenKey;
      }
      return recentStreamMoves.any((record) => record.ply == fetchedPly + 1);
    }
    return fetchedPly >= boardAppliedPly;
  }
  return isCorrection || fetchedPly == null || fetchedPly >= boardAppliedPly;
}

/// Replays consecutive retained direct-stream moves starting at
/// `currentCanonicalPly + 1`. Stops on the first gap or rejected move and
/// returns `null` when no move could be appended.
@visibleForTesting
({
  ChessGame game,
  ChessMovePointer pointer,
  String canonicalBroadcastPgn,
  int appliedPly,
  int appendedCount,
  String? lastMoveTime,
  bool landedOnTip,
  bool wasAtMainlineTip,
  bool isLive,
})?
replayDirectMovesOntoBroadcastGame({
  required ChessGame currentGame,
  required int currentCanonicalPly,
  required ChessMovePointer currentPointer,
  required List<DirectStreamMoveRecord> recentMoves,
}) {
  var game = currentGame;
  var pointer = currentPointer;
  var ply = currentCanonicalPly;
  var appendedCount = 0;
  String? canonicalBroadcastPgn;
  String? lastMoveTime;
  var landedOnTip = false;
  var wasAtMainlineTip = false;
  var isLive = false;

  for (final record in recentMoves) {
    if (record.ply <= ply) continue;
    if (record.ply != ply + 1) break;
    final appended = tryAppendDirectMoveToBroadcastGame(
      currentGame: game,
      currentCanonicalPly: ply,
      delta: record.toLiveGameUpdate(),
      currentPointer: pointer,
    );
    if (appended == null) break;
    game = appended.game;
    pointer = appended.pointer;
    canonicalBroadcastPgn = appended.canonicalBroadcastPgn;
    ply = record.ply;
    appendedCount++;
    if (record.lastMoveTime != null) {
      lastMoveTime = record.lastMoveTime;
    }
    landedOnTip = appended.landedOnTip;
    wasAtMainlineTip = appended.wasAtMainlineTip;
    isLive = appended.isLive;
  }

  if (appendedCount == 0 || canonicalBroadcastPgn == null) return null;
  return (
    game: game,
    pointer: pointer,
    canonicalBroadcastPgn: canonicalBroadcastPgn,
    appliedPly: ply,
    appendedCount: appendedCount,
    lastMoveTime: lastMoveTime,
    landedOnTip: landedOnTip,
    wasAtMainlineTip: wasAtMainlineTip,
    isLive: isLive,
  );
}

class _PendingBoardGapFetch {
  _PendingBoardGapFetch({
    required this.gameId,
    required this.cancel,
    required this.isCorrection,
    required this.expectedCorrectionFen,
  });

  final String gameId;
  final void Function() cancel;
  bool isCorrection;
  String? expectedCorrectionFen;
}

/// Coordinates at most one in-flight gap/correction REST read per open board.
@visibleForTesting
class BoardDirectGapReadCoordinator {
  _PendingBoardGapFetch? _pending;

  bool request({
    required String gameId,
    required LiveGameUpdate trigger,
    required ({Future<LiveGameUpdate> answer, void Function() cancel}) Function(
      String gameId,
      LiveGameUpdate trigger,
    )
    ask,
    required bool Function() isStillActive,
    required int? Function() latestStreamPly,
    required String? Function() latestStreamFen,
    required bool Function() isStreamAlive,
    required List<DirectStreamMoveRecord> Function() recentStreamMoves,
    required int Function() boardAppliedPly,
    required void Function(LiveGameUpdate fetched, {required bool isCorrection})
    onAccepted,
  }) {
    final pending = _pending;
    if (pending != null && pending.gameId == gameId) {
      if (trigger.isDirectCorrection) {
        pending.isCorrection = true;
        pending.expectedCorrectionFen = trigger.fen;
      }
      return false;
    }
    if (pending != null) {
      pending.cancel();
      _pending = null;
    }
    final question = ask(gameId, trigger);
    final entry = _PendingBoardGapFetch(
      gameId: gameId,
      cancel: question.cancel,
      isCorrection: trigger.isDirectCorrection,
      expectedCorrectionFen: trigger.isDirectCorrection ? trigger.fen : null,
    );
    _pending = entry;
    unawaited(
      question.answer
          .then((fetched) {
            if (!isStillActive()) return;
            if (!shouldApplyBoardGapRead(
              fetchedRow: fetched,
              latestStreamPly: latestStreamPly(),
              latestStreamFen: latestStreamFen(),
              streamAlive: isStreamAlive(),
              isCorrection: entry.isCorrection,
              expectedCorrectionFen: entry.expectedCorrectionFen,
              recentStreamMoves: recentStreamMoves(),
              boardAppliedPly: boardAppliedPly(),
            )) {
              return;
            }
            onAccepted(fetched, isCorrection: entry.isCorrection);
          })
          .catchError((_) {})
          .whenComplete(() {
            if (identical(_pending, entry)) {
              _pending = null;
            }
          }),
    );
    return true;
  }

  void cancel() {
    _pending?.cancel();
    _pending = null;
  }
}

/// The first move of a reader's own [line] is now [played] in the game. Only
/// that move joins the main line; what the reader played on from there stays
/// their variation, hung on it.
ChessMove _playedFromReaderLine(ChessLine line, ChessMove played) {
  final first = line.first;
  final rest = line.sublist(1);
  return first.copyWith(
    clockTime: played.clockTime ?? first.clockTime,
    san: played.san,
    variations: <ChessLine>[if (rest.isNotEmpty) rest, ...?first.variations],
    overrideVariations: rest.isNotEmpty || first.variations != null,
  );
}

/// Appends one direct-stream move onto the board's canonical broadcast
/// mainline when `delta.directPly == currentCanonicalPly + 1`, `lm` is legal,
/// and the resulting FEN matches `delta.fen`. Preserves reader variations,
/// comments, and cursor, and exports a variation-stripped canonical PGN so a
/// later server PGN with clock comments reconciles cleanly.
@visibleForTesting
({
  ChessGame game,
  ChessMovePointer pointer,
  String canonicalBroadcastPgn,
  bool landedOnTip,
  bool wasAtMainlineTip,
  bool isLive,
})?
tryAppendDirectMoveToBroadcastGame({
  required ChessGame currentGame,
  required int currentCanonicalPly,
  required LiveGameUpdate delta,
  required ChessMovePointer currentPointer,
}) {
  if (!delta.isDirectStream || delta.isDirectCorrection) return null;
  if (delta.directPly != currentCanonicalPly + 1) return null;
  if (currentCanonicalPly < 0 ||
      currentGame.mainline.length < currentCanonicalPly) {
    return null;
  }
  final liveUci = delta.lastMove?.trim();
  final liveFen = delta.fen?.trim();
  if (liveUci == null ||
      liveUci.isEmpty ||
      liveFen == null ||
      liveFen.isEmpty) {
    return null;
  }

  final canonicalPrefix = currentGame.mainline.sublist(0, currentCanonicalPly);
  final plies = _pliesFromPath(currentGame.startingFen, canonicalPrefix);
  if (plies.length != currentCanonicalPly + 1) return null;
  final finalPosition = plies.last.position;
  final extraMove = Move.parse(liveUci);
  if (extraMove == null || !finalPosition.isLegal(extraMove)) return null;

  final made = finalPosition.makeSan(extraMove);
  final nextPosition = made.$1;
  if (_fenPositionKey(nextPosition.fen) != _fenPositionKey(liveFen)) {
    return null;
  }

  final clockSeconds =
      finalPosition.turn == Side.white
          ? delta.lastClockWhite
          : delta.lastClockBlack;
  final nextMove = ChessMove(
    num: finalPosition.fullmoves,
    fen: nextPosition.fen,
    san: made.$2,
    uci: extraMove.uci,
    turn:
        finalPosition.turn == Side.black
            ? ChessColor.black
            : ChessColor.white,
    clockTime:
        clockSeconds == null
            ? null
            : formatClockDisplayFromSeconds(clockSeconds.round()),
  );

  final oldPointerPath = _pathFromPointer(currentGame, currentPointer);
  final oldPointerUciPath = <String>[
    for (final move in oldPointerPath) move.uci,
  ];

  final updatedMainline = List<ChessMove>.of(canonicalPrefix);
  if (currentGame.mainline.length > currentCanonicalPly) {
    final localSuffix = currentGame.mainline.sublist(currentCanonicalPly);
    if (localSuffix.first.uci == extraMove.uci) {
      updatedMainline.add(_playedFromReaderLine(localSuffix, nextMove));
    } else if (currentCanonicalPly > 0) {
      final anchorIndex = currentCanonicalPly - 1;
      final anchor = updatedMainline[anchorIndex];
      updatedMainline[anchorIndex] = anchor.copyWith(
        variations: _mergeBroadcastVariations(
          oldVariations: <ChessLine>[localSuffix],
          freshVariations: anchor.variations,
        ),
        overrideVariations: true,
      );
      updatedMainline.add(nextMove);
    } else {
      updatedMainline.add(
        nextMove.copyWith(
          variations: <ChessLine>[localSuffix],
          overrideVariations: true,
        ),
      );
    }
  } else if (currentCanonicalPly > 0) {
    final anchorIndex = currentCanonicalPly - 1;
    final anchor = updatedMainline[anchorIndex];
    final variations = anchor.variations;
    final matchIndex =
        variations == null
            ? -1
            : variations.indexWhere(
              (line) => line.isNotEmpty && line.first.uci == extraMove.uci,
            );
    if (matchIndex >= 0) {
      final matched = variations![matchIndex];
      final remaining = <ChessLine>[
        for (var i = 0; i < variations.length; i++)
          if (i != matchIndex) variations[i],
      ];
      updatedMainline[anchorIndex] = anchor.copyWith(
        variations: remaining.isEmpty ? null : remaining,
        overrideVariations: true,
      );
      updatedMainline.add(_playedFromReaderLine(matched, nextMove));
    } else {
      updatedMainline.add(nextMove);
    }
  } else {
    updatedMainline.add(nextMove);
  }

  final status = delta.status?.trim();
  final apiStatus = GameStatus.fromString(status);
  final metadata =
      mergeRecognizedLiveStatusMetadata(
        currentMetadata: currentGame.metadata,
        rawStatus: status,
      ) ??
      Map<String, dynamic>.of(currentGame.metadata);
  final isLive =
      apiStatus == GameStatus.unknown
          ? currentGame.metadata[ChessGame.metadataIsLiveKey] == true
          : apiStatus.isOngoing;

  final updatedGame = currentGame
      .copyWith(metadata: metadata, mainline: updatedMainline)
      .rememberGameEndingPlyIndex(currentCanonicalPly);

  final canonicalOnlyMainline = <ChessMove>[
    for (final move in canonicalPrefix)
      ChessMove(
        num: move.num,
        fen: move.fen,
        san: move.san,
        uci: move.uci,
        turn: move.turn,
      ),
    ChessMove(
      num: nextMove.num,
      fen: nextMove.fen,
      san: nextMove.san,
      uci: nextMove.uci,
      turn: nextMove.turn,
    ),
  ];
  final canonicalBroadcastPgn = exportGameToPgn(
    ChessGame(
      gameId: currentGame.gameId,
      startingFen: currentGame.startingFen,
      metadata: metadata,
      mainline: canonicalOnlyMainline,
    ),
  );

  final wasAtMainlineTip =
      currentCanonicalPly == 0
          ? currentPointer.isEmpty
          : (currentPointer.length == 1 &&
              currentPointer.first == currentCanonicalPly - 1);
  ChessMovePointer newPointer;
  if (currentPointer.isEmpty && currentCanonicalPly > 0) {
    newPointer = const <int>[];
  } else if (wasAtMainlineTip) {
    newPointer = <int>[currentCanonicalPly];
  } else {
    newPointer = _pointerForLongestSurvivingUciPrefix(
      updatedGame,
      oldPointerUciPath,
    );
  }
  final landedOnTip =
      newPointer.length == 1 && newPointer.first == currentCanonicalPly;
  return (
    game: updatedGame,
    pointer: newPointer,
    canonicalBroadcastPgn: canonicalBroadcastPgn,
    landedOnTip: landedOnTip,
    wasAtMainlineTip: wasAtMainlineTip,
    isLive: isLive,
  );
}

@immutable
class BoardPlayerHeaderMetadata {
  const BoardPlayerHeaderMetadata({
    required this.name,
    required this.federation,
    required this.title,
    required this.rating,
    required this.fideId,
  });

  final String name;
  final String federation;
  final String title;
  final int rating;
  final int? fideId;
}

/// Resolves one Board player header without letting lagging PGN tags mask a
/// correction already accepted from the canonical live `games.players` row.
@visibleForTesting
BoardPlayerHeaderMetadata resolveBoardPlayerHeaderMetadata({
  required PlayerCard? sourcePlayer,
  required bool sourceIsAuthoritative,
  required String pgnName,
  required String pgnFederation,
  required String pgnTitle,
  String pgnOpponentTitle = '',
  required int pgnRating,
  required int pgnFideId,
  required String fallbackName,
  required String fallbackFederation,
  required String fallbackTitle,
  required int fallbackRating,
  required int? fallbackFideId,
}) {
  final sourceName = sourcePlayer?.name.trim() ?? '';
  final sourceCountryCode = sourcePlayer?.countryCode.trim() ?? '';
  final sourceFederation = sourcePlayer?.federation.trim() ?? '';
  final sourceTitle = sourcePlayer?.title.trim() ?? '';
  final sourceRating = sourcePlayer?.rating ?? 0;
  final sourceFideId = sourcePlayer?.fideId;
  if (sourcePlayer != null && sourceIsAuthoritative) {
    return BoardPlayerHeaderMetadata(
      name:
          sourceName.isNotEmpty
              ? sourceName
              : (pgnName.isNotEmpty ? pgnName : fallbackName),
      federation:
          sourceCountryCode.isNotEmpty ? sourceCountryCode : sourceFederation,
      title: sourceTitle,
      rating: sourceRating,
      fideId: (sourceFideId ?? 0) > 0 ? sourceFideId : null,
    );
  }
  return BoardPlayerHeaderMetadata(
    name:
        sourceName.isNotEmpty
            ? sourceName
            : (pgnName.isNotEmpty ? pgnName : fallbackName),
    federation:
        sourceCountryCode.isNotEmpty
            ? sourceCountryCode
            : (sourceFederation.isNotEmpty
                ? sourceFederation
                : (pgnFederation.isNotEmpty
                    ? pgnFederation
                    : fallbackFederation)),
    // The title held when the game was played: the game's own tags outrank
    // the list row, whose title is the player's today. A tag only for the
    // opponent means this side was untitled then (see
    // ChessTitleUtils.gameTimeTitle); no tags at all fall back as before.
    title:
        ChessTitleUtils.normalize(pgnTitle).isNotEmpty
            ? ChessTitleUtils.normalize(pgnTitle)
            : ChessTitleUtils.normalize(pgnOpponentTitle).isNotEmpty
            ? ''
            : (sourceTitle.isNotEmpty ? sourceTitle : fallbackTitle),
    rating:
        sourceRating > 0
            ? sourceRating
            : (pgnRating > 0 ? pgnRating : fallbackRating),
    fideId:
        (sourceFideId ?? 0) > 0
            ? sourceFideId
            : (pgnFideId > 0 ? pgnFideId : fallbackFideId),
  );
}

const _boardSizePreferenceKey = 'desktop_board_size_px_v1';
const _defaultDesktopBoardSize = kDesktopBoardDefaultSize;
const _minDesktopBoardSize = kDesktopBoardMinSize;
const _maxDesktopBoardSize = kDesktopBoardMaxSize;
const _focusButtonSize = 32.0;
const _resizeHandleSize = kDesktopBoardResizeHandleSize;
const _boardFocusBoardWeight = 0.60;
const _boardFocusRightPaneWeight = 0.40;
const _boardAreaPadding = 16.0;
const _boardFocusPadding = 10.0;

/// Board column width past which extra width is dead space around the board.
///
/// It is the width the board takes when only the height limits it: the
/// user's preferred size (or the default), capped by [vLimit], the height
/// left after the player rows. Mirrors the sizing in `_BoardArea`.
@visibleForTesting
double desktopBoardColumnFitWidth({
  required double vLimit,
  required double? sizePreference,
  required bool focusMode,
  required double evalBarReservation,
  required double outerPadding,
  double tobyBarReservation = 0,
}) {
  final height = math.max(0.0, vLimit);
  final preferred =
      focusMode
          ? math.min(height, _maxDesktopBoardSize)
          : (sizePreference ?? math.min(height, _defaultDesktopBoardSize));
  final board =
      preferred
          .clamp(
            math.min(_minDesktopBoardSize, height),
            math.min(height, _maxDesktopBoardSize),
          )
          .toDouble();
  return (board + evalBarReservation + tobyBarReservation + outerPadding * 2)
      .ceilToDouble();
}

/// The last full-toolbar and board-fit widths any Board pane measured. A
/// newly opened tab starts from them, so its first frame is already sized
/// instead of shifting once its own measurements arrive.
double? _lastAnalysisToolbarWidth;
double? _lastBoardColumnFitWidth;

final _desktopBoardPlayerPhotoProvider = FutureProvider.autoDispose
    .family<String?, int>(
      (ref, fideId) => FidePhotoService.getPhotoUrlOrNull('$fideId'),
    );

/// Whether a board shows its Stockfish eval bar. The watching board and the
/// play board share this rule.
bool shouldShowDesktopBoardEvalBar(
  EngineSettings settings, [
  BoardAnalysisPreferences preferences = const BoardAnalysisPreferences(),
]) => !preferences.paused && preferences.stockfishBar(settings);

/// Whether a board shows the Toby bar on its right: Toby on (the account's
/// switch), the reader's bar setting (both on by default, for everyone) and
/// a game Toby can read ([variant]). Independent of the engine: Toby is not
/// Stockfish. Decided from settings and the game alone, never from whether
/// a reading has arrived, so a reading never moves the board.
bool shouldShowDesktopBoardTobyBar(
  EngineSettings settings,
  String? variant, [
  BoardAnalysisPreferences preferences = const BoardAnalysisPreferences(),
]) =>
    !preferences.paused &&
    preferences.tobyEnabled &&
    settings.showTobyBar &&
    tobyReadsVariant(variant);

enum _ReportReveal {
  /// Never asked for in this tab, or closed by the reader.
  closed,

  /// The reader asked for this game's report, or it was found while passing.
  shown,

  /// The reader moved here with a report open: look for an existing one.
  looking,

  /// Moved here with a report open, and this game has none.
  absent,
}

/// Which game's report the reader sees. Pressing Report asks for it, and only
/// that may start an analysis. Moving on to another game with a report open
/// only looks for one that exists: found, it is shown; missing, nothing is.
@visibleForTesting
@immutable
class GameReportRevealState {
  const GameReportRevealState({this.gameFingerprint, bool isVisible = false})
    : _reveal = isVisible ? _ReportReveal.shown : _ReportReveal.closed,
      _keepsSpace = isVisible;

  const GameReportRevealState._(
    this.gameFingerprint,
    this._reveal, {
    bool keepsSpace = false,
  }) : _keepsSpace = keepsSpace;

  final Object? gameFingerprint;
  final _ReportReveal _reveal;

  /// Whether the report's space stays open. While looking it does only when a
  /// report was on screen just before, so the board never jumps.
  final bool _keepsSpace;

  GameReportRevealState activate(Object fingerprint) {
    if (gameFingerprint == fingerprint) return this;
    if (gameFingerprint == null || _reveal == _ReportReveal.closed) {
      return GameReportRevealState._(
        fingerprint,
        _reveal,
        keepsSpace: _keepsSpace,
      );
    }
    return GameReportRevealState._(
      fingerprint,
      _ReportReveal.looking,
      keepsSpace: _keepsSpace,
    );
  }

  /// The same game was opened again in this tab: the next [activate] keeps
  /// what the reader asked for.
  GameReportRevealState reopened() =>
      GameReportRevealState._(null, _reveal, keepsSpace: _keepsSpace);

  /// Another account is reading: what it may see has to be looked up again.
  GameReportRevealState lookAgain() =>
      _reveal == _ReportReveal.closed
          ? this
          : GameReportRevealState._(
            gameFingerprint,
            _ReportReveal.looking,
            keepsSpace: _keepsSpace,
          );

  /// The answer to [isLookingFor]. Ignored once the reader moved on or asked.
  GameReportRevealState settle(Object fingerprint, {required bool exists}) {
    if (!isLookingFor(fingerprint)) return this;
    return GameReportRevealState._(
      fingerprint,
      exists ? _ReportReveal.shown : _ReportReveal.absent,
      keepsSpace: exists,
    );
  }

  GameReportRevealState show() => GameReportRevealState._(
    gameFingerprint,
    _ReportReveal.shown,
    keepsSpace: true,
  );

  /// The Report button: closes an open report, else asks for this game's.
  GameReportRevealState toggle() => _keepsSpace ? close() : show();

  /// Nothing came of asking: only the Report button is left.
  GameReportRevealState close() =>
      GameReportRevealState(gameFingerprint: gameFingerprint);

  bool isVisibleFor(Object fingerprint) =>
      _reveal == _ReportReveal.shown && gameFingerprint == fingerprint;

  bool isLookingFor(Object fingerprint) =>
      _reveal == _ReportReveal.looking && gameFingerprint == fingerprint;

  bool keepsSpaceFor(Object fingerprint) =>
      _keepsSpace && gameFingerprint == fingerprint;
}

/// Whether the board notation ladder should paint the active-move highlight.
///
/// Notation stays mounted in the right-rail stack when Explorer or Games is
/// open (`rightRailActivePage` 1 or 2). Coupling highlight to "notation page
/// only" (`page == 0`) blanked the cursor as soon as the user tapped Open
/// Explorer even though the board move pointer was still intact.
@visibleForTesting
bool shouldShowNotationActiveHighlight({required int rightRailActivePage}) {
  // Intentionally ignore [rightRailActivePage]: keep the selection visible
  // for every right-rail page while the notation ladder remains on screen.
  return true;
}

/// The single engine target for the visible board position.
///
/// Threat analysis is a null-move probe, so every engine surface must query
/// the same opposite-side-to-move FEN. A null move is illegal while the side
/// to move is in check; in that case we deliberately fall back to normal
/// analysis and keep normal PV play available.
@visibleForTesting
class ActiveBoardEvalTarget {
  const ActiveBoardEvalTarget({required this.fen, required this.isThreatProbe});

  final String fen;
  final bool isThreatProbe;

  bool get canPlayPv => !isThreatProbe;
}

@visibleForTesting
ActiveBoardEvalTarget activeBoardEvalTarget({
  required String fen,
  required bool threatMode,
  required bool isCheck,
}) {
  if (!threatMode || isCheck) {
    return ActiveBoardEvalTarget(fen: fen, isThreatProbe: false);
  }

  final threatFen = threatFenForBoardEval(fen);
  return ActiveBoardEvalTarget(
    fen: threatFen,
    // Keep malformed FEN input on the ordinary path rather than presenting a
    // disabled PV UI for a probe that could not be formed.
    isThreatProbe: threatFen != fen,
  );
}

/// The board behind [captureKey] as PNG bytes, exactly as it stands on screen:
/// theme, orientation, arrows and marks. The player rows, the evaluation bar
/// and the Toby bar are outside its boundary. A board smaller than its place on
/// the share picture is drawn finer, so it never comes out blurred.
Future<Uint8List?> captureDesktopBoardShareImage(
  GlobalKey captureKey, {
  required double pixelRatio,
}) async {
  final renderObject = captureKey.currentContext?.findRenderObject();
  if (renderObject is! RenderRepaintBoundary) return null;

  final image = await renderObject.toImage(
    pixelRatio: math.max(pixelRatio, 960 / renderObject.size.width),
  );
  try {
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

@visibleForTesting
bool shouldEnterBoardFocusAfterResize({
  required double requestedSize,
  required bool grewPastResizeLimit,
  required bool isAlreadyFocused,
}) {
  return false;
}

@visibleForTesting
bool shouldApplyEmptyBoardArgsSeed({
  required bool hasRestoredSession,
  required bool hasCurrentMoves,
  required bool dirtySinceLoad,
  required String? loadedFrom,
}) {
  if (!hasRestoredSession) return true;
  if (hasCurrentMoves || dirtySinceLoad) return false;
  final source = loadedFrom?.trim();
  return source == null || source.isEmpty;
}

bool shouldConfirmBoardTabCloseForLocalNotationEdits({
  required bool dirtySinceLoad,
  required String currentPgn,
  required String? lastAppliedPgn,
  String? lastSavedAnalysisPgn,
}) {
  return shouldConfirmBoardAnalysisDiscard(
    dirtySinceLoad: dirtySinceLoad,
    currentPgn: currentPgn,
    lastAppliedPgn: lastAppliedPgn,
    lastSavedAnalysisPgn: lastSavedAnalysisPgn,
  );
}

@visibleForTesting
bool shouldPersistHydratedBoardTabPgn({
  required String hydratedTabId,
  required BoardTabGameArgs? currentArgs,
  required String expectedGameId,
}) {
  final tabId = hydratedTabId.trim();
  final currentGameId = currentArgs?.gameId?.trim();
  final expected = expectedGameId.trim();
  return tabId.isNotEmpty &&
      currentArgs != null &&
      currentGameId != null &&
      currentGameId.isNotEmpty &&
      currentGameId == expected;
}

@visibleForTesting
bool shouldApplyHydratedBoardTabPgn({
  required String? activeTabId,
  required String hydratedTabId,
}) {
  return activeTabId != null && activeTabId == hydratedTabId;
}

@visibleForTesting
bool shouldPlaySoundForBoardMove({
  required bool soundGateAllows,
  bool suppressSound = false,
}) {
  return soundGateAllows && !suppressSound;
}

@visibleForTesting
bool shouldClearBoardAnnotationsForBoardAreaClick({
  required Offset localPosition,
  required Size contentSize,
  required double boardSize,
  required double boardWithBar,
  required double topRowHeight,
  required double bottomRowHeight,
  required double headerGap,
}) {
  if (boardSize <= 0 || boardWithBar <= 0) return false;
  if (contentSize.width <= 0 || contentSize.height <= 0) return false;

  final columnHeight =
      topRowHeight + headerGap + boardSize + headerGap + bottomRowHeight;
  final columnTop = math.max(0.0, (contentSize.height - columnHeight) / 2);
  final boardTop = columnTop + topRowHeight + headerGap;

  // A primary-button click anywhere in the board's vertical band — the 8x8
  // squares, the eval-bar reservation, and the side margins level with the
  // board — sweeps every user-drawn arrow/circle (Lichess / Chess.com
  // convention). The ancestor Listener does not consume the event, so a click
  // that lands on a square still reaches chessground to select / move the
  // piece. The player-header and control rows above and below the band are
  // excluded so clicking a name or button never wipes annotations.
  final boardBandRect = Rect.fromLTWH(
    0,
    boardTop - headerGap,
    contentSize.width,
    boardSize + headerGap * 2,
  );

  return boardBandRect.contains(localPosition);
}

@visibleForTesting
({
  bool hasHeaders,
  double topRowHeight,
  double bottomRowHeight,
  double headerGapTotal,
  double outerPadding,
})
computeBoardAreaChromeMetrics({
  required bool focusMode,
  required bool hasPlayerInfo,
  bool compact = false,
}) {
  final hasHeaders = focusMode || hasPlayerInfo;
  final headerHeight =
      compact ? kPhoneBoardPlayerHeight : _BoardArea.headerHeight;
  final topRowHeight =
      hasHeaders ? headerHeight : (compact ? 0.0 : _focusButtonSize);
  final bottomRowHeight =
      hasHeaders ? headerHeight : (compact ? 0.0 : _resizeHandleSize);
  return (
    hasHeaders: hasHeaders,
    topRowHeight: topRowHeight,
    bottomRowHeight: bottomRowHeight,
    headerGapTotal: (compact ? kPhoneBoardPlayerGap : _BoardArea.headerGap) * 2,
    outerPadding:
        compact
            ? kPhoneBoardPadding
            : (focusMode ? _boardFocusPadding : _boardAreaPadding),
  );
}

/// Self-contained desktop board pane.
///
/// Holds its own move history (a `Position` per ply plus the SAN move that
/// produced it) so the user can play moves freely with mouse or keyboard
/// and step through them with the arrow bar / arrow keys. This pane is the
/// drag-to-play demo asked for; it stays standalone so subsequent
/// iterations can replace it with a wrapper around the live broadcast
/// state without breaking shell navigation.
///
/// Why not reuse the mobile screen directly: that screen is 14k lines and
/// hard-codes `PieceShiftMethod.tapTwoSquares` plus PageView swipes, and
/// the phone app still uses it, so desktop wraps and replaces rather than
/// editing mobile widgets in place.
class BoardPane extends ConsumerWidget {
  const BoardPane({super.key, this.tabId});

  final String? tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeTabId =
        tabId ?? ref.watch(desktopTabsProvider.select((s) => s.activeId));

    if (activeTabId == null) {
      return const _BoardPaneContent();
    }

    return ProviderScope(
      key: ValueKey<String>('board-explorer-scope:$activeTabId'),
      overrides: [
        gamebaseExplorerProvider.overrideWith(
          (ref) => GamebaseExplorerNotifier(
            ref,
            accessCheck:
                (state, advance) =>
                    desktopExplorerFetchAllowed(ref.read, state, advance),
          ),
        ),
        appliedBoardExplorerScopeKeyProvider.overrideWith((ref) => null),
      ],
      // Admission is per game lifetime: a locked game never builds the board
      // content (no PGN hydrate, stream or engine), an admitted one is never
      // unmounted by an entitlement change.
      child: DesktopBoardAccessGate(
        tabId: activeTabId,
        child:
            kIsWeb
                ? VisitorNudgeHost(
                  tabId: activeTabId,
                  child: WebGameView(
                    tabId: activeTabId,
                    child: _BoardPaneContent(tabId: activeTabId),
                  ),
                )
                : _BoardPaneContent(tabId: activeTabId),
      ),
    );
  }
}

/// Hosts the Board pane's panes, and steps aside when there is only one.
///
/// Picture-in-picture hides the games rail (via focus mode) and the analysis
/// rail, so the Board is the only child left. `ResizableSplitView` requires at
/// least two — it has nothing to divide otherwise — and asserts. That assert
/// fires in debug and profile builds, which is every `flutter run`, so PiP was
/// a red screen for anyone developing or testing against a non-release build.
///
/// Release builds strip asserts, so this was never a crash for shipped users;
/// there the split simply rendered one child with no gutter. The single-child
/// path is meaningless either way, so bypass the splitter instead of relaxing
/// its invariant: a divider between one pane and nothing is not a thing, and
/// the assert is worth keeping for every other caller.
///
/// The controller is left unattached while bypassed. That is safe by design —
/// every `ResizableSplitViewController` method is a no-op until a view mounts
/// — so the focus-mode `setFraction` and the board-size `setSize` calls simply
/// do nothing in PiP, where there is no neighbour to redistribute into.
class _BoardPaneSplitView extends StatelessWidget {
  const _BoardPaneSplitView({
    required this.controller,
    required this.storageKey,
    required this.children,
    required this.analysisToolbarWidth,
    required this.boardColumnFitWidth,
    required this.buildBroadcastVideo,
    required this.broadcastVideoConfig,
    required this.canDockBroadcastVideo,
    required this.buildCompactBroadcastVideo,
    this.compactWatchTrigger,
    this.onCompactAddVideo,
    required this.compact,
    required this.gameId,
    this.phoneChrome,
    this.shared,
    this.stackedFlag,
  });

  /// The phone game view's bars; null keeps the compact section tabs.
  final PhoneGameChrome? phoneChrome;

  final ResizableSplitViewController controller;
  final String? storageKey;
  final List<SplitChild> children;
  final Widget Function(double? maxPlayerHeight) buildBroadcastVideo;
  final Object broadcastVideoConfig;
  final bool canDockBroadcastVideo;
  final CompactBoardVideoBuilder buildCompactBroadcastVideo;
  final ValueListenable<int>? compactWatchTrigger;
  final VoidCallback? onCompactAddVideo;
  final bool compact;
  final String? gameId;

  /// Non-null while other boards share the screen: the board keeps only its
  /// lines under it, and its games list opens on demand.
  final ({bool railOpen, VoidCallback onOpenRail})? shared;

  /// Told after each layout whether the panes are stacked.
  final _StackedFlag? stackedFlag;

  /// Width at which the Analysis rail's bottom strip shows every control.
  final ValueListenable<double?> analysisToolbarWidth;

  /// Board column width past which the column is dead space around the board.
  final ValueListenable<double?> boardColumnFitWidth;

  @override
  Widget build(BuildContext context) {
    // The Board child is unconditional today, so an empty list would mean the
    // caller stopped building the board at all. Render nothing rather than
    // handing an empty list to the splitter's own assert.
    if (children.isEmpty) return const SizedBox.shrink();
    if (children.length == 1) return children.single.child;
    if (compact) {
      stackedFlag?.value = true;
      final chrome = phoneChrome;
      if (chrome != null) {
        return PhoneGameLayout(
          gameId: gameId,
          chrome: chrome,
          board: children.firstWhere((child) => child.label == 'Board').child,
          analysis:
              children.firstWhere((child) => child.label == 'Analysis').child,
          games:
              children
                  .where((child) => child.label == 'Games')
                  .firstOrNull
                  ?.child,
          buildVideo: buildCompactBroadcastVideo,
          watchTrigger: compactWatchTrigger,
        );
      }
      return CompactBoardWorkspace(
        gameId: gameId,
        board: children.firstWhere((child) => child.label == 'Board').child,
        moves: children.firstWhere((child) => child.label == 'Analysis').child,
        games:
            children
                .where((child) => child.label == 'Games')
                .firstOrNull
                ?.child,
        buildVideo: buildCompactBroadcastVideo,
        onAddVideo: onCompactAddVideo,
        watchTrigger: compactWatchTrigger,
      );
    }

    if (shared case final shared?) {
      stackedFlag?.value = false;
      final games =
          children.where((child) => child.label == 'Games').firstOrNull;
      final tools =
          children.where((child) => child.label == 'Analysis').firstOrNull;
      return Row(
        key: const ValueKey('board-shared-screen'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (games != null && !shared.railOpen)
            CollapsedPaneStrip(
              label: 'Games',
              icon: Icons.view_list_rounded,
              onExpand: shared.onOpenRail,
            ),
          // Out of sight both panels live on: the list carries the board on to
          // the next round and game, the analysis panel runs the Game Report
          // and Toby's arrows. The analysis never shows beside other boards.
          if (games != null)
            _FoldedPanel(
              key: const ValueKey('shared-games'),
              open: shared.railOpen,
              width: multiBoardRailWidth,
              child: games.child,
            ),
          Expanded(
            child: children.firstWhere((child) => child.label == 'Board').child,
          ),
          if (tools != null)
            _FoldedPanel(
              key: const ValueKey('shared-analysis'),
              open: false,
              width: 348,
              child: tools.child,
            ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final besideGames =
            children.first.label == 'Games' &&
            shouldStackAnalysisBesideGames(constraints.biggest);
        final stack = besideGames || shouldStackBoardPane(constraints.maxWidth);
        Widget dock(Widget content) => BroadcastVideoDock(
          inGamesRail:
              canDockBroadcastVideo &&
              !stack &&
              children.first.label == 'Games',
          railHeight: constraints.maxHeight,
          buildPlayer: buildBroadcastVideo,
          config: broadcastVideoConfig,
          child: content,
        );
        if (besideGames) {
          stackedFlag?.value = true;
          final main = [
            for (final child in children)
              if (child.label != 'Games') child,
          ];
          final stage =
              main.length == 1
                  ? main.single.child
                  : Column(
                    children: [
                      Expanded(flex: 60, child: main.first.child),
                      const SizedBox(height: 8),
                      Expanded(flex: 40, child: main.last.child),
                    ],
                  );
          if (children.first.label != 'Games') return dock(stage);
          return dock(
            ResizableSplitView(
              key: const ValueKey('board-beside-games'),
              axis: Axis.horizontal,
              controller: controller,
              storageKey:
                  storageKey == null ? null : '$storageKey.beside-games',
              children: [
                children.first,
                SplitChild(
                  minSize: 380,
                  initialWeight: .76,
                  label: 'Board',
                  dismissible: false,
                  child: stage,
                ),
              ],
            ),
          );
        }
        // Too narrow for the panes side by side (their minimums alone are
        // ~660 px), as in a phone-width browser window: stack the board over
        // the notation and engine, and leave the games list out.
        stackedFlag?.value = stack;
        if (stack) {
          final stacked = [
            for (final child in children)
              if (child.label != 'Games') child,
          ];
          if (stacked.length == 1) return dock(stacked.single.child);
          return dock(
            ResizableSplitView(
              key: const ValueKey('board-pane-stacked'),
              axis: Axis.vertical,
              controller: controller,
              storageKey: storageKey == null ? null : '$storageKey.stacked',
              children: stacked,
            ),
          );
        }
        return dock(
          ListenableBuilder(
            listenable: Listenable.merge([
              analysisToolbarWidth,
              boardColumnFitWidth,
            ]),
            builder:
                (context, _) => ResizableSplitView(
                  key: const ValueKey('board-pane-horizontal'),
                  axis: Axis.horizontal,
                  controller: controller,
                  storageKey: storageKey,
                  children: _sizedToContent(children),
                ),
          ),
        );
      },
    );
  }

  /// Widens the Analysis rail until its bottom strip shows every control,
  /// whatever the window size. It takes only space nobody uses: the board
  /// column's width past its board, then the games rail's width above its
  /// minimum. The board never shrinks for it, so on a small window the board
  /// keeps priority and the strip wraps its controls onto additional rows.
  /// Weight-only until both widths have been measured.
  List<SplitChild> _sizedToContent(List<SplitChild> children) {
    final toolbarWidth = analysisToolbarWidth.value;
    final boardFitWidth = boardColumnFitWidth.value;
    if (toolbarWidth == null || boardFitWidth == null) return children;
    return [
      for (final child in children)
        switch (child.label) {
          'Board' => child.withSizing(spareAbove: boardFitWidth),
          'Analysis' => child.withSizing(comfortableSize: toolbarWidth),
          _ => child,
        },
    ];
  }
}

/// A panel that stays alive while it is folded: not painted, not laid out
/// anew, out of reach of the keyboard.
class _FoldedPanel extends StatelessWidget {
  const _FoldedPanel({
    super.key,
    required this.open,
    required this.width,
    required this.child,
  });

  final bool open;
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => Offstage(
    offstage: !open,
    child: SizedBox(
      width: width,
      child: TickerMode(
        enabled: open,
        child: FreezeLayoutWhenHidden(
          frozen: !open,
          child: ExcludeFocus(excluding: !open, child: child),
        ),
      ),
    ),
  );
}

const double _kBoardPaneStackedWidth = 660;

/// Whether the Board pane's last layout stacked its panes. A plain holder,
/// not a notifier: only callbacks read it, nothing rebuilds from it.
class _StackedFlag {
  bool value = false;
}

/// Whether a standalone board is too narrow for side-by-side notation.
@visibleForTesting
bool shouldStackBoardPane(double width) => width < _kBoardPaneStackedWidth;

/// On a tall tablet there is room for a games rail and the board, but not
/// the three side-by-side minima (220 + 380 + 280) and their dividers.
/// Phone layouts return before the desktop split is measured.
@visibleForTesting
bool shouldStackAnalysisBesideGames(Size size) =>
    size.width >= 600 && size.width < 900 && size.height >= 620;

class _BoardPaneContent extends HookConsumerWidget {
  const _BoardPaneContent({this.tabId});

  final String? tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compactWeb = isCompactWebLayout(context);
    final activeTabId =
        tabId ?? ref.watch(desktopTabsProvider.select((s) => s.activeId));
    final isForegroundTab =
        activeTabId != null &&
        ref.watch(
          desktopTabsProvider.select((state) => state.activeId == activeTabId),
        );
    final isForegroundTabRef = useRef(isForegroundTab);
    isForegroundTabRef.value = isForegroundTab;
    // On screen covers a board in a visible split cell that another cell
    // holds focus for. Live moves, clocks and the rail follow it; keyboard,
    // sounds, the engine and the stream player stay with the focused board.
    final isOnScreen =
        isForegroundTab ||
        (activeTabId != null &&
            ref.watch(boardTabOnScreenProvider(activeTabId)));
    final waitsAsCard =
        activeTabId != null &&
        ref.watch(
              boardSplitProvider.select(
                (state) => state.groupOf(activeTabId)?.isWatched(activeTabId),
              ),
            ) ==
            true;
    final showsPanels =
        activeTabId == null ||
        ref.watch(boardTabShowsPanelsProvider(activeTabId));
    // Only boards on screen follow the app lifecycle; a hidden tab must not
    // rebuild each time the window is focused or minimised.
    final isOnScreenSurface =
        isOnScreen && ref.watch(liveGameStreamingLifecycleProvider);
    final isForegroundSurface = isForegroundTab && isOnScreenSurface;
    // Also while another tab is in front: the board keeps this layout behind
    // it, or each look at another page would rebuild its panels twice.
    final sharesScreen =
        !compactWeb &&
        activeTabId != null &&
        (isForegroundTab || !waitsAsCard) &&
        !ref.watch(boardFocusModeProvider) &&
        !ref.watch(
          boardOnItsOwnProvider.select((tabId) => tabId == activeTabId),
        ) &&
        ref.watch(
          boardSplitProvider.select(
            (state) => state.groupOf(activeTabId) != null,
          ),
        );
    // One of several boards, filling the screen for now.
    final onItsOwn =
        activeTabId != null &&
        ref.watch(
          boardOnItsOwnProvider.select((tabId) => tabId == activeTabId),
        );

    /// Shows this board on its own, for what needs its full analysis.
    bool openOnItsOwn() {
      if (!sharesScreen) return false;
      ref.read(boardOnItsOwnProvider.notifier).state = activeTabId;
      return true;
    }

    final restoredSession =
        activeTabId == null
            ? null
            : ref.read(boardPaneSessionByTabIdProvider)[activeTabId];
    final boardArgs =
        activeTabId == null
            ? null
            : ref.watch(
              boardTabGameArgsByTabIdProvider.select((m) => m[activeTabId]),
            );
    // The game's event (standings under the names, the rail) refreshes while
    // this board is on screen, never from a tab behind Home.
    final boardTourId = boardArgs?.sourceGame?.tourId.trim() ?? '';
    useOnScreenTours(
      ref,
      consumerId: 'board:${activeTabId ?? ''}',
      tourIds: boardTourId.isEmpty ? const <String>[] : [boardTourId],
      onScreen: isOnScreen,
    );
    final eventPlayerScope = boardArgs?.eventPlayerScope;
    if (eventPlayerScope is EventPlayerBoardScope && activeTabId != null) {
      ref.watch(
        eventPlayerBoardGamesProvider(
          eventPlayerBoardGamesKey(eventPlayerScope, activeTabId),
        ),
      );
    }
    final attachedLibrarySaveOrigin =
        activeTabId == null
            ? null
            : ref.watch(
              boardTabAttachedLibrarySaveOriginByTabIdProvider.select(
                (origins) => origins[activeTabId],
              ),
            );
    final boardExplorerScope =
        activeTabId == null
            ? null
            : ref.watch(
              boardExplorerScopeByTabIdProvider.select((m) => m[activeTabId]),
            );
    final allowGameAnalysis = boardExplorerScope == null;
    // A signed-out browser visitor opens on the notation (Trello #1537).
    final explorerDefaultVisible = boardExplorerVisibleByDefault(
      hasPermanentAccount: ref.watch(
        desktopEntitlementProvider.select((e) => e.hasPermanentAccount),
      ),
    );

    // Source of truth for the analysis tree. `chessGame` carries the
    // mainline + sublines parsed from the most recent PGN (or grown by
    // the user playing moves on the board); `pointer` indexes into it
    // with the same scheme as `ChessGameNavigatorState.movePointer` —
    // `[]` is the start position, `[i]` mainline move i, `[i, v, m, …]`
    // the m-th move of variation v branching off mainline[i], etc.
    //
    // Everything else the build needs (current `Position`, the active
    // line of `_Ply`s, the cursor inside it, `lineUcis` for the opening
    // explorer) is derived from these two each frame so the ladder, the
    // board, the engine, and the eval bar can never disagree.
    final chessGame = useState<ChessGame>(
      restoredSession?.game ?? _emptyChessGame,
    );
    final pointer = useState<ChessMovePointer>(
      restoredSession?.pointer ?? const <int>[],
    );
    // Holds the pawn move chessground deferred for promotion. While
    // non-null, chessground renders the piece-picker overlay; clearing
    // it (via the picker callback below) closes the overlay. The board
    // *position* is intentionally not advanced until the user picks —
    // mobile uses the same staging pattern.
    final promotionMove = useState<NormalMove?>(null);
    final flipped = useState<bool>(
      restoredSession?.flipped ?? boardArgs?.initialBoardFlipped ?? false,
    );
    final webPosition = ref.watch(
      desktopWebBoardPositionByTabIdProvider.select(
        (positions) => positions[activeTabId],
      ),
    );
    final appliedWebPosition = useRef<DesktopWebBoardPosition?>(null);
    useEffect(() {
      if (webPosition == null ||
          identical(webPosition, appliedWebPosition.value)) {
        return null;
      }
      if ((webPosition.ply ?? 0) > 0 && chessGame.value.mainline.isEmpty) {
        return null;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted ||
            identical(webPosition, appliedWebPosition.value)) {
          return;
        }
        final game = chessGame.value;
        final fenPointer = _pointerForInitialFen(game, webPosition.fen);
        if (fenPointer != null) {
          pointer.value = fenPointer;
        } else if (webPosition.ply != null) {
          final ply = webPosition.ply!.clamp(0, game.mainline.length);
          pointer.value = ply == 0 ? const <int>[] : <int>[ply - 1];
        }
        flipped.value = webPosition.flipped;
        appliedWebPosition.value = webPosition;
      });
      return null;
    }, [webPosition, chessGame.value.mainline.length]);
    final autoReplay = useState<bool>(false);
    final focusNode = useFocusNode();
    final explorerPreviewUci = useState<String?>(null);
    final explorerPreviewLine = useState<List<String>>(const <String>[]);
    // A notifier, not useState: line-preview autoplay advances this every
    // 520 ms, and only the board area and the right-rail panel read it.
    // useState rebuilt this whole pane, notation included, on every step.
    final explorerPreviewLineStep = useValueNotifier<int>(0);
    final explorerPreviewLineAutoplay = useState<bool>(true);
    // Toby's per-board state (what-if, hover, pin) and the one arrow it puts
    // on the board. Owned here so it outlives the Toby view (which mounts
    // only while its tab is shown), and so only the board listens to the
    // arrow.
    final tobyPanel = useMemoized(TobyPanelController.new, [activeTabId]);
    useEffect(() => tobyPanel.dispose, [tobyPanel]);
    // Changes only when the reader switches the engine pane's tab.
    final tobyTab = ref.watch(tobyTabSelectedProvider);
    final threatMode = useState<bool>(false);
    final explorerPreviewSoundKey = useRef<String?>(null);
    final loadedFrom = useState<String?>(restoredSession?.loadedFrom);
    final pgnHeaders = useState<Map<String, String>>(
      restoredSession?.pgnHeaders ?? const {},
    );
    // De-dupes Realtime echoes and lets the activeGameId-reset useEffect
    // know whether a fresh PGN has already landed for the new game id.
    final lastAppliedPgn = useRef<String?>(restoredSession?.lastAppliedPgn);
    final lastAppliedGameId = useRef<String?>(
      restoredSession?.lastAppliedGameId,
    );
    final appliedBroadcastPly = useRef<int>(0);
    final appliedBroadcastTime = useRef<DateTime?>(null);
    final lastLiveUpdateAt = useRef<DateTime?>(null);
    final boardGapReadCoordinator = useRef(BoardDirectGapReadCoordinator());
    final lastAppliedInitialFenKey = useRef<String?>(
      restoredSession?.lastAppliedInitialFenKey,
    );
    final boardTabPgnHydrationToken = useRef<int>(0);
    final boardSessionWriteToken = useRef<int>(0);
    // Bumped whenever a PGN apply replaces the tree or jumps the position by
    // more than a single tip move (open hydrate, the live-seed refresh in
    // `_refreshOpenedBoardTabWithLatestLiveGame`, a fuller broadcast PGN, a
    // multi-move catch-up). Folded into `boardRenderKey` so the board remounts
    // and the new position is an instant cut. Without this, chessground's
    // `didUpdateWidget` diff-animates every piece from the stale snapshot to
    // the fresh position on tap — the "pieces slide around for a sub-second"
    // bug. A plain +1 tip append (a single live move while watching) does NOT
    // bump it, so that one-move slide still plays.
    final boardCutEpoch = useRef<int>(0);
    final cutBroadcastGameId = useRef<String?>(
      restoredSession?.cutBroadcastGameId,
    );
    final cutEditGeneration = useRef<int>(0);
    final dirtySinceLoad = useState<bool>(
      restoredSession?.dirtySinceLoad ?? false,
    );
    final undoStack = useRef<List<BoardUndoSnapshot>>(
      List<BoardUndoSnapshot>.of(
        restoredSession?.undoStack ?? const <BoardUndoSnapshot>[],
      ),
    );
    final suppressUserNagUndoSnapshot = useRef<bool>(false);
    final suppressShapeUndoSnapshot = useRef<bool>(false);
    final latestBoardActionInvoker =
        useRef<bool Function(BoardActionKey action)?>(null);
    // Live-game "new move arrived" indicator. Set to true inside [applyPgn]
    // when a broadcast tick grows the mainline AND the user is not at the
    // tip — i.e. they are exploring an earlier move. Reset when the user
    // navigates back to the tip via any path (button, arrow keys, ladder
    // click, the floating "Jump to live" pill below the board).
    final hasUnseenMoves = useState<bool>(
      restoredSession?.hasUnseenMoves ?? false,
    );
    final pendingLiveRegressionConfirmations = useRef<
      Map<
        String,
        ({
          LiveGameRegressionConfirmationKey key,
          ProviderSubscription<AsyncValue<LiveGameUpdate?>> subscription,
        })
      >
    >(
      <
        String,
        ({
          LiveGameRegressionConfirmationKey key,
          ProviderSubscription<AsyncValue<LiveGameUpdate?>> subscription,
        })
      >{},
    );
    final notationScrollController = useDesktopScrollController();
    final visibleNotationMoveOrderController =
        useMemoized<ValueNotifier<List<ChessMovePointer>>>(
          () =>
              ValueNotifier<List<ChessMovePointer>>(const <ChessMovePointer>[]),
          const [],
        );
    useEffect(() => visibleNotationMoveOrderController.dispose, const []);
    final rightRailAnalysisKey = useMemoized(GlobalKey.new, const []);
    final boardShareCaptureKey = useMemoized(
      () => GlobalKey(debugLabel: 'desktop-board-share-capture'),
      const [],
    );
    final currentReportFingerprint = useMemoized(
      () => gameReportFingerprint(chessGame.value),
      [chessGame.value],
    );
    final reportActivation = useRef<Object>(Object());
    final ownedClipboardActivation = useRef<Object?>(
      restoredSession?.ownsClipboardPgn == true ? reportActivation.value : null,
    );
    final savedSourceSeedPgn = useRef(restoredSession?.savedSourceSeedPgn);
    final hasCommittedSave = useRef(restoredSession?.hasCommittedSave ?? false);
    final lastSavedAnalysisPgn = useState(
      restoredSession?.lastSavedAnalysisPgn,
    );
    final lastBroadcastPgn = useRef(
      restoredSession?.lastBroadcastPgn ??
          restoredSession?.savedSourceSeedPgn ??
          restoredSession?.lastAppliedPgn,
    );
    final reportRevealState = useRef(const GameReportRevealState());
    // Listen synchronously: even coalesced A -> B -> A replacements invalidate
    // reveal/save ownership. Summary-only retained PGN refreshes keep the seed.
    ref.listen(
      boardTabGameArgsByTabIdProvider.select(
        (args) => args[activeTabId]?.retainedSeedIdentity ?? args[activeTabId],
      ),
      (previous, next) {
        if (identical(previous, next)) return;
        reportActivation.value = Object();
        savedSourceSeedPgn.value = null;
        hasCommittedSave.value = false;
        lastSavedAnalysisPgn.value = null;
        lastBroadcastPgn.value = null;
        // The same game opened again keeps its report; another game only
        // looks for an existing one (see GameReportRevealState.activate).
        if (previous is BoardTabGameArgs &&
            next is BoardTabGameArgs &&
            previous.gameId != null &&
            previous.gameId == next.gameId) {
          reportRevealState.value = reportRevealState.value.reopened();
        }
      },
    );
    if (activeTabId == null) {
      ref.listen(desktopTabsProvider.select((tabs) => tabs.activeId), (
        previous,
        next,
      ) {
        if (previous != next) {
          reportRevealState.value = const GameReportRevealState();
        }
      });
    } else {
      // Leaving the screen hides a revealed report. Moving focus between the
      // cells of a visible split does not.
      ref.listen<bool>(boardTabOnScreenProvider(activeTabId), (previous, next) {
        if (previous != next) {
          reportRevealState.value = const GameReportRevealState();
        }
      });
    }
    final currentReportRevealKey = (
      reportActivation.value,
      currentReportFingerprint,
    );
    final reportRevealRevision = useState(0);
    final activeReportReveal = reportRevealState.value.activate(
      currentReportRevealKey,
    );
    reportRevealState.value = activeReportReveal;
    final reportRunning = useState(false);
    final foldedAnalysis = useRef<(Object, Widget)?>(null);
    // The notation footer follows the active engine report's progress.
    final notationReportState = useValueNotifier(const GameReportState(), [
      reportActivation.value,
      compactWeb,
    ]);
    final gameReport = useState<GameAnalysisReport?>(null);
    final reportResetRevision = useState(0);
    const reportAccessContext = DesktopAccessContext(
      feature: DesktopFeature.gameReport,
      action: DesktopAction.view,
      origin: DesktopDiscoveryOrigin.ownedDocument,
      quota: DesktopQuota.none,
    );
    final reportAccessAllowed =
        !kIsWeb ||
        ref.watch(desktopAccessDecisionProvider(reportAccessContext)).isAllowed;
    final gameReportVisible =
        allowGameAnalysis &&
        reportAccessAllowed &&
        activeReportReveal.keepsSpaceFor(currentReportRevealKey);
    final reportLooking = activeReportReveal.isLookingFor(
      currentReportRevealKey,
    );
    // Opened from Discovery › Reports: the reader chose a report, so it shows
    // once the game's moves have loaded, as pressing Report would. The open
    // path already passed the report gate. Once per game activation, and only
    // after this game's own PGN has replaced any previous game in the tab.
    final revealOnOpen = boardArgs?.revealReportOnOpen == true;
    final revealedOnOpenFor = useRef<Object?>(null);
    final gameLoaded = chessGame.value.mainline.isNotEmpty;
    final activeGameLoadedForReportReveal =
        gameLoaded &&
        (boardArgs?.gameId == null ||
            (lastAppliedGameId.value == boardArgs!.gameId &&
                lastAppliedPgn.value != null));
    useEffect(
      () {
        if (!revealOnOpen || !activeGameLoadedForReportReveal) return null;
        if (!allowGameAnalysis || !reportAccessAllowed) return null;
        final activation = reportActivation.value;
        final expectedGameId = boardArgs?.gameId;
        if (identical(revealedOnOpenFor.value, activation)) return null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted ||
              !identical(reportActivation.value, activation) ||
              identical(revealedOnOpenFor.value, activation)) {
            return;
          }
          if (chessGame.value.mainline.isEmpty ||
              (expectedGameId != null &&
                  (lastAppliedGameId.value != expectedGameId ||
                      lastAppliedPgn.value == null))) {
            return;
          }
          revealedOnOpenFor.value = activation;
          final next = reportRevealState.value.activate((
            activation,
            gameReportFingerprint(chessGame.value),
          ));
          reportRevealState.value = next.show();
          reportRevealRevision.value++;
        });
        return null;
      },
      [
        revealOnOpen,
        activeGameLoadedForReportReveal,
        allowGameAnalysis,
        reportAccessAllowed,
        reportActivation.value,
        boardArgs?.gameId,
        lastAppliedGameId.value,
        lastAppliedPgn.value,
      ],
    );
    // Moved here with a report open. A report this reader may open is shown at
    // once; without one only the Report button remains, and nothing starts.
    final canLookForReport =
        reportLooking &&
        allowGameAnalysis &&
        reportAccessAllowed &&
        activeGameLoadedForReportReveal;
    useEffect(() {
      if (!reportLooking) return null;
      final key = currentReportRevealKey;
      void settle(bool exists) {
        if (!context.mounted || !reportRevealState.value.isLookingFor(key)) {
          return;
        }
        reportRevealState.value = reportRevealState.value.settle(
          key,
          exists: exists,
        );
        reportRevealRevision.value++;
      }

      // A game slow to load must not hold the report's space. Its moves are a
      // new fingerprint, so a report they bring is still found and shown.
      final giveUp = Timer(const Duration(seconds: 1), () => settle(false));
      if (canLookForReport) {
        final game = chessGame.value;
        final headers = pgnHeaders.value;
        unawaited(
          gameReportRequestCoordinatorFor(ref)
              .hasOpenableReport(
                game: game,
                gameFinished: gameReportHasFinalResult(game, headers),
              )
              .then(settle, onError: (Object _) => settle(false)),
        );
      }
      return giveUp.cancel;
    }, [reportLooking, canLookForReport, currentReportRevealKey]);
    final runLiveBoardAnalysis = shouldRunLiveBoardAnalysis(
      isForeground: isForegroundTab,
      reportVisible: gameReportVisible,
      reportRunning: reportRunning.value,
    );
    // Auto analysis may finish before the user asks to see it. Keep the report
    // private until Show Report is clicked for this game activation. Switching
    // away and back requires another explicit reveal, even for the same game.
    // Controller for the outer board pane split — used so the in-pane
    // close button on the left games rail can collapse the rail itself.
    // Set by the split view from its last layout: stacked or side by side.
    final boardPaneStacked = useMemoized(() => _StackedFlag(), const []);
    final mainSplitController = useMemoized<ResizableSplitViewController>(
      () => ResizableSplitViewController(),
      const [],
    );
    // Measured after each layout by the Analysis rail's bottom strip and by
    // the board area; the split sizes the rail from them.
    final analysisToolbarWidth = useValueNotifier<double?>(
      _lastAnalysisToolbarWidth,
    );
    final boardColumnFitWidth = useValueNotifier<double?>(
      _lastBoardColumnFitWidth,
    );
    void publishLayoutWidth(ValueNotifier<double?> target, double width) {
      // Reports arrive after the frame, possibly after this tab closed.
      if (!context.mounted) return;
      final current = target.value;
      if (current != null && (current - width).abs() < 0.5) return;
      target.value = width;
    }

    void publishAnalysisToolbarWidth(double width) {
      _lastAnalysisToolbarWidth = width;
      publishLayoutWidth(analysisToolbarWidth, width);
    }

    void publishBoardColumnFitWidth(double width) {
      _lastBoardColumnFitWidth = width;
      publishLayoutWidth(boardColumnFitWidth, width);
    }

    // One rail widget instance per tab. The rail reads everything it shows
    // from providers, so it never needs this pane's build; a fresh instance
    // (and closure) every time made Flutter re-run its heavy build on each
    // move step, engine-arrow change and live move of the open game.
    final gamesRailTabId = activeTabId ?? 'board-default';
    // Keyed globally so a rail on screen moves, state and all, when the
    // pane's split view is rebuilt on entering or leaving a split. A rail
    // that is collapsed or dropped (stacked) is unmounted, as it always was.
    final gamesRailKey = useMemoized(GlobalKey.new, const []);
    // The notation panel's Explorer, for the Explorer key and the phone
    // layout's button.
    final explorerLink = useMemoized(BoardExplorerLink.new, const []);
    useEffect(() => explorerLink.dispose, [explorerLink]);
    final gamesRail = useMemoized(
      () => KeyedSubtree(
        key: gamesRailKey,
        child: EventGamesTable(
          tabId: gamesRailTabId,
          phonePicker: compactWeb,
          onClose:
              compactWeb
                  ? null
                  : () {
                    if (ref.read(visibleBoardSplitProvider) != null) {
                      ref.read(multiBoardRailOpenProvider.notifier).state =
                          false;
                      return;
                    }
                    mainSplitController.collapse(0);
                  },
        ),
      ),
      [gamesRailTabId, compactWeb],
    );
    final pictureInPictureMode = ref.watch(boardPictureInPictureModeProvider);
    final pictureInPictureVisibility = ref.watch(
      boardPictureInPictureVisibilityProvider,
    );
    final currentGameIsInPictureInPicture = pictureInPictureVisibility
        .isShowingGame(boardArgs?.gameId);
    useEffect(() {
      final gameId = boardArgs?.gameId?.trim() ?? '';
      if (!pictureInPictureMode || gameId.isEmpty) return null;
      Future.microtask(() async {
        try {
          await notifyPictureInPictureGameChanged(gameId);
        } catch (_) {
          // The primary window can be shutting down while its PiP child is
          // still mounted. Visibility synchronization is best effort there.
        }
      });
      return null;
    }, [pictureInPictureMode, boardArgs?.gameId]);
    final requestedBoardFocusMode = ref.watch(boardFocusModeProvider);
    final boardFocusMode = pictureInPictureMode || requestedBoardFocusMode;
    // A notifier, not useState: the resize grip writes this on every pointer
    // move, and only [_BoardArea] listens. useState rebuilt this whole pane
    // (notation, explorer, games table, engine panel) per drag frame.
    final boardSizePreference = useMemoized(
      () => ValueNotifier<double?>(null),
      const [],
    );
    useEffect(() => boardSizePreference.dispose, const []);
    final lastPersistedBoardSize = useRef<int?>(null);
    useEffect(() {
      var disposed = false;
      AppDatabase.instance.getInt(_boardSizePreferenceKey).then((value) {
        if (disposed || value == null) return;
        final clamped =
            value
                .clamp(
                  _minDesktopBoardSize.round(),
                  _maxDesktopBoardSize.round(),
                )
                .toDouble();
        boardSizePreference.value = clamped;
        lastPersistedBoardSize.value = clamped.round();
      });
      return () => disposed = true;
    }, const []);
    void setBoardSizePreference(double? size) {
      if (size == null) {
        boardSizePreference.value = null;
        lastPersistedBoardSize.value = null;
        unawaited(AppDatabase.instance.remove(_boardSizePreferenceKey));
        return;
      }
      boardSizePreference.value =
          size.clamp(_minDesktopBoardSize, _maxDesktopBoardSize).toDouble();
    }

    void persistBoardSizePreference() {
      final size = boardSizePreference.value;
      if (size == null) return;
      final rounded = size.round();
      if (lastPersistedBoardSize.value != rounded) {
        lastPersistedBoardSize.value = rounded;
        unawaited(
          AppDatabase.instance.setInt(_boardSizePreferenceKey, rounded),
        );
      }
    }

    // When focus mode flips on, reset the board/right-pane split to the
    // fullscreen default. postFrameCallback because the split-view rebuild
    // that drops the games rail must land before index 0 can be targeted.
    useEffect(() {
      if (!boardFocusMode) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        mainSplitController.setFraction(
          0,
          pictureInPictureMode ? 1 : _boardFocusBoardWeight,
          persist: false,
        );
      });
      return null;
    }, [boardFocusMode, pictureInPictureMode]);

    // Layout-mode for the notation pane is persisted in boardSettings so
    // the Settings pane switch and the Tab shortcut share state and
    // survive restarts. Controller mirrors the provider value for the
    // notation view; writes go through the notifier.
    final notationInline = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.notationInline ??
            const BoardSettingsNew().notationInline,
      ),
    );
    // A phone reads the moves as one flowing paragraph, as the phone app
    // does, whatever the desktop's ladder setting.
    final notationLayoutController = useMemoized(
      () => ValueNotifier<NotationLayoutMode>(
        notationInline || compactWeb
            ? NotationLayoutMode.inline
            : NotationLayoutMode.ladder,
      ),
      const <Object?>[],
    );
    final notationVariationCollapseController = useMemoized(
      NotationVariationCollapseController.new,
      const <Object?>[],
    );
    useEffect(() {
      notationLayoutController.value =
          notationInline || compactWeb
              ? NotationLayoutMode.inline
              : NotationLayoutMode.ladder;
      return null;
    }, [notationInline, compactWeb]);
    useEffect(() {
      return notationLayoutController.dispose;
    }, [notationLayoutController]);
    final notationUseFigurine = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.useFigurine ?? const BoardSettingsNew().useFigurine,
      ),
    );
    // Raw PGN mode defaults on until settings load, as on the phone, so
    // annotations never flash before the saved preference arrives.
    final notationRawPgnMode = ref.watch(
      boardSettingsProviderNew.select((s) => s.valueOrNull?.rawPgnMode ?? true),
    );
    // Turning raw PGN mode on while the cursor sits in a side line moves it
    // to the mainline move the line branches from, so the board never shows
    // a position the notation hides. The game itself is not touched.
    final rawPgnDrawings = useRef(RawPgnDrawings());
    final previousRawPgnMode = useRef<bool?>(null);
    useEffect(() {
      final wasOn = previousRawPgnMode.value;
      previousRawPgnMode.value = notationRawPgnMode;
      if (wasOn != false || !notationRawPgnMode) return null;
      final from = pointer.value;
      final branch = rawPgnModeMainlinePointer(chessGame.value, from);
      if (branch == null) return null;
      // After this frame: the cursor is not moved while the board builds.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || !identical(pointer.value, from)) return;
        pointer.value = branch;
      });
      return null;
    }, [notationRawPgnMode]);
    final notationPieceAssets = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.pieceAssets ?? const BoardSettingsNew().pieceAssets,
      ),
    );
    final showMoveNavigation = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.showMoveNavigation ??
            const BoardSettingsNew().showMoveNavigation,
      ),
    );
    final latestPgnImport = ref.watch(pgnIntakeProvider);
    final legacyActiveGameId =
        boardArgs == null
            ? ref.watch(tournamentGamesProvider.select((s) => s?.activeGameId))
            : null;
    final legacyHasGameRail =
        boardArgs == null
            ? ref.watch(
              tournamentGamesProvider.select(
                (s) => s?.games.isNotEmpty ?? false,
              ),
            )
            : false;
    final hasLocalGameRail =
        (boardArgs?.eventGames.isNotEmpty ?? false) ||
        (boardArgs?.routeGames.isNotEmpty ?? false) ||
        (boardArgs?.databaseGames.isNotEmpty ?? false);
    final phoneEventKey =
        compactWeb && boardArgs?.eventPlayerScope == null
            ? boardArgs?.eventGamesKey
            : null;
    final hasGameRail =
        hasLocalGameRail ||
        phoneEventKey != null ||
        (boardArgs == null && legacyHasGameRail);
    // A direct game link can open with just a game and its event key.
    // Start the adjacent round in the background. Keep its rows alive
    // without rebuilding this board on every change to the other games.
    if (phoneEventKey != null &&
        isOnScreenSurface &&
        (boardArgs?.routeGames.isEmpty ?? true) &&
        (boardArgs?.databaseGames.isEmpty ?? true)) {
      ref.listen(
        eventRailGamesProvider(
          EventRailGamesProviderKey(
            ownerId: gamesRailTabId,
            eventKey: phoneEventKey,
          ),
        ),
        (_, _) {},
      );
    }

    // Prefer the active tab's own game id. For legacy flows that still go
    // through `pgnIntakeProvider`, use the import's game id when present.
    // A detached file/library PGN has `gameId == null`; in that case do not
    // accidentally subscribe to or merge with a stale global tournament id.
    final activeGameId =
        boardArgs != null
            ? boardArgs.gameId
            : (latestPgnImport == null
                ? legacyActiveGameId
                : latestPgnImport.gameId);
    bool hasBroadcastCut(String? gameId) =>
        gameId != null && cutBroadcastGameId.value == gameId;

    BoardAnalysisRecoveryOwner recoveryOwner() => (
      tabId: activeTabId ?? 'board-default',
      game:
          boardArgs?.gameId ??
          activeGameId ??
          boardArgs?.retainedSeedIdentity ??
          boardArgs ??
          'scratch',
    );
    BoardAnalysisRecovery? currentRecovery() {
      final recovery = ref.read(boardAnalysisRecoveryProvider)[recoveryOwner()];
      return recovery?.game.startingFen == chessGame.value.startingFen
          ? recovery
          : null;
    }

    void putRecovery(BoardAnalysisRecovery? recovery) {
      final owner = recoveryOwner();
      ref
          .read(boardAnalysisRecoveryProvider.notifier)
          .update(
            (all) =>
                recovery == null
                    ? ({...all}..remove(owner))
                    : {...all, owner: recovery},
          );
    }

    final hasAnalysisRecovery = ref.watch(
      boardAnalysisRecoveryProvider.select(
        (all) =>
            all[recoveryOwner()]?.game.startingFen ==
            chessGame.value.startingFen,
      ),
    );
    void followRecoveryThroughBroadcast(String pgn, ChessGame freshGame) {
      final recovery = currentRecovery();
      if (recovery == null || recovery.broadcastPgn == pgn) return;
      if (recovery.game.startingFen != freshGame.startingFen) return;
      final reconciled = _reconcileCanonicalBroadcastLocalAnnotations(
        previousBroadcastPgn: recovery.broadcastPgn,
        currentGame: recovery.game,
        freshGame: freshGame,
        userNags: recovery.userNags,
      );
      putRecovery(
        recovery.followBroadcast(
          game: carryForwardLiveReportAnnotations(
            previous: recovery.game,
            incoming: reconciled.game,
          ),
          userNags: reconciled.userNags,
          broadcastPgn: pgn,
        ),
      );
    }

    useEffect(() {
      return () {
        final pending = pendingLiveRegressionConfirmations.value;
        for (final entry in pending.values) {
          entry.subscription.close();
        }
        pending.clear();
        boardGapReadCoordinator.value.cancel();
      };
    }, [activeGameId, isOnScreenSurface]);
    final boardRenderKey =
        '${_boardRenderKey(activeTabId: activeTabId, activeGameId: activeGameId, boardArgs: boardArgs, latestPgnImport: latestPgnImport, lastAppliedGameId: lastAppliedGameId.value, lastAppliedPgn: lastAppliedPgn.value)}:cut${boardCutEpoch.value}';
    final sessionUserNags = ref.watch(
      userMoveNagsProvider.select(
        (state) =>
            state[activeTabId ?? 'board-default'] ?? const <int, List<int>>{},
      ),
    );
    // What a remount restores. The NAG overlay rides beside the tree, never
    // inside it: the restored pane reads the overlay from the provider again.
    BoardPaneSession retainedBoardSession(Map<int, List<int>> userNags) =>
        BoardPaneSession(
          game: chessGame.value,
          pointer: List<int>.unmodifiable(pointer.value),
          pgnHeaders: Map<String, String>.unmodifiable(pgnHeaders.value),
          flipped: flipped.value,
          loadedFrom: loadedFrom.value,
          lastAppliedPgn: lastAppliedPgn.value,
          lastAppliedGameId: lastAppliedGameId.value,
          lastAppliedInitialFenKey: lastAppliedInitialFenKey.value,
          dirtySinceLoad: dirtySinceLoad.value,
          hasUnseenMoves: hasUnseenMoves.value,
          undoStack: List<BoardUndoSnapshot>.unmodifiable(undoStack.value),
          lastSavedAnalysisPgn: lastSavedAnalysisPgn.value,
          lastBroadcastPgn: lastBroadcastPgn.value,
          savedSourceSeedPgn: savedSourceSeedPgn.value,
          hasCommittedSave: hasCommittedSave.value,
          detachedSeedPgn: restoredSession?.detachedSeedPgn,
          cutBroadcastGameId: cutBroadcastGameId.value,
          ownsClipboardPgn: identical(
            ownedClipboardActivation.value,
            reportActivation.value,
          ),
          userNags: userNags,
        );
    useEffect(
      () {
        final token = ++boardSessionWriteToken.value;
        final tabId = activeTabId;
        if (tabId == null) return null;
        final session = retainedBoardSession(sessionUserNags);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted || token != boardSessionWriteToken.value) {
            return;
          }
          ref
              .read(boardPaneSessionByTabIdProvider.notifier)
              .put(tabId, session);
        });
        return null;
      },
      [
        activeTabId,
        chessGame.value,
        sessionUserNags,
        pointer.value,
        pgnHeaders.value,
        flipped.value,
        loadedFrom.value,
        dirtySinceLoad.value,
        hasCommittedSave.value,
        lastSavedAnalysisPgn.value,
        lastBroadcastPgn.value,
        lastAppliedPgn.value,
        cutBroadcastGameId.value,
        savedSourceSeedPgn.value,
        hasUnseenMoves.value,
      ],
    );

    // Browser Back/Forward restores the board tab's session in place without
    // changing BoardPane's key, so the games rail, engine, and broadcast video
    // iframe remain mounted and uninterrupted across history navigation.
    final webRestorationEpoch = ref.watch(
      desktopWebBoardRestorationEpochProvider.select(
        (epochs) => activeTabId == null ? 0 : (epochs[activeTabId] ?? 0),
      ),
    );
    final appliedWebRestorationEpoch = useRef<int>(webRestorationEpoch);
    useEffect(() {
      if (activeTabId == null ||
          webRestorationEpoch == appliedWebRestorationEpoch.value) {
        return null;
      }
      appliedWebRestorationEpoch.value = webRestorationEpoch;
      // Invalidate any stale session write scheduled earlier this frame so it
      // cannot overwrite the history entry we are about to restore.
      boardSessionWriteToken.value++;
      final session = ref.read(boardPaneSessionByTabIdProvider)[activeTabId];
      if (session == null) {
        lastAppliedPgn.value = null;
        lastAppliedGameId.value = null;
        lastAppliedInitialFenKey.value = null;
        return null;
      }
      lastAppliedPgn.value = session.lastAppliedPgn;
      lastAppliedGameId.value = session.lastAppliedGameId;
      lastAppliedInitialFenKey.value = session.lastAppliedInitialFenKey;
      Future.microtask(() {
        if (!context.mounted) return;
        boardCutEpoch.value++;
        chessGame.value = session.game;
        pointer.value = List<int>.of(session.pointer);
        pgnHeaders.value = Map<String, String>.of(session.pgnHeaders);
        flipped.value = session.flipped;
        loadedFrom.value = session.loadedFrom;
        dirtySinceLoad.value = session.dirtySinceLoad;
        hasUnseenMoves.value = session.hasUnseenMoves;
        undoStack.value = List<BoardUndoSnapshot>.of(session.undoStack);
        lastSavedAnalysisPgn.value = session.lastSavedAnalysisPgn;
        lastBroadcastPgn.value = session.lastBroadcastPgn;
        savedSourceSeedPgn.value = session.savedSourceSeedPgn;
        hasCommittedSave.value = session.hasCommittedSave;
        cutBroadcastGameId.value = session.cutBroadcastGameId;
        reportActivation.value = Object();
        ownedClipboardActivation.value =
            session.ownsClipboardPgn ? reportActivation.value : null;
        reportRevealState.value = const GameReportRevealState();
        suppressUserNagUndoSnapshot.value = true;
        try {
          ref
              .read(userMoveNagsProvider.notifier)
              .restoreTab(activeTabId, session.userNags);
        } finally {
          suppressUserNagUndoSnapshot.value = false;
        }
      });
      return null;
    }, [activeTabId, webRestorationEpoch]);

    // The board in the same form the close guard compares with the save.
    String boardPgnForSavedAnalysis() => exportGameToPgn(
      mergeUserMainlineNagsForGif(
        chessGame.value,
        ref.read(userMoveNagsProvider)[activeTabId ?? 'board-default'] ??
            const <int, List<int>>{},
      ),
    );

    // Event feed packets move a successful save's baseline along with them
    // while the user has changed nothing since that save. Returns the
    // "after" step, or null when there is no save to follow.
    void Function()? followSavedAnalysisThroughFeed() {
      if (lastSavedAnalysisPgn.value == null) return null;
      final before = boardPgnForSavedAnalysis();
      return () {
        lastSavedAnalysisPgn.value = savedAnalysisBaselineAfterFeed(
          lastSavedAnalysisPgn: lastSavedAnalysisPgn.value,
          boardPgnBeforeFeed: before,
          boardPgnAfterFeed: boardPgnForSavedAnalysis(),
        );
      };
    }

    // We watch `activeGameId` here rather than after the listeners so
    // applyPgn can sync `lastAppliedGameId` to it. Without that sync, the
    // useEffect below races with the pgnIntake listener and stomps the
    // freshly-replayed tree back to the initial position right after the
    // PGN was applied — surfaced as "no moves played" when tapping a
    // finished or live game card.
    // The tab title and the rail read the tab's source row status. When the
    // loaded PGN proves a different final result (a stale list row), correct
    // the row so the whole tab agrees with the notation. Deferred because
    // `applyPgn` can run while providers are building.
    void syncTabSourceStatusWithPgnResult({
      required String? gameId,
      required Object? pgnResult,
    }) {
      final tabId = activeTabId;
      final id = gameId?.trim();
      if (tabId == null || id == null || id.isEmpty) return;
      final args = boardArgs;
      if (args == null || args.gameId != id) return;
      final current = args.sourceGame?.gameStatus;
      final resolved = resolveSourceStatusAgainstPgnResult(
        sourceGameStatus: current,
        parsedResult: pgnResult,
      );
      if (resolved == null || resolved == current) return;
      Future.microtask(() {
        if (!context.mounted) return;
        ref.read(boardTabGameArgsByTabIdProvider.notifier).update((tabs) {
          final latest = tabs[tabId];
          final source = latest?.sourceGame;
          if (latest == null ||
              source == null ||
              latest.gameId != id ||
              source.gameStatus != current) {
            return tabs;
          }
          List<TournamentGameSummary>? withStatus(
            List<TournamentGameSummary> summaries,
          ) {
            var changed = false;
            final next = <TournamentGameSummary>[
              for (final summary in summaries)
                if (summary.id == id && summary.status == current)
                  () {
                    changed = true;
                    return summary.copyWith(status: resolved);
                  }()
                else
                  summary,
            ];
            return changed
                ? List<TournamentGameSummary>.unmodifiable(next)
                : null;
          }

          return <String, BoardTabGameArgs>{
            ...tabs,
            tabId: latest.copyWith(
              retainedSeedIdentity: latest.retainedSeedIdentity ?? latest,
              sourceGame: source.copyWith(gameStatus: resolved),
              eventGames: withStatus(latest.eventGames),
              routeGames: withStatus(latest.routeGames),
            ),
          };
        });
      });
    }

    final liveSound = useMemoized(LiveMoveSound.new, [
      activeTabId,
      activeGameId,
    ]);
    final boardFrame = useRef(0);
    void recordTip(ChessGame game, int previousLength, bool followedTip) {
      if (game.mainline.isEmpty) return;
      final move = game.mainline.last;
      liveSound.recordTip(
        previousLength: previousLength,
        length: game.mainline.length,
        uci: move.uci,
        fen: move.fen,
        followedTip: followedTip && isForegroundSurface,
      );
    }

    bool replayKeptDirectMoves(String? gameId) {
      if (gameId == null || gameId.isEmpty || hasBroadcastCut(gameId)) {
        return false;
      }
      final hub = ref.read(directBroadcastStreamHubProvider);
      final recentMoves = hub.recentMovesForGame(
        gameId,
        afterPly: appliedBroadcastPly.value,
      );
      if (recentMoves.isEmpty) return false;
      final replayed = replayDirectMovesOntoBroadcastGame(
        currentGame: chessGame.value,
        currentCanonicalPly: appliedBroadcastPly.value,
        currentPointer: pointer.value,
        recentMoves: recentMoves,
      );
      if (replayed == null) return false;
      final previousPly = appliedBroadcastPly.value;
      final followSave = followSavedAnalysisThroughFeed();
      lastLiveUpdateAt.value = clock.now();
      lastBroadcastPgn.value = replayed.canonicalBroadcastPgn;
      appliedBroadcastPly.value = replayed.appliedPly;
      final time = DateTime.tryParse(replayed.lastMoveTime ?? '');
      if (time != null) appliedBroadcastTime.value = time;
      chessGame.value = replayed.game;
      pgnHeaders.value = replayed.game.metadata.map(
        (key, value) => MapEntry(key, value?.toString() ?? ''),
      );
      pointer.value = replayed.pointer;
      recordTip(
        replayed.game,
        previousPly,
        replayed.wasAtMainlineTip && replayed.landedOnTip,
      );
      if (replayed.isLive && !replayed.landedOnTip) {
        hasUnseenMoves.value = true;
      } else if (replayed.landedOnTip) {
        hasUnseenMoves.value = false;
      }
      followSave?.call();
      return true;
    }

    void applyPgn(
      String pgn, {
      required String origin,
      String? gameId,
      String? acceptedLiveStatus,
      bool canonicalBroadcastUpdate = false,
      bool isInitialSeed = false,
      bool fromClipboard = false,
      bool replayKeptDirect = true,
    }) {
      // Opening seeds, late hydrations and accepted feed updates may all
      // carry the original game. None can replace this tab's private cut.
      if (hasBroadcastCut(gameId)) return;
      final trimmed = pgn.trim();
      // A detached transport seed is private working state, not a new live
      // packet. Preserve the separately transferred canonical baseline.
      if (isInitialSeed && restoredSession?.detachedSeedPgn == trimmed) return;
      if (!canonicalBroadcastUpdate &&
          isInitialSeed &&
          savedSourceSeedPgn.value == trimmed) {
        return;
      }
      if (trimmed.isEmpty) return;
      final initialFenKey = _nullableFenPositionKey(boardArgs?.initialFen);
      if (boardArgs == null && !canonicalBroadcastUpdate) {
        reportActivation.value = Object();
        savedSourceSeedPgn.value = null;
        hasCommittedSave.value = false;
        lastSavedAnalysisPgn.value = null;
        lastBroadcastPgn.value = null;
        reportRevealRevision.value++;
      }
      final previousInitialFenKey = lastAppliedInitialFenKey.value;
      final notationStateTabId = activeTabId ?? 'board-default';
      final currentUserNags =
          ref.read(userMoveNagsProvider)[notationStateTabId] ??
          const <int, List<int>>{};
      final clearedAnalysisActive = currentRecovery() != null;
      final canonicalTreeAlreadyMatches =
          clearedAnalysisActive ||
          !canonicalBroadcastUpdate ||
          doesGameTreeMatchBroadcastPgn(
            game: chessGame.value,
            broadcastPgn: trimmed,
          );
      final canonicalLocalStateAlreadyClean =
          clearedAnalysisActive ||
          !canonicalBroadcastUpdate ||
          !hasUnprovenLiveNotationState(
            userNags: currentUserNags,
            undoStack: undoStack.value,
          );
      if (trimmed == lastAppliedPgn.value &&
          initialFenKey == previousInitialFenKey &&
          canonicalTreeAlreadyMatches &&
          canonicalLocalStateAlreadyClean) {
        if (replayKeptDirect && gameId != null) {
          replayKeptDirectMoves(gameId);
        }
        return;
      }
      final logLocalOpen =
          kDebugMode &&
          boardArgs?.librarySaveOrigin?.kind ==
              BoardTabLibrarySaveOriginKind.localPgnFile;
      final applyClock = logLocalOpen ? (Stopwatch()..start()) : null;
      final parseClock = logLocalOpen ? (Stopwatch()..start()) : null;
      final ChessGame parsed;
      try {
        parsed = ChessGame.fromPgn('', trimmed);
        if (logLocalOpen) {
          LocalPgnPerformanceLog.event(
            'board_parse',
            'elapsedMs=${parseClock!.elapsedMilliseconds} '
                'pgnChars=${trimmed.length} mainline=${parsed.mainline.length}',
          );
        }
      } catch (e) {
        if (logLocalOpen) {
          LocalPgnPerformanceLog.event(
            'board_parse_failed',
            'elapsedMs=${parseClock!.elapsedMilliseconds} '
                'errorType=${e.runtimeType}',
          );
        }
        // Silent failure swallows the empty-notation bug if a malformed
        // PGN ever lands here (e.g. truncated row, corrupted stream
        // payload). Surface it in debug builds so we can spot which
        // game is poisoning the tab; release builds keep the previous
        // best-effort behaviour and leave the board on its prior state.
        if (kDebugMode) {
          debugPrint(
            'BoardPane.applyPgn parse failed [$origin gameId=$gameId]: $e',
          );
        }
        return;
      }

      // Finished games: extending the mainline is what users expect when
      // they play moves at the tip. Live games: never extend mainline —
      // the live feed owns it; user-played moves at the tip create new
      // sub-variations and the mainline keeps tracking the broadcast.
      final updatedMetadata = Map<String, dynamic>.of(parsed.metadata);
      void putIfMissing(String key, Object? value) {
        final text = value?.toString().trim() ?? '';
        if (text.isEmpty) return;
        final current = updatedMetadata[key]?.toString().trim() ?? '';
        if (current.isEmpty || current == '?') {
          updatedMetadata[key] = text;
        }
      }

      final tabArgs = boardArgs;
      if (tabArgs != null &&
          (gameId == null ||
              tabArgs.gameId == null ||
              tabArgs.gameId == gameId)) {
        // Paste/import may have no bound game id while old tab context remains.
        // Only an owner-matched event parse may consume that source control.
        if (gameId != null &&
            gameId.trim().isNotEmpty &&
            tabArgs.gameId == gameId) {
          enrichPgnTimeControlMetadata(
            updatedMetadata,
            timeControlText: tabArgs.timeControlText,
            category: tabArgs.sourceGame?.timeControl,
          );
          if (tabArgs.sourceGame case final source?
              when source.source == GameSource.supabase) {
            correctBroadcastPgnDate(
              updatedMetadata,
              roundStartsAt: tabArgs.roundStartsAt,
              lastMoveTime: source.lastMoveTime,
            );
          }
        }
        putIfMissing('White', tabArgs.whiteName);
        putIfMissing('Black', tabArgs.blackName);
        putIfMissing('WhiteFed', tabArgs.whiteFederation);
        putIfMissing('BlackFed', tabArgs.blackFederation);
        // The tab's titles are the list row's. They may only fill a PGN with
        // no titles of its own, or they would mask the title of the day.
        if (!ChessTitleUtils.carriesTitles(updatedMetadata)) {
          putIfMissing('WhiteTitle', tabArgs.whiteTitle);
          putIfMissing('BlackTitle', tabArgs.blackTitle);
        }
        if (tabArgs.whiteFideId != null && tabArgs.whiteFideId! > 0) {
          putIfMissing('WhiteFideId', tabArgs.whiteFideId);
        }
        if (tabArgs.blackFideId != null && tabArgs.blackFideId! > 0) {
          putIfMissing('BlackFideId', tabArgs.blackFideId);
        }
        if (tabArgs.whiteRating > 0) {
          putIfMissing('WhiteElo', tabArgs.whiteRating);
        }
        if (tabArgs.blackRating > 0) {
          putIfMissing('BlackElo', tabArgs.blackRating);
        }
      }
      // Keep the broadcast identity after the share-link rewrite removes
      // upstream URLs from the working PGN.
      for (final tag in const [
        'GameURL',
        'GameUrl',
        'gameUrl',
        'LichessURL',
        'LichessUrl',
        'Site',
        'SiteUrl',
        'Source',
      ]) {
        final ids = LichessMoveAnnotationsService.broadcastIdsFromUrl(
          updatedMetadata[tag]?.toString(),
        );
        if (ids == null) continue;
        updatedMetadata['LichessId'] = ids.gameId;
        updatedMetadata['LichessRoundId'] = ids.roundId;
        break;
      }
      applyDesktopChessEverPgnLinks(
        updatedMetadata,
        game: tabArgs?.sourceGame,
        gameId: gameId ?? tabArgs?.gameId,
        collectionContent: tabArgs?.accessContext?.isCollectionContent ?? false,
      );
      final initialSourceStatus = resolveInitialBoardPgnLiveStatus(
        acceptedLiveStatus: acceptedLiveStatus,
        isDatabaseSnapshot: isDatabaseBoardSnapshot(tabArgs),
        gameId: gameId,
        sourceGameStatus: tabArgs?.sourceGame?.gameStatus,
        parsedResult: updatedMetadata['Result'],
      );
      final finalizedMetadata = finalizeBroadcastPgnMetadata(
        parsedMetadata: updatedMetadata,
        acceptedLiveStatus: initialSourceStatus,
      );
      final isLive = finalizedMetadata[ChessGame.metadataIsLiveKey] == true;
      final isCanonicalBroadcastSource = canonicalBroadcastUpdate || isLive;
      syncTabSourceStatusWithPgnResult(
        gameId: gameId,
        pgnResult: finalizedMetadata['Result'],
      );
      // Where the game ended, when the tab says the moves after it are the
      // reader's analysis; only for the PGN the tab was opened with.
      final argsEndingPly =
          tabArgs != null && tabArgs.pgn.trim() == trimmed
              ? tabArgs.gameEndingPlyIndex
              : null;
      final freshGame = parsed
          .copyWith(metadata: finalizedMetadata)
          .rememberGameEndingPlyIndex(
            argsEndingPly ?? parsed.mainline.length - 1,
          );
      if (cutBroadcastGameId.value != null &&
          gameId != cutBroadcastGameId.value) {
        cutBroadcastGameId.value = null;
        cutEditGeneration.value++;
        undoStack.value.clear();
      }
      if (isCanonicalBroadcastSource) {
        followRecoveryThroughBroadcast(trimmed, freshGame);
      } else if (!isInitialSeed && gameId == null) {
        // Explicit paste/open replaces a scratch game's identity even when
        // its new PGN happens to reach the same position as the old game.
        putRecovery(null);
      }

      final oldGame = chessGame.value;
      final oldPointer = pointer.value;
      final oldPointerPath = _pathFromPointer(oldGame, oldPointer);
      final oldPointerUciPath = <String>[
        for (final move in oldPointerPath) move.uci,
      ];
      final oldRenderedPositionKey = _fenPositionKey(
        _pliesFromPath(oldGame.startingFen, oldPointerPath).last.position.fen,
      );
      final oldMainlineLen = oldGame.mainline.length;
      final wasAtMainlineTip =
          oldPointer.length == 1 &&
          oldMainlineLen > 0 &&
          oldPointer.first == oldMainlineLen - 1;

      // Accepted live rows own the complete canonical tree. Never turn an
      // earlier feed snapshot into local-looking variations. Other same-game
      // reloads (finished/imported/local analysis) retain their existing merge
      // behavior; live analysis needs branch-level provenance before it can be
      // carried safely across canonical feed corrections.
      final hasRetainedTree =
          oldMainlineLen > 0 ||
          (oldGame.detachedRootAnalysis?.isNotEmpty ?? false);
      final localAnnotations =
          isCanonicalBroadcastSource
              ? _reconcileCanonicalBroadcastLocalAnnotations(
                previousBroadcastPgn:
                    lastBroadcastPgn.value ?? lastAppliedPgn.value,
                currentGame: oldGame,
                freshGame: freshGame,
                userNags: currentUserNags,
              )
              : null;
      final reconciledGame =
          clearedAnalysisActive && oldGame.startingFen == freshGame.startingFen
              ? restoreClearedBoardAnalysis(
                checkpoint: oldGame,
                current: clearGameAnalysis(freshGame),
              )
              : localAnnotations != null
              ? localAnnotations.game
              : shouldMergeBroadcastTree(gameId: gameId, currentGame: oldGame)
              ? _mergeBroadcastUpdate(
                oldGame,
                freshGame,
                preserveExistingAnalysis: true,
              )
              : freshGame;
      // A bare feed write between two report rewrites keeps the badges and
      // evals already on these moves (see carryForwardLiveReportAnnotations).
      final game =
          isCanonicalBroadcastSource && !clearedAnalysisActive
              ? removeClearedGeneratedQualityFromOutput(
                carryForwardLiveReportAnnotations(
                  previous: oldGame,
                  incoming: reconciledGame,
                ),
              )
              : reconciledGame;

      final keepLocalEdits =
          localAnnotations?.hasLocalEdits ??
          (gameId != null && hasRetainedTree && dirtySinceLoad.value);
      final followSave =
          isCanonicalBroadcastSource ? followSavedAnalysisThroughFeed() : null;
      if (isCanonicalBroadcastSource) {
        suppressUserNagUndoSnapshot.value = true;
        try {
          ref
              .read(userMoveNagsProvider.notifier)
              .restoreTab(notationStateTabId, localAnnotations!.userNags);
        } finally {
          suppressUserNagUndoSnapshot.value = false;
        }
        undoStack.value.clear();
      }
      dirtySinceLoad.value = keepLocalEdits;
      ownedClipboardActivation.value =
          fromClipboard && boardArgs == null && activeGameId == null
              ? reportActivation.value
              : null;
      lastAppliedPgn.value = trimmed;
      lastBroadcastPgn.value = trimmed;
      appliedBroadcastPly.value =
          isCanonicalBroadcastSource
              ? freshGame.mainline.length
              : game.mainline.length;
      lastAppliedInitialFenKey.value = initialFenKey;
      if (gameId != null) lastAppliedGameId.value = gameId;
      chessGame.value = game;
      pgnHeaders.value = game.metadata.map(
        (k, v) => MapEntry(k, v?.toString() ?? ''),
      );
      loadedFrom.value = origin;
      followSave?.call();

      // Pointer placement on PGN reload:
      //  - first apply for this tree → live games jump to the tip so the
      //    user sees the current position; finished games stay at the root
      //    so the user can play through from the beginning. Detected by
      //    `oldMainlineLen == 0` so subsequent live updates don't yank a
      //    user who has navigated back to the start.
      //  - root → root (user was looking at the start; respect that)
      //  - mainline tip → new tip (live-feed follow behaviour)
      //  - any other valid pointer → preserve (user was exploring; don't
      //    yank them away). If invalid in the new tree, fall back to tip.
      final initialPointer = _pointerForInitialFen(game, boardArgs?.initialFen);
      final shouldApplyInitialPointer =
          initialPointer != null &&
          (oldMainlineLen == 0 ||
              (initialFenKey != null &&
                  initialFenKey != previousInitialFenKey));
      ChessMovePointer newPointer;
      if (shouldApplyInitialPointer) {
        newPointer = initialPointer;
      } else if (oldMainlineLen == 0 && game.mainline.isNotEmpty) {
        newPointer = isLive ? <int>[game.mainline.length - 1] : const <int>[];
      } else if (oldPointer.isEmpty) {
        newPointer = const <int>[];
      } else if (game.mainline.isEmpty) {
        newPointer = const <int>[];
      } else if (wasAtMainlineTip) {
        newPointer = <int>[game.mainline.length - 1];
      } else {
        newPointer = _pointerForLongestSurvivingUciPrefix(
          game,
          oldPointerUciPath,
        );
      }

      // Remount the board (instant cut) unless this apply is a single live
      // move appended at the tip or reconciliation kept the exact position
      // already on screen. Opening a card seeds from the cached card snapshot,
      // then the live-seed refresh re-applies the fresh PGN here; both land
      // under the same `loaded` render-key, so a real position jump still needs
      // a cut. A matching canonical echo behind private analysis must not cut:
      // it can otherwise dispose chessground between pointer-down and
      // pointer-up, dropping the user's next analysis move.
      final isPlainTipAppend =
          oldMainlineLen > 0 &&
          game.mainline.length == oldMainlineLen + 1 &&
          wasAtMainlineTip;
      final newPointerPath = _pathFromPointer(game, newPointer);
      final keepsRenderedPosition =
          _uciPathsEqual(oldPointerUciPath, <String>[
            for (final move in newPointerPath) move.uci,
          ]) &&
          oldRenderedPositionKey ==
              _fenPositionKey(
                _pliesFromPath(
                  game.startingFen,
                  newPointerPath,
                ).last.position.fen,
              );
      if (!isPlainTipAppend && !keepsRenderedPosition) {
        boardCutEpoch.value++;
      }

      pointer.value = newPointer;

      final mainlineGrew = game.mainline.length > oldMainlineLen;

      // New-move indicator. If the live mainline grew and the user is not
      // sitting on the brand-new tip, raise the flag so the floating
      // "Jump to live" pill appears. If the new pointer happens to land
      // on the tip (auto-follow case), clear it instead.
      final landedOnTip =
          newPointer.length == 1 &&
          game.mainline.isNotEmpty &&
          newPointer.first == game.mainline.length - 1;
      recordTip(
        game,
        oldMainlineLen,
        isCanonicalBroadcastSource && wasAtMainlineTip && landedOnTip,
      );
      if (mainlineGrew && isLive && !landedOnTip) {
        hasUnseenMoves.value = true;
      } else if (landedOnTip) {
        hasUnseenMoves.value = false;
      }
      if (logLocalOpen) {
        LocalPgnPerformanceLog.event(
          'board_apply_complete',
          'elapsedMs=${applyClock!.elapsedMilliseconds} '
              'mainline=${game.mainline.length}',
        );
      }
      if (replayKeptDirect && gameId != null) {
        replayKeptDirectMoves(gameId);
      }
    }

    void applyLiveResultStatus(Map<String, dynamic> data) {
      if (hasBroadcastCut(activeGameId)) return;
      final rawStatus = (data['status'] as String?)?.trim();
      final currentGame = chessGame.value;
      final metadata = mergeRecognizedLiveStatusMetadata(
        currentMetadata: currentGame.metadata,
        rawStatus: rawStatus,
      );
      if (metadata == null) return;
      final followSave = followSavedAnalysisThroughFeed();
      final updatedGame = currentGame.copyWith(metadata: metadata);
      chessGame.value = updatedGame;
      pgnHeaders.value = updatedGame.metadata.map(
        (key, value) => MapEntry(key, value?.toString() ?? ''),
      );
      followSave?.call();
    }

    bool tryApplyIncrementalLiveUpdate(
      Map<String, dynamic> data, {
      required String gameId,
      required String origin,
    }) {
      final pgn = (data['pgn'] as String?)?.trim();
      final liveFen = (data['fen'] as String?)?.trim();
      final liveUci = (data['last_move'] as String?)?.trim();
      if (pgn == null ||
          pgn.isEmpty ||
          liveFen == null ||
          liveFen.isEmpty ||
          liveUci == null ||
          liveUci.isEmpty ||
          pgn == lastAppliedPgn.value) {
        return false;
      }
      final previousPgn = lastAppliedPgn.value;
      if (previousPgn == null ||
          !isStrictAppendOnlyBroadcastPgn(
            previousPgn: previousPgn,
            incomingPgn: pgn,
          )) {
        return false;
      }

      final oldGame = chessGame.value;
      final oldMainlineLen = oldGame.mainline.length;
      if (oldMainlineLen == 0) return false;
      if (!doesGameTreeMatchBroadcastPgn(
        game: oldGame,
        broadcastPgn: previousPgn,
      )) {
        return false;
      }

      final plies = _pliesFromPath(oldGame.startingFen, oldGame.mainline);
      if (plies.length != oldMainlineLen + 1) return false;
      final finalPosition = plies.last.position;
      final extraMove = Move.parse(liveUci);
      if (extraMove == null || !finalPosition.isLegal(extraMove)) {
        return false;
      }

      final made = finalPosition.makeSan(extraMove);
      final nextPosition = made.$1;
      if (_fenPositionKey(nextPosition.fen) != _fenPositionKey(liveFen)) {
        return false;
      }

      final oldPointer = pointer.value;
      final wasAtMainlineTip =
          oldPointer.length == 1 && oldPointer.first == oldMainlineLen - 1;
      final clockSeconds =
          finalPosition.turn == Side.white
              ? data['last_clock_white'] as num?
              : data['last_clock_black'] as num?;
      final nextMove = ChessMove(
        num: finalPosition.fullmoves,
        fen: nextPosition.fen,
        san: made.$2,
        uci: extraMove.uci,
        turn:
            finalPosition.turn == Side.black
                ? ChessColor.black
                : ChessColor.white,
        clockTime:
            clockSeconds == null
                ? null
                : formatClockDisplayFromSeconds(clockSeconds.round()),
      );

      final status = (data['status'] as String?)?.trim();
      final apiStatus = GameStatus.fromString(status);
      final metadata =
          mergeRecognizedLiveStatusMetadata(
            currentMetadata: oldGame.metadata,
            rawStatus: status,
          ) ??
          Map<String, dynamic>.of(oldGame.metadata);
      final isLive =
          apiStatus == GameStatus.unknown
              ? oldGame.metadata[ChessGame.metadataIsLiveKey] == true
              : apiStatus.isOngoing;

      final updatedGame = oldGame
          .copyWith(
            metadata: metadata,
            mainline: <ChessMove>[...oldGame.mainline, nextMove],
          )
          .rememberGameEndingPlyIndex(oldGame.mainline.length);
      final initialFenKey = _nullableFenPositionKey(boardArgs?.initialFen);
      final notationStateTabId = activeTabId ?? 'board-default';
      final currentUserNags =
          ref.read(userMoveNagsProvider)[notationStateTabId] ??
          const <int, List<int>>{};
      final retainedUserNags = <int, List<int>>{
        for (final entry in currentUserNags.entries)
          if (entry.key >= 0 && entry.key < oldMainlineLen)
            entry.key: List<int>.unmodifiable(entry.value),
      };
      final followSave = followSavedAnalysisThroughFeed();
      suppressUserNagUndoSnapshot.value = true;
      try {
        ref
            .read(userMoveNagsProvider.notifier)
            .restoreTab(notationStateTabId, retainedUserNags);
      } finally {
        suppressUserNagUndoSnapshot.value = false;
      }
      undoStack.value.clear();
      dirtySinceLoad.value = retainedUserNags.isNotEmpty;
      if (currentRecovery() != null) {
        // The fast path's working tree may be cleared; recovery needs the
        // canonical PGN, not that stripped tree, as its new feed baseline.
        followRecoveryThroughBroadcast(pgn, ChessGame.fromPgn('', pgn));
      }
      lastAppliedPgn.value = pgn;
      lastBroadcastPgn.value = pgn;
      appliedBroadcastPly.value = updatedGame.mainline.length;
      final incrementalTime = DateTime.tryParse(
        data['last_move_time'] as String? ?? '',
      );
      if (incrementalTime != null) {
        appliedBroadcastTime.value = incrementalTime;
      }
      lastAppliedInitialFenKey.value = initialFenKey;
      lastAppliedGameId.value = gameId;
      chessGame.value = updatedGame;
      pgnHeaders.value = updatedGame.metadata.map(
        (k, v) => MapEntry(k, v?.toString() ?? ''),
      );
      loadedFrom.value = origin;
      followSave?.call();

      if (oldPointer.isEmpty) {
        pointer.value = const <int>[];
      } else if (wasAtMainlineTip) {
        pointer.value = <int>[updatedGame.mainline.length - 1];
      } else {
        pointer.value =
            _isPointerValid(updatedGame, oldPointer)
                ? oldPointer
                : <int>[updatedGame.mainline.length - 1];
      }

      final landedOnTip =
          pointer.value.length == 1 &&
          pointer.value.first == updatedGame.mainline.length - 1;
      recordTip(updatedGame, oldMainlineLen, wasAtMainlineTip && landedOnTip);
      if (isLive && !landedOnTip) {
        hasUnseenMoves.value = true;
      } else if (landedOnTip) {
        hasUnseenMoves.value = false;
      }

      return true;
    }

    bool syncLiveGameRowWithDesktopSurfaces(
      String gameId,
      LiveGameUpdate update, {
      bool serverConfirmedRegression = false,
    }) {
      if (gameId.trim().isEmpty) return false;
      final currentBase = ref.read(baseGameProvider(gameId));
      final legacySummary =
          boardArgs == null
              ? _findSummaryById(
                ref.read(tournamentGamesProvider)?.games ??
                    const <TournamentGameSummary>[],
                gameId,
              )
              : null;
      final argsSummary =
          boardArgs == null
              ? legacySummary
              : _findSummaryById(
                boardArgs.eventGames.isNotEmpty
                    ? boardArgs.eventGames
                    : boardArgs.routeGames,
                gameId,
              );
      final argsSeed =
          boardArgs?.sourceGame ??
          (argsSummary == null
              ? null
              : _gamesTourModelFromSummary(argsSummary).copyWith(
                pgn:
                    (boardArgs?.pgn.trim().isNotEmpty ?? false)
                        ? boardArgs!.pgn
                        : argsSummary.pgn,
                fen:
                    (boardArgs?.fenSeed ?? boardArgs?.initialFen)
                                ?.trim()
                                .isNotEmpty ==
                            true
                        ? (boardArgs?.fenSeed ?? boardArgs?.initialFen)!.trim()
                        : argsSummary.fen,
              ));
      final sourceGame = selectFreshestBoardLiveBase(
        currentBase: currentBase,
        argsSeed: argsSeed,
      );
      final mergedCandidate =
          sourceGame == null
              ? null
              : mergeLiveGameUpdateWithBase(
                baseGame: sourceGame,
                update: update,
                serverConfirmed: serverConfirmedRegression,
              );
      GamesTourModel? mergedGame;
      var acceptedWholeRow = true;

      if (mergedCandidate != null) {
        // Share one coherent snapshot with live cards, but never regress it:
        // a card stream (a separate Supabase channel) can deliver a fresher row
        // than this board sync. A rejected candidate must not leak through the
        // tab args or rail summaries either, otherwise the Board can still move
        // backwards despite protecting only the shared provider write.
        if (!shouldAcceptFocusedLiveCandidate(
          current: sourceGame!,
          incoming: mergedCandidate,
          serverConfirmedRegression: serverConfirmedRegression,
          heldPositionReset:
              !serverConfirmedRegression &&
              liveUpdateHoldsPlayedPosition(
                baseGame: sourceGame,
                update: update,
              ),
        )) {
          acceptedWholeRow = false;
          // Position freshness and metadata freshness are independent. The
          // first snapshot on a recreated channel can trail the retained PGN
          // while still carrying a corrected player pair or the first terminal
          // result. Keep the current position/clocks but accept those safe
          // fields exactly as live cards do.
          mergedGame = mergeIndependentLiveGameMetadata(
            sourceGame,
            mergedCandidate,
          );
        } else {
          mergedGame = mergedCandidate;
        }
        // The Board args can themselves be fresher than a still-retained card
        // base. Publish the selected winner so compact clock/player leaves do
        // not keep rendering the older non-null base.
        if (currentBase != mergedGame) {
          ref.read(baseGameProvider(gameId).notifier).state = mergedGame;
        }
      }

      final rawUpdatePgn = update.pgn?.trim();
      final updatePgn =
          update.isFullRow && (rawUpdatePgn == null || rawUpdatePgn.isEmpty)
              ? '*'
              : rawUpdatePgn;
      final mergedPgn = mergedGame?.pgn?.trim();
      final livePgn =
          mergedPgn != null && mergedPgn.isNotEmpty ? mergedPgn : updatePgn;
      final updateFen = update.fen?.trim();
      final liveFen =
          (mergedGame?.fen?.trim().isNotEmpty ?? false)
              ? mergedGame!.fen!.trim()
              : updateFen;
      // Realtime status is canonical here. `effectiveGameStatus` is a UI
      // fallback that may infer a result from clocks/position and must never
      // turn an ongoing authoritative row into a terminal rail/tab snapshot.
      final liveStatus =
          mergedGame?.gameStatus ?? GameStatus.fromString(update.status);
      final liveLastMoveTime =
          mergedGame?.lastMoveTime ??
          (update.lastMoveTime == null
              ? null
              : DateTime.tryParse(update.lastMoveTime!));
      final hasStarted =
          mergedGame?.hasStarted ??
          ((update.lastMove?.trim().isNotEmpty ?? false) ||
              (livePgn?.isNotEmpty ?? false));

      ref.read(boardTabGameArgsByTabIdProvider.notifier).update((tabs) {
        var changed = false;
        final nextTabs = <String, BoardTabGameArgs>{};
        for (final entry in tabs.entries) {
          final args = entry.value;
          final ownsGame = args.gameId == gameId;
          if (!ownsGame) {
            nextTabs[entry.key] = args;
            continue;
          }

          final normalizedCurrentPgn = args.pgn.trim();
          final normalizedCurrentFen = args.fenSeed?.trim() ?? '';
          final shouldClearFen =
              update.isFullRow &&
              liveFen == null &&
              normalizedCurrentFen.isNotEmpty;
          final shouldUpdatePgn =
              livePgn != null &&
              livePgn.isNotEmpty &&
              livePgn != normalizedCurrentPgn;
          final shouldUpdateFen =
              shouldClearFen ||
              (liveFen != null &&
                  liveFen.isNotEmpty &&
                  liveFen != normalizedCurrentFen);
          final selectedSummary = _findSummaryById(
            args.eventGames.isNotEmpty ? args.eventGames : args.routeGames,
            gameId,
          );
          final currentStatus =
              args.sourceGame?.gameStatus ??
              selectedSummary?.status ??
              GameStatus.unknown;
          final shouldUpdateStatus =
              liveStatus != GameStatus.unknown && liveStatus != currentStatus;
          final liveWhitePlayer = mergedGame?.whitePlayer;
          final liveBlackPlayer = mergedGame?.blackPlayer;
          final shouldUpdatePlayers =
              liveWhitePlayer != null &&
              liveBlackPlayer != null &&
              (liveWhitePlayer != args.sourceGame?.whitePlayer ||
                  liveBlackPlayer != args.sourceGame?.blackPlayer ||
                  liveWhitePlayer.name != args.whiteName ||
                  liveBlackPlayer.name != args.blackName);

          // Clock and last-move timestamps are consumed by small live leaves.
          // Mirroring those high-frequency fields into immutable tab args would
          // invalidate the board, notation, engine, and entire rail even though
          // the chess position did not change.
          if (!shouldUpdatePgn &&
              !shouldUpdateFen &&
              !shouldUpdateStatus &&
              !shouldUpdatePlayers) {
            nextTabs[entry.key] = args;
            continue;
          }

          final updatedEventGames = _syncLiveGameSummaryList(
            args.eventGames,
            gameId: gameId,
            pgn: livePgn,
            fen: liveFen,
            status: liveStatus,
            lastMoveTime: liveLastMoveTime,
            hasStarted: hasStarted,
            whitePlayer: liveWhitePlayer,
            blackPlayer: liveBlackPlayer,
          );
          final updatedRouteGames = _syncLiveGameSummaryList(
            args.routeGames,
            gameId: gameId,
            pgn: livePgn,
            fen: liveFen,
            status: liveStatus,
            lastMoveTime: liveLastMoveTime,
            hasStarted: hasStarted,
            whitePlayer: liveWhitePlayer,
            blackPlayer: liveBlackPlayer,
          );
          final shouldUpdateSourceGame = mergedGame != null;
          if (!shouldUpdatePgn &&
              !shouldUpdateFen &&
              !shouldUpdateSourceGame &&
              identical(updatedEventGames, args.eventGames) &&
              identical(updatedRouteGames, args.routeGames)) {
            nextTabs[entry.key] = args;
            continue;
          }
          final nextArgs = args.copyWith(
            // A live tick of the same game is not a replacement: keep the
            // seed lifetime so a save on this board keeps its baseline.
            retainedSeedIdentity: args.retainedSeedIdentity ?? args,
            pgn: shouldUpdatePgn ? livePgn : null,
            fenSeed: shouldUpdateFen ? liveFen : null,
            clearFenSeed: shouldClearFen,
            sourceGame: shouldUpdateSourceGame ? mergedGame : null,
            whiteName: shouldUpdatePlayers ? liveWhitePlayer.name : null,
            blackName: shouldUpdatePlayers ? liveBlackPlayer.name : null,
            whiteFederation:
                shouldUpdatePlayers ? liveWhitePlayer.federation : null,
            blackFederation:
                shouldUpdatePlayers ? liveBlackPlayer.federation : null,
            whiteTitle: shouldUpdatePlayers ? liveWhitePlayer.title : null,
            blackTitle: shouldUpdatePlayers ? liveBlackPlayer.title : null,
            whiteRating: shouldUpdatePlayers ? liveWhitePlayer.rating : null,
            blackRating: shouldUpdatePlayers ? liveBlackPlayer.rating : null,
            whiteFideId: shouldUpdatePlayers ? liveWhitePlayer.fideId : null,
            blackFideId: shouldUpdatePlayers ? liveBlackPlayer.fideId : null,
            eventGames:
                identical(updatedEventGames, args.eventGames)
                    ? null
                    : updatedEventGames,
            routeGames:
                identical(updatedRouteGames, args.routeGames)
                    ? null
                    : updatedRouteGames,
          );
          changed = true;
          nextTabs[entry.key] = nextArgs;
        }
        return changed ? nextTabs : tabs;
      });
      if (!acceptedWholeRow && mergedGame != null) {
        applyLiveResultStatus(<String, dynamic>{
          'status': mergedGame.gameStatus.displayText,
        });
      }
      return acceptedWholeRow;
    }

    // Pull in any newly dropped/tapped PGN. The drop zone and the
    // TournamentPgnLoader both push imports into this provider.
    ref.listen<PgnImport?>(pgnIntakeProvider, (previous, next) {
      if (next == null || next == previous) return;
      // Game-bearing Board tabs are isolated by `BoardTabGameArgs`; a global
      // import from another tab must not overwrite this tab's analysis tree.
      if (boardArgs != null) return;
      // Wipe stale arrows/circles + NAGs before replacing the tree so a
      // drag-drop of a fresh PGN does not inherit the previous game's ink.
      if (chessGame.value.mainline.isNotEmpty) {
        final tabId = activeTabId ?? 'board-default';
        ref.read(boardAnnotationsProvider(tabId).notifier).clear();
        ref.read(userMoveNagsProvider.notifier).clearTab(tabId);
      }
      if (activeTabId != null) {
        ref
            .read(boardTabAttachedLibrarySaveOriginByTabIdProvider.notifier)
            .clear(activeTabId);
      }
      applyPgn(next.pgn, origin: next.path, gameId: next.gameId);
    });

    // Seed from the active tab first. This is the desktop equivalent of the
    // mobile screen provider owning one navigator state per route instance:
    // each game tab has its own immutable open args, while the scratch Board
    // tab falls back to the legacy global PGN intake.
    useEffect(
      () {
        final args = boardArgs;
        if (args != null) {
          Future.microtask(() {
            if (!context.mounted) return;
            if (args.pgn.trim().isNotEmpty) {
              applyPgn(
                args.pgn,
                origin: 'tab:${args.label}',
                isInitialSeed: true,
                gameId: args.gameId,
                canonicalBroadcastUpdate: shouldCanonicalizeBoardArgsPgn(
                  isDatabaseSnapshot: isDatabaseBoardSnapshot(args),
                  restoredGameIsLive:
                      restoredSession?.game.metadata[ChessGame
                          .metadataIsLiveKey] ==
                      true,
                  sourceGameStatus: args.sourceGame?.gameStatus,
                ),
              );
              return;
            }
            // Build-tree tabs are opened with an empty PGN plus a starting
            // FEN. On remount, the saved session is the source of truth; do
            // not let those initial args reseed the board and erase user moves.
            if (!shouldApplyEmptyBoardArgsSeed(
              hasRestoredSession: restoredSession != null,
              hasCurrentMoves: chessGame.value.mainline.isNotEmpty,
              dirtySinceLoad: dirtySinceLoad.value,
              loadedFrom: loadedFrom.value,
            )) {
              return;
            }
            final headers = _headersFromBoardArgs(args);
            final fenSeed = (args.initialFen ?? args.fenSeed)?.trim();
            chessGame.value = _emptyChessGame.copyWith(
              startingFen:
                  (fenSeed == null || fenSeed.isEmpty)
                      ? _emptyChessGame.startingFen
                      : fenSeed,
              metadata: <String, dynamic>{
                ..._emptyChessGame.metadata,
                ...headers,
              },
            );
            pgnHeaders.value = headers;
            pointer.value = const <int>[];
            loadedFrom.value = 'tab:${args.label}';
            if (args.gameId != null) {
              replayKeptDirectMoves(args.gameId);
            }
          });
          return null;
        }

        final seed = latestPgnImport;
        if (seed != null && seed.pgn.trim().isNotEmpty) {
          Future.microtask(() {
            if (!context.mounted) return;
            applyPgn(
              seed.pgn,
              origin: 'seed:${seed.path}',
              isInitialSeed: true,
              gameId: seed.gameId,
            );
          });
        }
        return null;
      },
      [
        activeTabId,
        boardArgs?.gameId,
        boardArgs?.pgn,
        boardArgs?.fenSeed,
        boardArgs?.initialFen,
        latestPgnImport?.path,
        latestPgnImport?.pgn,
        latestPgnImport?.gameId,
      ],
    );

    // Gamebase / position-search rows frequently open Board tabs with only a
    // game id and header metadata. Hydrate those tabs before the notation pane
    // concludes the game has no moves.
    useEffect(() {
      final args = boardArgs;
      final tabId = activeTabId;
      final gameId = args?.gameId?.trim();
      if (args == null ||
          tabId == null ||
          gameId == null ||
          gameId.isEmpty ||
          pgnHasMoves(args.pgn)) {
        return null;
      }

      final requestToken = ++boardTabPgnHydrationToken.value;
      Future.microtask(() async {
        final hydratedPgn = await resolveBoardTabPgn(
          gameId: gameId,
          initialPgn: args.pgn,
          fetchSupabasePgn:
              (id) => ref.read(gameRepositoryProvider).getGamePgn(id),
          fetchGamebaseGameWithPgn:
              (id) => ref.read(gamebaseRepositoryProvider).getGameWithPgn(id),
        );

        if (!context.mounted ||
            requestToken != boardTabPgnHydrationToken.value ||
            !pgnHasMoves(hydratedPgn)) {
          return;
        }

        final currentActiveId = ref.read(desktopTabsProvider).activeId;
        final currentArgs = ref.read(boardTabGameArgsByTabIdProvider)[tabId];
        if (!shouldPersistHydratedBoardTabPgn(
          hydratedTabId: tabId,
          currentArgs: currentArgs,
          expectedGameId: gameId,
        )) {
          return;
        }

        final pgn = hydratedPgn!.trim();
        final argsToHydrate = currentArgs!;
        ref
            .read(boardTabGameArgsByTabIdProvider.notifier)
            .update(
              (m) => <String, BoardTabGameArgs>{
                ...m,
                tabId: argsToHydrate.copyWith(
                  pgn: pgn,
                  sourceGame: argsToHydrate.sourceGame?.copyWith(pgn: pgn),
                ),
              },
            );

        if (!shouldApplyHydratedBoardTabPgn(
          activeTabId: currentActiveId,
          hydratedTabId: tabId,
        )) {
          return;
        }
        applyPgn(pgn, origin: 'hydrate:${argsToHydrate.label}', gameId: gameId);
      });

      return null;
    }, [activeTabId, boardArgs?.gameId, boardArgs?.pgn, boardArgs?.initialFen]);

    void applySyncedLiveRow(
      String gameId,
      LiveGameUpdate update, {
      required String origin,
    }) {
      if (hasBroadcastCut(gameId)) return;
      final data = update.toLegacyMap();
      final rawPgn = update.pgn?.trim();
      final pgn =
          update.isFullRow && (rawPgn == null || rawPgn.isEmpty) ? '*' : rawPgn;
      if (pgn == null || pgn.isEmpty) {
        applyLiveResultStatus(data);
        return;
      }
      final appliedIncrementally = tryApplyIncrementalLiveUpdate(
        data,
        gameId: gameId,
        origin: origin,
      );
      if (!appliedIncrementally) {
        applyPgn(
          pgn,
          origin: origin,
          gameId: gameId,
          acceptedLiveStatus: data['status'] as String?,
          canonicalBroadcastUpdate: true,
          replayKeptDirect: false,
        );
      }
      // Keep the accepted row status last. `applyPgn` can no-op for an
      // identical PGN or retain the previous tree after a parse error; neither
      // path may discard a terminal row result.
      applyLiveResultStatus(data);
      replayKeptDirectMoves(gameId);
      final streamState = ref
          .read(directBroadcastStreamHubProvider)
          .streamStateForGame(gameId);
      if (streamState != null &&
          streamState.ply == appliedBroadcastPly.value &&
          GameStatus.fromString(streamState.status).isFinished) {
        applyLiveResultStatus(<String, dynamic>{'status': streamState.status});
      }
    }

    bool focusedGameIsStillActive(String gameId) {
      final tabId = activeTabId;
      if (tabId != null) {
        return ref.read(boardTabOnScreenProvider(tabId)) &&
            ref.read(boardTabGameArgsByTabIdProvider)[tabId]?.gameId == gameId;
      }
      return ref.read(tournamentGamesProvider)?.activeGameId == gameId;
    }

    void confirmRejectedLiveRegression(
      String gameId,
      LiveGameUpdate rejectedUpdate,
    ) {
      final current = ref.read(baseGameProvider(gameId));
      if (current == null) return;
      final confirmationKey = LiveGameRegressionConfirmationKey.from(
        current: current,
        rejectedUpdate: rejectedUpdate,
      );
      final pending = pendingLiveRegressionConfirmations.value;
      final existing = pending[gameId];
      if (existing?.key == confirmationKey) return;
      existing?.subscription.close();
      pending.remove(gameId);

      var completedBeforeRegistration = false;
      void finishConfirmation() {
        final currentPending = pending[gameId];
        if (currentPending == null) {
          completedBeforeRegistration = true;
          return;
        }
        if (currentPending.key != confirmationKey) return;
        pending.remove(gameId);
        currentPending.subscription.close();
      }

      final confirmationProvider = liveGameRegressionConfirmationProvider(
        confirmationKey,
      );
      final subscription = ref.listenManual<AsyncValue<LiveGameUpdate?>>(
        confirmationProvider,
        (_, next) {
          if (next.isLoading) return;
          final confirmed = next.valueOrNull;
          if (confirmed == null) {
            finishConfirmation();
            return;
          }
          LiveGameUpdate? retryAgainstLatestBaseline;
          try {
            if (!context.mounted) return;
            if (!focusedGameIsStillActive(gameId)) return;
            if (!confirmationKey.matchesCurrentPosition(
              ref.read(baseGameProvider(gameId)),
            )) {
              // The exact read is still canonical, but a clock/player/status
              // tick changed the baseline while it was in flight. Reconfirm
              // against that latest baseline instead of silently losing a
              // one-off takeback/correction that may never be re-emitted.
              retryAgainstLatestBaseline = confirmed;
              return;
            }
            if (!syncLiveGameRowWithDesktopSurfaces(
              gameId,
              confirmed,
              serverConfirmedRegression: true,
            )) {
              return;
            }
            applySyncedLiveRow(
              gameId,
              confirmed,
              origin: 'confirmed-live:$gameId',
            );
          } finally {
            finishConfirmation();
            final retry = retryAgainstLatestBaseline;
            if (retry != null) {
              scheduleMicrotask(() {
                if (!context.mounted || !focusedGameIsStillActive(gameId)) {
                  return;
                }
                if (syncLiveGameRowWithDesktopSurfaces(gameId, retry)) {
                  applySyncedLiveRow(
                    gameId,
                    retry,
                    origin: 'reconfirmed-live:$gameId',
                  );
                } else {
                  confirmRejectedLiveRegression(gameId, retry);
                }
              });
            }
          }
        },
        fireImmediately: true,
      );
      if (completedBeforeRegistration) {
        subscription.close();
      } else {
        pending[gameId] = (key: confirmationKey, subscription: subscription);
      }
    }

    // A focused Board must not depend on Realtime alone. Supabase channels can
    // pause (browser lifecycle), drop, or silently stop delivering while REST
    // keeps working; the board then sits on its pre-start seed forever with
    // "No move played yet." This handler is refreshed every build below so the
    // timer always calls the current arbitration/apply path.
    final livePollHandler = useRef<
      void Function(String, LiveGameUpdate, {required String origin})?
    >(null);
    final lastHandled = useRef<LiveGameUpdate?>(null);

    void requestDirectGapOrCorrectionRead(
      String gameId,
      LiveGameUpdate trigger,
    ) {
      final hub = ref.read(directBroadcastStreamHubProvider);
      boardGapReadCoordinator.value.request(
        gameId: gameId,
        trigger: trigger,
        ask: (id, t) => ref.read(liveRowCheckProvider).ask(id, t),
        isStillActive: () => context.mounted && focusedGameIsStillActive(gameId),
        latestStreamPly: () => hub.latestPlyForGame(gameId),
        latestStreamFen: () => hub.streamStateForGame(gameId)?.fen,
        isStreamAlive: () => hub.isGameStreamAlive(gameId),
        recentStreamMoves: () => hub.recentMovesForGame(gameId),
        boardAppliedPly: () => appliedBroadcastPly.value,
        onAccepted: (fetched, {required isCorrection}) {
          final fetchedTime = DateTime.tryParse(fetched.lastMoveTime ?? '');
          if (fetchedTime != null) {
            appliedBroadcastTime.value = fetchedTime;
          }
          final streamState = hub.streamStateForGame(gameId);
          final streamAlive = hub.isGameStreamAlive(gameId);
          final latestStreamPly = hub.latestPlyForGame(gameId);
          final shouldClearExpired =
              streamState != null &&
              !streamState.isProtected(
                streamAlive: streamAlive,
                now: clock.now(),
                protectionWindow: hub.directProtectionWindow,
              );
          if (shouldClearExpired) {
            hub.clearStreamStateForGame(gameId);
          }
          final behindStream =
              streamAlive &&
              latestStreamPly != null &&
              (liveUpdateKnownPly(fetched) ?? -1) < latestStreamPly;
          final base = ref.read(baseGameProvider(gameId));
          if ((!behindStream || isCorrection || shouldClearExpired) &&
              (isCorrection ||
                  shouldClearExpired ||
                  !isLateDbUpdateComparedToBase(base, fetched))) {
            syncLiveGameRowWithDesktopSurfaces(
              gameId,
              fetched,
              serverConfirmedRegression: isCorrection || shouldClearExpired,
            );
          }
          applySyncedLiveRow(gameId, fetched, origin: 'direct-gap:$gameId');
        },
      );
    }

    void handleLiveUpdate(
      String gameId,
      LiveGameUpdate update, {
      required String origin,
    }) {
      final hub = ref.read(directBroadcastStreamHubProvider);
      final now = clock.now();
      final streamState = hub.streamStateForGame(gameId);
      final streamAlive = hub.isGameStreamAlive(gameId);
      final streamProtected = hub.isDirectPositionProtected(gameId, now: now);
      final decision = classifyBoardLiveUpdate(
        update: update,
        boardAppliedPly: appliedBroadcastPly.value,
        boardAppliedTime: appliedBroadcastTime.value,
        lastAppliedPgn: lastAppliedPgn.value,
        sharedBase: ref.read(baseGameProvider(gameId)),
        streamProtected: streamProtected,
      );
      if (decision == BoardLiveUpdateDecision.dropLateForBoard) {
        return;
      }
      if (decision == BoardLiveUpdateDecision.applyToBoardOnly) {
        lastLiveUpdateAt.value = now;
        lastHandled.value = update;
        final time = DateTime.tryParse(update.lastMoveTime ?? '');
        if (time != null) appliedBroadcastTime.value = time;
        applySyncedLiveRow(gameId, update, origin: origin);
        return;
      }
      if (decision == BoardLiveUpdateDecision.applyDirectDelta) {
        syncLiveGameRowWithDesktopSurfaces(
          gameId,
          update,
          serverConfirmedRegression: update.isDirectCorrection,
        );
        if (hasBroadcastCut(gameId)) return;
        // Item 11: always apply terminal results immediately even with mt: null.
        if (GameStatus.fromString(update.status).isFinished) {
          applyLiveResultStatus(update.toLegacyMap());
        }
        if (!update.isDirectCorrection ||
            (update.directPly != null &&
                update.directPly! > appliedBroadcastPly.value)) {
          replayKeptDirectMoves(gameId);
        }
        if (update.directPly == appliedBroadcastPly.value) {
          final canonicalFen = _canonicalBroadcastFenAtPly(
            chessGame.value,
            appliedBroadcastPly.value,
          );
          final matchesFen =
              update.fen == null ||
              canonicalFen == null ||
              directPositionKey(canonicalFen) == directPositionKey(update.fen);
          if (matchesFen) {
            lastLiveUpdateAt.value = now;
            final time = DateTime.tryParse(update.lastMoveTime ?? '');
            if (time != null) appliedBroadcastTime.value = time;
            return;
          }
          requestDirectGapOrCorrectionRead(
            gameId,
            LiveGameUpdate(
              gameId: update.gameId,
              pgn: update.pgn,
              fen: update.fen,
              lastMove: update.lastMove,
              lastMoveTime: update.lastMoveTime,
              lastClockWhite: update.lastClockWhite,
              lastClockBlack: update.lastClockBlack,
              status: update.status,
              players: update.players,
              isFullRow: update.isFullRow,
              isDirectStream: update.isDirectStream,
              isDirectSnapshot: update.isDirectSnapshot,
              isDirectCorrection: true,
              directPly: update.directPly,
              clearLastMove: update.clearLastMove,
              clearMoveTime: update.clearMoveTime,
            ),
          );
          return;
        }
        final appended = tryAppendDirectMoveToBroadcastGame(
          currentGame: chessGame.value,
          currentCanonicalPly: appliedBroadcastPly.value,
          delta: update,
          currentPointer: pointer.value,
        );
        if (appended != null) {
          final followSave = followSavedAnalysisThroughFeed();
          lastLiveUpdateAt.value = now;
          lastBroadcastPgn.value = appended.canonicalBroadcastPgn;
          appliedBroadcastPly.value = update.directPly!;
          final time = DateTime.tryParse(update.lastMoveTime ?? '');
          if (time != null) appliedBroadcastTime.value = time;
          chessGame.value = appended.game;
          pgnHeaders.value = appended.game.metadata.map(
            (key, value) => MapEntry(key, value?.toString() ?? ''),
          );
          pointer.value = appended.pointer;
          recordTip(
            appended.game,
            appliedBroadcastPly.value - 1,
            appended.wasAtMainlineTip && appended.landedOnTip,
          );
          if (appended.isLive && !appended.landedOnTip) {
            hasUnseenMoves.value = true;
          } else if (appended.landedOnTip) {
            hasUnseenMoves.value = false;
          }
          followSave?.call();
          return;
        }
        // Gap, illegal move, FEN mismatch, or correction: read full row once.
        requestDirectGapOrCorrectionRead(gameId, update);
        return;
      }
      if (!update.isDirectStream && streamState != null) {
        final reconciled = reconcileDirectLiveGame(
          streamState: streamState,
          dbRow: update,
          streamAlive: streamAlive,
          now: now,
          retainedPgn: lastAppliedPgn.value,
        );
        if (reconciled.action == DirectReconcileAction.databaseAhead) {
          hub.advanceStreamStateForGame(reconciled.advancedState!);
        } else if (reconciled.action == DirectReconcileAction.useStreamView &&
            !reconciled.dbMatchedStreamPosition &&
            (liveUpdateKnownPly(update) ?? 0) > streamState.ply) {
          // More moves than the stream, but not its game: taken back since.
          return;
        } else if (reconciled.action ==
            DirectReconcileAction.handBackToDatabase) {
          hub.clearStreamStateForGame(gameId);
        } else if (reconciled.action ==
            DirectReconcileAction.needsConfirmedRead) {
          requestDirectGapOrCorrectionRead(gameId, update);
          return;
        }
      }
      lastLiveUpdateAt.value = now;
      lastHandled.value = update;
      final updateTime = DateTime.tryParse(update.lastMoveTime ?? '');
      if (updateTime != null) {
        appliedBroadcastTime.value = updateTime;
      }
      if (!syncLiveGameRowWithDesktopSurfaces(gameId, update)) {
        confirmRejectedLiveRegression(gameId, update);
        return;
      }
      applySyncedLiveRow(gameId, update, origin: origin);
    }

    livePollHandler.value = handleLiveUpdate;

    // Subscribe to live updates for the currently active tournament
    // game. When the user taps a card, `activeGameId` is set; open a
    // Supabase Realtime channel for it and reparse the PGN on every
    // update. Reset state only when the gameId genuinely changed AND no
    // PGN has been applied for it yet — the intake listener can fire in
    // the same build, in which case we leave the just-replayed tree
    // alone.
    final lastShapeTabId = useRef<String?>(null);
    final lastLiveSeed = useRef<(String, Object)?>(null);
    useEffect(() {
      final currentTabId = activeTabId;
      final isTabSwitched = currentTabId != lastShapeTabId.value;
      if (activeGameId != lastAppliedGameId.value) {
        final priorGameId = lastAppliedGameId.value;
        if (cutBroadcastGameId.value != null &&
            !hasBroadcastCut(activeGameId)) {
          cutBroadcastGameId.value = null;
          cutEditGeneration.value++;
          undoStack.value.clear();
        }
        if (boardArgs == null) {
          reportActivation.value = Object();
          savedSourceSeedPgn.value = null;
          hasCommittedSave.value = false;
          lastSavedAnalysisPgn.value = null;
          lastBroadcastPgn.value = null;
        }
        lastAppliedGameId.value = activeGameId;
        if (activeGameId != null) {
          lastAppliedPgn.value = null;
          lastBroadcastPgn.value = null;
          appliedBroadcastPly.value = 0;
          appliedBroadcastTime.value = null;
          boardGapReadCoordinator.value.cancel();
          lastAppliedInitialFenKey.value = null;
          chessGame.value = _emptyChessGame;
          pgnHeaders.value = const {};
          pointer.value = const <int>[];
        }
        // Within-tab game switch: wipe stale user-drawn arrows / circles
        // and NAGs so annotations from the previous game don't bleed into
        // the new one. Skip when the tab itself changed (each tab owns its
        // own annotation state, keyed by tabId) and skip first-ever load
        // (no priorGameId).
        if (!isTabSwitched && priorGameId != null && currentTabId != null) {
          ref.read(boardAnnotationsProvider(currentTabId).notifier).clear();
          ref.read(userMoveNagsProvider.notifier).clearTab(currentTabId);
        }
      }
      lastShapeTabId.value = currentTabId;
      return null;
    }, [activeGameId, activeTabId]);

    // Live broadcast snapshot for PGN sync. Do not watch this provider in the
    // root pane: every broadcast push would rebuild the board, notation, and
    // engine rail. Player headers watch the freshness-arbitrated base snapshot
    // below, so a rejected out-of-order packet cannot flash a stale clock.
    if (isOnScreen && activeGameId != null) {
      // Keep the focused game's shared arbitration snapshot alive for the
      // entire foreground Board lifetime, including while the user reviews an
      // earlier ply and the live-clock leaf is intentionally detached. Exact
      // takeback confirmation revalidates against this snapshot; letting the
      // autoDispose family vanish mid-read would incorrectly drop a legitimate
      // correction. A listener retains it without rebuilding the Board on
      // high-frequency clock changes.
      ref.listen<GamesTourModel?>(baseGameProvider(activeGameId), (_, __) {});
      final seedSource = boardArgs?.sourceGame;
      if (seedSource != null &&
          seedSource.gameId == activeGameId &&
          ref.read(baseGameProvider(activeGameId)) == null) {
        final seedGameId = activeGameId;
        Future.microtask(() {
          if (!context.mounted || !focusedGameIsStillActive(seedGameId)) return;
          if (ref.read(baseGameProvider(seedGameId)) == null) {
            ref.read(baseGameProvider(seedGameId).notifier).state = seedSource;
          }
        });
      }
      ref.listen<AsyncValue<LiveStreamArrival<LiveGameUpdate?>>>(
        liveGameUpdateArrivalStreamProvider(activeGameId),
        (previous, next) {
          next.whenData((arrival) {
            final update = arrival.value;
            if (update == null) return;
            handleLiveUpdate(
              activeGameId,
              update,
              origin: 'live:$activeGameId',
            );
          });
        },
      );
      final liveArrival =
          ref
              .read(liveGameUpdateArrivalStreamProvider(activeGameId))
              .valueOrNull;
      final liveUpdate = liveArrival?.value;
      // Seed each arrival once. Replaying it on every build re-parsed the PGN
      // whenever applyPgn's no-op guard missed, built a new game, rebuilt the
      // pane and seeded again: a full notation rebuild on every frame (about
      // 8 ms a frame on web) for as long as the game stayed open. New
      // arrivals still reach handleLiveUpdate through the listener above.
      final previousSeed = lastLiveSeed.value;
      final alreadySeeded =
          previousSeed != null &&
          previousSeed.$1 == activeGameId &&
          identical(previousSeed.$2, liveArrival) &&
          lastAppliedPgn.value != null;
      if (liveUpdate != null && !alreadySeeded) {
        lastLiveSeed.value = (activeGameId, liveArrival!);
        Future.microtask(() {
          if (!context.mounted || !focusedGameIsStillActive(activeGameId)) {
            return;
          }
          handleLiveUpdate(
            activeGameId,
            liveUpdate,
            origin: 'seed:$activeGameId',
          );
        });
      }
    }

    // REST safety net for the focused broadcast game. Realtime is the primary
    // per-move path, but when its channel is paused or silently dead the Board
    // used to keep the opening position and an empty notation for the rest of
    // the game (the Total Chess round-8 report). Read the exact row only when
    // no live packet has arrived recently, and feed it through the same
    // freshness arbitration so a late read can never move the board backwards.
    // A minimised window or hidden browser tab pauses Realtime, which would
    // leave this poll as the only transport, reading the full row every 5 s
    // for a board nobody sees. It stops with the surface; on resume Realtime
    // reconnects and seeds the latest row, and the poll restarts here.
    useEffect(() {
      if (!shouldRunLiveBoardSafetyPoll(
        isForegroundTab: isOnScreenSurface,
        gameId: activeGameId,
        args: boardArgs,
      )) {
        return null;
      }
      final gameId = activeGameId!;
      var cancelled = false;
      var sawRunning = false;
      DateTime? finishedAt;
      final unregister = ref
          .read(liveBoardSafetyPollerProvider)
          .register(
            gameId: gameId,
            isDue: () {
              if (cancelled || !context.mounted) return false;
              if (!focusedGameIsStillActive(gameId)) return false;
              final hub = ref.read(directBroadcastStreamHubProvider);
              if (shouldRestBoardSafetyPoll(
                streamAlive: hub.isGameStreamAlive(gameId),
                streamPly: hub.latestPlyForGame(gameId),
                boardAppliedPly: appliedBroadcastPly.value,
                hasAppliedPgn: lastAppliedPgn.value != null,
              )) {
                return false;
              }
              final current =
                  ref.read(baseGameProvider(gameId)) ?? boardArgs?.sourceGame;
              if (current?.gameStatus.isFinished ?? false) {
                // The result can arrive while the last move was lost: look
                // once more, 15 s later, until a read has answered.
                if (!sawRunning) return false;
                finishedAt ??= clock.now();
                if (clock.now().difference(finishedAt!) <
                    LiveFeedCatchUp.afterResult) {
                  return false;
                }
                return true;
              }
              sawRunning = true;
              finishedAt = null;
              final last = lastLiveUpdateAt.value;
              if (last != null &&
                  clock.now().difference(last) < LiveBoardSafetyPoller.every) {
                return false;
              }
              return true;
            },
            // A card can have written the shared row first: what counts is
            // what this board has taken itself.
            isNews: (state) {
              if (!context.mounted) return false;
              final handled = lastHandled.value;
              final news =
                  handled?.gameId != gameId ||
                  state.differsFrom(handled!) ||
                  liveGameStateIsNews(
                    ref.read(baseGameProvider(gameId)) ?? boardArgs?.sourceGame,
                    state,
                  );
              if (!news && finishedAt != null) sawRunning = false;
              return news;
            },
            onUpdate: (update) {
              if (cancelled || !context.mounted) return;
              if (!focusedGameIsStillActive(gameId)) return;
              final latest =
                  ref.read(baseGameProvider(gameId)) ?? boardArgs?.sourceGame;
              if (lastHandled.value == update &&
                  !liveUpdateCarriesNewGameData(latest, update)) {
                return;
              }
              livePollHandler.value?.call(
                gameId,
                update,
                origin: 'safety-poll:$gameId',
              );
            },
          );
      return () {
        cancelled = true;
        unregister();
      };
    }, [activeGameId, isOnScreenSurface, activeTabId]);

    // ---- Derive the active line from (chessGame, pointer) -----------
    // This is the single recomputation point. Everything below reads
    // from `history`/`cursor`/`position` exactly like before.
    final path = _pathFromPointer(chessGame.value, pointer.value);
    // UCI line from the start position to the current pointer along the
    // *active* line. Feeds the opening explorer games/aggregates so they line
    // up with whatever the user is looking at, mainline or variation.
    final lineUcis = path.map((m) => m.uci).toList(growable: false);
    final history = _pliesFromPath(chessGame.value.startingFen, path);
    final cursor = history.length - 1;
    final currentPly = history[cursor];
    final position = currentPly.position;
    final canBack = pointer.value.isNotEmpty;
    final canForward = _nextPointer(chessGame.value, pointer.value) != null;
    final canStepForward =
        _nextManualPointer(chessGame.value, pointer.value) != null;
    // ---- Per-side clocks at the active pointer ---------------------
    // Walk the active line *backwards* once and pick up the most
    // recent `[%clk …]` annotation we find for each colour. Clock
    // values decay via player → so the latest entry up to the cursor
    // is what we want to display. Values are formatted by the
    // `_PlayerClock` widget; here we only carry the raw string.
    String? whiteClockRaw;
    String? blackClockRaw;
    for (var i = path.length - 1; i >= 0; i--) {
      final m = path[i];
      if (m.clockTime == null) continue;
      if (m.turn == ChessColor.white && whiteClockRaw == null) {
        whiteClockRaw = m.clockTime;
      } else if (m.turn == ChessColor.black && blackClockRaw == null) {
        blackClockRaw = m.clockTime;
      }
      if (whiteClockRaw != null && blackClockRaw != null) break;
    }

    // Publish the cursor position and metadata without mounting a second
    // interactive board, notation pane or engine for the watched slot.
    final watchPreview = (
      lastMove: currentPly.move,
      flipped: flipped.value,
      whiteClock: whiteClockRaw,
      blackClock: blackClockRaw,
      result: pgnHeaders.value['Result'],
      pasted:
          activeGameId == null &&
                  identical(
                    ownedClipboardActivation.value,
                    reportActivation.value,
                  )
              ? (
                white: '${pgnHeaders.value['White'] ?? ''}',
                black: '${pgnHeaders.value['Black'] ?? ''}',
              )
              : null,
    );
    useEffect(() {
      if (activeTabId != null) {
        Future.microtask(() {
          if (!context.mounted) return;
          ref
              .read(boardTabFenProvider.notifier)
              .setFen(activeTabId, position.fen);
          ref.read(boardTabWatchPreviewProvider.notifier).update((values) {
            if (values[activeTabId] == watchPreview) return values;
            return {...values, activeTabId: watchPreview};
          });
        });
      }
      return null;
    }, [activeTabId, position.fen, watchPreview]);

    // Whenever the user navigates onto the live mainline tip — by any
    // route (goLast, goNext, notation or the live control in playback)
    // clear the new-move indicator.
    // Cheap to recompute every build; keeps the flag honest without
    // having to thread a "did you just land on the tip?" check through
    // every navigation action.
    final mainlineLen = chessGame.value.mainline.length;
    final isAtMainlineTip =
        pointer.value.length == 1 &&
        mainlineLen > 0 &&
        pointer.value.first == mainlineLen - 1;
    final isLiveGame =
        chessGame.value.metadata[ChessGame.metadataIsLiveKey] == true;
    useEffect(() {
      if (isForegroundSurface && isLiveGame) {
        WebEvent.liveGameView.track(WebPlacement.board);
      }
      return null;
    }, [isForegroundSurface, isLiveGame, boardArgs?.gameId]);
    // The engine header's picture-in-picture control. In the browser it
    // needs Document Picture-in-Picture (Chrome, Edge); elsewhere it stays
    // hidden, as there is no window to float.
    final pictureInPictureAvailable =
        !kIsWeb || WebPictureInPicture.instance.isAvailable;
    final offersPictureInPicture =
        pictureInPictureAvailable &&
        boardArgs != null &&
        (isLiveGame || currentGameIsInPictureInPicture);
    final isLiveAtTip = isLiveGame && isAtMainlineTip;
    // Analysis videos: offered on every game that can keep one on this
    // device, live or finished, ChessEver's or the reader's own (the phone
    // app's rule). Decided from the game alone, so the menu entry never
    // pops in late. A private game sends nothing to Gamebase: its lookup is
    // empty and its added videos stay on this device.
    final videoRightGameId =
        boardArgs?.gameListSelectedId ??
        boardArgs?.gameId ??
        activeGameId ??
        '';
    final videoRightPgn = useMemoized(
      () => isLiveGame ? null : exportGameToPgn(chessGame.value),
      [videoRightGameId, isLiveGame, mainlineLen],
    );
    final videoKeyPgn = useMemoized(() => exportGameToPgn(chessGame.value), [
      videoRightGameId,
      mainlineLen,
    ]);
    final videoSourceGame = boardArgs?.sourceGame;
    final videoAccess = boardArgs?.accessContext;
    final videoIsCollection = videoAccess?.isCollectionContent ?? false;
    // The video the collection itself attached to this game, while this
    // reader may watch it. It came with the PGN: nothing is looked up.
    final collectionVideo =
        videoIsCollection
            ? boardArgs?.collectionVideos?.videoFor(
              boardArgs.gameListSelectedId,
              ref.watch(collectionVideoViewerProvider),
            )
            : null;
    final videoIsPrivate = isPrivateDesktopVideoContext(
      accessContext: videoAccess,
      hasLibrarySaveOrigin: boardArgs?.librarySaveOrigin != null,
      hasLocalOpeningTree: boardArgs?.localOpeningTreeIndex != null,
    );
    final videoSendsForReview = desktopGameVideoSendsForReview(
      isCollectionContent: videoIsCollection,
      gameId: videoRightGameId,
      source: videoSourceGame?.source,
      isPrivateWorkspace: videoIsPrivate,
      accessOrigin: videoAccess?.origin,
    );
    final localVideoKey = useMemoized(
      () => desktopLocalGameVideoKey(
        sendsForReview: videoSendsForReview,
        gameId: videoRightGameId,
        pgn: videoKeyPgn,
      ),
      [videoSendsForReview, videoRightGameId, videoKeyPgn],
    );
    final videoFinished = pgnHeaders.value['Result'] != '*';
    final analysisVideoLookup = useMemoized(
      () => desktopGameVideoRemoteLookup(
        sendsForReview: videoSendsForReview,
        gameId: videoRightGameId,
        pgn: videoRightPgn,
        finished: videoFinished,
        source: videoSourceGame?.source,
        sourceGameId: videoSourceGame?.sourceGameId,
        isCollectionContent: videoIsCollection,
      ),
      [
        videoSendsForReview,
        videoRightGameId,
        videoRightPgn,
        videoFinished,
        videoSourceGame?.source,
        videoSourceGame?.sourceGameId,
        videoIsCollection,
      ],
    );
    final canAttachVideo =
        gameVideoAddOffered((gameId: videoRightGameId, pgn: videoKeyPgn)) &&
        localVideoKey.isNotEmpty;
    final compactVideoOpenTrigger = useMemoized(() => ValueNotifier<int>(0));
    useEffect(() => compactVideoOpenTrigger.dispose, [compactVideoOpenTrigger]);
    useEffect(() {
      if (isAtMainlineTip && hasUnseenMoves.value) {
        Future.microtask(() {
          if (!context.mounted) return;
          hasUnseenMoves.value = false;
        });
      }
      return null;
    }, [isAtMainlineTip]);

    // The website's study limit is per line, never a limit on replaying
    // a broadcast, collection, local database or imported game.
    bool deferStudy(int ply, VoidCallback resume) {
      if (!needsWebAccount ||
          !webStudyNeedsAccount(
            ply: ply,
            publicOrSavedGame:
                activeGameId != null ||
                boardArgs?.librarySaveOrigin != null ||
                boardArgs?.sourceGame != null ||
                (boardArgs?.accessContext?.isCollectionContent ?? false),
          )) {
        return false;
      }
      autoReplay.value = false;
      final original = chessGame.value;
      final from = pointer.value;
      unawaited(
        requestVisitorGate(context, VisitorGateAction.continueStudy).then((ok) {
          if (ok &&
              context.mounted &&
              identical(original, chessGame.value) &&
              _pointersEqual(from, pointer.value) &&
              ref.read(desktopTabsProvider).activeId == activeTabId) {
            resume();
          }
        }),
      );
      return true;
    }

    bool setPointerFromNavigation(
      ChessMovePointer target, {
      bool requestPaneFocus = false,
    }) {
      if (_pointersEqual(target, pointer.value)) {
        // Already there — still grab focus so keyboard nav keeps working
        // after a click on the active chip.
        if (requestPaneFocus) focusNode.requestFocus();
        return true;
      }
      if (!_isPointerValid(chessGame.value, target)) return false;
      if (needsWebAccount &&
          deferStudy(
            _pathFromPointer(chessGame.value, target).length,
            () => setPointerFromNavigation(
              target,
              requestPaneFocus: requestPaneFocus,
            ),
          )) {
        return false;
      }
      pointer.value = List<int>.unmodifiable(target);
      // Some callers want shell-level board shortcuts immediately after
      // navigation; notation-chip clicks keep focus inside the right rail.
      if (requestPaneFocus) focusNode.requestFocus();
      if (target.isNotEmpty && _shouldPlaySounds(ref, activeTabId)) {
        final move = _moveAtPointer(chessGame.value, target);
        if (move != null) AudioPlayerService.instance.playSfxForSan(move.san);
      }
      return true;
    }

    void jumpToPointer(ChessMovePointer target) {
      setPointerFromNavigation(target);
    }

    void chooseMove(ChessMovePointer target) {
      ref.read(moveCountQueueProvider).moveChosen();
      jumpToPointer(target);
    }

    void goFirst() {
      if (pointer.value.isEmpty) return;
      pointer.value = const <int>[];
    }

    void goPrev() {
      final prev = _previousPointer(pointer.value);
      if (prev == null) return;
      pointer.value = prev;
      if (prev.isNotEmpty && _shouldPlaySounds(ref, activeTabId)) {
        final move = _moveAtPointer(chessGame.value, prev);
        if (move != null) AudioPlayerService.instance.playSfxForSan(move.san);
      }
    }

    void goNext() {
      final next = _nextPointer(chessGame.value, pointer.value);
      if (next == null) return;
      if (needsWebAccount &&
          deferStudy(_pathFromPointer(chessGame.value, next).length, goNext)) {
        return;
      }
      pointer.value = next;
      if (_shouldPlaySounds(ref, activeTabId)) {
        final move = _moveAtPointer(chessGame.value, next);
        if (move != null) AudioPlayerService.instance.playSfxForSan(move.san);
      }
    }

    final variationForkDismissSignal = useMemoized(() => ValueNotifier(0));
    final variationForkAcceptSignal = useMemoized(() => ValueNotifier(0));
    final variationForkChooserOpen = useRef(false);

    useEffect(() {
      return () {
        if (variationForkChooserOpen.value) {
          variationForkDismissSignal.value += 1;
          variationForkChooserOpen.value = false;
        }
        variationForkDismissSignal.dispose();
        variationForkAcceptSignal.dispose();
      };
    }, const []);

    // Events can refresh the game and pointer objects without changing the
    // selected position or its continuations. Keep that chooser alive.
    final variationForkScopeKey = useMemoized(
      () => boardVariationForkScopeKey(
        game: chessGame.value,
        pointer: pointer.value,
        sourceGameId: activeGameId,
      ),
      [activeGameId, chessGame.value, pointer.value],
    );
    useEffect(() {
      return () {
        if (variationForkChooserOpen.value) {
          variationForkDismissSignal.value += 1;
        }
      };
    }, [isForegroundTab, reportActivation.value, variationForkScopeKey]);

    void dismissVariationForkChooser() {
      if (!variationForkChooserOpen.value) return;
      variationForkDismissSignal.value += 1;
    }

    // User-driven forward step. When the next move carries variations the
    // user is asked which continuation to follow via a hover-styled chooser
    // popup; otherwise this is a plain `goNext`. Used by the move-nav
    // "next" button, the keyboard ArrowRight shortcut, and the notation
    // tab's in-tab step handler. Auto-replay and `goLast` still call the
    // plain `goNext` so background traversal never blocks on a dialog.
    Future<void> goNextInteractive() async {
      if (variationForkChooserOpen.value) {
        variationForkAcceptSignal.value += 1;
        return;
      }
      final currentPointer = pointer.value;
      final next = _nextManualPointer(chessGame.value, currentPointer);
      if (next == null) return;
      final options = resolveVariationForkOptions(
        game: chessGame.value,
        current: currentPointer,
        next: next,
      );
      // Raw PGN mode shows no side lines, so a step follows the mainline
      // without asking, as the phone hides its next-move picker.
      if (options == null || notationRawPgnMode) {
        goNext();
        return;
      }
      variationForkChooserOpen.value = true;
      final picked = await showVariationForkChooser(
        context: context,
        options: options,
        targetContext: rightRailAnalysisKey.currentContext,
        dismissSignal: variationForkDismissSignal,
        acceptSignal: variationForkAcceptSignal,
      ).whenComplete(() => variationForkChooserOpen.value = false);
      if (picked == null ||
          !context.mounted ||
          !_pointersEqual(pointer.value, currentPointer)) {
        return;
      }
      // Re-validate after the await: the broadcast feed may have shifted
      // the tree, in which case the saved pointer is stale and we fall
      // back to a plain step so the key press still feels live.
      if (!_isPointerValid(chessGame.value, picked)) {
        // A refreshed tree may now end at the current variation. A manual
        // fallback must not use replay's parent-line continuation in that case.
        if (_nextManualPointer(chessGame.value, pointer.value) == null) return;
        goNext();
        return;
      }
      jumpToPointer(picked);
    }

    bool stepNotationHorizontally(int delta) {
      if (delta > 0) {
        unawaited(goNextInteractive());
        return true;
      }
      if (delta < 0) {
        dismissVariationForkChooser();
        final before = pointer.value;
        goPrev();
        return !_pointersEqual(before, pointer.value);
      }
      return false;
    }

    void goNotationLine(NotationVerticalDirection direction) {
      dismissVariationForkChooser();
      // The inline rule goes by the lines on screen, and the one line of moves
      // beside other boards has none.
      final isInlineNotation =
          notationLayoutController.value == NotationLayoutMode.inline &&
          !sharesScreen;
      final target =
          isInlineNotation
              ? notationVerticalPointer(
                game: chessGame.value,
                activePointer: pointer.value,
                direction: direction,
                visibleMoveOrder: visibleNotationMoveOrderController.value,
              )
              : notationLadderVerticalPointer(
                game: chessGame.value,
                activePointer: pointer.value,
                direction: direction,
                mainlineOnly: notationRawPgnMode,
              );
      if (target == null) return;
      setPointerFromNavigation(target);
    }

    void goLast() {
      var p = pointer.value;
      while (true) {
        final next = _nextPointer(chessGame.value, p);
        if (next == null) break;
        p = next;
      }
      if (_pointersEqual(p, pointer.value)) return;
      if (needsWebAccount &&
          deferStudy(_pathFromPointer(chessGame.value, p).length, goLast)) {
        return;
      }
      pointer.value = p;
      if (_shouldPlaySounds(ref, activeTabId)) {
        final move = _moveAtPointer(chessGame.value, p);
        if (move != null) AudioPlayerService.instance.playSfxForSan(move.san);
      }
    }

    // Up/Down: cycle through sibling lines at the current branch column.
    // PM brief: arrows should behave like ←/→ but with the ability to
    // switch between variations. When no sibling exists at this column
    // we fall back to stepping one move so the keys never feel dead.
    void goPrevVariation() {
      // Raw PGN mode hides the sibling lines, so this steps instead.
      final swap =
          notationRawPgnMode
              ? null
              : _siblingCycle(chessGame.value, pointer.value, -1);
      if (swap != null) {
        pointer.value = swap;
        if (_shouldPlaySounds(ref, activeTabId)) {
          final move = _moveAtPointer(chessGame.value, swap);
          if (move != null) AudioPlayerService.instance.playSfxForSan(move.san);
        }
        return;
      }
      goPrev();
    }

    void goNextVariation() {
      // Raw PGN mode hides the sibling lines, so this steps instead.
      final swap =
          notationRawPgnMode
              ? null
              : _siblingCycle(chessGame.value, pointer.value, 1);
      if (swap != null) {
        pointer.value = swap;
        if (_shouldPlaySounds(ref, activeTabId)) {
          final move = _moveAtPointer(chessGame.value, swap);
          if (move != null) AudioPlayerService.instance.playSfxForSan(move.san);
        }
        return;
      }
      goNext();
    }

    // Replay waits while nobody can see the board, and goes on from the same
    // move: each step behind a tab still asked the server for an evaluation.
    useEffect(() {
      if (!autoReplay.value || !isOnScreenSurface) return null;
      final timer = Timer.periodic(const Duration(milliseconds: 700), (_) {
        if (!context.mounted) return;
        if (_nextPointer(chessGame.value, pointer.value) == null) {
          autoReplay.value = false;
          return;
        }
        goNext();
      });
      return timer.cancel;
    }, [autoReplay.value, isOnScreenSurface, chessGame.value, pointer.value]);
    // The move counts wait longer than a replay's step.
    useEffect(() {
      if (!autoReplay.value) return null;
      final counts = ref.read(moveCountQueueProvider)..replaying = true;
      return () => counts.replaying = false;
    }, [autoReplay.value]);

    void pushUndoSnapshot({Map<int, List<int>>? userNags}) {
      final stack = undoStack.value;
      stack.add(
        BoardUndoSnapshot(
          game: chessGame.value,
          pointer: List<int>.unmodifiable(pointer.value),
          dirtySinceLoad: dirtySinceLoad.value,
          userNags: userNags == null ? null : _cloneNagMap(userNags),
        ),
      );
      if (stack.length > 50) stack.removeAt(0);
    }

    // Moves from the board, engine, or right rail route through the
    // navigator's `makeOrGoToMove` so they follow the same rules mobile uses —
    //   - matches existing next move ⇒ advance pointer
    //   - matches an existing variation head ⇒ enter that variation
    //   - else (mid-line, or end-of-line on a live game) ⇒ branch a new
    //     sub-variation
    //   - end-of-line on a finished game with mainline-extension allowed
    //     ⇒ append to the current line
    void applyMove(
      NormalMove move, {
      bool requestPaneFocus = true,
      bool suppressSound = false,
    }) {
      // Snapshot game + pointer here so a mid-flight broadcast tick
      // can't replace `chessGame.value` between the navigator setup
      // and the resulting state read. If the pointer somehow became
      // invalid (e.g., a live update changed the tree before we got
      // here), fall back to the closest valid prefix so the navigator
      // can still grow a sub-variation from where we are now.
      final game = chessGame.value;
      final basePointer =
          _isPointerValid(game, pointer.value)
              ? pointer.value
              : _truncateToValidPointer(game, pointer.value);
      if (needsWebAccount &&
          deferStudy(
            _pathFromPointer(game, basePointer).length + 1,
            () => applyMove(
              move,
              requestPaneFocus: requestPaneFocus,
              suppressSound: suppressSound,
            ),
          )) {
        return;
      }
      final nav = _LocalChessGameNavigator(game);
      nav.goToMovePointerUnchecked(basePointer);
      nav.makeOrGoToMove(move.uci);
      var newGame = nav.currentState.game;
      final newPointer = nav.currentState.movePointer;
      final didChange =
          !identical(newGame, game) || !_pointersEqual(newPointer, basePointer);
      if (!didChange) return;
      final gameEndingPlyIndex = game.gameEndingPlyIndex;
      final movedFromGameEndingPly =
          gameEndingPlyIndex != null &&
          basePointer.length == 1 &&
          basePointer.first == gameEndingPlyIndex &&
          !_pointersEqual(newPointer, basePointer);
      if (movedFromGameEndingPly) {
        newGame = newGame.rememberGameEndingPlyIndex(gameEndingPlyIndex);
      }
      if (!identical(newGame, game)) {
        pushUndoSnapshot();
      }
      chessGame.value = newGame;
      pointer.value = newPointer;
      dirtySinceLoad.value = true;
      // Board drags and global move actions should keep board shortcuts live;
      // right-rail Explorer row activation keeps focus in the Explorer tab.
      if (requestPaneFocus) focusNode.requestFocus();
      if (shouldPlaySoundForBoardMove(
        soundGateAllows: _shouldPlaySounds(ref, activeTabId),
        suppressSound: suppressSound,
      )) {
        final landed = _moveAtPointer(newGame, newPointer);
        if (landed != null) {
          AudioPlayerService.instance.playSfxForSan(landed.san);
        }
      }
    }

    void onMove(
      Move move, {
      bool? viaDragAndDrop,
      bool requestPaneFocus = true,
    }) {
      // Standard chess only emits NormalMoves from chessground (drops
      // are crazyhouse-only). Bail instead of misroute on the off-
      // chance a variant slips in.
      if (move is! NormalMove) return;

      // Pawn-to-back-rank with no promotion role → defer the move and
      // raise the picker overlay. chessground reads `promotionMove`
      // on its next paint and overlays the four-piece selector;
      // without this staging step `Position.isLegal(move)` rejects the
      // bare e7e8 (legal pawn promotions in dartchess require a
      // promotion role) and the move silently no-ops.
      if (move.promotion == null && _isPromotionPawnMove(position, move)) {
        promotionMove.value = move;
        return;
      }

      applyMove(move, requestPaneFocus: requestPaneFocus);
    }

    void onPromotionSelection(Role? role) {
      final pending = promotionMove.value;
      if (role == null) {
        // Cancel — chessground passes `null` when the user dismisses
        // the picker (Esc / off-board click). Just close the overlay;
        // the pawn returns to its origin square because we never
        // applied the half-move in the first place.
        promotionMove.value = null;
        return;
      }
      if (pending == null) return;
      promotionMove.value = null;
      applyMove(pending.withPromotion(role));
    }

    void promoteVariation(ChessMovePointer head) {
      final beforeGame = chessGame.value;
      final beforePointer = pointer.value;
      final promotionTabId = activeTabId ?? 'board-default';
      final currentUserNags =
          ref.read(userMoveNagsProvider)[promotionTabId] ??
          const <int, List<int>>{};
      final nagMigration = migrateMainlineNagsForVariationPromotion(
        game: beforeGame,
        variationHeadPointer: head,
        userNags: currentUserNags,
      );
      final nav = _LocalChessGameNavigator(nagMigration.game);
      nav.goToMovePointerUnchecked(pointer.value);
      nav.promoteVariationToMainline(head);
      final nextGame = nav.currentState.game;
      final nextPointer = nav.currentState.movePointer;
      if (identical(nextGame, beforeGame) &&
          _pointersEqual(nextPointer, beforePointer)) {
        return;
      }
      pushUndoSnapshot();
      chessGame.value = nextGame;
      pointer.value = nextPointer;
      if (!_nagMapsEqual(currentUserNags, nagMigration.userNags)) {
        final undoDepthBeforeNagRestore = undoStack.value.length;
        ref
            .read(userMoveNagsProvider.notifier)
            .restoreTab(promotionTabId, nagMigration.userNags);
        if (undoStack.value.length > undoDepthBeforeNagRestore) {
          undoStack.value.removeLast();
        }
      }
      dirtySinceLoad.value = true;
    }

    void deleteVariation(ChessMovePointer head) {
      final beforeGame = chessGame.value;
      final beforePointer = pointer.value;
      final nav = _LocalChessGameNavigator(chessGame.value);
      nav.goToMovePointerUnchecked(pointer.value);
      nav.deleteVariationAtPointer(head);
      final nextGame = nav.currentState.game;
      final nextPointer = nav.currentState.movePointer;
      if (identical(nextGame, beforeGame) &&
          _pointersEqual(nextPointer, beforePointer)) {
        return;
      }
      pushUndoSnapshot();
      chessGame.value = nextGame;
      pointer.value = nextPointer;
      dirtySinceLoad.value = true;
    }

    void trimContinuation(ChessMovePointer p) {
      final beforeGame = chessGame.value;
      final beforePointer = pointer.value;
      final nav = _LocalChessGameNavigator(chessGame.value);
      nav.goToMovePointerUnchecked(pointer.value);
      nav.deleteContinuationAfterPointer(p);
      final nextGame = nav.currentState.game;
      final nextPointer = nav.currentState.movePointer;
      if (identical(nextGame, beforeGame) &&
          _pointersEqual(nextPointer, beforePointer)) {
        return;
      }
      pushUndoSnapshot();
      chessGame.value = nextGame;
      pointer.value = nextPointer;
      dirtySinceLoad.value = true;
    }

    // ---- 3-dot menu / "More actions" handlers ---------------------------

    void showToast(String message, {bool error = false}) {
      showDesktopToast(context, message, error: error);
    }

    // A game read from a published collection is the author's work: it is
    // replayed and analysed here, and copied or saved out of the app only
    // where the collection allows this reader (CONTRACT §8: the opener
    // passes the server's canCopy and canSave). Without a verdict nothing
    // leaves, the rule from before the copy and save rules. An args-less
    // Board still fails closed unless it owns an explicitly pasted tree.
    final egress = boardPaneEgress(
      boardArgs,
      ownsClipboardPgn:
          activeGameId == null &&
          identical(ownedClipboardActivation.value, reportActivation.value),
    );
    final allowGameCopy = egress.offersCopy;
    final allowGameSave = egress.offersSave;
    // What a copy of this game carries (CONTRACT §10), read for the game on
    // the board: at `moves`, everything that leaves it (Copy PGN, share,
    // the file, the Library copy, the like) is the moves-only PGN. The
    // board itself keeps showing the full analysis.
    final gameCopyLevel = egress.copyLevel;
    String pgnLeavingBoard(String pgn) => collectionCopyPgn(pgn, gameCopyLevel);
    final isCollectionBoard =
        boardArgs?.accessContext?.isCollectionContent ?? false;
    // The author's comments may be handed out (a comment editor seeded with
    // them is a copy) only where a copy carries the analysis.
    final collectionTextLeaves = collectionTextMayLeave(
      allowCopy: allowGameCopy,
      level: gameCopyLevel,
    );
    String refusedExportMessage() =>
        gameCopyLevel == CollectionCopyLevel.none
            ? "This game can't be copied or saved."
            : !allowGameCopy && !allowGameSave
            ? "Games in a collection can't be copied or saved."
            : !allowGameCopy
            ? "Games in this collection can't be copied."
            : "Games in this collection can't be saved.";
    bool refuseCollectionCopy() {
      if (allowGameCopy) return false;
      showToast(refusedExportMessage());
      return true;
    }

    bool refuseCollectionSave() {
      if (allowGameSave) return false;
      showToast(refusedExportMessage());
      return true;
    }

    // Tab id used as the key for per-tab annotation/NAG state. Declared
    // here so the undo action below can reference it (the post-build
    // `hasShapes` / `hasUserNags` watches still read it further down).
    final editsTabId = activeTabId ?? 'board-default';

    void restoreAllAnnotations(BoardAnnotations annotations) {
      suppressShapeUndoSnapshot.value = true;
      try {
        final notifier = ref.read(
          boardAnnotationsProvider(editsTabId).notifier,
        );
        notifier.clear();
        for (final entry in annotations.positionShapes.entries) {
          notifier.restore(entry.value, positionKey: entry.key);
        }
        notifier.restore(annotations.shapes);
      } finally {
        suppressShapeUndoSnapshot.value = false;
      }
    }

    void undoLastEditAction() {
      final stack = undoStack.value;
      if (stack.isEmpty) {
        showToast('Nothing to undo');
        focusNode.requestFocus();
        return;
      }
      final snapshot = stack.removeLast();
      final rejoinsBroadcast =
          snapshot.broadcastCut == false && hasBroadcastCut(activeGameId);
      if (snapshot.broadcastCut case final wasCut?) {
        cutBroadcastGameId.value = wasCut ? activeGameId : null;
        cutEditGeneration.value++;
        boardCutEpoch.value++;
      }
      chessGame.value = snapshot.game;
      pointer.value = snapshot.pointer;
      dirtySinceLoad.value = snapshot.dirtySinceLoad;
      if (snapshot.pgnHeaders case final headers?) pgnHeaders.value = headers;
      if (snapshot.restoreRecovery) putRecovery(snapshot.recovery);
      if (snapshot.annotations != null) {
        restoreAllAnnotations(snapshot.annotations!);
      }
      if (snapshot.restoreReport) {
        final report = snapshot.report;
        final fingerprint = gameReportFingerprint(snapshot.game);
        final eligible = report != null && report.fingerprint == fingerprint;
        gameReport.value = eligible ? report : null;
        reportRunning.value = false;
        reportRevealState.value = GameReportRevealState(
          gameFingerprint: (reportActivation.value, fingerprint),
          isVisible: eligible,
        );
        reportRevealRevision.value++;
        reportResetRevision.value++;
      }
      // Restore shapes / NAGs only when the snapshot carries them. Move-
      // only snapshots leave the user's later annotation work untouched.
      // We swallow the listen-callback that fires for *our own* restore
      // by checking equality first — otherwise undoing once would push
      // a redundant snapshot of the just-undone state.
      if (snapshot.shapes != null) {
        final current = ref.read(boardAnnotationsProvider(editsTabId)).shapes;
        if (!_setsEqual(current, snapshot.shapes!)) {
          ref
              .read(boardAnnotationsProvider(editsTabId).notifier)
              .restore(snapshot.shapes!);
          // The listen above just captured a redundant "before restore"
          // snapshot. Drop it so a second Ctrl+Z keeps walking history
          // instead of toggling.
          if (stack.isNotEmpty) stack.removeLast();
        }
      }
      if (snapshot.userNags != null) {
        final current =
            ref.read(userMoveNagsProvider)[editsTabId] ??
            const <int, List<int>>{};
        if (!_nagMapsEqual(current, snapshot.userNags!)) {
          ref
              .read(userMoveNagsProvider.notifier)
              .restoreTab(editsTabId, snapshot.userNags!);
          if (stack.isNotEmpty) stack.removeLast();
        }
      }
      if (rejoinsBroadcast && activeGameId != null) {
        // The shared base row kept receiving accepted packets during the cut.
        // Resume from that row (not a possibly stale stream/seed packet).
        final latest = ref.read(baseGameProvider(activeGameId));
        final pgn = latest?.pgn?.trim();
        if (latest != null) {
          if (pgn != null && pgn.isNotEmpty && pgn != lastBroadcastPgn.value) {
            applyPgn(
              pgn,
              origin: 'resume:$activeGameId',
              gameId: activeGameId,
              acceptedLiveStatus: latest.gameStatus.displayText,
              canonicalBroadcastUpdate: true,
            );
          }
          applyLiveResultStatus({'status': latest.gameStatus.displayText});
        }
      }
      focusNode.requestFocus();
      showToast('Undo');
    }

    bool gameHasMainline() => chessGame.value.mainline.isNotEmpty;

    /// One opt-in boundary for every output and pristine-source decision.
    /// Read reveal state at invocation, not from an older async build closure.
    GameAnalysisReport? completedReportForCurrentGame() =>
        eligibleBoardOutputReport(
          game: chessGame.value,
          report: gameReport.value,
          explicitlyVisibleForActivation:
              allowGameAnalysis &&
              (!kIsWeb ||
                  readDesktopAccess(ref.read, reportAccessContext).isAllowed) &&
              reportRevealState.value.isVisibleFor((
                reportActivation.value,
                gameReportFingerprint(chessGame.value),
              )),
        );

    ChessGame hydrateGameWithReport(ChessGame game) {
      final report = completedReportForCurrentGame();
      final hydrated =
          report == null
              ? game
              : mergeGameReportAnnotationsForGif(game, report.moves);
      return removeClearedGeneratedQualityFromOutput(hydrated);
    }

    Map<int, List<int>> currentUserNags() =>
        ref.read(userMoveNagsProvider)[editsTabId] ?? const <int, List<int>>{};

    ChessGame hydrateGameForUserOutput(ChessGame game) =>
        mergeUserMainlineNagsForGif(
          hydrateGameWithReport(game),
          currentUserNags(),
        );

    useEffect(() {
      final tabId = activeTabId;
      if (tabId == null) return null;
      final readers = ref.read(boardPaneSnapshotReadersProvider);
      ({Object? seed, BoardPaneSession session}) capture() => (
        seed: boardArgs?.retainedSeedIdentity ?? boardArgs,
        session: BoardPaneSession(
          game: hydrateGameForUserOutput(chessGame.value),
          pointer: List<int>.of(pointer.value),
          pgnHeaders: Map<String, String>.of(pgnHeaders.value),
          flipped: flipped.value,
          loadedFrom: loadedFrom.value,
          lastAppliedPgn: lastAppliedPgn.value,
          lastAppliedGameId: lastAppliedGameId.value,
          lastAppliedInitialFenKey: lastAppliedInitialFenKey.value,
          dirtySinceLoad: dirtySinceLoad.value,
          hasUnseenMoves: hasUnseenMoves.value,
          undoStack: List<BoardUndoSnapshot>.unmodifiable(undoStack.value),
          lastSavedAnalysisPgn: lastSavedAnalysisPgn.value,
          lastBroadcastPgn: lastBroadcastPgn.value,
          savedSourceSeedPgn: savedSourceSeedPgn.value,
          hasCommittedSave: hasCommittedSave.value,
          detachedSeedPgn: restoredSession?.detachedSeedPgn,
          cutBroadcastGameId: cutBroadcastGameId.value,
        ),
      );
      readers[tabId] = capture;
      return () {
        if (identical(readers[tabId], capture)) readers.remove(tabId);
      };
    });

    // Captured before any picker/dialog/write await. Successful completion
    // promotes precisely those bytes, not a newer report or today's edits.
    ({bool Function() ownsActivation, void Function(String) commit})
    captureBoardSaveCompletion() {
      final activation = reportActivation.value;
      final cutGeneration = cutEditGeneration.value;

      final seed = boardArgs?.retainedSeedIdentity ?? boardArgs;
      final before = mergeUserMainlineNagsForGif(
        chessGame.value,
        currentUserNags(),
      );
      bool ownsActivation() {
        if (!context.mounted ||
            cutGeneration != cutEditGeneration.value ||
            !identical(activation, reportActivation.value)) {
          return false;
        }
        if (activeTabId == null) return true;
        final tabs = ref.read(desktopTabsProvider);
        final args = ref.read(boardTabGameArgsByTabIdProvider)[activeTabId];
        return tabs.tabs.any((tab) => tab.id == activeTabId) &&
            identical(seed, args?.retainedSeedIdentity ?? args);
      }

      void commit(String pgn) {
        if (!ownsActivation()) {
          return;
        }
        final saved = ChessGame.fromPgn(before.gameId, pgn);
        final current = mergeUserMainlineNagsForGif(
          chessGame.value,
          currentUserNags(),
        );
        final rebased = rebaseBoardAfterSavedSnapshot(
          before: before,
          saved: saved,
          current: current,
        );
        hasCommittedSave.value = true;
        savedSourceSeedPgn.value ??= lastAppliedPgn.value;
        lastBroadcastPgn.value ??= lastAppliedPgn.value;
        lastSavedAnalysisPgn.value = pgn.trim();
        // Feed provenance is independent of the persisted analysis snapshot.
        chessGame.value = rebased;
        pgnHeaders.value = rebased.metadata.map(
          (key, value) => MapEntry(key, value?.toString() ?? ''),
        );
        dirtySinceLoad.value = shouldConfirmBoardAnalysisDiscard(
          dirtySinceLoad: true,
          currentPgn: exportGameToPgn(rebased),
          lastAppliedPgn: lastAppliedPgn.value,
          lastSavedAnalysisPgn: lastSavedAnalysisPgn.value,
        );
        // Publish before identity attachment can remount the pane, and retire
        // any older post-frame writer that still carries the dirty snapshot.
        final tabId = activeTabId;
        if (tabId != null) {
          final snapshot =
              ref.read(boardPaneSnapshotReadersProvider)[tabId]?.call();
          if (snapshot != null && identical(seed, snapshot.seed)) {
            boardSessionWriteToken.value++;
            ref
                .read(boardPaneSessionByTabIdProvider.notifier)
                .put(tabId, retainedBoardSession(currentUserNags()));
          }
        }
      }

      return (ownsActivation: ownsActivation, commit: commit);
    }

    Future<void> copyPgnAction() async {
      if (refuseCollectionCopy()) return;
      final activation = reportActivation.value;
      if (!await ensureWebPgnAccess(context, importing: false)) return;
      if (!identical(activation, reportActivation.value)) return;
      if (!gameHasMainline()) {
        showToast('No PGN to copy yet — load a game first.');
        return;
      }
      try {
        // Hidden background completion must not displace the pristine source.
        // Only explicitly revealed report enrichment participates in output.
        final report = completedReportForCurrentGame();
        final String pgn;
        final userNags = currentUserNags();
        if (report != null || userNags.isNotEmpty) {
          pgn = exportGameToPgn(hydrateGameForUserOutput(chessGame.value));
        } else {
          pgn = boardClipboardPgn(
            game: chessGame.value,
            dirtySinceLoad:
                dirtySinceLoad.value || lastSavedAnalysisPgn.value != null,
            lastAppliedPgn: lastAppliedPgn.value,
          );
        }
        // Copied PGN leaves the app, so it must import in stricter consumers:
        // standard NAGs only, wrapped movetext, terminated file. The exact
        // ChessEver class travels in the private `[ChessEverClassification …]`
        // header tag, which our own import restores and no other app renders.
        await Clipboard.setData(
          ClipboardData(text: toExternalCompatiblePgn(pgnLeavingBoard(pgn))),
        );
        WebEvent.copyPgn.track(WebPlacement.board);
        showToast('PGN copied to clipboard');
      } catch (e) {
        showToast('Failed to copy PGN: $e', error: true);
      }
    }

    Future<void> pastePgnAction() async {
      if (!await ensureWebPgnAccess(context, importing: true)) return;
      try {
        final data = await Clipboard.getData(Clipboard.kTextPlain);
        final text = data?.text?.trim();
        if (text == null || text.isEmpty) {
          showToast('Clipboard does not contain PGN text.', error: true);
          return;
        }
        try {
          ChessGame.fromPgn('', text);
        } catch (_) {
          showToast('Clipboard text is not a valid PGN.', error: true);
          return;
        }
        switch (resolveBoardPgnPasteMode(
          activeBoardHasNotation: gameHasMainline(),
        )) {
          case BoardPgnPasteMode.loadIntoCurrentBoard:
            applyPgn(text, origin: 'clipboard', fromClipboard: true);
            WebEvent.pgnImport.track(WebPlacement.board);
            showToast('PGN loaded from clipboard');
          case BoardPgnPasteMode.insertIntoCurrentNotation:
            ref
                .read(boardGameInsertRequestProvider.notifier)
                .state = BoardGameInsertRequest(
              id: DateTime.now().microsecondsSinceEpoch,
              pgn: text,
              sourceLabel: clipboardPgnSourceLabel(text),
            );
        }
      } catch (e) {
        showToast('Failed to paste PGN: $e', error: true);
      }
    }

    Future<void> copyFenAction() async {
      final fen = position.fen.trim();
      if (fen.isEmpty) {
        showToast('No FEN available for this position', error: true);
        return;
      }
      await Clipboard.setData(ClipboardData(text: fen));
      WebEvent.copyFen.track(WebPlacement.board);
      showToast('FEN copied to clipboard');
    }

    Future<void> saveGameToLibraryActionImpl() async {
      if (!gameHasMainline()) {
        showToast('No game to save yet — load a game first.');
        return;
      }
      final source = boardArgs?.sourceGame;
      final tournamentTitle = boardArgs?.tournamentTitle ?? '';
      try {
        final saveCompletion = captureBoardSaveCompletion();
        final useOpeningSource =
            source != null &&
            !hasBroadcastCut(activeGameId) &&
            shouldUsePristineEventSourceForLibrarySave(
              canSaveSource: canSaveDesktopGameToLibrary(source),
              dirtySinceLoad: dirtySinceLoad.value,
              hasUserNags: currentUserNags().isNotEmpty,
              hasCompletedReport: completedReportForCurrentGame() != null,
              hasCommittedSave: hasCommittedSave.value,
            );
        // A clean committed baseline is no longer the opening card source.
        final outputGame = await resolveBoardLibrarySaveGame(
          useOpeningSource: useOpeningSource,
          workingGame: hydrateGameForUserOutput(chessGame.value),
          resolveOpeningSource:
              () => resolveDesktopChessGameForLibrary(ref, source!),
        );
        if (!context.mounted || !saveCompletion.ownsActivation()) return;
        final boardPgn = exportGameToPgn(outputGame);
        final pgn = pgnLeavingBoard(boardPgn);
        final headers = pgnHeaders.value;
        final snapshot = ChessGame.fromPgn(
          activeGameId ??
              'desktop-board-${DateTime.now().microsecondsSinceEpoch}',
          pgn,
        );
        var metadata = metadataWithRecognizedBoardEco(
          metadata: snapshot.metadata,
          startingFen: snapshot.startingFen,
          movesUci: boardEcoMainlineUcis(snapshot),
        );
        if (source != null && !hasCommittedSave.value) {
          metadata = {
            ...mergeDesktopGameMetadataForLibrary({}, source),
            ...metadata, // Current headers beat opening-card values.
          };
        }
        metadata[ChessGame.metadataIsLiveKey] = false;
        metadata[ChessGame.metadataAllowMainlineExtensionKey] = false;
        // A broadcast PGN can still say "*" after the game has ended; the
        // board knows the final result, so the save dialog starts there.
        final knownResult = switch (boardArgs?.sourceGame?.gameStatus) {
          GameStatus.whiteWins => '1-0',
          GameStatus.blackWins => '0-1',
          GameStatus.draw => '1/2-1/2',
          _ => null,
        };
        final savedResult = metadata['Result']?.toString().trim() ?? '';
        if (!hasBroadcastCut(activeGameId) &&
            knownResult != null &&
            (savedResult.isEmpty || savedResult == '*')) {
          metadata['Result'] = knownResult;
        }
        // A pairing label is not the event (Trello #1540).
        final eventLabel = savedGameEventName(headers);
        final gameSnapshot = snapshot.copyWith(metadata: metadata);

        final outcome = await showLibrarySaveToFolderDialog(
          context: context,
          ref: ref,
          games: [gameSnapshot],
          sourceLabel:
              (eventLabel != null && eventLabel.isNotEmpty)
                  ? eventLabel
                  : (tournamentTitle.trim().isEmpty
                      ? 'analysis'
                      : tournamentTitle),
          updateTarget: _libraryUpdateTargetForBoardArgs(
            context: context,
            ref: ref,
            tabId: activeTabId,
            boardArgs: boardArgs,
            attachedOrigin: attachedLibrarySaveOrigin,
            game: gameSnapshot,
            isCurrentActivation: saveCompletion.ownsActivation,
          ),
          destinationMode: LibrarySaveDestinationMode.cloudAndLocal,
        );
        if (!context.mounted || outcome == null || !outcome.didSave) return;
        WebEvent.gameSave.track(WebPlacement.board);
        final committedGame = outcome.committedGame;
        if (committedGame != null) {
          // A moves-only copy is what was saved, not what the board shows:
          // the board keeps its analysis and counts it as saved.
          saveCompletion.commit(
            gameCopyLevel == CollectionCopyLevel.full
                ? exportGameToPgn(committedGame)
                : boardPgn,
          );
        }
        final localUpdateTarget = outcome.localUpdateTarget;
        final cloudUpdateTarget = outcome.cloudUpdateTarget;
        if ((localUpdateTarget != null || cloudUpdateTarget != null) &&
            activeTabId != null) {
          final tabs = ref.read(desktopTabsProvider);
          final tabStillExists = tabs.tabs.any(
            (tab) => tab.id == activeTabId && tab.kind == TabKind.board,
          );
          final currentArgs =
              ref.read(boardTabGameArgsByTabIdProvider)[activeTabId];
          final currentAttachedOrigin =
              ref.read(
                boardTabAttachedLibrarySaveOriginByTabIdProvider,
              )[activeTabId];
          final mayAttachIdentity =
              shouldAttachLibraryIdentityAfterSaveCompletion(
                tabStillExists: tabStillExists,
                gameStillMatches: saveCompletion.ownsActivation(),
                savingArgs: boardArgs,
                currentArgs: currentArgs,
                savingAttachedOrigin: attachedLibrarySaveOrigin,
                currentAttachedOrigin: currentAttachedOrigin,
                hasUpdateTarget: true,
              );
          if (!mayAttachIdentity) {
            showToast(outcome.toToastMessage());
            return;
          }
          final origins = ref.read(
            boardTabAttachedLibrarySaveOriginByTabIdProvider.notifier,
          );
          if (cloudUpdateTarget != null) {
            origins.attachCloudSavedAnalysis(
              tabId: activeTabId,
              origin: cloudUpdateTarget,
            );
          } else if (localUpdateTarget != null) {
            origins.attachLocalPgn(
              tabId: activeTabId,
              sourcePath: localUpdateTarget.sourcePath,
              sourceIndex: localUpdateTarget.indexInFile,
              sourceFileGameCount: localUpdateTarget.fileGameCount,
              sourcePgnFingerprint: localUpdateTarget.pgnFingerprint,
              sourceRecordRevision: localUpdateTarget.recordRevision,
              title: _libraryGameTitle(committedGame ?? gameSnapshot),
            );
          }
        }
        showToast(outcome.toToastMessage());
      } catch (e) {
        if (!context.mounted) return;
        showToast('Failed to save game: $e', error: true);
      }
    }

    Future<void> savePgnActionImpl() async {
      if (!gameHasMainline()) {
        showToast('No PGN to save yet — load a game first.');
        return;
      }
      try {
        final saveCompletion = captureBoardSaveCompletion();
        // Same opt-in hydrate as Copy PGN.
        final exportSnapshot = hydrateGameForUserOutput(chessGame.value);
        final edited = await showPgnAttributionDialog(context, exportSnapshot);
        if (edited == null || !saveCompletion.ownsActivation()) return;
        final boardPgn = exportGameToPgn(edited);
        final pgn = pgnLeavingBoard(boardPgn);
        final headers = pgnHeaders.value;
        final defaultName = _suggestPgnFileName(headers);
        if (kIsWeb) {
          downloadTextFile(defaultName, pgn);
          saveCompletion.commit(boardPgn);
          showToast('Downloaded $defaultName');
          return;
        }
        final saved = await FilePicker.saveFile(
          dialogTitle: 'Save PGN',
          fileName:
              defaultName.toLowerCase().endsWith('.pgn')
                  ? defaultName
                  : '$defaultName.pgn',
          bytes: Uint8List.fromList(utf8.encode(pgn)),
          mimeType: 'application/x-chess-pgn',
          darwinOptions: const DarwinOptions(saveExtensions: ['pgn']),
          windowsOptions: const WindowsOptions(saveExtensions: ['pgn']),
          linuxOptions: const LinuxOptions(saveExtensions: ['pgn']),
        );
        if (saved == null || !saveCompletion.ownsActivation()) return;
        final withExt =
            saved.scheme == 'file' ? saved.toFilePath() : saved.toString();
        saveCompletion.commit(boardPgn);
        // Guard the toast — the await above pumped the event loop
        // and the pane could have unmounted before the file write
        // completed (tab closed, navigation, etc.).
        if (!context.mounted) return;
        WebEvent.pgnExport.track(WebPlacement.board);
        showToast('Saved to $withExt');
      } catch (e) {
        if (!context.mounted) return;
        showToast('Failed to save PGN: $e', error: true);
      }
    }

    Future<void> runBoardSave(Future<void> Function() action) async {
      if (!await boardSaveBoundary.tryRun(action) && context.mounted) {
        showToast('A save is already in progress. Please wait.');
      }
    }

    Future<void> saveGameToLibraryAction() async {
      if (refuseCollectionSave()) return;
      await runBoardSave(saveGameToLibraryActionImpl);
    }

    Future<void> savePgnAction() async {
      // A PGN file is a copy of the game: the same Premium gate as Copy PGN
      // in the browser, where the file is a download.
      if (refuseCollectionCopy()) return;
      final activation = reportActivation.value;
      if (!await ensureWebPgnAccess(context, importing: false)) return;
      if (!identical(activation, reportActivation.value)) return;
      await runBoardSave(savePgnActionImpl);
    }

    void setMoveComment(
      ChessMovePointer target,
      String? comment, {
      bool before = false,
      bool editFetched = false,
    }) {
      if (target.isEmpty) return;
      final nextGame =
          editFetched
              ? editBoardFetchedComment(chessGame.value, target.single, comment)
              : _setMoveCommentAtPointer(
                chessGame.value,
                target,
                comment,
                before: before,
              );
      if (identical(nextGame, chessGame.value)) return;
      pushUndoSnapshot();
      chessGame.value = nextGame;
      dirtySinceLoad.value = true;
    }

    void setMoveGraphicCommentary(
      ChessMovePointer target,
      Set<cg.Shape> shapes,
    ) {
      if (target.isEmpty) return;
      final nextGame = _setMoveGraphicCommentaryAtPointer(
        chessGame.value,
        target,
        shapes,
      );
      if (identical(nextGame, chessGame.value)) return;
      pushUndoSnapshot();
      chessGame.value = nextGame;
      dirtySinceLoad.value = true;
    }

    void setMoveNags(ChessMovePointer target, List<int> nags) {
      if (target.isEmpty) return;
      final nextGame = _setMoveNagsAtPointer(chessGame.value, target, nags);
      if (identical(nextGame, chessGame.value)) return;
      pushUndoSnapshot();
      chessGame.value = nextGame;
      dirtySinceLoad.value = true;
    }

    /// Clears a quality symbol stored in imported PGN data, together with its
    /// matching Chess.com analysis-effect marker. Mainline user overlays are
    /// part of the same user gesture, so one undo restores both representations.
    void clearMoveQualityAnnotation(
      ChessMovePointer target, {
      bool clearGenerated = false,
    }) {
      if (target.isEmpty) return;

      final currentGame = chessGame.value;
      var nextGame = _clearImportedMoveQualityAnnotationAtPointer(
        currentGame,
        target,
      );
      if (clearGenerated && target.length == 1) {
        nextGame = clearBoardGeneratedQuality(nextGame, target.single);
        if (!identical(nextGame, currentGame)) {
          nextGame = withoutChesseverReportStamp(nextGame);
        }
      }
      final currentUserNags =
          ref.read(userMoveNagsProvider)[editsTabId] ??
          const <int, List<int>>{};
      final clearsUserQuality =
          target.length == 1 &&
          (currentUserNags[target.last] ?? const <int>[]).any(_isQualityNag);
      final clearsStoredQuality = !identical(nextGame, currentGame);
      if (!clearsStoredQuality && !clearsUserQuality) return;

      pushUndoSnapshot(userNags: clearsUserQuality ? currentUserNags : null);
      final undoDepthAfterSnapshot = undoStack.value.length;
      if (clearsStoredQuality) chessGame.value = nextGame;

      if (clearsUserQuality) {
        ref
            .read(userMoveNagsProvider.notifier)
            .setQualityNag(editsTabId, target.last, null);
        // The provider listener records standalone overlay edits. This gesture
        // already has a combined snapshot above, so discard that extra entry.
        if (undoStack.value.length > undoDepthAfterSnapshot) {
          undoStack.value.removeLast();
        }
      }
      dirtySinceLoad.value = true;
    }

    void clearAllNotationCommentary() {
      pushUndoSnapshot();
      chessGame.value = chessGame.value.copyWith(
        mainline: _stripCommentsAndNags(chessGame.value.mainline),
      );
      final id = activeTabId;
      if (id != null) {
        ref
            .read(userMoveNagsProvider.notifier)
            .restoreTab(id, const <int, List<int>>{});
      }
      dirtySinceLoad.value = true;
      showToast('Commentary removed');
    }

    void toggleMoveNag(ChessMovePointer target, int nag) {
      final nextGame = toggleBoardMoveNagAtPointer(
        chessGame.value,
        target,
        nag,
      );
      if (identical(nextGame, chessGame.value)) return;
      pushUndoSnapshot();
      chessGame.value = nextGame;
      dirtySinceLoad.value = true;
    }

    void clearMoveTextComments(
      ChessMovePointer target, {
      bool clearFetched = false,
    }) {
      if (clearFetched) {
        setMoveComment(target, null, editFetched: true);
        return;
      }
      final nextGame = _updateMoveAtPointer(chessGame.value, target, (move) {
        return _withEditableComment(
          _withEditableComment(move, null),
          null,
          before: true,
        );
      });
      if (identical(nextGame, chessGame.value)) return;
      pushUndoSnapshot();
      chessGame.value = nextGame;
      dirtySinceLoad.value = true;
    }

    Future<void> editMoveComment(
      ChessMovePointer target, {
      required bool before,
      LichessMoveAnnotation? fetched,
    }) async {
      final game = chessGame.value;
      final move = _moveAtPointer(game, target);
      if (move == null) {
        showToast('Select a move before adding a comment.', error: true);
        return;
      }
      final activation = reportActivation.value;
      final cutGeneration = cutEditGeneration.value;
      List<(String, String)> movePath(ChessGame source) => _pathFromPointer(
        source,
        target,
      ).map((m) => (m.uci, m.fen)).toList(growable: false);
      final path = movePath(game);
      String? fetchedText(ChessGame source) =>
          before || target.length != 1
              ? null
              : boardFetchedComment(
                boardGeneratedMoveEdits(source)[target.single],
                fetched,
              );
      final generated = fetchedText(game);
      final initial = generated ?? _editableCommentForPlacement(move, before);
      final next = await showMoveCommentEditor(
        context,
        title: before ? 'Comment before move' : 'Comment after move',
        initialComment: moveCommentEditorSeed(
          initial,
          textMayLeave: collectionTextLeaves,
        ),
      );
      if (!context.mounted ||
          next == null ||
          !identical(activation, reportActivation.value) ||
          cutGeneration != cutEditGeneration.value) {
        return;
      }
      if (isForegroundTab &&
          ref.read(desktopTabsProvider).activeId != activeTabId) {
        return;
      }
      final currentGame = chessGame.value;
      final current = _moveAtPointer(currentGame, target);
      if (current == null ||
          (fetchedText(currentGame) ??
                  _editableCommentForPlacement(current, before)) !=
              initial ||
          !listEquals(path, movePath(currentGame))) {
        return;
      }
      final comment = next.trim();
      if (generated != null && comment == initial) return;
      // The editor opened empty over a comment the reader was not shown:
      // leaving it empty keeps that comment, it does not clear it.
      if (!collectionTextLeaves &&
          comment.isEmpty &&
          (initial ?? '').trim().isNotEmpty) {
        return;
      }
      setMoveComment(
        target,
        comment.isEmpty ? null : comment,
        before: before,
        editFetched: generated != null,
      );
      showToast(comment.isEmpty ? 'Comment cleared' : 'Comment saved');
    }

    final hasShapes = ref.watch(
      boardAnnotationsProvider(
        editsTabId,
      ).select((s) => s.shapes.isNotEmpty || s.positionShapes.isNotEmpty),
    );
    final hasUserNags = ref.watch(
      userMoveNagsProvider.select(
        (m) => (m[editsTabId] ?? const <int, List<int>>{}).isNotEmpty,
      ),
    );

    // Push an undo snapshot whenever the user adds/removes a shape or
    // changes a NAG. ref.listen fires post-mutation, so [prev] is the
    // exact state to restore. Ctrl+Z then pops it back. (#461 — undo
    // covers moves, annotations, *and* arrows/highlights.)
    ref.listen<BoardAnnotations>(boardAnnotationsProvider(editsTabId), (
      prev,
      next,
    ) {
      if (suppressShapeUndoSnapshot.value) return;
      if (prev == null) return;
      if (identical(prev, next)) return;
      undoStack.value.add(
        BoardUndoSnapshot(
          game: chessGame.value,
          pointer: List<int>.unmodifiable(pointer.value),
          dirtySinceLoad: dirtySinceLoad.value,
          annotations: prev,
        ),
      );
      if (undoStack.value.length > 50) undoStack.value.removeAt(0);
    });
    ref.listen<Map<String, Map<int, List<int>>>>(userMoveNagsProvider, (
      prev,
      next,
    ) {
      if (suppressUserNagUndoSnapshot.value) return;
      if (prev == null) return;
      final prevTabNags = prev[editsTabId] ?? const <int, List<int>>{};
      final nextTabNags = next[editsTabId] ?? const <int, List<int>>{};
      if (_nagMapsEqual(prevTabNags, nextTabNags)) return;
      undoStack.value.add(
        BoardUndoSnapshot(
          game: chessGame.value,
          pointer: List<int>.unmodifiable(pointer.value),
          dirtySinceLoad: dirtySinceLoad.value,
          userNags: _cloneNagMap(prevTabNags),
        ),
      );
      if (undoStack.value.length > 50) undoStack.value.removeAt(0);
    });

    Future<void> resetEditsAction() async {
      final currentGame = chessGame.value;
      final recovery = currentRecovery();
      final annotations = ref.read(boardAnnotationsProvider(editsTabId));
      final nags = currentUserNags();
      final selectedPath = [
        for (final move in _pathFromPointer(currentGame, pointer.value))
          move.uci,
      ];
      if (recovery == null &&
          !gameHasClearableAnalysis(currentGame) &&
          annotations.shapes.isEmpty &&
          annotations.positionShapes.isEmpty &&
          nags.isEmpty &&
          completedReportForCurrentGame() == null &&
          !reportRunning.value) {
        showToast('Nothing to clear');
        return;
      }
      // One undo entry for the entire transaction, including all position ink
      // and the row's recovery state. No await/confirmation ownership gap.
      undoStack.value.add(
        BoardUndoSnapshot(
          game: currentGame,
          pointer: List<int>.unmodifiable(pointer.value),
          dirtySinceLoad: dirtySinceLoad.value,
          annotations: annotations,
          userNags: _cloneNagMap(nags),
          recovery: recovery,
          restoreRecovery: true,
          report: completedReportForCurrentGame(),
          restoreReport: true,
        ),
      );
      if (undoStack.value.length > 50) undoStack.value.removeAt(0);
      suppressUserNagUndoSnapshot.value = true;
      try {
        if (recovery != null) {
          final restored = restoreClearedBoardAnalysis(
            checkpoint: recovery.game,
            current: currentGame,
          );
          final mergedNags = restoreBoardAnalysisUserNags(
            checkpoint: recovery,
            current: restored,
            userNags: nags,
          );
          chessGame.value = restored;
          pointer.value = _pointerForLongestSurvivingUciPrefix(
            restored,
            recovery.restorePath(selectedPath),
          );
          restoreAllAnnotations(
            restoreBoardAnalysisShapes(recovery.annotations, annotations),
          );
          ref
              .read(userMoveNagsProvider.notifier)
              .restoreTab(editsTabId, mergedNags);
          // Restore only a previously visible completed report for this exact
          // move fingerprint. Never resume a cancelled job or reveal a stale
          // report after a live append, and never replace a newer report.
          final report = recovery.report;
          if (gameReport.value == null &&
              report != null &&
              report.fingerprint == gameReportFingerprint(restored)) {
            gameReport.value = report;
            reportRevealState.value = GameReportRevealState(
              gameFingerprint: (
                reportActivation.value,
                gameReportFingerprint(restored),
              ),
              isVisible: true,
            );
            reportRevealRevision.value++;
          }
          putRecovery(null);
          showToast('Analysis restored');
        } else {
          final cleared = clearGameAnalysis(currentGame);
          final clearedPointer = _pointerForLongestSurvivingUciPrefix(
            cleared,
            selectedPath,
          );
          putRecovery(
            BoardAnalysisRecovery(
              game: currentGame,
              annotations: annotations,
              userNags: nags,
              selectedPath: selectedPath,
              clearedPath: [
                for (final move in _pathFromPointer(cleared, clearedPointer))
                  move.uci,
              ],
              broadcastPgn: lastBroadcastPgn.value ?? lastAppliedPgn.value,
              report: completedReportForCurrentGame(),
            ),
          );
          chessGame.value = cleared;
          pointer.value = clearedPointer;
          gameReport.value = null;
          reportRunning.value = false;
          reportRevealState.value = GameReportRevealState(
            gameFingerprint: currentReportRevealKey,
          );
          reportRevealRevision.value++;
          reportResetRevision.value++;
          restoreAllAnnotations(const BoardAnnotations());
          ref.read(userMoveNagsProvider.notifier).clearTab(editsTabId);
          showToast('Analysis cleared');
        }
      } finally {
        suppressUserNagUndoSnapshot.value = false;
      }
      dirtySinceLoad.value = true;
      focusNode.requestFocus();
    }

    void openBoardSettingsTab() {
      ref.read(desktopTabsProvider.notifier).open(TabKind.boardSettings);
    }

    Future<void> openPositionSetup() async {
      final nextFen = await showBoardPositionSetupDialog(
        context,
        ref: ref,
        initialFen: position.fen,
      );
      if (nextFen == null || !context.mounted) return;
      final trimmedFen = nextFen.trim();
      if (trimmedFen.isEmpty || trimmedFen == position.fen.trim()) {
        focusNode.requestFocus();
        return;
      }
      try {
        Chess.fromSetup(Setup.parseFen(trimmedFen));
      } catch (_) {
        showToast(
          'Illegal position. Check king safety and castling rights.',
          error: true,
        );
        focusNode.requestFocus();
        return;
      }
      pushUndoSnapshot();
      final nextMetadata = Map<String, dynamic>.of(chessGame.value.metadata);
      nextMetadata['FEN'] = trimmedFen;
      nextMetadata['SetUp'] = '1';
      chessGame.value = chessGame.value.copyWith(
        startingFen: trimmedFen,
        metadata: nextMetadata,
        mainline: const <ChessMove>[],
      );
      pgnHeaders.value = nextMetadata.map(
        (key, value) => MapEntry(key, value?.toString() ?? ''),
      );
      pointer.value = const <int>[];
      ref.read(boardAnnotationsProvider(editsTabId).notifier).clear();
      ref.read(userMoveNagsProvider.notifier).clearTab(editsTabId);
      dirtySinceLoad.value = true;
      showToast('Position setup applied');
      focusNode.requestFocus();
    }

    void switchRightRailPage(int delta) {
      final key = activeTabId ?? '__none__';
      final notifier = ref.read(rightRailActivePageProvider(key).notifier);
      final current = notifier.state.clamp(0, 2);
      notifier.state = (current + delta) % 3;
      focusNode.requestFocus();
    }

    Future<void> toggleEngineAction() async {
      final next = !ref.read(boardAnalysisPreferencesProvider).paused;
      ref.read(boardAnalysisPreferencesProvider.notifier).setPaused(next);
      (next ? WebEvent.engineDisable : WebEvent.engineEnable).track(
        WebPlacement.board,
      );
      if (!next) WebEvent.analysisStart.track(WebPlacement.board);
      showToast(next ? 'Analysis paused' : 'Analysis resumed');
    }

    // Event-info popover is always rendered next to the action menu;
    // bumping this counter from a keyboard shortcut tells the popover
    // to toggle programmatically (without needing the user to mouse
    // over its trigger).
    final eventInfoTrigger = useState<int>(0);
    void requestEventInfo() => eventInfoTrigger.value++;

    void showUnsupportedReferenceShortcut(String feature) {
      showToast(
        '$feature is in the reference keymap; this desktop surface '
        'does not have that feature yet.',
      );
    }

    void scrollNotationByPage(int direction) {
      final controller = notationScrollController;
      if (!controller.hasClients) return;
      final viewport = controller.position.viewportDimension;
      if (viewport <= 0) return;
      final delta = viewport * 0.9 * direction;
      final next = (controller.offset + delta).clamp(
        controller.position.minScrollExtent,
        controller.position.maxScrollExtent,
      );
      controller.animateTo(
        next,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
      );
    }

    void toggleAutoReplayAction() {
      if (!autoReplay.value &&
          _nextPointer(chessGame.value, pointer.value) == null) {
        showToast('Already at the end of the game');
        return;
      }
      autoReplay.value = !autoReplay.value;
      showToast(autoReplay.value ? 'Auto-replay on' : 'Auto-replay off');
    }

    void pauseAutoReplayForManualNavigation() {
      if (autoReplay.value) autoReplay.value = false;
    }

    void goFirstManually() {
      pauseAutoReplayForManualNavigation();
      dismissVariationForkChooser();
      goFirst();
    }

    void goPrevManually() {
      pauseAutoReplayForManualNavigation();
      dismissVariationForkChooser();
      goPrev();
    }

    Future<void> goNextManually() async {
      pauseAutoReplayForManualNavigation();
      await goNextInteractive();
    }

    void goLastManually() {
      pauseAutoReplayForManualNavigation();
      dismissVariationForkChooser();
      goLast();
    }

    // The end of a variation can differ from the broadcast's latest ply.
    // Read the current length on press in case another move just arrived.
    void returnToLive() {
      pauseAutoReplayForManualNavigation();
      dismissVariationForkChooser();
      final moves = chessGame.value.mainline;
      if (moves.isNotEmpty) jumpToPointer([moves.length - 1]);
    }

    // A collapsed games list (narrow windows start that way) has loaded
    // nothing; navigateActiveEventGame loads the event's games itself, so
    // the list stays as the user left it.
    Future<void> navigateGameManually(
      int delta, {
      String? expectedGameId,
    }) async {
      pauseAutoReplayForManualNavigation();
      await navigateActiveEventGame(
        ref,
        context: context,
        delta: delta,
        liveOnly: pictureInPictureMode,
        expectedGameId: expectedGameId,
      );
    }

    void navigatePreviousGameManually() => unawaited(navigateGameManually(-1));

    void navigateNextGameManually() => unawaited(navigateGameManually(1));

    Future<void> restoreMainWindowFromPictureInPictureAction() async {
      if (!pictureInPictureMode) return;
      try {
        final args = boardArgs;
        if (args == null) throw StateError('PiP game is unavailable');
        final snapshot = args.copyWith(
          pgn: exportGameToPgn(hydrateGameForUserOutput(chessGame.value)),
          initialBoardFlipped: flipped.value,
          fenSeed: position.fen,
          initialFen: position.fen,
        );
        final restored = await restoreMainWindowFromPictureInPicture(
          encodedBoardPayload:
              DesktopBoardWindowPayload.fromArgs(snapshot).encode(),
        );
        if (!restored) throw StateError('Primary window did not respond');
        await dismissCurrentPictureInPictureWindow(notifyMainWindow: false);
      } catch (_) {
        if (context.mounted) {
          showToast(
            kIsWeb
                ? 'Couldn’t return to the ChessEver tab.'
                : 'Couldn’t return to the main window.',
            error: true,
          );
        }
      }
    }

    Future<void> dismissPictureInPictureAction() async {
      if (!pictureInPictureMode) return;
      try {
        await dismissCurrentPictureInPictureWindow();
      } catch (_) {
        if (context.mounted) {
          showToast('Couldn’t close picture in picture.', error: true);
        }
      }
    }

    void takebackForVariationAction() {
      goPrev();
      showToast('Next board move will branch as a variation when applicable');
    }

    void deleteActiveVariationAction() {
      final head = _activeVariationHead(pointer.value);
      if (head == null) {
        showToast('No active variation to delete');
        return;
      }
      deleteVariation(head);
      showToast('Variation deleted');
    }

    void closeVariationAction() {
      final parent = _activeVariationParent(pointer.value);
      if (parent == null) {
        showToast('Already on the main line');
        return;
      }
      pointer.value = List<int>.unmodifiable(parent);
      focusNode.requestFocus();
      showToast('Returned to parent line');
    }

    void changeEngineLines(int delta) {
      final current =
          ref.read(boardAnalysisPreferencesProvider).stockfishLineIndex;
      final next = (current + delta).clamp(
        0,
        EngineSettings.principalVariationLabels.length - 1,
      );
      if (next == current) {
        showToast(delta > 0 ? 'Maximum engine lines' : 'Minimum engine lines');
        return;
      }
      ref
          .read(boardAnalysisPreferencesProvider.notifier)
          .setStockfishLineIndex(next);
      final count = EngineSettings.principalVariationLabels[next];
      if (context.mounted) {
        showToast('$count engine line${count == '1' ? '' : 's'}');
      }
    }

    void cutRemainingMovesAction() {
      trimContinuation(pointer.value);
      showToast('Remaining moves cut');
    }

    void cutPreviousMovesAction(ChessMovePointer target) {
      final game = chessGame.value;
      if (!canCutBoardPreviousMoves(game, target)) {
        showToast('No previous moves to cut');
        return;
      }
      final nags = currentUserNags();
      final cut = cutBoardPreviousMoves(hydrateGameWithReport(game), target)!;
      pauseAutoReplayForManualNavigation();
      final recovery = currentRecovery();
      final stack = undoStack.value;
      stack.add(
        BoardUndoSnapshot(
          game: game,
          pointer: List<int>.unmodifiable(pointer.value),
          dirtySinceLoad: dirtySinceLoad.value,
          userNags: _cloneNagMap(nags),
          pgnHeaders: Map<String, String>.unmodifiable(pgnHeaders.value),
          broadcastCut: hasBroadcastCut(activeGameId),
          recovery: recovery,
          restoreRecovery: recovery != null,
        ),
      );
      if (stack.length > 50) stack.removeAt(0);
      if (recovery != null) putRecovery(null);
      final nextNags = rebaseCutPreviousUserNags(
        nags,
        target,
        cut.mainline.length,
      );
      suppressUserNagUndoSnapshot.value = true;
      try {
        ref
            .read(userMoveNagsProvider.notifier)
            .restoreTab(editsTabId, nextNags);
      } finally {
        suppressUserNagUndoSnapshot.value = false;
      }
      // Keep the game rail and tab identity, but stop applying feed moves to
      // this Board's private working tree. Shared source rows stay unchanged.
      cutBroadcastGameId.value = activeGameId;
      cutEditGeneration.value++;
      chessGame.value = cut;
      pgnHeaders.value = cut.metadata.map(
        (key, value) => MapEntry(key, value?.toString() ?? ''),
      );
      pointer.value = const <int>[0];
      dirtySinceLoad.value = true;
      hasUnseenMoves.value = false;
      boardCutEpoch.value++;
      focusNode.requestFocus();
      showToast('Previous moves cut');
    }

    void clearGraphicCommentaryAction() {
      final currentState = ref.read(boardAnnotationsProvider(editsTabId));
      final current = currentState.shapes;
      if (current.isEmpty && currentState.positionShapes.isEmpty) {
        showToast('No graphic commentary to delete');
        return;
      }
      ref.read(boardAnnotationsProvider(editsTabId).notifier).clear();
      dirtySinceLoad.value = true;
      showToast('Graphic commentary deleted');
    }

    void clearVariationsAndCommentsAction() {
      final hasShapesState = ref.read(boardAnnotationsProvider(editsTabId));
      final hasShapes =
          hasShapesState.shapes.isNotEmpty ||
          hasShapesState.positionShapes.isNotEmpty;
      final hasNags =
          (ref.read(userMoveNagsProvider)[editsTabId] ?? const {}).isNotEmpty;
      if (!_gameHasVariations(chessGame.value) &&
          !hasShapes &&
          !hasNags &&
          !_gameHasCommentsOrNags(chessGame.value)) {
        showToast('Nothing to remove');
        return;
      }
      pushUndoSnapshot();
      final stripped = chessGame.value.copyWith(
        mainline: _stripVariationsCommentsAndNags(chessGame.value.mainline),
      );
      final nextPointer =
          _isPointerValid(stripped, pointer.value)
              ? pointer.value
              : _truncateToValidPointer(stripped, pointer.value);
      chessGame.value = stripped;
      pointer.value = nextPointer;
      ref.read(boardAnnotationsProvider(editsTabId).notifier).clear();
      ref
          .read(userMoveNagsProvider.notifier)
          .restoreTab(editsTabId, const <int, List<int>>{});
      dirtySinceLoad.value = true;
      showToast('Variations and commentary removed');
    }

    /// Apply (`nag != null`) or clear (`nag == null`) a quality NAG glyph
    /// on the current main-line move. Variation moves don't carry user
    /// NAGs in our model so we toast and bail.
    void setQualityNagAction(int? nag, String glyph) {
      final onMainline = pointer.value.length == 1;
      if (!onMainline || cursor <= 0) {
        showToast('Select a main-line move before annotating.', error: true);
        return;
      }
      ref
          .read(userMoveNagsProvider.notifier)
          .setQualityNag(editsTabId, cursor - 1, nag);
      dirtySinceLoad.value = true;
      showToast(nag == null ? 'Annotation cleared' : 'Annotated $glyph');
    }

    /// Promote the variation containing the current pointer. No-op on
    /// mainline.
    void promoteVariationAtCursorAction() {
      final head = _variationHeadForPointer(pointer.value);
      if (head == null) {
        showToast('Cursor is on the mainline.', error: true);
        return;
      }
      promoteVariation(head);
    }

    final lastMove = currentPly.uciMove;

    Future<void> openShareGameDialog() async {
      try {
        // Let the initiating toolbar/menu interaction settle before capturing.
        // Capture the Board-pane surface, not a menu-overlay snapshot.
        await WidgetsBinding.instance.endOfFrame;
        if (!context.mounted) return;

        final pixelRatio =
            MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0).toDouble();
        final shareSettings =
            ref.read(engineSettingsProviderNew).valueOrNull ??
            const EngineSettings();
        final analysisPrefs = ref.read(boardAnalysisPreferencesProvider);
        final capture = ref.read(
          board3DExportingProvider('board:$tabId').notifier,
        );
        final Uint8List? liveBoardPngBytes;
        // Paint the same themed Flutter board and annotations used by the
        // flat view into the export boundary, even during a 3D session.
        capture.state = true;
        try {
          await WidgetsBinding.instance.endOfFrame;
          if (!context.mounted) return;
          liveBoardPngBytes = await captureDesktopBoardShareImage(
            boardShareCaptureKey,
            pixelRatio: pixelRatio,
          );
        } finally {
          if (capture.mounted) capture.state = false;
        }
        if (!context.mounted) return;
        if (liveBoardPngBytes == null) {
          showToast('Couldn’t capture the current board', error: true);
          return;
        }

        final shareShowsEval = shouldShowDesktopBoardEvalBar(
          shareSettings,
          analysisPrefs,
        );
        final shareEvalState =
            shareShowsEval
                ? ref.read(boardEvalProvider(position.fen))
                : const BoardEvalState(pvs: [], isEvaluating: false, depth: 0);
        // Share/GIF follows the same activation opt-in as Copy and Save.
        final baseShareGame = chessGame.value;
        // Build the link from the loaded board PGN, not the list row the
        // tab was opened with: a player-profile/TWIC row carries only a
        // header PGN, so the Lichess id in the loaded PGN's Site header
        // is what makes the game shareable (the phone board does this).
        final shareUrl = buildDesktopGameShareUrl(
          game: boardArgs?.sourceGame?.copyWith(
            pgn: exportGameToPgn(baseShareGame),
          ),
          gameId: activeGameId,
          collectionContent: isCollectionBoard,
        );
        // A collection game whose copy is moves only (or nothing) gains no
        // report classes or marks on the way out: they are analysis.
        final shareGame =
            isCollectionBoard && gameCopyLevel != CollectionCopyLevel.full
                ? baseShareGame
                : mergeUserMainlineNagsForGif(
                  hydrateGameWithReport(baseShareGame),
                  ref.read(userMoveNagsProvider)[editsTabId] ??
                      const <int, List<int>>{},
                );
        await showBoardShareDialog(
          context,
          chessGame: shareGame,
          headers: pgnHeaders.value,
          position: position,
          lastMove: lastMove,
          pointer: pointer.value,
          flipped: flipped.value,
          evaluation: shareEvalState.evaluation,
          mate: shareEvalState.mate,
          isEvaluating: shareEvalState.isEvaluating,
          showEvalBar: shareShowsEval,
          liveBoardPngBytes: liveBoardPngBytes,
          shareUrl: shareUrl,
          allowPgnCopy: allowGameCopy,
          copyLevel: gameCopyLevel,
          whiteFideId:
              boardArgs?.sourceGame?.whitePlayer.fideId ??
              boardArgs?.whiteFideId,
          blackFideId:
              boardArgs?.sourceGame?.blackPlayer.fideId ??
              boardArgs?.blackFideId,
        );
      } catch (_) {
        if (context.mounted) {
          showToast('Couldn’t capture the current board', error: true);
        }
      }
    }

    void shareGameAction() {
      unawaited(openShareGameDialog());
    }

    Future<void> openPictureInPictureAction() async {
      if (pictureInPictureMode) return;
      if (!isLiveGame && !currentGameIsInPictureInPicture) {
        showToast(
          'Picture in picture is available only for live games.',
          error: true,
        );
        return;
      }
      final args = boardArgs;
      if (args == null) {
        showToast('Picture in picture needs an open game.', error: true);
        return;
      }
      try {
        final snapshot = args.copyWith(
          pgn: exportGameToPgn(hydrateGameForUserOutput(chessGame.value)),
          initialBoardFlipped: flipped.value,
          fenSeed: position.fen,
          initialFen: position.fen,
        );
        await togglePictureInPictureWindow(ref, snapshot);
      } catch (_) {
        if (context.mounted) {
          showToast('Couldn’t update picture in picture.', error: true);
        }
      }
    }

    final pictureInPictureControl =
        !pictureInPictureMode && offersPictureInPicture
            ? (
              onPress: () => unawaited(openPictureInPictureAction()),
              selected: currentGameIsInPictureInPicture,
            )
            : null;

    final sideToMove = position.turn;
    // Same gate as a physical board's moves (Chessconnect): a dead position
    // still takes moves, mate and stalemate do not.
    final playerSide =
        !analysisBoardTakesMoves(position)
            ? cg.PlayerSide.none
            : (sideToMove == Side.white
                ? cg.PlayerSide.white
                : cg.PlayerSide.black);
    final explorerPreview = _previewExplorerMove(
      position,
      explorerPreviewUci.value,
    );
    final previewLine = explorerPreviewLine.value;
    // The previewed line is replayed lazily once per line, not from its
    // first move on every autoplay step.
    final explorerLineFrames = useMemoized(
      () => _ExplorerLineFrames(position, previewLine),
      [position.fen, previewLine],
    );
    _ExplorerLineFrame? linePreviewAt(int step) => explorerLineFrames.at(step);
    final showBoardMoveDecorations = shouldShowBoardMoveDecorations(
      hasMovePreview: explorerPreview != null,
      hasLinePreview: linePreviewAt(explorerPreviewLineStep.value) != null,
    );
    // Legal moves only change with the position; recomputing them on every
    // rebuild also handed chessground a new map each time.
    final boardValidMovesCache = useRef<(String, cg.ValidMoves)?>(null);
    cg.ValidMoves validMovesFor(Position boardPosition) {
      final cached = boardValidMovesCache.value;
      if (cached != null && cached.$1 == boardPosition.fen) return cached.$2;
      final moves = makeLegalMoves(boardPosition);
      boardValidMovesCache.value = (boardPosition.fen, moves);
      return moves;
    }

    // What the board shows at a line-preview step. The board area and the
    // right rail resolve it inside their step listeners, and actions resolve
    // it at call time, so an autoplay step never rebuilds the whole pane.
    _BoardPreviewView boardViewAt(int step) {
      final linePreview = linePreviewAt(step);
      final boardPosition =
          linePreview?.position ?? explorerPreview?.position ?? position;
      return (
        linePreview: linePreview,
        position: boardPosition,
        lastMove: linePreview?.move ?? explorerPreview?.move ?? lastMove,
        evalTarget: activeBoardEvalTarget(
          fen: boardPosition.fen,
          threatMode: threatMode.value,
          isCheck: boardPosition.isCheck,
        ),
      );
    }

    final boardPlayerSide =
        showBoardMoveDecorations ? playerSide : cg.PlayerSide.none;

    // Chessconnect (electronic boards, web build): this board reports the
    // position it shows and takes a physical-board move like a mouse move,
    // as a new line or variation (adapter spec 4.8). Only the focused board
    // is attached; previews, the promotion picker, mate and stalemate refuse
    // moves.
    final chessconnectOwner = useMemoized(Object.new);
    final chessconnectApply = useRef<void Function(NormalMove move)?>(null);
    chessconnectApply.value =
        (move) => applyMove(move, requestPaneFocus: false);
    final chessconnectSource = useMemoized(
      () => BoardChessconnectSource(
        applyMove: (move) => chessconnectApply.value?.call(move),
      ),
    );
    final chessconnectChanged = chessconnectSource.update(
      gameKey:
          'board:${activeTabId ?? ''}:$videoRightGameId:'
          '${chessGame.value.startingFen}',
      position: position,
      orientation: flipped.value ? Side.black : Side.white,
      acceptsMoves:
          boardPlayerSide != cg.PlayerSide.none && promotionMove.value == null,
    );
    useEffect(() {
      if (!isForegroundTab) return null;
      final bridge = ChessconnectBridge.instance;
      bridge.attach(chessconnectOwner, chessconnectSource);
      return () => bridge.detach(chessconnectOwner);
    }, [isForegroundTab]);
    if (chessconnectChanged && isForegroundTab) {
      ChessconnectBridge.instance.markChanged();
    }

    // Clears a line preview that can no longer be shown from this position.
    // Deferred because effects reach it while the pane is building.
    void dropLinePreviewSoon(List<String> line) {
      Future.microtask(() {
        if (!context.mounted) return;
        if (!identical(explorerPreviewLine.value, line)) return;
        explorerPreviewLine.value = const <String>[];
        explorerPreviewLineStep.value = 0;
        explorerPreviewLineAutoplay.value = true;
        explorerPreviewSoundKey.value = null;
      });
    }

    useEffect(() {
      if (explorerPreviewUci.value != null && explorerPreview == null) {
        Future.microtask(() {
          if (!context.mounted) return;
          explorerPreviewUci.value = null;
        });
      }
      return null;
    }, [position.fen, explorerPreviewUci.value]);

    useEffect(() {
      final line = explorerPreviewLine.value;
      if (line.isEmpty) return null;
      if (explorerPreviewLineStep.value >= line.length) {
        Future.microtask(() {
          if (!context.mounted) return;
          explorerPreviewLineStep.value = line.length - 1;
        });
      }
      if (line.length <= 1) return null;
      if (!explorerPreviewLineAutoplay.value) return null;
      final timer = Timer.periodic(const Duration(milliseconds: 520), (timer) {
        if (!context.mounted) {
          timer.cancel();
          return;
        }
        final next = explorerPreviewLineStep.value + 1;
        if (next >= line.length) {
          timer.cancel();
          return;
        }
        explorerPreviewLineStep.value = next;
      });
      return timer.cancel;
    }, [explorerPreviewLine.value, explorerPreviewLineAutoplay.value]);

    useEffect(() {
      final line = previewLine;
      if (line.isEmpty) return null;
      // Runs for a line's first frame, then for every autoplay or manual
      // step. A step written together with a new line fires this listener
      // before the pane rebuilds; the identity check skips it, and the effect
      // run for the new line handles that frame.
      void syncStep() {
        if (!context.mounted || !identical(explorerPreviewLine.value, line)) {
          return;
        }
        final step = explorerPreviewLineStep.value;
        final frame = linePreviewAt(step);
        if (frame == null) {
          dropLinePreviewSoon(line);
          return;
        }
        final key = '${position.fen}|${line.join(' ')}|$step';
        if (explorerPreviewSoundKey.value == key) return;
        explorerPreviewSoundKey.value = key;
        if (_shouldPlaySounds(ref, activeTabId)) {
          AudioPlayerService.instance.playSfxForSan(frame.san);
        }
      }

      void onStep() => Future.microtask(syncStep);
      syncStep();
      explorerPreviewLineStep.addListener(onStep);
      return () => explorerPreviewLineStep.removeListener(onStep);
    }, [position.fen, previewLine]);

    void playUci(String uci, {bool requestPaneFocus = true}) {
      explorerPreviewUci.value = null;
      explorerPreviewLine.value = const <String>[];
      explorerPreviewLineStep.value = 0;
      explorerPreviewLineAutoplay.value = true;
      explorerPreviewSoundKey.value = null;
      try {
        final move = Move.parse(uci);
        if (move == null) return;
        if (!position.isLegal(move)) return;
        onMove(move, requestPaneFocus: requestPaneFocus);
      } catch (_) {
        // Malformed UCI — ignore, the explorer occasionally hands out
        // promotion strings the current position can't accept.
      }
    }

    void playUciLine(ExplorerContinuationInsertion insertion) {
      explorerPreviewUci.value = null;
      explorerPreviewLine.value = const <String>[];
      explorerPreviewLineStep.value = 0;
      explorerPreviewLineAutoplay.value = true;
      explorerPreviewSoundKey.value = null;

      // Enrich the source label with the inserted continuation ply count so
      // the notation renderer can show "1-0 · 38 moves" alongside the names.
      // For full-game inserts from the start, ucis.length IS the game ply
      // count; for partial inserts it is still useful as the insertion size.
      final enrichedLabel = _withInsertionPlies(
        insertion.sourceLabel,
        insertion.ucis.length,
      );
      final sourceComment = _insertedLineSourceComment(enrichedLabel);
      // Track the pointer of the LAST successfully applied move so we attach
      // the game-source metadata to the tail of the inserted run (reference database
      // appends "1-0 · Players · Event · Year" at the end of the line).
      ChessMovePointer? lastInsertedPointer;
      var cursor = position;
      for (final raw in insertion.ucis) {
        final move = Move.parse(raw.trim().toLowerCase());
        if (move is! NormalMove || !cursor.isLegal(move)) break;
        final beforeGame = chessGame.value;
        applyMove(move, requestPaneFocus: false, suppressSound: true);
        if (!identical(chessGame.value, beforeGame) &&
            pointer.value.isNotEmpty) {
          lastInsertedPointer = List<int>.unmodifiable(pointer.value);
        }
        cursor = cursor.playUnchecked(move);
      }

      if (sourceComment != null && lastInsertedPointer != null) {
        final nextGame = _setMoveCommentAtPointer(
          chessGame.value,
          lastInsertedPointer,
          sourceComment,
        );
        if (!identical(nextGame, chessGame.value)) {
          chessGame.value = nextGame;
          dirtySinceLoad.value = true;
        }
      }
    }

    void insertGamePgn(BoardGameInsertRequest request) {
      final activePointer = pointer.value;
      final activePath = _pathFromPointer(chessGame.value, activePointer);
      final insertion = insertBoardPgn(
        game: chessGame.value,
        activePath: activePath,
        pgn: request.pgn,
        sourceLabel: request.sourceLabel,
      );
      if (insertion == null) {
        showToast(
          'Invalid PGN or no continuation from the current line.',
          error: true,
        );
        return;
      }
      final targetPath =
          request.keepCurrentPosition
              ? activePath.map((move) => move.uci).toList(growable: false)
              : insertion.landingPath;
      // Insertion can renumber/reparent variations. Resolve the original line
      // by its played moves, not just its old notation coordinates.
      final landing =
          request.keepCurrentPosition &&
                  _isPointerValid(insertion.game, activePointer) &&
                  _uciPathsEqual(
                    _pathFromPointer(
                      insertion.game,
                      activePointer,
                    ).map((move) => move.uci).toList(growable: false),
                    targetPath,
                  )
              ? activePointer
              : _pointerForUciPath(insertion.game, targetPath);
      if (landing == null) {
        showToast('Could not insert the complete game.', error: true);
        return;
      }
      // Publish the validated tree in one edit; do not replay UCIs, which loses
      // annotations and can partially mutate the board before an illegal move.
      pushUndoSnapshot();
      autoReplay.value = false;
      explorerPreviewUci.value = null;
      explorerPreviewLine.value = const <String>[];
      explorerPreviewLineStep.value = 0;
      explorerPreviewLineAutoplay.value = true;
      explorerPreviewSoundKey.value = null;
      chessGame.value = insertion.game;
      if (!_pointersEqual(pointer.value, landing)) pointer.value = landing;
      dirtySinceLoad.value = true;
      showToast('Game inserted as variation');
    }

    ref.listen<BoardGameInsertRequest?>(boardGameInsertRequestProvider, (
      previous,
      next,
    ) {
      if (next == null || previous?.id == next.id) return;
      insertGamePgn(next);
      ref.read(boardGameInsertRequestProvider.notifier).state = null;
    });

    void playTopEngineMoveAction() {
      final analysis = ref.read(boardAnalysisPreferencesProvider);
      if (!analysis.stockfishAnalysis || analysis.paused) {
        showToast('Engine analysis is off.', error: true);
        return;
      }

      String? firstUci(String pvMoves) {
        for (final part in pvMoves.split(RegExp(r'\s+'))) {
          final first = part.trim();
          if (first.isNotEmpty) return first;
        }
        return null;
      }

      List<NormalMove>? legalMoveSequence(Position start, List<String> ucis) {
        if (ucis.isEmpty) return null;
        final out = <NormalMove>[];
        var cursor = start;
        for (final raw in ucis) {
          final move = Move.parse(raw.trim().toLowerCase());
          if (move is! NormalMove || !cursor.isLegal(move)) return null;
          out.add(move);
          cursor = cursor.playUnchecked(move);
        }
        return out;
      }

      final view = boardViewAt(explorerPreviewLineStep.value);
      final boardPosition = view.position;

      List<String> visiblePreviewPrefix() {
        if (view.linePreview != null) {
          final line = explorerPreviewLine.value;
          if (line.isEmpty) return const <String>[];
          final end =
              explorerPreviewLineStep.value.clamp(0, line.length - 1).toInt();
          return List<String>.unmodifiable(line.take(end + 1));
        }
        if (explorerPreview != null) {
          final uci = explorerPreviewUci.value?.trim().toLowerCase();
          if (uci == null || uci.isEmpty) return const <String>[];
          return <String>[uci];
        }
        return const <String>[];
      }

      final visiblePvMoves =
          ref.read(boardEvalProvider(boardPosition.fen)).pvMoves.trim();
      final currentPvMoves =
          boardPosition.fen == position.fen
              ? visiblePvMoves
              : ref.read(boardEvalProvider(position.fen)).pvMoves.trim();
      final visibleFirst = firstUci(visiblePvMoves);
      final currentFirst = firstUci(currentPvMoves);
      if (visibleFirst == null && currentFirst == null) {
        showToast('No engine move ready yet.', error: true);
        return;
      }

      final visiblePrefix = visiblePreviewPrefix();
      if (visibleFirst != null && visiblePrefix.isNotEmpty) {
        final sequence = legalMoveSequence(position, [
          ...visiblePrefix,
          visibleFirst,
        ]);
        if (sequence != null) {
          explorerPreviewUci.value = null;
          explorerPreviewLine.value = const <String>[];
          explorerPreviewLineStep.value = 0;
          explorerPreviewLineAutoplay.value = true;
          explorerPreviewSoundKey.value = null;
          for (final move in sequence) {
            applyMove(move);
          }
          return;
        }
      }

      final directFirst =
          (visibleFirst != null &&
                  legalMoveSequence(position, [visibleFirst]) != null)
              ? visibleFirst
              : (currentFirst != null &&
                  legalMoveSequence(position, [currentFirst]) != null)
              ? currentFirst
              : null;
      if (directFirst == null) {
        showToast('Engine move is for a previewed position.', error: true);
        return;
      }
      playUci(directFirst);
    }

    void dismissThreatModeAction() {
      if (!threatMode.value) return;
      threatMode.value = false;
      showToast('Threats hidden');
    }

    void toggleThreatModeAction() {
      if (threatMode.value) {
        dismissThreatModeAction();
        return;
      }
      final analysis = ref.read(boardAnalysisPreferencesProvider);
      if (!analysis.stockfishAnalysis || analysis.paused) {
        showToast('Engine analysis is off.', error: true);
        return;
      }

      // Only guard when turning threats ON. The null-move probe needs the side
      // to move to be able to "pass": illegal in check, meaningless once the
      // game is decided.
      final boardPosition = boardViewAt(explorerPreviewLineStep.value).position;
      if (boardPosition.isCheck) {
        showToast('No threats — the side to move is in check.', error: true);
        return;
      }
      if (boardPosition.isGameOver) {
        showToast('No threats — the game is over.', error: true);
        return;
      }

      threatMode.value = true;
      showToast('Showing threats');
    }

    final dismissThreatRef = useRef<VoidCallback?>(null);
    dismissThreatRef.value = dismissThreatModeAction;
    useEffect(() {
      void onPointerDown(PointerEvent event) {
        if (event is! PointerDownEvent) return;
        if (!isForegroundTabRef.value) return;
        if (event.buttons & kPrimaryMouseButton == 0) return;
        if (!threatMode.value) return;
        dismissThreatRef.value?.call();
      }

      final router = GestureBinding.instance.pointerRouter;
      router.addGlobalRoute(onPointerDown);
      return () => router.removeGlobalRoute(onPointerDown);
    }, const []);

    // ---- Lichess move annotations -----------------------------------
    // Variation navigation reuses the same analysis for the mainline SANs.
    final headers = pgnHeaders.value;
    final originalMainlineSans = useMemoized(
      () => List<String>.unmodifiable(
        chessGame.value.mainline.map((move) => move.san),
      ),
      [chessGame.value],
    );
    final isResultLive =
        (headers['Result'] ?? '').trim() == '*' ||
        (headers['Result'] ?? '').isEmpty;
    final lichessGameId = _extractLichessGameId(headers);
    final lichessSiteUrl = _extractLichessSiteUrl(headers);
    final lichessBroadcastRoundId =
        headers['LichessRoundId'] ??
        (headers['ChessEverSource'] == 'broadcasting_supabase' &&
                headers['LichessId'] == lichessGameId
            ? headers['ChessEverRoundId']
            : null);
    final movesSignature = useMemoized(
      () => _buildMovesSignature(originalMainlineSans),
      [originalMainlineSans],
    );
    // We're "on the original mainline" when the pointer is exactly one
    // index deep — anything longer means we've descended into a sub-line.
    final isOnMainline = pointer.value.length == 1;
    final skipLichessAnnotations =
        (hasAnalysisRecovery || lichessGameId == null) ||
        originalMainlineSans.isEmpty ||
        isResultLive;
    final annotationsAsync =
        skipLichessAnnotations
            ? const AsyncValue<Map<int, LichessMoveAnnotation>?>.data(null)
            : ref.watch(
              lichessMoveAnnotationsProvider(
                LichessMoveAnnotationsParams(
                  lichessGameId: lichessGameId,
                  siteUrl: lichessSiteUrl,
                  broadcastRoundId: lichessBroadcastRoundId,
                  signature: movesSignature,
                  moveSans: originalMainlineSans,
                  isLiveGame: false,
                ),
              ),
            );
    final lichessAnnotations =
        annotationsAsync.valueOrNull ?? const <int, LichessMoveAnnotation>{};
    final generatedMoveEdits = useMemoized(
      () => boardGeneratedMoveEdits(chessGame.value),
      [chessGame.value],
    );
    final fetchedCommentText = useMemoized(
      () => <int, String>{
        for (final ply in {
          ...lichessAnnotations.keys,
          ...generatedMoveEdits.keys,
        })
          if (boardFetchedComment(
                generatedMoveEdits[ply],
                lichessAnnotations[ply],
              )
              case final String text)
            ply: text,
      },
      [lichessAnnotations, generatedMoveEdits],
    );
    Future<void> editBoardMoveComment(ChessMovePointer target, bool before) =>
        editMoveComment(
          target,
          before: before,
          fetched:
              target.length == 1 ? lichessAnnotations[target.single] : null,
        );
    final completedReport = gameReport.value;
    final reportMatchesGame =
        completedReport != null &&
        completedReport.fingerprint == currentReportFingerprint;
    final reportOutputVisible = gameReportVisible && !reportLooking;
    final moveAnnotations = useMemoized(
      () {
        final reportAnalyzedPlies = <int>{
          if (reportMatchesGame && reportOutputVisible)
            for (final move in completedReport.moves)
              if (move.ply > 0) move.ply - 1,
        };
        final reportAnnotations = <int, LichessMoveAnnotation>{
          if (reportMatchesGame && reportOutputVisible)
            for (final move in completedReport.moves)
              if (move.classification != null)
                move.ply - 1: LichessMoveAnnotation(
                  type: _annotationTypeForReportClassification(
                    move.classification!,
                  ),
                  comment: '',
                  useClassificationIcon: true,
                  reportOwnsMoveQuality: true,
                ),
        };
        // PGN-baked ChessEver directives (classic glyphs or legacy product names)
        // override Lichess annotations for that ply; a live report still wins.
        final pgnChesseverAnnotations = chesseverAnnotationsFromMainline(
          chessGame.value,
        );
        return mergeBoardGeneratedMoveAnnotations(
          fetched: lichessAnnotations,
          pgn: pgnChesseverAnnotations,
          report: reportAnnotations,
          reportAnalyzedPlies: reportAnalyzedPlies,
          edits: generatedMoveEdits,
        );
      },
      [
        chessGame.value,
        lichessAnnotations,
        generatedMoveEdits,
        completedReport,
        reportMatchesGame,
        reportOutputVisible,
      ],
    );

    void clearBoardMoveSymbol(ChessMovePointer target) =>
        clearMoveQualityAnnotation(
          target,
          clearGenerated:
              target.length == 1 && moveAnnotations.containsKey(target.single),
        );

    // Resolve the on-board badge for the current ply. A later user assessment
    // overrides generated quality; otherwise the report owns source quality,
    // including a neutral/no-badge result.
    // Only $1–$4 get the high-fidelity SVG; anything
    // else falls through to the Unicode-glyph badge.
    //
    // User NAGs are mainline-only and keyed by zero-based half-move
    // index; the move that arrived at this position is at index
    // `cursor - 1` (history[0] is the start position).
    LichessMoveAnnotation? boardAnnotation;
    NagDisplay? boardAnnotationGlyph;
    // Raw PGN mode draws no move badge on the board either, as on the
    // phone: no symbol, report verdict or glyph, the reader's own included.
    if (cursor > 0 && !notationRawPgnMode) {
      final userNagsForTab =
          ref.watch(
            userMoveNagsProvider.select((m) => m[activeTabId ?? '__none__']),
          ) ??
          const <int, List<int>>{};
      final userNagsForPly =
          isOnMainline
              ? (userNagsForTab[cursor - 1] ?? const <int>[])
              : const <int>[];
      // Mainline annotations use the same zero-based half-move index as
      // NotationDisplayToken.moveIndex. Board and notation share the same
      // user-over-report-over-source quality precedence.
      final annotationIndex =
          isOnMainline
              ? mainlineAnnotationIndexForPointer(pointer.value)
              : null;
      final resolved = resolveBoardMoveAssessment(
        isOnMainline: isOnMainline,
        userNags: userNagsForPly,
        pgnNags: currentPly.nags,
        moveAnnotation:
            annotationIndex == null ? null : moveAnnotations[annotationIndex],
      );
      boardAnnotation = resolved.annotation;
      boardAnnotationGlyph = resolved.glyph;
    }
    final boardAnnotationSquare = currentPly.lastMoveSquare;
    // The move's `[%cal]` / `[%csl]` graphic commentary. Raw PGN mode hides
    // it, as on the phone; it stays in the game and comes back with the
    // annotations.
    final storedPgnShapes =
        _shapesFromPgnComments(currentPly.comments).toList();
    final pgnShapes = notationRawPgnMode ? const <cg.Shape>[] : storedPgnShapes;

    // End-of-game effect: only fires on the PGN's original decided ply. The
    // overlay is IgnorePointer, so the result animation remains visible without
    // blocking analysis moves. Once the user moves away from the ending ply,
    // the stored index stays behind and the animation disappears immediately.
    final gameEndingPlyIndex = chessGame.value.gameEndingPlyIndex;
    final showFinishedResult = shouldShowFinishedBoardResult(
      pointer.value,
      gameEndingPlyIndex: gameEndingPlyIndex,
      isPreviewing: !showBoardMoveDecorations,
    );
    final isAtGameEndingPly = showFinishedResult && pointer.value.isNotEmpty;
    final gameEnding =
        isAtGameEndingPly
            ? _gameEndingFor(headers['Result'] ?? '', position)
            : null;

    // What Toby reads for this board at a line-preview step. The Toby
    // Predicts view and the Toby bar both resolve it here, and both watch
    // its query through `tobyQueryFor`, so one board runs one loop for both.
    TobyTarget tobyTargetAt(int previewStep) {
      final view = boardViewAt(previewStep);
      final tobyHeaders = pgnHeaders.value;
      final sourceGame = boardArgs?.sourceGame;
      TobyClockSnapshot? clocksAtPosition() {
        if (pointer.value.length != 1 || cursor == 0 || cursor != path.length) {
          return null;
        }
        final published =
            isLiveAtTip && activeGameId != null
                ? ref.read(baseGameProvider(activeGameId)) ?? sourceGame
                : null;
        final live = published?.fen?.trim() == position.fen ? published : null;
        int? millis(int? seconds) => seconds == null ? null : seconds * 1000;
        return tobyPostMoveClocks(
          whiteToMove: position.turn == Side.white,
          moverMs: millis(parsePgnClockToSeconds(path.last.clockTime)),
          opponentMs:
              path.length < 2
                  ? null
                  : millis(
                    parsePgnClockToSeconds(path[path.length - 2].clockTime),
                  ),
          publishedWhiteMs: millis(live?.whiteClockSeconds),
          publishedBlackMs: millis(live?.blackClockSeconds),
        );
      }

      return resolveTobyTarget(
        foreground: isForegroundSurface,
        previewing:
            view.position.fen != position.fen || view.evalTarget.isThreatProbe,
        gameOver: position.isGameOver,
        variant: tobyHeaders['Variant'],
        startIsKnown:
            !tobyIsFreestyle(tobyHeaders['Variant']) ||
            (tobyHeaders['FEN'] ?? '').trim().isNotEmpty,
        positionKey: position.fen,
        // Raw game facts: Gamebase derives the ratings, cadence and rating
        // pool.
        request: () {
          final line = tobyReadableLine(
            startFen: chessGame.value.startingFen,
            moves: lineUcis,
          );
          if (line == null) return null;
          return TobyRequest(
            startFen: line.startFen,
            moves: line.moves,
            whiteRating: _tobyRating(
              sourceGame?.whitePlayer.rating,
              tobyHeaders['WhiteElo'],
            ),
            blackRating: _tobyRating(
              sourceGame?.blackPlayer.rating,
              tobyHeaders['BlackElo'],
            ),
            timeControl: tobyHeaders['TimeControl'],
            category: sourceGame?.timeControl,
            site: tobyHeaders['Site'],
            event: tobyHeaders['Event'],
            clocks: clocksAtPosition(),
          );
        },
      );
    }

    // The game's result for the Toby bar when the board shows a finished
    // game: the position's own outcome (mate, stalemate, dead position), or
    // the PGN result at the game's last move (a resignation, a flag). The
    // bar then shows it and asks nothing.
    TobyWdl? tobyResultAt(int previewStep) {
      final shown = boardViewAt(previewStep).position;
      // Same order as the web's `tobyBarResult`: the PGN result at the
      // game's last move first, then the board's own outcome anywhere.
      final atLastMove = isAtGameEndingPly && shown.fen == position.fen;
      return tobyResultWdl(
        pgnResult: atLastMove ? headers['Result'] : null,
        outcome: shown.isGameOver ? (shown.outcome ?? Outcome.draw) : null,
      );
    }

    // Pull the user's bindings from the sqflite-backed provider. We
    // build the (Activator → Intent) map once per binding-map change
    // rather than per build so chord-mash doesn't churn the Shortcuts
    // widget. Defaults from `defaultBoardShortcuts()` are merged in by
    // the provider itself.
    final shortcutsAsync = ref.watch(keyboardShortcutsProvider);
    final shortcutMap =
        shortcutsAsync.valueOrNull ?? BoardShortcutMap(defaultBoardShortcuts());
    final closeConfirmationOpen = useRef<bool>(false);
    String? shortcutLabelFor(BoardActionKey action) {
      final chords = shortcutMap.chordsFor(action);
      return chords.isEmpty ? null : chords.first.label;
    }

    final shortcuts = <ShortcutActivator, Intent>{};
    for (final action in BoardActionKey.values) {
      final intent = _intentFor(action);
      if (intent == null) continue;
      for (final chord in shortcutMap.chordsFor(action)) {
        // Dual-register cross-platform primary-modifier chords (Cmd + Ctrl)
        // so prev/next game and siblings fire on every desktop host keymap.
        for (final activator in chord.toAllPlatformActivators()) {
          shortcuts[activator] = intent;
        }
      }
    }
    shortcuts[const SingleActivator(
          LogicalKeyboardKey.bracketLeft,
          control: true,
        )] =
        const _CollapseAllVariationsIntent();
    shortcuts[const SingleActivator(
          LogicalKeyboardKey.bracketLeft,
          meta: true,
        )] =
        const _CollapseAllVariationsIntent();
    shortcuts[const SingleActivator(
          LogicalKeyboardKey.bracketRight,
          control: true,
        )] =
        const _ExpandAllVariationsIntent();
    shortcuts[const SingleActivator(
          LogicalKeyboardKey.bracketRight,
          meta: true,
        )] =
        const _ExpandAllVariationsIntent();
    shortcuts[const SingleActivator(
          LogicalKeyboardKey.arrowLeft,
          shift: true,
        )] =
        const _FirstMoveIntent();
    shortcuts[const SingleActivator(
          LogicalKeyboardKey.arrowRight,
          shift: true,
        )] =
        const _LastMoveIntent();

    bool invokeBoardAction(BoardActionKey action) {
      bool hasLocalNotationEdits() {
        return shouldConfirmBoardTabCloseForLocalNotationEdits(
          dirtySinceLoad: dirtySinceLoad.value,
          currentPgn: exportGameToPgn(
            hydrateGameForUserOutput(chessGame.value),
          ),
          lastAppliedPgn: lastAppliedPgn.value,
          lastSavedAnalysisPgn: lastSavedAnalysisPgn.value,
        );
      }

      Future<void> closeActiveBoardTab({required bool force}) async {
        final tabIdToClose = activeTabId;
        if (tabIdToClose == null) return;
        if (!force && hasLocalNotationEdits()) {
          if (closeConfirmationOpen.value) return;
          closeConfirmationOpen.value = true;
          final shouldClose = await confirmDiscardBoardAnalysis(
            context,
          ).whenComplete(() => closeConfirmationOpen.value = false);
          if (!shouldClose) return;
        }
        ref.read(desktopTabsProvider.notifier).close(tabIdToClose);
      }

      switch (action) {
        case BoardActionKey.prevMove:
          goPrevManually();
          return true;
        case BoardActionKey.nextMove:
          unawaited(goNextManually());
          return true;
        case BoardActionKey.previousNotationLine:
          goNotationLine(NotationVerticalDirection.up);
          return true;
        case BoardActionKey.nextNotationLine:
          goNotationLine(NotationVerticalDirection.down);
          return true;
        case BoardActionKey.firstMove:
          goFirstManually();
          return true;
        case BoardActionKey.lastMove:
          goLastManually();
          return true;
        case BoardActionKey.prevVariation:
          goPrevVariation();
          return true;
        case BoardActionKey.nextVariation:
          goNextVariation();
          return true;
        case BoardActionKey.undoLastEdit:
          undoLastEditAction();
          return true;
        case BoardActionKey.flipBoard:
          flipped.value = !flipped.value;
          return true;
        case BoardActionKey.copyPgn:
          unawaited(copyPgnAction());
          return true;
        case BoardActionKey.pastePgn:
          unawaited(pastePgnAction());
          return true;
        case BoardActionKey.savePgnFile:
          unawaited(savePgnAction());
          return true;
        case BoardActionKey.saveGameToLibrary:
          unawaited(saveGameToLibraryAction());
          return true;
        case BoardActionKey.commentAfterMove:
          unawaited(editBoardMoveComment(pointer.value, false));
          return true;
        case BoardActionKey.playEngineMove:
          playTopEngineMoveAction();
          return true;
        case BoardActionKey.clearAnalysis:
          unawaited(resetEditsAction());
          return true;
        case BoardActionKey.showEventInfo:
          if (openOnItsOwn()) {
            // Its button has to be on screen first.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) requestEventInfo();
            });
            return true;
          }
          requestEventInfo();
          return true;
        case BoardActionKey.toggleEngine:
          unawaited(toggleEngineAction());
          return true;
        case BoardActionKey.openExplorer:
          openOnItsOwn();
          explorerLink.toggle();
          return true;
        case BoardActionKey.openPositionSetup:
          unawaited(openPositionSetup());
          return true;
        case BoardActionKey.openBoardSettings:
          openBoardSettingsTab();
          return true;
        case BoardActionKey.prevGame:
          navigatePreviousGameManually();
          return true;
        case BoardActionKey.nextGame:
          navigateNextGameManually();
          return true;
        case BoardActionKey.autoReplay:
          toggleAutoReplayAction();
          return true;
        case BoardActionKey.goToMoveNumber:
          showUnsupportedReferenceShortcut('Go to move number');
          return true;
        case BoardActionKey.makeNextMoveVariation:
          takebackForVariationAction();
          return true;
        case BoardActionKey.enterNullMove:
          showUnsupportedReferenceShortcut('Null moves');
          return true;
        case BoardActionKey.deleteVariation:
          deleteActiveVariationAction();
          return true;
        case BoardActionKey.switchNotationView:
          if (openOnItsOwn()) return true;
          final nextInline =
              notationLayoutController.value != NotationLayoutMode.inline;
          unawaited(
            ref
                .read(boardSettingsProviderNew.notifier)
                .toggleNotationInline(nextInline),
          );
          return true;
        case BoardActionKey.toggleRawPgn:
          toggleRawPgnMode(ref);
          return true;
        case BoardActionKey.rightRailPreviousTab:
          if (openOnItsOwn()) return true;
          switchRightRailPage(-1);
          return true;
        case BoardActionKey.rightRailNextTab:
          if (openOnItsOwn()) return true;
          switchRightRailPage(1);
          return true;
        case BoardActionKey.rightRailPreviousTable:
        case BoardActionKey.rightRailNextTable:
        case BoardActionKey.rightRailActivateSelection:
          return false;
        case BoardActionKey.closeVariation:
          closeVariationAction();
          return true;
        case BoardActionKey.increaseEngineLines:
          changeEngineLines(1);
          return true;
        case BoardActionKey.decreaseEngineLines:
          changeEngineLines(-1);
          return true;
        case BoardActionKey.scrollNotationUp:
          scrollNotationByPage(-1);
          return true;
        case BoardActionKey.scrollNotationDown:
          scrollNotationByPage(1);
          return true;
        case BoardActionKey.cutRemainingMoves:
          cutRemainingMovesAction();
          return true;
        case BoardActionKey.cutPreviousMoves:
          cutPreviousMovesAction(pointer.value);
          return true;
        case BoardActionKey.clearVariationsAndComments:
          clearVariationsAndCommentsAction();
          return true;
        case BoardActionKey.commentBeforeMove:
          unawaited(editBoardMoveComment(pointer.value, true));
          return true;
        case BoardActionKey.annotateGoodMove:
          setQualityNagAction(1, '!');
          return true;
        case BoardActionKey.annotateBrilliant:
          setQualityNagAction(3, '!!');
          return true;
        case BoardActionKey.annotateMistake:
          setQualityNagAction(2, '?');
          return true;
        case BoardActionKey.annotateBlunder:
          setQualityNagAction(4, '??');
          return true;
        case BoardActionKey.annotateInteresting:
          setQualityNagAction(5, '!?');
          return true;
        case BoardActionKey.annotateDubious:
          setQualityNagAction(6, '?!');
          return true;
        case BoardActionKey.clearAnnotation:
          clearBoardMoveSymbol(pointer.value);
          return true;
        case BoardActionKey.promoteVariation:
          promoteVariationAtCursorAction();
          return true;
        case BoardActionKey.deleteGraphicCommentary:
          clearGraphicCommentaryAction();
          return true;
        case BoardActionKey.trainingCommentary:
          showUnsupportedReferenceShortcut('Training commentary');
          return true;
        case BoardActionKey.correspondenceHeader:
          showUnsupportedReferenceShortcut('Correspondence headers');
          return true;
        case BoardActionKey.correspondenceMove:
          showUnsupportedReferenceShortcut('Correspondence move annotation');
          return true;
        case BoardActionKey.replaceGame:
          showUnsupportedReferenceShortcut('Database replace');
          return true;
        case BoardActionKey.insertBestVariation:
          playTopEngineMoveAction();
          return true;
        case BoardActionKey.showThreat:
          toggleThreatModeAction();
          return true;
        case BoardActionKey.calculateNextBestMove:
          showUnsupportedReferenceShortcut('Next-best-move calculation');
          return true;
        case BoardActionKey.togglePhotosWindow:
          showUnsupportedReferenceShortcut('Photos window');
          return true;
        case BoardActionKey.toggleNotationWindow:
          showUnsupportedReferenceShortcut('Notation window toggling');
          return true;
        case BoardActionKey.toggleBoardFocus:
          if (pictureInPictureMode) return true;
          ref.read(boardFocusModeProvider.notifier).state = !boardFocusMode;
          return true;
        case BoardActionKey.closeWindow:
          if (pictureInPictureMode) {
            unawaited(dismissPictureInPictureAction());
            return true;
          }
          if (boardFocusMode) {
            ref.read(boardFocusModeProvider.notifier).state = false;
            return true;
          }
          if (onItsOwn) {
            ref.read(boardOnItsOwnProvider.notifier).state = null;
            return true;
          }
          // In a browser Esc means "dismiss", and closing the tab on it is
          // easy to hit by accident; Alt+W closes a tab there.
          if (kIsWeb) return false;
          unawaited(closeActiveBoardTab(force: false));
          return true;
        case BoardActionKey.playHelpAll:
        case BoardActionKey.playHelpEngineLines:
        case BoardActionKey.playHelpEvalBar:
        case BoardActionKey.playHelpArrows:
        case BoardActionKey.playHelpMoveMarks:
        case BoardActionKey.playHelpExplorer:
        case BoardActionKey.playHelpTobyPredictions:
        case BoardActionKey.playHelpTobyBar:
        case BoardActionKey.playHelpArrowEvals:
          return false;
      }
    }

    latestBoardActionInvoker.value = invokeBoardAction;
    useEffect(() {
      if (!isForegroundTab) return null;
      final dispatcher = ActiveBoardShortcutDispatcher(
        tabId: activeTabId,
        invoke:
            (action) => latestBoardActionInvoker.value?.call(action) ?? false,
      );
      final notifier = ref.read(activeBoardShortcutDispatcherProvider.notifier);
      // useEffect on flutter_hooks fires its body synchronously inside
      // `initHook`. When BoardPane mounts inside a LayoutBuilder pass
      // (as it does when opening a game) writing provider state right
      // here trips Riverpod's "no provider modification during build"
      // guard. Defer the write to a microtask so it lands after the
      // current frame finishes flushing. Same teardown story.
      var assigned = false;
      Future.microtask(() {
        if (context.mounted &&
            notifier.mounted &&
            ref.read(desktopTabsProvider).activeId == activeTabId) {
          notifier.state = dispatcher;
          assigned = true;
        }
      });
      return () {
        if (!assigned) return;
        if (identical(notifier.state, dispatcher)) {
          Future.microtask(() {
            if (notifier.mounted && identical(notifier.state, dispatcher)) {
              notifier.state = null;
            }
          });
        }
      };
    }, [activeTabId, isForegroundTab]);

    // Re-grab focus when this board tab becomes the active tab. The
    // outer `Focus(autofocus: true)` only fires on the *first* attach,
    // which isn't enough when the user swaps to another tab and back —
    // and #461 reports that arrow keys do not respond until the user
    // clicks the notation. Pulling focus here means ←/→ work the moment
    // the tab is visible, no notation click required.
    useEffect(() {
      if (!isForegroundTab) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // A press inside this board (its rail, a field) already placed
        // focus in the pane; only fetch it when it is somewhere else.
        if (context.mounted &&
            focusNode.context != null &&
            !focusNode.hasFocus &&
            ref.read(desktopTabsProvider).activeId == activeTabId) {
          focusNode.requestFocus();
        }
      });
      return null;
    }, [activeTabId, isForegroundTab]);

    bool primaryFocusIsEditableText() {
      final focusContext = FocusManager.instance.primaryFocus?.context;
      if (focusContext == null) return false;
      var editable = false;
      void visitor(Element element) {
        if (element.widget is EditableText) editable = true;
        element.visitChildElements(visitor);
      }

      focusContext.visitChildElements(visitor);
      return editable;
    }

    final actions = <Type, Action<Intent>>{
      _PrevMoveIntent: CallbackAction<_PrevMoveIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.prevMove);
          return null;
        },
      ),
      _NextMoveIntent: CallbackAction<_NextMoveIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.nextMove);
          return null;
        },
      ),
      _FirstMoveIntent: CallbackAction<_FirstMoveIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.firstMove);
          return null;
        },
      ),
      _LastMoveIntent: CallbackAction<_LastMoveIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.lastMove);
          return null;
        },
      ),
      _PrevVariationIntent: CallbackAction<_PrevVariationIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.prevVariation);
          return null;
        },
      ),
      _NextVariationIntent: CallbackAction<_NextVariationIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.nextVariation);
          return null;
        },
      ),
      _UndoLastEditIntent: CallbackAction<_UndoLastEditIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.undoLastEdit);
          return null;
        },
      ),
      _FlipBoardIntent: CallbackAction<_FlipBoardIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.flipBoard);
          return null;
        },
      ),
      _CopyPgnIntent: CallbackAction<_CopyPgnIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.copyPgn);
          return null;
        },
      ),
      _PastePgnIntent: CallbackAction<_PastePgnIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.pastePgn);
          return null;
        },
      ),
      _SavePgnIntent: CallbackAction<_SavePgnIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.savePgnFile);
          return null;
        },
      ),
      _SaveGameToLibraryIntent: CallbackAction<_SaveGameToLibraryIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.saveGameToLibrary);
          return null;
        },
      ),
      _CommentAfterMoveIntent: CallbackAction<_CommentAfterMoveIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.commentAfterMove);
          return null;
        },
      ),
      _PlayEngineMoveIntent: CallbackAction<_PlayEngineMoveIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.playEngineMove);
          return null;
        },
      ),
      _ClearAnalysisIntent: CallbackAction<_ClearAnalysisIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.clearAnalysis);
          return null;
        },
      ),
      _ShowEventInfoIntent: CallbackAction<_ShowEventInfoIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.showEventInfo);
          return null;
        },
      ),
      _ToggleEngineIntent: CallbackAction<_ToggleEngineIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.toggleEngine);
          return null;
        },
      ),
      _OpenExplorerIntent: CallbackAction<_OpenExplorerIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.openExplorer);
          return null;
        },
      ),
      _OpenBoardSettingsIntent: CallbackAction<_OpenBoardSettingsIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.openBoardSettings);
          return null;
        },
      ),
      _PrevGameIntent: CallbackAction<_PrevGameIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.prevGame);
          return null;
        },
      ),
      _NextGameIntent: CallbackAction<_NextGameIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.nextGame);
          return null;
        },
      ),
      _AutoReplayIntent: CallbackAction<_AutoReplayIntent>(
        onInvoke: (_) {
          invokeBoardAction(BoardActionKey.autoReplay);
          return null;
        },
      ),
      _CollapseAllVariationsIntent:
          CallbackAction<_CollapseAllVariationsIntent>(
            onInvoke: (_) {
              notationVariationCollapseController.collapseAll();
              return null;
            },
          ),
      _ExpandAllVariationsIntent: CallbackAction<_ExpandAllVariationsIntent>(
        onInvoke: (_) {
          notationVariationCollapseController.expandAll();
          return null;
        },
      ),
      _BoardActionIntent: CallbackAction<_BoardActionIntent>(
        onInvoke: (intent) {
          if (intent.action == BoardActionKey.openPositionSetup &&
              primaryFocusIsEditableText()) {
            return null;
          }
          invokeBoardAction(intent.action);
          return null;
        },
      ),
    };

    // A fast broadcast can supply the event and round before its PGN tags.
    // Keep fallback labels local to the viewer, out of the exported game.
    final railGameId = boardArgs?.gameListSelectedId ?? boardArgs?.gameId ?? '';
    final railSummary =
        railGameId.isEmpty
            ? null
            : _findSummaryById(
              boardArgs?.eventGames ?? const <TournamentGameSummary>[],
              railGameId,
            );
    String? firstLabel(List<String?> candidates) =>
        candidates
            .whereType<String>()
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty && s != '?' && s != '-')
            .firstOrNull;

    final openingPage = openingPageUri(chessGame.value);
    final openOpening =
        openingPage == null
            ? null
            : () => unawaited(openOpeningPage(openingPage));

    NotationLadderView buildNotationLadder({
      required ScrollController scrollController,
      required ChessMovePointer activePointer,
      required ValueChanged<ChessMovePointer> onJump,
      required ValueNotifier<NotationLayoutMode> layoutModeController,
      Widget? footer,
    }) {
      return NotationLadderView(
        footer: footer,
        // The pending move belongs to the broadcast, even while the board
        // and its player clocks are showing an earlier position.
        liveGameId: isOnScreen && isLiveGame ? activeGameId : null,
        liveSourceGame: boardArgs?.sourceGame,
        fallbackEvent: firstLabel([
          boardArgs?.sourceGame?.eventName,
          boardArgs?.sourceGame?.tourName,
          boardArgs?.tournamentTitle,
        ]),
        fallbackRound: firstLabel([
          railSummary?.roundName,
          if (railSummary?.roundLabel != railSummary?.roundId)
            railSummary?.roundLabel,
        ]),
        onOpenEvent: switch (Uri.tryParse(
          pgnHeaders.value[chessEverEventUrlPgnTag] ?? '',
        )) {
          final uri? when uri.hasAuthority =>
            () => unawaited(
              openDesktopAttachment(
                uri,
                ProviderScope.containerOf(context, listen: false),
              ),
            ),
          _ => null,
        },
        onOpenOpening: openOpening,
        onSwitchLayout:
            () => invokeBoardAction(BoardActionKey.switchNotationView),
        phoneLayout: compactWeb && !pictureInPictureMode,
        game: chessGame.value,
        activePointer: activePointer,
        // A phone names the game in its app bar and event info; the moves
        // keep the header's height, as in the phone app.
        showHeader: !(compactWeb && !pictureInPictureMode),
        // Notation stays mounted under Explorer; keep the cursor highlight.
        showActiveHighlight: shouldShowNotationActiveHighlight(
          rightRailActivePage: ref.read(
            rightRailActivePageProvider(activeTabId ?? '__none__'),
          ),
        ),
        onJump: onJump,
        scrollController: scrollController,
        visibleMoveOrderController: visibleNotationMoveOrderController,
        lichessAnnotations: moveAnnotations,
        fetchedCommentText: fetchedCommentText,
        userNags:
            ref.watch(
              userMoveNagsProvider.select((m) => m[activeTabId ?? '__none__']),
            ) ??
            const <int, List<int>>{},
        onSetUserQualityNag: (ply, nag) {
          final id = activeTabId;
          if (id == null) return;
          ref.read(userMoveNagsProvider.notifier).setQualityNag(id, ply, nag);
          dirtySinceLoad.value = true;
        },
        onToggleUserNag: (ply, nag) {
          final id = activeTabId;
          if (id == null) return;
          ref.read(userMoveNagsProvider.notifier).toggleNag(id, ply, nag);
          dirtySinceLoad.value = true;
        },
        onClearUserNags: (ply) {
          final id = activeTabId;
          if (id == null) return;
          ref.read(userMoveNagsProvider.notifier).clearNags(id, ply);
          dirtySinceLoad.value = true;
        },
        onToggleMoveNag: toggleMoveNag,
        onClearMoveNags: (target) => setMoveNags(target, const <int>[]),
        onClearMoveQualityAnnotation: clearBoardMoveSymbol,
        onClearAllCommentary: clearAllNotationCommentary,
        onSetMoveComment: setMoveComment,
        onEditPositionedComment: editBoardMoveComment,
        onClearMoveTextComments:
            (target) => clearMoveTextComments(
              target,
              clearFetched:
                  target.length == 1 &&
                  fetchedCommentText.containsKey(target.single),
            ),
        beforeMoveCommentShortcutLabel: shortcutLabelFor(
          BoardActionKey.commentBeforeMove,
        ),
        afterMoveCommentShortcutLabel: shortcutLabelFor(
          BoardActionKey.commentAfterMove,
        ),
        onPromoteVariation: promoteVariation,
        onDeleteVariation: deleteVariation,
        onTrimContinuation: trimContinuation,
        onCutPreviousMoves: cutPreviousMovesAction,
        cutPreviousMovesShortcutLabel: shortcutLabelFor(
          BoardActionKey.cutPreviousMoves,
        ),
        useFigurine: notationUseFigurine,
        rawPgnMode: notationRawPgnMode,
        onToggleRawPgnMode:
            () => invokeBoardAction(BoardActionKey.toggleRawPgn),
        rawPgnModeShortcutLabel: shortcutLabelFor(BoardActionKey.toggleRawPgn),
        pieceAssets: notationPieceAssets,
        layoutModeController: layoutModeController,
        variationCollapseController: notationVariationCollapseController,
        positionArrowKeys: ref.watch(
          boardAnnotationsProvider(
            editsTabId,
          ).select((s) => s.annotatedPositionKeys),
        ),
      );
    }

    final showGameRail = hasGameRail && !boardFocusMode;
    final playFromHereSeed = collectionPlayFromHereSeed(
      isCollectionBoard: isCollectionBoard,
      allowGameCopy: allowGameCopy,
      allowGameSave: allowGameSave,
      copyLevel: gameCopyLevel,
      inVariation: pointer.value.length > 1,
    );
    void openPlayFromHereDialog() {
      if (playFromHereSeed == PlayFromHereSeedKind.none) return;
      // The played game keeps the line it started from. Off the author's
      // main line at `moves`, that line is analysis: the game starts from
      // the position alone.
      final seedLine =
          playFromHereSeed == PlayFromHereSeedKind.line
              ? lineUcis
              : const <String>[];
      showPlayFromHereDialog(
        context,
        ref,
        seed: PlayFromHereSeed(
          fen: position.fen,
          startingFen: seedLine.isEmpty ? null : chessGame.value.startingFen,
          movesUci: seedLine,
          inheritedWhiteBaseSeconds: _baseSecondsFromClock(whiteClockRaw),
          inheritedWhiteIncrementSeconds: _incrementFromHeaders(
            pgnHeaders.value,
          ),
          inheritedBlackBaseSeconds: _baseSecondsFromClock(blackClockRaw),
          inheritedBlackIncrementSeconds: _incrementFromHeaders(
            pgnHeaders.value,
          ),
        ),
      );
    }

    final playRequest = ref.watch(playFromHereRequestProvider);
    final playRequested =
        isForegroundTab &&
        playRequest != null &&
        playRequest.tabId == activeTabId &&
        _fenPositionKey(playRequest.fen) == _fenPositionKey(position.fen);
    useEffect(() {
      if (!playRequested) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted ||
            ref.read(playFromHereRequestProvider) != playRequest) {
          return;
        }
        ref.read(playFromHereRequestProvider.notifier).state = null;
        openPlayFromHereDialog();
      });
      return null;
    }, [playRequested]);

    // Broadcasts resolve from an event; author analyses can belong to any game.
    // Private study games (collections, Prep, Library, local files) never hit
    // the broadcast API or dock into the tournament rail.
    final broadcastSourceGame = boardArgs?.sourceGame;
    final isSupabaseSourceGame =
        broadcastSourceGame?.source == GameSource.supabase;
    final broadcastTourId =
        videoIsPrivate
            ? ''
            : (isSupabaseSourceGame &&
                        broadcastSourceGame!.tourId.trim().isNotEmpty
                    ? broadcastSourceGame.tourId
                    : boardArgs?.eventGamesKey?.tourId.trim().isNotEmpty == true
                    ? boardArgs!.eventGamesKey!.tourId
                    : railSummary?.tourId ?? '')
                .trim();
    final broadcastRoundId =
        videoIsPrivate
            ? ''
            : (isSupabaseSourceGame &&
                        broadcastSourceGame!.roundId.trim().isNotEmpty
                    ? broadcastSourceGame.roundId
                    : boardArgs?.eventGamesKey?.selectedRoundId
                            .trim()
                            .isNotEmpty ==
                        true
                    ? boardArgs!.eventGamesKey!.selectedRoundId
                    : railSummary?.roundId ?? '')
                .trim();
    final broadcastEventId =
        videoIsPrivate ? '' : (boardArgs?.eventBroadcastId ?? '').trim();
    final isBroadcastBoard =
        broadcastEventId.isNotEmpty || broadcastTourId.isNotEmpty;
    // Key the video panel by event/tour (never by roundId) so switching games
    // or auto-jumping into the next round keeps the live stream iframe mounted.
    final broadcastPanelScopeKey =
        broadcastEventId.isNotEmpty ? broadcastEventId : broadcastTourId;
    final videoStorageId =
        broadcastEventId.isEmpty
            ? (broadcastTourId.isEmpty
                ? 'analysis:${activeTabId ?? ''}'
                : broadcastTourId)
            : broadcastEventId;
    Future<void> openAttachVideoDialog() async {
      if (!canAttachVideo) return;
      final addedStreamId = await showGameVideoSubmission(
        context,
        gameKey: localVideoKey,
        sendForReview: videoSendsForReview,
        gameId: videoRightGameId,
        pgn: exportGameToPgn(chessGame.value),
      );
      if (addedStreamId == null || !context.mounted) return;
      ref
          .read(broadcastVideoSessionPreferencesProvider.notifier)
          .write(
            'ce-video.v1:$videoStorageId',
            BroadcastVideoPreference(selectedId: addedStreamId, visible: true),
          );
      unawaited(
        ref
            .read(broadcastVideoVisibilityProvider(videoStorageId).notifier)
            .remember(true)
            .catchError((Object _) {}),
      );
      compactVideoOpenTrigger.value++;
    }

    final VoidCallback? attachVideoAction =
        canAttachVideo ? () => unawaited(openAttachVideoDialog()) : null;

    void openBoardContextMenu(Offset position) {
      final menuActivation = reportActivation.value;
      // Repertoire syncs from the main window only, so a detached board
      // window offers no Repertoire edit.
      final repertoire =
          ref.read(desktopWindowRoleProvider) == DesktopWindowRole.main;
      final savedPosition =
          repertoire
              ? savedRepertoirePosition(ref, currentPly.position.fen)
              : null;
      void addToRepertoire({required bool name}) => unawaited(
        addRepertoirePosition(
          context,
          ref,
          name: name,
          fen: currentPly.position.fen,
          // The moves to it count only from the standard start; a set-up
          // position is saved as the position alone.
          moves:
              _fenPositionKey(chessGame.value.startingFen) ==
                      _fenPositionKey(Chess.initial.fen)
                  ? [for (final move in path) move.san]
                  : const <String>[],
        ),
      );
      showBoardContextMenu(
        ref,
        context,
        position: position,
        onAddToRepertoire:
            repertoire ? () => addToRepertoire(name: false) : null,
        onNameForRepertoire:
            repertoire ? () => addToRepertoire(name: true) : null,
        onRemoveFromRepertoire:
            savedPosition == null
                ? null
                : () => unawaited(
                  removeRepertoirePosition(context, ref, savedPosition),
                ),
        onShareGame: shareGameAction,
        onFlipBoard: () => flipped.value = !flipped.value,
        onToggleBoardFocus:
            () =>
                ref.read(boardFocusModeProvider.notifier).state =
                    !boardFocusMode,
        onOpenPictureInPicture: pictureInPictureControl?.onPress,
        showPictureInPictureAction:
            !pictureInPictureMode &&
            pictureInPictureAvailable &&
            (isLiveGame || currentGameIsInPictureInPicture),
        pictureInPictureSelected: currentGameIsInPictureInPicture,
        onAttachVideo: attachVideoAction,
        onCopyPgn: copyPgnAction,
        onCopyFen: copyFenAction,
        onSavePgn: savePgnAction,
        onSaveGameToLibrary: () => unawaited(saveGameToLibraryAction()),

        onOpenBoardSettings: openBoardSettingsTab,
        onOpenPositionSetup: openPositionSetup,
        rawPgnMode: notationRawPgnMode,
        onToggleRawPgnMode:
            () => invokeBoardAction(BoardActionKey.toggleRawPgn),
        restoreAnalysis: hasAnalysisRecovery,
        onClearAnalysis:
            hasAnalysisRecovery ||
                    shouldOfferClearAnalysis(
                      game: chessGame.value,
                      hasShapes: hasShapes,
                      hasUserNags: hasUserNags,
                      hasGameReport:
                          completedReportForCurrentGame() != null ||
                          reportRunning.value,
                    )
                ? () {
                  if (identical(menuActivation, reportActivation.value)) {
                    unawaited(resetEditsAction());
                  }
                }
                : null,
        canCopyOrSavePgn: chessGame.value.mainline.isNotEmpty && allowGameCopy,
        canSaveGameToLibrary:
            chessGame.value.mainline.isNotEmpty && allowGameSave,
        onOpenOnItsOwn: sharesScreen ? openOnItsOwn : null,
        onBackToBoards:
            onItsOwn
                ? () => ref.read(boardOnItsOwnProvider.notifier).state = null
                : null,
        boardFocusMode: boardFocusMode,
        showBoardFocusAction: !pictureInPictureMode && !compactWeb,
        onPlayFromHere:
            playFromHereSeed == PlayFromHereSeedKind.none
                ? null
                : openPlayFromHereDialog,
      );
    }

    final boardLikeGame = useMemoized(() => _boardLikeGameForTab(boardArgs), [
      boardArgs,
    ]);
    // A like keeps the game, so a collection game this reader may not save
    // shows none (CONTRACT §8 and §10): a refused or missing verdict, or a
    // game whose copy level is `none`. Elsewhere the Like follows the
    // game's source.
    final boardLikeAction =
        boardFocusMode || boardLikeGame == null || !allowGameSave
            ? null
            : DesktopBoardLikeButton(
              key: ValueKey('board-like:${boardLikeGame.likeId}'),
              game: boardLikeGame,
            );
    final boardSecondaryActions =
        boardFocusMode
            ? const <Widget>[]
            : _rightRailBoardSecondaryActions(
              workspace: 'board:${activeTabId ?? 'board-default'}',
              onFlipBoard: () => invokeBoardAction(BoardActionKey.flipBoard),
              onShareGame: shareGameAction,
            );
    final boardActions =
        boardFocusMode
            ? const <Widget>[]
            : _rightRailBoardActions(
              headers: pgnHeaders.value,
              eventInfoTrigger: eventInfoTrigger.value,
              onOpenOpening: openOpening,
              onSaveGame: () => unawaited(saveGameToLibraryAction()),
              canSaveGame: chessGame.value.mainline.isNotEmpty && allowGameSave,
              saveShortcutLabel:
                  shortcutMap
                          .chordsFor(BoardActionKey.saveGameToLibrary)
                          .isEmpty
                      ? null
                      : shortcutMap
                          .chordsFor(BoardActionKey.saveGameToLibrary)
                          .first
                          .label,
              onPlayAgain:
                  (pgnHeaders.value['ChessEverEngineKind']?.isNotEmpty ?? false)
                      ? () =>
                          startPlayAgainFromBoardHeaders(ref, pgnHeaders.value)
                      : null,
              onPlayFromHere:
                  playFromHereSeed == PlayFromHereSeedKind.none
                      ? null
                      : openPlayFromHereDialog,
            );

    final videoCompleted = const {
      '1-0',
      '0-1',
      '1/2-1/2',
    }.contains(pgnHeaders.value['Result']);
    final videoGamePgn =
        broadcastSourceGame != null && pgnHeaders.value['Result'] == '*'
            ? null
            : boardArgs?.pgn.trim().isNotEmpty == true
            ? boardArgs!.pgn
            : lastAppliedGameId.value == (boardArgs?.gameId ?? activeGameId)
            ? lastAppliedPgn.value
            : null;
    final broadcastVideoConfig = (
      activeTabId: activeTabId,
      scopeKey: broadcastPanelScopeKey,
      tourId: broadcastTourId,
      roundId: broadcastRoundId,
      gameId: railGameId,
      completed: videoCompleted,
      gamePgn: videoGamePgn,
      storageId: videoStorageId,
      active: isForegroundSurface,
      analysisLookup: analysisVideoLookup,
      collectionVideo: collectionVideo,
      localVideoKey: localVideoKey,
      localVideoPgn: videoKeyPgn,
      localVideosSendForReview: videoSendsForReview,
      canAttachVideo: canAttachVideo,
    );
    final sideVideoKey =
        broadcastPanelScopeKey.isNotEmpty
            ? broadcastPanelScopeKey
            : videoStorageId;
    Widget buildBroadcastVideo(
      double? maxPlayerHeight, {
      bool besideBoards = false,
      bool surfaceSelected = true,
      VoidCallback? onClose,
      ValueChanged<bool>? onAvailabilityChanged,
      ValueChanged<Size>? onLeastSize,
    }) => BroadcastVideoPanel(
      // Beside other boards one player serves them all.
      key: ValueKey<String>(
        besideBoards
            ? 'broadcast-video:screen:$sideVideoKey'
            : 'broadcast-video:${activeTabId ?? ''}:$broadcastPanelScopeKey',
      ),
      compactToolbar: besideBoards,
      tourId: broadcastTourId,
      gameId: railGameId,
      completed: videoCompleted,
      gamePgn: videoGamePgn,
      roundId: broadcastRoundId.isEmpty ? null : broadcastRoundId,
      tournamentStorageId: videoStorageId,
      active: isForegroundSurface,
      maxPlayerHeight: maxPlayerHeight,
      surfaceSelected: surfaceSelected,
      onClose: onClose,
      onAvailabilityChanged: onAvailabilityChanged,
      onLeastSize: onLeastSize,
      onAddVideo: besideBoards ? null : attachVideoAction,
      analysisLookup: analysisVideoLookup,
      collectionVideo: collectionVideo,
      localVideoKey: localVideoKey,
      localVideoPgn: videoKeyPgn,
      localVideosSendForReview: videoSendsForReview,
    );

    final sideVideo =
        // Also without an event: a game can have videos of its own.
        sharesScreen
            ? SideVideoSource(
              tabId: activeTabId,
              scopeKey: sideVideoKey,
              storageId: videoStorageId,
              config: broadcastVideoConfig,
              build:
                  ({
                    required maxPlayerHeight,
                    required shown,
                    required onClose,
                    required onAvailable,
                    required onLeastSize,
                  }) => buildBroadcastVideo(
                    maxPlayerHeight,
                    besideBoards: true,
                    surfaceSelected: shown,
                    onClose: onClose,
                    onAvailabilityChanged: onAvailable,
                    onLeastSize: onLeastSize,
                  ),
            )
            : null;
    useEffect(() {
      if (!sharesScreen) return null;
      final sources = ref.read(sideVideoSourceProvider.notifier);
      Future.microtask(() {
        if (!sources.mounted) return;
        // Behind another tab only the board whose stream is there reports:
        // that it left the screen. It must not displace another group's.
        if (!isForegroundTab && sources.state?.tabId != activeTabId) return;
        sources.state = sideVideo;
      });
      return null;
    }, [sharesScreen, isForegroundTab, sideVideo]);

    final boardSplitIndex = showGameRail ? 1 : 0;
    // 13" MacBooks (1280–1366 logical) and other small laptops can't
    // afford the games rail by default — it eats over a third of the
    // usable board width. Default to collapsed on first mount when the
    // window is below this threshold; persisted layout (via storageKey)
    // overrides this once the user has expressed a preference.
    //
    // Read without registering a MediaQuery dependency: the value is only
    // consulted on first mount, and a dependency rebuilt this whole pane
    // (and every hidden Board tab) on each window-resize frame.
    final screenWidth =
        context.getInheritedWidgetOfExactType<MediaQuery>()?.data.size.width ??
        double.infinity;
    const smallScreenWidthThreshold = 1400.0;
    final gameRailInitialCollapsed = screenWidth < smallScreenWidthThreshold;

    Future<void> toggleGameReport() async {
      if (!allowGameAnalysis) return;
      if (needsWebAccount &&
          (!await requestVisitorGate(context, VisitorGateAction.analyzeGame) ||
              !context.mounted)) {
        return;
      }
      if (kIsWeb &&
          !await showDesktopPremiumPaywall(
            context,
            accessContext: reportAccessContext,
            surface: 'board_game_report',
          )) {
        return;
      }
      if (!context.mounted ||
          currentReportRevealKey !=
              (
                reportActivation.value,
                gameReportFingerprint(chessGame.value),
              )) {
        return;
      }
      reportRevealState.value =
          reportRevealState.value.activate(currentReportRevealKey).toggle();
      reportRevealRevision.value++;
    }

    // Folded, the analysis panel follows only what still works in it, the Game
    // Report and Toby's arrows. A step through the moves leaves it alone.
    final tobyArrows = ref.watch(
      boardAnalysisPreferencesProvider.select(
        (prefs) =>
            prefs.arrows(
              ref.read(engineSettingsProviderNew).valueOrNull ??
                  const EngineSettings(),
            ) ==
            BoardAnalysisArrows.toby,
      ),
    );
    Widget keepWhileFolded(Widget panel) {
      if (!sharesScreen || tobyArrows) {
        foldedAnalysis.value = null;
        return panel;
      }
      final follows = (
        chessGame.value,
        boardArgs?.gameId,
        isForegroundSurface,
        gameReportVisible,
        reportLooking,
        reportRevealRevision.value,
        reportResetRevision.value,
      );
      final kept = foldedAnalysis.value;
      if (kept != null && kept.$1 == follows) return kept.$2;
      foldedAnalysis.value = (follows, panel);
      return panel;
    }

    final phoneLayout = compactWeb && !pictureInPictureMode;
    useEffect(
      () {
        if (!phoneLayout || !isForegroundTab || activeGameId == null) {
          return null;
        }
        // A swipe can open immediately from a summary with a PGN, before
        // there is a hydrated source game. Combined events have no rail key.
        final visitTourId =
            boardTourId.isNotEmpty
                ? boardTourId
                : boardArgs?.eventGamesKey?.tourId ??
                    _findSummaryById(
                      boardArgs?.eventGames ?? const [],
                      activeGameId,
                    )?.tourId;
        if (visitTourId == null || visitTourId.isEmpty) return null;
        var current = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (current && context.mounted) {
            ref
                .read(phoneRecentGamesProvider.notifier)
                .opened(visitTourId, activeGameId);
          }
        });
        return () => current = false;
      },
      [
        phoneLayout,
        isForegroundTab,
        boardTourId,
        activeGameId,
        boardArgs?.eventGamesKey,
        boardArgs?.eventGames,
      ],
    );
    // A watched side board is shown as a card beside the active board while its
    // slot stays offstage to follow live updates and keep unsaved analysis.
    // Skip building its full chrome while offstage: otherwise every added card
    // keeps a hidden games list, board and notation panel mounted (~6 MB each)
    // and every swap rebuilds them in the click frame.
    // That holds behind another page as well: leaving these boards for Home
    // must not build all of them at once.
    if (!compactWeb &&
        !isForegroundTab &&
        waitsAsCard &&
        !showsPanels &&
        !TickerMode.valuesOf(context).enabled) {
      return const SizedBox.shrink();
    }
    // A report belongs to the last move, even while replaying an earlier
    // position. Desktop keeps Like alongside the playback controls.
    final showReportFooter =
        allowGameAnalysis &&
        gameLoaded &&
        !isLiveGame &&
        (phoneLayout ||
            _resolveHeaderGameStatus(
              pgnResult: pgnHeaders.value['Result'] ?? '',
              sourceGameStatus:
                  boardArgs?.sourceGame?.gameStatus ?? railSummary?.status,
            ).isFinished);
    final notationFooter =
        !phoneLayout && !showReportFooter
            ? null
            : PhoneNotationFooterActions(
              children: [
                if (showReportFooter)
                  PhoneGameReportButton(
                    state: notationReportState,
                    selected: gameReportVisible,
                    desktop: !phoneLayout,
                    onTap: () => unawaited(toggleGameReport()),
                  ),
                if (phoneLayout &&
                    boardLikeAction != null &&
                    boardLikeGame != null)
                  DesktopBoardLikeButton(
                    key: ValueKey('phone-like:${boardLikeGame.likeId}'),
                    game: boardLikeGame,
                    phoneFooter: true,
                  ),
              ],
            );
    final phoneChrome =
        !phoneLayout
            ? null
            : PhoneGameChrome(
              title: phoneGameTitle(
                white:
                    pgnHeaders.value['White'] ??
                    boardArgs?.sourceGame?.whitePlayer.name ??
                    '',
                black:
                    pgnHeaders.value['Black'] ??
                    boardArgs?.sourceGame?.blackPlayer.name ??
                    '',
                fallback:
                    ref.watch(
                      desktopTabsProvider.select(
                        (state) => state.active?.title,
                      ),
                    ) ??
                    'Analysis board',
              ),
              onBack: () => goBackFromPhoneGame(ref),
              onCloseReport:
                  gameReportVisible
                      ? () => unawaited(toggleGameReport())
                      : null,
              onMore: openBoardContextMenu,
              eventInfo: EventInfoPopover(
                headers: pgnHeaders.value,
                openTrigger: eventInfoTrigger.value,
                onOpenOpening: openOpening,
              ),
              canGoBack: canBack,
              canGoForward: canForward,
              onPrevious: goPrevManually,
              onNext: () => unawaited(goNextManually()),
              onFirst: goFirstManually,
              onLast: goLastManually,
              hasUnseenLiveMove: hasUnseenMoves.value,
              onFlip: () => flipped.value = !flipped.value,
              engineOn:
                  !ref.watch(
                    boardAnalysisPreferencesProvider.select(
                      (prefs) => prefs.paused,
                    ),
                  ),
              onToggleEngine: () => unawaited(toggleEngineAction()),
              explorer: explorerLink,
              onAddVideo: attachVideoAction,
              onPreviousGame:
                  showGameRail ? () => navigateGameManually(-1) : null,
              onNextGame: showGameRail ? () => navigateGameManually(1) : null,
              // The game a swipe brings in beside the board: a still of its
              // listed position, never a live board, and no position at all
              // where opening it would ask for membership.
              peekGame:
                  !showGameRail
                      ? null
                      : (direction) {
                        final peek = peekActiveEventGame(
                          ref,
                          delta: direction,
                          liveOnly: pictureInPictureMode,
                        );
                        if (peek == null) return null;
                        final game = peek.game;
                        return PhoneGamePeek(
                          open:
                              () => navigateGameManually(
                                direction,
                                expectedGameId: game?.id,
                              ),
                          title:
                              game == null
                                  ? null
                                  : phoneGameTitle(
                                    white: game.whitePlayer,
                                    black: game.blackPlayer,
                                    fallback: 'Game',
                                  ),
                          subtitle:
                              game == null
                                  ? null
                                  : [
                                    if (game.roundLabel.isNotEmpty)
                                      game.roundLabel,
                                    if (game.boardNumber != null)
                                      'Board ${game.boardNumber}',
                                  ].join('  ·  '),
                          preview:
                              game == null
                                  ? null
                                  : Consumer(
                                    builder: (context, ref, _) {
                                      final settings =
                                          ref
                                              .watch(engineSettingsProviderNew)
                                              .valueOrNull ??
                                          const EngineSettings();
                                      final prefs = ref.watch(
                                        boardAnalysisPreferencesProvider,
                                      );
                                      return PhoneGamePeekPreview(
                                        game: game,
                                        access: watchPhoneGameAccess(
                                          ref,
                                          boardArgs,
                                          game,
                                        ),
                                        flipped: flipped.value,
                                        leftGauge:
                                            shouldShowDesktopBoardEvalBar(
                                              settings,
                                              prefs,
                                            ),
                                        rightGauge:
                                            shouldShowDesktopBoardTobyBar(
                                              settings,
                                              pgnHeaders.value['Variant'],
                                              prefs,
                                            ),
                                      );
                                    },
                                  ),
                        );
                      },
            );

    return Shortcuts(
      shortcuts: editableAwareShortcuts(shortcuts),
      child: Actions(
        actions: actions,
        child: Focus(
          focusNode: focusNode,
          autofocus: true,
          // Make sure focus comes back to the pane when the user clicks
          // empty space — chessground keeps its own focus while a piece
          // is selected, but everywhere else we want the shell-level
          // shortcuts to be live.
          canRequestFocus: true,
          child: _BoardPaneSplitView(
            shared:
                sharesScreen
                    ? (
                      railOpen: ref.watch(multiBoardRailOpenProvider),
                      onOpenRail:
                          () =>
                              ref
                                  .read(multiBoardRailOpenProvider.notifier)
                                  .state = true,
                    )
                    : null,
            compact: compactWeb && !pictureInPictureMode,
            phoneChrome: phoneChrome,
            gameId: railGameId,
            stackedFlag: boardPaneStacked,
            controller: mainSplitController,
            analysisToolbarWidth: analysisToolbarWidth,
            boardColumnFitWidth: boardColumnFitWidth,
            buildBroadcastVideo: buildBroadcastVideo,
            broadcastVideoConfig: broadcastVideoConfig,
            buildCompactBroadcastVideo:
                (selected, onClose, onAvailabilityChanged) =>
                    buildBroadcastVideo(
                      null,
                      surfaceSelected: selected,
                      onClose: onClose,
                      onAvailabilityChanged: onAvailabilityChanged,
                    ),
            compactWatchTrigger: compactVideoOpenTrigger,
            onCompactAddVideo: attachVideoAction,
            canDockBroadcastVideo: isBroadcastBoard && showGameRail,
            // Storage key flips between contextual and scratch modes so the
            // split view keeps independent persisted widths. Event and
            // database/library tabs both carry a left games rail; scratch
            // tabs do not. Focus mode deliberately uses NO storage key —
            // the maximise useEffect re-computes the layout from scratch
            // on every entry, and a persisted key was async-overriding
            // that maximise via `_restore()` after `setSize`.
            storageKey:
                boardFocusMode
                    ? null
                    : hasGameRail
                    ? 'board_pane.main.context.v2'
                    : 'board_pane.main.scratch',
            children: [
              // In-context games rail. Event tabs group by round; database
              // and library tabs use the source list that opened the board.
              if (showGameRail)
                boardGamesRailSplitChild(
                  games: gamesRail,
                  initialWeight: boardPaneContextInitialWeights[0],
                  initiallyCollapsed: gameRailInitialCollapsed,
                  hasDockedVideo: isBroadcastBoard,
                ),
              SplitChild(
                minSize: pictureInPictureMode ? 0 : 380,
                initialWeight:
                    pictureInPictureMode
                        ? 1
                        : boardFocusMode
                        ? _boardFocusBoardWeight
                        : showGameRail
                        ? boardPaneContextInitialWeights[1]
                        : 0.41,
                label: 'Board',
                collapsedIcon: Icons.grid_on_rounded,
                dismissible: false,
                child: BoardSurfaceLayout(
                  hugsBoard: sharesScreen,
                  compact: compactWeb && !pictureInPictureMode,
                  sideNavigation: !phoneLayout,
                  onSurroundSecondaryTap:
                      pictureInPictureMode ? null : toggleThreatModeAction,
                  board: ValueListenableBuilder<int>(
                    valueListenable: explorerPreviewLineStep,
                    builder: (context, previewStep, _) {
                      final view = boardViewAt(previewStep);
                      final boardPosition = view.position;
                      final boardFen = boardPosition.fen;
                      // Observe the board itself, including silent navigation
                      // and previews. Feed arrivals only queue a possible cue.
                      final frame = ++boardFrame.value;
                      if (liveSound.needsFrame(boardFen)) {
                        final move =
                            isAtMainlineTip &&
                                    identical(boardPosition, position)
                                ? path.lastOrNull
                                : null;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (!context.mounted ||
                              boardFrame.value != frame ||
                              !liveSound.displayed(boardFen) ||
                              move == null ||
                              !isForegroundSurface ||
                              !_shouldPlaySounds(ref, activeTabId)) {
                            return;
                          }
                          AudioPlayerService.instance.playSfxForSan(move.san);
                        });
                      }
                      return _BoardArea(
                        tabId: activeTabId ?? 'board-default',
                        boardRenderKey: boardRenderKey,
                        shareCaptureKey: boardShareCaptureKey,
                        fen: boardFen,
                        analysisFen: view.evalTarget.fen,
                        tobyPanel: tobyPanel,
                        tobyTarget: tobyTargetAt(previewStep),
                        tobyResult: tobyResultAt(previewStep),
                        tobyPositionKey: position.fen,
                        threatMode: view.evalTarget.isThreatProbe,
                        flipped: flipped.value,
                        sideToMove: boardPosition.turn,
                        playerSide: boardPlayerSide,
                        validMoves: validMovesFor(boardPosition),
                        isCheck: boardPosition.isCheck,
                        lastMove: view.lastMove,
                        onMove: onMove,
                        promotionMove: promotionMove.value,
                        onPromotionSelection: onPromotionSelection,
                        pgnHeaders: pgnHeaders.value,
                        pgnShapes:
                            showBoardMoveDecorations
                                ? pgnShapes
                                : const <cg.Shape>[],
                        onGraphicCommentaryChanged:
                            showBoardMoveDecorations
                                ? (shapes, before) => setMoveGraphicCommentary(
                                  pointer.value,
                                  notationRawPgnMode
                                      ? rawPgnDrawings.value.merge(
                                        move:
                                            '${chessGame.value.gameId}:'
                                            '${pointer.value.join('.')}',
                                        stored: storedPgnShapes,
                                        shapes: shapes,
                                        before: before,
                                      )
                                      : shapes,
                                )
                                : null,
                        whiteClock: whiteClockRaw,
                        blackClock: blackClockRaw,
                        boardAnnotation:
                            showBoardMoveDecorations ? boardAnnotation : null,
                        boardAnnotationGlyph:
                            showBoardMoveDecorations
                                ? boardAnnotationGlyph
                                : null,
                        boardAnnotationSquare:
                            showBoardMoveDecorations
                                ? boardAnnotationSquare
                                : null,
                        gameEnding:
                            showBoardMoveDecorations ? gameEnding : null,
                        showFinishedResult: showFinishedResult,
                        onWheelStep: stepNotationHorizontally,
                        onPresentationJump:
                            (direction) => invokeBoardAction(
                              direction < 0
                                  ? BoardActionKey.firstMove
                                  : BoardActionKey.lastMove,
                            ),
                        onPresentationFlip:
                            () => invokeBoardAction(BoardActionKey.flipBoard),
                        onPresentationPlayPause: toggleAutoReplayAction,
                        isLiveAtTip: isLiveAtTip,
                        isOnScreen: isOnScreen,
                        activeGameId: activeGameId,
                        boardArgs: boardArgs,
                        sourceGame: boardArgs?.sourceGame,
                        viewSource:
                            boardArgs?.viewSource ?? ChessboardView.tour,
                        focusMode: boardFocusMode,
                        pictureInPicture: pictureInPictureMode,
                        pictureInPictureControl: pictureInPictureControl,
                        compact: compactWeb && !pictureInPictureMode,
                        onPreviousGame: navigatePreviousGameManually,
                        onRestoreMainWindow:
                            () => unawaited(
                              restoreMainWindowFromPictureInPictureAction(),
                            ),
                        onDismissPictureInPicture:
                            () => unawaited(dismissPictureInPictureAction()),
                        onNextGame: navigateNextGameManually,

                        // Beside other boards the board takes all its room.
                        resizable: !sharesScreen,
                        boardSizePreference:
                            sharesScreen
                                ? const AlwaysStoppedAnimation<double?>(null)
                                : boardSizePreference,
                        onBoardSizeChanged: (size) {
                          setBoardSizePreference(size);
                          final settings =
                              ref.read(engineSettingsProviderNew).valueOrNull ??
                              const EngineSettings();
                          final prefs = ref.read(
                            boardAnalysisPreferencesProvider,
                          );
                          final evalBarReservation =
                              shouldShowDesktopBoardEvalBar(settings, prefs)
                                  ? _BoardArea.evalBarReservation
                                  : 0.0;
                          final tobyBarReservation =
                              shouldShowDesktopBoardTobyBar(
                                    settings,
                                    pgnHeaders.value['Variant'],
                                    prefs,
                                  )
                                  ? _BoardArea.tobyBarReservation
                                  : 0.0;
                          final targetColumnSize =
                              size +
                              evalBarReservation +
                              tobyBarReservation +
                              48;
                          // Stacked, the split runs top to bottom and
                          // has no games rail: index and size both
                          // describe a column that is not there.
                          if (boardPaneStacked.value) return;
                          mainSplitController.setSize(
                            boardSplitIndex,
                            targetColumnSize,
                          );
                        },
                        onBoardSizeReset: () {
                          setBoardSizePreference(null);
                        },
                        onBoardSizeChangeEnd: () {
                          persistBoardSizePreference();
                        },
                        suppressEngineAnalysis: !runLiveBoardAnalysis,
                        onColumnFitWidthChanged: publishBoardColumnFitWidth,
                        onToggleThreatMode:
                            pictureInPictureMode
                                ? null
                                : toggleThreatModeAction,
                      );
                    },
                  ),
                  // The phone layout's bottom bar holds the move arrows.
                  navigation:
                      sharesScreen
                          ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ValueListenableBuilder<int>(
                                valueListenable: explorerPreviewLineStep,
                                builder:
                                    (
                                      context,
                                      previewStep,
                                      _,
                                    ) => MultiBoardStrip(
                                      game: chessGame.value,
                                      pointer: pointer.value,
                                      onJump: chooseMove,
                                      fen:
                                          boardViewAt(
                                            previewStep,
                                          ).evalTarget.fen,
                                      mainlineOnly: notationRawPgnMode,
                                      engineAllowed: runLiveBoardAnalysis,
                                      onFirst: canBack ? goFirstManually : null,
                                      onPrevious:
                                          canBack ? goPrevManually : null,
                                      onNext:
                                          canStepForward
                                              ? () =>
                                                  unawaited(goNextManually())
                                              : null,
                                      onLast:
                                          canForward ? goLastManually : null,
                                      onFlip:
                                          () => flipped.value = !flipped.value,
                                      hasUnseenLiveMove: hasUnseenMoves.value,
                                      onPlayPause: toggleAutoReplayAction,
                                      isPlaying: autoReplay.value,
                                      more:
                                          (width) => _BoardMoreActionsButton(
                                            onPressed: openBoardContextMenu,
                                            largeWidth: width,
                                          ),
                                    ),
                              ),
                              ChessconnectSlot(owner: chessconnectOwner),
                            ],
                          )
                          : !phoneLayout &&
                              !boardFocusMode &&
                              showMoveNavigation
                          ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              MoveNavigationBar(
                                compact: compactWeb,
                                canGoBack: canBack,
                                canGoForward: canForward,
                                canStepForward: canStepForward,
                                onFirst: goFirstManually,
                                onPrevious: goPrevManually,
                                onNext: () => unawaited(goNextManually()),
                                onLast: goLastManually,
                                onPlayPause: toggleAutoReplayAction,
                                onPreviousGame: navigatePreviousGameManually,
                                onNextGame: navigateNextGameManually,
                                isPlaying: autoReplay.value,
                                onFlipBoard:
                                    () => flipped.value = !flipped.value,
                                moveLabel: _moveLabel(history, cursor),
                                hasUnseenLiveMove: hasUnseenMoves.value,
                                firstMoveShortcutLabel: shortcutLabelFor(
                                  BoardActionKey.firstMove,
                                ),
                                previousMoveShortcutLabel: shortcutLabelFor(
                                  BoardActionKey.prevMove,
                                ),
                                nextMoveShortcutLabel: shortcutLabelFor(
                                  BoardActionKey.nextMove,
                                ),
                                lastMoveShortcutLabel: shortcutLabelFor(
                                  BoardActionKey.lastMove,
                                ),
                                autoReplayShortcutLabel: shortcutLabelFor(
                                  BoardActionKey.autoReplay,
                                ),
                                flipBoardShortcutLabel: shortcutLabelFor(
                                  BoardActionKey.flipBoard,
                                ),
                                previousGameShortcutLabel: shortcutLabelFor(
                                  BoardActionKey.prevGame,
                                ),
                                nextGameShortcutLabel: shortcutLabelFor(
                                  BoardActionKey.nextGame,
                                ),
                              ),
                              ChessconnectSlot(owner: chessconnectOwner),
                            ],
                          )
                          // Always mounted: it takes no room until this board
                          // owns a connected Chessconnect, and the web
                          // picture-in-picture board may be that owner.
                          : ChessconnectSlot(owner: chessconnectOwner),
                ),
              ),
              if (!pictureInPictureMode)
                SplitChild(
                  // Wide enough for the engine header's controls and its
                  // Stockfish / Toby Predicts tabs, whole and at least
                  // nearly full size.
                  minSize: math.max(
                    280,
                    EnginePanel.headerMinWidth(
                      context,
                      trailing: true,
                      pictureInPicture: offersPictureInPicture,
                    ),
                  ),
                  initialWeight:
                      boardFocusMode
                          ? _boardFocusRightPaneWeight
                          : showGameRail
                          ? boardPaneContextInitialWeights[2]
                          : 0.30,
                  label: 'Analysis',
                  collapsedIcon: Icons.analytics_outlined,
                  child: keepWhileFolded(
                    KeyedSubtree(
                      key: rightRailAnalysisKey,
                      child: Column(
                        children: [
                          const BroadcastVideoDockSlot(inGamesRail: false),
                          Expanded(
                            // Notation is the pass-through child: an autoplay step
                            // rebuilds the explorer, games table and engine panel,
                            // which follow the previewed position, but reuses the
                            // notation ladder as-is.
                            child: ValueListenableBuilder<int>(
                              valueListenable: explorerPreviewLineStep,
                              child: NotationExportScope(
                                allowPgnCopy: allowGameCopy,
                                copyLevel: gameCopyLevel,
                                child: buildNotationLadder(
                                  scrollController: notationScrollController,
                                  activePointer: pointer.value,
                                  onJump: chooseMove,
                                  layoutModeController:
                                      notationLayoutController,
                                  footer: notationFooter,
                                ),
                              ),
                              builder: (context, previewStep, notationChild) {
                                final view = boardViewAt(previewStep);
                                final activeEvalTarget = view.evalTarget;
                                final boardPosition = view.position;
                                final prefs = ref.watch(
                                  boardAnalysisPreferencesProvider,
                                );
                                final showToby =
                                    prefs.tobyAnalysis &&
                                    tobyReadsVariant(
                                      pgnHeaders.value['Variant'],
                                    );
                                final tobyTarget = tobyTargetAt(previewStep);
                                final toby = WhatTobyThinks(
                                  target: tobyTarget,
                                  controller: tobyPanel,
                                  compactPredictions: true,
                                  onPlayUci: playUci,
                                  // Toby's Book classification keeps its own
                                  // access-checked opening-tree lookup.
                                  bookAccess: desktopExplorerAccessContext(
                                    GamebaseExplorerState(
                                      currentFen: position.fen,
                                      game: chessGame.value,
                                      movePointer: pointer.value,
                                    ),
                                  ),
                                );
                                return NotationOpeningPanel(
                                  tabId: activeTabId,
                                  phoneLayout: phoneLayout,
                                  explorerLink: explorerLink,
                                  // Folded, the Explorer asks nothing.
                                  inFront: isForegroundTab && !sharesScreen,
                                  explorerOpenByDefault:
                                      boardExplorerScope == null &&
                                      !boardFocusMode &&
                                      !boardPaneStacked.value &&
                                      MediaQuery.sizeOf(context).width >= 1000,
                                  explorerDefaultVisible:
                                      explorerDefaultVisible,
                                  explorerScope: boardExplorerScope,
                                  localOpeningTreeIndex:
                                      boardArgs?.localOpeningTreeIndex,
                                  localOpeningTreeTitle:
                                      boardArgs?.localOpeningTreeTitle ?? '',
                                  enableLocalOpeningTreePicker:
                                      boardArgs?.enableLocalOpeningTreePicker ??
                                      false,
                                  hideLocalOpeningTreePicker:
                                      boardArgs?.hideLocalOpeningTreePicker ??
                                      false,
                                  notationChild: notationChild!,
                                  currentFen: position.fen,
                                  startingFen: chessGame.value.startingFen,
                                  lineUcis: lineUcis,
                                  previewLineStep: previewStep,
                                  previewLineAutoplay:
                                      explorerPreviewLineAutoplay.value,
                                  positionAutoplaying: autoReplay.value,
                                  onPlayUciMove:
                                      (uci) =>
                                          playUci(uci, requestPaneFocus: false),
                                  onPlayEngineMove: playTopEngineMoveAction,
                                  onPlayUciLine: playUciLine,
                                  onPreviewUciMove: (uci) {
                                    explorerPreviewLine.value =
                                        const <String>[];
                                    explorerPreviewLineStep.value = 0;
                                    explorerPreviewLineAutoplay.value = true;
                                    explorerPreviewSoundKey.value = null;
                                    explorerPreviewUci.value = uci;
                                  },
                                  onPreviewUciLine: (
                                    ucis, {
                                    autoplay = true,
                                    step,
                                  }) {
                                    final nextLine = List<String>.unmodifiable(
                                      ucis
                                          .map(
                                            (uci) => uci.trim().toLowerCase(),
                                          )
                                          .where((uci) => uci.isNotEmpty),
                                    );
                                    final nextStep =
                                        (step ?? 0)
                                            .clamp(
                                              0,
                                              ucis.isEmpty
                                                  ? 0
                                                  : ucis.length - 1,
                                            )
                                            .toInt();
                                    // Arrowing across the moves of the game row already
                                    // previewed only moves the step, so it stays off the
                                    // pane-wide rebuild path like autoplay does.
                                    if (!autoplay &&
                                        !explorerPreviewLineAutoplay.value &&
                                        explorerPreviewUci.value == null &&
                                        nextLine.isNotEmpty &&
                                        nextStep !=
                                            explorerPreviewLineStep.value &&
                                        listEquals(
                                          explorerPreviewLine.value,
                                          nextLine,
                                        )) {
                                      explorerPreviewSoundKey.value = null;
                                      explorerPreviewLineStep.value = nextStep;
                                      return;
                                    }
                                    explorerPreviewUci.value = null;
                                    explorerPreviewLineStep.value = nextStep;
                                    explorerPreviewLineAutoplay.value =
                                        autoplay;
                                    explorerPreviewSoundKey.value = null;
                                    explorerPreviewLine.value = nextLine;
                                  },
                                  onClearPreviewUciMove: () {
                                    explorerPreviewUci.value = null;
                                    explorerPreviewLine.value =
                                        const <String>[];
                                    explorerPreviewLineStep.value = 0;
                                    explorerPreviewLineAutoplay.value = true;
                                    explorerPreviewSoundKey.value = null;
                                  },
                                  onNotationVertical: goNotationLine,
                                  onNotationStep: stepNotationHorizontally,
                                  onNotationJumpToHead: goFirst,
                                  onNotationJumpToTip: goLast,
                                  canGoBack: canBack,
                                  canGoForward: canForward,
                                  canStepForward: canStepForward,
                                  onFirstMove: goFirstManually,
                                  onPreviousMove: goPrevManually,
                                  onNextMove: () => unawaited(goNextManually()),
                                  onLastMove: goLastManually,
                                  onReturnLive:
                                      isLiveGame &&
                                              !isAtMainlineTip &&
                                              mainlineLen > 0
                                          ? returnToLive
                                          : null,
                                  onPlayPause: toggleAutoReplayAction,
                                  autoReplayShortcutLabel: shortcutLabelFor(
                                    BoardActionKey.autoReplay,
                                  ),
                                  hasUnseenLiveMove: hasUnseenMoves.value,
                                  onPreviousGame: navigatePreviousGameManually,
                                  onNextGame: navigateNextGameManually,
                                  openExplorerShortcutLabel: shortcutLabelFor(
                                    BoardActionKey.openExplorer,
                                  ),
                                  firstMoveShortcutLabel: shortcutLabelFor(
                                    BoardActionKey.firstMove,
                                  ),
                                  previousMoveShortcutLabel: shortcutLabelFor(
                                    BoardActionKey.prevMove,
                                  ),
                                  nextMoveShortcutLabel: shortcutLabelFor(
                                    BoardActionKey.nextMove,
                                  ),
                                  lastMoveShortcutLabel: shortcutLabelFor(
                                    BoardActionKey.lastMove,
                                  ),
                                  previousGameShortcutLabel: shortcutLabelFor(
                                    BoardActionKey.prevGame,
                                  ),
                                  nextGameShortcutLabel: shortcutLabelFor(
                                    BoardActionKey.nextGame,
                                  ),
                                  reportSelected: gameReportVisible,
                                  reportEnabled: true,
                                  showReport: allowGameAnalysis,
                                  onToggleReport: toggleGameReport,
                                  leadingActions: boardLikeAction,
                                  secondaryActions: boardSecondaryActions,
                                  trailingActions: boardActions,
                                  onFullToolbarWidthChanged:
                                      publishAnalysisToolbarWidth,
                                  showEngine:
                                      !prefs.paused &&
                                      (prefs.stockfishAnalysis || showToby),
                                  onRestoreEngine:
                                      () => ref
                                          .read(
                                            boardAnalysisPreferencesProvider
                                                .notifier,
                                          )
                                          .setStockfishAnalysis(true),
                                  enginePanel: EnginePanel(
                                    // Folded, the line under the board has the
                                    // engine to itself.
                                    fen:
                                        sharesScreen
                                            ? ''
                                            : activeEvalTarget.fen,
                                    sideToMove:
                                        activeEvalTarget.isThreatProbe
                                            ? (boardPosition.turn == Side.white
                                                ? 'b'
                                                : 'w')
                                            : (boardPosition.turn == Side.white
                                                ? 'w'
                                                : 'b'),
                                    onPlayUci:
                                        activeEvalTarget.canPlayPv
                                            ? playUci
                                            : null,
                                    pvPlayOwner: (activeTabId, chessGame.value),
                                    game: chessGame.value,
                                    headers: pgnHeaders.value,
                                    // The same facts the board's Toby reading
                                    // sends, so the Game Report's Toby rating
                                    // reads the game as the Toby bar does.
                                    tobyFacts: (
                                      whiteRating: _tobyRating(
                                        boardArgs
                                            ?.sourceGame
                                            ?.whitePlayer
                                            .rating,
                                        pgnHeaders.value['WhiteElo'],
                                      ),
                                      blackRating: _tobyRating(
                                        boardArgs
                                            ?.sourceGame
                                            ?.blackPlayer
                                            .rating,
                                        pgnHeaders.value['BlackElo'],
                                      ),
                                      category:
                                          boardArgs?.sourceGame?.timeControl,
                                    ),
                                    activePly:
                                        pointer.value.length == 1
                                            ? pointer.value.first + 1
                                            : cursor,
                                    onJumpToPly: (ply) {
                                      jumpToPointer(
                                        ply <= 0
                                            ? const <int>[]
                                            : <int>[ply - 1],
                                      );
                                    },
                                    onReportChanged: (report) {
                                      gameReport.value = report;
                                    },
                                    reportResetRevision:
                                        reportResetRevision.value,
                                    reportRevealRevision:
                                        reportRevealRevision.value,
                                    onReportRunningChanged: (running) {
                                      if (!context.mounted) return;
                                      if (reportRunning.value != running) {
                                        reportRunning.value = running;
                                      }
                                    },
                                    reportVisible: gameReportVisible,
                                    reportLooking: reportLooking,
                                    onReportAccountChanged: () {
                                      if (!context.mounted) return;
                                      reportRevealState.value =
                                          reportRevealState.value.lookAgain();
                                      reportRevealRevision.value++;
                                    },
                                    onReportUnanswered: () {
                                      if (!context.mounted ||
                                          !reportRevealState.value.isVisibleFor(
                                            currentReportRevealKey,
                                          )) {
                                        return;
                                      }
                                      reportRevealState.value =
                                          reportRevealState.value.close();
                                      reportRevealRevision.value++;
                                    },
                                    reportStateSink: notationReportState,
                                    reportDatabaseGameId:
                                        boardReportDatabaseGameId(boardArgs),
                                    // A press on another tab may become a pull
                                    // that brings this board straight back: a
                                    // running report waits for its end.
                                    isForegroundTab:
                                        isForegroundSurface ||
                                        (reportRunning.value &&
                                            showsPanels &&
                                            isOnScreenSurface),
                                    autoAnalysisAllowed:
                                        allowGameAnalysis &&
                                        isForegroundSurface,
                                    onPictureInPicture:
                                        pictureInPictureControl?.onPress,
                                    pictureInPictureSelected:
                                        currentGameIsInPictureInPicture,
                                    // A phone has the menu in its app bar and
                                    // the engine switch in its bottom bar;
                                    // the settings are in the board menu.
                                    headerTrailing:
                                        phoneLayout
                                            ? null
                                            : _BoardMoreActionsButton(
                                              onPressed: openBoardContextMenu,
                                            ),
                                    showSettings: !phoneLayout,
                                    phoneLayout: phoneLayout,
                                    toby:
                                        showToby && !sharesScreen ? toby : null,
                                    tobyHeaderLabel: TobyHeaderLabel(
                                      target: tobyTarget,
                                      controller: tobyPanel,
                                    ),
                                    tobyArrowsOnly:
                                        (!showToby || sharesScreen) &&
                                                tobyReadsVariant(
                                                  pgnHeaders.value['Variant'],
                                                )
                                            ? toby
                                            : null,
                                    tobyTabSelected: tobyTab,
                                    unifiedAnalysis: true,
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Local subclass that exposes [ChessGameNavigator]'s `@protected`
/// `state` getter so the BoardPane build can drive the navigator's
/// mutation methods (`makeOrGoToMove`, `promoteVariationToMainline`,
/// `deleteVariationAtPointer`, `deleteContinuationAfterPointer`) and
/// pull the resulting `(game, pointer)` back into the pane's hooks.
/// Mobile would use the matching Riverpod provider instead — we don't
/// need a Riverpod instance because BoardPane already owns its own
/// `chessGame` / `pointer` `useState` hooks; the navigator here is a
/// one-shot mutator scoped to a single user gesture.
class _LocalChessGameNavigator extends ChessGameNavigator {
  _LocalChessGameNavigator(super.game);
  ChessGameNavigatorState get currentState => state;
}

ChessMovePointer? _activeVariationHead(ChessMovePointer pointer) {
  if (pointer.length < 3) return null;
  for (var i = pointer.length - 2; i >= 1; i--) {
    if (i.isOdd) {
      return <int>[...pointer.sublist(0, i + 1), 0];
    }
  }
  return null;
}

ChessMovePointer? _activeVariationParent(ChessMovePointer pointer) {
  final head = _activeVariationHead(pointer);
  if (head == null) return null;
  final variationIndexPosition = head.length - 2;
  return List<int>.unmodifiable(head.sublist(0, variationIndexPosition));
}

bool _gameHasCommentsOrNags(ChessGame game) {
  bool walk(ChessLine line) {
    for (final move in line) {
      if ((move.comments?.isNotEmpty ?? false) ||
          (move.nags?.isNotEmpty ?? false)) {
        return true;
      }
      final variations = move.variations;
      if (variations != null) {
        for (final variation in variations) {
          if (walk(variation)) return true;
        }
      }
    }
    return false;
  }

  return walk(game.mainline);
}

ChessLine _stripVariationsCommentsAndNags(ChessLine line) {
  return [
    for (final move in line)
      move.copyWith(
        comments: const <String>[],
        nags: const <int>[],
        variations: null,
        overrideVariations: true,
      ),
  ];
}

ChessLine _stripCommentsAndNags(ChessLine line) {
  return [
    for (final move in line)
      move.copyWith(
        comments: const <String>[],
        startingComments: const <String>[],
        nags: const <int>[],
        variations: move.variations
            ?.map(_stripCommentsAndNags)
            .toList(growable: false),
        overrideVariations: true,
      ),
  ];
}

/// Shallow set equality for `Set<cg.Shape>`. The chessground shape types
/// (Arrow / Circle) implement value equality, so a default `==` on the
/// containing set works — this helper just keeps the call sites readable.
/// Whether a NAG code is a move-quality glyph (`!`, `?`, `!!`, `??`, `!?`,
/// `?!`, `□`). Mirrors `UserMoveNagsNotifier._isQualityNag`'s range so the
/// board-pane merge logic doesn't accidentally suppress a PGN `±` (eval)
/// or `⟳` (observation) NAG just because the user added a quality glyph.
bool _isQualityNag(int nag) =>
    (nag >= 1 && nag <= 7) || isChesseverClassificationNag(nag);

/// Classic-glyph export merge (mobile-identical). Re-exported for existing
/// call sites and tests; implementation lives in [chessever_annotation.dart].
@visibleForTesting
ChessGame mergeGameReportAnnotationsForGif(
  ChessGame game,
  List<GameReportMove> reportMoves,
) => mergeGameReportAnnotationsForExport(game, reportMoves);

/// Existing call sites and tests; implementation lives in
/// [board_report_output.dart] so the unsaved-analysis guard can share it.
@visibleForTesting
ChessGame mergeUserMainlineNagsForGif(
  ChessGame game,
  Map<int, List<int>> userNags,
) => mergeUserMainlineNags(game, userNags);

/// Applies generated report classifications without discarding incoming
/// Lichess commentary attached to the same move.
///
/// The report owns the move-quality type and icon, while comments from either
/// source remain additive annotation data.
@visibleForTesting
Map<int, LichessMoveAnnotation> mergeBoardGeneratedMoveAnnotations({
  required Map<int, LichessMoveAnnotation> fetched,
  required Map<int, LichessMoveAnnotation> pgn,
  required Map<int, LichessMoveAnnotation> report,
  required Set<int> reportAnalyzedPlies,
  required Map<int, BoardGeneratedMoveEdit> edits,
}) {
  final source = <int, LichessMoveAnnotation>{...fetched};
  for (final entry in fetched.entries) {
    if (edits[entry.key]?.textOverridden != true) continue;
    // The replacement already travels as ordinary PGN prose. Only the fetched
    // text is removed here; its classification remains available to the merge.
    source[entry.key] = LichessMoveAnnotation(
      type: entry.value.type,
      comment: '',
    );
  }
  final merged = {
    ...mergeReportMoveAnnotations(
      lichessAnnotations: mergeReportMoveAnnotations(
        lichessAnnotations: source,
        reportAnnotations: pgn,
      ),
      reportAnnotations: report,
      reportAnalyzedPlies: reportAnalyzedPlies,
    ),
  };
  for (final entry in edits.entries) {
    if (!entry.value.qualityCleared) continue;
    final annotation = merged[entry.key];
    // A neutral assessment suppresses generated quality but retains its text;
    // the existing user-NAG override still wins over a neutral assessment.
    merged[entry.key] = LichessMoveAnnotation(
      type: annotation?.type ?? LichessMoveAnnotationType.forced,
      comment: annotation?.comment ?? '',
      reportOwnsMoveQuality: true,
    );
  }
  return merged;
}

@visibleForTesting
ChessGame removeClearedGeneratedQualityFromOutput(ChessGame game) {
  final cleared = boardGeneratedMoveEdits(game).entries
      .where((entry) => entry.value.qualityCleared)
      .map((entry) => entry.key);
  List<ChessMove>? line;
  for (final ply in cleared) {
    final move = game.mainline[ply];
    if (move.nags?.contains(kChesseverUserQualityOverrideNag) == true) continue;
    final next = clearImportedMoveQualityAnnotation(move);
    if (identical(move, next)) continue;
    (line ??= game.mainline.toList())[ply] = next;
  }
  return line == null
      ? game
      : withoutChesseverReportStamp(game.copyWith(mainline: line));
}

@visibleForTesting
Map<int, LichessMoveAnnotation> mergeReportMoveAnnotations({
  required Map<int, LichessMoveAnnotation> lichessAnnotations,
  required Map<int, LichessMoveAnnotation> reportAnnotations,
  Set<int> reportAnalyzedPlies = const <int>{},
}) {
  final merged = <int, LichessMoveAnnotation>{...lichessAnnotations};
  for (final entry in reportAnnotations.entries) {
    final incoming = merged[entry.key];
    final report = entry.value;
    final comments = <String>[];
    for (final comment in <String>[incoming?.comment ?? '', report.comment]) {
      final value = comment.trim();
      if (value.isNotEmpty && !comments.contains(value)) comments.add(value);
    }
    merged[entry.key] = LichessMoveAnnotation(
      type: report.type,
      comment: comments.join('\n'),
      useClassificationIcon: report.useClassificationIcon,
      reportOwnsMoveQuality: true,
    );
  }
  for (final ply in reportAnalyzedPlies) {
    if (reportAnnotations.containsKey(ply)) continue;
    final incoming = merged[ply];
    merged[ply] = LichessMoveAnnotation(
      // Neutral report plies deliberately carry no classification icon or
      // NAG. Keep an incoming type only as inert metadata so its commentary
      // survives; [reportOwnsMoveQuality] prevents that stale type from being
      // rendered as a quality judgment.
      type: incoming?.type ?? LichessMoveAnnotationType.forced,
      comment: incoming?.comment ?? '',
      reportOwnsMoveQuality: true,
    );
  }
  return Map<int, LichessMoveAnnotation>.unmodifiable(merged);
}

@visibleForTesting
({LichessMoveAnnotation? annotation, NagDisplay? glyph})
resolveBoardMoveAssessment({
  required bool isOnMainline,
  required Iterable<int> userNags,
  required Iterable<int> pgnNags,
  required LichessMoveAnnotation? moveAnnotation,
}) {
  final user = userNags.toList(growable: false);
  final userHasQuality = user.any(_isQualityNag);
  final pgn = pgnNags.toList(growable: false);
  final pgnHasUserQualityOverride =
      pgn.contains(kChesseverUserQualityOverrideNag) && pgn.any(_isQualityNag);
  // Generated analysis supersedes source quality marks, but a later explicit
  // user assessment is authoritative until the user clears it.
  final reportOwnsMoveQuality =
      !userHasQuality &&
      !pgnHasUserQualityOverride &&
      (moveAnnotation?.reportOwnsMoveQuality == true ||
          moveAnnotation?.useClassificationIcon == true);
  if (isOnMainline &&
      reportOwnsMoveQuality &&
      moveAnnotation?.useClassificationIcon == true) {
    return (annotation: moveAnnotation, glyph: null);
  }

  // User NAGs win over PGN NAGs of the same quality slot; otherwise both
  // contribute (for example user `!` plus PGN `±`).
  final visibleUserNags = user
      .where((nag) => !reportOwnsMoveQuality || !_isQualityNag(nag))
      .toList(growable: false);
  final mergedNags = <int>[
    ...visibleUserNags,
    ...pgn.where(
      (nag) =>
          nag != kChesseverUserQualityOverrideNag &&
          (!reportOwnsMoveQuality || !_isQualityNag(nag)) &&
          !visibleUserNags.contains(nag) &&
          !(_isQualityNag(nag) && userHasQuality),
    ),
  ];
  if (mergedNags.isNotEmpty) {
    final classificationNag = mergedNags.cast<int?>().firstWhere(
      (nag) => nag != null && isChesseverClassificationNag(nag),
      orElse: () => null,
    );
    final primary =
        classificationNag ?? primaryBoardNag(mergedNags) ?? mergedNags.first;
    final mapped = _mapNagToAnnotationType(primary);
    if (mapped != null) {
      return (
        annotation: LichessMoveAnnotation(type: mapped, comment: ''),
        glyph: null,
      );
    }
    return (annotation: null, glyph: getNagDisplay(primary));
  }
  return (
    annotation: isOnMainline && !reportOwnsMoveQuality ? moveAnnotation : null,
    glyph: null,
  );
}

bool _setsEqual(Set<cg.Shape> a, Set<cg.Shape> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final s in a) {
    if (!b.contains(s)) return false;
  }
  return true;
}

/// Value equality for per-half-move NAG maps. Used by the undo stack to
/// detect when a restore would be a no-op and skip the bookkeeping.
bool _nagMapsEqual(Map<int, List<int>> a, Map<int, List<int>> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    final other = b[entry.key];
    if (other == null) return false;
    final l = entry.value;
    if (l.length != other.length) return false;
    for (var i = 0; i < l.length; i++) {
      if (l[i] != other[i]) return false;
    }
  }
  return true;
}

/// Deep-copy a NAG map so the undo stack holds a stable snapshot the
/// caller can't mutate after-the-fact.
Map<int, List<int>> _cloneNagMap(Map<int, List<int>> source) {
  return Map<int, List<int>>.unmodifiable({
    for (final entry in source.entries)
      entry.key: List<int>.unmodifiable(entry.value),
  });
}

/// Empty seed used both for the very first build of a Board pane (no
/// PGN loaded yet) and for the activeGameId-reset flow. Has the
/// standard chess starting FEN and an empty mainline so the user can
/// immediately drag a piece to play; metadata enables mainline
/// extension by default since freeplay is "extend, don't branch".
final _emptyChessGame = ChessGame(
  gameId: '',
  startingFen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
  metadata: const <String, dynamic>{
    ChessGame.metadataAllowMainlineExtensionKey: true,
    ChessGame.metadataIsLiveKey: false,
  },
  mainline: const <ChessMove>[],
);

LibraryUpdateTarget? _libraryUpdateTargetForBoardArgs({
  required BuildContext context,
  required WidgetRef ref,
  required String? tabId,
  required BoardTabGameArgs? boardArgs,
  required BoardTabLibrarySaveOrigin? attachedOrigin,
  required ChessGame game,
  required bool Function() isCurrentActivation,
}) {
  final origin = resolveBoardTabLibrarySaveOrigin(
    sourceOrigin: boardArgs?.librarySaveOrigin,
    attachedOrigin: attachedOrigin,
  );
  if (origin == null) return null;
  switch (origin.kind) {
    case BoardTabLibrarySaveOriginKind.cloudSavedAnalysis:
      final analysisId = origin.analysisId?.trim();
      if (analysisId == null || analysisId.isEmpty) return null;
      return LibraryUpdateTarget(
        title:
            origin.title.trim().isEmpty
                ? _libraryGameTitle(game)
                : origin.title,
        subtitle: 'Cloud library',
        onUpdate: (updatedGame) async {
          if (!isCurrentActivation()) {
            throw StateError('The active Board game changed.');
          }
          final repo = ref.read(libraryRepositoryProvider);
          final existing = await repo.getSavedAnalysis(analysisId);
          if (!isCurrentActivation()) {
            throw StateError('The active Board game changed.');
          }
          if (existing == null) {
            throw StateError('Original cloud library game was not found.');
          }
          await repo.updateSavedAnalysis(
            existing.copyWith(
              title: _libraryGameTitle(updatedGame),
              chessGame: updatedGame,
              updatedAt: DateTime.now(),
            ),
          );
          // The durable update succeeded. UI refresh must not turn it into a
          // failed save if the owning Board was disposed while awaiting it.
          if (context.mounted) {
            ref.invalidate(libraryFoldersStreamProvider);
            ref.invalidate(subscribedBooksProvider);
            notifyCloudLibraryChanged(ref);
          }
        },
      );
    case BoardTabLibrarySaveOriginKind.localPgnFile:
      final sourcePath = origin.sourcePath?.trim();
      final sourceIndex = origin.sourceIndex;
      final sourceFileGameCount = origin.sourceFileGameCount;
      if (sourcePath == null ||
          sourcePath.isEmpty ||
          sourceIndex == null ||
          sourceFileGameCount == null ||
          !isLocalLibraryPgnUpdateSupported(sourcePath)) {
        return null;
      }
      return LibraryUpdateTarget(
        title:
            origin.title.trim().isEmpty
                ? _libraryGameTitle(game)
                : origin.title,
        subtitle: 'Local PGN file',
        onUpdate: (updatedGame) async {
          // Resolved before the write so the durable file change is always
          // followed by a Library refresh, even when this Board is disposed
          // mid-write. Reading `ref` after disposal would throw, which is what
          // previously let a committed update leave Library UI stale.
          final localLibrary = ref.read(localChessLibraryProvider.notifier);
          final container = ProviderScope.containerOf(context, listen: false);
          final outcome = await updateLocalLibraryPgnGame(
            target: LocalLibraryGameUpdateTarget(
              sourcePath: sourcePath,
              indexInFile: sourceIndex,
              fileGameCount: sourceFileGameCount,
              pgnFingerprint: origin.sourcePgnFingerprint ?? '',
              recordRevision: origin.sourceRecordRevision ?? '',
            ),
            game: updatedGame,
            repository: ref.read(localChessDatabaseRepositoryProvider),
          );
          // Schedule cache maintenance independently of widget lifetime. Attach
          // the committed revision synchronously below before any refresh await.
          scheduleMicrotask(() {
            unawaited(
              localLibrary.refreshSavedFile(
                outcome.sourcePath,
                warning: outcome.cacheRefreshWarning,
              ),
            );
          });
          try {
            if (!context.mounted) return;
            if (tabId != null) {
              final tabs = ref.read(desktopTabsProvider);
              final tabStillExists = tabs.tabs.any(
                (tab) => tab.id == tabId && tab.kind == TabKind.board,
              );
              final currentArgs =
                  ref.read(boardTabGameArgsByTabIdProvider)[tabId];
              final currentAttachedOrigin =
                  ref.read(
                    boardTabAttachedLibrarySaveOriginByTabIdProvider,
                  )[tabId];
              // A scratch/detached Board carries null args on both sides, so the
              // identity check still holds. Requiring non-null args here used to
              // strand the pre-update fingerprint on such tabs, which then failed
              // the external-change guard on the next update.
              final mayAttachRefreshedOrigin =
                  shouldAttachRefreshedLocalPgnOriginAfterUpdate(
                    tabStillExists: tabStillExists,
                    updatingArgs: boardArgs,
                    currentArgs: currentArgs,
                    updatingOrigin: origin,
                    currentAttachedOrigin: currentAttachedOrigin,
                  );
              final refreshedTarget = outcome.updateTarget;
              if (mayAttachRefreshedOrigin && isCurrentActivation()) {
                ref
                    .read(
                      boardTabAttachedLibrarySaveOriginByTabIdProvider.notifier,
                    )
                    .attachLocalPgn(
                      tabId: tabId,
                      sourcePath: refreshedTarget.sourcePath,
                      sourceIndex: refreshedTarget.indexInFile,
                      sourceFileGameCount: refreshedTarget.fileGameCount,
                      sourcePgnFingerprint: refreshedTarget.pgnFingerprint,
                      sourceRecordRevision: refreshedTarget.recordRevision,
                      title: _libraryGameTitle(updatedGame),
                    );
              }
            }
          } finally {
            publishRetainedLocalPgnCommit(
              container,
              previous: LocalLibraryGameUpdateTarget(
                sourcePath: sourcePath,
                indexInFile: sourceIndex,
                fileGameCount: sourceFileGameCount,
                pgnFingerprint: origin.sourcePgnFingerprint ?? '',
                recordRevision: origin.sourceRecordRevision ?? '',
              ),
              outcome: outcome,
            );
          }
        },
      );
  }
}

String _libraryGameTitle(ChessGame game) {
  final white = (game.metadata['White']?.toString().trim() ?? '');
  final black = (game.metadata['Black']?.toString().trim() ?? '');
  if (white.isEmpty && black.isEmpty) {
    final event = (game.metadata['Event']?.toString().trim() ?? '');
    return event.isEmpty || event == '?' ? 'Saved analysis' : event;
  }
  return '${white.isEmpty ? 'White' : white} vs ${black.isEmpty ? 'Black' : black}';
}

Map<String, String> _headersFromBoardArgs(BoardTabGameArgs args) {
  final headers = <String, String>{};
  void put(String key, Object? value) {
    final text = value?.toString().trim() ?? '';
    if (text.isNotEmpty && text != '0') headers[key] = text;
  }

  put('White', args.whiteName);
  put('Black', args.blackName);
  put('WhiteFed', args.whiteFederation);
  put('BlackFed', args.blackFederation);
  put('WhiteTitle', args.whiteTitle);
  put('BlackTitle', args.blackTitle);
  if (args.whiteFideId != null && args.whiteFideId! > 0) {
    put('WhiteFideId', args.whiteFideId);
  }
  if (args.blackFideId != null && args.blackFideId! > 0) {
    put('BlackFideId', args.blackFideId);
  }
  if (args.whiteRating > 0) put('WhiteElo', args.whiteRating);
  if (args.blackRating > 0) put('BlackElo', args.blackRating);
  return headers;
}

GameStatus _resolveHeaderGameStatus({
  required String pgnResult,
  required GameStatus? sourceGameStatus,
}) {
  final headerStatus = GameStatus.fromString(pgnResult);
  if (headerStatus.isFinished) return headerStatus;
  if (sourceGameStatus != null && sourceGameStatus.isFinished) {
    return sourceGameStatus;
  }
  if (headerStatus.isOngoing || sourceGameStatus?.isOngoing == true) {
    return GameStatus.ongoing;
  }
  return GameStatus.unknown;
}

enum DesktopBoardPlayerResult { won, lost, draw }

@visibleForTesting
String? compactBoardMatchScore(String? rawScore, {int? requiredPlayed}) {
  final compact = rawScore?.replaceAll(RegExp(r'\s+'), '').trim() ?? '';
  final parts = compact.split('/');
  if (parts.length != 2 || parts.first.isEmpty) return null;
  final played = int.tryParse(parts.last);
  if (played == null || played <= 0) return null;
  if (requiredPlayed != null && played != requiredPlayed) return null;
  return '${parts.first}/$played';
}

@visibleForTesting
int? boardGameRoundNumber(GamesTourModel? game) {
  if (game == null) return null;
  for (final value in <String>[game.roundSlug ?? '', game.roundId]) {
    final match = RegExp(
      r'(?:^|[^a-z0-9])round[\s_\-:]*(\d+)',
      caseSensitive: false,
    ).firstMatch(value);
    final round = match == null ? null : int.tryParse(match.group(1)!);
    if (round != null && round > 0) return round;
  }
  return null;
}

@visibleForTesting
String? boardPlayerMatchScore({
  required List<PlayerStandingModel> standings,
  required int? fideId,
  required String name,
  int? requiredPlayed,
}) {
  final matched = boardPlayerStanding(
    standings: standings,
    fideId: fideId,
    name: name,
  );
  return compactBoardMatchScore(
    matched?.matchScore,
    requiredPlayed: requiredPlayed,
  );
}

@visibleForTesting
PlayerStandingModel? boardPlayerStanding({
  required List<PlayerStandingModel> standings,
  required int? fideId,
  required String name,
}) {
  PlayerStandingModel? matched;
  if (fideId != null && fideId > 0) {
    for (final standing in standings) {
      if (standing.fideId == fideId) {
        matched = standing;
        break;
      }
    }
  }
  if (matched == null) {
    final playerKey = _normalizeBoardPlayerName(name);
    final nameMatches = <PlayerStandingModel>[];
    for (final standing in standings) {
      if (_normalizeBoardPlayerName(standing.name) == playerKey) {
        final standingFideId = standing.fideId;
        if (fideId != null &&
            fideId > 0 &&
            standingFideId != null &&
            standingFideId > 0 &&
            standingFideId != fideId) {
          continue;
        }
        nameMatches.add(standing);
      }
    }
    if (fideId == null || fideId <= 0) {
      final positiveIds =
          nameMatches
              .map((standing) => standing.fideId)
              .whereType<int>()
              .where((id) => id > 0)
              .toSet();
      if (positiveIds.length > 1) return null;
    }
    matched = nameMatches.firstOrNull;
  }
  return matched;
}

String _normalizeBoardPlayerName(String name) {
  return name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
}

@visibleForTesting
DesktopBoardPlayerResult? boardPlayerResultForSide(
  GameStatus status, {
  required bool isWhite,
}) {
  return switch (status) {
    GameStatus.whiteWins =>
      isWhite ? DesktopBoardPlayerResult.won : DesktopBoardPlayerResult.lost,
    GameStatus.blackWins =>
      isWhite ? DesktopBoardPlayerResult.lost : DesktopBoardPlayerResult.won,
    GameStatus.draw => DesktopBoardPlayerResult.draw,
    GameStatus.ongoing || GameStatus.unknown => null,
  };
}

@visibleForTesting
bool shouldShowFinishedBoardResult(
  List<int> pointer, {
  required int? gameEndingPlyIndex,
  bool isPreviewing = false,
}) {
  if (isPreviewing) return false;
  if (pointer.isEmpty) return true;
  return pointer.length == 1 &&
      gameEndingPlyIndex != null &&
      pointer.first == gameEndingPlyIndex;
}

@visibleForTesting
bool shouldShowBoardMoveDecorations({
  required bool hasMovePreview,
  required bool hasLinePreview,
}) => !hasMovePreview && !hasLinePreview;

bool _pointersEqual(ChessMovePointer a, ChessMovePointer b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Resolve the head pointer of the deepest variation containing [p].
/// Returns null when [p] is on the mainline (no enclosing variation).
///
/// Pointer shape recap: mainline = `[moveIdx]`. Inside a variation =
/// `[moveIdx, varIdx, subMoveIdx]` (length 3). Deeper = adds another
/// `varIdx, moveIdx` pair. The variation head we want is the prefix up
/// to and including the last `varIdx` slot, with `0` appended.
ChessMovePointer? _variationHeadForPointer(ChessMovePointer p) {
  if (p.length < 3) return null;
  final lastVarIdxSlot = p.length.isEven ? p.length - 1 : p.length - 2;
  if (lastVarIdxSlot < 1) return null;
  return <int>[...p.sublist(0, lastVarIdxSlot + 1), 0];
}

/// Resolve a freshly parsed same-game PGN against the in-memory tree.
///
/// Accepted live rows pass [preserveExistingAnalysis] as false because the old
/// tree contains no branch-level provenance. In that mode [freshGame] is the
/// complete canonical source: stale, corrected, shortened, or divergent feed
/// history must not become a visible variation merely because it was already
/// in memory.
///
/// Non-live reloads retain the established merge behavior. That path walks
/// both mainlines move-by-move:
/// - matching moves take fresh broadcast fields while merging all old and
///   fresh annotations/variations,
/// - the first divergence converts old's continuation into a sub-variation
///   under the live move so user-added work doesn't vanish, and
/// - new moves at the tip are appended unchanged, and
/// - an accepted shorter live line truncates the mainline while preserving the
///   removed continuation as an analysis variation on the last retained move.
///
/// The metadata map and starting FEN come from [freshGame].
ChessGame _mergeBroadcastUpdate(
  ChessGame oldGame,
  ChessGame freshGame, {
  required bool preserveExistingAnalysis,
}) {
  if (!preserveExistingAnalysis) return freshGame;

  // The tree model hangs variations from moves. An authoritative reset to the
  // root therefore has no node on which to keep the displaced analysis. Store
  // it as detached, serializable lines until a later live move provides an
  // anchor. Repeated empty-row echoes carry the same lines forward.
  if (freshGame.mainline.isEmpty) {
    final detached = _mergeBroadcastVariations(
      oldVariations: oldGame.detachedRootAnalysis,
      freshVariations:
          oldGame.mainline.isEmpty ? null : <ChessLine>[oldGame.mainline],
    );
    return freshGame.copyWith(
      detachedRootAnalysis: detached,
      overrideDetachedRootAnalysis: true,
    );
  }

  final detachedRootAnalysis = oldGame.detachedRootAnalysis;
  var mergedGame = carryBoardGeneratedMoveEdits(
    current: oldGame,
    incoming: freshGame,
    matchedPlies: freshGame.mainline.length,
    clearStoredQuality: clearImportedMoveQualityAnnotation,
  ).copyWith(detachedRootAnalysis: null, overrideDetachedRootAnalysis: true);
  if (oldGame.mainline.isNotEmpty) {
    mergedGame = _mergeNonEmptyBroadcastUpdate(oldGame, mergedGame);
  }

  // Reattach root-displaced lines only after the canonical live mainline has
  // a move. The normal broadcast merge keeps the fresh line authoritative and
  // places every displaced continuation/divergence under it as analysis.
  for (final line in <ChessLine>[...?detachedRootAnalysis]) {
    if (line.isEmpty) continue;
    mergedGame = _mergeNonEmptyBroadcastUpdate(
      ChessGame(
        gameId: oldGame.gameId,
        startingFen: oldGame.startingFen,
        metadata: oldGame.metadata,
        mainline: line,
      ),
      mergedGame,
    );
  }
  return mergedGame;
}

({ChessGame game, Map<int, List<int>> userNags, bool hasLocalEdits})
_reconcileCanonicalBroadcastLocalAnnotations({
  required String? previousBroadcastPgn,
  required ChessGame currentGame,
  required ChessGame freshGame,
  required Map<int, List<int>> userNags,
}) {
  final previousPgn = previousBroadcastPgn?.trim();
  if (previousPgn == null || previousPgn.isEmpty) {
    return (
      game: freshGame,
      userNags: const <int, List<int>>{},
      hasLocalEdits: false,
    );
  }

  final ChessGame previousGame;
  try {
    previousGame = ChessGame.fromPgn(currentGame.gameId, previousPgn);
  } catch (_) {
    return (
      game: freshGame,
      userNags: const <int, List<int>>{},
      hasLocalEdits: false,
    );
  }

  var reconciledGame = freshGame;
  final previousGeneratedEdits = boardGeneratedMoveEdits(previousGame);
  final currentGeneratedEdits = boardGeneratedMoveEdits(currentGame);
  final reconciledNags = <int, List<int>>{};
  var hasLocalComment = false;
  var hasLocalVariation = false;
  var matchedCanonicalPlies = 0;
  final commonLength = math.min(
    previousGame.mainline.length,
    math.min(currentGame.mainline.length, freshGame.mainline.length),
  );
  for (var ply = 0; ply < commonLength; ply++) {
    final previousMove = previousGame.mainline[ply];
    final currentMove = currentGame.mainline[ply];
    final freshMove = freshGame.mainline[ply];
    if (previousMove.uci != currentMove.uci ||
        previousMove.uci != freshMove.uci) {
      break;
    }
    matchedCanonicalPlies++;

    final previousComment = _firstEditableComment(
      boardCommentsWithoutFetchedReplacement(
        previousMove,
        previousGeneratedEdits[ply],
      ),
    );
    final currentComment = _firstEditableComment(
      boardCommentsWithoutFetchedReplacement(
        currentMove,
        currentGeneratedEdits[ply],
      ),
    );
    if (currentComment != previousComment) {
      reconciledGame = _setMoveCommentAtPointer(reconciledGame, <int>[
        ply,
      ], currentComment);
      hasLocalComment = true;
    }
    final previousBefore = _editableCommentForPlacement(previousMove, true);
    final currentBefore = _editableCommentForPlacement(currentMove, true);
    if (currentBefore != previousBefore) {
      reconciledGame = _setMoveCommentAtPointer(
        reconciledGame,
        <int>[ply],
        currentBefore,
        before: true,
      );
      hasLocalComment = true;
    }

    // The broadcast owns the mainline, but moves played by the user on a live
    // Board are private analysis branches. Only carry branches that were added
    // after the previous canonical snapshot, and only while their mainline
    // anchor still belongs to the unchanged canonical prefix. This prevents a
    // feed correction from resurfacing stale broadcast history as analysis.
    final freshCanonicalContinuation =
        ply + 1 < freshGame.mainline.length
            ? freshGame.mainline.sublist(ply + 1)
            : null;
    final canonicalizedVariation =
        freshCanonicalContinuation == null
            ? null
            : _variationMatchingCanonicalContinuation(
              previousVariations: previousMove.variations,
              currentVariations: currentMove.variations,
              freshContinuation: freshCanonicalContinuation,
            );
    if (canonicalizedVariation != null) {
      final continuationReconciliation =
          canonicalizedVariation.previousLine == null
              ? _mergeNewlyCanonicalLocalLine(
                canonicalizedVariation.currentLine,
                freshCanonicalContinuation!,
              )
              : _reconcileCanonicalVariationLine(
                previousLine: canonicalizedVariation.previousLine!,
                currentLine: canonicalizedVariation.currentLine,
                freshLine: freshCanonicalContinuation!,
              );
      if (continuationReconciliation.hasLocalEdits) {
        reconciledGame = reconciledGame.copyWith(
          mainline: <ChessMove>[
            ...reconciledGame.mainline.take(ply + 1),
            ...continuationReconciliation.line,
          ],
        );
        hasLocalVariation = true;
      }
    }

    final variationReconciliation = _reconcileCanonicalVariationLists(
      previousVariations: previousMove.variations,
      currentVariations: currentMove.variations,
      freshVariations: freshMove.variations,
      canonicalContinuationUci: freshCanonicalContinuation?.first.uci,
    );
    if (variationReconciliation.hasLocalEdits) {
      final reconciledMove = reconciledGame.mainline[ply];
      final mainline = List<ChessMove>.of(reconciledGame.mainline);
      mainline[ply] = reconciledMove.copyWith(
        variations: variationReconciliation.variations,
        overrideVariations: true,
      );
      reconciledGame = reconciledGame.copyWith(mainline: mainline);
      hasLocalVariation = true;
    }

    final localNags = userNags[ply];
    if (localNags != null && localNags.isNotEmpty) {
      reconciledNags[ply] = List<int>.unmodifiable(localNags);
    }
  }

  final completePreviousMainlineMatched =
      matchedCanonicalPlies == previousGame.mainline.length &&
      currentGame.mainline.length >= previousGame.mainline.length &&
      freshGame.mainline.length >= previousGame.mainline.length;
  if (completePreviousMainlineMatched &&
      currentGame.mainline.length > previousGame.mainline.length) {
    final canonicalLength = previousGame.mainline.length;
    final localSuffix = currentGame.mainline.sublist(canonicalLength);
    if (freshGame.mainline.length == canonicalLength) {
      // Finished Event analysis extends the private in-memory line past the
      // canonical result. A newer metadata/clock echo with the same canonical
      // moves must not snap that continuation back to the broadcast tip.
      reconciledGame = reconciledGame.copyWith(
        mainline: <ChessMove>[
          ...reconciledGame.mainline.take(canonicalLength),
          ...localSuffix,
        ],
      );
      hasLocalVariation = true;
    } else if (localSuffix.isNotEmpty && canonicalLength > 0) {
      if (localSuffix.first.uci == freshGame.mainline[canonicalLength].uci) {
        final mergedSuffix = _mergeBroadcastLine(
          localSuffix,
          freshGame.mainline.sublist(canonicalLength),
        );
        reconciledGame = reconciledGame.copyWith(
          mainline: <ChessMove>[
            ...reconciledGame.mainline.take(canonicalLength),
            ...mergedSuffix,
          ],
        );
      } else {
        // The broadcast also extended or corrected the canonical line. Keep
        // the private continuation as a branch of the last still-proven move;
        // never promote it into the shared Event mainline.
        final anchorIndex = canonicalLength - 1;
        final mainline = List<ChessMove>.of(reconciledGame.mainline);
        final anchor = mainline[anchorIndex];
        mainline[anchorIndex] = anchor.copyWith(
          variations: _mergeBroadcastVariations(
            oldVariations: <ChessLine>[localSuffix],
            freshVariations: anchor.variations,
          ),
          overrideVariations: true,
        );
        reconciledGame = reconciledGame.copyWith(mainline: mainline);
      }
      hasLocalVariation = true;
    }

    for (
      var ply = canonicalLength;
      ply < reconciledGame.mainline.length;
      ply++
    ) {
      final localNags = userNags[ply];
      if (localNags != null && localNags.isNotEmpty) {
        reconciledNags[ply] = List<int>.unmodifiable(localNags);
      }
    }
  }

  final withGeneratedEdits = carryBoardGeneratedMoveEdits(
    current: currentGame,
    incoming: reconciledGame,
    matchedPlies: matchedCanonicalPlies,
    clearStoredQuality: clearImportedMoveQualityAnnotation,
  );
  return (
    game: withGeneratedEdits,
    userNags: Map<int, List<int>>.unmodifiable(reconciledNags),
    hasLocalEdits:
        hasLocalComment ||
        hasLocalVariation ||
        !identical(withGeneratedEdits, reconciledGame) ||
        reconciledNags.isNotEmpty,
  );
}

({List<ChessLine>? variations, bool hasLocalEdits})
_reconcileCanonicalVariationLists({
  required List<ChessLine>? previousVariations,
  required List<ChessLine>? currentVariations,
  required List<ChessLine>? freshVariations,
  String? canonicalContinuationUci,
}) {
  final previous = <ChessLine>[...?previousVariations];
  final current = <ChessLine>[...?currentVariations];
  final merged = <ChessLine>[...?freshVariations];
  var hasLocalEdits = false;

  for (final currentLine in current) {
    if (currentLine.isEmpty) continue;
    final previousIndex = previous.indexWhere(
      (line) => line.isNotEmpty && line.first.uci == currentLine.first.uci,
    );
    final freshIndex = merged.indexWhere(
      (line) => line.isNotEmpty && line.first.uci == currentLine.first.uci,
    );

    if (previousIndex < 0) {
      if (currentLine.first.uci == canonicalContinuationUci) {
        // This private prediction is now the canonical mainline continuation.
        // Its local suffix was folded into that continuation by the caller;
        // keeping it here as well would duplicate the confirmed move.
        continue;
      }
      // The complete branch was created locally. If the new feed independently
      // publishes the same head, merge the private continuation into that fresh
      // source line instead of rendering a duplicate variation.
      if (freshIndex < 0) {
        merged.add(currentLine);
      } else {
        merged[freshIndex] = _mergeBroadcastLine(
          currentLine,
          merged[freshIndex],
        );
      }
      hasLocalEdits = true;
      continue;
    }

    // A source variation can itself contain private continuations and nested
    // branches. Reconcile it recursively only while the source head still
    // exists; a removed/corrected source line is not a safe anchor.
    if (freshIndex < 0) continue;
    final lineReconciliation = _reconcileCanonicalVariationLine(
      previousLine: previous[previousIndex],
      currentLine: currentLine,
      freshLine: merged[freshIndex],
    );
    merged[freshIndex] = lineReconciliation.line;
    hasLocalEdits = hasLocalEdits || lineReconciliation.hasLocalEdits;
  }

  return (
    variations: merged.isEmpty ? null : merged,
    hasLocalEdits: hasLocalEdits,
  );
}

({ChessLine line, bool hasLocalEdits}) _reconcileCanonicalVariationLine({
  required ChessLine previousLine,
  required ChessLine currentLine,
  required ChessLine freshLine,
}) {
  final merged = List<ChessMove>.of(freshLine);
  final commonLength = math.min(
    previousLine.length,
    math.min(currentLine.length, freshLine.length),
  );
  var matchedLength = 0;
  var hasLocalEdits = false;

  for (var index = 0; index < commonLength; index++) {
    final previousMove = previousLine[index];
    final currentMove = currentLine[index];
    final freshMove = freshLine[index];
    if (previousMove.uci != currentMove.uci ||
        previousMove.uci != freshMove.uci) {
      break;
    }

    var reconciledMove = freshMove;
    final previousComment = _firstEditableComment(previousMove.comments);
    final currentComment = _firstEditableComment(currentMove.comments);
    if (currentComment != previousComment) {
      reconciledMove = _withEditableComment(reconciledMove, currentComment);
      hasLocalEdits = true;
    }
    final previousBefore = _editableCommentForPlacement(previousMove, true);
    final currentBefore = _editableCommentForPlacement(currentMove, true);
    if (currentBefore != previousBefore) {
      reconciledMove = _withEditableComment(
        reconciledMove,
        currentBefore,
        before: true,
      );
      hasLocalEdits = true;
    }

    final nagReconciliation = _reconcileLocalNagEdits(
      previousNags: previousMove.nags,
      currentNags: currentMove.nags,
      freshNags: freshMove.nags,
    );
    if (nagReconciliation.hasLocalEdits) {
      reconciledMove = reconciledMove.copyWith(nags: nagReconciliation.nags);
      hasLocalEdits = true;
    }

    final nested = _reconcileCanonicalVariationLists(
      previousVariations: previousMove.variations,
      currentVariations: currentMove.variations,
      freshVariations: freshMove.variations,
    );
    if (nested.hasLocalEdits) {
      reconciledMove = reconciledMove.copyWith(
        variations: nested.variations,
        overrideVariations: true,
      );
      hasLocalEdits = true;
    }
    merged[index] = reconciledMove;
    matchedLength++;
  }

  final completePreviousPrefixMatched =
      matchedLength == previousLine.length &&
      currentLine.length >= previousLine.length &&
      freshLine.length >= previousLine.length;
  if (completePreviousPrefixMatched &&
      currentLine.length > previousLine.length) {
    final localSuffix = currentLine.sublist(previousLine.length);
    if (freshLine.length == previousLine.length) {
      // The source line itself is unchanged; moves appended by the user remain
      // a linear continuation of that variation.
      merged.addAll(localSuffix);
      hasLocalEdits = true;
    } else if (localSuffix.isNotEmpty && previousLine.isNotEmpty) {
      // The feed also extended the source variation. Preserve a differing
      // private continuation as a branch at the last unchanged source move.
      // If both chose the same move, the generic line merge deduplicates the
      // head and carries the remaining private work forward.
      if (localSuffix.first.uci == freshLine[previousLine.length].uci) {
        final mergedSuffix = _mergeBroadcastLine(
          localSuffix,
          freshLine.sublist(previousLine.length),
        );
        merged
          ..removeRange(previousLine.length, merged.length)
          ..addAll(mergedSuffix);
      } else {
        final anchorIndex = previousLine.length - 1;
        final anchor = merged[anchorIndex];
        final variations = _mergeBroadcastVariations(
          oldVariations: <ChessLine>[localSuffix],
          freshVariations: anchor.variations,
        );
        merged[anchorIndex] = anchor.copyWith(
          variations: variations,
          overrideVariations: true,
        );
      }
      hasLocalEdits = true;
    }
  }

  return (line: merged, hasLocalEdits: hasLocalEdits);
}

({ChessLine currentLine, ChessLine? previousLine})?
_variationMatchingCanonicalContinuation({
  required List<ChessLine>? previousVariations,
  required List<ChessLine>? currentVariations,
  required ChessLine freshContinuation,
}) {
  if (freshContinuation.isEmpty) return null;
  for (final line in <ChessLine>[...?currentVariations]) {
    if (line.isNotEmpty && line.first.uci == freshContinuation.first.uci) {
      final previousIndex = <ChessLine>[...?previousVariations].indexWhere(
        (previousLine) =>
            previousLine.isNotEmpty && previousLine.first.uci == line.first.uci,
      );
      return (
        currentLine: line,
        previousLine:
            previousIndex < 0 ? null : previousVariations![previousIndex],
      );
    }
  }
  return null;
}

({ChessLine line, bool hasLocalEdits}) _mergeNewlyCanonicalLocalLine(
  ChessLine localLine,
  ChessLine freshCanonicalLine,
) {
  final merged = _mergeBroadcastLine(localLine, freshCanonicalLine);
  return (
    line: merged,
    hasLocalEdits: !_broadcastLinesMatch(merged, freshCanonicalLine),
  );
}

({List<int> nags, bool hasLocalEdits}) _reconcileLocalNagEdits({
  required List<int>? previousNags,
  required List<int>? currentNags,
  required List<int>? freshNags,
}) {
  final previous = <int>{...?previousNags};
  final current = <int>{...?currentNags};
  if (previous.length == current.length && previous.containsAll(current)) {
    return (nags: <int>[...?freshNags], hasLocalEdits: false);
  }

  final additions = current.difference(previous);
  final removals = previous.difference(current);
  final reconciled = <int>[
    for (final nag in <int>[...?freshNags])
      if (!removals.contains(nag)) nag,
  ];
  for (final nag in additions) {
    if (!reconciled.contains(nag)) reconciled.add(nag);
  }
  return (nags: List<int>.unmodifiable(reconciled), hasLocalEdits: true);
}

@visibleForTesting
({ChessGame game, Map<int, List<int>> userNags, bool hasLocalEdits})
reconcileCanonicalBroadcastLocalAnnotationsForTesting({
  required String? previousBroadcastPgn,
  required ChessGame currentGame,
  required ChessGame freshGame,
  required Map<int, List<int>> userNags,
}) => _reconcileCanonicalBroadcastLocalAnnotations(
  previousBroadcastPgn: previousBroadcastPgn,
  currentGame: currentGame,
  freshGame: freshGame,
  userNags: userNags,
);

@visibleForTesting
bool shouldMergeBroadcastTree({
  required String? gameId,
  required ChessGame currentGame,
}) {
  return gameId != null &&
      (currentGame.mainline.isNotEmpty ||
          (currentGame.detachedRootAnalysis?.isNotEmpty ?? false));
}

ChessGame _mergeNonEmptyBroadcastUpdate(
  ChessGame oldGame,
  ChessGame freshGame,
) {
  assert(oldGame.mainline.isNotEmpty);
  assert(freshGame.mainline.isNotEmpty);

  final merged = <ChessMove>[];
  final oldLine = oldGame.mainline;
  final newLine = freshGame.mainline;
  final upper = newLine.length;
  var diverged = false;

  for (var i = 0; i < upper; i++) {
    if (i >= oldLine.length) {
      merged.add(newLine[i]);
      continue;
    }
    if (oldLine[i].uci == newLine[i].uci) {
      // The move identity is stable, but its broadcast payload is not: clocks,
      // SAN, FEN, comments, NAGs, and broadcaster evals can all be corrected.
      // Keep those fresh while carrying local analysis branches forward.
      merged.add(_mergeMatchingBroadcastMove(oldLine[i], newLine[i]));
      continue;
    }
    // Divergence: live played something different than what we had
    // staged. Treat the old continuation (and old's existing variations
    // on this move) as alternatives under the live move.
    final liveMove = newLine[i];
    final oldMove = oldLine[i];
    final variations = _mergeBroadcastVariations(
      oldVariations: <ChessLine>[oldLine.sublist(i), ...?oldMove.variations],
      freshVariations: liveMove.variations,
    );
    merged.add(
      liveMove.copyWith(variations: variations, overrideVariations: true),
    );
    if (i + 1 < newLine.length) {
      merged.addAll(newLine.sublist(i + 1));
    }
    diverged = true;
    break;
  }

  // A confirmed takeback must shorten the canonical mainline. Preserve the
  // displaced continuation as an analysis branch so user work remains
  // available without showing rolled-back moves as still live.
  if (!diverged && oldLine.length > newLine.length && merged.isNotEmpty) {
    final lastRetainedMove = merged.last;
    final retainedVariations = <ChessLine>[
      ...?lastRetainedMove.variations,
      oldLine.sublist(newLine.length),
    ];
    merged[merged.length - 1] = lastRetainedMove.copyWith(
      variations: retainedVariations,
      overrideVariations: true,
    );
  }

  return freshGame.copyWith(mainline: merged);
}

ChessMove _mergeMatchingBroadcastMove(ChessMove oldMove, ChessMove freshMove) {
  assert(oldMove.uci == freshMove.uci);
  return ChessMove(
    num: freshMove.num,
    fen: freshMove.fen,
    san: freshMove.san,
    uci: freshMove.uci,
    turn: freshMove.turn,
    // A missing clock in the corrected PGN is itself authoritative; retaining
    // an older parsed clock would display data the feed explicitly removed.
    clockTime: freshMove.clockTime,
    // Engine analysis is local user work when the broadcast supplies no eval.
    eval: freshMove.eval ?? oldMove.eval,
    comments: _unionBroadcastValues(freshMove.comments, oldMove.comments),
    nags: _unionBroadcastValues(freshMove.nags, oldMove.nags),
    variations: _mergeBroadcastVariations(
      oldVariations: oldMove.variations,
      freshVariations: freshMove.variations,
    ),
  );
}

/// Keeps a live game's ChessEver report on screen between feed writes.
///
/// A live row alternates: the broadcast ingester writes the moves bare (clocks
/// only), then the analysis service rewrites the same moves with a
/// `$240`–`$247` class, its `$1`–`$6` verdict and `[%eval]` on every move and a
/// [kChesseverReportStampTag] header. Replacing the tree with each bare write
/// would wipe every badge until the next report lands a few seconds later.
///
/// So while [incoming] carries no report stamp, each mainline move that still
/// sits on the same UCI path as [previous] keeps the class (and its paired
/// verdict) and the eval it had, unless the incoming move brings its own.
/// Moves after the first divergence get nothing. A stamped [incoming] is a
/// report and replaces everything, so a re-analysis can change or drop a class.
@visibleForTesting
ChessGame carryForwardLiveReportAnnotations({
  required ChessGame previous,
  required ChessGame incoming,
}) {
  if (previous.mainline.isEmpty || incoming.mainline.isEmpty) return incoming;
  if (_fenPositionKey(previous.startingFen) !=
      _fenPositionKey(incoming.startingFen)) {
    return incoming;
  }
  final stamp = incoming.metadata[kChesseverReportStampTag]?.toString().trim();
  if (stamp != null && stamp.isNotEmpty) return incoming;

  List<ChessMove>? carried;
  final upper = math.min(previous.mainline.length, incoming.mainline.length);
  for (var i = 0; i < upper; i++) {
    final oldMove = previous.mainline[i];
    final freshMove = incoming.mainline[i];
    if (oldMove.uci != freshMove.uci) break;

    final freshNags = <int>[...?freshMove.nags];
    final oldNags = <int>[...?oldMove.nags];
    final oldClasses = oldNags.where(isChesseverClassificationNag).toList();
    final carryClass =
        oldClasses.isNotEmpty && !freshNags.any(isChesseverClassificationNag);
    final carryEval = freshMove.eval == null && oldMove.eval != null;
    if (!carryClass && !carryEval) continue;

    var nags = freshMove.nags;
    if (carryClass) {
      final freshHasVerdict = freshNags.any(moveVerdictNags.contains);
      nags = List<int>.unmodifiable(<int>[
        ...freshNags,
        if (!freshHasVerdict)
          ...oldNags.where(
            (nag) => moveVerdictNags.contains(nag) && !freshNags.contains(nag),
          ),
        ...oldClasses.where((nag) => !freshNags.contains(nag)),
      ]);
    }
    carried ??= List<ChessMove>.of(incoming.mainline);
    carried[i] = freshMove.copyWith(
      nags: nags,
      eval: carryEval ? oldMove.eval : freshMove.eval,
    );
  }
  return carried == null ? incoming : incoming.copyWith(mainline: carried);
}

List<T>? _unionBroadcastValues<T>(List<T>? fresh, List<T>? old) {
  if (fresh == null && old == null) return null;
  final merged = <T>[];
  for (final value in <T>[...?fresh, ...?old]) {
    if (!merged.contains(value)) merged.add(value);
  }
  return merged.isEmpty ? null : merged;
}

List<ChessLine>? _mergeBroadcastVariations({
  required List<ChessLine>? oldVariations,
  required List<ChessLine>? freshVariations,
}) {
  if (oldVariations == null && freshVariations == null) return null;
  final remainingOld = <ChessLine>[...?oldVariations];
  final merged = <ChessLine>[];

  for (final freshLine in <ChessLine>[...?freshVariations]) {
    final matchingOldIndex = remainingOld.indexWhere(
      (oldLine) =>
          oldLine.isNotEmpty &&
          freshLine.isNotEmpty &&
          oldLine.first.uci == freshLine.first.uci,
    );
    if (matchingOldIndex < 0) {
      merged.add(freshLine);
      continue;
    }
    final oldLine = remainingOld.removeAt(matchingOldIndex);
    merged.add(_mergeBroadcastLine(oldLine, freshLine));
  }
  merged.addAll(remainingOld);
  return merged.isEmpty ? null : merged;
}

ChessLine _mergeBroadcastLine(ChessLine oldLine, ChessLine freshLine) {
  if (oldLine.isEmpty) return freshLine;
  if (freshLine.isEmpty) return freshLine;

  final merged = <ChessMove>[];
  for (var i = 0; i < freshLine.length; i++) {
    if (i >= oldLine.length) {
      merged.addAll(freshLine.sublist(i));
      break;
    }
    final oldMove = oldLine[i];
    final freshMove = freshLine[i];
    if (oldMove.uci == freshMove.uci) {
      merged.add(_mergeMatchingBroadcastMove(oldMove, freshMove));
      continue;
    }
    final alternatives = _mergeBroadcastVariations(
      oldVariations: <ChessLine>[oldLine.sublist(i), ...?oldMove.variations],
      freshVariations: freshMove.variations,
    );
    merged.add(
      freshMove.copyWith(variations: alternatives, overrideVariations: true),
    );
    if (i + 1 < freshLine.length) merged.addAll(freshLine.sublist(i + 1));
    return merged;
  }

  if (oldLine.length > freshLine.length && merged.isNotEmpty) {
    final last = merged.last;
    merged[merged.length - 1] = last.copyWith(
      variations: _mergeBroadcastVariations(
        oldVariations: <ChessLine>[oldLine.sublist(freshLine.length)],
        freshVariations: last.variations,
      ),
      overrideVariations: true,
    );
  }
  return merged;
}

@visibleForTesting
bool isStrictAppendOnlyBroadcastPgn({
  required String previousPgn,
  required String incomingPgn,
}) {
  String withoutTrailingResult(String pgn) {
    return pgn
        .trimRight()
        .replaceFirst(RegExp(r'(?:1-0|0-1|1/2-1/2|\*)\s*$'), '')
        .trimRight();
  }

  final previous = withoutTrailingResult(previousPgn);
  final incoming = withoutTrailingResult(incomingPgn);
  if (previous.isEmpty || incoming.length <= previous.length) return false;
  if (!incoming.startsWith(previous)) return false;
  if (!RegExp(r'\s').hasMatch(incoming[previous.length])) return false;
  final appended = incoming.substring(previous.length);
  return !appended.contains('(') && !appended.contains(')');
}

@visibleForTesting
bool doesGameTreeMatchBroadcastPgn({
  required ChessGame game,
  required String broadcastPgn,
}) {
  if (game.detachedRootAnalysis?.isNotEmpty ?? false) return false;
  final ChessGame? canonical = _canonicalBroadcastParse(
    game.gameId,
    broadcastPgn,
  );
  if (canonical == null) return false;
  // Report classes carried across a bare feed write are not local edits.
  return _broadcastLinesMatch(
    game.mainline,
    carryForwardLiveReportAnnotations(
      previous: game,
      incoming: canonical,
    ).mainline,
  );
}

// A live move reaches doesGameTreeMatchBroadcastPgn two to four times with
// the same PGN (incremental path, the seed effect echo, applyPgn), and each
// full parse builds a SAN and FEN for every move on the UI thread, in the
// frame the piece animation starts. The parse is only compared against,
// never handed out, so a few recent results can be shared.
final _canonicalBroadcastParses = <String, ChessGame?>{};
const _canonicalBroadcastParseCacheSize = 8;

ChessGame? _canonicalBroadcastParse(String gameId, String broadcastPgn) {
  final key = '$gameId\u0000$broadcastPgn';
  if (_canonicalBroadcastParses.containsKey(key)) {
    // Re-insert so the map's insertion order stays least-recent first.
    final hit = _canonicalBroadcastParses.remove(key);
    _canonicalBroadcastParses[key] = hit;
    return hit;
  }
  ChessGame? parsed;
  try {
    parsed = ChessGame.fromPgn(gameId, broadcastPgn);
  } catch (_) {
    parsed = null;
  }
  _canonicalBroadcastParses[key] = parsed;
  while (_canonicalBroadcastParses.length > _canonicalBroadcastParseCacheSize) {
    _canonicalBroadcastParses.remove(_canonicalBroadcastParses.keys.first);
  }
  return parsed;
}

bool _broadcastLinesMatch(ChessLine current, ChessLine canonical) {
  if (current.length != canonical.length) return false;
  for (var i = 0; i < current.length; i++) {
    final currentMove = current[i];
    final canonicalMove = canonical[i];
    if (currentMove.uci != canonicalMove.uci ||
        currentMove.san != canonicalMove.san ||
        currentMove.fen != canonicalMove.fen ||
        currentMove.clockTime != canonicalMove.clockTime ||
        currentMove.eval != canonicalMove.eval ||
        !_broadcastValuesMatch(currentMove.comments, canonicalMove.comments) ||
        !_broadcastValuesMatch(
          currentMove.startingComments,
          canonicalMove.startingComments,
        ) ||
        !_broadcastValuesMatch(currentMove.nags, canonicalMove.nags)) {
      return false;
    }
    final currentVariations = currentMove.variations ?? const <ChessLine>[];
    final canonicalVariations = canonicalMove.variations ?? const <ChessLine>[];
    if (currentVariations.length != canonicalVariations.length) return false;
    for (
      var variationIndex = 0;
      variationIndex < currentVariations.length;
      variationIndex++
    ) {
      if (!_broadcastLinesMatch(
        currentVariations[variationIndex],
        canonicalVariations[variationIndex],
      )) {
        return false;
      }
    }
  }
  return true;
}

bool _broadcastValuesMatch<T>(List<T>? current, List<T>? canonical) {
  final currentValues = current ?? const [];
  final canonicalValues = canonical ?? const [];
  if (currentValues.length != canonicalValues.length) return false;
  for (var i = 0; i < currentValues.length; i++) {
    if (currentValues[i] != canonicalValues[i]) return false;
  }
  return true;
}

@visibleForTesting
bool hasUnprovenLiveNotationState({
  required Map<int, List<int>> userNags,
  required List<BoardUndoSnapshot> undoStack,
}) => userNags.isNotEmpty || undoStack.isNotEmpty;

@visibleForTesting
ChessGame mergeBroadcastUpdateForTesting(
  ChessGame oldGame,
  ChessGame freshGame, {
  bool preserveExistingAnalysis = false,
}) => _mergeBroadcastUpdate(
  oldGame,
  freshGame,
  preserveExistingAnalysis: preserveExistingAnalysis,
);

/// Walk [pointer] against [game]'s tree and return the longest prefix
/// that resolves. Used as a recovery path when a broadcast update has
/// already reshaped the tree under the user — the move flow stays alive
/// instead of silently no-op'ing on a stale pointer.
ChessMovePointer _truncateToValidPointer(
  ChessGame game,
  ChessMovePointer pointer,
) {
  if (pointer.isEmpty) return const <int>[];
  ChessLine? currentLine = game.mainline;
  ChessMove? currentMove;
  final out = <int>[];
  for (var i = 0; i < pointer.length; i++) {
    final index = pointer[i];
    if (i.isEven) {
      if (currentLine == null || index < 0 || index >= currentLine.length) {
        break;
      }
      out.add(index);
      currentMove = currentLine[index];
    } else {
      if (currentMove == null ||
          currentMove.variations == null ||
          index < 0 ||
          index >= currentMove.variations!.length) {
        break;
      }
      out.add(index);
      currentLine = currentMove.variations![index];
    }
  }
  // Ensure we end on a move (even-indexed last position) — variation
  // indices alone are not a valid leaf.
  if (out.length.isEven && out.isNotEmpty) {
    out.removeLast();
  }
  return List<int>.unmodifiable(out);
}

/// True when [pointer] is a legal walk through [game]'s tree. Used to
/// decide whether a stale pointer can be preserved across a PGN reload
/// or whether we have to fall back to the new mainline tip.
bool _isPointerValid(ChessGame game, ChessMovePointer pointer) {
  if (pointer.isEmpty) return true;
  ChessLine? currentLine = game.mainline;
  ChessMove? currentMove;
  for (var i = 0; i < pointer.length; i++) {
    final index = pointer[i];
    if (i.isEven) {
      if (currentLine == null || index < 0 || index >= currentLine.length) {
        return false;
      }
      currentMove = currentLine[index];
    } else {
      if (currentMove == null ||
          currentMove.variations == null ||
          index < 0 ||
          index >= currentMove.variations!.length) {
        return false;
      }
      currentLine = currentMove.variations![index];
    }
  }
  return true;
}

/// Returns the [ChessMove] sitting at [pointer], or `null` if [pointer]
/// is the start position or doesn't resolve cleanly.
ChessMove? _moveAtPointer(ChessGame game, ChessMovePointer pointer) {
  if (pointer.isEmpty) return null;
  ChessLine? currentLine = game.mainline;
  ChessMove? currentMove;
  for (var i = 0; i < pointer.length; i++) {
    final index = pointer[i];
    if (i.isEven) {
      if (currentLine == null || index >= currentLine.length) return null;
      currentMove = currentLine[index];
    } else {
      if (currentMove == null ||
          currentMove.variations == null ||
          index >= currentMove.variations!.length) {
        return null;
      }
      currentLine = currentMove.variations![index];
    }
  }
  return currentMove;
}

ChessGame _updateMoveAtPointer(
  ChessGame game,
  ChessMovePointer pointer,
  ChessMove Function(ChessMove move) update,
) {
  if (pointer.isEmpty) return game;

  ChessLine rebuild(ChessLine line, int pointerIndex) {
    final moveIndex = pointer[pointerIndex];
    if (moveIndex < 0 || moveIndex >= line.length) return line;

    final nextLine = List<ChessMove>.of(line);
    final move = nextLine[moveIndex];
    if (pointerIndex == pointer.length - 1) {
      final updated = update(move);
      if (identical(updated, move)) return line;
      nextLine[moveIndex] = updated;
      return nextLine;
    }

    if (pointerIndex + 1 >= pointer.length) return line;
    final variationIndex = pointer[pointerIndex + 1];
    final variations = move.variations;
    if (variations == null ||
        variationIndex < 0 ||
        variationIndex >= variations.length) {
      return line;
    }

    final nextVariations = List<ChessLine>.of(variations);
    final nextVariationLine = rebuild(
      nextVariations[variationIndex],
      pointerIndex + 2,
    );
    if (identical(nextVariationLine, nextVariations[variationIndex])) {
      return line;
    }
    nextVariations[variationIndex] = nextVariationLine;
    nextLine[moveIndex] = move.copyWith(
      variations: nextVariations,
      overrideVariations: true,
    );
    return nextLine;
  }

  final nextMainline = rebuild(game.mainline, 0);
  if (identical(nextMainline, game.mainline)) return game;
  return game.copyWith(mainline: nextMainline);
}

ChessGame _setMoveCommentAtPointer(
  ChessGame game,
  ChessMovePointer pointer,
  String? comment, {
  bool before = false,
}) {
  return _updateMoveAtPointer(
    game,
    pointer,
    (move) => _withEditableComment(move, comment, before: before),
  );
}

ChessGame _setMoveGraphicCommentaryAtPointer(
  ChessGame game,
  ChessMovePointer pointer,
  Set<cg.Shape> shapes,
) {
  return _updateMoveAtPointer(
    game,
    pointer,
    (move) => _withGraphicCommentary(move, shapes),
  );
}

/// Pointer-scoped stored-NAG edit; the caller owns undo and dirty-state changes.
ChessGame toggleBoardMoveNagAtPointer(
  ChessGame game,
  ChessMovePointer pointer,
  int nag,
) {
  final move = _moveAtPointer(game, pointer);
  if (move == null) return game;
  final current = move.nags ?? const <int>[];
  final next = _toggleNagList(current, nag);
  if (identical(next, current)) return game;
  return _setMoveNagsAtPointer(game, pointer, next);
}

ChessGame _setMoveNagsAtPointer(
  ChessGame game,
  ChessMovePointer pointer,
  List<int> nags,
) {
  return _updateMoveAtPointer(
    game,
    pointer,
    (move) => move.copyWith(nags: List<int>.unmodifiable(nags)),
  );
}

ChessGame _clearImportedMoveQualityAnnotationAtPointer(
  ChessGame game,
  ChessMovePointer pointer,
) {
  return _updateMoveAtPointer(
    game,
    pointer,
    clearImportedMoveQualityAnnotation,
  );
}

/// Removes quality NAGs stored on an imported move and the Chess.com
/// `c_effect` directives that describe those same move classifications.
///
/// Other NAG categories, plain-language commentary, clocks, arrows, and
/// unrelated PGN directives remain untouched. This is intentionally separate
/// from the transient per-tab user-NAG overlay.
@visibleForTesting
ChessMove clearImportedMoveQualityAnnotation(ChessMove move) {
  final existingNags = move.nags ?? const <int>[];
  final clearedQualityNags = existingNags.where(_isQualityNag).toSet();
  if (clearedQualityNags.isEmpty) return move;

  final nextNags = existingNags
      .where(
        (nag) => !_isQualityNag(nag) && nag != kChesseverUserQualityOverrideNag,
      )
      .toList(growable: false);
  final nextComments = <String>[];
  var commentsChanged = false;
  for (final comment in move.comments ?? const <String>[]) {
    final nextComment = _stripMatchingPersistentAnalysisEffects(
      comment,
      clearedQualityNags,
    );
    if (nextComment != comment) commentsChanged = true;
    if (nextComment.isNotEmpty) {
      nextComments.add(nextComment);
    } else if (comment.isNotEmpty) {
      commentsChanged = true;
    }
  }

  return move.copyWith(
    nags: List<int>.unmodifiable(nextNags),
    comments: commentsChanged ? List<String>.unmodifiable(nextComments) : null,
  );
}

String _stripMatchingPersistentAnalysisEffects(
  String comment,
  Set<int> clearedQualityNags,
) {
  var removed = false;
  final stripped = comment.replaceAllMapped(_pgnNamedDirectiveRegex, (match) {
    if (!_isMatchingPersistentAnalysisEffect(match, clearedQualityNags)) {
      return match.group(0)!;
    }
    removed = true;
    return '';
  });
  if (!removed) return comment;
  return stripped.replaceAll(RegExp(r'\s+'), ' ').trim();
}

bool _isMatchingPersistentAnalysisEffect(
  Match directive,
  Set<int> clearedQualityNags,
) {
  if (directive.group(1)?.toLowerCase() != 'c_effect') return false;

  final fields = (directive.group(2) ?? '')
      .split(';')
      .map((field) => field.trim())
      .toList(growable: false);
  String? type;
  var persistent = false;
  for (var i = 0; i + 1 < fields.length; i++) {
    final field = fields[i].toLowerCase();
    if (field == 'type') {
      type = fields[i + 1];
    } else if (field == 'persistent' && fields[i + 1].toLowerCase() == 'true') {
      persistent = true;
    }
  }
  if (!persistent || type == null) return false;

  final qualityNag = _qualityNagForChessComEffectType(type);
  return qualityNag != null && clearedQualityNags.contains(qualityNag);
}

int? _qualityNagForChessComEffectType(String rawType) {
  final type = rawType.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  return switch (type) {
    'good' || 'goodmove' || 'greatfind' || 'bestmove' || 'excellent' => 1,
    'mistake' => 2,
    'brilliant' => 3,
    'blunder' || 'missedwin' => 4,
    'interesting' => 5,
    'inaccuracy' || 'dubious' => 6,
    'onlymove' || 'forced' => 7,
    _ => null,
  };
}

final _pgnNamedDirectiveRegex = RegExp(r'\[%([a-zA-Z_]+)([^\]]*)\]');

List<int> _toggleNagList(List<int> current, int nag) {
  // Classification codes deliberately have no generic text glyph, but they
  // still occupy the same editable quality slot as !, ?, and the other NAGs.
  final tappedCategory =
      _isQualityNag(nag) ? NagCategory.quality : getNagDisplay(nag)?.category;
  if (tappedCategory == null) return current;

  final next = List<int>.from(current);
  if (next.contains(nag)) {
    if (tappedCategory == NagCategory.quality) {
      // Imported moves can carry a native badge and its portable !/? partner.
      // Toggling off that assessment must clear both representations.
      next.removeWhere(_isQualityNag);
    } else {
      next.remove(nag);
    }
  } else {
    next.removeWhere((other) {
      final category =
          _isQualityNag(other)
              ? NagCategory.quality
              : getNagDisplay(other)?.category;
      return category == tappedCategory;
    });
    next.add(nag);
  }
  return List<int>.unmodifiable(next);
}

String? _editableCommentForPlacement(ChessMove move, bool before) {
  if (!before) return _firstEditableComment(move.comments);
  final text = (move.startingComments ?? const <String>[])
      .map((comment) => comment.replaceAll(_pgnDirectiveRegex, '').trim())
      .where((comment) => comment.isNotEmpty)
      .join('\n');
  return text.isEmpty ? null : text;
}

ChessMove _withEditableComment(
  ChessMove move,
  String? comment, {
  bool before = false,
}) {
  final nextComment = comment?.trim() ?? '';
  if (before) {
    if ((_editableCommentForPlacement(move, true) ?? '') == nextComment) {
      return move;
    }
    final directives = <String>[
      for (final existing in move.startingComments ?? const <String>[])
        for (final directive in _pgnDirectiveRegex.allMatches(existing))
          directive[0]!,
    ];
    return move.copyWith(
      startingComments: [
        ...directives,
        if (nextComment.isNotEmpty) nextComment,
      ],
    );
  }
  final directives = <String>[];
  for (final existing in move.comments ?? const <String>[]) {
    directives.addAll(_extractNonClockDirectives(existing));
  }
  return move.copyWith(
    comments: <String>[...directives, if (nextComment.isNotEmpty) nextComment],
  );
}

ChessMove _withGraphicCommentary(ChessMove move, Set<cg.Shape> shapes) {
  final nextDirectives = _pgnGraphicDirectivesFromShapes(shapes);
  final preserved = <String>[];

  for (final existing in move.comments ?? const <String>[]) {
    final cleaned =
        existing
            .replaceAll(_pgnGraphicDirectiveRegex, '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
    if (cleaned.isNotEmpty) preserved.add(cleaned);
  }

  return move.copyWith(comments: <String>[...nextDirectives, ...preserved]);
}

List<String> _pgnGraphicDirectivesFromShapes(Set<cg.Shape> shapes) {
  if (shapes.isEmpty) return const <String>[];
  final arrows = <String>[];
  final circles = <String>[];

  for (final shape in shapes) {
    if (shape is cg.Arrow && shape.orig != shape.dest) {
      arrows.add(
        '${_pgnAnnotationColorCode(shape.color)}${shape.orig.name}${shape.dest.name}',
      );
    } else if (shape is cg.Circle) {
      circles.add('${_pgnAnnotationColorCode(shape.color)}${shape.orig.name}');
    }
  }

  return <String>[
    if (arrows.isNotEmpty) '[%cal ${arrows.join(',')}]',
    if (circles.isNotEmpty) '[%csl ${circles.join(',')}]',
  ];
}

String _pgnAnnotationColorCode(Color color) {
  if (color == AnnotationColor.red.color) return 'R';
  if (color == AnnotationColor.blue.color) return 'B';
  if (color == AnnotationColor.yellow.color) return 'Y';
  // A shape read from the PGN is written back with its own letter.
  for (final code in const ['R', 'B', 'Y', 'O']) {
    if (color == _pgnAnnotationColor(code)) return code;
  }
  return 'G';
}

/// What a move's graphic commentary becomes when the reader draws or erases
/// in raw PGN mode, which hides the shapes stored in the game. Those cannot
/// be seen, so they are never erased; the reader's own drawings are.
@visibleForTesting
class RawPgnDrawings {
  /// Hidden shapes the reader drew over, by move: erasing the drawing leaves
  /// the hidden one.
  final Map<String, Set<String>> _drawnOver = <String, Set<String>>{};

  Set<cg.Shape> merge({
    required String move,
    required Iterable<cg.Shape> stored,
    required Set<cg.Shape> shapes,
    required Set<cg.Shape> before,
  }) {
    // Compared as PGN writes them: a drawn shape and the same one read back
    // from the game differ in shade.
    Set<String> codes(Iterable<cg.Shape> of) => {
      for (final shape in of) ..._pgnGraphicDirectivesFromShapes({shape}),
    };
    final shown = codes(before);
    final now = codes(shapes);
    final drawnOver = _drawnOver.putIfAbsent(move, () => <String>{});
    drawnOver.addAll(now.difference(shown).intersection(codes(stored)));
    final erased = shown.difference(now).difference(drawnOver);
    drawnOver.removeAll(shown.difference(now));
    final merged = <String, cg.Shape>{
      for (final shape in stored.followedBy(shapes))
        for (final code in codes([shape])) code: shape,
    }..removeWhere((code, _) => erased.contains(code));
    return merged.values.toSet();
  }
}

String? _insertedLineSourceComment(String? sourceLabel) {
  final clean =
      sourceLabel
          ?.replaceAll(RegExp(r'[\[\]{}]'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
  if (clean == null || clean.isEmpty) return null;
  return '[%src $clean]';
}

/// Tack `plies=N` onto a structured `key=value|...` source label without
/// disturbing existing fields. Returns the input unchanged for plain (legacy)
/// labels so old call-sites keep their flat string formatting.
String? _withInsertionPlies(String? sourceLabel, int plies) {
  if (sourceLabel == null) return null;
  final trimmed = sourceLabel.trim();
  if (trimmed.isEmpty) return null;
  if (plies <= 0) return trimmed;
  if (!trimmed.contains('=')) return trimmed;
  if (RegExp(r'(^|\|)plies=').hasMatch(trimmed)) return trimmed;
  return '$trimmed|plies=$plies';
}

String? _firstEditableComment(List<String>? comments) {
  if (comments == null || comments.isEmpty) return null;
  for (final comment in comments) {
    final clean =
        comment
            .replaceAll(_pgnDirectiveRegex, '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
    if (clean.isNotEmpty) return clean;
  }
  return null;
}

Iterable<String> _extractNonClockDirectives(String comment) sync* {
  for (final match in _pgnDirectiveRegex.allMatches(comment)) {
    final directive = match.group(0);
    if (directive == null) continue;
    if (directive.startsWith('[%clk') || directive.startsWith('[%eval')) {
      continue;
    }
    yield directive;
  }
}

final _pgnDirectiveRegex = RegExp(r'\[%[a-zA-Z]+\s+[^\]]+\]');
final _pgnGraphicDirectiveRegex = RegExp(r'\[%(?:cal|csl)\s+[^\]]+\]');

/// Returns the full sequence of moves played from the start of the game
/// to the position pointed to by [pointer], correctly following any
/// variation hops along the way. Mirrors
/// [ChessGameNavigatorState.fullMovePath] — when a variation begins
/// with a move played by the same colour as the move it branches off,
/// the parent move is replaced (e.g. d4 instead of e4 at ply 0) rather
/// than chained.
List<ChessMove> _pathFromPointer(ChessGame game, ChessMovePointer pointer) {
  final path = <ChessMove>[];
  if (pointer.isEmpty) return path;

  ChessLine? currentList = game.mainline;
  ChessMove? currentMove;

  for (var i = 0; i < pointer.length; i++) {
    final index = pointer[i];

    if (i.isEven) {
      if (currentList == null || index >= currentList.length) break;
      path.addAll(currentList.take(index + 1));
      currentMove = currentList[index];
      if (i == pointer.length - 1) break;
    } else {
      if (currentMove == null ||
          currentMove.variations == null ||
          index >= currentMove.variations!.length) {
        break;
      }
      final variation = currentMove.variations![index];
      if (variation.isNotEmpty && variation.first.turn == currentMove.turn) {
        // Variation that *replaces* the parent move (same colour plays).
        path.removeLast();
      }
      currentList = variation;
    }
  }
  return path;
}

/// Finds the same analyzed move after a canonical refresh reshapes variation
/// indices. Numeric pointers are tree coordinates, so fresh source variations
/// inserted before a private branch can make an old pointer resolve to the
/// wrong line even though it remains structurally valid. The played UCI path is
/// the stable identity for the position the user was analyzing.
ChessMovePointer? _pointerForUciPath(ChessGame game, List<String> targetUcis) {
  if (targetUcis.isEmpty) return const <int>[];

  ChessMovePointer? visitLine(ChessLine line, List<int> prefix) {
    for (var moveIndex = 0; moveIndex < line.length; moveIndex++) {
      final candidate = <int>[...prefix, moveIndex];
      final candidateUcis = <String>[
        for (final move in _pathFromPointer(game, candidate)) move.uci,
      ];
      if (_uciPathsEqual(candidateUcis, targetUcis)) {
        return List<int>.unmodifiable(candidate);
      }

      final variations = line[moveIndex].variations;
      for (
        var variationIndex = 0;
        variationIndex < (variations?.length ?? 0);
        variationIndex++
      ) {
        final found = visitLine(variations![variationIndex], <int>[
          ...candidate,
          variationIndex,
        ]);
        if (found != null) return found;
      }
    }
    return null;
  }

  return visitLine(game.mainline, const <int>[]);
}

ChessMovePointer _pointerForLongestSurvivingUciPrefix(
  ChessGame game,
  List<String> targetUcis,
) {
  for (var length = targetUcis.length; length > 0; length--) {
    final pointer = _pointerForUciPath(game, targetUcis.sublist(0, length));
    if (pointer != null) return pointer;
  }
  return const <int>[];
}

@visibleForTesting
ChessMovePointer? pointerForUciPathForTesting(
  ChessGame game,
  List<String> targetUcis,
) => _pointerForUciPath(game, targetUcis);

@visibleForTesting
ChessMovePointer pointerForLongestSurvivingUciPrefixForTesting(
  ChessGame game,
  List<String> targetUcis,
) => _pointerForLongestSurvivingUciPrefix(game, targetUcis);

bool _uciPathsEqual(List<String> left, List<String> right) {
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}

/// The (FEN, comments) of each ply the board replays for [pointer].
@visibleForTesting
List<(String, List<String>)> boardPlyReplayForTesting(
  ChessGame game,
  ChessMovePointer pointer,
) => [
  for (final ply in _pliesFromPath(
    game.startingFen,
    _pathFromPointer(game, pointer),
  ))
    (ply.position.fen, ply.comments),
];

@visibleForTesting
void clearBoardPlyReplaysForTesting() => _recentPlyReplays.clear();

/// Where the cursor goes when raw PGN mode hides the side line it is in: the
/// mainline position the line branches from. A line stored on mainline move
/// `i` either replaces it (its first move has the same turn, see
/// `notationVariationsAfterMove`) and branches from `[i - 1]`, or the start
/// for `i == 0`, or continues after it and branches from `[i]`. Null when the
/// cursor is already on the mainline or the pointer does not resolve.
@visibleForTesting
ChessMovePointer? rawPgnModeMainlinePointer(
  ChessGame game,
  ChessMovePointer pointer,
) {
  if (pointer.length <= 1) return null;
  final owner = pointer[0];
  final mainline = game.mainline;
  if (owner < 0 || owner >= mainline.length) return null;
  final ownerMove = mainline[owner];
  final variations = ownerMove.variations ?? const <ChessLine>[];
  final index = pointer[1];
  if (index < 0 || index >= variations.length) return null;
  final branch = variations[index];
  final replacesOwner =
      branch.isNotEmpty && branch.first.turn == ownerMove.turn;
  if (!replacesOwner) return <int>[owner];
  return owner > 0 ? <int>[owner - 1] : const <int>[];
}

/// Exercises the same tree replay used by the visible Board badge.
@visibleForTesting
Square? boardMoveBadgeSquareForTesting(
  ChessGame game,
  ChessMovePointer pointer,
) =>
    _pliesFromPath(
      game.startingFen,
      _pathFromPointer(game, pointer),
    ).last.lastMoveSquare;

@visibleForTesting
Widget boardMoveBadgeWidgetForTesting({
  required ChessGame game,
  required ChessMovePointer pointer,
  required double boardSize,
  required bool flipped,
  required Widget child,
}) {
  final square = boardMoveBadgeSquareForTesting(game, pointer);
  if (square == null) return const SizedBox.shrink();
  return _BoardBadge(
    boardSize: boardSize,
    square: square,
    flipped: flipped,
    color: Colors.green,
    sizeFactor: 0.40,
    selfContainedChild: true,
    child: child,
  );
}

/// Replay [path] (a list of moves from the starting position) into a
/// flat list of [_Ply]s — one per visited position, including the
/// initial one. This is the seam between the tree-model state and the
/// rest of the desktop board build (board annotations, PGN comment
/// shapes, last-move squares, …) which all key off `_Ply`.
///
/// The board build calls this on every rebuild, and each ply parses a FEN, so
/// a long game re-parsed its whole line on every step. Recent replays are kept
/// and a path that starts with the same [ChessMove] objects reuses their
/// plies, parsing only the moves after them. Moves are immutable (edits go
/// through `copyWith`), so an identical move always replays the same way.
List<_Ply> _pliesFromPath(String startingFen, List<ChessMove> path) {
  _PlyReplay? base;
  var reused = 0;
  for (final replay in _recentPlyReplays) {
    if (replay.startingFen != startingFen) continue;
    final limit = math.min(path.length, replay.path.length);
    var shared = 0;
    while (shared < limit && identical(path[shared], replay.path[shared])) {
      shared++;
    }
    if (base == null || shared > reused) {
      base = replay;
      reused = shared;
    }
  }
  if (base != null && reused == path.length && reused == base.path.length) {
    _rememberPlyReplay(base);
    return base.plies;
  }

  final Position position0;
  final List<_Ply> out;
  if (base != null) {
    out = base.plies.sublist(0, reused + 1);
    position0 = out.last.position;
  } else {
    Position start;
    try {
      start = Chess.fromSetup(Setup.parseFen(startingFen));
    } catch (_) {
      start = Chess.initial;
    }
    out = <_Ply>[_Ply(position: start, san: null)];
    position0 = start;
  }
  var position = position0;
  for (final m in path.skip(base == null ? 0 : reused)) {
    final move = Move.parse(m.uci);
    Position next;
    try {
      next = Chess.fromSetup(Setup.parseFen(m.fen));
    } catch (_) {
      if (move == null) break;
      next = position.playUnchecked(move);
    }
    out.add(
      _Ply(
        position: next,
        san: m.san,
        nags: m.nags ?? const <int>[],
        comments: m.comments ?? const <String>[],
        move: move,
        lastMoveSquare: _normaliseLastMoveSquare(position, next, move),
      ),
    );
    position = next;
  }
  // A replay that stopped early (unparseable move) covers only the moves it
  // produced plies for.
  final replay = _PlyReplay(
    startingFen,
    List<ChessMove>.unmodifiable(path.take(out.length - 1)),
    List<_Ply>.unmodifiable(out),
  );
  _rememberPlyReplay(replay);
  return replay.plies;
}

class _PlyReplay {
  const _PlyReplay(this.startingFen, this.path, this.plies);

  final String startingFen;
  final List<ChessMove> path;
  final List<_Ply> plies;
}

/// Most recent first. A few entries, so boards in other tabs (and the old and
/// new paths compared on a game update) do not evict each other.
final List<_PlyReplay> _recentPlyReplays = <_PlyReplay>[];
const int _maxRecentPlyReplays = 6;

void _rememberPlyReplay(_PlyReplay replay) {
  _recentPlyReplays.remove(replay);
  _recentPlyReplays.insert(0, replay);
  if (_recentPlyReplays.length > _maxRecentPlyReplays) {
    _recentPlyReplays.removeLast();
  }
}

/// Resolve the [ChessLine] sitting at [pointer]. Used by [_nextPointer]
/// to walk forward across line boundaries.
ChessLine? _lineAt(ChessGame game, ChessMovePointer pointer) {
  ChessLine? line = game.mainline;
  ChessMove? move;
  for (var i = 0; i < pointer.length; i++) {
    final index = pointer[i];
    if (i.isEven) {
      if (line == null || index >= line.length) return null;
      move = line[index];
    } else {
      final variations = move?.variations;
      if (variations == null || index >= variations.length) return null;
      line = variations[index];
    }
  }
  return line;
}

/// Step one move backward in the tree, popping out of a variation back
/// to the parent line when at the start of one. Returns `null` only at
/// the root.
ChessMovePointer? _previousPointer(ChessMovePointer pointer) {
  if (pointer.isEmpty) return null;

  final previous = List<int>.of(pointer);
  if (previous.last > 0) {
    previous.last--;
    return previous;
  }

  if (previous.length >= 3) {
    previous.removeLast(); // move index
    previous.removeLast(); // variation index
    return _previousPointer(previous);
  }

  return const <int>[];
}

/// Exposes the production resolver used by manual forward and its button state.
@visibleForTesting
ChessMovePointer? manualBoardForwardPointerForTesting(
  ChessGame game,
  ChessMovePointer pointer,
) => _nextManualPointer(game, pointer);

@visibleForTesting
ChessMovePointer? traversalBoardForwardPointerForTesting(
  ChessGame game,
  ChessMovePointer pointer,
) => _nextPointer(game, pointer);

/// Stable ownership of the selected position and offered fork choices.
/// Metadata/NAG refreshes and equal-value pointer copies are not navigation.
@visibleForTesting
String boardVariationForkScopeKey({
  required ChessGame game,
  required ChessMovePointer pointer,
  String? sourceGameId,
}) {
  final next = _nextManualPointer(game, pointer);
  final options =
      next == null
          ? null
          : resolveVariationForkOptions(
            game: game,
            current: pointer,
            next: next,
          );
  return jsonEncode(<Object?>[
    sourceGameId ?? game.gameId,
    game.startingFen,
    pointer,
    _pathFromPointer(game, pointer).map((move) => move.uci).toList(),
    next,
    if (options != null)
      for (final option in options)
        <Object?>[
          option.pointer,
          _pathFromPointer(
            game,
            option.pointer,
          ).map((move) => move.uci).toList(),
        ],
  ]);
}

// Separate the manual-forward policy from cross-line replay/navigation.
ChessMovePointer? _nextManualPointer(ChessGame game, ChessMovePointer pointer) {
  if (pointer.length >= 3) {
    final line = _lineAt(game, pointer);
    if (line == null || pointer.last + 1 >= line.length) return null;
  }
  return _nextPointer(game, pointer);
}

/// Step one move forward in the tree, walking up through parent lines
/// when the current line is exhausted. Returns `null` at the leaf of
/// the mainline.
ChessMovePointer? _nextPointer(ChessGame game, ChessMovePointer pointer) {
  if (game.mainline.isEmpty) return null;

  if (pointer.isEmpty) return <int>[0];

  final currentLine = _lineAt(game, pointer);
  if (currentLine == null) return null;

  final lastIndex = pointer.last;
  if (lastIndex + 1 < currentLine.length) {
    final next = List<int>.of(pointer);
    next.last = lastIndex + 1;
    return next;
  }

  var parentPointer = List<int>.of(pointer);
  while (parentPointer.length >= 2) {
    parentPointer.removeLast(); // move index
    parentPointer.removeLast(); // variation index
    final parentLine = _lineAt(game, parentPointer);
    if (parentLine == null) continue;
    if (parentPointer.isEmpty) continue;
    final parentIndex = parentPointer.last;
    if (parentIndex + 1 < parentLine.length) {
      final next = List<int>.of(parentPointer);
      next.last = parentIndex + 1;
      return next;
    }
  }

  return null;
}

/// Cycle between sibling lines at the branch column the cursor sits on.
///
/// "Branch column" = the move position whose alternative continuations
/// are the variations attached to it. For a pointer on the mainline,
/// that move *is* the anchor; for a pointer inside a variation, the
/// anchor is the parent move that owns the containing variation.
///
/// Cycle order: anchor (mainline at this column) → variation 0 head →
/// variation 1 head → … . `delta == 1` moves to the next entry; `-1`
/// moves to the previous. Returns `null` when there are no siblings at
/// the column, or when the cycle step would fall off either end —
/// callers fall back to a plain `goPrev`/`goNext` step in that case so
/// the keys never feel dead.
ChessMovePointer? _siblingCycle(
  ChessGame game,
  ChessMovePointer pointer,
  int delta,
) {
  if (pointer.isEmpty) return null;
  final anchorLen = pointer.length == 1 ? 1 : pointer.length - 2;
  final anchorPtr = pointer.sublist(0, anchorLen);
  final anchorMove = _moveAtPointer(game, anchorPtr);
  if (anchorMove == null) return null;
  final vars = anchorMove.variations ?? const <ChessLine>[];
  if (vars.isEmpty) return null;
  final entries = <ChessMovePointer>[
    anchorPtr,
    for (var v = 0; v < vars.length; v++) <int>[...anchorPtr, v, 0],
  ];
  final currentRow = pointer.length == anchorLen ? 0 : pointer[anchorLen] + 1;
  final newRow = currentRow + delta;
  if (newRow < 0 || newRow >= entries.length) return null;
  return entries[newRow];
}

class _PrevMoveIntent extends Intent {
  const _PrevMoveIntent();
}

class _NextMoveIntent extends Intent {
  const _NextMoveIntent();
}

class _FirstMoveIntent extends Intent {
  const _FirstMoveIntent();
}

class _LastMoveIntent extends Intent {
  const _LastMoveIntent();
}

class _PrevVariationIntent extends Intent {
  const _PrevVariationIntent();
}

class _NextVariationIntent extends Intent {
  const _NextVariationIntent();
}

class _UndoLastEditIntent extends Intent {
  const _UndoLastEditIntent();
}

class _FlipBoardIntent extends Intent {
  const _FlipBoardIntent();
}

class _CopyPgnIntent extends Intent {
  const _CopyPgnIntent();
}

class _PastePgnIntent extends Intent {
  const _PastePgnIntent();
}

class _SavePgnIntent extends Intent {
  const _SavePgnIntent();
}

class _SaveGameToLibraryIntent extends Intent {
  const _SaveGameToLibraryIntent();
}

class _CommentAfterMoveIntent extends Intent {
  const _CommentAfterMoveIntent();
}

class _PlayEngineMoveIntent extends Intent {
  const _PlayEngineMoveIntent();
}

class _ClearAnalysisIntent extends Intent {
  const _ClearAnalysisIntent();
}

class _ShowEventInfoIntent extends Intent {
  const _ShowEventInfoIntent();
}

class _ToggleEngineIntent extends Intent {
  const _ToggleEngineIntent();
}

class _OpenExplorerIntent extends Intent {
  const _OpenExplorerIntent();
}

class _OpenBoardSettingsIntent extends Intent {
  const _OpenBoardSettingsIntent();
}

class _PrevGameIntent extends Intent {
  const _PrevGameIntent();
}

class _NextGameIntent extends Intent {
  const _NextGameIntent();
}

class _AutoReplayIntent extends Intent {
  const _AutoReplayIntent();
}

class _CollapseAllVariationsIntent extends Intent {
  const _CollapseAllVariationsIntent();
}

class _ExpandAllVariationsIntent extends Intent {
  const _ExpandAllVariationsIntent();
}

class _BoardActionIntent extends Intent {
  const _BoardActionIntent(this.action);

  final BoardActionKey action;
}

/// Maps the user-facing [BoardActionKey] enum onto a stable [Intent]
/// instance per action. Returning `null` means "this action has no
/// keyboard intent yet" — currently every action is bound, but the
/// helper keeps the door open for future entries.
Intent? _intentFor(BoardActionKey action) {
  switch (action) {
    case BoardActionKey.prevMove:
      return const _PrevMoveIntent();
    case BoardActionKey.nextMove:
      return const _NextMoveIntent();
    case BoardActionKey.previousNotationLine:
    case BoardActionKey.nextNotationLine:
      return _BoardActionIntent(action);
    case BoardActionKey.firstMove:
      return const _FirstMoveIntent();
    case BoardActionKey.lastMove:
      return const _LastMoveIntent();
    case BoardActionKey.prevVariation:
      return const _PrevVariationIntent();
    case BoardActionKey.nextVariation:
      return const _NextVariationIntent();
    case BoardActionKey.undoLastEdit:
      return const _UndoLastEditIntent();
    case BoardActionKey.flipBoard:
      return const _FlipBoardIntent();
    case BoardActionKey.copyPgn:
      return const _CopyPgnIntent();
    case BoardActionKey.pastePgn:
      return const _PastePgnIntent();
    case BoardActionKey.savePgnFile:
      return const _SavePgnIntent();
    case BoardActionKey.saveGameToLibrary:
      return const _SaveGameToLibraryIntent();
    case BoardActionKey.commentAfterMove:
      return const _CommentAfterMoveIntent();
    case BoardActionKey.playEngineMove:
      return const _PlayEngineMoveIntent();
    case BoardActionKey.clearAnalysis:
      return const _ClearAnalysisIntent();
    case BoardActionKey.showEventInfo:
      return const _ShowEventInfoIntent();
    case BoardActionKey.toggleEngine:
      return const _ToggleEngineIntent();
    case BoardActionKey.openExplorer:
      return const _OpenExplorerIntent();
    case BoardActionKey.openPositionSetup:
      return _BoardActionIntent(action);
    case BoardActionKey.openBoardSettings:
      return const _OpenBoardSettingsIntent();
    case BoardActionKey.prevGame:
      return const _PrevGameIntent();
    case BoardActionKey.nextGame:
      return const _NextGameIntent();
    case BoardActionKey.autoReplay:
      return const _AutoReplayIntent();
    case BoardActionKey.goToMoveNumber:
    case BoardActionKey.makeNextMoveVariation:
    case BoardActionKey.enterNullMove:
    case BoardActionKey.deleteVariation:
    case BoardActionKey.switchNotationView:
    case BoardActionKey.toggleRawPgn:
    case BoardActionKey.rightRailPreviousTab:
    case BoardActionKey.rightRailNextTab:
    case BoardActionKey.rightRailPreviousTable:
    case BoardActionKey.rightRailNextTable:
    case BoardActionKey.rightRailActivateSelection:
    case BoardActionKey.closeVariation:
    case BoardActionKey.increaseEngineLines:
    case BoardActionKey.decreaseEngineLines:
    case BoardActionKey.scrollNotationUp:
    case BoardActionKey.scrollNotationDown:
    case BoardActionKey.cutRemainingMoves:
    case BoardActionKey.cutPreviousMoves:
    case BoardActionKey.clearVariationsAndComments:
    case BoardActionKey.commentBeforeMove:
    case BoardActionKey.annotateGoodMove:
    case BoardActionKey.annotateBrilliant:
    case BoardActionKey.annotateMistake:
    case BoardActionKey.annotateBlunder:
    case BoardActionKey.annotateInteresting:
    case BoardActionKey.annotateDubious:
    case BoardActionKey.clearAnnotation:
    case BoardActionKey.promoteVariation:
    case BoardActionKey.deleteGraphicCommentary:
    case BoardActionKey.trainingCommentary:
    case BoardActionKey.correspondenceHeader:
    case BoardActionKey.correspondenceMove:
    case BoardActionKey.replaceGame:
    case BoardActionKey.insertBestVariation:
    case BoardActionKey.showThreat:
    case BoardActionKey.calculateNextBestMove:
    case BoardActionKey.togglePhotosWindow:
    case BoardActionKey.toggleNotationWindow:
    case BoardActionKey.toggleBoardFocus:
    case BoardActionKey.closeWindow:
      return _BoardActionIntent(action);
    // Play's help keys belong to a game against a bot, not the Board.
    case BoardActionKey.playHelpAll:
    case BoardActionKey.playHelpEngineLines:
    case BoardActionKey.playHelpEvalBar:
    case BoardActionKey.playHelpArrows:
    case BoardActionKey.playHelpMoveMarks:
    case BoardActionKey.playHelpExplorer:
    case BoardActionKey.playHelpTobyPredictions:
    case BoardActionKey.playHelpTobyBar:
    case BoardActionKey.playHelpArrowEvals:
      return null;
  }
}

/// Use the presentation workspace of this board, including in split view.
List<Widget> _rightRailBoardSecondaryActions({
  required String workspace,
  required VoidCallback onFlipBoard,
  required VoidCallback onShareGame,
}) => [
  _RailIconAction(
    key: const ValueKey('board-flip'),
    tooltip: 'Flip board',
    icon: Icons.flip_camera_android_rounded,
    onPress: onFlipBoard,
  ),
  DesktopBoardViewSelector(
    key: const ValueKey('board-view-selector'),
    workspace: workspace,
    toolbar: true,
  ),
  _RailIconAction(
    key: const ValueKey('board-share'),
    tooltip: 'Share Game',
    icon: Icons.share_rounded,
    onPress: onShareGame,
  ),
];

@visibleForTesting
List<Widget> boardSecondaryToolbarActionsForTesting({
  required VoidCallback onFlipBoard,
  required VoidCallback onShareGame,
}) => _rightRailBoardSecondaryActions(
  workspace: 'board:toolbar-test',
  onFlipBoard: onFlipBoard,
  onShareGame: onShareGame,
);

/// What "Play from here" starts a game with.
enum PlayFromHereSeedKind {
  /// Not offered.
  none,

  /// The position alone.
  fen,

  /// The position and the line that led to it.
  line,
}

/// "Play from here" on a board (CONTRACT §8 and §10). A played game keeps
/// the line it started from, so on a collection game it is a copy and a
/// save: offered only when this reader may do both, and at `moves` a line
/// that runs through the author's variations starts from the position
/// alone. Every other board plays from the line, as before.
@visibleForTesting
PlayFromHereSeedKind collectionPlayFromHereSeed({
  required bool isCollectionBoard,
  required bool allowGameCopy,
  required bool allowGameSave,
  required CollectionCopyLevel copyLevel,
  required bool inVariation,
}) {
  if (!isCollectionBoard) return PlayFromHereSeedKind.line;
  if (!allowGameCopy ||
      !allowGameSave ||
      copyLevel == CollectionCopyLevel.none) {
    return PlayFromHereSeedKind.none;
  }
  if (copyLevel != CollectionCopyLevel.full && inVariation) {
    return PlayFromHereSeedKind.fen;
  }
  return PlayFromHereSeedKind.line;
}

@visibleForTesting
List<Widget> boardGameToolbarActionsForTesting({
  required VoidCallback onSaveGame,
  required VoidCallback? onPlayFromHere,
  VoidCallback? onPlayAgain,
  bool canSaveGame = true,
}) => _rightRailBoardActions(
  headers: const {'Event': 'Toolbar verification'},
  eventInfoTrigger: 0,
  onOpenOpening: null,
  onPlayFromHere: onPlayFromHere,
  onSaveGame: onSaveGame,
  canSaveGame: canSaveGame,
  saveShortcutLabel: 'Ctrl+S',
  onPlayAgain: onPlayAgain,
);

List<Widget> _rightRailBoardActions({
  required Map<String, String> headers,
  required int eventInfoTrigger,
  required VoidCallback? onOpenOpening,
  required VoidCallback? onPlayFromHere,
  required VoidCallback onSaveGame,
  required bool canSaveGame,
  required String? saveShortcutLabel,
  VoidCallback? onPlayAgain,
}) => [
  _RailIconAction(
    key: const ValueKey('board-save'),
    tooltip:
        saveShortcutLabel == null
            ? 'Save game'
            : 'Save game  •  $saveShortcutLabel',
    icon: FIcons.bookmarkPlus,
    onPress: canSaveGame ? onSaveGame : null,
  ),
  if (onPlayAgain != null)
    _RailIconAction(
      key: const ValueKey('board-play-again'),
      tooltip: 'Play again',
      icon: Icons.replay_rounded,
      primary: true,
      onPress: onPlayAgain,
    ),
  if (onPlayFromHere != null)
    _RailIconAction(
      key: const ValueKey('board-play-from-here'),
      tooltip: 'Play from here',
      icon: Icons.sports_esports_outlined,
      primary: true,
      onPress: onPlayFromHere,
    ),
  SizedBox.square(
    key: const ValueKey('board-event-info'),
    dimension: 40,
    child: EventInfoPopover(
      headers: headers,
      openTrigger: eventInfoTrigger,
      onOpenOpening: onOpenOpening,
    ),
  ),
];

/// Keeps the PiP controller in a dedicated top row while the responsive game
/// surface below retains its complete board, evaluation bar, and player rows.
/// Pointer hover or a board tap reveals only the navigation/restore overlay.
class _PictureInPictureBoardOverlay extends StatefulWidget {
  const _PictureInPictureBoardOverlay({
    required this.enabled,
    required this.onPreviousGame,
    required this.onRestoreMainWindow,
    required this.onDismiss,
    required this.onNextGame,
    required this.child,
  });

  final bool enabled;
  final VoidCallback onPreviousGame;
  final VoidCallback onRestoreMainWindow;
  final VoidCallback onDismiss;
  final VoidCallback onNextGame;
  final Widget child;

  @override
  State<_PictureInPictureBoardOverlay> createState() =>
      _PictureInPictureBoardOverlayState();
}

class _PictureInPictureBoardOverlayState
    extends State<_PictureInPictureBoardOverlay> {
  Timer? _touchHideTimer;
  bool _hovered = false;
  bool _controlsVisible = false;

  @override
  void didUpdateWidget(_PictureInPictureBoardOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && oldWidget.enabled) {
      _touchHideTimer?.cancel();
      _hovered = false;
      _controlsVisible = false;
    }
  }

  @override
  void dispose() {
    _touchHideTimer?.cancel();
    super.dispose();
  }

  void _showForPointer() {
    _touchHideTimer?.cancel();
    if (!_hovered || !_controlsVisible) {
      setState(() {
        _hovered = true;
        _controlsVisible = true;
      });
    }
  }

  void _hideForPointer() {
    _touchHideTimer?.cancel();
    if (_hovered || _controlsVisible) {
      setState(() {
        _hovered = false;
        _controlsVisible = false;
      });
    }
  }

  void _toggleForTap() {
    _touchHideTimer?.cancel();
    final next = !_controlsVisible;
    setState(() => _controlsVisible = next);
    if (next && !_hovered) {
      _touchHideTimer = Timer(const Duration(seconds: 3), () {
        if (mounted && !_hovered) {
          setState(() => _controlsVisible = false);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;

    return MouseRegion(
      onEnter: (_) => _showForPointer(),
      onHover: (_) => _showForPointer(),
      onExit: (_) => _hideForPointer(),
      child: Column(
        children: [
          SizedBox(
            height: DesktopWindow.pictureInPictureControllerHeight,
            child: _PictureInPictureTopController(
              onRestoreMainWindow: widget.onRestoreMainWindow,
              onDismiss: widget.onDismiss,
            ),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _toggleForTap,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  widget.child,
                  Positioned.fill(
                    child: ExcludeSemantics(
                      excluding: !_controlsVisible,
                      child: IgnorePointer(
                        ignoring: !_controlsVisible,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 140),
                          curve: Curves.easeOut,
                          opacity: _controlsVisible ? 1 : 0,
                          child: ColoredBox(
                            color: Colors.black.withValues(alpha: 0.52),
                            child: FTheme(
                              data: context.chessColors.forui,
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  _PictureInPictureOverlayButton(
                                    tooltip: 'Previous live game',
                                    icon:
                                        Icons
                                            .keyboard_double_arrow_left_rounded,
                                    onPress: widget.onPreviousGame,
                                  ),
                                  _PictureInPictureOverlayButton(
                                    tooltip: _pictureInPictureReturnLabel,
                                    icon: Icons.fullscreen_rounded,
                                    emphasized: true,
                                    onPress: widget.onRestoreMainWindow,
                                  ),
                                  _PictureInPictureOverlayButton(
                                    tooltip: 'Next live game',
                                    icon:
                                        Icons
                                            .keyboard_double_arrow_right_rounded,
                                    onPress: widget.onNextGame,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PictureInPictureTopController extends StatelessWidget {
  const _PictureInPictureTopController({
    required this.onRestoreMainWindow,
    required this.onDismiss,
  });

  final VoidCallback onRestoreMainWindow;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        border: Border(
          bottom: BorderSide(color: context.chessColors.divider, width: 1),
        ),
      ),
      child: Row(
        children: [
          const SizedBox(width: 4),
          _PictureInPictureTopBarButton(
            tooltip: _pictureInPictureReturnLabel,
            icon: Icons.fullscreen_rounded,
            onPress: onRestoreMainWindow,
          ),
          Expanded(
            child: SizedBox.expand(
              // The browser's PiP window is moved by its own title bar;
              // window_manager has no window to drag there.
              child:
                  kIsWeb
                      ? _pictureInPictureTitle(context)
                      : Semantics(
                        label: 'Drag picture in picture window',
                        child: DragToMoveArea(
                          child: _pictureInPictureTitle(context),
                        ),
                      ),
            ),
          ),
          _PictureInPictureTopBarButton(
            tooltip: 'Close picture in picture',
            icon: Icons.close_rounded,
            onPress: onDismiss,
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

/// The browser's PiP window returns to the page's tab, not a window.
const String _pictureInPictureReturnLabel =
    kIsWeb ? 'Return to the ChessEver tab' : 'Return to main window';

Widget _pictureInPictureTitle(BuildContext context) => Padding(
  padding: EdgeInsets.symmetric(horizontal: 8),
  child: Align(
    alignment: Alignment.centerLeft,
    child: Text(
      'ChessEver',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.chessColors.foreground,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    ),
  ),
);

class _PictureInPictureTopBarButton extends StatelessWidget {
  const _PictureInPictureTopBarButton({
    required this.tooltip,
    required this.icon,
    required this.onPress,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    return DesktopTooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: FTheme(
          data: context.chessColors.forui,
          child: SizedBox.square(
            dimension: 32,
            child: FButton.icon(
              style: FButtonStyle.ghost(
                (style) => style.copyWith(
                  decoration: FWidgetStateMap({
                    WidgetState.hovered | WidgetState.pressed: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    WidgetState.any: const BoxDecoration(
                      color: Colors.transparent,
                    ),
                  }),
                  iconContentStyle:
                      (content) => content.copyWith(padding: EdgeInsets.zero),
                ),
              ),
              onPress: onPress,
              child: Icon(
                icon,
                size: 18,
                color: context.chessColors.foreground,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PictureInPictureOverlayButton extends StatelessWidget {
  const _PictureInPictureOverlayButton({
    required this.tooltip,
    required this.icon,
    required this.onPress,
    this.emphasized = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPress;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final size = emphasized ? 62.0 : 54.0;
    return DesktopTooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: SizedBox.square(
          dimension: size,
          child: FButton.icon(
            style: FButtonStyle.ghost(
              (style) => style.copyWith(
                decoration: FWidgetStateMap({
                  WidgetState.hovered | WidgetState.pressed: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  WidgetState.any: const BoxDecoration(
                    color: Colors.transparent,
                    shape: BoxShape.circle,
                  ),
                }),
                contentStyle:
                    (content) => content.copyWith(padding: EdgeInsets.zero),
              ),
            ),
            onPress: onPress,
            child: Icon(icon, size: emphasized ? 38 : 36, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

class _RailIconAction extends StatelessWidget {
  const _RailIconAction({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPress,
    this.primary = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPress;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final color =
        primary ? context.chessColors.accent : context.chessColors.secondary;
    return FTheme(
      data: context.chessColors.forui,
      child: DesktopTooltip(
        message: tooltip,
        child: SizedBox.square(
          dimension: 40,
          child: FButton.icon(
            style: FButtonStyle.ghost(
              (style) => style.copyWith(
                contentStyle:
                    (content) => content.copyWith(padding: EdgeInsets.zero),
              ),
            ),
            onPress: onPress,
            child: Icon(icon, size: 21, color: color, semanticLabel: tooltip),
          ),
        ),
      ),
    );
  }
}

/// True when [move] is a pawn moving from the 7th to the 8th rank
/// (white) or from the 2nd to the 1st rank (black) and carries no
/// promotion role yet — meaning chessground emitted it without
/// `withPromotion(...)` and the pane needs to raise the picker.
///
/// Mirrors `chess_board_screen_provider_new.dart`'s `isPromotionPawnMove`
/// so desktop and mobile classify promotion moves identically.
bool _isPromotionPawnMove(Position position, NormalMove move) {
  if (move.promotion != null) return false;
  if (position.board.roleAt(move.from) != Role.pawn) return false;
  return (move.to.rank == Rank.first && position.turn == Side.black) ||
      (move.to.rank == Rank.eighth && position.turn == Side.white);
}

GamesTourModel? _boardLikeGameForTab(BoardTabGameArgs? args) {
  final sourceGame = args?.sourceGame;
  if (args != null &&
      sourceGame != null &&
      (args.accessContext?.isCollectionContent ?? false)) {
    // A collection game is liked as its copy level lets it out (CONTRACT
    // §10): the published PGN, or its moves only. Never looked up by id.
    final level = args.gameCopyLevel;
    if (level == CollectionCopyLevel.none || !pgnHasMoves(args.pgn)) {
      return null;
    }
    return desktopLikeableBoardGame(
      sourceGame.copyWith(pgn: collectionCopyPgn(args.pgn, level)),
    );
  }
  if (args == null ||
      args.accessContext?.origin != DesktopDiscoveryOrigin.miniatures) {
    return desktopLikeableBoardGame(sourceGame);
  }
  // The list carries only a Gamebase ID. Wait for the board's PGN so a
  // broadcast copy can't display or create a like under the wrong ID.
  if (!pgnHasMoves(args.pgn)) return null;

  var game = sourceGame;
  if (game == null) {
    // Route rail opens and detached boards can have only a summary.
    final summary =
        args.routeGames.where((row) => row.id == args.gameId).firstOrNull ??
        args.eventGames.where((row) => row.id == args.gameId).firstOrNull;
    if (summary == null) return null;
    game = gamesTourModelFromTournamentSummary(
      summary,
      source: GameSource.gamebase,
    );
  }
  if (game.source != GameSource.gamebase) return desktopLikeableBoardGame(game);

  final headers = PgnGame.parsePgn(args.pgn).headers;
  final broadcastId =
      headers['ChessEverSource'] == 'broadcasting_supabase'
          ? headers['ChessEverGameId']?.trim()
          : null;
  return desktopLikeableBoardGame(
    game.copyWith(
      pgn: args.pgn,
      sourceGameId: broadcastId == '' ? null : broadcastId,
    ),
  );
}

/// The game a board's Like button acts on: the phone's likeable sources
/// (`_isLikeableGameSource`), broadcast, Gamebase, TWIC and saved analyses,
/// whose like identity is their original game (`GamesTourModel.likeId`).
@visibleForTesting
GamesTourModel? desktopLikeableBoardGame(GamesTourModel? game) {
  if (game == null || game.likeId.trim().isEmpty) return null;
  return switch (game.source) {
    GameSource.supabase ||
    GameSource.gamebase ||
    GameSource.twic ||
    GameSource.savedAnalysis => game,
    _ => null,
  };
}

@visibleForTesting
bool shouldOfferClearAnalysis({
  required ChessGame game,
  required bool hasShapes,
  required bool hasUserNags,
  required bool hasGameReport,
}) =>
    gameHasClearableAnalysis(game) || hasShapes || hasUserNags || hasGameReport;

/// Whether the loaded PGN contains annotations beyond its raw mainline.
/// Board arrows/circles and user-overlay NAGs live in providers and are checked
/// separately by the owning pane.
@visibleForTesting
bool gameHasClearableAnalysis(ChessGame game) {
  return game.rootComments.isNotEmpty ||
      _gameHasVariations(game) ||
      _gameHasComments(game) ||
      _gameHasNags(game) ||
      _gameHasMachineAnnotations(game) ||
      (game.detachedRootAnalysis?.any((line) => line.isNotEmpty) ?? false);
}

bool _gameHasVariations(ChessGame game) =>
    game.mainline.any(_moveHasVariations);

bool _gameHasComments(ChessGame game) => game.mainline.any(
  (move) => [
    ...?move.comments,
    ...?move.startingComments,
  ].any((comment) => comment.trim().isNotEmpty),
);

bool _gameHasNags(ChessGame game) =>
    game.mainline.any((move) => move.nags?.isNotEmpty ?? false);

bool _gameHasMachineAnnotations(ChessGame game) => game.mainline.any(
  (move) =>
      (move.eval?.trim().isNotEmpty ?? false) ||
      (move.clockTime?.trim().isNotEmpty ?? false),
);

bool _moveHasVariations(ChessMove move) => move.variations?.isNotEmpty ?? false;

/// Return the same game when clean; otherwise preserve metadata and the raw
/// mainline while removing comments, NAGs, evaluations, clocks, and every side
/// or detached-root variation.
@visibleForTesting
ChessGame clearGameAnalysis(ChessGame game) {
  if (!gameHasClearableAnalysis(game)) return game;
  return game.copyWith(
    rootComments: const <String>[],
    mainline: <ChessMove>[
      for (final move in game.mainline)
        ChessMove(
          num: move.num,
          fen: move.fen,
          san: move.san,
          uci: move.uci,
          turn: move.turn,
          comments: const <String>[],
          nags: const <int>[],
        ),
    ],
    detachedRootAnalysis: null,
    overrideDetachedRootAnalysis: true,
  );
}

/// Suggest a default filename for "Save PGN to file…" — pulls from PGN
/// headers when available so the user gets `Carlsen-Nepo-2024-r5.pgn`
/// instead of an undifferentiated `game.pgn`.
String _suggestPgnFileName(Map<String, String> headers) {
  String sanitise(String s) {
    return s
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '')
        .replaceAll(RegExp(r'_+'), '_');
  }

  final parts = <String>[];
  final white = sanitise(headers['White'] ?? '');
  final black = sanitise(headers['Black'] ?? '');
  if (white.isNotEmpty || black.isNotEmpty) {
    parts.add(
      '${white.isEmpty ? 'White' : white}-${black.isEmpty ? 'Black' : black}',
    );
  }
  final round = sanitise(headers['Round'] ?? '');
  if (round.isNotEmpty) parts.add('R$round');
  final date = (headers['Date'] ?? '').replaceAll('.', '-');
  if (date.isNotEmpty && date != '????-??-??') {
    parts.add(sanitise(date));
  }
  if (parts.isEmpty) return 'game.pgn';
  return '${parts.join('_')}.pgn';
}

String? _firstClockDisplay(
  String? first,
  String? second,
  String? third,
  String? fallback,
) {
  for (final value in [first, second, third, fallback]) {
    final trimmed = value?.trim();
    if (hasUsableClockDisplay(trimmed)) return trimmed;
  }
  return null;
}

/// A player's rating for Toby: the event row's, else the PGN tag's. Null
/// when neither is a plausible rating, so Gamebase can mirror the other side
/// or assume a default.
int? _tobyRating(int? sourceRating, String? pgnElo) =>
    tobyRating(sourceRating) ?? tobyRating(int.tryParse((pgnElo ?? '').trim()));

class _BoardArea extends ConsumerWidget {
  const _BoardArea({
    required this.tabId,
    required this.boardRenderKey,
    required this.shareCaptureKey,
    required this.fen,
    required this.analysisFen,
    required this.tobyPanel,
    required this.tobyTarget,
    required this.tobyResult,
    required this.tobyPositionKey,
    required this.threatMode,
    required this.flipped,
    required this.sideToMove,
    required this.playerSide,
    required this.validMoves,
    required this.isCheck,
    required this.lastMove,
    required this.onMove,
    required this.promotionMove,
    required this.onPromotionSelection,
    required this.pgnHeaders,
    required this.pgnShapes,
    required this.boardAnnotation,
    required this.boardAnnotationGlyph,
    required this.boardAnnotationSquare,
    required this.gameEnding,
    required this.showFinishedResult,
    required this.onWheelStep,
    required this.onPresentationJump,
    required this.onPresentationFlip,
    required this.onPresentationPlayPause,
    required this.isLiveAtTip,
    required this.isOnScreen,
    required this.focusMode,
    required this.pictureInPicture,
    required this.pictureInPictureControl,
    this.compact = false,
    required this.onPreviousGame,
    required this.onRestoreMainWindow,
    required this.onDismissPictureInPicture,
    required this.onNextGame,
    required this.boardSizePreference,
    required this.onBoardSizeChanged,
    required this.onBoardSizeReset,
    required this.onBoardSizeChangeEnd,
    required this.suppressEngineAnalysis,
    this.onGraphicCommentaryChanged,
    this.onColumnFitWidthChanged,
    this.onToggleThreatMode,
    this.resizable = true,
    this.activeGameId,
    this.boardArgs,
    this.whiteClock,
    this.blackClock,
    this.sourceGame,
    this.viewSource = ChessboardView.tour,
  });

  final String tabId;
  final String boardRenderKey;
  final GlobalKey shareCaptureKey;
  final String fen;
  final String analysisFen;

  /// Toby's per-board state. The board draws its arrow (in
  /// [_BoardWithAnnotations] only) and drops its hover on a right-click.
  final TobyPanelController tobyPanel;

  /// What Toby reads for this board (the Toby Predicts view's target too),
  /// and the game's result when it is over on the board. The Toby bar on
  /// the board's right draws them.
  final TobyTarget tobyTarget;
  final TobyWdl? tobyResult;

  /// The FEN of the board's own position (not a previewed line): the Toby
  /// bar keeps old values only while they describe it.
  final String tobyPositionKey;
  final bool threatMode;

  /// Toggles Show Threat when the reader right-clicks the empty dark area
  /// around the board. Null in picture-in-picture.
  final VoidCallback? onToggleThreatMode;
  final bool flipped;
  final Side sideToMove;
  final cg.PlayerSide playerSide;
  final cg.ValidMoves validMoves;
  final bool isCheck;
  final Move? lastMove;
  final void Function(Move move, {bool? viaDragAndDrop}) onMove;

  /// Pawn move that's pending a promotion-piece pick. Non-null means
  /// chessground will render the four-piece selector overlay; null
  /// means no pending pick. The board pane sets this from `onMove`
  /// when a pawn lands on the back rank without a promotion role.
  final NormalMove? promotionMove;

  /// Fired when the user picks a piece in the chessground promotion
  /// selector — or when they cancel (null role). The pane applies
  /// `pending.withPromotion(role)` and clears [promotionMove].
  final void Function(Role? role) onPromotionSelection;

  /// Headers parsed out of the currently-loaded PGN. The board pane
  /// stashes these in a hook ref each time `applyPgn` runs so we can
  /// derive player names/federation/title/rating from the PGN itself,
  /// independent of whether the user got here via a tournament card,
  /// drag-drop, or a saved Library analysis.
  final Map<String, String> pgnHeaders;

  /// Most recent PGN-baked clock annotations for each side at the
  /// active pointer. `null` means the loaded game has no `[%clk …]`
  /// markers (rare for broadcasts; common for old-master archives), in
  /// which case the clock badge is omitted altogether.
  final String? whiteClock;
  final String? blackClock;

  /// Active live game stream id. Only the player headers subscribe to its
  /// clock fields, so broadcast ticks don't rebuild the board surface.
  final String? activeGameId;

  /// Active Board tab args, including the event game list carried by the tab.
  final BoardTabGameArgs? boardArgs;

  /// Source tournament row for this board tab, when opened from a live
  /// tournament/feed card.
  final GamesTourModel? sourceGame;

  /// Mobile board source equivalent for the tab that opened this board.
  final ChessboardView viewSource;

  /// True iff the loaded game is a live broadcast AND the user is sitting
  /// on the mainline tip. Drives whether the player clocks tick down
  /// against wall-clock (live tip) or render a static PGN-baked figure
  /// (any earlier move, or finished game).
  final bool isLiveAtTip;

  /// The board is on screen (focused, or a visible split cell): its clock
  /// ticks live.
  final bool isOnScreen;
  final bool suppressEngineAnalysis;

  /// `[%cal …]` arrows + `[%csl …]` square circles authored into the
  /// current move's PGN comment. Merged with user-drawn annotations.
  final List<cg.Shape> pgnShapes;

  /// Lichess analysis classification (or mapped quality NAG) to render as
  /// an SVG badge on [boardAnnotationSquare]. `null` when no badge.
  final LichessMoveAnnotation? boardAnnotation;

  /// Fallback glyph badge for NAGs that don't map to a Lichess SVG (=, ±,
  /// ⩲, !? etc.). Only used when [boardAnnotation] is null.
  final NagDisplay? boardAnnotationGlyph;

  /// Destination square the badge anchors to (the move's landing square,
  /// king square for castling). `null` outside of moves.
  final Square? boardAnnotationSquare;

  /// End-of-game effect descriptor. Non-null only at the final mainline
  /// ply of a finished game; drives the king-tilt / peace-icon overlay.
  final _GameEndingData? gameEnding;

  /// Finished-game outcome capsules stay visible at move zero and the
  /// original terminal ply, but remain quiet while browsing other positions.
  final bool showFinishedResult;

  final ValueChanged<int> onWheelStep;
  final ValueChanged<int> onPresentationJump;
  final VoidCallback onPresentationFlip;
  final VoidCallback onPresentationPlayPause;
  final bool focusMode;
  final bool pictureInPicture;
  final BoardPictureInPictureControl? pictureInPictureControl;
  final bool compact;
  final VoidCallback onPreviousGame;
  final VoidCallback onRestoreMainWindow;
  final VoidCallback onDismissPictureInPicture;
  final VoidCallback onNextGame;

  /// Listened to inside the board's layout only, so a resize-grip drag
  /// rebuilds the board area and not the pane that owns it.
  final ValueListenable<double?> boardSizePreference;
  final ValueChanged<double> onBoardSizeChanged;
  final VoidCallback onBoardSizeReset;
  final VoidCallback onBoardSizeChangeEnd;
  final GraphicCommentaryChanged? onGraphicCommentaryChanged;

  /// Reports [desktopBoardColumnFitWidth] for the current height and board
  /// size, so the pane can lend the board column's dead space to the
  /// Analysis rail.
  final ValueChanged<double>? onColumnFitWidthChanged;

  /// Whether the reader can drag the board to another size.
  final bool resizable;

  static const double _evalBarWidth = 24.0;
  static const double _evalBarGap = 12.0;
  static const double headerHeight = 48.0;
  static const double headerGap = 4.0;

  /// What each player row grows by where the board leaves height over.
  static const double _roomyRowGrowth = 14.0;
  static const double evalBarReservation = _evalBarWidth + _evalBarGap;

  /// The Toby bar on the board's right: the eval bar's width and gap.
  static const double _tobyBarWidth = _evalBarWidth;
  static const double _tobyBarGap = _evalBarGap;
  static const double tobyBarReservation = _tobyBarWidth + _tobyBarGap;

  double get _barGap => compact ? kPhoneGaugeGap : _evalBarGap;
  double get _playerGap => compact ? kPhoneBoardPlayerGap : headerGap;
  double get _leftBarWidth => compact ? kPhoneGaugeWidth : _evalBarWidth;
  double get _rightBarWidth => compact ? kPhoneGaugeWidth : _tobyBarWidth;
  double get _boardEvalReservation => _leftBarWidth + _barGap;
  double get _boardTobyReservation => _rightBarWidth + _barGap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engineSettingsValue = ref.watch(engineSettingsProviderNew);
    final engineSettings =
        engineSettingsValue.valueOrNull ?? const EngineSettings();
    // Until the reader's settings load, the Toby bar holds its (default)
    // room but asks nothing: a reader who hid it never sends a request.
    final tobyBarSettled = engineSettingsValue.hasValue;
    final prefs = ref.watch(boardAnalysisPreferencesProvider);
    final arrowSource = prefs.arrows(engineSettings);
    final showEngineAnalysis =
        !prefs.paused && prefs.stockfishAnalysis && !suppressEngineAnalysis;
    // [analysisFen] comes from [activeBoardEvalTarget] above the board and
    // right rail, so the gauge and PV list always query the same position.
    // A threat probe can only be active when a legal null move was formed.
    final threatActive = threatMode;
    // Engine arrows are watched inside [_BoardWithAnnotations]. Watching them
    // here rebuilt this whole area, both player headers included, every time
    // a first PV move changed, which at low depth is several times in the
    // first second after each move, while the piece slide is running.
    final engineArrowFen = resolveBoardEngineArrowFen(
      showEngineAnalysis: showEngineAnalysis,
      threatActive: threatActive,
      arrowSource: arrowSource,
      analysisFen: analysisFen,
    );
    final showEvalBar = shouldShowDesktopBoardEvalBar(engineSettings, prefs);
    final showTobyBar = shouldShowDesktopBoardTobyBar(
      engineSettings,
      pgnHeaders['Variant'],
      prefs,
    );
    final tournament =
        boardArgs == null ? ref.watch(tournamentGamesProvider) : null;
    final activeTournamentGameId = tournament?.activeGameId;
    final tournamentGame = tournament?.games.firstWhere(
      (g) => g.id == activeTournamentGameId,
      orElse:
          () => const TournamentGameSummary(
            id: '',
            name: '',
            whitePlayer: '',
            blackPlayer: '',
            hasPgn: false,
          ),
    );
    // Pull names out of the PGN first, fall back to the tournament-list
    // metadata when the PGN is missing the field. Either source is
    // enough on its own — the new game-card-tap path only fills the
    // tournament-list with the active game id (no full row), so we used
    // to render no headers at all when the user tapped a card.
    String pgn(String key, [String fallback = '']) =>
        (pgnHeaders[key] ?? fallback).trim();
    String firstPgn(List<String> keys) {
      for (final key in keys) {
        final value = pgn(key);
        if (value.isNotEmpty && value != '?') return value;
      }
      return '';
    }

    int pgnInt(String key) {
      final v = pgnHeaders[key];
      if (v == null) return 0;
      return int.tryParse(v.trim()) ?? 0;
    }

    final sourceWhite = sourceGame?.whitePlayer;
    final sourceBlack = sourceGame?.blackPlayer;
    // A live `games.players` correction is authoritative for a tournament
    // Board. PGN headers can lag behind that row, so prefer the source model
    // when present while detached/imported boards continue to use PGN data.
    final whiteHeader = resolveBoardPlayerHeaderMetadata(
      sourcePlayer: sourceWhite,
      sourceIsAuthoritative: sourceGame?.source == GameSource.supabase,
      pgnName: pgn('White'),
      pgnFederation: firstPgn(const [
        'WhiteFed',
        'WhiteFederation',
        'WhiteCountry',
        'WhiteTeam',
      ]),
      pgnTitle: pgn('WhiteTitle'),
      pgnOpponentTitle: pgn('BlackTitle'),
      pgnRating: pgnInt('WhiteElo'),
      pgnFideId: pgnInt('WhiteFideId'),
      fallbackName: tournamentGame?.whitePlayer ?? '',
      fallbackFederation: tournamentGame?.whiteFederation ?? '',
      fallbackTitle: tournamentGame?.whiteTitle ?? '',
      fallbackRating: tournamentGame?.whiteRating ?? 0,
      fallbackFideId: boardArgs?.whiteFideId,
    );
    final blackHeader = resolveBoardPlayerHeaderMetadata(
      sourcePlayer: sourceBlack,
      sourceIsAuthoritative: sourceGame?.source == GameSource.supabase,
      pgnName: pgn('Black'),
      pgnFederation: firstPgn(const [
        'BlackFed',
        'BlackFederation',
        'BlackCountry',
        'BlackTeam',
      ]),
      pgnTitle: pgn('BlackTitle'),
      pgnOpponentTitle: pgn('WhiteTitle'),
      pgnRating: pgnInt('BlackElo'),
      pgnFideId: pgnInt('BlackFideId'),
      fallbackName: tournamentGame?.blackPlayer ?? '',
      fallbackFederation: tournamentGame?.blackFederation ?? '',
      fallbackTitle: tournamentGame?.blackTitle ?? '',
      fallbackRating: tournamentGame?.blackRating ?? 0,
      fallbackFideId: boardArgs?.blackFideId,
    );
    final whiteName = whiteHeader.name;
    final blackName = blackHeader.name;
    final whiteTitle = whiteHeader.title;
    final blackTitle = blackHeader.title;
    // When an archive game's tags decided the titles, an empty one means
    // untitled then: the hover card must not look up today's title for it.
    final titlesFromGame =
        sourceGame?.source != GameSource.supabase &&
        ChessTitleUtils.carriesTitles(pgnHeaders);
    final whiteRating = whiteHeader.rating;
    final blackRating = blackHeader.rating;
    final gameStatus = _resolveHeaderGameStatus(
      pgnResult: pgn('Result'),
      sourceGameStatus: sourceGame?.gameStatus,
    );

    final displayWhiteName = whiteName.isNotEmpty ? whiteName : 'White';
    final displayBlackName = blackName.isNotEmpty ? blackName : 'Black';
    // Consultation pairs of a ChessEver broadcast game, matched on the side
    // name the bar keeps as its identity. Every other board gets none.
    final headerPairs = watchConsultationPairs(
      ref,
      consultationPairsTourIdFor(sourceGame),
    );
    final whitePair = headerPairs.lookup(whiteName);
    final blackPair = headerPairs.lookup(blackName);
    final archiveIds = boardArgs?.archivePlayerIds;
    final isArchive =
        sourceGame == null
            ? archiveIds != null ||
                boardArgs?.accessContext?.origin ==
                    DesktopDiscoveryOrigin.gamebase
            : sourceGame?.source == GameSource.gamebase ||
                sourceGame?.source == GameSource.twic;
    final allowLookup =
        isArchive &&
        !isPrivateDesktopVideoContext(
          accessContext: boardArgs?.accessContext,
          hasLibrarySaveOrigin: boardArgs?.librarySaveOrigin != null,
          hasLocalOpeningTree: boardArgs?.localOpeningTreeIndex != null,
        );
    ({int? id, String fed}) identity(
      BoardPlayerHeaderMetadata header,
      String? linkedId,
      bool isPair,
    ) {
      if (!allowLookup || isPair || (header.fideId ?? 0) > 0) {
        return (id: header.fideId, fed: header.federation);
      }
      final player =
          ref
              .watch(
                archiveBoardPlayerProvider((
                  name: header.name,
                  playerId: linkedId,
                )),
              )
              .valueOrNull;
      final id = int.tryParse(player?.fideId ?? '');
      final fed = header.federation;
      return (
        id: (id ?? 0) > 0 ? id : null,
        fed: fed.isEmpty || fed == '?' ? player?.fed ?? fed : fed,
      );
    }

    final (id: whiteFideId, fed: whiteFed) = identity(
      whiteHeader,
      sourceWhite?.gamebasePlayerId ?? archiveIds?.white,
      whitePair != null,
    );
    final (id: blackFideId, fed: blackFed) = identity(
      blackHeader,
      sourceBlack?.gamebasePlayerId ?? archiveIds?.black,
      blackPair != null,
    );
    final whiteClockDisplay = _firstClockDisplay(
      whiteClock,
      pgn('WhiteTimeDisplay'),
      sourceGame?.whiteTimeDisplay,
      null,
    );
    final blackClockDisplay = _firstClockDisplay(
      blackClock,
      pgn('BlackTimeDisplay'),
      sourceGame?.blackTimeDisplay,
      null,
    );
    final hasPlayerInfo =
        whiteName.isNotEmpty ||
        blackName.isNotEmpty ||
        whiteClockDisplay != null ||
        blackClockDisplay != null;
    final chromeMetrics = computeBoardAreaChromeMetrics(
      focusMode: focusMode,
      hasPlayerInfo: hasPlayerInfo,
      compact: compact,
    );
    final hasHeaders = chromeMetrics.hasHeaders;
    // Focus mode still hides the surrounding board toolbar and move-nav
    // cluster, but it must reserve the player rows. Names and clocks remain
    // visible with a smaller outer margin so the board can still feel focused.
    final topRowHeight = chromeMetrics.topRowHeight;
    final bottomRowHeight = chromeMetrics.bottomRowHeight;
    final headerGapTotal = chromeMetrics.headerGapTotal;
    // Game metadata lives in notation. Only the two player rows and their
    // gaps reduce the vertical space available for the board.
    final extraVertical = topRowHeight + bottomRowHeight + headerGapTotal;

    // Top header is whichever player sits at the top of the board: black
    // when not flipped, white when flipped. Nothing here depends on the
    // board's size, so the headers are built once per build instead of on
    // every pass of the layout builder below, which re-runs for each frame
    // of a window, sidebar, split or board-grip resize.
    final topIsWhite = flipped;
    final topName = topIsWhite ? displayWhiteName : displayBlackName;
    final topFed = topIsWhite ? whiteFed : blackFed;
    final topTitle = topIsWhite ? whiteTitle : blackTitle;
    final topRating = topIsWhite ? whiteRating : blackRating;
    final topClock = topIsWhite ? whiteClockDisplay : blackClockDisplay;
    final topResult =
        showFinishedResult
            ? boardPlayerResultForSide(gameStatus, isWhite: topIsWhite)
            : null;
    final bottomIsWhite = !flipped;
    final bottomName = bottomIsWhite ? displayWhiteName : displayBlackName;
    final bottomFed = bottomIsWhite ? whiteFed : blackFed;
    final bottomTitle = bottomIsWhite ? whiteTitle : blackTitle;
    final bottomRating = bottomIsWhite ? whiteRating : blackRating;
    final bottomClock = bottomIsWhite ? whiteClockDisplay : blackClockDisplay;
    final bottomResult =
        showFinishedResult
            ? boardPlayerResultForSide(gameStatus, isWhite: bottomIsWhite)
            : null;
    final topHeader =
        hasHeaders
            ? DesktopBoardPlayerHeader(
              name: topName,
              allowNameFlagLookup: !allowLookup,
              federation: topFed,
              title: topTitle,
              rating: topRating,
              fideId: topIsWhite ? whiteFideId : blackFideId,
              titleFromGame: titlesFromGame,
              result: topResult,
              isWhite: topIsWhite,
              isToMove:
                  (topIsWhite && sideToMove == Side.white) ||
                  (!topIsWhite && sideToMove == Side.black),
              clockText: topClock,
              // The menu lives in notation; reserve no trailing control or
              // gap after the clock.
              trailingControl: null,
              activeGameId: activeGameId,
              historyOwnerId: tabId,
              useLiveClock: isOnScreen && isLiveAtTip,
              boardArgs: boardArgs,
              sourceGame: sourceGame,
              viewSource: viewSource,
              compact: compact,
              openAbove: false,
              consultationPair: topIsWhite ? whitePair : blackPair,
            )
            : null;
    final bottomHeader =
        hasHeaders
            ? DesktopBoardPlayerHeader(
              name: bottomName,
              allowNameFlagLookup: !allowLookup,
              federation: bottomFed,
              title: bottomTitle,
              rating: bottomRating,
              fideId: bottomIsWhite ? whiteFideId : blackFideId,
              titleFromGame: titlesFromGame,
              result: bottomResult,
              isWhite: bottomIsWhite,
              isToMove:
                  (bottomIsWhite && sideToMove == Side.white) ||
                  (!bottomIsWhite && sideToMove == Side.black),
              clockText: bottomClock,
              // The resize grip overlays the board corner.
              trailingControl: null,
              activeGameId: activeGameId,
              historyOwnerId: tabId,
              useLiveClock: isOnScreen && isLiveAtTip,
              boardArgs: boardArgs,
              sourceGame: sourceGame,
              viewSource: viewSource,
              compact: compact,
              openAbove: true,
              consultationPair: bottomIsWhite ? whitePair : blackPair,
            )
            : null;

    final Board3DPlayers? presentationPlayers =
        hasPlayerInfo
            ? (
              white: (
                name: displayWhiteName,
                detail: [
                  if (whiteTitle.isNotEmpty) whiteTitle,
                  if (whiteRating > 0) '$whiteRating',
                ].join(' '),
                clock: whiteClockDisplay ?? '',
              ),
              black: (
                name: displayBlackName,
                detail: [
                  if (blackTitle.isNotEmpty) blackTitle,
                  if (blackRating > 0) '$blackRating',
                ].join(' '),
                clock: blackClockDisplay ?? '',
              ),
            )
            : null;

    // Player headers eat fixed vertical space; the board takes the square of
    // whatever is left after reserving room for the optional left-side
    // evaluation bar and the button strips.
    final evalBarReservation = showEvalBar ? _boardEvalReservation : 0.0;
    // The Toby bar's room on the right is reserved from settings alone, so
    // the board never moves when a reading arrives.
    final tobyBarReservation = showTobyBar ? _boardTobyReservation : 0.0;

    // The board subtree for the last layout pass of this build. A resize that
    // leaves the board's own size alone (the common case once the board sits
    // at its preferred size) hands back this identical widget, so the eval
    // bar, annotations and chessground scene are re-laid out, not rebuilt.
    Widget? boardStack;
    Object? boardStackKey;

    final boardSurface = ColoredBox(
      color: context.chessColors.background,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (onToggleThreatMode != null)
            Positioned.fill(
              child: GestureDetector(
                key: const ValueKey('board-surround-threat-trigger'),
                behavior: HitTestBehavior.opaque,
                onSecondaryTapUp: (_) {
                  tobyPanel.clearHover();
                  onToggleThreatMode!();
                },
              ),
            ),
          Padding(
            padding: EdgeInsets.all(chromeMetrics.outerPadding),
            child: ValueListenableBuilder<double?>(
              valueListenable: boardSizePreference,
              builder: (context, sizePreference, _) {
                return LayoutBuilder(
                  builder: (context, constraints) {
                    final hLimit = math.max(
                      0.0,
                      constraints.biggest.width -
                          evalBarReservation -
                          tobyBarReservation,
                    );
                    final vLimit = math.max(
                      0.0,
                      constraints.biggest.height - extraVertical,
                    );
                    final maxBoardSize = math.min(hLimit, vLimit);
                    // A board bound by the column's width leaves height over; the
                    // player rows use some of it. They never cost the board a pixel,
                    // and a narrow board keeps the smaller rows, where a long name
                    // stays whole.
                    final rowGrowth =
                        hasHeaders &&
                                !compact &&
                                !pictureInPicture &&
                                hLimit >= 540 &&
                                vLimit - hLimit >= 2 * _roomyRowGrowth
                            ? _roomyRowGrowth
                            : 0.0;
                    final defaultSize = math.min(
                      maxBoardSize,
                      _defaultDesktopBoardSize,
                    );
                    // Fullscreen / focus mode forces the board to its biggest
                    // possible square — equivalent to dragging the resize grip to
                    // its limit. Honour the user's stored preference outside of
                    // focus so the explicit toggle doesn't clobber it.
                    final preferredSize =
                        compact
                            ? maxBoardSize
                            : focusMode
                            ? math.min(vLimit, _maxDesktopBoardSize)
                            : (sizePreference ?? defaultSize);
                    final minBoardSize = math.min(
                      _minDesktopBoardSize,
                      maxBoardSize,
                    );
                    final boardSize =
                        maxBoardSize <= 0
                            ? 0.0
                            : preferredSize
                                .clamp(
                                  minBoardSize,
                                  math.min(maxBoardSize, _maxDesktopBoardSize),
                                )
                                .toDouble();
                    final boardWithBar =
                        boardSize + evalBarReservation + tobyBarReservation;
                    final hasResizeHandle =
                        resizable &&
                        !compact &&
                        !pictureInPicture &&
                        boardSize >= 16;
                    final reportColumnFit = onColumnFitWidthChanged;
                    if (reportColumnFit != null &&
                        !compact &&
                        !pictureInPicture) {
                      final columnFit = desktopBoardColumnFitWidth(
                        vLimit: vLimit,
                        sizePreference: sizePreference,
                        focusMode: focusMode,
                        evalBarReservation: evalBarReservation,
                        tobyBarReservation: tobyBarReservation,
                        outerPadding: chromeMetrics.outerPadding,
                      );
                      // After layout: the listener rebuilds the split view.
                      WidgetsBinding.instance.addPostFrameCallback(
                        (_) => reportColumnFit(columnFit),
                      );
                    }

                    // Everything inside the stack depends on these values only; the
                    // pointer listener below reads live constraints.
                    final stackKey = (
                      boardSize,
                      maxBoardSize,
                      vLimit,
                      rowGrowth,
                    );
                    if (boardStack == null || stackKey != boardStackKey) {
                      boardStackKey = stackKey;
                      boardStack = _buildBoardStack(
                        context,
                        boardSize: boardSize,
                        boardWithBar: boardWithBar,
                        maxBoardSize: maxBoardSize,
                        vLimit: vLimit,
                        hasResizeHandle: hasResizeHandle,
                        showEvalBar: showEvalBar,
                        showTobyBar: showTobyBar,
                        tobyBarSettled: tobyBarSettled,
                        showEngineAnalysis:
                            showEvalBar && !suppressEngineAnalysis,
                        drawTobyArrows:
                            !prefs.paused &&
                            !threatActive &&
                            isOnScreen &&
                            arrowSource == BoardAnalysisArrows.toby,
                        threatActive: threatActive,
                        engineArrowFen: engineArrowFen,
                        hasHeaders: hasHeaders,
                        topRowHeight: topRowHeight + rowGrowth,
                        bottomRowHeight: bottomRowHeight + rowGrowth,
                        topHeader: topHeader,
                        presentationPlayers: presentationPlayers,
                        bottomHeader: bottomHeader,
                      );
                    }

                    void clearGraphicCommentaryForCurrentPosition() {
                      final positionKey = _fenPositionKey(fen);
                      final before = ref
                          .read(boardAnnotationsProvider(tabId))
                          .shapesForPosition(positionKey);
                      if (before.isEmpty && pgnShapes.isEmpty) return;
                      ref
                          .read(boardAnnotationsProvider(tabId).notifier)
                          .clear(positionKey: positionKey);
                      onGraphicCommentaryChanged?.call(
                        const <cg.Shape>{},
                        before,
                      );
                    }

                    return Listener(
                      // Translucent so pointer-downs in the empty margins still
                      // clear annotations, while secondary taps outside the
                      // centered board stack fall through to the surround detector.
                      behavior: HitTestBehavior.translucent,
                      onPointerDown: (event) {
                        if (boardViewControlHandled(event)) return;
                        // A right-click on the board (to draw) ends any Toby hover
                        // left behind, so the reader's shapes come back.
                        if (event.buttons & kSecondaryMouseButton != 0) {
                          tobyPanel.clearHover();
                        }
                        if (event.buttons & kPrimaryMouseButton == 0) return;
                        // Resizing is chrome interaction, not a board-square
                        // click. The overlay is a sibling of the annotation layer;
                        // exclude it here too so starting a drag/reset cannot
                        // erase annotations.
                        final cornerRight =
                            (constraints.maxWidth + boardWithBar) / 2 -
                            tobyBarReservation;
                        final cornerBottom =
                            (constraints.maxHeight +
                                    boardSize +
                                    extraVertical +
                                    2 * rowGrowth) /
                                2 -
                            bottomRowHeight -
                            rowGrowth -
                            _playerGap;
                        if (hasHeaders &&
                            !focusMode &&
                            hasResizeHandle &&
                            Rect.fromLTWH(
                              cornerRight - 16,
                              cornerBottom - 16,
                              16,
                              16,
                            ).contains(event.localPosition)) {
                          return;
                        }
                        final shouldClear =
                            shouldClearBoardAnnotationsForBoardAreaClick(
                              localPosition: event.localPosition,
                              contentSize:
                                  compact && !constraints.hasTightHeight
                                      ? Size(
                                        constraints.maxWidth,
                                        boardSize + extraVertical,
                                      )
                                      : constraints.biggest,
                              boardSize: boardSize,
                              boardWithBar: boardWithBar,
                              topRowHeight: topRowHeight + rowGrowth,
                              bottomRowHeight: bottomRowHeight + rowGrowth,
                              headerGap: _playerGap,
                            );
                        if (shouldClear) {
                          clearGraphicCommentaryForCurrentPosition();
                        }
                      },
                      child: boardStack,
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
    return _PictureInPictureBoardOverlay(
      enabled: pictureInPicture,
      onPreviousGame: onPreviousGame,
      onRestoreMainWindow: onRestoreMainWindow,
      onDismiss: onDismissPictureInPicture,
      onNextGame: onNextGame,
      child: boardSurface,
    );
  }

  /// The board, its eval bar, the two player rows and the resize grip at one
  /// resolved board size. Kept free of live constraints so [build] can reuse
  /// the result across layout passes that leave the board size unchanged.
  Widget _buildBoardStack(
    BuildContext context, {
    required double boardSize,
    required double boardWithBar,
    required double maxBoardSize,
    required double vLimit,
    required bool hasResizeHandle,
    required bool showEvalBar,
    required bool showTobyBar,
    required bool tobyBarSettled,
    required bool showEngineAnalysis,
    required bool drawTobyArrows,
    required bool threatActive,
    required String? engineArrowFen,
    required bool hasHeaders,
    required double topRowHeight,
    required double bottomRowHeight,
    required Widget? topHeader,
    required Board3DPlayers? presentationPlayers,
    required Widget? bottomHeader,
  }) {
    final boardRow = SizedBox(
      height: boardSize,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (showEvalBar) ...[
            SizedBox(
              key: e2eKey(E2eIds.boardEvalBar),
              width: _leftBarWidth,
              height: boardSize,
              child: _BoardEvalBarSurface(
                enabled: showEngineAnalysis,
                fen: analysisFen,
                width: _leftBarWidth,
                height: boardSize,
                isFlipped: flipped,
              ),
            ),
            SizedBox(width: _barGap),
          ],
          SizedBox(
            width: boardSize,
            height: boardSize,
            // The share picture takes the board alone, as the reader left it.
            child: RepaintBoundary(
              key: shareCaptureKey,
              child: _BoardWithAnnotations(
                tabId: tabId,
                boardRenderKey: boardRenderKey,
                // A floating board uses the flat renderer without a view menu.
                presentationWorkspace: pictureInPicture ? null : 'board:$tabId',
                presentationPlayers: presentationPlayers,
                pictureInPictureControl: pictureInPictureControl,
                tapToMove: compact,
                liveClockGameId:
                    isOnScreen && isLiveAtTip ? activeGameId : null,
                boardSize: boardSize,
                fen: fen,
                threatMode: threatActive,
                flipped: flipped,
                playerSide: playerSide,
                sideToMove: sideToMove,
                validMoves: validMoves,
                isCheck: isCheck,
                lastMove: lastMove,
                onMove: onMove,
                promotionMove: promotionMove,
                onPromotionSelection: onPromotionSelection,
                pgnShapes: pgnShapes,
                onGraphicCommentaryChanged: onGraphicCommentaryChanged,
                boardAnnotation: boardAnnotation,
                boardAnnotationGlyph: boardAnnotationGlyph,
                boardAnnotationSquare: boardAnnotationSquare,
                gameEnding: gameEnding,
                onWheelStep: onWheelStep,
                onPresentationJump: onPresentationJump,
                onPreviousBoard: onPreviousGame,
                onNextBoard: onNextGame,
                onPresentationFlip: onPresentationFlip,
                onPresentationPlayPause: onPresentationPlayPause,
                engineArrowFen: engineArrowFen,
                moveEvalFen: showEngineAnalysis ? analysisFen : null,
                tobyArrows: tobyPanel.boardArrows,
                drawTobyArrows: drawTobyArrows,
              ),
            ),
          ),
          // The Toby bar's room. The bar itself is drawn over it (see the
          // Stack below), and never reaches a share picture: Toby's numbers
          // go nowhere without Toby's attribution.
          if (showTobyBar) SizedBox(width: _boardTobyReservation),
        ],
      ),
    );

    final resizeHandle =
        hasResizeHandle
            ? BoardResizeHandle(
              boardSize: boardSize,
              minSize: math.min(
                _minDesktopBoardSize,
                math.min(maxBoardSize, _maxDesktopBoardSize),
              ),
              // Grow's true bottleneck is vertical. Horizontal can always be
              // earned back via setSize on the split column, so bound by
              // vLimit alone — using maxBoardSize (min(hLimit, vLimit))
              // clamped grow-drags to the current column width and no-op'd.
              maxSize: math.min(vLimit, _maxDesktopBoardSize),
              onResize: onBoardSizeChanged,
              onResizeEnd: onBoardSizeChangeEnd,
              onReset: onBoardSizeReset,
            )
            : null;

    // The player rows sit over the board alone, clear of both bars.
    final rowInsets =
        compact
            ? EdgeInsets.zero
            : EdgeInsets.only(
              left: showEvalBar ? _boardEvalReservation : 0.0,
              right: showTobyBar ? _boardTobyReservation : 0.0,
            );
    Widget chromeRow({required double height, required Widget? header}) {
      return SizedBox(
        width: boardWithBar,
        height: height,
        child: Padding(
          padding: rowInsets,
          child: SizedBox(
            width: compact ? boardWithBar : boardSize,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (header != null) Expanded(child: header) else const Spacer(),
              ],
            ),
          ),
        ),
      );
    }

    return Center(
      heightFactor: compact ? 1 : null,
      child: Listener(
        // Any pointer inside the board, player bars, eval bar, Toby/WDL bar
        // or resize handle stops here and never falls through to the
        // surround right-click detector.
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    chromeRow(height: topRowHeight, header: topHeader),
                    SizedBox(height: _playerGap),
                    boardRow,
                    SizedBox(height: _playerGap),
                    chromeRow(height: bottomRowHeight, header: bottomHeader),
                  ],
                ),
                if (showTobyBar)
                  Positioned(
                    top: topRowHeight + _playerGap,
                    right: 0,
                    width: _rightBarWidth,
                    height: boardSize,
                    child: SizedBox(
                      key: e2eKey(E2eIds.boardTobyBar),
                      width: _rightBarWidth,
                      height: boardSize,
                      child: TobyBarSurface(
                        target:
                            tobyBarSettled
                                ? tobyTarget
                                : const TobyTarget.idle(
                                  TobyIdleReason.background,
                                ),
                        controller: tobyPanel,
                        result: tobyResult,
                        positionKey: tobyPositionKey,
                        flipped: flipped,
                        width: _rightBarWidth,
                        height: boardSize,
                      ),
                    ),
                  ),
                if (hasHeaders && !focusMode && resizeHandle != null)
                  Positioned(
                    // Coordinates are inside the squares, not a separate gutter.
                    // Keep the target in the extreme 16px corner, away from the
                    // piece centre, and outside share exports.
                    bottom: bottomRowHeight + _playerGap,
                    right: showTobyBar ? _boardTobyReservation : 0.0,
                    child: SizedBox.square(dimension: 16, child: resizeHandle),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The score is a high-frequency engine projection. Keeping its subscription
/// in this leaf prevents depth and evaluation ticks from rebuilding the board
/// layout or chessground scene. Position/PV moves still flow through their own
/// narrowly selected path so arrows remain exact.
class _BoardEvalBarSurface extends ConsumerWidget {
  const _BoardEvalBarSurface({
    required this.enabled,
    required this.fen,
    required this.width,
    required this.height,
    required this.isFlipped,
  });

  final bool enabled;
  final String fen;
  final double width;
  final double height;
  final bool isFlipped;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot =
        enabled
            ? ref.watch(
              boardEvalProvider(fen).select(
                (state) => (
                  evaluation: state.evaluation,
                  mate: state.mate,
                  isEvaluating: state.isEvaluating,
                ),
              ),
            )
            : (evaluation: null, mate: null, isEvaluating: false);
    return DesktopEvalBar(
      width: width,
      height: height,
      isFlipped: isFlipped,
      evaluation: snapshot.evaluation,
      mate: snapshot.mate,
      isEvaluating: snapshot.isEvaluating,
      positionKey: _fenPositionKey(fen),
      retainWhileRetargeting: true,
    );
  }
}

class _BoardMoreActionsButton extends StatefulWidget {
  const _BoardMoreActionsButton({required this.onPressed, this.largeWidth});

  final ValueChanged<Offset> onPressed;

  /// Set for the large button of a toolbar row.
  final double? largeWidth;

  @override
  State<_BoardMoreActionsButton> createState() =>
      _BoardMoreActionsButtonState();
}

class _BoardMoreActionsButtonState extends State<_BoardMoreActionsButton> {
  final GlobalKey _anchorKey = GlobalKey();

  void _openMenu() {
    final renderObject =
        _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderObject == null || !renderObject.hasSize) return;
    widget.onPressed(
      renderObject.localToGlobal(Offset(0, renderObject.size.height + 4)),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.largeWidth case final width?) {
      return KeyedSubtree(
        key: _anchorKey,
        child: BoardToolbarButton(
          key: const ValueKey<String>('desktop-board-more-actions'),
          icon: Icons.more_vert_rounded,
          tooltip: 'More board actions',
          onTap: _openMenu,
          width: width,
        ),
      );
    }
    return SizedBox.square(
      key: _anchorKey,
      dimension: 28,
      child: DesktopHeaderIconButton(
        key: const ValueKey<String>('desktop-board-more-actions'),
        message: 'More board actions',
        icon: Icons.more_vert_rounded,
        unboxed: true,
        onPress: _openMenu,
      ),
    );
  }
}

/// The chessboard plus its annotation layer (right-click drawing) and a
/// motor+shader impact overlay that fires per move. We isolate this in
/// its own widget so the parent layout stays clean and the annotation
/// state stays scoped to the active tab id.
class _BoardWithAnnotations extends ConsumerWidget {
  const _BoardWithAnnotations({
    required this.tabId,
    required this.boardRenderKey,
    required this.presentationWorkspace,
    required this.presentationPlayers,
    required this.pictureInPictureControl,
    this.tapToMove = false,
    required this.liveClockGameId,
    required this.boardSize,
    required this.fen,
    required this.threatMode,
    required this.flipped,
    required this.playerSide,
    required this.sideToMove,
    required this.validMoves,
    required this.isCheck,
    required this.lastMove,
    required this.onMove,
    required this.promotionMove,
    required this.onPromotionSelection,
    required this.pgnShapes,
    required this.onGraphicCommentaryChanged,
    required this.boardAnnotation,
    required this.boardAnnotationGlyph,
    required this.boardAnnotationSquare,
    required this.gameEnding,
    required this.onWheelStep,
    required this.onPresentationJump,
    required this.onPreviousBoard,
    required this.onNextBoard,
    required this.onPresentationFlip,
    required this.onPresentationPlayPause,
    required this.engineArrowFen,
    required this.moveEvalFen,
    required this.tobyArrows,
    required this.drawTobyArrows,
  });

  final String tabId;
  final String boardRenderKey;
  final String? presentationWorkspace;
  final Board3DPlayers? presentationPlayers;
  final BoardPictureInPictureControl? pictureInPictureControl;

  /// A phone browser moves pieces by taps only, as the phone app does.
  final bool tapToMove;
  final String? liveClockGameId;
  final double boardSize;
  final String fen;
  final bool threatMode;
  final bool flipped;
  final cg.PlayerSide playerSide;
  final Side sideToMove;
  final cg.ValidMoves validMoves;
  final bool isCheck;
  final Move? lastMove;
  final void Function(Move move, {bool? viaDragAndDrop}) onMove;
  final NormalMove? promotionMove;
  final void Function(Role? role) onPromotionSelection;
  final List<cg.Shape> pgnShapes;
  final GraphicCommentaryChanged? onGraphicCommentaryChanged;
  final LichessMoveAnnotation? boardAnnotation;
  final NagDisplay? boardAnnotationGlyph;
  final Square? boardAnnotationSquare;
  final _GameEndingData? gameEnding;
  final ValueChanged<int> onWheelStep;
  final ValueChanged<int> onPresentationJump;
  final VoidCallback onPreviousBoard;
  final VoidCallback onNextBoard;
  final VoidCallback onPresentationFlip;
  final VoidCallback onPresentationPlayPause;

  /// Position whose engine lines draw arrows, or null when arrows are off.
  final String? engineArrowFen;

  /// Position the engine analyses, or null when analysis is off. Arrows the
  /// reader draws carry the eval after their move only while it is on.
  final String? moveEvalFen;

  /// Toby's top three candidates, or the hovered or pinned one. Listened to
  /// here alone, so a hover rebuilds the chessboard and nothing around it.
  final ValueListenable<TobyBoardArrows?> tobyArrows;

  /// Whether the Toby tab stands in the engine pane in place of Stockfish's
  /// lines: the engine's arrows leave the board while it does.
  final bool drawTobyArrows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final annotations = ref.watch(boardAnnotationsProvider(tabId));
    final positionKey = _fenPositionKey(fen);
    final workspace = presentationWorkspace;
    final threeD =
        workspace != null &&
        ref.watch(boardPresentationProvider(workspace)) ==
            BoardPresentation.threeD &&
        !ref.watch(board3DExportingProvider(workspace));

    final players = presentationPlayers;
    final liveClockId = liveClockGameId;
    final Board3DPlayers? bezelPlayers;
    if (threeD && players != null && liveClockId != null) {
      final live = ref.watch(
        baseGameProvider(liveClockId).select(
          (game) => (
            white: game?.whiteClockSeconds,
            black: game?.blackClockSeconds,
            lastMoveTime: game?.lastMoveTime,
          ),
        ),
      );
      final now =
          live.lastMoveTime == null || !TickerMode.valuesOf(context).enabled
              ? null
              : ref.watch(
                dateTimeProvider.select((state) => state.valueOrNull),
              );
      final elapsed =
          now == null
              ? 0
              : math.max(0, now.difference(live.lastMoveTime!).inSeconds);
      Board3DPlayer withClock(Board3DPlayer player, int? seconds, Side side) =>
          (
            name: player.name,
            detail: player.detail,
            clock:
                seconds == null || seconds < 0
                    ? player.clock
                    : formatClockDisplayFromSeconds(
                      math.max(0, seconds - (sideToMove == side ? elapsed : 0)),
                    ),
          );
      bezelPlayers = (
        white: withClock(players.white, live.white, Side.white),
        black: withClock(players.black, live.black, Side.black),
      );
    } else {
      bezelPlayers = players;
    }

    void projectAnnotation(Square from, Square to, AnnotationColor color) {
      final notifier = ref.read(boardAnnotationsProvider(tabId).notifier);
      final before = ref
          .read(boardAnnotationsProvider(tabId))
          .shapesForPosition(positionKey);
      if (from == to) {
        notifier.toggleCircle(from, color, positionKey: positionKey);
      } else {
        notifier.toggleArrow(from, to, color, positionKey: positionKey);
      }
      onGraphicCommentaryChanged?.call(
        ref
            .read(boardAnnotationsProvider(tabId))
            .shapesForPosition(positionKey),
        before,
      );
    }

    final positionShapes = annotations.shapesForPosition(positionKey);
    final orientation = flipped ? Side.black : Side.white;
    final pieceAssets = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.pieceAssets ?? const BoardSettingsNew().pieceAssets,
      ),
    );
    final engineSettings =
        ref.watch(engineSettingsProviderNew).valueOrNull ??
        const EngineSettings();
    final arrowFen = engineArrowFen;
    final evalPvFirstMoves =
        arrowFen == null
            ? ''
            : ref.watch(
              boardEvalProvider(arrowFen).select((state) {
                final arrowCount = math.min(
                  engineSettings.getMaxArrowsOnBoard(),
                  state.pvs.length,
                );
                return [
                  for (var index = 0; index < arrowCount; index++)
                    _firstPvMove(state.pvs[index].moves),
                ].join('\u0000');
              }),
            );
    final evalPvs =
        evalPvFirstMoves.isEmpty
            ? const <BoardPv>[]
            : <BoardPv>[
              for (final moves in evalPvFirstMoves.split('\u0000'))
                BoardPv(evaluation: 0, mate: null, moves: moves),
            ];
    final engineShapes = _enginePvArrowShapes(
      fen: fen,
      pvs: evalPvs,
      settings: engineSettings.copyWith(
        showEngineAnalysis: arrowFen != null,
        showPvArrows: arrowFen != null,
      ),
      threatMode: threatMode,
    );

    // Merge user-drawn shapes (right-click overlay) with author-baked PGN
    // arrows/circles and live engine PV arrows. Toby's arrows join below,
    // only while the board shows the position they were read for.
    fic.ISet<cg.Shape> shapesWith(TobyBoardArrows? toby) {
      final mergedShapes = <cg.Shape>[
        ...positionShapes,
        ...pgnShapes,
        ...engineShapes,
        if (drawTobyArrows && toby != null && toby.positionKey == fen)
          ...toby.arrows,
      ];
      return mergedShapes.isEmpty
          ? const fic.ISet<cg.Shape>.empty()
          : fic.ISet<cg.Shape>(mergedShapes);
    }

    final highlights =
        gameEnding == null
            ? const fic.IMapConst<Square, cg.SquareHighlight>({})
            : fic.IMap<Square, cg.SquareHighlight>(
              gameEnding!.squareHighlights,
            );

    Widget? badge;
    if (boardAnnotationSquare != null) {
      if (boardAnnotation != null) {
        badge = _BoardBadge(
          boardSize: boardSize,
          square: boardAnnotationSquare!,
          flipped: flipped,
          color: _annotationColor(boardAnnotation!.type),
          sizeFactor: 0.40,
          selfContainedChild: true,
          child: SvgPicture.asset(
            _annotationIconAssetPath(boardAnnotation!.type),
            fit: BoxFit.contain,
          ),
        );
      } else if (boardAnnotationGlyph != null) {
        final glyph = boardAnnotationGlyph!;
        final badgeSize = (boardSize / 8) * 0.42;
        badge = _BoardBadge(
          boardSize: boardSize,
          square: boardAnnotationSquare!,
          flipped: flipped,
          color: glyph.color,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                glyph.symbol,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  height: 1.0,
                  fontSize: badgeSize * 0.62,
                ),
              ),
            ),
          ),
        );
      }
    }

    Widget? gameEndOverlay;
    var drawKings = const <Square>[];
    if (gameEnding != null) {
      final squareSize = boardSize / 8;
      if (gameEnding!.isDraw) {
        // Draw — drop a peace-icon badge on each king. We re-derive king
        // squares directly from the parsed FEN via dartchess so the icons
        // follow the actual piece positions even on funky end states.
        final position = Chess.fromSetup(Setup.parseFen(fen));
        final whiteKing = position.board.kingOf(Side.white);
        final blackKing = position.board.kingOf(Side.black);
        if (whiteKing != null && blackKing != null) {
          drawKings = [whiteKing, blackKing];
          gameEndOverlay = Stack(
            children: [
              _AnimatedPeaceIcon(
                square: whiteKing,
                boardSize: boardSize,
                flipped: flipped,
                delayMs: 0,
              ),
              _AnimatedPeaceIcon(
                square: blackKing,
                boardSize: boardSize,
                flipped: flipped,
                delayMs: 100,
              ),
            ],
          );
        }
      } else if (gameEnding!.loserKingSquare != null) {
        // Resolve the losing side from the king square: whichever king is
        // sitting on that square right now is the one that fell. Reading
        // from the FEN keeps us independent of any noise in the Result
        // header (capitalisation, stray spaces, FIDE notations).
        final loser = gameEnding!.loserKingSquare!;
        final position = Chess.fromSetup(Setup.parseFen(fen));
        final whiteKing = position.board.kingOf(Side.white);
        final blackKing = position.board.kingOf(Side.black);
        final side =
            loser == whiteKing
                ? Side.white
                : (loser == blackKing ? Side.black : null);
        if (side != null) {
          final pieceKind =
              side == Side.white ? PieceKind.whiteKing : PieceKind.blackKing;
          final image = pieceAssets[pieceKind];
          if (image != null) {
            final effectiveFile = flipped ? 7 - loser.file : loser.file;
            final effectiveRank = flipped ? loser.rank : 7 - loser.rank;
            gameEndOverlay = _FallenKingOverlay(
              left: effectiveFile * squareSize,
              top: effectiveRank * squareSize,
              squareSize: squareSize,
              pieceImage: image,
              squareColor: const Color(0xCCF53236),
            );
          }
        }
      }
    }

    return BoardWheelNavigation(
      onStep: onWheelStep,
      enabled: !threeD,
      child: Stack(
        children: [
          BoardAnnotationLayer(
            tabId: tabId,
            size: boardSize,
            orientation: orientation,
            positionKey: positionKey,
            persistentShapes: pgnShapes,
            onShapesChanged: onGraphicCommentaryChanged,
            child: ListenableBuilder(
              listenable: tobyArrows,
              builder:
                  (context, _) => DesktopChessBoard(
                    key: ValueKey<String>(boardRenderKey),
                    size: boardSize,
                    fen: fen,
                    presentationWorkspace: presentationWorkspace,
                    showInlineViewSelector: false,
                    pieceShiftMethod:
                        tapToMove
                            ? cg.PieceShiftMethod.tapTwoSquares
                            : cg.PieceShiftMethod.either,
                    presentationPlayers: bezelPlayers,
                    pictureInPictureControl: pictureInPictureControl,
                    onProjectedAnnotation: projectAnnotation,
                    onPresentationPrimaryInput: () {
                      final before = ref
                          .read(boardAnnotationsProvider(tabId))
                          .shapesForPosition(positionKey);
                      if (before.isEmpty && pgnShapes.isEmpty) return;
                      ref
                          .read(boardAnnotationsProvider(tabId).notifier)
                          .clear(positionKey: positionKey);
                      onGraphicCommentaryChanged?.call(
                        const <cg.Shape>{},
                        before,
                      );
                    },
                    onPresentationStep: onWheelStep,
                    onPresentationJump: onPresentationJump,
                    onPresentationPreviousBoard: onPreviousBoard,
                    onPresentationNextBoard: onNextBoard,
                    onPresentationFlip: onPresentationFlip,
                    onPresentationPlayPause: onPresentationPlayPause,
                    presentationBadge:
                        boardAnnotationGlyph?.symbol ??
                        board3DMoveGlyph(boardAnnotation?.type.name),
                    presentationBadgeSquare: boardAnnotationSquare,
                    presentationLoserKing: gameEnding?.loserKingSquare,
                    presentationDrawKings: drawKings,
                    orientation: orientation,
                    playerSide: playerSide,
                    sideToMove: sideToMove,
                    validMoves: validMoves,
                    isCheck: isCheck,
                    lastMove: lastMove,
                    onMove: onMove,
                    promotionMove: promotionMove,
                    onPromotionSelection: onPromotionSelection,
                    shapes: shapesWith(tobyArrows.value),
                    squareHighlights: highlights,
                    squareHighlightsUnderPieces: gameEnding?.isDraw ?? false,
                  ),
            ),
          ),
          if (!threeD && moveEvalFen != null)
            Positioned.fill(
              child: ArrowMoveEvalLabels(
                fen: fen,
                arrows: [
                  for (final shape in [...positionShapes, ...pgnShapes])
                    if (shape is cg.Arrow) shape,
                ],
                boardSize: boardSize,
                orientation: orientation,
                liveLinesFen: moveEvalFen,
              ),
            ),
          // A hovered or pinned Toby candidate's class mark, drawn as the
          // report's mark is; it stands in for the report's on that square.
          if (!threeD)
            ValueListenableBuilder<TobyBoardArrows?>(
              valueListenable: tobyArrows,
              builder: (context, toby, _) {
                final mark =
                    drawTobyArrows && toby?.positionKey == fen
                        ? toby?.mark
                        : null;
                if (mark == null) return badge ?? const SizedBox.shrink();
                return Stack(
                  children: [
                    if (badge != null && boardAnnotationSquare != mark.square)
                      badge,
                    _tobyClassBadge(
                      boardSize: boardSize,
                      flipped: flipped,
                      mark: mark,
                    ),
                  ],
                );
              },
            ),
          if (!threeD && gameEndOverlay != null) gameEndOverlay,
        ],
      ),
    );
  }
}

List<cg.Shape> _enginePvArrowShapes({
  required String fen,
  required List<BoardPv> pvs,
  required EngineSettings settings,
  bool threatMode = false,
}) {
  if (!settings.showEngineAnalysis || !settings.showPvArrows || pvs.isEmpty) {
    return const <cg.Shape>[];
  }

  final Position position;
  try {
    // Threat PVs are generated against the null-move FEN (opponent to move), so
    // parse that same position or every threat move would fail the isLegal()
    // gate below and no arrow would ever render.
    final arrowFen = threatMode ? threatFenForBoardEval(fen) : fen;
    position = Chess.fromSetup(Setup.parseFen(arrowFen));
  } catch (_) {
    return const <cg.Shape>[];
  }

  final limit = math.min(settings.getMaxArrowsOnBoard(), pvs.length);
  final out = <cg.Shape>[];
  for (var i = 0; i < limit; i++) {
    final firstMove = _firstPvMove(pvs[i].moves);
    final arrow = _engineArrowFromUci(
      position: position,
      rawUci: firstMove,
      color: threatMode ? threatPvArrowColor : enginePvArrowColor(i),
      scale: threatMode ? threatPvArrowScale : enginePvArrowScale(i),
    );
    if (arrow != null) out.add(arrow);
  }
  return out;
}

String _firstPvMove(String moves) {
  final trimmed = moves.trim();
  if (trimmed.isEmpty) return '';
  final separator = trimmed.indexOf(_kSingleWhitespacePattern);
  return separator < 0 ? trimmed : trimmed.substring(0, separator);
}

/// Stockfish's arrows for [fen] from its lines [pvs], drawn as the
/// watching board draws them. Play's live help shares them. With
/// [threatMode], [pvs] are the lines of the null-move position and the
/// arrows are the Board's red threat arrows.
List<cg.Shape> boardEnginePvArrowShapes({
  required String fen,
  required List<BoardPv> pvs,
  required EngineSettings settings,
  bool threatMode = false,
}) => _enginePvArrowShapes(
  fen: fen,
  pvs: pvs,
  settings: settings.copyWith(showEngineAnalysis: true, showPvArrows: true),
  threatMode: threatMode,
);

@visibleForTesting
List<cg.Shape> debugEnginePvArrowShapes({
  required String fen,
  required List<BoardPv> pvs,
  required EngineSettings settings,
  bool threatMode = false,
}) => _enginePvArrowShapes(
  fen: fen,
  pvs: pvs,
  settings: settings,
  threatMode: threatMode,
);

cg.Arrow? _engineArrowFromUci({
  required Position position,
  required String rawUci,
  required Color color,
  required double scale,
}) {
  final uci = rawUci.trim().toLowerCase();
  if (uci.isEmpty) return null;

  try {
    if (uci.contains('@')) {
      if (uci.length != 4 || uci[1] != '@') return null;
      final square = Square.fromName(uci.substring(2, 4));
      return cg.Arrow(color: color, orig: square, dest: square, scale: scale);
    }

    final move = Move.parse(uci);
    if (move is! NormalMove || !position.isLegal(move)) {
      return null;
    }
    return cg.Arrow(color: color, orig: move.from, dest: move.to, scale: scale);
  } catch (_) {
    return null;
  }
}

@visibleForTesting
EventPlayerGamesKey? boardPlayerHistoryKey({
  required BoardTabEventGamesKey? eventKey,
  required Iterable<TournamentGameSummary> eventGames,
  required String playerName,
  required int? fideId,
  required String ownerId,
  GamesTourModel? sourceGame,
  bool allowSourceFallback = false,
}) {
  final primaryTourId =
      eventKey?.tourId.trim() ??
      (allowSourceFallback && sourceGame?.source == GameSource.supabase
          ? sourceGame?.tourId.trim()
          : null) ??
      '';
  if (primaryTourId.isEmpty || playerName.trim().isEmpty) return null;

  final additionalTourIds = <String>{};
  void addTourId(String? value) {
    final id = value?.trim() ?? '';
    if (id.isNotEmpty && id != primaryTourId) additionalTourIds.add(id);
  }

  addTourId(sourceGame?.tourId);
  for (final game in eventGames) {
    addTourId(game.tourId);
  }

  return EventPlayerGamesKey(
    tourId: primaryTourId,
    additionalTourIds: additionalTourIds,
    playerName: playerName,
    fideId: fideId,
    ownerId: ownerId,
  );
}

/// Awards stay attached to chess color, never the visual top/bottom row.
/// A present source row can explicitly clear an old summary award.
double? boardPlayerAwardedPoints({
  required bool isWhite,
  GamesTourModel? sourceGame,
  BoardTabGameArgs? args,
}) {
  final source = sourceGame ?? args?.sourceGame;
  if (source != null) {
    return isWhite
        ? source.whitePlayer.customPoints
        : source.blackPlayer.customPoints;
  }
  if (args == null) return null;
  final id = args.gameId ?? args.gameListSelectedId;
  if (id == null) return null;
  final summary =
      _findSummaryById(args.eventGames, id) ??
      _findSummaryById(args.routeGames, id) ??
      _findSummaryById(args.databaseGames, id);
  return isWhite ? summary?.whiteCustomPoints : summary?.blackCustomPoints;
}

class DesktopBoardPlayerHeader extends HookConsumerWidget {
  const DesktopBoardPlayerHeader({
    this.allowNameFlagLookup = true,
    super.key,
    required this.name,
    required this.federation,
    required this.title,
    required this.rating,
    required this.fideId,
    required this.result,
    required this.isWhite,
    required this.isToMove,
    this.titleFromGame = false,
    this.clockText,
    this.pointsText,
    this.trailingControl,
    this.activeGameId,
    this.historyOwnerId,
    this.useLiveClock = false,
    this.boardArgs,
    this.sourceGame,
    this.viewSource = ChessboardView.tour,
    this.openAbove = false,
    this.compact = false,
    this.consultationPair,
  });

  final String name;
  final String federation;
  final String title;
  final int rating;
  final int? fideId;

  /// The side is a consultation pair (`tours.info.consultationPairs`): the
  /// bar shows each member, with their own flag and title, in place of
  /// [name]. [name] and [fideId] stay the side's identity, so every tap
  /// still opens the pair's score card. Null renders the bar as always.
  final ConsultationPair? consultationPair;
  final bool allowNameFlagLookup;
  final DesktopBoardPlayerResult? result;
  final bool isWhite;
  final bool isToMove;

  /// [title] came from the game's own PGN tags, so an empty one means the
  /// player was untitled when the game was played and is not looked up.
  final bool titleFromGame;

  /// Most recent PGN-baked clock annotation for this player at the
  /// active pointer (`null` when the game has no `[%clk …]` markers).
  /// Format follows what `formatPgnClockForDisplay` accepts —
  /// `1:23:45`, `12:30`, etc.
  final String? clockText;

  /// Optional score override used by isolated surfaces/tests. Event-backed
  /// Board tabs resolve the canonical tournament score from standings.
  final String? pointsText;

  /// Optional board chrome control (focus toggle / resize grip) rendered inside
  /// the same horizontal player bar so idle controls share the exact bar color.
  final Widget? trailingControl;

  /// Live game stream id. The header reads only the clock snapshot so
  /// broadcast ticks rebuild this compact row instead of the full board pane.
  final String? activeGameId;

  /// Board-tab owner used by the lifecycle-aware complete-history provider.
  final String? historyOwnerId;

  /// Switch between the ticking live clock (live broadcast at the
  /// mainline tip) and the static PGN-baked clock string (any earlier
  /// move, or a finished game). Set by the board pane based on whether
  /// the user is sitting on the tip of a live broadcast.
  final bool useLiveClock;

  /// Full Board tab args. Used to keep score-card taps scoped to the
  /// tab's own event game list instead of a stale global tournament context.
  final BoardTabGameArgs? boardArgs;

  /// Original game row for this board tab. Null for detached PGNs.
  final GamesTourModel? sourceGame;

  /// Mobile-equivalent source view for this board tab.
  final ChessboardView viewSource;

  /// The lower player row opens over the board; the upper row opens below it.
  final bool openAbove;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pair = consultationPair;
    // A pair's avatar is its first member's photo or initials, never read
    // off the side string.
    final photoFideId =
        pair == null ? fideId : pair.members.first.fideId ?? fideId;
    final photoUrl =
        photoFideId == null
            ? null
            : ref
                .watch(_desktopBoardPlayerPhotoProvider(photoFideId))
                .valueOrNull
                ?.trim();
    final hasPhoto = photoUrl != null && photoUrl.isNotEmpty;
    final avatarInitials =
        pair == null
            ? _playerHeaderInitials(name)
            : pair.members.first.initials;
    final form = _resolveForm(ref);
    final eventStanding = _resolveEventStanding(ref);
    final matchScore = _resolveMatchScore(eventStanding);
    final eventKey = boardArgs?.eventGamesKey;
    final hydratedEventGames =
        boardArgs?.eventGames ?? const <TournamentGameSummary>[];
    // Memoized: this walks every hydrated event game to collect sibling tour
    // ids. Live clocks now rebuild below this header, while other header state
    // changes still avoid an O(eventGames) scan plus a UI-isolate string join.
    final historyKey = useMemoized(
      () =>
          boardArgs?.eventPlayerScope is EventPlayerBoardScope
              ? EventPlayerGamesKey(
                tourId: (boardArgs!.eventPlayerScope!).tourIds.first,
                additionalTourIds: (boardArgs!.eventPlayerScope!).tourIds.skip(
                  1,
                ),
                playerName: name,
                fideId: fideId,
                ownerId: historyOwnerId ?? '',
              )
              : boardPlayerHistoryKey(
                eventKey: eventKey,
                eventGames: hydratedEventGames,
                sourceGame: sourceGame,
                allowSourceFallback: _canOpenEventPlayerGames,
                playerName: name,
                fideId: fideId,
                ownerId: historyOwnerId ?? '',
              ),
      [
        boardArgs?.eventPlayerScope,
        eventKey,
        hydratedEventGames,
        sourceGame,
        name,
        fideId,
        historyOwnerId,
      ],
    );
    final requestedHistoryContext = useState<String?>(null);
    final historyRequestContext = useMemoized(
      () =>
          historyKey == null
              ? null
              : '${historyKey.tourIds.join(',')}|${fideId ?? 0}|${name.trim()}',
      [historyKey, fideId, name],
    );
    final completeHistoryState =
        historyRequestContext == null ||
                requestedHistoryContext.value != historyRequestContext
            ? null
            : ref.watch(eventPlayerGamesProvider(historyKey!));
    final completeHistoryGames =
        completeHistoryState?.valueOrNull
            ?.map(TournamentGameSummary.fromGamesTourModel)
            .toList(growable: false) ??
        const <TournamentGameSummary>[];

    final hoverRounds =
        historyKey == null ||
                requestedHistoryContext.value != historyRequestContext
            ? const <PlayerHoverRound>[]
            : ref
                    .watch(
                      playerHoverRoundsProvider(
                        playerHoverRoundsKey(historyKey.tourIds),
                      ),
                    )
                    .valueOrNull ??
                const <PlayerHoverRound>[];

    // Local PGNs (e.g. TWIC) often carry a FIDE ID but no title tag; resolve
    // the title on demand from chess_players, same as the flag backfill.
    final resolvedTitle =
        title.isNotEmpty || titleFromGame
            ? title
            : fideId == null
            ? ''
            : ChessTitleUtils.normalize(
              ref
                      .watch(chessPlayerByFideIdProvider(fideId!))
                      .valueOrNull
                      ?.title ??
                  '',
            );

    final hasName = name.isNotEmpty;
    final hoverGames = useMemoized<List<TournamentGameSummary>>(
      () => _hoverGameSummaries(hydratedEventGames, completeHistoryGames),
      [boardArgs, sourceGame, hydratedEventGames, completeHistoryGames],
    );
    final hoverIsLoading =
        completeHistoryState?.isLoading ??
        (boardArgs?.eventGamesLoading ?? false);
    final hoverContextKey =
        boardArgs?.gameListSelectedId ??
        boardArgs?.gameId ??
        sourceGame?.gameId ??
        '';
    TextStyle identity(double size) => TextStyle(
      fontSize: size,
      height: 1.15,
      letterSpacing: size > 16 ? -.2 : 0,
    );
    final hoverPreview = useMemoized<Widget Function(double)>(
      () {
        if (!hasName) {
          return (size) => Text(
            '—',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: identity(size).copyWith(
              color: context.chessColors.foreground,
              fontWeight: FontWeight.w600,
            ),
          );
        }
        Widget preview(TextStyle style) => PlayerHoverPreview(
          triggerLabel: _playerHeaderLabel(name),
          player: PlayerHoverPreviewIdentity(
            name: name,
            federation: federation,
            title: resolvedTitle,
            rating: rating,
            ratingChange: eventStanding?.scoreChange,
            pointsText: matchScore,
            fideId: fideId,
            photoUrl: photoUrl,
            consultationPair: pair,
          ),
          // Each member is a tap target of its own, opening the pair's
          // score card exactly as a tap on the bar does.
          label:
              pair == null
                  ? null
                  : DesktopConsultationPairName(
                    key: const ValueKey<String>(
                      'desktop-board-player-consultation-pair',
                    ),
                    pair: pair,
                    full: true,
                    style: style.copyWith(
                      color: context.chessColors.foreground,
                      fontWeight: FontWeight.w600,
                    ),
                    titleStyle: style.copyWith(
                      color: context.chessColors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                    flag:
                        compact
                            ? const ConsultationPairFlagSize(
                              width: 20,
                              height: 14,
                            )
                            : const ConsultationPairFlagSize(
                              width: 22,
                              height: 15,
                            ),
                    onTapMember: (_) => _openBarPlayer(ref),
                  ),
          games: hoverGames,
          eventTourIds: historyKey?.tourIds ?? const <String>[],
          rounds: hoverRounds,
          isLoading: hoverIsLoading,
          openAbove: openAbove,
          contextKey: '$hoverContextKey|$historyRequestContext',
          onPreviewOpened:
              historyRequestContext == null
                  ? null
                  : () {
                    requestedHistoryContext.value = historyRequestContext;
                  },
          onPreviewClosed:
              historyRequestContext == null
                  ? null
                  : () {
                    if (requestedHistoryContext.value ==
                        historyRequestContext) {
                      requestedHistoryContext.value = null;
                    }
                  },
          textStyle: style.copyWith(
            color: context.chessColors.foreground,
            fontWeight: FontWeight.w600,
          ),
          onOpenPlayerInNewTab: (player) => _openProfileInNewTab(ref, player),
          onOpenScoreCard: () => _openPlayer(ref, showEventScoreCard: true),
          onOpenOpponentInNewTab:
              (opponent) => _openProfileInNewTab(ref, opponent),
          onOpenGameInNewTab:
              (game) =>
                  _openPreviewGameInNewTab(ref, game, hoverGames, historyKey),
        );
        // Reuse the same hover target during board resizes, including the
        // narrower picture-in-picture layout.
        final previews = <double, Widget>{};
        return (size) => previews[size] ??= preview(identity(size));
      },
      [
        hasName,
        name,
        federation,
        resolvedTitle,
        rating,
        eventStanding,
        matchScore,
        fideId,
        photoUrl,
        pair,
        hoverGames,
        hoverIsLoading,
        hoverRounds,
        historyRequestContext,
        boardArgs,
        sourceGame,
        viewSource,
        openAbove,
        compact,
        hoverContextKey,
      ],
    );
    final body = Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 0,
        vertical: compact ? 1 : 2,
      ),
      // A phone-width browser board has no room for the photo and a name;
      // the name matters more, so the photo steps aside. The desktop app's
      // picture-in-picture window opens at 356 px and keeps its photos.
      child: LayoutBuilder(
        builder: (context, header) {
          // A row given height to spare names its player across the board.
          final large =
              !compact && header.maxHeight >= 56 && header.maxWidth >= 460;
          final avatar = large ? 50.0 : 38.0;
          return Row(
            children: [
              // A phone shows the result as the phone app does: the
              // side's score at the far left, in the win, loss or draw
              // colour, rather than a chip beside the clock.
              if (compact && result != null)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: PhoneBoardResultMark(
                    result: result!,
                    customPoints: boardPlayerAwardedPoints(
                      isWhite: isWhite,
                      sourceGame: sourceGame,
                      args: boardArgs,
                    ),
                  ),
                ),
              if (!compact && header.maxWidth >= (kIsWeb ? 360 : 320)) ...[
                Container(
                  key: const ValueKey<String>('desktop-board-player-avatar'),
                  width: avatar,
                  height: avatar,
                  decoration: BoxDecoration(
                    color: context.chessColors.hover,
                    borderRadius: BorderRadius.circular(large ? 10 : 8),
                    border: Border.all(
                      color: context.chessColors.foreground.withValues(
                        alpha: 0.10,
                      ),
                    ),
                  ),
                  child:
                      hasPhoto
                          ? PlayerInitialsAvatarCompact(
                            photoUrl: photoUrl,
                            initials: avatarInitials,
                            size: avatar - 2,
                            borderRadius: large ? 9 : 7,
                          )
                          : Container(
                            decoration: BoxDecoration(
                              color:
                                  context.chessColors.isLight
                                      ? context.chessColors.hover
                                      : const Color(0xFF2A2B2F),
                              borderRadius: BorderRadius.circular(
                                large ? 9 : 7,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              avatarInitials,
                              style: TextStyle(
                                color: context.chessColors.foreground
                                    .withValues(alpha: 0.78),
                                fontSize: large ? 17 : 14,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                ),
                const SizedBox(width: 12),
              ],
              // A pair's flags and titles sit with each member's name.
              if (pair == null) ...[
                BackfilledFederationFlag(
                  federation: federation,
                  fideId: fideId,
                  playerName:
                      allowNameFlagLookup && (fideId ?? 0) <= 0 ? name : null,
                  width:
                      compact
                          ? 20
                          : large
                          ? 27
                          : 22,
                  height:
                      compact
                          ? 14
                          : large
                          ? 18
                          : 15,
                  borderRadius: BorderRadius.circular(2),
                ),
                SizedBox(
                  width:
                      compact
                          ? 5
                          : large
                          ? 10
                          : 7,
                ),
              ],
              Expanded(
                // With limited space let the rating give way before the name.
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // Keep both names the same size regardless of clock width.
                    final wide = !compact && header.maxWidth >= 530;
                    final detailStyle = TextStyle(
                      fontSize:
                          large
                              ? 15
                              : wide
                              ? 13
                              : 12,
                      height: 1.15,
                    );
                    final markSize = large ? 18.0 : 15.0;
                    final markGap = large ? 5.0 : 3.0;
                    final room =
                        constraints.maxWidth -
                        (markSize + markGap) * (form?.count ?? 0);
                    final identityRow = Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (pair == null &&
                            resolvedTitle.isNotEmpty &&
                            room >= 60) ...[
                          Text(
                            resolvedTitle,
                            style: detailStyle.copyWith(
                              color: context.chessColors.accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(width: large ? 6 : 4),
                        ],
                        Flexible(
                          child: hoverPreview(
                            large
                                ? 17
                                : wide
                                ? 14
                                : 13,
                          ),
                        ),
                        if (rating > 0 && room >= (compact ? 118 : 176)) ...[
                          SizedBox(width: large ? 8 : 5),
                          Text(
                            '$rating',
                            style: detailStyle.copyWith(
                              color: context.chessColors.secondary,
                              fontWeight: FontWeight.w500,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ],
                    );
                    if (form == null) return identityRow;
                    return Row(
                      children: [
                        Flexible(child: identityRow),
                        PlayerFormMarks(
                          form: form,
                          size: markSize,
                          gap: markGap,
                        ),
                      ],
                    );
                  },
                ),
              ),
              if (useLiveClock && activeGameId != null)
                _LiveBoardPlayerClock(
                  gameId: activeGameId!,
                  sourceGame: sourceGame,
                  isWhite: isWhite,
                  isToMove: isToMove,
                  result: compact ? null : result,
                  fallbackText: clockText ?? '',
                  compact: compact,
                  large: large,
                )
              else if (hasUsableClockDisplay(clockText) ||
                  (!compact && result != null)) ...[
                SizedBox(width: compact ? 6 : 10),
                _PlayerClock(
                  text: clockText ?? '',
                  isToMove: isToMove,
                  result: compact ? null : result,
                  compact: compact,
                  large: large,
                  customPoints: boardPlayerAwardedPoints(
                    isWhite: isWhite,
                    sourceGame: sourceGame,
                    args: boardArgs,
                  ),
                ),
              ],
              if (trailingControl != null) ...[
                const SizedBox(width: 8),
                trailingControl!,
              ],
            ],
          );
        },
      ),
    );

    if (!hasName) return body;
    return ClickCursor(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _openBarPlayer(ref),
        child: body,
      ),
    );
  }

  List<TournamentGameSummary> _hoverGameSummaries(
    List<TournamentGameSummary> hydratedEventGames,
    List<TournamentGameSummary> completeHistoryGames,
  ) {
    final args = boardArgs;
    final candidates =
        args == null
            ? const <TournamentGameSummary>[]
            : args.eventGamesKey != null && hydratedEventGames.isNotEmpty
            ? hydratedEventGames
            : args.eventGames.isNotEmpty
            ? args.eventGames
            : args.routeGames.isNotEmpty
            ? args.routeGames
            : args.databaseGames;
    if (completeHistoryGames.isNotEmpty) {
      final byId = <String, TournamentGameSummary>{
        for (final game in candidates)
          if (game.id.trim().isNotEmpty) game.id: game,
        for (final game in completeHistoryGames)
          if (game.id.trim().isNotEmpty) game.id: game,
      };
      final current = sourceGame;
      if (current != null && current.gameId.trim().isNotEmpty) {
        byId[current.gameId] = TournamentGameSummary.fromGamesTourModel(
          current,
        );
      }
      final currentId =
          current?.gameId.trim().isNotEmpty == true
              ? current!.gameId.trim()
              : (args?.gameListSelectedId ?? args?.gameId ?? '').trim();
      final ordered = <TournamentGameSummary>[];
      final included = <String>{};

      void include(TournamentGameSummary? game) {
        if (game == null || !included.add(game.id)) return;
        ordered.add(game);
      }

      include(byId[currentId]);
      final priorRounds =
          completeHistoryGames.asMap().entries.toList()..sort((left, right) {
            final leftRound = _hoverRoundNumber(left.value);
            final rightRound = _hoverRoundNumber(right.value);
            if (leftRound != null &&
                rightRound != null &&
                leftRound != rightRound) {
              return rightRound.compareTo(leftRound);
            }
            if (leftRound != null && rightRound == null) return -1;
            if (leftRound == null && rightRound != null) return 1;
            return right.key.compareTo(left.key);
          });
      for (final entry in priorRounds) {
        include(byId[entry.value.id]);
      }
      for (final game in candidates) {
        include(byId[game.id]);
      }
      return List<TournamentGameSummary>.unmodifiable(ordered);
    }
    final byId = <String, TournamentGameSummary>{
      for (final game in candidates)
        if (game.id.trim().isNotEmpty) game.id: game,
    };
    final current = sourceGame;
    if (current != null && current.gameId.trim().isNotEmpty) {
      byId[current.gameId] = TournamentGameSummary.fromGamesTourModel(current);
    }
    return byId.values.toList(growable: false);
  }

  int? _hoverRoundNumber(TournamentGameSummary game) {
    for (final value in <String>[
      game.roundLabel,
      game.roundSlug,
      game.roundId,
    ]) {
      final matches = RegExp(r'\d+').allMatches(value).toList();
      if (matches.isEmpty) continue;
      return int.tryParse(matches.last.group(0)!);
    }
    return null;
  }

  void _openProfileInNewTab(
    WidgetRef ref,
    PlayerHoverPreviewIdentity opponent,
  ) {
    final playerName = opponent.name.trim();
    if (playerName.isEmpty) return;
    openPlayerProfile(
      ref,
      PlayerProfileArgs(
        playerName: playerName,
        fideId: opponent.fideId,
        title: opponent.title.trim().isEmpty ? null : opponent.title.trim(),
        federation:
            opponent.federation.trim().isEmpty
                ? null
                : opponent.federation.trim(),
        rating: opponent.rating > 0 ? opponent.rating : null,
        dataSource: _profileSourceFor(
          sourceGame?.source ?? GameSource.supabase,
        ),
      ),
      focus: true,
      reuseExisting: false,
    );
  }

  bool get _canOpenEventPlayerGames {
    final args = boardArgs;
    return args != null &&
        (args.viewSource == ChessboardView.tour ||
            args.viewSource == ChessboardView.forYou ||
            args.viewSource == ChessboardView.countryman) &&
        args.databaseGames.isEmpty &&
        args.databaseGamesContinuation == null &&
        (args.eventPlayerScope != null ||
            (sourceGame ?? args.sourceGame)?.source == GameSource.supabase);
  }

  void _openPreviewGameInNewTab(
    WidgetRef ref,
    TournamentGameSummary selected,
    List<TournamentGameSummary> previewGames,
    EventPlayerGamesKey? historyKey,
  ) {
    final args = boardArgs;
    if (historyKey != null && args != null && _canOpenEventPlayerGames) {
      final priorScope = args.eventPlayerScope;
      final scope = EventPlayerBoardScope(
        tourIds: historyKey.tourIds,
        playerName: name,
        fideId: fideId,
        eventTitle:
            priorScope is EventPlayerBoardScope
                ? priorScope.eventTitle
                : args.tournamentTitle,
        eventBroadcastId: args.eventBroadcastId,
      );
      final games = eventPlayerBoardGames(scope, previewGames);
      if (!games.any((game) => game.id == selected.id)) return;
      final openContext = ref.context;
      unawaited(
        openTournamentGameTab(
          ref,
          _gamesTourModelFromSummary(
            selected,
            source: selected.sourceBeside(sourceGame?.source),
          ),
          scope.title,
          eventGames: [
            for (final game in games)
              _gamesTourModelFromSummary(
                game,
                source: game.sourceBeside(sourceGame?.source),
              ),
          ],
          eventPlayerScope: scope,
          eventBroadcastId: scope.eventBroadcastId,
          // A player subset changes the rail, never its source entitlement.
          accessContext: args.sourceAccessContext,
          viewSource: ChessboardView.tour,
          focus: true,
          reuseExisting: false,
          replaceActive: false,
        ).catchError((Object error) {
          if (openContext.mounted) {
            showDesktopToast(
              openContext,
              'Could not open event games. Please retry.',
              error: true,
            );
          }
        }),
      );
      return;
    }
    if (args?.databaseGames.isNotEmpty == true) {
      final pgn = selected.pgn?.trim() ?? '';
      final localPgnSaveOrigin = _boardLibrarySaveOriginForSummary(selected);
      final hasPlayableLocalPgn = pgnHasMoves(pgn);
      openBoardGameTab(
        ref,
        BoardTabGameArgs(
          gameId:
              hasPlayableLocalPgn || localPgnSaveOrigin != null
                  ? null
                  : selected.id,
          pgn: pgn,
          label:
              selected.name.trim().isEmpty
                  ? '${selected.whitePlayer} – ${selected.blackPlayer}'
                  : selected.name.trim(),
          whiteName: selected.whitePlayer,
          blackName: selected.blackPlayer,
          whiteFederation: selected.whiteFederation,
          blackFederation: selected.blackFederation,
          whiteTitle: selected.whiteTitle,
          blackTitle: selected.blackTitle,
          whiteRating: selected.whiteRating,
          blackRating: selected.blackRating,
          whiteFideId: selected.whiteFideId,
          blackFideId: selected.blackFideId,
          fenSeed: selected.fen,
          initialFen: args!.initialFen ?? selected.fen,
          viewSource: args.viewSource,
          eventBroadcastId: args.eventBroadcastId,
          databaseTitle: args.databaseTitle,
          databaseGames: [
            for (final game in args.databaseGames)
              if (game.id == selected.id) selected else game,
          ],
          databaseGamesPagination: args.databaseGamesPagination,
          databaseGamesContinuation: args.databaseGamesContinuation,
          localOpeningTreeIndex: args.localOpeningTreeIndex,
          localOpeningTreeTitle: args.localOpeningTreeTitle,
          enableLocalOpeningTreePicker: args.enableLocalOpeningTreePicker,
          hideLocalOpeningTreePicker: args.hideLocalOpeningTreePicker,
          gameListSelectedId: selected.id,
          librarySaveOrigin: localPgnSaveOrigin,
          // Source provenance only: the next rail game is a fresh request.
          accessContext: args.sourceAccessContext,
          // The same source, so the same copy and save verdicts.
          allowGameCopy: args.allowGameCopy,
          allowGameSave: args.allowGameSave,
          gameCopyLevels: args.gameCopyLevels,
          collectionVideos: args.collectionVideos,
        ),
        focus: true,
        reuseExisting: false,
        replaceActive: false,
      );
      return;
    }

    GamesTourModel modelOf(TournamentGameSummary summary) =>
        _gamesTourModelFromSummary(
          summary,
          source: summary.sourceBeside(sourceGame?.source),
        );
    final selectedGame = modelOf(selected);
    final eventContext = args?.eventGames.isNotEmpty == true;
    final routeContext = !eventContext && args?.routeGames.isNotEmpty == true;
    final eventSummaries =
        eventContext && previewGames.isNotEmpty
            ? previewGames
            : (args?.eventGames ?? const <TournamentGameSummary>[]);
    final eventGames =
        eventContext
            ? [for (final summary in eventSummaries) modelOf(summary)]
            : const <GamesTourModel>[];
    final routeGames =
        routeContext
            ? [for (final summary in args!.routeGames) modelOf(summary)]
            : const <GamesTourModel>[];
    final title =
        eventContext && args!.tournamentTitle.trim().isNotEmpty
            ? args.tournamentTitle
            : routeContext && args!.routeTitle.trim().isNotEmpty
            ? args.routeTitle
            : gameEventTitle(selectedGame) ?? 'Game';
    unawaited(
      openTournamentGameTab(
        ref,
        selectedGame,
        title,
        eventGames: eventGames,
        routeTitle: routeContext ? args!.routeTitle : '',
        routeGames: routeGames,
        eventGamesContinuation:
            eventContext ? args!.eventGamesContinuation : null,
        routeGamesContinuation:
            routeContext ? args!.routeGamesContinuation : null,
        focus: true,
        reuseExisting: false,
        replaceActive: false,
        viewSource: viewSource,
        eventBroadcastId: args?.eventBroadcastId,
        accessContext: args?.sourceAccessContext,
      ),
    );
  }

  /// The flame and shield this player's card wears in the event.
  PlayerForm? _resolveForm(WidgetRef ref) {
    final game = sourceGame;
    final tourId = game?.tourId.trim() ?? '';
    if (game == null || tourId.isEmpty || !_canOpenEventPlayerGames) {
      return null;
    }
    final forms =
        ref
            .watch(
              openGameFormsProvider((
                tourId: tourId,
                gameId: game.gameId,
                whitePoints:
                    game.hasStarted
                        ? switch (game.gameStatus) {
                          GameStatus.whiteWins => 1,
                          GameStatus.blackWins => 0,
                          GameStatus.draw => 0.5,
                          _ => null,
                        }
                        : null,
              )),
            )
            .valueOrNull;
    return isWhite ? forms?.white : forms?.black;
  }

  PlayerStandingModel? _resolveEventStanding(WidgetRef ref) {
    final game = sourceGame;
    final tourId = game?.tourId.trim() ?? '';
    if (game == null || tourId.isEmpty) return null;

    // The keyed stream merges only live standings explicitly tagged with this
    // tour and refreshable official roster data. It therefore remains stable
    // across desktop tab changes without pairing a preserved async value with
    // another event's newly selected scope.
    final standings =
        ref.watch(tournamentRosterStandingsProvider(tourId)).valueOrNull;
    if (standings == null || standings.isEmpty) return null;
    return boardPlayerStanding(
      standings: standings,
      fideId: fideId,
      name: name,
    );
  }

  String? _resolveMatchScore(PlayerStandingModel? eventStanding) {
    final game = sourceGame;
    final roundNumber = boardGameRoundNumber(game);
    final override =
        game != null && roundNumber == null
            ? null
            : compactBoardMatchScore(pointsText, requiredPlayed: roundNumber);
    if (override != null) return override;
    if (game == null || roundNumber == null) return null;
    return compactBoardMatchScore(
      eventStanding?.matchScore,
      requiredPlayed: roundNumber,
    );
  }

  /// A tap on the bar, or on one member of a consultation pair in it: the
  /// side's score card, scoped to the event when the tab has one.
  void _openBarPlayer(WidgetRef ref) => _openPlayer(
    ref,
    showEventScoreCard:
        _canOpenEventPlayerGames &&
        (boardArgs?.eventBroadcastId != null ||
            boardArgs?.eventGamesKey != null ||
            boardArgs?.eventPlayerScope != null ||
            boardArgs?.eventGames.isNotEmpty == true),
  );

  void _openPlayer(WidgetRef ref, {bool showEventScoreCard = false}) {
    final game = sourceGame ?? boardArgs?.sourceGame;
    final sideCard =
        game == null ? null : (isWhite ? game.whitePlayer : game.blackPlayer);
    final player = synthesizePlayerStandingModel(
      name: name,
      title:
          title.isNotEmpty
              ? title
              : (sideCard?.title.isNotEmpty == true ? sideCard?.title : null),
      countryCode:
          federation.isNotEmpty
              ? federation
              : (sideCard?.countryCode.isNotEmpty == true
                  ? sideCard!.countryCode
                  : (sideCard?.federation ?? '')),
      rating: rating > 0 ? rating : sideCard?.rating,
      fideId: sideCard?.fideId ?? fideId,
    );
    final eventGame =
        showEventScoreCard
            ? boardPlayerTapEventContextGame(game) ??
                _boardArgsEventContextGame(boardArgs)
            : null;
    final profileSource = _profileSourceFor(
      eventGame?.source ?? game?.source ?? GameSource.supabase,
    );

    if (eventGame == null) {
      final tabId = openPlayerProfile(
        ref,
        PlayerProfileArgs(
          playerName: player.name,
          fideId: player.fideId,
          title: player.title,
          federation: player.countryCode.isEmpty ? null : player.countryCode,
          rating: player.score > 0 ? player.score : null,
          dataSource: profileSource,
          gamebasePlayerId: sideCard?.gamebasePlayerId,
        ),
      );
      ref
          .read(playerProfileSectionByTabIdProvider.notifier)
          .update(
            (sections) => {...sections, tabId: PlayerProfileSection.overview},
          );
      return;
    }

    ref.read(chessboardViewFromProviderNew.notifier).state = viewSource;
    // Home and Countrymen can open the same broadcast as the event page.
    // Use the board's section, regardless of the launching surface.
    if (eventGame.source == GameSource.supabase &&
        eventGame.tourId.trim().isNotEmpty) {
      final selected = ref.read(selectedBroadcastModelProvider);
      openEventPlayerScoreCard(
        ref,
        player,
        tourId: eventGame.tourId,
        broadcast:
            selected?.id == boardArgs?.eventBroadcastId ? selected : null,
        games: _scoreCardGamesContextForBoardTap(eventGame, boardArgs)
            .where((row) => row.tourId == eventGame.tourId)
            .toList(growable: false),
        accessContext: boardArgs?.sourceAccessContext,
      );
      return;
    }
    ref.read(scoreCardHasEventContextProvider.notifier).state = true;
    ref.read(scoreCardPlayerProfileDataSourceProvider.notifier).state =
        profileSource;

    // Board tabs carry their own event list. Prefer it over the legacy
    // selected-broadcast global so a score card opened from a game cannot
    // inherit an unrelated player/history context after tab navigation.
    ref.read(selectedBroadcastModelProvider.notifier).state = null;
    ref
        .read(scoreCardGamesContextProvider.notifier)
        .state = _scoreCardGamesContextForBoardTap(eventGame, boardArgs);

    openPlayerScoreCard(
      ref,
      player,
      fromTournamentContext: true,
      accessContext: boardArgs?.sourceAccessContext,
    );
  }

  PlayerProfileDataSource _profileSourceFor(GameSource source) {
    return source == GameSource.twic
        ? PlayerProfileDataSource.twic
        : PlayerProfileDataSource.supabase;
  }
}

BoardTabLibrarySaveOrigin? _boardLibrarySaveOriginForSummary(
  TournamentGameSummary game,
) {
  final source = game.localPgnSource;
  if (source == null || source.sourcePath.trim().isEmpty) return null;
  return BoardTabLibrarySaveOrigin.localPgnFile(
    sourcePath: source.sourcePath,
    sourceIndex: source.sourceIndex,
    sourceFileGameCount: source.sourceFileGameCount,
    sourcePgnFingerprint: source.pgnFingerprint,
    sourceRecordRevision: source.recordRevision,
    title: source.title,
  );
}

// Only explicit PGN "family, given" names are reversed. Feed identities,
// player searches and names already in natural order stay unchanged.
String _playerHeaderLabel(String name) {
  final parts = name.split(',');
  if (parts.length != 2) return name.trim();
  return '${parts.last.trim()} ${parts.first.trim()}'.trim();
}

String _playerHeaderInitials(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '?';
  final commaParts = trimmed.split(',');
  if (commaParts.length >= 2) {
    final leftName = commaParts[0].trim();
    final rightName = commaParts[1].trim();
    if (leftName.isNotEmpty && rightName.isNotEmpty) {
      return '${leftName[0]}${rightName[0]}'.toUpperCase();
    }
  }
  final words =
      trimmed.split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();
  if (words.length >= 2) return '${words[0][0]}${words[1][0]}'.toUpperCase();
  return trimmed.substring(0, trimmed.length >= 2 ? 2 : 1).toUpperCase();
}

GamesTourModel? _boardArgsEventContextGame(BoardTabGameArgs? args) {
  final gameId = args?.gameId?.trim();
  if (args == null || gameId == null || gameId.isEmpty) {
    return null;
  }

  final summary =
      _findSummaryById(args.eventGames, gameId) ??
      _findSummaryById(args.routeGames, gameId);
  if (summary != null) {
    final model = _gamesTourModelFromSummary(summary);
    return model.tourId.trim().isEmpty ? null : model;
  }

  final tourId =
      _firstNonBlankTourId(args.eventGames) ??
      _firstNonBlankTourId(args.routeGames);
  if (tourId == null || tourId.isEmpty) {
    return null;
  }

  return GamesTourModel(
    gameId: gameId,
    whitePlayer: PlayerCard(
      name: args.whiteName,
      federation: args.whiteFederation,
      title: args.whiteTitle,
      rating: args.whiteRating,
      countryCode: args.whiteFederation,
      fideId: args.whiteFideId,
      team: null,
    ),
    blackPlayer: PlayerCard(
      name: args.blackName,
      federation: args.blackFederation,
      title: args.blackTitle,
      rating: args.blackRating,
      countryCode: args.blackFederation,
      fideId: args.blackFideId,
      team: null,
    ),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.unknown,
    roundId: '',
    tourId: tourId,
    pgn: args.pgn.trim().isEmpty ? null : args.pgn,
    fen: args.fenSeed,
  );
}

List<GamesTourModel> _scoreCardGamesContextForBoardTap(
  GamesTourModel eventGame,
  BoardTabGameArgs? args,
) {
  final summaries = args?.eventGames ?? const <TournamentGameSummary>[];
  if (summaries.isEmpty) {
    return <GamesTourModel>[eventGame];
  }

  final byId = <String, GamesTourModel>{};
  for (final summary in summaries) {
    final id = summary.id.trim();
    if (id.isEmpty) continue;
    byId[id] = _gamesTourModelFromSummary(summary, source: eventGame.source);
  }
  byId[eventGame.gameId] = eventGame;
  return byId.values.toList(growable: false);
}

TournamentGameSummary? _findSummaryById(
  List<TournamentGameSummary> summaries,
  String gameId,
) {
  for (final summary in summaries) {
    if (summary.id == gameId) return summary;
  }
  return null;
}

List<TournamentGameSummary> _syncLiveGameSummaryList(
  List<TournamentGameSummary> summaries, {
  required String gameId,
  required String? pgn,
  required String? fen,
  required GameStatus status,
  required DateTime? lastMoveTime,
  required bool hasStarted,
  required PlayerCard? whitePlayer,
  required PlayerCard? blackPlayer,
}) {
  var changed = false;
  final updated = <TournamentGameSummary>[
    for (final summary in summaries)
      if (summary.id == gameId)
        _summaryWithLiveState(
          summary,
          pgn: pgn,
          fen: fen,
          status: status,
          lastMoveTime: lastMoveTime,
          hasStarted: hasStarted,
          whitePlayer: whitePlayer,
          blackPlayer: blackPlayer,
          onChanged: () => changed = true,
        )
      else
        summary,
  ];
  return changed
      ? List<TournamentGameSummary>.unmodifiable(updated)
      : summaries;
}

TournamentGameSummary _summaryWithLiveState(
  TournamentGameSummary summary, {
  required String? pgn,
  required String? fen,
  required GameStatus status,
  required DateTime? lastMoveTime,
  required bool hasStarted,
  required PlayerCard? whitePlayer,
  required PlayerCard? blackPlayer,
  required VoidCallback onChanged,
}) {
  final nextPgn = pgn?.trim().isNotEmpty == true ? pgn!.trim() : summary.pgn;
  final nextFen = fen?.trim().isNotEmpty == true ? fen!.trim() : summary.fen;
  final nextStatus = status == GameStatus.unknown ? summary.status : status;
  final nextLastMoveTime = lastMoveTime ?? summary.lastMoveTime;
  final nextHasStarted = hasStarted || summary.hasStarted;
  final nextHasPgn = (nextPgn?.trim().isNotEmpty ?? false) || summary.hasPgn;
  final nextWhiteName = whitePlayer?.name ?? summary.whitePlayer;
  final nextBlackName = blackPlayer?.name ?? summary.blackPlayer;
  final playersChanged =
      whitePlayer != null &&
      blackPlayer != null &&
      (nextWhiteName != summary.whitePlayer ||
          nextBlackName != summary.blackPlayer ||
          whitePlayer.federation != summary.whiteFederation ||
          blackPlayer.federation != summary.blackFederation ||
          whitePlayer.title != summary.whiteTitle ||
          blackPlayer.title != summary.blackTitle ||
          whitePlayer.rating != summary.whiteRating ||
          blackPlayer.rating != summary.blackRating ||
          whitePlayer.fideId != summary.whiteFideId ||
          blackPlayer.fideId != summary.blackFideId ||
          (whitePlayer.team ?? '') != summary.whiteTeam ||
          (blackPlayer.team ?? '') != summary.blackTeam ||
          whitePlayer.customPoints != summary.whiteCustomPoints ||
          blackPlayer.customPoints != summary.blackCustomPoints);
  if (nextPgn == summary.pgn &&
      nextFen == summary.fen &&
      nextStatus == summary.status &&
      nextLastMoveTime == summary.lastMoveTime &&
      nextHasStarted == summary.hasStarted &&
      nextHasPgn == summary.hasPgn &&
      !playersChanged) {
    return summary;
  }
  onChanged();
  return summary.copyWith(
    pgn: nextPgn,
    fen: nextFen,
    status: nextStatus,
    lastMoveTime: nextLastMoveTime,
    hasStarted: nextHasStarted,
    name: playersChanged ? '$nextWhiteName vs $nextBlackName' : null,
    whitePlayer: playersChanged ? nextWhiteName : null,
    blackPlayer: playersChanged ? nextBlackName : null,
    whiteFederation: playersChanged ? whitePlayer.federation : null,
    blackFederation: playersChanged ? blackPlayer.federation : null,
    whiteTitle: playersChanged ? whitePlayer.title : null,
    blackTitle: playersChanged ? blackPlayer.title : null,
    whiteRating: playersChanged ? whitePlayer.rating : null,
    blackRating: playersChanged ? blackPlayer.rating : null,
    whiteFideId: playersChanged ? whitePlayer.fideId : null,
    blackFideId: playersChanged ? blackPlayer.fideId : null,
    whiteTeam: playersChanged ? whitePlayer.team ?? '' : null,
    blackTeam: playersChanged ? blackPlayer.team ?? '' : null,
    whiteCustomPoints: whitePlayer?.customPoints,
    blackCustomPoints: blackPlayer?.customPoints,
    clearWhiteCustomPoints:
        whitePlayer != null && whitePlayer.customPoints == null,
    clearBlackCustomPoints:
        blackPlayer != null && blackPlayer.customPoints == null,
  );
}

String? _firstNonBlankTourId(List<TournamentGameSummary> summaries) {
  for (final summary in summaries) {
    final tourId = summary.tourId.trim();
    if (tourId.isNotEmpty) return tourId;
  }
  return null;
}

GamesTourModel _gamesTourModelFromSummary(
  TournamentGameSummary summary, {
  GameSource source = GameSource.supabase,
}) {
  final whiteFederation = summary.whiteFederation.trim();
  final blackFederation = summary.blackFederation.trim();
  return GamesTourModel(
    gameId: summary.id,
    source: source,
    whitePlayer: PlayerCard(
      name: summary.whitePlayer,
      federation: whiteFederation,
      title: summary.whiteTitle,
      rating: summary.whiteRating,
      countryCode: whiteFederation,
      fideId: summary.whiteFideId,
      customPoints: summary.whiteCustomPoints,
      team: null,
    ),
    blackPlayer: PlayerCard(
      name: summary.blackPlayer,
      federation: blackFederation,
      title: summary.blackTitle,
      rating: summary.blackRating,
      countryCode: blackFederation,
      fideId: summary.blackFideId,
      customPoints: summary.blackCustomPoints,
      team: null,
    ),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: summary.status,
    fen: summary.fen,
    pgn: summary.pgn,
    timeControlText: summary.timeControlText,
    boardNr: summary.boardNumber,
    roundId: summary.roundId,
    roundSlug: summary.roundSlug.trim().isEmpty ? null : summary.roundSlug,
    tourId: summary.tourId,
    tourSlug: summary.tourSlug.trim().isEmpty ? null : summary.tourSlug,
    broadcastSlug: summary.broadcastSlug,
    lastMoveTime: summary.lastMoveTime,
    dateStart: summary.startsAt,
    gameDay: summary.gameDay,
    openingName: summary.openingName,
  );
}

class _LivePlayerClockSnapshot {
  const _LivePlayerClockSnapshot({
    required this.seconds,
    required this.lastMoveTime,
  });

  final int? seconds;
  final DateTime? lastMoveTime;

  static _LivePlayerClockSnapshot? fromGame(
    GamesTourModel? game, {
    required bool isWhite,
  }) {
    if (game == null) return null;
    return _LivePlayerClockSnapshot(
      seconds: isWhite ? game.whiteClockSeconds : game.blackClockSeconds,
      lastMoveTime: game.lastMoveTime,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is _LivePlayerClockSnapshot &&
            other.seconds == seconds &&
            other.lastMoveTime == lastMoveTime;
  }

  @override
  int get hashCode => Object.hash(seconds, lastMoveTime);
}

/// The selected broadcast can update its clocks several times per second.
/// Keep that subscription below the complete player header so clock traffic
/// never rebuilds avatars, flags, hover previews, or their gesture trees.
class _LiveBoardPlayerClock extends ConsumerWidget {
  const _LiveBoardPlayerClock({
    required this.gameId,
    required this.sourceGame,
    required this.isWhite,
    required this.isToMove,
    required this.result,
    required this.fallbackText,
    required this.compact,
    required this.large,
  });

  final String gameId;
  final GamesTourModel? sourceGame;
  final bool isWhite;
  final bool isToMove;
  final DesktopBoardPlayerResult? result;
  final String fallbackText;
  final bool compact;
  final bool large;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liveSnapshot =
        ref.watch(
          baseGameProvider(gameId).select(
            (game) => _LivePlayerClockSnapshot.fromGame(game, isWhite: isWhite),
          ),
        ) ??
        _LivePlayerClockSnapshot.fromGame(sourceGame, isWhite: isWhite);
    final liveClockSeconds = liveSnapshot?.seconds;
    final liveLastMoveTime = liveSnapshot?.lastMoveTime;
    final hasRecordedLiveClock =
        liveClockSeconds != null && liveClockSeconds >= 0;
    if (!hasRecordedLiveClock &&
        !hasUsableClockDisplay(fallbackText) &&
        result == null) {
      return const SizedBox.shrink();
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(width: compact ? 6 : 10),
        _PlayerClock(
          text: fallbackText,
          isToMove: isToMove,
          result: result,
          compact: compact,
          large: large,
          liveClockSeconds: hasRecordedLiveClock ? liveClockSeconds : null,
          liveLastMoveTime: hasRecordedLiveClock ? liveLastMoveTime : null,
          liveCountdownActive:
              hasRecordedLiveClock && isToMove && liveLastMoveTime != null,
        ),
      ],
    );
  }
}

/// Spring-animated player clock badge.
///
/// Two motion stories layered together:
///
///  1. **Active-side tint** (motor state spring). When `isToMove` flips,
///     the clock face, outline and digits transition together.
///
///  2. **Digit transition** (none). Per Trello #461 the clock counts
///     down in place — no per-second slide/fade animation. The displayed
///     time string is computed in this widget: for live boards it
///     subtracts wall-clock elapsed since `liveLastMoveTime` from the
///     last `liveClockSeconds` snapshot (1 Hz tick via
///     [dateTimeProvider]); for any earlier ply it uses the PGN-baked
///     `text`. Tabular-figures keeps every digit slot fixed during the
///     swap so the badge width never jitters.
///
/// The phone app's result mark for one side of a finished game: its score
/// ("1", "0", "½", or the event's own points) in the accent for a win, red
/// for a loss and muted for a draw.
class PhoneBoardResultMark extends StatelessWidget {
  const PhoneBoardResultMark({
    super.key,
    required this.result,
    this.customPoints,
  });

  final DesktopBoardPlayerResult result;

  /// The event's own points for this side, when it scores games its way.
  final double? customPoints;

  /// The phone's rule (broadcast_custom_scoring.dart): the event's own
  /// points when they differ from the standard score, else 1, 0 or ½.
  static String labelFor(DesktopBoardPlayerResult result, double? points) {
    final standard = switch (result) {
      DesktopBoardPlayerResult.won => 1.0,
      DesktopBoardPlayerResult.lost => 0.0,
      DesktopBoardPlayerResult.draw => 0.5,
    };
    if (points != null && points != 0 && points != standard) {
      return formatBroadcastScore(points);
    }
    return standard == .5 ? '½' : formatBroadcastScore(standard);
  }

  @override
  Widget build(BuildContext context) {
    final label = labelFor(result, customPoints);
    return Semantics(
      label: switch (result) {
        DesktopBoardPlayerResult.won => 'Won, $label',
        DesktopBoardPlayerResult.lost => 'Lost, $label',
        DesktopBoardPlayerResult.draw => 'Draw, $label',
      },
      excludeSemantics: true,
      child: Text(
        label,
        key: const ValueKey('phone-board-result-mark'),
        style: TextStyle(
          color: switch (result) {
            DesktopBoardPlayerResult.won => context.chessColors.accent,
            DesktopBoardPlayerResult.lost => context.chessColors.error,
            DesktopBoardPlayerResult.draw => context.chessColors.secondary,
          },
          fontSize: 15,
          fontWeight: FontWeight.w600,
          height: 1,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// A finished game's result segment as the watching board's clock capsule
/// draws it (WON / LOST / DRAW), or the event's own points where it scores
/// games its own way. The play board shows the same.
BoardClockResult boardClockResultFor(
  BuildContext context,
  DesktopBoardPlayerResult result, {
  double? points,
}) {
  final colors = context.chessColors;
  final (label, color) = switch (result) {
    DesktopBoardPlayerResult.won => (
      'WON',
      colors.isLight ? colors.accent : colors.accent.withValues(alpha: 0.78),
    ),
    DesktopBoardPlayerResult.lost => (
      'LOST',
      colors.isLight ? colors.error : colors.error.withValues(alpha: 0.82),
    ),
    DesktopBoardPlayerResult.draw => ('DRAW', kMoveStatDrawColor),
  };
  return (
    label:
        parseAwardedPoints(points) == null
            ? label
            : formatAwardedPoints(points!),
    color: color,
  );
}

/// The clock reserves the same width on both sides, including hour-long games.
class _PlayerClock extends StatelessWidget {
  const _PlayerClock({
    required this.text,
    required this.isToMove,
    this.result,
    this.customPoints,
    this.liveClockSeconds,
    this.liveLastMoveTime,
    this.liveCountdownActive = false,
    this.compact = false,
    this.large = false,
  });

  /// PGN-baked clock string for this side at the active pointer
  /// (`1:23:45`, `12:30`, etc). Consulted only when no live snapshot
  /// is present.
  final String text;
  final bool isToMove;
  final bool compact;
  final bool large;
  final DesktopBoardPlayerResult? result;
  final double? customPoints;

  /// Live broadcast snapshot of this side's clock in seconds. When set
  /// (alongside [liveLastMoveTime]) the badge renders the live time
  /// instead of the PGN string.
  final int? liveClockSeconds;
  final DateTime? liveLastMoveTime;

  /// True iff this side is currently on move at the live tip — the
  /// badge then ticks the displayed time down once per second.
  final bool liveCountdownActive;

  @override
  Widget build(BuildContext context) {
    // The static fallback string also decides whether the badge renders at
    // all (an empty PGN clock with no live snapshot hides it).
    // A move timestamp alone is not a clock reading. Keep a recorded zero,
    // but never invent 00:00 or display missing-clock sentinels.
    final result = this.result;
    final hasLive = liveClockSeconds != null && liveClockSeconds! >= 0;
    final fallbackText =
        hasLive
            ? formatClockDisplayFromSeconds(liveClockSeconds!)
            : hasUsableClockDisplay(text)
            ? formatPgnClockForDisplay(text)
            : '';
    if (fallbackText.isEmpty && result == null) {
      return const SizedBox.shrink();
    }

    final countdownActive =
        hasLive && liveCountdownActive && liveLastMoveTime != null;

    return BoardClockCapsule(
      isToMove: isToMove,
      compact: compact,
      large: large,
      result:
          result == null
              ? null
              : boardClockResultFor(context, result, points: customPoints),
      clockBuilder:
          fallbackText.isEmpty
              ? null
              : (style) => _ClockText(
                countdownActive: countdownActive,
                liveClockSeconds: liveClockSeconds,
                liveLastMoveTime: liveLastMoveTime,
                fallbackText: fallbackText,
                style: style,
              ),
    );
  }
}

/// The ticking digits of a live clock badge. Isolated as its own
/// [ConsumerWidget] so that the 1 Hz [dateTimeProvider] tick rebuilds only
/// this leaf `Text` — the surrounding badge decoration (spring colour,
/// border, shadow) in [_PlayerClock] no longer rebuilds every second, it
/// only animates when the side-to-move flips. When the clock is not actively
/// counting down this widget never watches the tick at all.
class _ClockText extends ConsumerWidget {
  const _ClockText({
    required this.countdownActive,
    required this.liveClockSeconds,
    required this.liveLastMoveTime,
    required this.fallbackText,
    required this.style,
  });

  final bool countdownActive;
  final int? liveClockSeconds;
  final DateTime? liveLastMoveTime;
  final String fallbackText;
  final TextStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var display = fallbackText;
    if (countdownActive && TickerMode.valuesOf(context).enabled) {
      final now = ref.watch(
        dateTimeProvider.select((async) => async.valueOrNull),
      );
      final base = liveClockSeconds ?? 0;
      if (now == null) {
        display = formatClockDisplayFromSeconds(base);
      } else {
        final elapsed = now.difference(liveLastMoveTime!).inSeconds;
        final elapsedSeconds = elapsed < 0 ? 0 : elapsed;
        final remaining = base - elapsedSeconds;
        display = formatClockDisplayFromSeconds(remaining < 0 ? 0 : remaining);
      }
    }
    return Text(
      display,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.visible,
      style: style,
    );
  }
}

/// Internal record of one position in the analysis history.
class _Ply {
  const _Ply({
    required this.position,
    required this.san,
    this.nags = const <int>[],
    this.comments = const <String>[],
    this.move,
    this.lastMoveSquare,
  });

  final Position position;

  /// SAN for the move that produced this position. `null` for the initial
  /// position which has no preceding move.
  final String? san;

  /// PGN-baked NAG codes for the move that produced this position
  /// (e.g. `[1, 16]` for `!±`). Empty when the PGN had no annotations.
  /// Lichess-derived annotations are merged in at render time inside
  /// the move list — this list only carries what was authored into the
  /// PGN itself.
  final List<int> nags;

  /// Raw PGN comments attached to the move that produced this position.
  /// Used to extract `[%cal …]` arrows and `[%csl …]` square highlights
  /// the broadcast author baked into the PGN.
  final List<String> comments;

  /// The dartchess [Move] that produced this position. Used both for the
  /// last-move highlight on chessground and for placing NAG/Lichess
  /// annotation badges on the destination square. `null` for the initial
  /// position.
  final Move? move;

  /// Destination square of [move], with castling normalised to the king's
  /// landing square (so badges anchor to the king after O-O / O-O-O).
  final Square? lastMoveSquare;

  Move? get uciMove => move;
}

String _moveLabel(List<_Ply> history, int cursor) {
  if (cursor == 0) return 'Start position';
  final fullMove = (cursor + 1) ~/ 2;
  final isWhite = cursor.isOdd;
  final san = history[cursor].san ?? '';
  final marker = isWhite ? '$fullMove.' : '$fullMove...';
  final progress = '$cursor / ${history.length - 1}';
  return '$marker $san   ·   $progress';
}

/// Pull a Lichess game id out of a parsed PGN's headers. Mirrors the
/// mobile extractor in `chess_board_screen_new.dart` — checks `Site`,
/// `LichessId`, `LichessGameId`, `LichessURL`, `SiteUrl`, `Source`, and
/// the dartchess gameId fallback. Lichess game ids are exactly 8
/// alphanumeric characters; broadcast URLs encode them as the last
/// segment.
final RegExp _kSingleWhitespacePattern = RegExp(r'\s');
final RegExp _kWhitespaceRunPattern = RegExp(r'\s+');
final RegExp _kLichessIdPattern = RegExp(r'^[a-zA-Z0-9]{8}$');
final RegExp _kLichessUrlPattern = RegExp(
  r'lichess\.org/([a-zA-Z0-9]{8})(?:[/?#]|$)',
);
final RegExp _kLichessBroadcastPattern = RegExp(
  r'lichess\.org/broadcast/[^/]+/[^/]+/[a-zA-Z0-9]{8}/([a-zA-Z0-9]{8})',
);
final RegExp _kMoveSignatureStripPattern = RegExp(r'[+#]');
final RegExp _kCalCommentPattern = RegExp(r'\[%cal\s+([^\]]+)\]');
final RegExp _kCslCommentPattern = RegExp(r'\[%csl\s+([^\]]+)\]');

String? _extractLichessGameId(Map<String, String> headers) {
  final candidates = <String?>[
    headers['LichessId'],
    headers['LichessGameId'],
    headers['LichessURL'],
    headers['Site'],
    headers['SiteUrl'],
    headers['Source'],
  ];
  for (final candidate in candidates) {
    if (candidate == null || candidate.isEmpty) continue;
    final trimmed = candidate.trim();
    final broadcastMatch = _kLichessBroadcastPattern.firstMatch(trimmed);
    if (broadcastMatch != null) return broadcastMatch.group(1);
    if (_kLichessIdPattern.hasMatch(trimmed)) return trimmed;
    final m = _kLichessUrlPattern.firstMatch(trimmed);
    if (m != null) return m.group(1);
  }
  return null;
}

String? _extractLichessSiteUrl(Map<String, String> headers) {
  for (final key in const ['Site', 'LichessURL', 'SiteUrl', 'Source']) {
    final v = headers[key];
    if (v != null && v.contains('lichess.org')) return v.trim();
  }
  return null;
}

/// Build the moves-signature the Lichess annotations service uses to
/// dedupe identical lines: `'<count>:<move1>|<move2>|...'` with check/
/// mate markers stripped. Must match mobile's `_buildSignature` exactly
/// or the Edge Function will return null.
String _buildMovesSignature(List<String> moveSans) {
  final normalized =
      moveSans
          .map((san) => san.replaceAll(_kMoveSignatureStripPattern, ''))
          .toList();
  return '${normalized.length}:${normalized.join('|')}';
}

/// True when the user has SFX enabled in board settings. Mirrors the
/// `boardSettingsProviderNew.soundEnabled` toggle so the desktop board
/// honours whatever the user picked on mobile or in the desktop
/// preferences pane. Reads via `ref.read` because we only want a
/// snapshot — we don't want this to rebuild the whole pane every time
/// the user toggles SFX.
bool _shouldPlaySounds(WidgetRef ref, String? tabId) {
  final settings = ref.read(boardSettingsProviderNew).valueOrNull;
  // Default is the same as the model default (true) — if the settings
  // haven't loaded yet, keep sounds on so the first move plays.
  final globallyEnabled = settings?.soundEnabled ?? true;
  // Hidden tabs keep streaming live games (the shell keeps every tab mounted),
  // so a Board left open in the background must not announce moves while the
  // user reads the Events feed or any other tab.
  return shouldPlayTabSound(
    tabId: tabId,
    activeTabId: ref.read(desktopTabsProvider).activeId,
    globallyEnabled: globallyEnabled,
    tabMuted:
        tabId != null && ref.read(boardTabSoundMuteProvider).contains(tabId),
  );
}

/// Castling in dartchess is encoded as king-captures-rook; remap to the
/// king's actual landing square so badge anchors and last-move feedback
/// land where the king ends up rather than on the rook.
Square? _normaliseLastMoveSquare(Position before, Position after, Move? move) {
  if (move == null) return null;
  if (move is NormalMove) {
    // A king-to-rook UCI castle must anchor to the resulting king, not its
    // rook. The coordinates alone cannot identify castling: ordinary rook
    // moves can use e1-a1/h1 or e8-a8/h8 too.
    final movingPiece = before.board.pieceAt(move.from);
    if (movingPiece != null && movingPiece.role == Role.king) {
      return after.board.kingOf(movingPiece.color) ?? move.to;
    }
    return move.to;
  }
  final squares = move.squares.toList();
  return squares.isEmpty ? null : squares.last;
}

/// Map quality NAGs to a Lichess annotation type so we can render the same
/// SVG badge whether the glyph came from PGN-baked `$1`–`$6` or from a
/// Lichess / ChessEver analysis classification.
LichessMoveAnnotationType? _mapNagToAnnotationType(int nag) {
  return annotationTypeFromClassificationNags(<int>[nag]) ??
      annotationTypeFromQualityNags(<int>[nag]);
}

LichessMoveAnnotationType _annotationTypeForReportClassification(
  GameMoveClassification classification,
) => annotationTypeForClassification(classification);

/// A Toby candidate's report class on its destination square: the report
/// mark's own badge, size and placement.
Widget _tobyClassBadge({
  required double boardSize,
  required bool flipped,
  required TobyBoardMark mark,
}) {
  final type = annotationTypeForClassification(mark.classification);
  return _BoardBadge(
    key: ValueKey<Object>(('toby-class', mark.square, mark.classification)),
    boardSize: boardSize,
    square: mark.square,
    flipped: flipped,
    color: _annotationColor(type),
    sizeFactor: 0.40,
    selfContainedChild: true,
    child: SvgPicture.asset(
      _annotationIconAssetPath(type),
      fit: BoxFit.contain,
    ),
  );
}

String _annotationIconAssetPath(LichessMoveAnnotationType type) =>
    moveAnnotationIconAsset(type);

Color _annotationColor(LichessMoveAnnotationType type) =>
    moveAnnotationColor(type);

/// Map a single-letter Lichess colour code (G/Y/B/R/O) to the colour used
/// for both `[%cal …]` arrows and `[%csl …]` square highlights. Mirrors
/// the mobile palette so PGN annotations look identical across shells.
Color _pgnAnnotationColor(String code) {
  switch (code.toUpperCase()) {
    case 'G':
      return const Color(0xFF15781B).withValues(alpha: 0.8);
    case 'Y':
      return const Color(0xFFE58F00).withValues(alpha: 0.8);
    case 'B':
      return const Color(0xFF003088).withValues(alpha: 0.8);
    case 'R':
      return const Color(0xFF882020).withValues(alpha: 0.8);
    case 'O':
      return const Color(0xFFE68F00).withValues(alpha: 0.8);
    default:
      return const Color(0xFF15781B).withValues(alpha: 0.8);
  }
}

/// Pull `[%cal Gg8g7,Re5e4]` arrows and `[%csl Re2,Gd5]` circles out of a
/// move's PGN comments. Authors use these to mark "interesting" squares
/// and tactical motifs; we surface them on chessground via [Shape]s so
/// they look identical to user-drawn shapes from the right-click overlay.
Iterable<cg.Shape> _shapesFromPgnComments(List<String> comments) {
  if (comments.isEmpty) return const [];
  final shapes = <cg.Shape>[];
  for (final comment in comments) {
    for (final match in _kCalCommentPattern.allMatches(comment)) {
      final content = match.group(1);
      if (content == null) continue;
      for (final raw in content.split(',')) {
        final trimmed = raw.trim();
        if (trimmed.length != 5) continue;
        try {
          final orig = Square.fromName(trimmed.substring(1, 3));
          final dest = Square.fromName(trimmed.substring(3, 5));
          if (orig == dest) continue;
          shapes.add(
            cg.Arrow(
              color: _pgnAnnotationColor(trimmed[0]),
              orig: orig,
              dest: dest,
            ),
          );
        } catch (_) {}
      }
    }
    for (final match in _kCslCommentPattern.allMatches(comment)) {
      final content = match.group(1);
      if (content == null) continue;
      for (final raw in content.split(',')) {
        final trimmed = raw.trim();
        if (trimmed.length != 3) continue;
        try {
          final sq = Square.fromName(trimmed.substring(1, 3));
          shapes.add(
            cg.Circle(color: _pgnAnnotationColor(trimmed[0]), orig: sq),
          );
        } catch (_) {}
      }
    }
  }
  return shapes;
}

/// Game-end visual data: per-square highlights (red for the loser's king,
/// mint green for both kings on a draw) plus the loser's king square so
/// the [_FallenKingOverlay] knows where to plant the falling-piece sprite.
class _GameEndingData {
  const _GameEndingData({
    required this.squareHighlights,
    required this.loserKingSquare,
    required this.isDraw,
  });

  final Map<Square, cg.SquareHighlight> squareHighlights;
  final Square? loserKingSquare;
  final bool isDraw;
}

/// Resolve a PGN `[Result]` header into a game-end descriptor. Returns
/// `null` when the result is missing, live (`*`), or the king squares
/// can't be located on the board (shouldn't happen in legal positions
/// but we degrade gracefully).
_GameEndingData? _gameEndingFor(String result, Position position) {
  // Normalise: strip whitespace, lower-case so `"1 - 0"`, `"1.0-0.0"`,
  // unicode `½` and a few other fragmentations all map to the canonical
  // form mobile already expects. Avoids the failure mode where an
  // unusual PGN header silently dropped end-game rendering.
  final normalised = result
      .replaceAll(_kWhitespaceRunPattern, '')
      .replaceAll('½', '1/2');
  if (normalised.isEmpty || normalised == '*') return null;
  final board = position.board;
  final whiteKing = board.kingOf(Side.white);
  final blackKing = board.kingOf(Side.black);
  if (whiteKing == null || blackKing == null) return null;

  // Canonical drawn states + a few common variants.
  final isDraw =
      normalised == '1/2-1/2' ||
      normalised == '0.5-0.5' ||
      normalised == '1.0-1.0';
  final whiteWon =
      normalised == '1-0' || normalised == '1.0-0.0' || normalised == '1-0.0';
  final blackWon =
      normalised == '0-1' || normalised == '0.0-1.0' || normalised == '0.0-1';

  if (isDraw) {
    return _GameEndingData(
      squareHighlights: <Square, cg.SquareHighlight>{
        whiteKing: const cg.SquareHighlight(
          details: cg.HighlightDetails(solidColor: Color(0xCCADE1CD)),
        ),
        blackKing: const cg.SquareHighlight(
          details: cg.HighlightDetails(solidColor: Color(0xCCADE1CD)),
        ),
      },
      loserKingSquare: null,
      isDraw: true,
    );
  }
  if (whiteWon) {
    return _GameEndingData(
      squareHighlights: <Square, cg.SquareHighlight>{
        blackKing: const cg.SquareHighlight(
          details: cg.HighlightDetails(solidColor: Color(0xCCF53236)),
        ),
      },
      loserKingSquare: blackKing,
      isDraw: false,
    );
  }
  if (blackWon) {
    return _GameEndingData(
      squareHighlights: <Square, cg.SquareHighlight>{
        whiteKing: const cg.SquareHighlight(
          details: cg.HighlightDetails(solidColor: Color(0xCCF53236)),
        ),
      },
      loserKingSquare: whiteKing,
      isDraw: false,
    );
  }
  return null;
}

/// SVG / Unicode glyph badge anchored to a board square. Mirrors mobile's
/// `_buildBoardBadge`: positioned at the top-right of the destination
/// square, scales in with a short ease-out-back so a freshly landed move
/// "pops" its annotation.
class _BoardBadge extends StatelessWidget {
  const _BoardBadge({
    super.key,
    required this.boardSize,
    required this.square,
    required this.flipped,
    required this.color,
    required this.child,
    this.sizeFactor = 0.42,
    this.selfContainedChild = false,
  });

  final double boardSize;
  final Square square;
  final bool flipped;
  final Color color;
  final Widget child;
  final double sizeFactor;

  /// True when [child] already paints its own filled disc edge-to-edge
  /// (classification badge SVGs). Those must not get a second coloured circle.
  final bool selfContainedChild;

  @override
  Widget build(BuildContext context) {
    final squareSize = boardSize / 8;
    final effectiveFile = flipped ? 7 - square.file : square.file;
    final effectiveRank = flipped ? square.rank : 7 - square.rank;
    final left = effectiveFile * squareSize;
    final top = effectiveRank * squareSize;
    final badgeSize = squareSize * sizeFactor;
    final badgeLeft = (left + squareSize - badgeSize / 2).clamp(
      0.0,
      boardSize - badgeSize,
    );
    final badgeTop = (top - badgeSize / 2 + squareSize * 0.04).clamp(
      0.0,
      boardSize - badgeSize,
    );

    return Positioned(
      left: badgeLeft,
      top: badgeTop,
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.6, end: 1.0),
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutBack,
          builder: (context, scale, c) => MotionScale(scale: scale, child: c),
          child: Container(
            width: badgeSize,
            height: badgeSize,
            decoration: BoxDecoration(
              color: selfContainedChild ? Colors.transparent : color,
              shape: BoxShape.circle,
              boxShadow: const [
                BoxShadow(
                  color: Color(0x73000000),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
              border: Border.all(color: const Color(0x2EFFFFFF), width: 0.5),
            ),
            padding:
                selfContainedChild
                    ? EdgeInsets.zero
                    : EdgeInsets.all(badgeSize * 0.16),
            child: RepaintBoundary(child: child),
          ),
        ),
      ),
    );
  }
}

/// Falling-king overlay rendered on top of the chessboard at the loser's
/// king square. Uses motor's bouncy spring to rotate the piece -45° on
/// mount, mirroring the mobile end-of-game effect. The opaque background
/// hides the chessground-rendered king underneath so we don't see two
/// overlapping sprites mid-animation.
class _FallenKingOverlay extends StatefulWidget {
  const _FallenKingOverlay({
    required this.left,
    required this.top,
    required this.squareSize,
    required this.pieceImage,
    required this.squareColor,
  });

  final double left;
  final double top;
  final double squareSize;
  final ImageProvider pieceImage;
  final Color squareColor;

  @override
  State<_FallenKingOverlay> createState() => _FallenKingOverlayState();
}

class _FallenKingOverlayState extends State<_FallenKingOverlay> {
  bool _animate = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _animate = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: widget.left,
      top: widget.top,
      child: IgnorePointer(
        child: SizedBox(
          width: widget.squareSize,
          height: widget.squareSize,
          child: Stack(
            children: [
              ColoredBox(
                color: widget.squareColor,
                child: const SizedBox.expand(),
              ),
              Center(
                child: SingleMotionBuilder(
                  motion: const CupertinoMotion.bouncy(),
                  value: _animate ? -math.pi / 4 : 0.0,
                  builder:
                      (context, rotation, child) => Transform.rotate(
                        angle: rotation,
                        alignment: Alignment.center,
                        child: child,
                      ),
                  child: Image(
                    image: ResizeImage.resizeIfNeeded(
                      (widget.squareSize *
                              MediaQuery.devicePixelRatioOf(context))
                          .round(),
                      (widget.squareSize *
                              MediaQuery.devicePixelRatioOf(context))
                          .round(),
                      widget.pieceImage,
                    ),
                    width: widget.squareSize,
                    height: widget.squareSize,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tiny dove-icon badge that pops into the top-right of a king's square
/// when the game ends in a draw. Two copies are placed (one per king)
/// with a slight delay between them for a stagger effect.
class _AnimatedPeaceIcon extends StatefulWidget {
  const _AnimatedPeaceIcon({
    required this.square,
    required this.boardSize,
    required this.flipped,
    required this.delayMs,
  });

  final Square square;
  final double boardSize;
  final bool flipped;
  final int delayMs;

  @override
  State<_AnimatedPeaceIcon> createState() => _AnimatedPeaceIconState();
}

class _AnimatedPeaceIconState extends State<_AnimatedPeaceIcon> {
  bool _animate = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(Duration(milliseconds: widget.delayMs), () {
      if (mounted) setState(() => _animate = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final squareSize = widget.boardSize / 8;
    final effectiveFile =
        widget.flipped ? 7 - widget.square.file : widget.square.file;
    final effectiveRank =
        widget.flipped ? widget.square.rank : 7 - widget.square.rank;
    final containerSize = squareSize * 0.28;
    return Positioned(
      left: effectiveFile * squareSize + squareSize - containerSize - 1,
      top: effectiveRank * squareSize + 1,
      child: IgnorePointer(
        child: SingleMotionBuilder(
          motion: const CupertinoMotion.bouncy(),
          value: _animate ? 1.0 : 0.0,
          builder:
              (context, scale, child) => MotionScale(
                scale: scale,
                alignment: Alignment.topRight,
                child: child,
              ),
          child: Container(
            width: containerSize,
            height: containerSize,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0x33000000), width: 0.75),
            ),
            child: Center(
              child: Text(
                '🕊️',
                style: TextStyle(
                  fontSize: containerSize * 0.6,
                  foreground: _kBlackDovePaint,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final Paint _kBlackDovePaint =
    Paint()
      ..colorFilter = const ColorFilter.mode(Colors.black, BlendMode.srcIn);

String _fenPositionKey(String fen) {
  final parts = fen.trim().split(_kWhitespaceRunPattern);
  if (parts.length < 4) return fen.trim();
  return parts.take(4).join(' ');
}

String? _nullableFenPositionKey(String? fen) {
  final trimmed = fen?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  return _fenPositionKey(trimmed);
}

({Position position, Move move})? _previewExplorerMove(
  Position position,
  String? uci,
) {
  final trimmed = uci?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  try {
    final move = Move.parse(trimmed);
    if (move == null || !position.isLegal(move)) return null;
    return (position: position.play(move), move: move);
  } catch (_) {
    return null;
  }
}

typedef _ExplorerLineFrame = ({Position position, Move move, String san});

typedef _BoardPreviewView =
    ({
      _ExplorerLineFrame? linePreview,
      Position position,
      Move? lastMove,
      ActiveBoardEvalTarget evalTarget,
    });

/// Replays a previewed line lazily and keeps every frame it reached, so a
/// preview start costs one ply and each autoplay step one more, instead of a
/// replay from the first move on every step.
class _ExplorerLineFrames {
  _ExplorerLineFrames(this._cursor, this.ucis);

  final List<String> ucis;
  Position _cursor;
  bool _blocked = false;
  final List<_ExplorerLineFrame> _frames = <_ExplorerLineFrame>[];

  /// The frame shown at [step], or null when the line is empty or reaches an
  /// illegal move at or before [step].
  _ExplorerLineFrame? at(int step) {
    if (ucis.isEmpty || step < 0) return null;
    final upTo = step.clamp(0, ucis.length - 1).toInt();
    while (_frames.length <= upTo && !_blocked) {
      final move = Move.parse(ucis[_frames.length].trim());
      if (move == null || !_cursor.isLegal(move)) {
        _blocked = true;
        break;
      }
      final made = _cursor.makeSan(move);
      _cursor = made.$1;
      _frames.add((position: _cursor, move: move, san: made.$2));
    }
    return upTo < _frames.length ? _frames[upTo] : null;
  }
}

String _boardRenderKey({
  required String? activeTabId,
  required String? activeGameId,
  required BoardTabGameArgs? boardArgs,
  required PgnImport? latestPgnImport,
  required String? lastAppliedGameId,
  required String? lastAppliedPgn,
}) {
  final scope = _boardRenderScope(
    activeTabId: activeTabId,
    activeGameId: activeGameId,
    boardArgs: boardArgs,
    latestPgnImport: latestPgnImport,
  );
  final hydrationState = _boardHydrationState(
    activeGameId: activeGameId,
    boardArgs: boardArgs,
    latestPgnImport: latestPgnImport,
    lastAppliedGameId: lastAppliedGameId,
    lastAppliedPgn: lastAppliedPgn,
  );
  return '$scope:$hydrationState';
}

String _boardRenderScope({
  required String? activeTabId,
  required String? activeGameId,
  required BoardTabGameArgs? boardArgs,
  required PgnImport? latestPgnImport,
}) {
  final tabId = _nonBlank(activeTabId) ?? 'board-default';
  final args = boardArgs;
  if (args != null) {
    final gameScope =
        _nonBlank(args.gameId) ??
        _nonBlank(args.gameListSelectedId) ??
        _nonBlank(args.sourceGame?.gameId) ??
        _nonBlank(args.label) ??
        'pgn:${args.pgn.trim().hashCode}';
    final initialFenScope =
        _nullableFenPositionKey(args.initialFen) ??
        (args.gameId == null ? _nullableFenPositionKey(args.fenSeed) : null) ??
        '';
    return 'tab:$tabId:$gameScope:$initialFenScope';
  }

  final import = latestPgnImport;
  if (import != null && import.pgn.trim().isNotEmpty) {
    final importScope =
        _nonBlank(import.gameId) ??
        _nonBlank(import.path) ??
        'pgn:${import.pgn.trim().hashCode}';
    return 'import:$tabId:$importScope';
  }

  return 'scratch:$tabId:${_nonBlank(activeGameId) ?? ''}';
}

String _boardHydrationState({
  required String? activeGameId,
  required BoardTabGameArgs? boardArgs,
  required PgnImport? latestPgnImport,
  required String? lastAppliedGameId,
  required String? lastAppliedPgn,
}) {
  final args = boardArgs;
  final argsGameId = _nonBlank(args?.gameId);
  if (argsGameId != null) {
    return lastAppliedGameId == argsGameId && _nonBlank(lastAppliedPgn) != null
        ? 'loaded'
        : _pendingHydrationKey(lastAppliedGameId, lastAppliedPgn);
  }

  final argsPgn = args?.pgn.trim();
  if (argsPgn != null && argsPgn.isNotEmpty) {
    return lastAppliedPgn?.trim() == argsPgn
        ? 'loaded'
        : _pendingHydrationKey(null, lastAppliedPgn);
  }

  final import = latestPgnImport;
  final importGameId = _nonBlank(import?.gameId);
  if (importGameId != null || _nonBlank(activeGameId) != null) {
    final gameId = importGameId ?? _nonBlank(activeGameId)!;
    return lastAppliedGameId == gameId && _nonBlank(lastAppliedPgn) != null
        ? 'loaded'
        : _pendingHydrationKey(lastAppliedGameId, lastAppliedPgn);
  }

  final importPgn = import?.pgn.trim();
  if (importPgn != null && importPgn.isNotEmpty) {
    return lastAppliedPgn?.trim() == importPgn
        ? 'loaded'
        : _pendingHydrationKey(null, lastAppliedPgn);
  }

  return 'static';
}

String _pendingHydrationKey(String? lastAppliedGameId, String? lastAppliedPgn) {
  final appliedGame = _nonBlank(lastAppliedGameId) ?? 'none';
  final appliedPgn = _nonBlank(lastAppliedPgn);
  return appliedPgn == null
      ? 'pending:$appliedGame:empty'
      : 'pending:$appliedGame:${appliedPgn.hashCode}';
}

String? _nonBlank(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

ChessMovePointer? _pointerForInitialFen(ChessGame game, String? initialFen) {
  final key = _nullableFenPositionKey(initialFen);
  if (key == null) return null;
  final exact = _pointerForPositionKey(game, key);
  if (exact != null || key.endsWith(' -')) return exact;

  // A shared FEN can record a double pawn push even when nobody can take
  // en passant. The replay stores only legal captures. Let the chess rules
  // decide whether the square matters, without changing the search URL.
  try {
    final position = Chess.fromSetup(
      Setup.parseFen('$key 0 1'),
      ignoreImpossibleCheck: true,
    );
    final replayKey = _fenPositionKey(position.fen);
    if (replayKey.endsWith(' -')) {
      return _pointerForPositionKey(game, replayKey);
    }
  } on Exception {
    // An unrecognized setup still has its original exact-match behavior.
  }
  return null;
}

ChessMovePointer? _pointerForPositionKey(ChessGame game, String targetKey) {
  if (_fenPositionKey(game.startingFen) == targetKey) return const <int>[];

  for (var i = 0; i < game.mainline.length; i++) {
    if (_fenPositionKey(game.mainline[i].fen) == targetKey) return <int>[i];
  }
  // Not on the game's moves: a line played from them (a finished Play game
  // opened on its analysis board lands where the reader was).
  return _pointerForFenInVariations(game.mainline, const <int>[], targetKey);
}

ChessMovePointer? _pointerForFenInVariations(
  ChessLine line,
  ChessMovePointer prefix,
  String targetKey,
) {
  for (var i = 0; i < line.length; i++) {
    final variations = line[i].variations;
    if (variations == null) continue;
    for (var v = 0; v < variations.length; v++) {
      final variation = variations[v];
      for (var j = 0; j < variation.length; j++) {
        if (_fenPositionKey(variation[j].fen) == targetKey) {
          return <int>[...prefix, i, v, j];
        }
      }
      final nested = _pointerForFenInVariations(variation, <int>[
        ...prefix,
        i,
        v,
      ], targetKey);
      if (nested != null) return nested;
    }
  }
  return null;
}

@visibleForTesting
ChessMovePointer? boardPointerForInitialFenForTesting(
  ChessGame game,
  String? initialFen,
) => _pointerForInitialFen(game, initialFen);

/// Best-effort parse of the live clock string into seconds for inheriting
/// onto a "Play from here" session. Accepts `h:mm:ss`, `m:ss`, or seconds.
int? _baseSecondsFromClock(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final cleaned = raw.replaceAll(RegExp(r'[^0-9:]'), '');
  if (cleaned.isEmpty) return null;
  final parts = cleaned.split(':');
  try {
    if (parts.length == 1) return int.parse(parts.first);
    if (parts.length == 2) {
      return int.parse(parts[0]) * 60 + int.parse(parts[1]);
    }
    if (parts.length == 3) {
      return int.parse(parts[0]) * 3600 +
          int.parse(parts[1]) * 60 +
          int.parse(parts[2]);
    }
  } catch (_) {
    return null;
  }
  return null;
}

/// Extract Fischer increment from the PGN `TimeControl` header (e.g.
/// `300+5` → 5, `40/7200:1800+30` → 30). Returns null if no `+` segment.
int? _incrementFromHeaders(Map<String, String> headers) {
  final tc = headers['TimeControl'];
  if (tc == null || tc.isEmpty) return null;
  final idx = tc.lastIndexOf('+');
  if (idx == -1 || idx == tc.length - 1) return null;
  final inc = int.tryParse(tc.substring(idx + 1));
  return inc;
}
