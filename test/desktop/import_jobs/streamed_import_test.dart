import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/models/player_download_preferences.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/services/import_jobs/import_job_model.dart';
import 'package:chessever/desktop/services/import_jobs/pgn_stream_splitter.dart';
import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/operation_cancellation.dart';
import 'package:chessever/desktop/services/player_workspace_repository.dart';
import 'package:chessever/desktop/state/import_jobs.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';

String _game(int i) =>
    '[Event "Rated blitz game"]\n'
    '[Site "https://lichess.org/g${i.toString().padLeft(7, '0')}"]\n'
    '[Date "2026.01.02"]\n'
    '[White "alpha"]\n[Black "opponent$i"]\n[Result "1-0"]\n\n'
    '1. e4 e5 2. Nf3 Nc6 1-0\n';

List<int> _pgn(int count) =>
    utf8.encode([for (var i = 0; i < count; i++) _game(i)].join('\n'));

/// Serves the body in 8 KB chunks; [failAfterBytes] cuts the connection.
Stream<List<int>> _body(List<int> bytes, {int? failAfterBytes}) async* {
  for (var i = 0; i < bytes.length; i += 8192) {
    if (failAfterBytes != null && i >= failAfterBytes) {
      throw const SocketException('Connection reset by peer');
    }
    final end = i + 8192 > bytes.length ? bytes.length : i + 8192;
    yield bytes.sublist(i, end);
    await Future<void>.delayed(Duration.zero);
  }
}

class _Repository extends PlayerWorkspaceRepository {
  _Repository(this.root) : super(supportDirectory: () async => root);

  final Directory root;
  PlayerWorkspaceSnapshot snapshot = const PlayerWorkspaceSnapshot();
  List<int> bytes = const [];
  int gameCount = 0;
  String etag = '"v1"';
  bool full = false;
  int? failAfterBytes;
  final sinceRequests = <int?>[];

  @override
  Future<PlayerWorkspaceSnapshot> loadSnapshot() async => snapshot;

  @override
  Future<void> saveSnapshot(PlayerWorkspaceSnapshot snapshot) async {
    this.snapshot = snapshot;
  }

  @override
  Future<PlayerWorkspaceDownloadedPgn> downloadLichessGames({
    required String username,
    int? sinceMs,
    PlayerDownloadPreferences preferences = const PlayerDownloadPreferences(),
    bool forceRefresh = false,
    int? expectedGameCount,
    PlayerWorkspaceProgress? onProgress,
    OperationCancellationToken? cancellationToken,
  }) async {
    sinceRequests.add(sinceMs);
    final cut = failAfterBytes;
    failAfterBytes = null;
    return PlayerWorkspaceDownloadedPgn(
      source: PlayerWorkspaceSource.lichess,
      pgn: '',
      body: _body(bytes, failAfterBytes: cut),
      etag: etag,
      gameCount: gameCount,
      replaceExistingSource: full,
    );
  }

  @override
  Future<PlayerWorkspaceImportResult> rebuildCombinedDatabase({
    required LocalChessDatabaseRepository localRepository,
    required String playerId,
    required String playerName,
    String? playerFideId,
    required Iterable<String> sourcePaths,
    Iterable<PlayerWorkspaceCombinedSource> sources =
        const <PlayerWorkspaceCombinedSource>[],
    required Iterable<String> playerAliases,
    bool invalidateExistingCache = false,
    PlayerWorkspaceProgress? onProgress,
    OperationCancellationToken? cancellationToken,
  }) async {
    return PlayerWorkspaceImportResult(
      path: '${root.path}/combined.pgn',
      stats: const PlayerWorkspaceImportStats(gameCount: 0),
    );
  }
}

class _MemoryStore extends ImportJobStore {
  ImportJobsFile file = const ImportJobsFile();

  @override
  Future<ImportJobsFile> read() async => file;

  @override
  Future<void> write(ImportJobsFile file) async {
    this.file = ImportJobsFile.fromJson(file.toJson());
  }
}

void main() {
  late Directory temp;
  late _Repository repository;
  late PlayerWorkspaceNotifier workspace;
  late ImportJobsNotifier jobs;
  late _MemoryStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('streamed-import-');
    repository = _Repository(temp);
    workspace = PlayerWorkspaceNotifier(
      workspaceRepository: repository,
      gamebaseRepository: GamebaseRepository(Dio()),
      localRepository: LocalChessDatabaseRepository(
        database: () => throw StateError('No local database work expected'),
      ),
    );
    await workspace.load();
    await workspace.addManualPlayer('Prep Target');
    await workspace.selectPlayer(workspace.state.players.single.id);
    await workspace.attachFetchedAccounts(const [
      PlayerWorkspaceAccount(
        source: PlayerWorkspaceSource.lichess,
        username: 'alpha',
        availableGameCount: 2500,
      ),
    ]);
    store = _MemoryStore();
    jobs = ImportJobsNotifier(
      store: store,
      runner: WorkspaceImportJobRunner(workspace, () => workspace.state),
      jitter: () => 0,
      resumeDelay: const Duration(hours: 1),
    );
    workspace.importReporter = jobs;
  });

  tearDown(() async {
    jobs.dispose();
    workspace.dispose();
    await temp.delete(recursive: true);
  });

  PlayerWorkspaceAccount account() =>
      workspace.state.players.single.account(PlayerWorkspaceSource.lichess)!;

  Future<List<String>> fileGames() async =>
      splitPgnText(await File(account().pgnPath!).readAsString());

  test('batches land in the library as they commit', () async {
    repository
      ..bytes = _pgn(2500)
      ..gameCount = 2500;
    final counts = <int>[];
    workspace.addListener((state) {
      final lichess = state.players.single.account(
        PlayerWorkspaceSource.lichess,
      );
      if (lichess != null && lichess.gameCount > 0) {
        if (counts.isEmpty || counts.last != lichess.gameCount) {
          counts.add(lichess.gameCount);
        }
      }
    }, fireImmediately: false);

    await workspace.syncAccount(account());

    expect(counts.first, 1000, reason: 'the first batch is readable early');
    expect(counts.last, 2500);
    expect(await fileGames(), hasLength(2500));
    final task = jobs.state.jobs.single.tasks.single;
    expect(task.phase, ImportPhase.done);
    expect(task.cursor.gamesConsumed, 2500);
    expect(task.cursor.etag, '"v1"');
    expect(task.counts.committed, 2500);
  });

  test('a cut connection resumes by count against the same ETag', () async {
    final bytes = _pgn(2500);
    repository
      ..bytes = bytes
      ..gameCount = 2500
      ..failAfterBytes = bytes.length * 3 ~/ 5;

    await workspace.syncAccount(account());

    var task = jobs.state.open.single.tasks.single;
    expect(task.phase, ImportPhase.paused, reason: 'a transient wait');
    expect(task.cursor.gamesConsumed, 1000, reason: 'one batch is on disk');
    expect(await fileGames(), hasLength(1000));

    await jobs.tryNow(jobs.state.open.single.id, task.accountKey);

    expect(repository.sinceRequests, [null, null], reason: 'same request');
    task = jobs.state.jobs.single.tasks.single;
    expect(task.phase, ImportPhase.done);
    final games = await fileGames();
    expect(games, hasLength(2500));
    expect(games.map(importGameKey).toSet(), hasLength(2500));
  });

  test('a new snapshot reads again and dedupe keeps one copy', () async {
    final bytes = _pgn(2500);
    repository
      ..bytes = bytes
      ..gameCount = 2500
      ..failAfterBytes = bytes.length ~/ 2;
    await workspace.syncAccount(account());
    final key = jobs.state.open.single.tasks.single.accountKey;
    repository
      ..etag = '"v2"'
      ..bytes = _pgn(2600)
      ..gameCount = 2600;

    await jobs.tryNow(jobs.state.open.single.id, key);

    final games = await fileGames();
    expect(games, hasLength(2600));
    expect(games.map(importGameKey).toSet(), hasLength(2600));
  });

  test('a full snapshot replaces through a staging file', () async {
    repository
      ..bytes = _pgn(300)
      ..gameCount = 300;
    await workspace.syncAccount(account());
    expect(await fileGames(), hasLength(300));

    repository
      ..full = true
      ..etag = '"v3"'
      ..bytes = _pgn(120)
      ..gameCount = 120;
    await workspace.syncAccount(account());

    expect(await fileGames(), hasLength(120));
    expect(await File('${account().pgnPath!}.next.pgn').exists(), isFalse);
    expect(account().gameCount, 120);
  });

  test('a PGN file streams in and resumes at its byte offset', () async {
    final source = File('${temp.path}/games.pgn');
    final bytes = _pgn(2500);
    await source.writeAsBytes(bytes);
    final splitter = PgnStreamSplitter();
    final cut = [...splitter.addBytes(bytes), ...splitter.close()];
    final offset = cut[999].endOffset;

    await workspace.importManualPgnPaths(
      paths: [source.path],
      playerId: workspace.state.players.single.id,
      resumeByteOffset: offset,
    );
    PlayerWorkspaceAccount manual() =>
        workspace.state.players.single.account(PlayerWorkspaceSource.manual)!;
    expect(manual().gameCount, 1500, reason: 'only the rest of the file');

    // The whole file again: dedupe keeps one copy of the 1,500.
    await workspace.importManualPgnPaths(paths: [source.path]);
    final games = splitPgnText(await File(manual().pgnPath!).readAsString());
    expect(games, hasLength(2500));
    expect(games.map(importGameKey).toSet(), hasLength(2500));
    final task = jobs.state.jobs.first.tasks.single;
    expect(task.cursor.byteOffset, bytes.length);
  });
}
