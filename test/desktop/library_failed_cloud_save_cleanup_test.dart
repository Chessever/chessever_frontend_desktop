import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/widgets/library/library_save_to_folder_dialog.dart';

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

  });

}

