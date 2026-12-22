import 'dart:async';

import 'package:chessever/desktop/panes/library_pane.dart';
import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/local_chess_library.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  test('pending open title never borrows a different preview source label', () {
    expect(localDatabaseWorkspaceTitle(_source('/a.pgn'), '/b.pgn'), 'b.pgn');
  });

  test(
    'closing during a cache lookup cannot resurrect or reselect the tab',
    () async {
      final repository = _PendingRepository();
      final container = ProviderContainer(
        overrides: [
          localChessLibraryProvider.overrideWith(
            (ref) => LocalChessLibraryNotifier(),
          ),
          localChessDatabaseRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      final tabId = openDatabaseWorkspaceTabForContainer(
        container,
        const DatabaseWorkspaceArgs.local(
          localPath: '/missing-large.pgn',
          title: 'Pending',
        ),
      );
      final provider = localDatabaseWorkspaceSourceProvider(
        const LocalDatabaseWorkspaceKey('/missing-large.pgn'),
      );
      final sub = container.listen(provider, (_, __) {});
      final future = container.read(provider.future);
      // Observe errors to make detached asynchronous failure visible to the test.
      final result = future.then<Object>(
        (value) => value,
        onError: (Object error) => error,
      );
      container.read(desktopTabsProvider.notifier).close(tabId);
      final activeAfterClose = container.read(desktopTabsProvider).activeId;
      sub.close();
      await container.pump();
      final source = _source('/missing-large.pgn');
      repository.pending['/missing-large.pgn']!.complete(source);
      expect(
        await result,
        same(source),
        reason: 'completion must not touch a disposed provider ref',
      );
      expect(
        container.read(desktopTabsProvider).tabs.any((tab) => tab.id == tabId),
        isFalse,
      );
      expect(container.read(desktopTabsProvider).activeId, activeAfterClose);
      expect(
        repository.persists,
        0,
        reason: 'closed owner must not start fallback indexing',
      );
    },
  );
}

LocalChessSource _source(String path) => LocalChessSource(
  id: path,
  label: path,
  paths: [path],
  rootPath: '/',
  scannedAt: DateTime(2026),
  root: LocalChessFolderNode.fromChildren(
    name: path,
    path: 'root:$path',
    relativePath: '',
    children: [
      LocalChessFileNode(
        name: path,
        path: path,
        relativePath: path,
        extension: 'pgn',
        sizeBytes: 0,
        status: LocalChessFileStatus.noGames,
        isWritableEmptyDatabase: true,
        games: const [],
      ),
    ],
  ),
);

class _PendingRepository extends LocalChessDatabaseRepository {
  _PendingRepository()
    : super(
        database: () async => throw StateError('No disk database in tests'),
      );
  final pending = <String, Completer<LocalChessSource?>>{};
  int persists = 0;
  @override
  Future<LocalChessSource?> loadFreshSource(
    List<String> paths, {
    String? sourceLabel,
    LocalChessScanProgressSink? onProgress,
  }) {
    final completer = Completer<LocalChessSource?>();
    pending[paths.single] = completer;
    return completer.future;
  }

  @override
  Future<void> persistSource(LocalChessSource source) async {
    persists++;
  }
}
