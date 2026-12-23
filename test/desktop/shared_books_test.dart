import 'package:chessever/desktop/services/shared_books.dart';
import 'package:chessever/repository/api_utils/api_exceptions.dart';
import 'package:chessever/repository/library/models/library_folder.dart';
import 'package:chessever/screens/library/providers/library_folders_provider.dart'
    show kTwicBookId;
import 'package:flutter_test/flutter_test.dart';

LibraryFolder _folder({
  String id = 'db-1',
  String name = 'Najdorf prep',
  String? parentId,
  bool isSubscribed = false,
  String? shareToken,
}) {
  final now = DateTime.utc(2026, 9, 1);
  return LibraryFolder(
    id: id,
    userId: 'owner-1',
    name: name,
    color: '#0FB4E5',
    icon: 'database',
    orderIndex: 0,
    createdAt: now,
    updatedAt: now,
    parentId: parentId,
    isSubscribed: isSubscribed,
    shareToken: shareToken,
  );
}

void main() {
  group('libraryFolderIsShareable', () {
    test('only an owned root database is shareable', () {
      expect(libraryFolderIsShareable(_folder(), isDatabase: true), isTrue);
      expect(
        libraryFolderIsShareable(_folder(parentId: 'parent'), isDatabase: true),
        isFalse,
        reason: 'nested databases are not shareable',
      );
      expect(
        libraryFolderIsShareable(_folder(), isDatabase: false),
        isFalse,
        reason: 'folders are not shareable',
      );
      expect(
        libraryFolderIsShareable(_folder(isSubscribed: true), isDatabase: true),
        isFalse,
        reason: 'a subscribed book belongs to someone else',
      );
      expect(
        libraryFolderIsShareable(_folder(id: kTwicBookId), isDatabase: true),
        isFalse,
      );
    });
  });

  test('canonical link shape', () {
    expect(
      sharedBookUrl('aB3dE5fG7h'),
      'https://chessever.com/books/aB3dE5fG7h',
    );
  });

  group('addSharedBookToLibrary', () {
    test(
      'a duplicate subscription means it is already in the library',
      () async {
        final outcome = await addSharedBookToLibrary(
          folderId: 'db-1',
          findOwnedFolder: (_) async => null,
          subscribe: (_) async => throw GenericApiException('Duplicate entry'),
        );
        expect(outcome, SharedBookAddOutcome.alreadyInLibrary);
      },
    );

    test('a new subscription is added', () async {
      final subscribed = <String>[];
      final outcome = await addSharedBookToLibrary(
        folderId: 'db-1',
        findOwnedFolder: (_) async => null,
        subscribe: (id) async => subscribed.add(id),
      );
      expect(outcome, SharedBookAddOutcome.added);
      expect(subscribed, ['db-1']);
    });

    test('your own book is never subscribed to', () async {
      var subscribeCalls = 0;
      final outcome = await addSharedBookToLibrary(
        folderId: 'db-1',
        findOwnedFolder: (_) async => _folder(),
        subscribe: (_) async => subscribeCalls++,
      );
      expect(outcome, SharedBookAddOutcome.ownBook);
      expect(subscribeCalls, 0);
    });

    test('other failures still surface', () async {
      await expectLater(
        addSharedBookToLibrary(
          folderId: 'db-1',
          findOwnedFolder: (_) async => null,
          subscribe: (_) async => throw NetworkException('offline'),
        ),
        throwsA(isA<NetworkException>()),
      );
    });
  });
}
