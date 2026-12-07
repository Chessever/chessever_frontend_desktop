import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/services/library_folder_create_guard.dart';
import 'package:chessever/desktop/widgets/library/library_save_to_folder_dialog.dart';
import 'package:chessever/repository/library/models/library_folder.dart';

void main() {
  group('libraryFailedSaveEmptyCloudDatabaseIds', () {
    test('removes the destination databases a zero-row save created', () {
      // The reported failure: the destination database is created first, then
      // the very first batch is rejected as a whole (an impossible date), so
      // nothing was written and the empty node is what refused every retry.
      expect(
        libraryFailedSaveEmptyCloudDatabaseIds(
          createdNodeIds: const <String>['db-1'],
          savedRows: 0,
          localFilesWritten: 0,
        ),
        <String>['db-1'],
      );
      expect(
        libraryFailedSaveEmptyCloudDatabaseIds(
          createdNodeIds: const <String>['db-1', 'db-2'],
          savedRows: 0,
          localFilesWritten: 0,
        ),
        <String>['db-1', 'db-2'],
      );
    });

    test('never removes a database that already received rows', () {
      expect(
        libraryFailedSaveEmptyCloudDatabaseIds(
          createdNodeIds: const <String>['db-1'],
          savedRows: 1,
          localFilesWritten: 0,
        ),
        isEmpty,
      );
      // A save that landed rows in the cloud and then failed locally keeps
      // everything: deleting the database would throw the committed rows away.
      expect(
        libraryFailedSaveEmptyCloudDatabaseIds(
          createdNodeIds: const <String>['db-1'],
          savedRows: 250,
          localFilesWritten: 1,
        ),
        isEmpty,
      );
    });

    test('a local write also keeps the destination database', () {
      expect(
        libraryFailedSaveEmptyCloudDatabaseIds(
          createdNodeIds: const <String>['db-1'],
          savedRows: 0,
          localFilesWritten: 3,
        ),
        isEmpty,
      );
    });

    test('nothing created means nothing to remove', () {
      expect(
        libraryFailedSaveEmptyCloudDatabaseIds(
          createdNodeIds: const <String>[],
          savedRows: 0,
          localFilesWritten: 0,
        ),
        isEmpty,
        reason: 'a failure before any node was created must not delete '
            'anything',
      );
    });
  });

  group('librarySaveToleratesOwnCloudName', () {
    test('a node the save did not create is still a clash', () {
      final existing = _folder(id: 'pre-existing', name: 'MY Games');

      expect(
        librarySaveToleratesOwnCloudName(
          clash: existing,
          ownNodeIds: const <String>{'created'},
        ),
        isFalse,
      );
    });

    test('the dialog\u2019s own failed-save database is not a clash', () {
      final own = _folder(id: 'created', name: 'MY Games');

      expect(
        librarySaveToleratesOwnCloudName(
          clash: own,
          ownNodeIds: const <String>{'created'},
        ),
        isTrue,
        reason: 'a retry fills that database instead of creating a duplicate',
      );
      expect(
        librarySaveToleratesOwnCloudName(
          clash: own,
          ownNodeIds: const <String>{'created-and-removed'},
        ),
        isFalse,
        reason: 'only the ids the dialog really owns are tolerated',
      );
      expect(
        librarySaveToleratesOwnCloudName(
          clash: null,
          ownNodeIds: const <String>{'created'},
        ),
        isTrue,
      );
    });
  });
}


LibraryFolder _folder({required String id, required String name}) {
  return LibraryFolder(
    id: id,
    userId: 'user',
    name: name,
    color: '#0FB4E5',
    icon: 'database',
    orderIndex: 0,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    nodeType: kLibraryNodeTypeDatabase,
  );
}
