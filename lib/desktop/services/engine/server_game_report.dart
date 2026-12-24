/// Whole-game reports produced by the `chessever-analysis` Worker.
///
/// The service runs the *same* classifier this app runs — its
/// `container/dart/lib/vendor/` is a checksummed copy of this repo's own files,
/// on Stockfish 18 at the same depth, with the same book lookups. The desktop
/// fallback runs its bundled Stockfish 19, so server reports use the
/// same classifier and search configuration but can have different numerical
/// evaluations than an offline run.
///
/// The engine path stays in place and is what runs if this is unavailable. That
/// is deliberate: a review that cannot run offline is a worse app than one that
/// analyses locally, so the server is an accelerator, never a dependency.
library;

import 'dart:async';
import 'dart:convert';

import 'package:chessever/desktop/services/desktop_env.dart';
import 'package:chessever/desktop/services/engine/game_analysis_report.dart';
import 'package:chessever/desktop/services/toby/toby_performance.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Where the analysis Worker lives when nothing overrides it.
///
/// This is a different Worker from the one behind
/// `CHESSEVER_CLOUDFLARE_API_BASE`, which serves GIF export and has no
/// `/v1/reports` route. Pointing one at the other reaches a live service that
/// 404s every report, so the two bases stay separate keys.
const String kAnalysisApiBaseDefault =
    'https://chessever-analysis.young-sun-69a8.workers.dev';

/// The analysis Worker this build talks to.
///
/// Overridable so a build can point at a preview deployment without a code
/// change: `--dart-define=ANALYSIS_API_BASE=http://127.0.0.1:8787` for a
/// release, or an `ANALYSIS_API_BASE=` line in the repo-local `.env` for a
/// debug run. Going through [DesktopEnv] rather than a bare
/// `String.fromEnvironment` is what makes the debug override work at all, and
/// it is the same map the release `--verify-release-env` probe reads.
String resolveAnalysisApiBase() {
  final configured = DesktopEnv.maybeGet('ANALYSIS_API_BASE')?.trim();
  if (configured == null || configured.isEmpty) return kAnalysisApiBaseDefault;
  return configured;
}

/// A server report could not be produced.
///
/// Always carries a message fit to show a user, because every one of these ends
/// up either in the report panel or in a decision to fall back to the engine.
class ServerGameReportException implements Exception {
  const ServerGameReportException(this.message, {this.code});

  final String message;

  /// The Worker's machine-readable `error` / `errorCode`, when it sent one.
  final String? code;

  @override
  String toString() => 'ServerGameReportException($code): $message';
}

/// Runs a whole-game report on the server and reports progress as it goes.
class ServerGameReportClient {
  /// [accessToken] replaces the Supabase session lookup, so a test can reach
  /// the request code without initialising Supabase.
  ServerGameReportClient({
    http.Client? httpClient,
    String? baseUrl,
    String? Function()? accessToken,
  }) : _http = httpClient ?? http.Client(),
       _baseUrl = _trimSlash(baseUrl ?? resolveAnalysisApiBase()),
       _readAccessToken = accessToken ?? _accessToken;

  final http.Client _http;
  final String _baseUrl;
  final String? Function() _readAccessToken;

  /// The wait before the next poll, [sinceCreated] after the job was created.
  ///
  /// Most reports are ready within seconds, so every moment between polls is
  /// time the reader waits for a report that is already there. A long one
  /// gains nothing from a tight poll.
  static Duration pollDelay(Duration sinceCreated) => switch (sinceCreated) {
    < const Duration(seconds: 8) => const Duration(milliseconds: 300),
    < const Duration(seconds: 60) => const Duration(milliseconds: 750),
    _ => const Duration(seconds: 2),
  };

  /// How many polls in a row may go unanswered. The report goes on without
  /// them, and giving up costs the reader minutes of analysis on this device.
  static const int maxFailedPolls = 5;

  /// A status answer is tiny, so one that takes this long is lost.
  static const Duration pollTimeout = Duration(seconds: 5);

  /// A stalled request must not bypass [overallTimeout] by never returning to
  /// the polling loop. The request endpoints only enqueue, read status, or
  /// fetch an already-computed result, so twenty seconds is ample and leaves
  /// the controller free to use its local-engine fallback.
  static const Duration requestTimeout = Duration(seconds: 20);

  /// Ceiling on one report, matching the Workflow's own 30-minute step timeout.
  static const Duration overallTimeout = Duration(minutes: 30);

  static String _trimSlash(String value) =>
      value.endsWith('/') ? value.substring(0, value.length - 1) : value;

  static String? _accessToken() {
    try {
      final token = Supabase.instance.client.auth.currentSession?.accessToken;
      return (token == null || token.isEmpty) ? null : token;
    } catch (_) {
      // Supabase not initialised (tests, or a build without it).
      return null;
    }
  }

  Map<String, String> _headers(String token) => {
    'content-type': 'application/json',
    'accept': 'application/json',
    'authorization': 'Bearer $token',
  };

  /// Analyses [game] on the server and returns the finished report.
  ///
  /// [onProgress] receives the Worker's own fraction and message. [isCancelled]
  /// is polled between requests so a user who leaves the tab stops the wait
  /// immediately — the job itself keeps running server-side and its result stays
  /// cached, so coming back is free rather than a second analysis.
  ///
  /// [gameId] is the Supabase `games.id` of the database game [game] was opened
  /// from, when there is one. The Worker checks it names this same game and
  /// then stores the finished report on it, so every other viewer gets the
  /// report without asking. See [reportableGameId] for what is sent.
  Future<GameAnalysisReport> analyze(
    ChessGame game, {
    String? gameId,
    int? whiteRating,
    int? blackRating,
    void Function(double progress, String message)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final token = _readAccessToken();
    if (token == null) {
      throw const ServerGameReportException(
        'Sign in to run Game Analysis on the server.',
        code: 'unauthenticated',
      );
    }

    final job = await _createJob(
      token,
      game: game,
      gameId: gameId,
      whiteRating: whiteRating,
      blackRating: blackRating,
    );

    final deadline = DateTime.now().add(overallTimeout);
    final sinceCreated = Stopwatch()..start();
    var status = job.status;
    var progress = job.progress;
    var message = job.message;
    var failedPolls = 0;

    while (status != 'succeeded') {
      if (isCancelled?.call() ?? false) {
        throw const ServerGameReportException(
          'Analysis cancelled.',
          code: 'cancelled',
        );
      }
      if (status == 'failed') {
        throw ServerGameReportException(
          _failureMessage(job.errorCode ?? 'analysis_failed'),
          code: job.errorCode,
        );
      }
      if (DateTime.now().isAfter(deadline)) {
        throw const ServerGameReportException(
          'The server took too long to analyse this game.',
          code: 'timeout',
        );
      }

      onProgress?.call(progress, message ?? _statusMessage(status));
      // Longer after each dropped poll, so a short outage is waited out.
      await Future<void>.delayed(
        pollDelay(sinceCreated.elapsed) * (failedPolls + 1),
      );

      final _ReportJob polled;
      try {
        polled = await _pollJob(token, job.id);
        failedPolls = 0;
      } on _UnansweredPoll catch (unanswered) {
        if (++failedPolls >= maxFailedPolls) throw unanswered.cause;
        continue;
      }
      status = polled.status;
      progress = polled.progress;
      message = polled.message;
      if (status == 'failed') {
        throw ServerGameReportException(
          _failureMessage(polled.errorCode ?? 'analysis_failed'),
          code: polled.errorCode,
        );
      }
    }

    onProgress?.call(0.99, 'Fetching report…');
    final payload = await _fetchResult(token, job.id);
    return gameAnalysisReportFromServerJson(
      payload,
      game: game,
      whiteRating: whiteRating,
      blackRating: blackRating,
    );
  }

  Future<_ReportJob> _createJob(
    String token, {
    required ChessGame game,
    String? gameId,
    int? whiteRating,
    int? blackRating,
  }) async {
    final databaseGameId = reportableGameId(gameId);
    final response = await _withRequestTimeout(
      _http.post(
        Uri.parse('$_baseUrl/v1/reports'),
        headers: _headers(token),
        body: jsonEncode({
          // The report travels in the PGN in both directions, and this is the
          // same writer Copy PGN uses, so the server parses exactly the game the
          // user is looking at.
          'pgn': exportGameToPgn(game),
          if (databaseGameId != null) 'gameId': databaseGameId,
          if (whiteRating != null) 'whiteRating': whiteRating,
          if (blackRating != null) 'blackRating': blackRating,
        }),
      ),
    );

    if (response.statusCode != 200 && response.statusCode != 202) {
      throw _errorFor(response);
    }
    return _ReportJob.fromJson(_decode(response));
  }

  Future<_ReportJob> _pollJob(String token, String id) async {
    final http.Response response;
    try {
      response = await _http
          .get(Uri.parse('$_baseUrl/v1/reports/$id'), headers: _headers(token))
          .timeout(pollTimeout);
    } catch (error) {
      throw _UnansweredPoll(error);
    }
    if (response.statusCode >= 500 || response.statusCode == 429) {
      throw _UnansweredPoll(_errorFor(response));
    }
    if (response.statusCode != 200) throw _errorFor(response);
    return _ReportJob.fromJson(_decode(response));
  }

  Future<Map<String, dynamic>> _fetchResult(String token, String id) async {
    final response = await _withRequestTimeout(
      _http.get(
        Uri.parse('$_baseUrl/v1/reports/$id/result'),
        headers: _headers(token),
      ),
    );
    if (response.statusCode != 200) throw _errorFor(response);
    return _decode(response);
  }

  Future<http.Response> _withRequestTimeout(Future<http.Response> request) =>
      request.timeout(
        requestTimeout,
        onTimeout:
            () =>
                throw const ServerGameReportException(
                  'The analysis service did not respond in time.',
                  code: 'request_timeout',
                ),
      );

  Map<String, dynamic> _decode(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      // Fall through to the shared error below.
    }
    throw const ServerGameReportException(
      'The analysis service returned something unreadable.',
      code: 'invalid_response',
    );
  }

  ServerGameReportException _errorFor(http.Response response) {
    String? code;
    String? detail;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map) {
        code = decoded['error'] as String?;
        detail = decoded['message'] as String?;
      }
    } catch (_) {
      // A non-JSON body is still a failure; the status code carries it.
    }
    return ServerGameReportException(
      detail ?? _failureMessage(code ?? 'http_${response.statusCode}'),
      code: code,
    );
  }

  String _statusMessage(String status) => switch (status) {
    'queued' => 'Starting the analysis…',
    'analyzing' => 'Analyzing on the server…',
    'storing' => 'Finishing up…',
    _ => 'Analyzing…',
  };

  String _failureMessage(String code) => switch (code) {
    'active_job_limit' =>
      'A report is already running. Wait for it to finish before starting '
          'another.',
    'daily_job_limit' => 'Daily report limit reached. Try again tomorrow.',
    'invalid_token' ||
    'unauthenticated' => 'Sign in to run Game Analysis on the server.',
    'invalid_pgn' => 'This game could not be read by the analysis service.',
    'result_expired' => 'That report has expired. Run it again.',
    _ => 'Server analysis failed.',
  };

  void close() => _http.close();
}

/// The Supabase `games.id` shapes the Worker accepts as a report's `gameId`.
final RegExp _reportableGameId = RegExp(r'^[A-Za-z0-9_.:-]{1,64}$');

/// [id] as it may be sent as a report's `gameId`, or null to leave it out.
///
/// The Worker ignores an id it does not know, so a wrong one is harmless, but
/// an empty or malformed one can never name a game and is not worth sending.
/// Whether [id] is a `games.id` at all is the caller's knowledge, not this
/// function's: a local file or library id can match the pattern too.
String? reportableGameId(String? id) {
  final trimmed = id?.trim();
  if (trimmed == null || !_reportableGameId.hasMatch(trimmed)) return null;
  return trimmed;
}

/// The controller-facing form of [ServerGameReportClient].
///
/// Returns null when no analysis service is configured, which leaves the
/// controller on its local engine path with nothing to fall back from.
///
/// [databaseGameId] answers with the Supabase `games.id` the game on the board
/// was opened from, or null when it was not opened from one. The runner's
/// signature only carries the game itself, whose own id is not that id, so the
/// caller that knows the board's source supplies it here.
GameReportRemoteRunner? serverGameReportRunner({
  ServerGameReportClient Function()? clientFactory,
  String? Function()? databaseGameId,
}) {
  if (resolveAnalysisApiBase().isEmpty) return null;
  final create = clientFactory ?? ServerGameReportClient.new;
  return (
    ChessGame game, {
    int? whiteRating,
    int? blackRating,
    required void Function(double progress, String message) onProgress,
    required bool Function() isCancelled,
  }) async {
    // One client per report, closed when that report ends. A report is a
    // minutes-long operation, so a per-run connection pool costs nothing — and
    // it means no widget or provider has to own an HTTP client's lifetime just
    // to avoid leaking one.
    final client = create();
    try {
      return await client.analyze(
        game,
        // Asked for when the report starts, not when the runner was built, so
        // a tab that has since been bound to another game sends that game's id.
        gameId: databaseGameId?.call(),
        whiteRating: whiteRating,
        blackRating: blackRating,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
    } finally {
      client.close();
    }
  };
}

/// The connection or the server dropped one status request; says nothing about
/// the report itself.
class _UnansweredPoll implements Exception {
  const _UnansweredPoll(this.cause);

  final Object cause;
}

class _ReportJob {
  const _ReportJob({
    required this.id,
    required this.status,
    required this.progress,
    this.message,
    this.errorCode,
  });

  factory _ReportJob.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! String || id.isEmpty) {
      throw const ServerGameReportException(
        'The analysis service did not return a job.',
        code: 'invalid_response',
      );
    }
    return _ReportJob(
      id: id,
      status: json['status'] as String? ?? 'queued',
      progress: (json['progress'] as num?)?.toDouble() ?? 0,
      message: json['message'] as String?,
      errorCode: json['errorCode'] as String?,
    );
  }

  final String id;
  final String status;
  final double progress;
  final String? message;
  final String? errorCode;
}

/// Rebuilds a [GameAnalysisReport] from the Worker's JSON.
///
/// [game] is the local game the report was requested for. Its fingerprint is
/// checked against the one the server computed: everything downstream — the
/// badges, the graph, the export — is keyed on that fingerprint, so a mismatch
/// would silently paint one game's verdicts onto another.
///
/// [whiteRating] and [blackRating] are the ratings the Worker was sent; the
/// report's Toby estimate is kept under them (see
/// [TobyPerformanceMemory.storeFromReport]).
GameAnalysisReport gameAnalysisReportFromServerJson(
  Map<String, dynamic> json, {
  required ChessGame game,
  int? whiteRating,
  int? blackRating,
}) {
  final expected = gameReportFingerprint(game);
  final fingerprint = json['fingerprint'] as String?;
  if (fingerprint != expected) {
    throw const ServerGameReportException(
      'The server analysed a different game.',
      code: 'fingerprint_mismatch',
    );
  }

  final rawMoves = json['moves'];
  final rawPositions = json['positions'];
  if (rawMoves is! List || rawPositions is! List) {
    throw const ServerGameReportException(
      'The analysis service returned an incomplete report.',
      code: 'invalid_response',
    );
  }
  if (rawMoves.length != game.mainline.length ||
      rawPositions.length != game.mainline.length + 1) {
    throw const ServerGameReportException(
      'The analysis service returned a report of the wrong length.',
      code: 'invalid_response',
    );
  }

  final positions = <GameReportPosition>[
    for (final raw in rawPositions.cast<Map<String, dynamic>>())
      GameReportPosition(
        fen: raw['fen'] as String,
        // The wire format carries one line per position — the principal
        // variation — because that is all the graph and the labels need. The
        // alternatives that MultiPV found are already resolved server-side into
        // each move's `bestAlternative`.
        lines: [_lineFromJson(raw['evaluation'])],
        search: _nativeSearchFromJson(raw['search']),
        uncertainty: raw['uncertainty'] as String?,
      ),
  ];

  final moves = <GameReportMove>[
    for (final raw in rawMoves.cast<Map<String, dynamic>>())
      GameReportMove(
        ply: (raw['ply'] as num).toInt(),
        san: raw['san'] as String,
        uci: raw['uci'] as String,
        isWhite: raw['isWhite'] as bool,
        classification: _classificationFromName(raw['classification']),
        evaluation: _lineFromJson(raw['evaluation']),
        bestAlternative: raw['bestAlternative'] as String?,
      ),
  ];

  final accuracy = json['accuracy'] as Map<String, dynamic>? ?? const {};
  final ratings = json['estimatedRating'] as Map<String, dynamic>? ?? const {};
  final generatedAt = DateTime.tryParse(json['generatedAt'] as String? ?? '');

  // Toby's level estimate rides beside the report (the report model is
  // shared with the Worker). The report panel reads it from memory first,
  // when it asks with the same ratings, and saves it with the report.
  final toby = tobyPerformanceFromServerJson(json);
  if (toby != null) {
    tobyPerformanceMemory.storeFromReport(
      expected,
      toby,
      whiteRating: whiteRating,
      blackRating: blackRating,
    );
  }

  return GameAnalysisReport(
    fingerprint: expected,
    positions: List.unmodifiable(positions),
    moves: List.unmodifiable(moves),
    whiteAccuracy: (accuracy['white'] as num?)?.toDouble() ?? 0,
    blackAccuracy: (accuracy['black'] as num?)?.toDouble() ?? 0,
    whiteEstimatedRating: (ratings['white'] as num?)?.toInt(),
    blackEstimatedRating: (ratings['black'] as num?)?.toInt(),
    generatedAt: generatedAt ?? DateTime.now(),
  );
}

/// The report's optional top-level `tobyPerformance` (the Gamebase
/// `/api/toby-performance` 200 body). Null when absent or malformed: the
/// panel then asks Gamebase itself.
TobyPerformance? tobyPerformanceFromServerJson(Map<String, dynamic> json) =>
    TobyPerformance.fromJson(json['tobyPerformance']);

GameReportSearchEvidence? _nativeSearchFromJson(Object? raw) {
  if (raw is! Map ||
      raw['engineId'] is! String ||
      raw['searchId'] is! String ||
      raw['complete'] is! bool) {
    return null;
  }
  return GameReportSearchEvidence(
    engineId: raw['engineId'] as String,
    searchId: raw['searchId'] as String,
    complete: raw['complete'] as bool,
  );
}

GameReportLine _lineFromJson(Object? raw) {
  if (raw is! Map) {
    // A position can arrive with no evaluation: a report built on Lichess's
    // analysis has none for the starting position. Keep it representable rather
    // than throwing: a zero-depth empty line reads as "no information", which
    // is true.
    return const GameReportLine(moves: <String>[], depth: 0);
  }
  return GameReportLine(
    moves: List<String>.unmodifiable(
      (raw['moves'] as List?)?.whereType<String>() ?? const <String>[],
    ),
    depth: (raw['depth'] as num?)?.toInt() ?? 0,
    centipawns: (raw['centipawns'] as num?)?.toInt(),
    mate: (raw['mate'] as num?)?.toInt(),
  );
}

/// Maps the wire name back onto the enum.
///
/// Null is a real value — the algorithm returns it for an ordinary move — so an
/// absent classification is not an error. An *unknown* name is: it means the
/// server is running a classifier with a category this build has never heard
/// of, and silently dropping it would show the move as unremarkable.
GameMoveClassification? _classificationFromName(Object? raw) {
  if (raw == null) return null;
  final name = raw as String;
  for (final value in GameMoveClassification.values) {
    if (value.name == name) return value;
  }
  if (kDebugMode) {
    debugPrint('[ServerGameReport] unknown classification "$name"');
  }
  return null;
}
