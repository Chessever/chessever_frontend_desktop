import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/auth/web_account.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:chessever/desktop/widgets/cut_item_fade.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/utils/text_line_metrics.dart';
import 'package:chessever/desktop/state/engine_formatted_display.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';

import 'package:chessever/desktop/services/engine/pv_san_formatter.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, visibleForTesting, listEquals;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/services/desktop_subscription_stub.dart'
    show DesktopSubscriptionNotifier;
import 'package:chessever/desktop/services/engine/game_analysis_report.dart';
import 'package:chessever/desktop/services/engine/game_report_request_coordinator.dart';
import 'package:chessever/desktop/services/engine/game_report_book_lookup.dart';
import 'package:chessever/desktop/services/engine/game_report_preview.dart';
import 'package:chessever/desktop/services/engine/server_game_report.dart';
import 'package:chessever/desktop/state/board_analysis_preferences.dart';
import 'package:chessever/desktop/state/board_eval.dart';
import 'package:chessever/desktop/services/toby/toby_label.dart'
    show kTobyAttribution, kTobyFeatureLabel;
import 'package:chessever/desktop/services/toby/toby_performance.dart';
import 'package:chessever/desktop/services/toby/toby_prediction.dart'
    show tobyReadsVariant;
import 'package:chessever/screens/chessboard/game_review/classification_style.dart';
import 'package:chessever/screens/chessboard/game_review/evaluation_graph_markers.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_header_icon_button.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/move_classification_icon.dart';
import 'package:chessever/desktop/widgets/engine_settings_popover.dart';
import 'package:chessever/desktop/widgets/move_hover_preview.dart';
import 'package:chessever/desktop/widgets/resizable_split_view.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/desktop/widgets/toby/what_toby_thinks.dart'
    show TobyHeaderLabel, TobyLeadHosted, TobyViewTabs, WhatTobyThinks;
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/auth/auth_upgrade_sheet.dart';
import 'package:chessever/desktop/services/engine/stockfish_version.dart';

import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

final RegExp _kEngineRawUciPattern = RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$');

@visibleForTesting
const String desktopEngineReportSplitStorageKey =
    'board_pane.engine.live_report.v1';

@visibleForTesting
const double desktopEngineReportGutterThickness = 10;

/// The coordinator over the signed-in account, its access and its stored
/// reports. Everything is read lazily, on a request.
GameReportRequestCoordinator gameReportRequestCoordinatorFor(WidgetRef ref) =>
    GameReportRequestCoordinator(
      accountId: () => Supabase.instance.client.auth.currentUser?.id,
      isPremium: () => ref.read(webToolAccessProvider) == DesktopAccess.allowed,
      accountEpoch: () => ref.read(desktopAccountIdentityProvider),
      entitlementKnown: () {
        final value = ref.read(webToolAccessProvider);
        return value == DesktopAccess.allowed ||
            value == DesktopAccess.premiumRequired;
      },
    );

/// Whether a report the reader asked for ended with nothing to show: neither
/// loading, nor explained by a message, nor a run with a state of its own.
@visibleForTesting
bool reportWentUnanswered({
  required bool asked,
  required bool loading,
  required bool explained,
  required GameReportStatus status,
}) => asked && !loading && !explained && status == GameReportStatus.idle;

/// Whether a request that just ended is followed by another: asked for again
/// meanwhile, or signed in for. An [answered] one still belongs to the game on
/// screen and is final, except when "Try Again" cancelled it to start over.
@visibleForTesting
bool reportRunsAgain({
  required bool answered,
  required bool askedAgain,
  required bool restarting,
  required bool signedInForIt,
}) => answered ? restarting && askedAgain : askedAgain || signedInForIt;

/// Live engine evaluation panel for the active board position.
///
/// Reads from `boardEvalProvider` — the same shared Stockfish source the
/// evaluation bar is bound to — so both stay perfectly in sync without
/// running a second engine subprocess. Renders every principal variation
/// (up to the user's configured `multiPV`) so desktop users can compare
/// alternatives the way desktop database and web analysis boards analysis boards do.
///
/// Each PV row is interactive:
///  - Click → plays the line's first move on the active board
///  - Right-click → context menu (play / copy SAN / copy first / copy UCI)
class EnginePanel extends ConsumerStatefulWidget {
  const EnginePanel({
    super.key,
    required this.fen,
    required this.sideToMove,
    this.onPlayUci,
    this.pvPlayOwner,
    this.game,
    this.headers = const <String, String>{},
    this.activePly = 0,
    this.onJumpToPly,
    this.onReportRunningChanged,
    this.onReportChanged,
    this.reportStateSink,
    this.reportResetRevision = 0,
    this.reportRevealRevision = 0,
    this.reportVisible = false,
    this.reportLooking = false,
    this.onReportAccountChanged,
    this.onReportUnanswered,
    this.isForegroundTab = true,
    this.autoAnalysisAllowed = true,
    this.reportSourceAccessible = true,
    this.reportDatabaseGameId,
    this.reportController,
    this.reportCoordinator,
    this.pvSanFormatter,
    this.onPictureInPicture,
    this.pictureInPictureSelected = false,
    this.headerTrailing,
    this.toby,
    this.tobyFacts,
    this.tobyHeaderLabel,
    this.tobyTabSelected = false,
    this.unifiedAnalysis = false,
    this.tobyArrowsOnly,
    this.showSettings = true,
    this.phoneLayout = false,
  });

  final String fen;

  /// `'w'` or `'b'`. Unused now that the singleton normalizes evaluations to
  /// white-perspective; kept on the API to avoid touching every call site.
  final String sideToMove;

  /// Caller-supplied move dispatcher. When non-null, PV rows become
  /// clickable and play their first UCI through this callback. The Board
  /// pane wires it to the same `playUci` it uses for opening-explorer
  /// taps so both surfaces share the legality + onMove path.
  final void Function(String uci)? onPlayUci;

  /// Stable Board/tab/game identity; callback closures may change on rebuild.
  final Object? pvPlayOwner;

  /// Loaded game snapshot used only by the session-scoped Report tab.
  final ChessGame? game;
  final Map<String, String> headers;
  final int activePly;
  final ValueChanged<int>? onJumpToPly;
  final ValueChanged<bool>? onReportRunningChanged;
  final ValueChanged<GameAnalysisReport?>? onReportChanged;

  /// Receives the report run's state, progress included, for a control
  /// outside the panel: the phone game's Report button under the notation.
  /// Only what this panel would show is published (idle without access).
  final ValueNotifier<GameReportState>? reportStateSink;

  /// Increment to cancel and discard the current report without changing the
  /// game fingerprint. A later explicit request restores it from the cache.
  final int reportResetRevision;

  /// Incremented by the Show Report command. A new value while [reportVisible]
  /// is true represents an explicit user admission request.
  final int reportRevealRevision;

  /// Whether the session-scoped game-analysis report is currently shown.
  /// Fully independent of the engine on/off state — closing the engine lines
  /// never removes the report, and vice versa. The toggle itself lives beside
  /// the explorer button in the notation panel's segment bar.
  final bool reportVisible;

  /// The report's space is open, but the reader only moved to this game: its
  /// owner is still looking for an existing report, and nothing is requested.
  final bool reportLooking;

  /// Another account took over while the report was open. The owner looks up
  /// again what may be shown; nothing is requested here.
  final VoidCallback? onReportAccountChanged;

  /// The reader asked, and the request ended with neither a report nor a
  /// message to show (sign-in refused, tab left). The owner closes the
  /// report's space, so only the Report button is left.
  final VoidCallback? onReportUnanswered;

  /// Only the foreground board tab may own the live Stockfish search. Board
  /// tabs stay mounted in the desktop tab stack, so this prevents hidden tabs
  /// from occupying the single engine queue.
  final bool isForegroundTab;

  /// Kept for call-site compatibility only. Automatic report generation was
  /// removed: every new report admission starts from an explicit Show Report,
  /// Analyze or Retry. This flag starts nothing.
  final bool autoAnalysisAllowed;

  /// Whether the loaded game's source lets this account create a report.
  /// Provenance gating supplies false; the request is then refused before any
  /// claim or engine work.
  final bool reportSourceAccessible;

  /// Supabase `games.id` of the database game [game] was opened from, or null
  /// when it was not opened from one (a local file, a saved analysis, a
  /// Gamebase row, a scratch board). A server report sends it so the service
  /// can store the finished report on that game for every other viewer.
  final String? reportDatabaseGameId;

  /// Toggles the current game in the compact always-on-top board window.
  /// It remains available after that game finishes while the same PiP is
  /// visible, so the selected action can still turn PiP off.
  final VoidCallback? onPictureInPicture;
  final bool pictureInPictureSelected;

  /// Optional action clustered with the engine gear (board more-actions).
  final Widget? headerTrailing;

  /// The "Toby Predicts" view. With it, the engine's name in the header
  /// becomes two tabs ([TobyViewTabs]), "Stockfish" and "Toby Predicts";
  /// without it (picture in picture, other hosts) the header is unchanged.
  /// Built outside this panel's engine-tick builder, so a Stockfish update
  /// never rebuilds it.
  final Widget? toby;

  /// The game facts the board's own Toby reading takes from its source game
  /// (ratings and speed category). The Game Report's Toby rating sends the
  /// same; without them it reads the PGN headers alone.
  final TobyGameFacts? tobyFacts;

  /// "Toby Predicts" for the header of the split ([dualAnalysisMinWidth]
  /// and wider, Stockfish and Toby side by side): a [TobyHeaderLabel] built
  /// from the same target and controller as [toby], so its card's what-if
  /// inputs read Toby's one request. Null draws the name as plain text.
  final Widget? tobyHeaderLabel;

  /// Whether the reader chose the Toby Predicts tab. Its view then takes
  /// the list area in place of Stockfish's lines, with
  /// the engine on or off, and the live-engine half of the split when the
  /// report is open. The engine keeps analysing: its score stays in the
  /// header.
  final bool tobyTabSelected;
  final bool unifiedAnalysis;
  final Widget? tobyArrowsOnly;

  /// Whether the header carries the engine & board settings gear. Play
  /// keeps its own choices (its Live help section) and hides it.
  final bool showSettings;

  /// Phone controls live below the board. Reports occupy the analysis
  /// panel on their own, without a desktop splitter or a second header.
  final bool phoneLayout;

  static const double dualAnalysisMinWidth = 480;

  /// Test seam for driving report lifecycle transitions without spawning a
  /// real Stockfish process. The controller must remain stable for this
  /// widget's lifetime and is owned by the caller when supplied.
  @visibleForTesting
  final GameAnalysisReportController? reportController;

  /// Test seam for the admission-first request path.
  @visibleForTesting
  final GameReportRequestCoordinator? reportCoordinator;

  /// Controlled asynchronous SAN conversion for production-path regressions.
  @visibleForTesting
  final Future<List<String>> Function(Map<String, String>)? pvSanFormatter;

  /// The least width at which the header holds its controls and Toby's
  /// tabs, whole, at [kEngineHeaderTabsMinScale] of their size or more.
  /// [trailing] and [pictureInPicture] say whether the host adds the
  /// more-actions button ([headerTrailing]) and the picture-in-picture
  /// control ([onPictureInPicture]). The board's right rail keeps at least
  /// this width, so the labels never shrink past that floor.
  static double headerMinWidth(
    BuildContext context, {
    required bool trailing,
    required bool pictureInPicture,
  }) =>
      _kHeaderPadding.horizontal +
      (trailing ? _kHeaderControl + _kHeaderTrailingGap : 0) +
      _kHeaderControl +
      _kHeaderNameGap -
      TobyViewTabs.labelInset +
      TobyViewTabs.widthOf(context, compact: true) * kEngineHeaderTabsMinScale +
      _kHeaderPowerGap +
      _kHeaderControl +
      _kHeaderEndGap +
      (pictureInPicture ? _kHeaderControl + _kHeaderEndGap : 0);

  /// The least height at which the pane still reads: its header closed up,
  /// one whole line, and on the Toby Predicts tab Toby's attribution
  /// under it. The board's right rail keeps at least this for the pane
  /// whenever it can, before the notation under it.
  static double leastHeight(BuildContext context) =>
      _kCompactHeaderPadding.vertical +
      math.max(_kHeaderControl, _EngineScoreDepthReadout.lineHeight(context)) +
      WhatTobyThinks.leastHeight(context);

  /// The height the board's right rail gives this pane, [width] wide,
  /// whenever the notation under it can spare it; null for none.
  ///
  /// On the Toby Predicts tab: the header, Toby's reading line, three
  /// whole rows and the attribution ([WhatTobyThinks.comfortableHeight]),
  /// with the game report's least share under them while the report is
  /// open. On the Stockfish tab: none, the rail's split alone decides.
  /// A wide unified pane may show the split instead, where the header
  /// carries Toby's name and the view has no reading line: whether the
  /// engine is on is not known here, so this keeps the reading line and
  /// errs a line tall rather than cut the third row.
  /// It changes with the tab, never with the position, so moving through a
  /// game never resizes the rail. The rail applies it once, as the tab is
  /// chosen ([SplitChild.comfortableOnArrival]); the reader's drags and the
  /// window's size decide after that.
  double? railComfortableHeight(BuildContext context, {required double width}) {
    if (toby == null || !tobyTabSelected) return null;
    return _kHeaderPadding.vertical +
        math.max(
          _kHeaderControl,
          _EngineScoreDepthReadout.lineHeight(context),
        ) +
        WhatTobyThinks.comfortableHeight(
          context,
          width: width,
          compactPredictions: unifiedAnalysis,
        ) +
        (reportVisible
            ? desktopEngineReportGutterThickness + _kReportMinHeight
            : 0);
  }

  /// A fresh Board rail starts tall enough for three compact engine rows.
  /// This seeds the split's initial weights only, never a saved height.
  /// Wide enough for the split, Toby's half (the left one) is counted
  /// without its reading line: the header carries its name, so its rows
  /// start level with Stockfish's.
  double? railInitialAnalysisHeight(
    BuildContext context, {
    required double width,
  }) {
    if (!unifiedAnalysis || reportVisible) return null;
    final rowHeight =
        14 +
        math.max(
          16.0,
          desktopTextLineSize(
            context,
            '1…Nf6',
            _PvTokensLine._style(context),
          ).height,
        );
    final stockfishHeight = 3 * rowHeight + 2 * _kLineGap + 12;
    final tobyHeight =
        toby != null && width >= dualAnalysisMinWidth
            ? WhatTobyThinks.comfortableHeight(
              context,
              width: width / 2,
              compactPredictions: true,
              leadHosted: true,
            )
            : 0.0;
    return _kHeaderPadding.vertical +
        math.max(
          _kHeaderControl,
          _EngineScoreDepthReadout.lineHeight(context),
        ) +
        math.max(stockfishHeight, tobyHeight);
  }

  @override
  ConsumerState<EnginePanel> createState() => _EnginePanelState();
}

/// The least share of their size Toby's tabs are drawn at in the engine
/// header, wherever the pane is at least [EnginePanel.headerMinWidth] wide.
const double kEngineHeaderTabsMinScale = 0.9;

/// The header's padding, its 28 px controls, and the gaps between them.
const EdgeInsets _kHeaderPadding = EdgeInsets.fromLTRB(16, 12, 8, 12);
const double _kHeaderControl = 28;
const double _kHeaderTrailingGap = 4;
const double _kHeaderNameGap = 8;
const double _kHeaderPowerGap = 6;
const double _kHeaderEndGap = 4;

/// Where an engine line's text starts in its pane: the list's 16 px inset,
/// the row's 1 px border and its 8 px padding. The split puts "Stockfish"
/// over it.
const double _kLineTextInset = 16 + 1 + 8;

/// A pane shorter than the right rail's least engine pane (120 px, which
/// only a rail too short for every pane's minimum hands out) closes its
/// header up, so the lines keep room for one whole line.
const double _kCompactHeaderBelow = 119;
// Recover height below the controls without changing their top edge.
const EdgeInsets _kCompactHeaderPadding = EdgeInsets.fromLTRB(16, 12, 8, 0);

/// The least heights of the list area and the game report while both are
/// open, one over the other.
const double _kReportListMinHeight = 80;
const double _kReportMinHeight = 140;

class _EnginePanelState extends ConsumerState<EnginePanel> {
  late final GameAnalysisReportController _reportController;
  late final bool _ownsReportController;
  late final _display = EngineFormattedDisplay(
    formatSan:
        (input) =>
            widget.pvSanFormatter?.call(input) ??
            formatEnginePvSanForDisplay(input),
    // One worker per reading. An injected per-line formatter keeps its
    // per-line calls.
    formatSanLines: (fen, lines) {
      // Phone swipes share the UI thread with the browser's SAN work.
      // Use the yielding formatter for this layout even on a native host.
      final injected =
          widget.pvSanFormatter ??
          (widget.phoneLayout ? formatEnginePvSanCooperatively : null);
      if (injected != null) {
        return Future.wait([
          for (final moves in lines) injected({'fen': fen, 'moves': moves}),
        ]);
      }
      return formatEnginePvSanLinesForDisplay(fen, lines);
    },
  );
  int _targetGeneration = 0;
  bool _lastReportedRunning = false;
  GameAnalysisReport? _lastPublishedReport;
  String? _gameFingerprint;
  late final GameReportRequestCoordinator _reportCoordinator;

  /// The rough curve on screen while the report is prepared.
  final _preview = GameReportPreviewController();

  /// A slow report was asked for again and its first run is still unwinding.
  bool _restarting = false;

  /// Why the last explicit request produced no report, until the game changes
  /// or the next request starts.
  GameReportRequestResult? _requestNotice;
  bool _requesting = false;
  bool _pendingAnalyze = false;
  bool _retryScheduled = false;
  bool Function()? _reportOwnerIsCurrent;

  /// The Toby rating query of the report on screen, rebuilt only when the
  /// report, the game, its rating and source headers or the account change.
  TobyPerformanceQuery? _tobyQuery;
  Object? _tobyQueryInputs;

  @override
  void initState() {
    super.initState();
    _ownsReportController = widget.reportController == null;
    _reportController =
        widget.reportController ??
        GameAnalysisReportController(
          bookLookup: gamebaseBookLookup(ref.read(gamebaseRepositoryProvider)),
          // Analysis runs on the server when it can. The service runs a
          // checksummed copy of this app's own classifier on the same engine,
          // so the report is unchanged — it just does not cost the user minutes
          // of CPU. The local passes stay as the fallback.
          remoteRunner: serverGameReportRunner(
            databaseGameId: () => widget.reportDatabaseGameId,
          ),
        );
    _reportController.addListener(_onReport);
    _publishReportState();
    // Both closures are read lazily, on an explicit request only, so building
    // the panel never touches Supabase.
    _reportCoordinator =
        widget.reportCoordinator ?? gameReportRequestCoordinatorFor(ref);
    _gameFingerprint = _fingerprint(widget.game);
    if (_reportAsked(widget) && widget.reportRevealRevision > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_analyze());
      });
    }
  }

  @override
  void didUpdateWidget(covariant EnginePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isForegroundTab &&
        !widget.isForegroundTab &&
        _reportController.state.isRunning) {
      unawaited(_reportController.cancel());
    }
    if (_reportAsked(oldWidget) != _reportAsked(widget)) {
      _reportAsked(widget) ? _startPreview() : _preview.stop();
    }
    final nextFingerprint = _fingerprint(widget.game);
    if (oldWidget.game?.gameId != widget.game?.gameId) _display.clear();
    if (oldWidget.fen != widget.fen ||
        oldWidget.isForegroundTab != widget.isForegroundTab ||
        oldWidget.game?.gameId != widget.game?.gameId ||
        oldWidget.pvPlayOwner != widget.pvPlayOwner ||
        _gameFingerprint != nextFingerprint) {
      _targetGeneration++;
    }
    if (oldWidget.reportResetRevision != widget.reportResetRevision ||
        _gameFingerprint != nextFingerprint) {
      _gameFingerprint = nextFingerprint;
      _requestNotice = null;
      _reportController.invalidate();
    }
    if (!identical(oldWidget.reportStateSink, widget.reportStateSink)) {
      _publishReportState();
    }
    // Asked for now, or asked for before access to reports was known.
    if (_reportAsked(widget) &&
        (oldWidget.reportRevealRevision != widget.reportRevealRevision ||
            (!_reportAsked(oldWidget) &&
                _requestNotice == null &&
                _reportController.state.status == GameReportStatus.idle))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_analyze());
      });
    }
  }

  static bool _reportAsked(EnginePanel panel) =>
      panel.reportVisible && !panel.reportLooking;

  String? _fingerprint(ChessGame? game) =>
      game == null ? null : gameReportFingerprint(game);

  /// The footer belongs to one board activation. A callback queued by
  /// the previous game must never update it after a swap or disposal.
  void _publishReportState() {
    final sink = widget.reportStateSink;
    if (sink == null) return;
    void publish() {
      if (!mounted || !identical(sink, widget.reportStateSink)) return;
      final allowed =
          !kIsWeb || ref.read(webToolAccessProvider) == DesktopAccess.allowed;
      final current = _reportOwnerIsCurrent?.call() ?? true;
      sink.value =
          allowed && current
              ? _reportController.state
              : const GameReportState();
    }

    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => publish());
    } else {
      publish();
    }
  }

  /// Draws the preview for the report this account has just been admitted to.
  /// Premium only: a free account's one report is spent on delivery, so a
  /// curve before that, for any game, would be new to it.
  void _startPreview() {
    final game = widget.game;
    if (game == null ||
        !_reportAsked(widget) ||
        !_reportController.state.isRunning ||
        ref.read(webToolAccessProvider) != DesktopAccess.allowed) {
      return;
    }
    unawaited(_preview.start(game));
  }

  void _onReport() {
    if (!mounted) return;
    _publishReportState();
    final reportState = _reportController.state;
    final running = reportState.isRunning;
    final runningChanged = running != _lastReportedRunning;
    switch (reportState.status) {
      case GameReportStatus.running:
        if (runningChanged) {
          _restarting = false;
          _startPreview();
        }
      case GameReportStatus.completed || GameReportStatus.failed:
        _preview.stop();
      case GameReportStatus.cancelled:
        if (!_restarting) _preview.clear();
      case GameReportStatus.idle:
        _restarting = false;
        _preview.clear();
    }
    if (runningChanged) {
      if (!running && reportState.status == GameReportStatus.completed) {
        WebEvent.gameReportGenerate.track(WebPlacement.board);
      }
      _lastReportedRunning = running;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _lastReportedRunning != running) return;
        widget.onReportRunningChanged?.call(running);
      });
    }
    final report =
        !kIsWeb || ref.read(webToolAccessProvider) == DesktopAccess.allowed
            ? reportState.report
            : null;
    final reportChanged =
        !_requesting &&
        (_reportOwnerIsCurrent?.call() ?? true) &&
        !identical(report, _lastPublishedReport);
    if (reportChanged) {
      _lastPublishedReport = report;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !identical(_lastPublishedReport, report) ||
            !(_reportOwnerIsCurrent?.call() ?? true)) {
          return;
        }
        final current = _gameFingerprint;
        widget.onReportChanged?.call(
          report == null || report.fingerprint == current ? report : null,
        );
      });
    }
    // Progress-only ticks stream in as fast as the engine reports; those are
    // absorbed by the scoped ListenableBuilder around the progress bar (see
    // GameReportView), so the whole panel only rebuilds on structural
    // transitions — start, finish, cancel, fail — never per node update.
    if (runningChanged || reportChanged) setState(() {});
  }

  /// Asks again for a report that is taking too long.
  Future<void> _restartReport() async {
    if (_restarting || !_reportController.state.isRunning) return;
    _restarting = true;
    // The first request ends within its poll or its request timeout, and
    // [_finishRequest] then asks again.
    _pendingAnalyze = _requesting;
    await _reportController.cancel();
    if (mounted && _restarting && !_requesting && !_retryScheduled) {
      await _analyze();
    }
  }

  Future<void> _cancelReport() async {
    if (_restarting) {
      _pendingAnalyze = false;
      _endRestart();
      setState(() {});
    }
    await _reportController.cancel();
  }

  void _endRestart() {
    if (!_restarting) return;
    _restarting = false;
    // Nothing took over: the curve goes the way the report went.
    _onReport();
  }

  /// Analyze, Retry and every other report entry point. Only the foreground
  /// tab may ask, so a paywall or sign-in sheet opens in the initiating window.
  Future<void> _analyze() async {
    if (_requesting) {
      // A newer game activation asked for its report while the previous
      // game's coordinator request was still unwinding; run it once the
      // in-flight request finishes instead of dropping the reveal.
      _pendingAnalyze = true;
      return;
    }
    if (!widget.isForegroundTab || !_reportAsked(widget)) {
      _endRestart();
      _closeUnansweredReport();
      return;
    }
    _pendingAnalyze = false;
    final game = widget.game;
    // A report belongs to the played moves. The board replaces its game object
    // for every note, side line and refreshed PGN, so the object says nothing
    // about whether the report on screen still fits.
    final fingerprint = _gameFingerprint;
    final reset = widget.reportResetRevision;
    var account = ref.read(desktopAccountIdentityProvider);
    bool ownsReport() =>
        mounted &&
        _gameFingerprint == fingerprint &&
        widget.reportResetRevision == reset &&
        ref.read(desktopAccountIdentityProvider) == account;
    bool ownsRequest() => ownsReport() && widget.isForegroundTab;
    var signedIn = false;
    setState(() {
      _requesting = true;
      _requestNotice = null;
    });
    GameReportRequestResult? result;
    try {
      if (needsWebAccount) {
        signedIn = await requestVisitorGate(
          context,
          VisitorGateAction.analyzeGame,
        );
        if (!mounted) return;
        if (signedIn) account = ref.read(desktopAccountIdentityProvider);
        if (!signedIn || !ownsRequest() || !_reportAsked(widget)) return;
      }
      _reportOwnerIsCurrent = ownsReport;
      result = await _reportCoordinator.request(
        controller: _reportController,
        isCurrent: ownsRequest,
        game: game,
        gameFinished:
            game != null && gameReportHasFinalResult(game, widget.headers),
        sourceAccessible: widget.reportSourceAccessible,
        whiteRating: _headerRating('WhiteElo'),
        blackRating: _headerRating('BlackElo'),
        ui: GameReportRequestUi(
          requestAccount: () async {
            if (!mounted) return false;
            return signedIn = await requireFullAuthGuard(context);
          },
          requestUpgrade: () async {
            if (!ownsRequest()) return false;
            return showDesktopPaywall(
              context,
              kIsWeb
                  ? const DesktopAccessDecision(
                    DesktopAccess.premiumRequired,
                    DesktopAccessReason.premiumGameReport,
                  )
                  : const DesktopAccessDecision(
                    DesktopAccess.quotaExceeded,
                    DesktopAccessReason.quotaGameReportsPerUtcDay,
                  ),
              surface: kIsWeb ? 'game_reports' : 'lifetime_report_limit',
            );
          },
          refreshEntitlement: () async {
            await DesktopSubscriptionNotifier.current?.refreshFromBackend(
              forceSessionRefresh: true,
            );
          },
        ),
      );
    } finally {
      _requesting = false;
      if (mounted) {
        _finishRequest(
          result: ownsRequest() ? result : null,
          accountChanged: ref.read(desktopAccountIdentityProvider) != account,
          signedIn: signedIn,
        );
      }
    }
  }

  /// Every end of a request, refused sign-in and errors included. [result] is
  /// null when the request no longer belongs to what is on screen.
  void _finishRequest({
    required GameReportRequestResult? result,
    required bool accountChanged,
    required bool signedIn,
  }) {
    // Signing in for this report is part of asking for it.
    final retry =
        reportRunsAgain(
          answered: result != null,
          askedAgain: _pendingAnalyze,
          restarting: _restarting,
          signedInForIt: accountChanged && signedIn,
        ) &&
        _reportAsked(widget) &&
        widget.isForegroundTab;
    _pendingAnalyze = false;
    if (!retry) _endRestart();
    if (result != null && !_restarting) _onReport();
    setState(() {
      _requestNotice = result?.isBlocked ?? false ? result : null;
    });
    if (retry) {
      _retryScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _retryScheduled = false;
        // The first run is still being cancelled: [_restartReport] goes on.
        if (_restarting && _reportController.state.isRunning) return;
        if (mounted) unawaited(_analyze());
      });
    } else if (accountChanged && !signedIn) {
      widget.onReportAccountChanged?.call();
    }
    _closeUnansweredReport();
  }

  /// The report's outline may stand only while something is loading.
  void _closeUnansweredReport() {
    if (reportWentUnanswered(
      asked: _reportAsked(widget),
      loading: _requesting || _retryScheduled,
      explained: _requestNotice != null,
      status: _shownReportState.status,
    )) {
      widget.onReportUnanswered?.call();
    }
  }

  /// The report run as this game may show it.
  GameReportState get _shownReportState =>
      _reportOwnerIsCurrent?.call() ?? true
          ? _reportController.state
          : const GameReportState();

  /// Toby's estimate for the completed report on screen, or null when there
  /// is none to show (no report, or a variant Toby does not read). Watching
  /// it only while the report is visible means leaving the report cancels the
  /// request.
  TobyPerformanceState? _watchTobyPerformance(
    GameReportState reportState, {
    required bool visible,
  }) {
    final report = reportState.report;
    final game = widget.game;
    if (!visible ||
        reportState.status != GameReportStatus.completed ||
        report == null ||
        game == null ||
        game.mainline.isEmpty ||
        // A report still on screen for the previous game reads nothing.
        report.fingerprint != _gameFingerprint ||
        !tobyReadsVariant(widget.headers['Variant'])) {
      return null;
    }
    final accountId = ref.watch(desktopAccountIdentityProvider).userId;
    final headers = widget.headers;
    final facts = widget.tobyFacts;
    // Report and game compare by identity; the header facts and the board's
    // facts by value, so a parent rebuilding its header map does not rebuild
    // the request.
    final inputs = (
      report,
      game,
      accountId,
      facts,
      headers['WhiteElo'],
      headers['BlackElo'],
      headers['TimeControl'],
      headers['Site'],
      headers['Event'],
    );
    var query = _tobyQuery;
    if (query == null || _tobyQueryInputs != inputs) {
      query = TobyPerformanceQuery(
        fingerprint: report.fingerprint,
        accountId: accountId,
        request: TobyPerformanceRequest.forReport(
          report,
          startFen: game.startingFen,
          moves: [for (final move in game.mainline) move.uci],
          whiteRating:
              facts == null ? _headerRating('WhiteElo') : facts.whiteRating,
          blackRating:
              facts == null ? _headerRating('BlackElo') : facts.blackRating,
          timeControl: headers['TimeControl'],
          category: facts?.category,
          site: headers['Site'],
          event: headers['Event'],
        ),
      );
      _tobyQuery = query;
      _tobyQueryInputs = inputs;
    }
    return ref.watch(tobyPerformanceProvider(query));
  }

  int? _headerRating(String key) {
    final raw = widget.headers[key]?.replaceAll(RegExp(r'[^0-9]'), '');
    return raw == null ? null : int.tryParse(raw);
  }

  @override
  void dispose() {
    if (_lastReportedRunning) {
      final callback = widget.onReportRunningChanged;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => callback?.call(false),
      );
    }
    _display.dispose();
    _preview.dispose();
    _reportController.removeListener(_onReport);
    if (_ownsReportController) _reportController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<DesktopAccountIdentity>(desktopAccountIdentityProvider, (
      before,
      after,
    ) {
      if (before == null || before == after) return;
      _reportController.invalidate();
      _requestNotice = null;
      if (!_requesting) widget.onReportAccountChanged?.call();
    });
    final reportAccess =
        !kIsWeb || ref.watch(webToolAccessProvider) == DesktopAccess.allowed;
    if (kIsWeb) {
      ref.listen<DesktopAccess>(webToolAccessProvider, (before, after) {
        if (after == DesktopAccess.premiumRequired) {
          _reportController.invalidate();
        }
        _onReport();
      });
    }
    final asyncSettings = ref.watch(engineSettingsProviderNew);
    final settings = asyncSettings.valueOrNull;
    final prefs =
        widget.unifiedAnalysis
            ? ref.watch(boardAnalysisPreferencesProvider)
            : const BoardAnalysisPreferences();
    final engineSettings = settings ?? const EngineSettings();
    final stockfishOn =
        widget.unifiedAnalysis
            ? prefs.stockfishAnalysis
            : engineSettings.showEngineAnalysis;
    final engineOn = !prefs.paused && stockfishOn;
    final tobyReady =
        !widget.unifiedAnalysis || (asyncSettings.hasValue && prefs.restored);
    final toby = prefs.paused || !tobyReady ? null : widget.toby;
    final wantsTobyArrows =
        widget.unifiedAnalysis &&
        tobyReady &&
        !prefs.paused &&
        widget.isForegroundTab &&
        prefs.arrows(engineSettings) == BoardAnalysisArrows.toby;
    final reportOn = widget.reportVisible;
    final reportState =
        reportAccess ? _shownReportState : const GameReportState();
    final liveAnalysisPausedForReport = reportOn && reportState.isRunning;
    final runLiveBoardAnalysis = shouldRunLiveBoardAnalysis(
      isForeground: widget.isForegroundTab,
      reportVisible: reportOn,
      reportRunning: reportState.isRunning,
    );

    // A position starts the bundled engine on demand. An idle panel says
    // nothing about engine availability; keep its controls reachable.
    final engineActive =
        engineOn &&
        asyncSettings.hasValue &&
        runLiveBoardAnalysis &&
        widget.fen.isNotEmpty;

    final reportContent = GameReportView(
      state:
          _restarting && reportState.status == GameReportStatus.cancelled
              ? const GameReportState(
                status: GameReportStatus.running,
                message: 'Starting the report again…',
              )
              : reportState,
      preview: _preview,
      onRestart: _restartReport,
      tobyPerformance: _watchTobyPerformance(reportState, visible: reportOn),
      progressController: _reportController,
      game: widget.game,
      headers: widget.headers,
      activePly: widget.activePly,
      onAnalyze: _analyze,
      onCancel: _cancelReport,
      onJumpToPly: widget.onJumpToPly,
      requestNotice: _requestNotice,
      looking: widget.reportLooking,
    );
    // Built once per panel build, outside the engine-tick builder below, so a
    // Stockfish update reuses this exact widget and never rebuilds Toby.
    final tobyDriver = toby ?? (wantsTobyArrows ? widget.tobyArrowsOnly : null);
    final tobyView =
        tobyDriver == null
            ? null
            : KeyedSubtree(
              key: const ValueKey('toby-live-analysis'),
              child: RepaintBoundary(child: tobyDriver),
            );
    // Engine ticks do not rebuild the report or schedule automatic analysis.
    return ListenableBuilder(
      listenable: _display,
      builder:
          (context, _) => Consumer(
            builder: (context, ref, _) {
              final current =
                  engineActive
                      ? ref.watch(boardEvalProvider(widget.fen))
                      : const BoardEvalState(
                        pvs: [],
                        isEvaluating: false,
                        depth: 0,
                      );
              final reading = _display.update(
                widget.fen,
                current,
                enabled: engineActive,
              );
              final linesCurrent = _display.isCurrent(widget.fen, current);
              final targetFen = widget.fen;
              final generation = _targetGeneration;
              final sourceReading = reading;
              void playCurrent(String uci) {
                if (!mounted ||
                    !widget.isForegroundTab ||
                    (widget.unifiedAnalysis &&
                        ref.read(boardAnalysisPreferencesProvider).paused) ||
                    widget.fen != targetFen ||
                    generation != _targetGeneration ||
                    !identical(_display.reading, sourceReading) ||
                    !(widget.unifiedAnalysis
                        ? ref
                            .read(boardAnalysisPreferencesProvider)
                            .stockfishAnalysis
                        : ref
                                .read(engineSettingsProviderNew)
                                .valueOrNull
                                ?.showEngineAnalysis ==
                            true) ||
                    !identical(
                      ref.read(boardEvalProvider(targetFen)),
                      sourceReading,
                    )) {
                  return;
                }
                widget.onPlayUci?.call(uci);
              }

              final engineContent =
                  liveAnalysisPausedForReport
                      ? const _EngineStatusMessage(
                        'Live analysis paused while the game report runs.',
                      )
                      : engineActive
                      ? _EngineLinesSurface(
                        fen: _display.fen ?? widget.fen,
                        state: reading,
                        phoneLayout: widget.phoneLayout,
                        sanLines: _display.snapshot?.sanLines ?? const [],
                        interactive: linesCurrent,
                        // Scope presentation to the target position, even while
                        // the previous formatted reading is retained briefly.
                        playOwner: (
                          widget.pvPlayOwner ?? widget.game ?? this,
                          widget.fen,
                        ),
                        onPlayUci:
                            linesCurrent && widget.onPlayUci != null
                                ? playCurrent
                                : null,
                      )
                      : _EngineStatusMessage(
                        widget.isForegroundTab
                            ? 'Select a position to start analysis.'
                            : 'Live analysis resumes when this tab is active.',
                      );

              Widget? bodyFor(
                double width,
                Widget? listContent,
                bool tobyVisible,
              ) =>
                  listContent != null && reportOn
                      ? ResizableSplitView(
                        axis: Axis.vertical,
                        storageKey: desktopEngineReportSplitStorageKey,
                        gutterThickness: desktopEngineReportGutterThickness,
                        gutterColor: context.chessColors.accent,
                        children: [
                          SplitChild(
                            minSize: _kReportListMinHeight,
                            initialWeight: 0.40,
                            label:
                                tobyVisible ? kTobyFeatureLabel : 'Live engine',
                            dismissible: false,
                            // Grows once on choosing Toby, then follows
                            // drags and resizes like Stockfish's half.
                            comfortableOnArrival: true,
                            comfortableSize:
                                tobyVisible
                                    ? WhatTobyThinks.comfortableHeight(
                                      context,
                                      width: width,
                                      compactPredictions:
                                          widget.unifiedAnalysis,
                                    )
                                    : null,
                            child: listContent,
                          ),
                          SplitChild(
                            minSize: _kReportMinHeight,
                            initialWeight: 0.60,
                            label: 'Game report',
                            dismissible: false,
                            child: reportContent,
                          ),
                        ],
                      )
                      : listContent ?? (reportOn ? reportContent : null);

              // Engine lines and the report remain independently toggled; when both
              // are visible, either can be resized without moving the notation boundary.
              return Container(
                color: context.chessColors.panel,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    if (widget.phoneLayout && reportOn) return reportContent;
                    final split =
                        !widget.phoneLayout &&
                        widget.unifiedAnalysis &&
                        engineOn &&
                        toby != null &&
                        !reportOn &&
                        width >= EnginePanel.dualAnalysisMinWidth;
                    final tobyVisible =
                        toby != null &&
                        (split ||
                            widget.tobyTabSelected ||
                            (widget.unifiedAnalysis && !engineOn));
                    final stockfishVisible =
                        engineOn && (!tobyVisible || split);
                    final keepToby =
                        tobyView != null && (tobyVisible || wantsTobyArrows);
                    final hasLiveBody = stockfishVisible || tobyVisible;
                    final Widget? listContent =
                        !hasLiveBody
                            ? null
                            : Stack(
                              fit: StackFit.expand,
                              children: [
                                // In the split Stockfish takes the right half, under
                                // its score; Toby the left. The divider runs through
                                // the header too (drawn over the whole pane below).
                                if (stockfishVisible)
                                  Positioned.fill(
                                    left: split ? width / 2 + 1 : 0,
                                    child: engineContent,
                                  ),
                                if (keepToby)
                                  Positioned.fill(
                                    key: const ValueKey('toby-analysis-slot'),
                                    right: split ? width / 2 : 0,
                                    child: Offstage(
                                      offstage: !tobyVisible,
                                      child: ExcludeFocus(
                                        excluding: !tobyVisible,
                                        // In the split the header carries Toby's
                                        // name, so the view drops its reading line.
                                        child: TobyLeadHosted(
                                          hosted: split,
                                          child: tobyView,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            );
                    final body = bodyFor(width, listContent, tobyVisible);
                    final content = Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildHeader(
                          engineOn: engineOn,
                          engineActive: engineActive,
                          reading: reading,
                          withToby:
                              toby != null &&
                              !split &&
                              (!widget.unifiedAnalysis || engineOn),
                          tobyOnly:
                              widget.unifiedAnalysis &&
                              tobyVisible &&
                              !engineOn,
                          analysisPaused: prefs.paused,
                          compact: constraints.maxHeight < _kCompactHeaderBelow,
                          splitWidth: split ? width : null,
                        ),
                        if (body != null) Expanded(child: body),
                      ],
                    );
                    // One Stack in every mode, so the content keeps its
                    // place (and Toby's view its state) as the pane crosses
                    // into and out of the split. Passthrough: the content is
                    // laid out exactly as if it were returned alone.
                    return Stack(
                      fit: StackFit.passthrough,
                      children: [
                        content,
                        // The split's two equal panes: one divider from the
                        // header's top to the pane's bottom.
                        if (split)
                          Positioned(
                            top: 0,
                            bottom: 0,
                            left: width / 2,
                            child: VerticalDivider(
                              width: 1,
                              thickness: 1,
                              color: context.chessColors.divider,
                            ),
                          ),
                        // Arrow source is independent of the selected panel.
                        // An offstage driver shares the exact same keyed
                        // reading as the visible Toby view and board bar,
                        // without another request.
                        if (keepToby && !hasLiveBody)
                          Positioned(
                            left: 0,
                            top: 0,
                            width: 240,
                            height: 100,
                            child: Offstage(
                              child: ExcludeFocus(child: tobyView),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              );
            },
          ),
    );
  }

  /// Persistent header carrying the engine toggle, optional PiP control,
  /// engine gear, and optional trailing chrome. The engine readout collapses
  /// away when the engine is off so the report can own the panel alone.
  ///
  /// With Toby, the engine's name becomes the two tabs, in the same place
  /// and the same row. The tabs are never cut: in a narrow pane the readout
  /// yields first, the depth and then the score (the eval bar beside the
  /// board still shows it); the controls stay.
  Widget _buildHeader({
    required bool engineOn,
    required bool engineActive,
    required BoardEvalState reading,
    required bool withToby,
    required bool tobyOnly,
    required bool analysisPaused,
    bool compact = false,
    double? splitWidth,
  }) {
    if (splitWidth != null) {
      return _buildSplitHeader(
        width: splitWidth,
        engineOn: engineOn,
        reading: engineActive ? reading : null,
        analysisPaused: analysisPaused,
        compact: compact,
      );
    }
    return Padding(
      padding:
          widget.phoneLayout
              ? const EdgeInsets.fromLTRB(8, 1, 6, 1)
              : compact
              ? _kCompactHeaderPadding
              : _kHeaderPadding,
      child: Row(
        children: [
          _headerLeadingControls(),
          if (analysisPaused && !widget.phoneLayout) ...[
            const SizedBox(width: _kHeaderNameGap),
            Expanded(
              child: Row(
                children: [
                  Icon(
                    Icons.equalizer_rounded,
                    color: context.chessColors.accent,
                    size: 20,
                  ),
                  SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Analysis',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            // The first tab's label lands where the engine's name stood.
            SizedBox(
              width:
                  withToby
                      ? _kHeaderNameGap - TobyViewTabs.labelInset
                      : _kHeaderNameGap,
            ),
            Expanded(
              child:
                  withToby
                      ? _TabsAndReadout(
                        reading: engineActive ? reading : null,
                        showTobyAboutOnHover: widget.unifiedAnalysis,
                      )
                      // A clipped "St…" reads as broken; in a narrow rail the
                      // score and controls say enough, so the name steps aside
                      // instead.
                      : LayoutBuilder(
                        builder:
                            (context, constraints) =>
                                constraints.maxWidth < 64
                                    ? const SizedBox.shrink()
                                    : Text(
                                      tobyOnly || analysisPaused
                                          ? 'Analysis'
                                          : kStockfishShortLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color:
                                            engineOn
                                                ? context.chessColors.foreground
                                                : context.chessColors.secondary,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                      ),
            ),
            if (!withToby && engineActive) ...[
              const SizedBox(width: 8),
              _EngineScoreDepthReadout(snapshot: reading),
            ],
          ],
          if (!widget.phoneLayout) ...[
            const SizedBox(width: _kHeaderPowerGap),
            _EngineQuickToggle(
              enabled: widget.unifiedAnalysis ? !analysisPaused : engineOn,
              master: widget.unifiedAnalysis,
            ),
          ],
          const SizedBox(width: _kHeaderEndGap),
          if (widget.onPictureInPicture != null) ...[
            _EnginePictureInPictureButton(
              selected: widget.pictureInPictureSelected,
              onPress: widget.onPictureInPicture!,
            ),
            const SizedBox(width: _kHeaderEndGap),
          ],
        ],
      ),
    );
  }

  /// Reserve the score's line height even while paused, so the menu and
  /// settings keep the same vertical center in every desktop layout.
  Widget _headerLeadingControls() => ConstrainedBox(
    constraints: BoxConstraints(
      minHeight:
          widget.phoneLayout ? 0 : _EngineScoreDepthReadout.lineHeight(context),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.headerTrailing != null) ...[
          SizedBox.square(
            dimension: _kHeaderControl,
            child: widget.headerTrailing!,
          ),
          const SizedBox(width: _kHeaderTrailingGap),
        ],
        if (widget.showSettings)
          EngineSettingsPopover(
            dimension: _kHeaderControl,
            unifiedAnalysis: widget.unifiedAnalysis,
          ),
      ],
    ),
  );

  /// The header of the split, [width] wide, Toby's rows on the left half
  /// and Stockfish's lines on the right, under the engine's score: the two
  /// names on one line, each over its own pane ("Toby Predicts" after the
  /// leading controls, "Stockfish" where its lines' text starts), and the
  /// readout, the power toggle and picture in picture at the right end,
  /// where they are in every header. The names are never cut: as room runs
  /// out the depth goes first, then the score (the eval bar beside the
  /// board still shows it); the controls stay.
  Widget _buildSplitHeader({
    required double width,
    required bool engineOn,
    required BoardEvalState? reading,
    required bool analysisPaused,
    required bool compact,
  }) {
    final padding = compact ? _kCompactHeaderPadding : _kHeaderPadding;
    final stockfishLeft = width / 2 + 1 + _kLineTextInset;
    final score =
        reading == null
            ? null
            : _EngineScoreDepthReadout.scoreSize(context, reading);
    final depth =
        reading == null
            ? 0.0
            : _DepthChip.widthOf(
              context,
              depth: reading.depth,
              isEvaluating: reading.isEvaluating,
            );
    const gap = _TabsAndReadout._gap;
    return Padding(
      padding: padding,
      child: ConstrainedBox(
        // The row keeps the score's height whether it shows or not, so the
        // lines under the header never jump.
        constraints: BoxConstraints(minHeight: score?.height ?? 0),
        child: Row(
          children: [
            SizedBox(
              width: math.max(0, stockfishLeft - padding.left),
              child: Row(
                children: [
                  _headerLeadingControls(),
                  const SizedBox(width: _kHeaderNameGap),
                  widget.tobyHeaderLabel ??
                      Text(
                        kTobyFeatureLabel,
                        maxLines: 1,
                        softWrap: false,
                        style: TobyHeaderLabel.style.copyWith(
                          color: context.chessColors.foreground,
                        ),
                      ),
                ],
              ),
            ),
            Text(
              TobyViewTabs.stockfishLabel,
              maxLines: 1,
              softWrap: false,
              style: TobyHeaderLabel.style.copyWith(
                color:
                    engineOn
                        ? context.chessColors.foreground
                        : context.chessColors.secondary,
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final room = constraints.maxWidth;
                  final showScore = score != null && gap + score.width <= room;
                  final showDepth =
                      showScore &&
                      depth > 0 &&
                      gap + score.width + gap + depth <= room;
                  if (!showScore) return const SizedBox.shrink();
                  return Align(
                    alignment: Alignment.centerRight,
                    child: _EngineScoreDepthReadout(
                      snapshot: reading!,
                      showDepth: showDepth,
                    ),
                  );
                },
              ),
            ),
            if (!widget.phoneLayout) ...[
              const SizedBox(width: _kHeaderPowerGap),
              _EngineQuickToggle(
                enabled: widget.unifiedAnalysis ? !analysisPaused : engineOn,
                master: widget.unifiedAnalysis,
              ),
            ],
            const SizedBox(width: _kHeaderEndGap),
            if (widget.onPictureInPicture != null) ...[
              _EnginePictureInPictureButton(
                selected: widget.pictureInPictureSelected,
                onPress: widget.onPictureInPicture!,
              ),
              const SizedBox(width: _kHeaderEndGap),
            ],
          ],
        ),
      ),
    );
  }
}

/// The header's middle with Toby: the two tabs, and the engine's readout at
/// the end. The tabs always keep their whole labels. As room runs out the
/// depth goes first; then the labels move closer together, which keeps the
/// score; then the score goes (the eval bar beside the board still shows
/// it). While the engine shows a reading the row keeps the score's height
/// either way, so the lines under the header never jump when the score
/// comes and goes.
///
/// Only a pane narrower than [EnginePanel.headerMinWidth] (a split that
/// cannot honour its minimums) scales the labels below
/// [kEngineHeaderTabsMinScale]; they still shrink whole rather than clip.
class _TabsAndReadout extends StatelessWidget {
  const _TabsAndReadout({
    required this.reading,
    required this.showTobyAboutOnHover,
  });

  final bool showTobyAboutOnHover;

  /// The engine's reading, or null when it shows none (engine off, paused).
  final BoardEvalState? reading;

  /// Between the tabs and the readout, and inside the readout.
  static const double _gap = 8;

  @override
  Widget build(BuildContext context) {
    final reading = this.reading;
    final score =
        reading == null
            ? null
            : _EngineScoreDepthReadout.scoreSize(context, reading);
    final depth =
        reading == null
            ? 0.0
            : _DepthChip.widthOf(
              context,
              depth: reading.depth,
              isEvaluating: reading.isEvaluating,
            );
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: score?.height ?? 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final room = constraints.maxWidth;
          final full = TobyViewTabs.widthOf(context);
          final compact = TobyViewTabs.widthOf(context, compact: true);
          bool fits(
            double tabs, {
            bool withScore = false,
            bool withDepth = false,
          }) =>
              tabs +
                  (withScore ? _gap + score!.width : 0) +
                  (withDepth ? _gap + depth : 0) <=
              room;

          // The labels close up as soon as the tabs and the score no longer
          // fit side by side, and stay close as the pane narrows further.
          final compactTabs = !fits(full, withScore: score != null);
          final tabsWidth = compactTabs ? compact : full;
          final showScore = score != null && fits(tabsWidth, withScore: true);
          final showDepth =
              showScore &&
              depth > 0 &&
              fits(tabsWidth, withScore: true, withDepth: true);
          final Widget tabs =
              compactTabs && compact > room
                  ? Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: TobyViewTabs(
                        compact: true,
                        showAboutOnHover: showTobyAboutOnHover,
                      ),
                    ),
                  )
                  : TobyViewTabs(
                    compact: compactTabs,
                    showAboutOnHover: showTobyAboutOnHover,
                  );
          return Row(
            children: [
              tabs,
              if (showScore) ...[
                const Spacer(),
                _EngineScoreDepthReadout(
                  snapshot: reading!,
                  showDepth: showDepth,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _EngineScoreDepthReadout extends StatelessWidget {
  const _EngineScoreDepthReadout({
    required this.snapshot,
    this.showDepth = true,
  });

  final BoardEvalState snapshot;

  /// Whether the depth shows beside the score. A narrow header with Toby's
  /// tabs lets it go first.
  final bool showDepth;

  static TextStyle _scoreStyle(BuildContext context) => TextStyle(
    color: context.chessColors.accent,
    fontSize: 22,
    fontWeight: FontWeight.w700,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// The score's size for [snapshot], laid out as it is here.
  static Size scoreSize(BuildContext context, BoardEvalState snapshot) =>
      desktopTextLineSize(
        context,
        _formatScore(snapshot.evaluation, snapshot.mate),
        _scoreStyle(context),
      );

  /// The score's line height, whatever the score.
  static double lineHeight(BuildContext context) =>
      desktopTextLineSize(context, '+0.00', _scoreStyle(context)).height;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _formatScore(snapshot.evaluation, snapshot.mate),
          maxLines: 1,
          softWrap: false,
          style: _scoreStyle(context),
        ),
        if (showDepth) ...[
          const SizedBox(width: 8),
          _DepthChip(
            depth: snapshot.depth,
            isEvaluating: snapshot.isEvaluating,
          ),
        ],
      ],
    );
  }
}

@immutable
class _EngineLinesSnapshot {
  const _EngineLinesSnapshot({
    required this.pvs,
    required this.isEvaluating,
    required this.statusText,
  });

  factory _EngineLinesSnapshot.fromState(BoardEvalState state) {
    return _EngineLinesSnapshot(
      pvs: state.pvs,
      isEvaluating: state.isEvaluating,
      statusText: state.statusText,
    );
  }

  final List<BoardPv> pvs;
  final bool isEvaluating;
  final String? statusText;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _EngineLinesSnapshot ||
        other.isEvaluating != isEvaluating ||
        other.statusText != statusText ||
        other.pvs.length != pvs.length) {
      return false;
    }
    for (var index = 0; index < pvs.length; index++) {
      if (pvs[index] != other.pvs[index]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(isEvaluating, statusText, Object.hashAll(pvs));
}

/// Between two engine lines.
const double _kLineGap = 6;

class _EngineLinesSurface extends StatefulWidget {
  const _EngineLinesSurface({
    required this.fen,
    required this.onPlayUci,
    required this.playOwner,
    required this.state,
    required this.interactive,
    required this.sanLines,
    required this.phoneLayout,
  });

  final bool phoneLayout;

  final BoardEvalState state;
  final List<List<String>> sanLines;
  final bool interactive;

  final String fen;
  final void Function(String uci)? onPlayUci;
  final Object playOwner;

  @override
  State<_EngineLinesSurface> createState() => _EngineLinesSurfaceState();
}

class _EngineLinesSurfaceState extends State<_EngineLinesSurface> {
  final _rows = <int, _PvLine>{};

  // Cached rows must use the newest reading's play guard, even when their
  // own score and moves did not change on this engine tick.
  void _play(String uci) => widget.onPlayUci?.call(uci);

  Widget _row(int index) {
    final old = _rows[index];
    final pv = widget.state.pvs[index];
    final san = widget.sanLines[index];
    if (old != null &&
        old.phoneLayout == widget.phoneLayout &&
        old.pv == pv &&
        old.fen == widget.fen &&
        old.playOwner == widget.playOwner &&
        old.interactive == widget.interactive &&
        (old.onPlayUci != null) == (widget.onPlayUci != null) &&
        listEquals(old.formattedSan, san)) {
      return old;
    }
    return _rows[index] = _PvLine(
      phoneLayout: widget.phoneLayout,
      lineNumber: index + 1,
      pv: pv,
      fen: widget.fen,
      onPlayUci: widget.onPlayUci == null ? null : _play,
      playOwner: widget.playOwner,
      interactive: widget.interactive,
      formattedSan: san,
    );
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _EngineLinesSnapshot.fromState(widget.state);
    final pvs = snapshot.pvs;
    _rows.removeWhere((index, _) => index >= pvs.length);
    if (pvs.isEmpty) {
      return Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 8, widget.phoneLayout ? 0 : 12),
        child: Align(
          alignment: Alignment.topLeft,
          child: Text(
            snapshot.isEvaluating
                ? 'Searching…'
                : (snapshot.statusText ?? 'No engine line for this position.'),
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 12,
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          // A line the pane's bottom edge cuts dissolves into the pane, as
          // in the Toby Predicts tab, instead of losing its glyphs'
          // lower half to the edge.
          child: CutItemFade(
            child: DesktopScrollHost(
              child: ListView(
                physics: const DesktopScrollPhysics(),
                padding:
                    widget.phoneLayout
                        ? const EdgeInsets.fromLTRB(12, 0, 8, 2)
                        : const EdgeInsets.fromLTRB(16, 0, 16, 12),
                children: [
                  CutFadeItems(
                    gap: _kLineGap,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var index = 0; index < pvs.length; index++)
                          Padding(
                            padding: EdgeInsets.only(
                              bottom: index == pvs.length - 1 ? 0 : _kLineGap,
                            ),
                            // Each line repaints on its own engine ticks.
                            child: RepaintBoundary(child: _row(index)),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class GameReportView extends StatefulWidget {
  const GameReportView({
    super.key,
    required this.state,
    required this.game,
    required this.headers,
    required this.activePly,
    required this.onAnalyze,
    required this.onCancel,
    required this.onJumpToPly,
    this.progressController,
    this.requestNotice,
    this.tobyPerformance,
    this.preview,
    this.onRestart,
    this.looking = false,
  });

  final GameReportState state;

  /// The rough curve shown until the report arrives.
  final GameReportPreviewController? preview;

  /// Cancels a slow report and asks for it again.
  final Future<void> Function()? onRestart;

  /// The game was only moved to, and an existing report is being looked up.
  final bool looking;

  /// Toby's estimate for the completed report. Null hides the Toby rating
  /// row, as does an unavailable estimate; loading shows a placeholder.
  final TobyPerformanceState? tobyPerformance;

  /// Optional live source for the running progress bar. When provided, only the
  /// bar re-renders on each engine tick (via a scoped ListenableBuilder) so the
  /// high-frequency node updates never rebuild the surrounding panel. Tests may
  /// omit it and drive the view purely off [state].
  final GameAnalysisReportController? progressController;
  final ChessGame? game;
  final Map<String, String> headers;
  final int activePly;
  final Future<void> Function() onAnalyze;
  final Future<void> Function() onCancel;
  final ValueChanged<int>? onJumpToPly;

  /// Why the last explicit request produced no report. Shown instead of the
  /// retry message; never over a running or completed report.
  final GameReportRequestResult? requestNotice;

  @override
  State<GameReportView> createState() => _GameReportViewState();
}

class _GameReportViewState extends State<GameReportView>
    with SingleTickerProviderStateMixin {
  final Map<String, int> _recapCycle = <String, int>{};

  /// The running report has taken longer than reports usually do.
  bool _slow = false;
  Timer? _slowTimer;

  /// From the preview (0) to the report (1): the curve glides first, then the
  /// labels and numbers appear. A report without a preview starts at 1.
  late final AnimationController _settle;
  late final Animation<double> _glide;
  late final Animation<double> _reveal;

  @override
  void initState() {
    super.initState();
    _settle = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 750),
      value: 1,
    );
    _glide = CurveTween(
      curve: const Interval(0, 0.65, curve: Curves.easeInOutCubic),
    ).animate(_settle);
    _reveal = CurveTween(
      curve: const Interval(0.65, 1, curve: Curves.easeOut),
    ).animate(_settle);
    widget.preview?.addListener(_onPreview);
    if (widget.state.isRunning) _watchForSlowReport();
  }

  void _watchForSlowReport() {
    _slowTimer?.cancel();
    _slow = false;
    _slowTimer = Timer(_kSlowReportAfter, () => setState(() => _slow = true));
  }

  Future<void> _restart() async {
    setState(_watchForSlowReport);
    await widget.onRestart?.call();
  }

  @override
  void didUpdateWidget(covariant GameReportView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.state.isRunning) {
      _slowTimer?.cancel();
      _slow = false;
    } else if (!oldWidget.state.isRunning) {
      _watchForSlowReport();
    }
    if (!identical(oldWidget.preview, widget.preview)) {
      oldWidget.preview?.removeListener(_onPreview);
      widget.preview?.addListener(_onPreview);
    }
    if (widget.state.status != GameReportStatus.completed) {
      _settle.value = 1;
    } else if (oldWidget.state.status != GameReportStatus.completed &&
        _curve != null &&
        !MediaQuery.disableAnimationsOf(context)) {
      _settle.forward(from: 0);
    }
  }

  @override
  void dispose() {
    widget.preview?.removeListener(_onPreview);
    _slowTimer?.cancel();
    _settle.dispose();
    super.dispose();
  }

  void _onPreview() => setState(() {});

  /// The preview's curve for the game on screen.
  List<double>? get _curve {
    final preview = widget.preview?.value.preview;
    final game = widget.game;
    return preview != null &&
            game != null &&
            preview.fingerprint == gameReportFingerprint(game)
        ? preview.winPercentages
        : null;
  }

  @override
  Widget build(BuildContext context) {
    return FTheme(
      data: context.chessColors.forui,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
        child: _body(),
      ),
    );
  }

  Widget _body() {
    final game = widget.game;
    if (widget.looking && widget.state.status != GameReportStatus.completed) {
      return const _ReportOutline();
    }
    if (game == null || game.mainline.isEmpty) {
      return _ReportMessage(
        icon: Icons.analytics_outlined,
        title: 'No game to analyze',
        body:
            'Load a game with at least one main-line move to create a report.',
      );
    }

    final notice = widget.requestNotice;
    final status = widget.state.status;
    if (notice != null &&
        status != GameReportStatus.running &&
        status != GameReportStatus.completed) {
      return _requestNoticeMessage(notice);
    }

    // The report's own layout from the first moment, so the curve is already
    // where it will stay.
    if (_curve != null || (widget.preview?.value.pending ?? false)) {
      if (status == GameReportStatus.running ||
          status == GameReportStatus.failed) {
        return _layout();
      }
    }

    return switch (widget.state.status) {
      GameReportStatus.idle => const _ReportOutline(),
      GameReportStatus.running => _runningProgress(),
      GameReportStatus.cancelled => _ReportMessage(
        icon: Icons.cancel_outlined,
        title: 'Analysis cancelled',
        body:
            widget.state.message ??
            'No partial report was saved. You can start again when ready.',
        actionLabel: 'Analyze Game',
        onAction: widget.onAnalyze,
      ),
      GameReportStatus.failed => _ReportMessage(
        icon: Icons.error_outline_rounded,
        title: 'Could not create report',
        body: widget.state.message ?? 'Stockfish did not complete the report.',
        actionLabel: 'Try Again',
        onAction: widget.onAnalyze,
      ),
      GameReportStatus.completed => _layout(report: widget.state.report!),
    };
  }

  /// Follows the running report without rebuilding the panel around it.
  Widget _withProgress(Widget Function(GameReportState state) build) {
    final controller = widget.progressController;
    if (controller == null) return build(widget.state);
    return ListenableBuilder(
      listenable: controller,
      builder:
          (_, _) => build(
            controller.state.isRunning ? controller.state : widget.state,
          ),
    );
  }

  Widget _waitingForReport() => _withProgress(
    (state) => _ReportProgress(
      state: state,
      onCancel: widget.onCancel,
      onRestart: _slow && widget.onRestart != null ? _restart : null,
      besidePreview: true,
    ),
  );

  /// What a panel too short for [_waitingForReport] shows in the title row.
  Widget _shortStatus() {
    final failed = widget.state.status == GameReportStatus.failed;
    final style = TextStyle(color: context.chessColors.secondary, fontSize: 11);
    // The curve is marked as a preview whatever becomes of the report.
    final mark = _curve == null ? '' : 'Preview · ';
    final (label, action, onPress) =
        failed
            ? ('not finished', 'Try Again', widget.onAnalyze)
            : _slow && widget.onRestart != null
            ? ('slow', 'Try Again', _restart)
            : (null, 'Cancel', widget.onCancel);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(width: 8),
        if (label != null)
          Text('$mark$label', style: style)
        else
          _withProgress(
            (state) => Text(
              '$mark'
              '${(state.progress.clamp(0.0, 1.0) * 100).round()}%',
              key: const ValueKey('game-report-preview'),
              style: style.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        const SizedBox(width: 10),
        DesktopKeyboardAction(
          label: failed || _slow ? 'Try the report again' : 'Cancel report',
          onPress: () => unawaited(onPress()),
          focusRingRadius: 4,
          child: Text(
            action,
            style: style.copyWith(
              color: context.chessColors.accent,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _reportFailed() => Column(
    children: [
      Text(
        'Could not finish the report',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 5),
      Text(
        [
          widget.state.message ?? 'Stockfish did not complete the report.',
          if (_curve != null) 'The graph above is only a quick preview.',
        ].join(' '),
        textAlign: TextAlign.center,
        style: TextStyle(
          color: context.chessColors.secondary,
          fontSize: 11,
          height: 1.4,
        ),
      ),
      const SizedBox(height: 11),
      FButton(
        onPress: widget.onAnalyze,
        prefix: const Icon(Icons.analytics_outlined, size: 14),
        child: const Text('Try Again'),
      ),
    ],
  );

  Widget _requestNoticeMessage(GameReportRequestResult notice) {
    return switch (notice.outcome) {
      GameReportRequestOutcome.premiumRequired => _ReportMessage(
        icon: Icons.lock_outline_rounded,
        title: 'Game reports are Premium',
        body: 'Upgrade to analyze games and open saved reports.',
        actionLabel: 'See Premium',
        onAction: widget.onAnalyze,
      ),
      GameReportRequestOutcome.quotaExceeded => _ReportMessage(
        icon: Icons.hourglass_bottom_rounded,
        title: 'Your free report is used',
        body:
            'Free accounts get one successful game report. Reopening an '
            'admitted report is free. Premium includes unlimited reports.',
        actionLabel: 'See Premium',
        onAction: widget.onAnalyze,
      ),
      GameReportRequestOutcome.accountRequired => _ReportMessage(
        icon: Icons.person_outline_rounded,
        title: 'Sign in to create reports',
        body: 'Game reports need a Chessever account.',
        actionLabel: 'Sign In',
        onAction: widget.onAnalyze,
      ),
      GameReportRequestOutcome.temporarilyUnavailable => _ReportMessage(
        icon: Icons.cloud_off_rounded,
        title: "Couldn't check your report allowance",
        body: 'Check your connection and try again.',
        actionLabel: 'Retry',
        onAction: widget.onAnalyze,
      ),
      _ => _ReportMessage(
        icon: Icons.info_outline_rounded,
        title: 'Report not available',
        body: notice.message ?? 'This game cannot be analyzed.',
      ),
    };
  }

  /// Renders the running progress bar. When a live controller is available the
  /// bar subscribes to it directly, so the stream of node-count ticks rebuilds
  /// only this subtree — the surrounding panel stays put until the report ends.
  Widget _runningProgress() {
    final controller = widget.progressController;
    if (controller == null) {
      return _ReportProgress(state: widget.state, onCancel: widget.onCancel);
    }
    return ListenableBuilder(
      listenable: controller,
      builder:
          (context, _) => _ReportProgress(
            state: controller.state,
            onCancel: widget.onCancel,
          ),
    );
  }

  /// The report, or without one the same layout around the preview.
  Widget _layout({GameAnalysisReport? report}) => LayoutBuilder(
    builder:
        (context, box) =>
            _reportList(report, short: box.maxHeight < _kFullStatusMinHeight),
  );

  /// In a [short] panel the graph is the last thing in view, so the status
  /// goes into the title row and the bar into the gap above the graph. Neither
  /// takes room, so the graph stays where the report will have it.
  Widget _reportList(GameAnalysisReport? report, {required bool short}) {
    final curve = _curve;
    final running = widget.state.isRunning;
    final game = widget.game!;
    final white = _header('White', 'White');
    final black = _header('Black', 'Black');
    final opening = [
      _header('ECO', ''),
      _header('Opening', ''),
    ].where((part) => part.isNotEmpty && part != '?').join(' · ');

    return DesktopScrollHost(
      child: ListView(
        physics: const DesktopScrollPhysics(),
        padding: const EdgeInsets.only(right: 4),
        children: [
          Row(
            children: [
              Icon(
                Icons.analytics_outlined,
                color: context.chessColors.accent,
                size: 17,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Semantics(
                  // Spoken when the preview appears and when it is replaced.
                  liveRegion: curve != null,
                  label:
                      report == null && curve != null
                          ? 'Game report. Preview graph shown, the report is '
                              'still being prepared.'
                          : curve != null
                          ? 'Game report ready'
                          : 'Game report',
                  excludeSemantics: true,
                  child: Text(
                    'Game report',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (report == null && short)
                _shortStatus()
              else if (report == null && curve != null)
                ExcludeSemantics(
                  child: Text(
                    'Preview',
                    key: const ValueKey('game-report-preview'),
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 11,
                    ),
                  ),
                ),
            ],
          ),
          if (opening.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              opening,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 11,
              ),
            ),
          ],
          const SizedBox(height: 10),
          _ReportMetrics(
            white: white,
            black: black,
            report: report,
            toby: widget.tobyPerformance,
            reveal: _reveal,
            // The rows the report will have, so the graph never moves.
            expectsRating: game.mainline.length > 1,
            expectsToby: tobyReadsVariant(widget.headers['Variant']),
          ),
          SizedBox(
            height: 12,
            child:
                report == null && short && running
                    ? Center(
                      child: _withProgress(
                        (state) => _ReportBar(progress: state.progress),
                      ),
                    )
                    : null,
          ),
          _ReportEvaluationGraph(
            report: report,
            preview: curve,
            plies: game.mainline.length,
            glide: _glide,
            reveal: _reveal,
            activePly: widget.activePly,
            onJumpToPly: widget.onJumpToPly,
          ),
          const SizedBox(height: 12),
          if (report != null)
            FadeTransition(
              opacity: _reveal,
              child: _classificationRecap(report, white, black),
            )
          else if (!short)
            running ? _waitingForReport() : _reportFailed(),
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  Widget _classificationRecap(
    GameAnalysisReport report,
    String white,
    String black,
  ) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: context.chessColors.divider),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            color: context.chessColors.hover,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    white,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 10,
                    ),
                  ),
                ),
                const SizedBox(width: 104),
                Expanded(
                  child: Text(
                    black,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 10,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (final classification in GameMoveClassification.values)
            _ReportRecapRow(
              classification: classification,
              whiteCount: report.count(classification, white: true),
              blackCount: report.count(classification, white: false),
              onWhite:
                  () => _jumpToClassification(report, classification, true),
              onBlack:
                  () => _jumpToClassification(report, classification, false),
            ),
        ],
      ),
    );
  }

  void _jumpToClassification(
    GameAnalysisReport report,
    GameMoveClassification classification,
    bool white,
  ) {
    final jump = widget.onJumpToPly;
    if (jump == null) return;
    final matches = report.moves
        .where(
          (move) =>
              move.isWhite == white && move.classification == classification,
        )
        .toList(growable: false);
    if (matches.isEmpty) return;
    final key = '${classification.name}:$white';
    final current = _recapCycle[key] ?? 0;
    jump(matches[current % matches.length].ply);
    setState(() => _recapCycle[key] = current + 1);
  }

  String _header(String key, String fallback) {
    final value = widget.headers[key]?.trim();
    return value == null || value.isEmpty ? fallback : value;
  }
}

/// The finished report's shape, still and without words, for the moment before
/// an existing report or the first progress is there.
class _ReportOutline extends StatelessWidget {
  const _ReportOutline();

  @override
  Widget build(BuildContext context) {
    Widget block(double height) => Container(
      height: height,
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.chessColors.divider),
      ),
    );
    return Semantics(
      label: 'Loading report',
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.only(right: 4),
        children: [
          Row(
            children: [
              Icon(
                Icons.analytics_outlined,
                color: context.chessColors.accent,
                size: 17,
              ),
              const SizedBox(width: 7),
              Text(
                'Game report',
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          block(92),
          const SizedBox(height: 12),
          block(120),
          const SizedBox(height: 12),
          block(220),
        ],
      ),
    );
  }
}

/// How long a report may run beside its preview before the panel says that it
/// is slow and offers to ask again.
const Duration _kSlowReportAfter = Duration(seconds: 30);

/// The panel height from which the full status fits under the graph.
const double _kFullStatusMinHeight = 400;

/// The bar alone; the title row beside it says the percentage.
class _ReportBar extends StatelessWidget {
  const _ReportBar({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: 4,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: progress.clamp(0.0, 1.0)),
          duration: const Duration(milliseconds: 200),
          builder:
              (context, value, _) => LinearProgressIndicator(
                value: value,
                color: context.chessColors.accent,
                backgroundColor: context.chessColors.hover,
              ),
        ),
      ),
    ),
  );
}

class _ReportProgress extends StatelessWidget {
  const _ReportProgress({
    required this.state,
    required this.onCancel,
    this.onRestart,
    this.besidePreview = false,
  });

  final GameReportState state;
  final Future<void> Function() onCancel;

  /// Set once the report is slow: says so and offers to ask again.
  final Future<void> Function()? onRestart;

  /// Under the preview's graph, instead of alone in the middle of the panel.
  final bool besidePreview;

  @override
  Widget build(BuildContext context) {
    final target = state.progress.clamp(0.0, 1.0);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (!besidePreview) ...[
          Icon(
            Icons.memory_rounded,
            color: context.chessColors.accent,
            size: 25,
          ),
          const SizedBox(height: 10),
        ],
        Text(
          state.message ?? 'Analyzing game…',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 9),
        // Slides from what is on screen to each new value, so the steps read
        // as one steady movement and it never jumps backwards.
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: target),
          duration: const Duration(milliseconds: 200),
          builder: (context, value, _) {
            final percentage = (value * 100).clamp(0, 100).round();
            return Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: SizedBox(
                    height: 6,
                    child: LinearProgressIndicator(
                      value: value,
                      color: context.chessColors.accent,
                      backgroundColor: context.chessColors.hover,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  // Only this device's own passes count positions.
                  state.totalPositions > 0
                      ? '$percentage% · ${state.completedPositions}/${state.totalPositions}'
                      : '$percentage%',
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 11,
                  ),
                ),
              ],
            );
          },
        ),
        if (onRestart != null) ...[
          const SizedBox(height: 6),
          Text(
            'This is taking longer than usual.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 11,
            ),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FButton(
                style: FButtonStyle.outline(),
                onPress: onCancel,
                prefix: const Icon(Icons.stop_rounded, size: 14),
                child: const Text('Cancel'),
              ),
            ),
            if (onRestart != null) ...[
              const SizedBox(width: 8),
              Expanded(
                child: FButton(
                  style: FButtonStyle.outline(),
                  onPress: onRestart,
                  prefix: const Icon(Icons.refresh_rounded, size: 14),
                  child: const Text('Try Again'),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _ReportMessage extends StatelessWidget {
  const _ReportMessage({
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? actionLabel;
  final Future<void> Function()? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: DesktopScrollHost(
        child: SingleChildScrollView(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: context.chessColors.accent, size: 26),
              const SizedBox(height: 9),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                body,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 11),
                FButton(
                  onPress: onAction,
                  prefix: const Icon(Icons.analytics_outlined, size: 14),
                  child: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ReportMetrics extends StatelessWidget {
  const _ReportMetrics({
    required this.white,
    required this.black,
    required this.report,
    required this.reveal,
    required this.expectsRating,
    required this.expectsToby,
    this.toby,
  });

  final String white;
  final String black;

  /// Null while only the preview is there: every number is then a dash.
  final GameAnalysisReport? report;
  final TobyPerformanceState? toby;
  final Animation<double> reveal;
  final bool expectsRating;
  final bool expectsToby;

  @override
  Widget build(BuildContext context) {
    final report = this.report;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: _name(context, white, true)),
              const SizedBox(width: 76),
              Expanded(child: _name(context, black, false)),
            ],
          ),
          const SizedBox(height: 7),
          _metric(
            context,
            report?.whiteAccuracy.toStringAsFixed(1),
            'Accuracy',
            report?.blackAccuracy.toStringAsFixed(1),
            suffix: '%',
          ),
          if (report == null
              ? expectsRating
              : report.whiteEstimatedRating != null &&
                  report.blackEstimatedRating != null) ...[
            const SizedBox(height: 5),
            _metric(
              context,
              report?.whiteEstimatedRating?.toString(),
              'Game rating',
              report?.blackEstimatedRating?.toString(),
            ),
          ],
          if (report == null && expectsToby) ...[
            const SizedBox(height: 5),
            _metric(context, null, kTobyPerformanceLabel, null),
          ],
          if (tobyRatingCells(toby) case final cells?) ...[
            const SizedBox(height: 5),
            Semantics(
              container: true,
              label: tobyRatingSemanticsLabel(toby, white: white, black: black),
              child: ExcludeSemantics(
                child: _metric(
                  context,
                  cells.white,
                  kTobyPerformanceLabel,
                  cells.black,
                  muted: cells.loading,
                  labelTooltip:
                      '$kTobyPerformanceDescription\n$kTobyAttribution',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _name(BuildContext context, String value, bool white) => Text(
    value,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    textAlign: TextAlign.center,
    style: TextStyle(
      color:
          white
              ? context.chessColors.foreground
              : context.chessColors.secondary,
      fontSize: 11,
      fontWeight: FontWeight.w600,
    ),
  );

  Widget _metric(
    BuildContext context,
    String? left,
    String label,
    String? right, {
    String suffix = '',
    bool muted = false,
    String? labelTooltip,
  }) {
    final valueStyle = TextStyle(
      color:
          muted
              ? context.chessColors.secondary
              : context.chessColors.foreground,
      fontSize: 13,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final labelText = Text(
      label,
      textAlign: TextAlign.center,
      style: TextStyle(color: context.chessColors.secondary, fontSize: 9),
    );
    // A dash holds the place until the number may be shown.
    Widget cell(String? value) => AnimatedBuilder(
      animation: reveal,
      builder:
          (context, _) =>
              value == null || reveal.value == 0
                  ? Text(
                    '–',
                    textAlign: TextAlign.center,
                    semanticsLabel: 'Not ready',
                    style: valueStyle.copyWith(
                      color: context.chessColors.secondary,
                    ),
                  )
                  : Opacity(
                    opacity: reveal.value,
                    child: Text(
                      '$value$suffix',
                      textAlign: TextAlign.center,
                      style: valueStyle,
                    ),
                  ),
    );
    return Row(
      children: [
        Expanded(child: cell(left)),
        SizedBox(
          width: 76,
          child:
              labelTooltip == null
                  ? labelText
                  : _MetricHint(message: labelTooltip, child: labelText),
        ),
        Expanded(child: cell(right)),
      ],
    );
  }
}

/// A metric label whose explanation opens on hover, on keyboard focus, and
/// on a tap (touch screens on app.chessever.com have no hover).
class _MetricHint extends StatefulWidget {
  const _MetricHint({required this.message, required this.child});

  final String message;
  final Widget child;

  @override
  State<_MetricHint> createState() => _MetricHintState();
}

class _MetricHintState extends State<_MetricHint>
    with SingleTickerProviderStateMixin {
  late final FTooltipController _tip = FTooltipController(vsync: this);
  bool _focused = false;

  void _onFocus(bool focused) {
    setState(() => _focused = focused);
    if (focused) {
      _tip.show();
    } else {
      _tip.hide();
    }
  }

  @override
  void dispose() {
    _tip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: _onFocus,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // FTooltip hides its tip on every pointer down, after a zero delay;
        // toggling after that same delay lets a tap open a closed tip and
        // close an open one.
        onTap:
            () => unawaited(
              Future<void>.delayed(Duration.zero, () {
                if (mounted && !_tip.disposed) return _tip.toggle();
              }),
            ),
        child: DesktopTooltip(
          controller: _tip,
          message: widget.message,
          child: Container(
            // Keyboard focus: a solid ring in the label's own soft white,
            // drawn over the label so the row never moves.
            foregroundDecoration:
                _focused
                    ? BoxDecoration(
                      border: Border.all(color: context.chessColors.secondary),
                      borderRadius: BorderRadius.circular(3),
                    )
                    : null,
            padding: const EdgeInsets.symmetric(vertical: 1),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

const String _tobyRatingPlaceholder = '\u2014';

/// What the Toby rating row shows, or null when it is hidden: nothing asked
/// yet, or known up front to have no estimate. While Gamebase is still
/// reading the game both cells hold the placeholder. A request that then
/// ends without an estimate keeps the placeholder rather than removing the
/// row, so the summary never shrinks under the reader; a side with too few
/// moves to estimate holds it for good.
@visibleForTesting
({String white, String black, bool loading})? tobyRatingCells(
  TobyPerformanceState? state,
) {
  const placeholder = _tobyRatingPlaceholder;
  if (state == null) return null;
  switch (state.status) {
    case TobyPerformanceStatus.loading:
      return (white: placeholder, black: placeholder, loading: true);
    case TobyPerformanceStatus.unavailable:
      return null;
    case TobyPerformanceStatus.failed:
      return (white: placeholder, black: placeholder, loading: false);
    case TobyPerformanceStatus.ready:
      final performance = state.performance;
      if (performance == null || !performance.hasEstimate) return null;
      return (
        white: performance.white?.display ?? placeholder,
        black: performance.black?.display ?? placeholder,
        loading: false,
      );
  }
}

/// The row as a screen reader hears it: the state in words, never the
/// placeholder glyph.
@visibleForTesting
String tobyRatingSemanticsLabel(
  TobyPerformanceState? state, {
  required String white,
  required String black,
}) {
  const unavailable = 'not available';
  final String whiteValue;
  final String blackValue;
  switch (state?.status) {
    case TobyPerformanceStatus.loading:
      whiteValue = 'loading';
      blackValue = 'loading';
    case TobyPerformanceStatus.ready:
      whiteValue = state?.performance?.white?.display ?? unavailable;
      blackValue = state?.performance?.black?.display ?? unavailable;
    case TobyPerformanceStatus.unavailable:
    case TobyPerformanceStatus.failed:
    case null:
      whiteValue = unavailable;
      blackValue = unavailable;
  }
  return '$kTobyPerformanceLabel: $white $whiteValue, $black $blackValue. '
      '$kTobyPerformanceDescription $kTobyAttribution';
}

class _ReportEvaluationGraph extends StatefulWidget {
  const _ReportEvaluationGraph({
    required this.report,
    required this.preview,
    required this.plies,
    required this.glide,
    required this.reveal,
    required this.activePly,
    required this.onJumpToPly,
  });

  /// Null while only [preview], or nothing yet, can be drawn.
  final GameAnalysisReport? report;
  final List<double>? preview;
  final int plies;
  final Animation<double> glide;
  final Animation<double> reveal;
  final int activePly;
  final ValueChanged<int>? onJumpToPly;

  @override
  State<_ReportEvaluationGraph> createState() => _ReportEvaluationGraphState();
}

class _ReportEvaluationGraphState extends State<_ReportEvaluationGraph> {
  int? _hoveredPly;

  int _plyAt(double dx, double width) {
    final maxPly = widget.plies;
    if (maxPly <= 0 || width <= 0) return 0;
    return ((dx / width).clamp(0.0, 1.0) * maxPly).round();
  }

  void _updateHover(double dx, double width) {
    final ply = _plyAt(dx, width);
    if (ply == _hoveredPly) return;
    setState(() => _hoveredPly = ply);
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    return SizedBox(
      height: 92,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final hoveredPly = _hoveredPly;
          return MouseRegion(
            cursor:
                widget.onJumpToPly == null
                    ? SystemMouseCursors.basic
                    : SystemMouseCursors.click,
            onHover:
                (event) =>
                    _updateHover(event.localPosition.dx, constraints.maxWidth),
            onExit: (_) => setState(() => _hoveredPly = null),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown:
                  widget.onJumpToPly == null
                      ? null
                      : (details) => widget.onJumpToPly!(
                        _plyAt(details.localPosition.dx, constraints.maxWidth),
                      ),
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      key: const ValueKey('game-report-evaluation-graph'),
                      painter: _ReportGraphPainter(
                        palette: context.chessColors,
                        report: report,
                        preview: widget.preview,
                        plies: widget.plies,
                        glide: widget.glide,
                        reveal: widget.reveal,
                        activePly: widget.activePly,
                        hoveredPly: hoveredPly,
                      ),
                    ),
                  ),
                  // The preview's numbers are rough, so only the report has them.
                  if (report != null && hoveredPly != null && hoveredPly > 0)
                    _ReportGraphHoverLabel(
                      report: report,
                      ply: hoveredPly,
                      graphWidth: constraints.maxWidth,
                      graphHeight: constraints.maxHeight,
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ReportGraphPainter extends CustomPainter {
  final ChessColors palette;
  _ReportGraphPainter({
    required this.palette,
    required this.report,
    required this.preview,
    required this.plies,
    required this.glide,
    required this.reveal,
    required this.activePly,
    required this.hoveredPly,
  }) : super(repaint: Listenable.merge([glide, reveal]));

  final GameAnalysisReport? report;
  final List<double>? preview;
  final int plies;
  final Animation<double> glide;
  final Animation<double> reveal;
  final int activePly;
  final int? hoveredPly;

  static const double _classificationDotRadius = 3.5;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(8)),
      Paint()..color = palette.hover,
    );
    final mid = size.height / 2;
    canvas.drawLine(
      Offset(0, mid),
      Offset(size.width, mid),
      Paint()
        ..color = palette.divider
        ..strokeWidth = 1,
    );
    final report = this.report;
    final wins = _wins();
    final maxIndex = plies;
    // Muted while it is a preview, at full strength once it is the report's.
    final strength = report == null ? 0.0 : glide.value;
    final path = Path();
    for (var i = 0; i < wins.length; i++) {
      final x = maxIndex <= 0 ? 0.0 : size.width * i / maxIndex;
      final y = size.height - (wins[i] / 100 * size.height);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    if (wins.isNotEmpty) {
      final fill =
          Path.from(path)
            ..lineTo(size.width, size.height)
            ..lineTo(0, size.height)
            ..close();
      canvas.drawPath(
        fill,
        Paint()
          ..color = palette.foreground.withValues(
            alpha: 0.05 + 0.05 * strength,
          ),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = palette.secondary.withValues(
          alpha: palette.secondary.a * (0.6 + 0.4 * strength),
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // Classification markers sit on the curve (chess.com-style). Paint before
    // the active scrubber so the white active point stays readable on top.
    final shown = reveal.value;
    final classificationMarkers =
        report == null || shown == 0
            ? const <EvaluationGraphClassificationMarker>[]
            : buildEvaluationGraphClassificationMarkers(
              moves: report.moves,
              positions: report.positions,
            );
    final outline =
        Paint()
          ..color = palette.hover.withValues(alpha: 0.55 * shown)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1;
    for (final marker in classificationMarkers) {
      final x = maxIndex <= 0 ? 0.0 : size.width * marker.ply / maxIndex;
      final y = size.height - marker.winPercentage / 100 * size.height;
      final center = Offset(x, y);
      canvas.drawCircle(
        center,
        _classificationDotRadius,
        Paint()..color = marker.color.withValues(alpha: marker.color.a * shown),
      );
      canvas.drawCircle(center, _classificationDotRadius, outline);
    }

    final safePly = activePly.clamp(0, maxIndex);
    final markerX = maxIndex <= 0 ? 0.0 : size.width * safePly / maxIndex;
    canvas.drawLine(
      Offset(markerX, 0),
      Offset(markerX, size.height),
      Paint()
        ..color = palette.accent.withValues(alpha: 0.75)
        ..strokeWidth = 2,
    );
    final hover = hoveredPly;
    if (hover != null && hover >= 0 && hover < wins.length) {
      final hoverX = maxIndex <= 0 ? 0.0 : size.width * hover / maxIndex;
      final hoverY = size.height - wins[hover] / 100 * size.height;
      canvas.drawLine(
        Offset(hoverX, 0),
        Offset(hoverX, size.height),
        Paint()
          ..color = palette.foreground.withValues(alpha: 0.28)
          ..strokeWidth = 1,
      );
      canvas.drawCircle(
        Offset(hoverX, hoverY),
        5,
        Paint()..color = kBlackColor,
      );
      canvas.drawCircle(
        Offset(hoverX, hoverY),
        3,
        Paint()..color = palette.foreground,
      );
    }
  }

  /// White's win percentage per position as drawn now: the report's, or on
  /// the way there from the preview's.
  List<double> _wins() {
    final from = preview;
    final to = report?.positions;
    if (to == null) return from ?? const [];
    final t = from == null || from.length != to.length ? 1.0 : glide.value;
    return [
      for (final (i, position) in to.indexed)
        if (gameReportWinPercentage(position.bestLine) case final win)
          t == 1 ? win : from![i] + (win - from[i]) * t,
    ];
  }

  @override
  bool shouldRepaint(covariant _ReportGraphPainter oldDelegate) =>
      oldDelegate.palette != palette ||
      oldDelegate.activePly != activePly ||
      oldDelegate.hoveredPly != hoveredPly ||
      oldDelegate.report != report ||
      oldDelegate.preview != preview ||
      oldDelegate.plies != plies;
}

class _ReportGraphHoverLabel extends StatelessWidget {
  const _ReportGraphHoverLabel({
    required this.report,
    required this.ply,
    required this.graphWidth,
    required this.graphHeight,
  });

  final GameAnalysisReport report;
  final int ply;
  final double graphWidth;
  final double graphHeight;

  @override
  Widget build(BuildContext context) {
    final move = report.moves[ply - 1];
    final line = report.positions[ply].bestLine;
    final win = gameReportWinPercentage(line);
    final x = graphWidth * ply / (report.positions.length - 1);
    final y = graphHeight - (win / 100 * graphHeight);
    final width = (graphWidth - 8).clamp(1.0, 244.0);
    const height = 25.0;
    final left = (x - width / 2).clamp(4.0, graphWidth - width - 4);
    final top = (y - height - 9).clamp(4.0, graphHeight - height - 4);
    final moveNumber = (ply + 1) ~/ 2;
    final movePrefix = move.isWhite ? '$moveNumber.' : '$moveNumber...';
    final evaluation =
        line.mate != null
            ? 'M${line.mate}'
            : ((line.centipawns ?? 0) / 100).toStringAsFixed(2);
    final classification = move.classification?.label;
    final description = [
      '$movePrefix ${move.san}',
      evaluation,
      '${win.round()}% White',
      if (classification != null) classification,
    ].join(' ');

    return Positioned(
      left: left,
      top: top,
      width: width,
      height: height,
      child: IgnorePointer(
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color:
                (context.chessColors.isLight
                    ? context.chessColors.hover
                    : const Color(0xFF303034)),
            borderRadius: BorderRadius.circular(6),
            boxShadow: const [
              BoxShadow(
                color: Color(0x66000000),
                blurRadius: 5,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Text(
            description,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _ReportRecapRow extends StatelessWidget {
  const _ReportRecapRow({
    required this.classification,
    required this.whiteCount,
    required this.blackCount,
    required this.onWhite,
    required this.onBlack,
  });

  final GameMoveClassification classification;
  final int whiteCount;
  final int blackCount;
  final VoidCallback onWhite;
  final VoidCallback onBlack;

  @override
  Widget build(BuildContext context) {
    final color = _classificationColor(classification);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.chessColors.divider)),
      ),
      child: Row(
        children: [
          Expanded(child: _count(whiteCount, onWhite, color)),
          SizedBox(
            width: 104,
            child: Row(
              children: [
                _GameReportClassificationIcon(
                  classification: classification,
                  size: 20,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    classification.label,
                    style: TextStyle(
                      color: color,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _count(blackCount, onBlack, color)),
        ],
      ),
    );
  }

  Widget _count(int count, VoidCallback onTap, Color color) => ClickCursor(
    enabled: count > 0,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: count > 0 ? onTap : null,
      child: Text(
        '$count',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: color,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ),
  );
}

class _GameReportClassificationIcon extends StatelessWidget {
  const _GameReportClassificationIcon({
    required this.classification,
    required this.size,
  });

  final GameMoveClassification classification;
  final double size;

  @override
  Widget build(BuildContext context) =>
      MoveClassificationIcon(classification: classification, size: size);
}

Color _classificationColor(GameMoveClassification classification) =>
    classificationColor(classification);

/// Exercises the production row with a controllable worker completion.
@visibleForTesting
Widget enginePvLineForTesting({
  required BoardPv pv,
  required String fen,
  void Function(String uci)? onPlayUci,
  Object? playOwner,
  bool interactive = true,
  Future<List<String>> Function(Map<String, String>)? formatSan,
}) => _PvLine(
  pv: pv,
  fen: fen,
  onPlayUci: onPlayUci,
  playOwner: playOwner,
  interactive: interactive,
  formatSan: formatSan,
);

class _PvLine extends StatefulWidget {
  const _PvLine({
    this.lineNumber = 1,
    this.interactive = true,
    this.phoneLayout = false,
    required this.pv,
    required this.fen,
    required this.onPlayUci,
    this.playOwner,
    this.formatSan,
    this.formattedSan,
  });

  final BoardPv pv;
  final int lineNumber;
  final bool phoneLayout;
  final bool interactive;
  final String fen;
  final void Function(String uci)? onPlayUci;
  final Object? playOwner;
  final Future<List<String>> Function(Map<String, String>)? formatSan;
  final List<String>? formattedSan;

  @override
  State<_PvLine> createState() => _PvLineState();
}

class _PvLineState extends State<_PvLine> {
  final GlobalKey _lineAnchorKey = GlobalKey();
  bool _hovered = false;
  bool _expanded = false;
  int? _hoveredTokenIndex;
  String? _cachedFen;
  String? _cachedMoves;
  String? _cachedFirstUci;
  BoardPv? _displayPv;
  String _cachedDisplayLine = '';
  List<_PvToken> _cachedTokens = const <_PvToken>[];
  Timer? _formatTimer;
  bool _formatInFlight = false;
  int _formatGeneration = 0;
  int _playOwnerGeneration = 0;

  static final RegExp _pvWhitespace = RegExp(r'\s+');

  @override
  void initState() {
    super.initState();
    _refreshCachedLine();
  }

  @override
  void didUpdateWidget(covariant _PvLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Expansion belongs only to this position/game, not the next target.
    // A new PV at the same target must not undo the user's expansion.
    if (oldWidget.fen != widget.fen ||
        oldWidget.playOwner != widget.playOwner) {
      _expanded = false;
    }
    if (oldWidget.fen != widget.fen ||
        oldWidget.playOwner != widget.playOwner ||
        oldWidget.interactive != widget.interactive ||
        (oldWidget.onPlayUci == null) != (widget.onPlayUci == null)) {
      _playOwnerGeneration += 1;
    }
    if (_cachedFen == widget.fen && _displayPv?.moves == widget.pv.moves) {
      _displayPv = widget.pv;
    }
    if (oldWidget.fen != widget.fen || oldWidget.pv.moves != widget.pv.moves) {
      _refreshCachedLine();
      if (oldWidget.fen != widget.fen || _cachedTokens.isEmpty) {
        _hoveredTokenIndex = null;
      }
    } else if (_hoveredTokenIndex != null &&
        _hoveredTokenIndex! >= _cachedTokens.length) {
      _hoveredTokenIndex = null;
    }
  }

  void _refreshCachedLine() {
    final moves = widget.pv.moves;
    final parts =
        moves.split(_pvWhitespace).where((s) => s.trim().isNotEmpty).toList();
    // Retain one coherent formatted reading only within the same position.
    // Never flash the incoming raw UCI while the isolate prepares its SAN.
    if (_cachedFen != widget.fen || parts.isEmpty) {
      _cachedTokens = const <_PvToken>[];
      _cachedDisplayLine = 'Formatting…';
      _displayPv = null;
    }
    _cachedFen = widget.fen;
    _cachedMoves = moves;
    _cachedFirstUci = parts.isEmpty ? null : parts.first.trim();
    _formatGeneration += 1;
    final labels = widget.formattedSan;
    if (labels != null && parts.isNotEmpty) {
      _cacheFormattedLine(labels, moves, widget.pv);
    } else if (parts.isNotEmpty) {
      _scheduleFormat();
    }
  }

  void _scheduleFormat() {
    // Engine info can arrive many times per second. Keep one pending request
    // per row and format the latest line, without blocking a Flutter frame.
    _formatTimer ??= Timer(const Duration(milliseconds: 120), () {
      _formatTimer = null;
      if (_formatInFlight) return;
      unawaited(_formatCurrentLine());
    });
  }

  Future<void> _formatCurrentLine() async {
    _formatInFlight = true;
    final generation = _formatGeneration;
    final fen = _cachedFen!;
    final moves = _cachedMoves!;
    try {
      final input = <String, String>{'fen': fen, 'moves': moves};
      final labels =
          await (widget.formatSan?.call(input) ??
              formatEnginePvSanForDisplay(input));
      if (!mounted || generation != _formatGeneration) return;
      // Invalid input/failed conversion must not expose a raw-coordinate line.
      if (labels.isEmpty ||
          labels.any((label) => _kEngineRawUciPattern.hasMatch(label))) {
        return;
      }
      setState(() => _cacheFormattedLine(labels, moves, widget.pv));
    } catch (_) {
      // Keep the last coherent SAN reading (or the initial placeholder).
    } finally {
      _formatInFlight = false;
      if (mounted &&
          generation != _formatGeneration &&
          _cachedFirstUci != null) {
        _scheduleFormat();
      }
    }
  }

  void _cacheFormattedLine(List<String> labels, String moves, BoardPv pv) {
    final ucis = moves
        .split(_pvWhitespace)
        .where((move) => move.isNotEmpty)
        .toList(growable: false);
    _cachedTokens = <_PvToken>[
      for (var i = 0; i < labels.length && i < ucis.length; i++)
        _PvToken(
          san: labels[i],
          uci: ucis[i],
          ucisUpTo: List<String>.unmodifiable(ucis.take(i + 1)),
        ),
    ];
    _cachedDisplayLine = _cachedTokens.map((token) => token.san).join(' ');
    _displayPv = BoardPv(
      evaluation: pv.evaluation,
      mate: pv.mate,
      moves: _cachedTokens.map((token) => token.uci).join(' '),
    );
    _hoveredTokenIndex = null;
  }

  /// First UCI move of the line. The bar's `pv.moves` is a space-
  /// separated UCI string ("e2e4 e7e5 g1f3 …"); the first token is what
  /// gets played when the user clicks the row.
  String? get _firstUci {
    return _cachedTokens.isEmpty ? null : _cachedTokens.first.uci;
  }

  @override
  void dispose() {
    _formatTimer?.cancel();
    super.dispose();
  }

  Future<void> _showContextMenu(Offset globalPos) async {
    if (_displayPv == null) return;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final firstUci = _firstUci;
    final fen = widget.fen;
    final ownerGeneration = _playOwnerGeneration;
    final sanLine = _cachedDisplayLine;
    final uciLine = _displayPv!.moves;
    final selected = await showMenu<_PvAction>(
      context: context,
      color: context.chessColors.panel,
      position: RelativeRect.fromLTRB(
        globalPos.dx,
        globalPos.dy,
        overlay.size.width - globalPos.dx,
        overlay.size.height - globalPos.dy,
      ),
      items: [
        if (firstUci != null && widget.onPlayUci != null)
          const PopupMenuItem<_PvAction>(
            value: _PvAction.play,
            child: _MenuRow(
              icon: Icons.play_arrow_rounded,
              label: 'Play this move',
            ),
          ),
        const PopupMenuItem<_PvAction>(
          value: _PvAction.copySan,
          child: _MenuRow(icon: Icons.copy_rounded, label: 'Copy SAN line'),
        ),
        const PopupMenuItem<_PvAction>(
          value: _PvAction.copyFirst,
          child: _MenuRow(
            icon: Icons.first_page_rounded,
            label: 'Copy first move',
          ),
        ),
        const PopupMenuItem<_PvAction>(
          value: _PvAction.copyUci,
          child: _MenuRow(
            icon: Icons.format_quote_rounded,
            label: 'Copy UCI line',
          ),
        ),
      ],
    );
    if (!mounted || selected == null) return;
    switch (selected) {
      case _PvAction.play:
        if (mounted &&
            widget.interactive &&
            widget.fen == fen &&
            _playOwnerGeneration == ownerGeneration &&
            firstUci != null) {
          widget.onPlayUci?.call(firstUci);
        }
      case _PvAction.copySan:
        await Clipboard.setData(ClipboardData(text: sanLine));
      case _PvAction.copyFirst:
        if (firstUci != null) {
          await Clipboard.setData(ClipboardData(text: firstUci));
        }
      case _PvAction.copyUci:
        await Clipboard.setData(ClipboardData(text: uciLine));
    }
  }

  void _previewToken(int index) {
    if (index < 0 || index >= _cachedTokens.length) return;
    if (_hoveredTokenIndex == index) return;
    setState(() => _hoveredTokenIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    // A score-only update can be shown immediately when its moves are already
    // formatted; otherwise the score remains paired with the visible old PV.
    final displayPv =
        _displayPv != null &&
                _cachedFen == widget.fen &&
                _displayPv!.moves == widget.pv.moves
            ? widget.pv
            : _displayPv;
    final score =
        displayPv == null
            ? '—'
            : _formatScore(displayPv.evaluation, displayPv.mate);
    final isAdvantage =
        (displayPv?.mate ?? 0) > 0 || (displayPv?.evaluation ?? 0) > 0.05;
    final scoreColor =
        (displayPv?.mate ?? 0) != 0
            ? context.chessColors.accent
            : (isAdvantage
                ? context.chessColors.foreground
                : ((displayPv?.evaluation ?? 0) < -0.05
                    ? context.chessColors.error
                    : context.chessColors.secondary));

    if (_cachedFen != widget.fen || _cachedMoves != widget.pv.moves) {
      _refreshCachedLine();
    }
    final displayLine = _cachedDisplayLine;

    final clickable = widget.onPlayUci != null && _firstUci != null;

    final movesUpToHover =
        (_hoveredTokenIndex == null ||
                _hoveredTokenIndex! >= _cachedTokens.length)
            ? const <String>[]
            : _cachedTokens[_hoveredTokenIndex!].ucisUpTo;

    void toggleLine() => setState(() => _expanded = !_expanded);
    final action = _expanded ? 'Collapse engine line' : 'Expand engine line';
    final chevron = DesktopTooltip(
      message: action,
      child: Icon(
        _expanded
            ? Icons.keyboard_arrow_down_rounded
            : Icons.chevron_right_rounded,
        size: widget.phoneLayout ? 20 : 16,
        color: context.chessColors.secondary,
      ),
    );

    final body = KeyedSubtree(
      key: _lineAnchorKey,
      // Fill and border fade on the same hover spring as the row scale
      // below instead of snapping under a gliding scale.
      child: SingleMotionBuilder(
        value: _hovered ? 1.0 : 0.0,
        motion: DesktopMotion.hover,
        builder: (context, hv, child) {
          final h = hv.clamp(0.0, 1.0);
          return Container(
            padding:
                widget.phoneLayout
                    ? const EdgeInsets.symmetric(horizontal: 3, vertical: 2)
                    : const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
            decoration: BoxDecoration(
              color: context.chessColors.hover.withValues(
                alpha: kBlack3Color.a * h,
              ),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: context.chessColors.accent.withValues(alpha: 0.4 * h),
              ),
            ),
            child: child,
          );
        },
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              // Grows with enlarged text, so the score stays on one line.
              width: (widget.phoneLayout ? 43 : 56) * webTextGrowth(context),
              child: Text(
                score,
                style: TextStyle(
                  color: scoreColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child:
                  _cachedTokens.isEmpty
                      ? Text(
                        displayLine,
                        maxLines: _expanded ? 4 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      )
                      : _PvTokensLine(
                        tokens: _cachedTokens,
                        expanded: _expanded,
                        onPreviewToken: _previewToken,
                      ),
            ),
            const SizedBox(width: 4),
            if (widget.phoneLayout)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: toggleLine,
                child: chevron,
              )
            else
              DesktopKeyboardAction(
                label: '$action ${widget.lineNumber}',
                focusRingRadius: 4,
                onPress: widget.interactive ? toggleLine : null,
                child: SizedBox.square(
                  dimension: 24,
                  child: Center(child: chevron),
                ),
              ),
          ],
        ),
      ),
    );

    final preview = MoveHoverPreview(
      startingFen: widget.fen,
      movesUpToHover: movesUpToHover,
      enabled:
          widget.interactive &&
          _hovered &&
          _hoveredTokenIndex != null &&
          _cachedTokens.isNotEmpty,
      placement: MoveHoverPreviewPlacement.engineLine,
      placementAnchorKey: _lineAnchorKey,
      child: body,
    );

    // Subtle hover scale on PV rows (1.005) — too tiny to be a
    // distraction during the engine's high-frequency updates, but enough
    // to make the row feel like a real button when the user mouses
    // toward it. We don't track press here — these rows update many
    // times a second, and a press-down spring would conflict with the
    // ongoing redraws.
    return IgnorePointer(
      ignoring: !widget.interactive,
      child: ClickCursor(
        enabled: clickable,
        child: MouseRegion(
          onEnter: (_) {
            if (scrollHoverSuppressed) return;
            setState(() {
              _hovered = true;
              _hoveredTokenIndex ??= _cachedTokens.isEmpty ? null : 0;
            });
          },
          onHover: (_) {
            if (scrollHoverSuppressed) return;
            if (!_hovered ||
                (_hoveredTokenIndex == null && _cachedTokens.isNotEmpty)) {
              setState(() {
                _hovered = true;
                _hoveredTokenIndex ??= _cachedTokens.isEmpty ? null : 0;
              });
            }
          },
          onExit: (_) {
            if (_hovered || _hoveredTokenIndex != null) {
              setState(() {
                _hovered = false;
                _hoveredTokenIndex = null;
              });
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: clickable ? () => widget.onPlayUci!(_firstUci!) : null,
            onSecondaryTapUp:
                (details) => _showContextMenu(details.globalPosition),
            child: SingleMotionBuilder(
              value: clickable && _hovered ? 1.005 : 1.0,
              motion: DesktopMotion.hover,
              // Rasterize only while the scale is off rest: PV rows repaint
              // many times a second during analysis, so an image-filter
              // layer left on at rest would re-rasterize every update.
              builder:
                  (context, scale, child) => Transform.scale(
                    scale: scale,
                    filterQuality:
                        (scale - 1.0).abs() < 0.0001
                            ? null
                            : FilterQuality.medium,
                    child: child,
                  ),
              child: preview,
            ),
          ),
        ),
      ),
    );
  }
}

/// Tiny chip showing the current Stockfish search depth next to the
/// evaluation score. Lives in the side panel only — never on the board
/// surface — so analysis output stays out of the playing surface (#461).
class _DepthChip extends StatelessWidget {
  const _DepthChip({required this.depth, required this.isEvaluating});

  final int depth;
  final bool isEvaluating;

  static const double _height = 28;
  static const double _minWidth = 28;
  static const double _padding = 6;
  static const TextStyle _style = TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.4,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static String? _label(int depth, bool isEvaluating) {
    if (depth <= 0 && !isEvaluating) return null;
    final visible = depth.clamp(0, 99).toInt();
    return visible > 0 ? 'd$visible' : '…';
  }

  /// The chip's width, or 0 when it shows nothing.
  static double widthOf(
    BuildContext context, {
    required int depth,
    required bool isEvaluating,
  }) {
    final label = _label(depth, isEvaluating);
    if (label == null) return 0;
    final width = desktopTextLineWidth(context, label, _style) + 2 * _padding;
    return width < _minWidth ? _minWidth : width;
  }

  @override
  Widget build(BuildContext context) {
    final label = _label(depth, isEvaluating);
    if (label == null) {
      return const SizedBox.shrink();
    }
    // Web unboxed readout: no chip edge or fill, just the depth in the row's
    // quiet ink. Kept at 28px so the header never shifts when it appears.
    return Container(
      height: _height,
      constraints: const BoxConstraints(minWidth: _minWidth),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: _padding),
      child: Text(
        label,
        style: _style.copyWith(
          // Still a step below the score beside it.
          color:
              isEvaluating
                  ? context.chessColors.secondary
                  : context.chessColors.muted,
        ),
      ),
    );
  }
}

class _EnginePictureInPictureButton extends StatelessWidget {
  const _EnginePictureInPictureButton({
    required this.selected,
    required this.onPress,
  });

  final bool selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final tooltip =
        selected ? 'Close picture in picture' : 'Open picture in picture';
    return DesktopHeaderIconButton(
      message: tooltip,
      icon: Icons.picture_in_picture_alt_rounded,
      selected: selected,
      unboxed: true,
      onPress: onPress,
    );
  }
}

enum _PvAction { play, copySan, copyFirst, copyUci }

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: context.chessColors.secondary),
        const SizedBox(width: 10),
        Text(
          label,
          style: TextStyle(color: context.chessColors.foreground, fontSize: 13),
        ),
      ],
    );
  }
}

/// One-tap on/off toggle for engine analysis. Maps to the same
/// `showEngineAnalysis` switch the gear popover exposes, but lives where
/// users actually look for an engine switch — right next to the eval read-
/// out. Single global Stockfish process; toggling here pauses/resumes the
/// search for whichever board tab is focused (#461).
class _EngineQuickToggle extends ConsumerWidget {
  const _EngineQuickToggle({required this.enabled, required this.master});

  final bool enabled;
  final bool master;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DesktopHeaderIconButton(
      message:
          master
              ? (enabled ? 'Pause all analysis' : 'Resume analysis')
              : (enabled ? 'Pause engine' : 'Resume engine'),
      icon:
          enabled
              ? Icons.power_settings_new_rounded
              : Icons.power_settings_new_outlined,
      selected: enabled,
      unboxed: true,
      onPress: () {
        (enabled ? WebEvent.engineDisable : WebEvent.engineEnable).track(
          WebPlacement.board,
        );
        if (!enabled) WebEvent.analysisStart.track(WebPlacement.board);
        if (master) {
          ref
              .read(boardAnalysisPreferencesProvider.notifier)
              .setPaused(enabled);
        } else {
          ref
              .read(engineSettingsProviderNew.notifier)
              .toggleEngineAnalysis(!enabled);
        }
      },
    );
  }
}

class _EngineStatusMessage extends StatelessWidget {
  const _EngineStatusMessage(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.chessColors.panel,
      padding: const EdgeInsets.all(16),
      alignment: Alignment.topLeft,
      child: Text(
        message,
        style: TextStyle(
          color: context.chessColors.secondary,
          fontSize: 12,
          height: 1.4,
        ),
      ),
    );
  }
}

/// Per-token PV line model. Cached on `_PvLineState` and used by
/// [_PvTokensLine] so the hover preview can replay the cumulative line
/// without recomputing dartchess on every pointer move.
class _PvToken {
  const _PvToken({
    required this.san,
    required this.uci,
    required this.ucisUpTo,
  });

  final String san;
  final String uci;
  final List<String> ucisUpTo;
}

/// Renders the PV move list as a Wrap of SAN chips. Hovering a token updates
/// the row-owned preview without dispatching [onPlayUci].
class _PvTokensLine extends StatelessWidget {
  const _PvTokensLine({
    required this.tokens,
    required this.expanded,
    required this.onPreviewToken,
  });

  final List<_PvToken> tokens;
  final bool expanded;
  final ValueChanged<int> onPreviewToken;

  static const _spacing = 5.0;
  static TextStyle _style(BuildContext context) => TextStyle(
    color: context.chessColors.secondary,
    fontSize: 12,
    height: 1.35,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  @override
  Widget build(BuildContext context) {
    final children = [
      for (var i = 0; i < tokens.length; i++)
        MouseRegion(
          onEnter: (_) {
            if (!scrollHoverSuppressed) onPreviewToken(i);
          },
          child: Text(tokens[i].san, style: _style(context)),
        ),
    ];
    final line = Wrap(
      spacing: _spacing,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );

    if (expanded) return line;
    return SizedBox(
      height: math.max(18, webTextLineHeight(context, 12, 1.35)),
      child: ClipRect(child: line),
    );
  }
}

String _formatScore(double? evaluation, int? mate) {
  if (mate != null) {
    return mate > 0 ? '#$mate' : '#$mate';
  }
  if (evaluation == null) {
    return '—';
  }
  // Treat near-zero as exactly zero for display stability.
  final value = evaluation.abs() < 0.05 ? 0.0 : evaluation;
  if (value == 0.0) return '0.00';
  final sign = value > 0 ? '+' : '';
  return '$sign${value.toStringAsFixed(2)}';
}
