import 'dart:convert';

import 'package:chessever/desktop/widgets/library/cover_crop_dialog.dart';
import 'package:chessever/desktop/services/library_book_publication.dart';
import 'package:chessever/desktop/widgets/library/image_drop_zone.dart';
import 'package:chessever/desktop/widgets/library/library_book_dialog.dart';
import 'package:chessever/desktop/widgets/library/library_game_videos.dart';
import 'package:chessever/repository/library/models/library_folder.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List? pickedCover;
Uint8List? pickedAuthorPhoto;

class _Publisher implements LibraryBookPublisher {
  @override
  bool get isConfigured => true;

  @override
  Future<void> unpublishTree(LibraryFolder folder) async {}

  LibraryBookPublication publication = const LibraryBookPublication(
    status: 'unpublished',
    metadata: LibraryBookMetadata(
      title: 'My study',
      author: 'Owner',
      about: 'A chess study',
    ),
  );

  /// What a fresh read answers when it differs from [publication].
  LibraryBookPublication? onServer;
  int loads = 0;
  final saves =
      <({LibraryBookMetadata metadata, bool publish, bool refreshGames})>[];
  int unpublishCalls = 0;
  bool fail = false;

  @override
  Future<LibraryBookPublication> load(LibraryFolder folder) async =>
      loads++ == 0 ? publication : onServer ?? publication;
  @override
  Future<LibraryBookPublication> save(
    LibraryFolder folder,
    LibraryBookMetadata metadata, {
    bool publish = false,
    bool refreshGames = false,
  }) async {
    saves.add((
      metadata: metadata,
      publish: publish,
      refreshGames: refreshGames,
    ));
    if (fail) {
      throw const LibraryBookPublicationException(
        'Offline. Retry when connected.',
      );
    }
    return publication = LibraryBookPublication(
      // As Gamebase does: a submission waits for review, and any change to
      // a live book returns it to review.
      status: 'draft',
      metadata: metadata,
      bookId: 'book-1',
      gameCount: 5,
    );
  }

  final covers = <Uint8List>[];
  int coverRemovals = 0;
  LibraryBookPublication _withCover(String coverUrl) =>
      publication = LibraryBookPublication(
        status: publication.status,
        bookId: publication.bookId,
        gameCount: publication.gameCount,
        metadata: LibraryBookMetadata(
          title: publication.metadata.title,
          author: publication.metadata.author,
          about: publication.metadata.about,
          coverUrl: coverUrl,
        ),
      );
  @override
  Future<LibraryBookPublication> uploadCover(
    LibraryFolder folder,
    Uint8List image,
  ) async {
    covers.add(image);
    return _withCover('https://media.example.invalid/cover.webp');
  }

  @override
  Future<LibraryBookPublication> removeCover(LibraryFolder folder) async {
    coverRemovals++;
    return _withCover('');
  }

  final authorPhotos = <Uint8List>[];
  int authorPhotoRemovals = 0;
  List<AuthorSuggestion> suggestions = const [];
  final suggestQueries = <String>[];

  LibraryBookPublication _withAuthorPhoto(String url, {AuthorCredit? credit}) =>
      publication = LibraryBookPublication(
        status: publication.status,
        bookId: publication.bookId,
        gameCount: publication.gameCount,
        hadAuthorCreditKey: true,
        metadata: publication.metadata.copyWith(
          authorCredit: credit ?? AuthorCredit.other,
          authorPhotoUrl: url,
        ),
      );

  @override
  Future<LibraryBookPublication> uploadAuthorPhoto(
    LibraryFolder folder,
    Uint8List image, {
    int index = 0,
  }) async {
    authorPhotos.add(image);
    authorPhotoIndexes.add(index);
    if (index > 0) return _withCoAuthorPhoto(index, _coAuthorPhotoUrl(index));
    return _withAuthorPhoto('https://media.example.invalid/author.webp');
  }

  @override
  Future<LibraryBookPublication> removeAuthorPhoto(
    LibraryFolder folder, {
    int index = 0,
  }) async {
    authorPhotoRemovals++;
    authorPhotoRemovalIndexes.add(index);
    if (index > 0) return _withCoAuthorPhoto(index, '');
    return _withAuthorPhoto('');
  }

  /// The place in the author list each photo upload / removal named.
  final authorPhotoIndexes = <int>[];
  final authorPhotoRemovalIndexes = <int>[];

  String _coAuthorPhotoUrl(int index) =>
      'https://media.example.invalid/author-$index.webp';

  LibraryBookPublication _withCoAuthorPhoto(int index, String url) {
    final coAuthors = [...publication.metadata.coAuthors];
    coAuthors[index - 1] = BookAuthor(
      name: coAuthors[index - 1].name,
      photoUrl: url,
    );
    return publication = LibraryBookPublication(
      status: publication.status,
      bookId: publication.bookId,
      gameCount: publication.gameCount,
      hadAuthorCreditKey: publication.hadAuthorCreditKey,
      metadata: publication.metadata.copyWith(coAuthors: coAuthors),
    );
  }

  @override
  Future<List<AuthorSuggestion>> suggestAuthors(String name) async {
    suggestQueries.add(name);
    return suggestions;
  }

  @override
  Future<LibraryBookPublication> unpublish(LibraryFolder folder) async {
    unpublishCalls++;
    return publication = LibraryBookPublication(
      status: 'draft',
      metadata: publication.metadata,
    );
  }
}

LibraryFolder _folder() => LibraryFolder(
  id: 'folder',
  userId: 'owner',
  name: 'My study',
  color: '#000000',
  icon: 'folder',
  orderIndex: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Future<void> _pump(
  WidgetTester tester,
  _Publisher publisher, {
  Size size = const Size(1100, 900),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        libraryBookPublisherProvider.overrideWithValue(publisher),
        collectionCoverPickerProvider.overrideWithValue(
          (_) async => pickedCover,
        ),
        authorPhotoPickerProvider.overrideWithValue(
          (_) async => pickedAuthorPhoto,
        ),
        // A dropped image skips the file dialog and goes straight to framing.
        collectionCoverFramerProvider.overrideWithValue(
          (_, source) async => source,
        ),
        authorPhotoFramerProvider.overrideWithValue(
          (_, source) async => source,
        ),
      ],
      child: MaterialApp(
        theme: ThemeData(fontFamily: 'Geist'),
        home: FTheme(
          data: FThemes.zinc.dark,
          child: RepaintBoundary(
            key: const ValueKey('book_capture'),
            child: Scaffold(body: LibraryBookDialog(folder: _folder())),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

/// Scroll an action/button into view before tapping it. The two-column dialog
/// puts the form (including the action row) in a scroll view, so a button can
/// sit below the fold on a short window. Target the FButton itself: tapping the
/// bare label Text does not reliably hit the forui button's tap region.
Future<void> _tap(WidgetTester tester, String text) async {
  await tester.pump();
  final target = find.widgetWithText(FButton, text).last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target, warnIfMissed: false);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

/// Taps a plain-text target (the Me / Someone else segmented control, a
/// suggestion row) that is NOT an FButton. The segments are GestureDetectors
/// over a Text, so hit the Text directly after scrolling it into view.
Future<void> _tapSegment(WidgetTester tester, String text) async {
  await tester.pump();
  final target = find.text(text).last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target, warnIfMissed: false);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

// forui 0.16's input MergeSemantics hits a known debug framework assertion.
// Match local_database_rename_dialog_test: these verify behavior, not semantics.
// Screen-reader validation remains a reviewer/device check.
LibraryBookPublication _withVideos(Map<String, String> videos) =>
    LibraryBookPublication(
      status: 'draft',
      bookId: 'book-1',
      gameCount: 3,
      metadata: LibraryBookMetadata(
        title: 'My study',
        author: 'Owner',
        about: 'A chess study',
        gameVideos: videos,
        gameVideoLanguages: const {},
      ),
    );

const _clipA = 'https://www.youtube.com/watch?v=aaaaaaaaaaa';
const _clipB = 'https://www.youtube.com/watch?v=bbbbbbbbbbb';
const _clipC = 'https://www.youtube.com/watch?v=ccccccccccc';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('game videos on a save', () {
    testWidgets(
      'an edited video keeps the ones attached meanwhile',
      semanticsEnabled: false,
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'library_book.draft.folder': jsonEncode({
            'title': 'My study',
            'author': 'Owner',
            'about': 'A chess study',
            'gameVideos': {'b': _clipB},
            'gameVideosBase': <String, String>{},
          }),
        });
        final publisher = _Publisher()..publication = _withVideos(const {});
        await _pump(tester, publisher);
        await _tap(tester, 'Continue');
        publisher.onServer = _withVideos(const {'a': _clipA});
        await _tap(tester, 'Submit');
        final body = publisher.saves.single.metadata.toJson();
        expect(body['gameVideos'], {'b': _clipB});
        expect(body.containsKey('gameVideoLanguages'), isFalse);
      },
    );

    testWidgets(
      'an old draft with an empty map removes nothing',
      semanticsEnabled: false,
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'library_book.draft.folder': jsonEncode({
            'title': 'Half-done study',
            'author': 'Owner',
            'about': 'A chess study',
            'gameVideos': <String, String>{},
          }),
        });
        final publisher =
            _Publisher()..publication = _withVideos(const {'a': _clipA});
        await _pump(tester, publisher);
        await _tap(tester, 'Continue');
        await _tap(tester, 'Submit');
        final saved = publisher.saves.single.metadata;
        expect(saved.title, 'Half-done study');
        expect(saved.toJson().containsKey('gameVideos'), isFalse);
      },
    );

    testWidgets(
      'removing one of two videos sends null for that game only',
      semanticsEnabled: false,
      (tester) async {
        final publisher =
            _Publisher()
              ..publication = _withVideos(const {'a': _clipA, 'b': _clipB});
        await _pump(tester, publisher);
        final form = tester.widget<LibraryGameVideos>(
          find.byType(LibraryGameVideos),
        );
        form.onLanguagesChanged(const {'a': 'tr'});
        form.onChanged(const {'b': _clipB});
        await tester.pump();
        await _tap(tester, 'Submit');
        final body = publisher.saves.single.metadata.toJson();
        expect(body['gameVideos'], {'a': null});
        // Its language goes with it.
        expect(body.containsKey('gameVideoLanguages'), isFalse);
      },
    );

    testWidgets(
      'an old draft with a whole map brings no video back',
      semanticsEnabled: false,
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'library_book.draft.folder': jsonEncode({
            'title': 'Half-done study',
            'author': 'Owner',
            'about': 'A chess study',
            'gameVideos': {'gone': _clipB},
          }),
        });
        final publisher =
            _Publisher()..publication = _withVideos(const {'a': _clipA});
        await _pump(tester, publisher);
        await _tap(tester, 'Continue');
        await _tap(tester, 'Submit');
        final body = publisher.saves.single.metadata.toJson();
        expect(body['title'], 'Half-done study');
        expect(body.containsKey('gameVideos'), isFalse);
      },
    );

    testWidgets(
      'an edit undone after a save that failed to answer is still sent',
      semanticsEnabled: false,
      (tester) async {
        final publisher =
            _Publisher()
              ..publication = _withVideos(const {'a': _clipA})
              ..fail = true;
        await _pump(tester, publisher);
        LibraryGameVideos form() =>
            tester.widget(find.byType(LibraryGameVideos));
        form().onChanged(const {'a': _clipA, 'b': _clipB});
        await tester.pump();
        await _tap(tester, 'Submit');
        // The server may have stored it. Taking it off again must say so.
        publisher.fail = false;
        form().onChanged(const {'a': _clipA});
        await tester.pump();
        await _tap(tester, 'Submit');
        expect(publisher.saves.last.metadata.toJson()['gameVideos'], {
          'b': null,
        });
      },
    );

    testWidgets(
      'a language returns with a video put back after an unanswered removal',
      semanticsEnabled: false,
      (tester) async {
        final publisher =
            _Publisher()
              ..publication = const LibraryBookPublication(
                status: 'draft',
                bookId: 'book-1',
                gameCount: 3,
                metadata: LibraryBookMetadata(
                  title: 'My study',
                  author: 'Owner',
                  about: 'A chess study',
                  gameVideos: {'a': _clipA},
                  gameVideoLanguages: {'a': 'en'},
                ),
              )
              ..fail = true;
        await _pump(tester, publisher);
        LibraryGameVideos form() =>
            tester.widget(find.byType(LibraryGameVideos));
        form().onChanged(const {});
        await tester.pump();
        await _tap(tester, 'Submit');
        publisher.fail = false;
        form().onChanged(const {'a': _clipA});
        await tester.pump();
        await _tap(tester, 'Submit');
        final body = publisher.saves.last.metadata.toJson();
        expect(body['gameVideos'], {'a': _clipA});
        expect(body['gameVideoLanguages'], {'a': 'en'});
      },
    );

    test('a save names only what the author added, changed or removed', () {
      expect(
        gameVideoChanges(
          loaded: const {'a': _clipA, 'b': _clipB, 'c': _clipC},
          edited: const {'a': _clipC, 'c': _clipC, 'd': _clipB},
        ),
        {'a': _clipC, 'b': null, 'd': _clipB},
      );
      expect(gameVideoChanges(loaded: const {'a': _clipA}, edited: const {}), {
        'a': null,
      });
      expect(gameVideoChanges(loaded: null, edited: const {}), isNull);
    });

    test('a draft edit counts only on what it was made on', () {
      expect(
        applyGameVideoDraft(
          base: const {'removed': _clipA, 'replaced': _clipA, 'edited': _clipA},
          edited: const {'edited': _clipB, 'added': _clipC},
          current: const {
            'removed': _clipA,
            // Someone attached another video since.
            'replaced': _clipB,
            'other': _clipC,
            // 'edited' was removed since.
          },
        ),
        {'replaced': _clipB, 'other': _clipC, 'added': _clipC},
      );
    });
  });

  testWidgets(
    'Cancel closes the dialog without saving or submitting',
    semanticsEnabled: false,
    (tester) async {
      final publisher = _Publisher();
      await _pump(tester, publisher);
      final dialog = tester.widget<LibraryBookDialog>(
        find.byType(LibraryBookDialog),
      );
      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      navigator.push(
        MaterialPageRoute<void>(
          builder:
              (_) => FTheme(
                data: FThemes.zinc.dark,
                child: Scaffold(body: dialog),
              ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Unsubmitted title');
      await _tap(tester, 'Cancel');
      expect(navigator.canPop(), isFalse);
      expect(publisher.saves, isEmpty);
      expect(publisher.unpublishCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'submitting a private draft sends it for review',
    semanticsEnabled: false,
    (tester) async {
      final publisher = _Publisher();
      await _pump(tester, publisher);
      await _tap(tester, 'Submit');
      expect(publisher.saves.single.publish, isTrue);
      expect(publisher.saves.single.refreshGames, isTrue);
      expect(
        find.text(
          'Submitted for ChessEver approval. It appears in Collections once approved.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'failed publish keeps the entered metadata for retry',
    semanticsEnabled: false,
    (tester) async {
      final publisher = _Publisher()..fail = true;
      await _pump(tester, publisher);
      await tester.enterText(find.byType(EditableText).first, 'New book title');
      await _tap(tester, 'Submit');
      expect(find.text('Offline. Retry when connected.'), findsOneWidget);
      expect(find.text('New book title'), findsWidgets);
      expect(publisher.saves.single.publish, isTrue);
      expect(publisher.saves.single.refreshGames, isTrue);
      publisher.fail = false;
      await _tap(tester, 'Submit');
      expect(
        find.text(
          'Submitted for ChessEver approval. It appears in Collections once approved.',
        ),
        findsOneWidget,
      );
      expect(publisher.saves.last.metadata.title, 'New book title');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unpublish confirms and republish refreshes the saved source snapshot',
    semanticsEnabled: false,
    (tester) async {
      final publisher =
          _Publisher()
            ..publication = const LibraryBookPublication(
              status: 'published',
              metadata: LibraryBookMetadata(
                title: 'My book',
                author: 'Owner',
                about: 'A chess study',
              ),
              gameCount: 5,
            );
      await _pump(tester, publisher);
      await _tap(tester, 'Unpublish');
      expect(publisher.unpublishCalls, 0);
      await _tap(tester, 'Unpublish collection');
      expect(publisher.unpublishCalls, 1);
      expect(find.widgetWithText(FButton, 'Submit'), findsOneWidget);
      await _tap(tester, 'Submit');
      expect(publisher.saves.single.publish, isTrue);
      expect(publisher.saves.single.refreshGames, isTrue);
      expect(publisher.saves.single.metadata.title, 'My book');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a successful save remembers the author for next time',
    semanticsEnabled: false,
    (tester) async {
      final publisher =
          _Publisher()
            ..publication = const LibraryBookPublication(
              status: 'unpublished',
              metadata: LibraryBookMetadata(
                title: 'My study',
                about: 'A chess study',
              ),
            );
      await _pump(tester, publisher);
      await tester.enterText(find.byType(TextField).at(2), 'Garry Kasparov');
      await tester.pump();
      await _tap(tester, 'Submit');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('library_book.last_author'), 'Garry Kasparov');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unsubmitted edits are offered back on the next visit and clear on save',
    semanticsEnabled: false,
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'library_book.draft.folder':
            '{"title":"Half-done study","author":"Owner","about":"A chess study"}',
      });
      final publisher = _Publisher();
      await _pump(tester, publisher);
      await tester.pumpAndSettle();
      expect(find.text('Continue where you left off?'), findsOneWidget);
      await _tap(tester, 'Continue');
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'Half-done study',
      );
      await _tap(tester, 'Submit');
      expect(publisher.saves.single.metadata.title, 'Half-done study');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('library_book.draft.folder'), isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'no resume prompt when the stored draft matches the saved details',
    semanticsEnabled: false,
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'library_book.draft.folder':
            '{"title":"My study","author":"Owner","about":"A chess study"}',
      });
      await _pump(tester, _Publisher());
      await tester.pumpAndSettle();
      expect(find.text('Continue where you left off?'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  // --- Where the collection stands -------------------------------------------

  LibraryBookPublication staged(
    String status, {
    LibraryBookReview review = LibraryBookReview.none,
  }) => LibraryBookPublication(
    status: status,
    bookId: 'book-1',
    gameCount: 5,
    review: review,
    metadata: const LibraryBookMetadata(
      title: 'My book',
      author: 'Owner',
      about: 'A chess study',
    ),
  );

  testWidgets(
    'a submission says it is in review and can be withdrawn without losing edits',
    semanticsEnabled: false,
    (tester) async {
      final publisher =
          _Publisher()
            ..publication = staged(
              'draft',
              review: LibraryBookReview(
                state: LibraryBookReviewState.pending,
                submittedAt: DateTime(2026, 10, 2),
              ),
            );
      await _pump(tester, publisher);
      expect(find.text('Collection in review'), findsOneWidget);
      expect(find.byKey(const ValueKey('book_stage_inReview')), findsOneWidget);
      // A draft is not offered while staff are looking at it.
      expect(find.widgetWithText(FButton, 'Submit'), findsOneWidget);
      expect(find.widgetWithText(FButton, 'Cancel'), findsOneWidget);

      // Something typed and not yet saved survives the withdrawal.
      await tester.enterText(find.byType(TextField).at(1), 'Unsaved subtitle');
      await tester.pump();
      await _tap(tester, 'Withdraw from review');
      expect(publisher.unpublishCalls, 1);
      expect(
        find.text('Withdrawn from review. This collection is a private draft.'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        'Unsaved subtitle',
      );
      // Back to a plain draft.
      expect(find.text('Publish collection'), findsOneWidget);
      expect(find.widgetWithText(FButton, 'Submit'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a submission sent back shows what ChessEver asked for and resubmits',
    semanticsEnabled: false,
    (tester) async {
      final publisher =
          _Publisher()
            ..publication = staged(
              'draft',
              review: LibraryBookReview(
                state: LibraryBookReviewState.changesRequested,
                note: 'Replace the cover, then resubmit.',
                decidedAt: DateTime(2026, 10, 3),
              ),
            );
      await _pump(tester, publisher);
      expect(find.text('Changes requested'), findsWidgets);
      expect(
        find.byKey(const ValueKey('book_stage_changesRequested')),
        findsOneWidget,
      );
      expect(find.text('Replace the cover, then resubmit.'), findsOneWidget);
      await _tap(tester, 'Submit');
      expect(publisher.saves.single.publish, isTrue);
      expect(publisher.saves.single.refreshGames, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unpublishing keeps what was typed and not yet saved',
    semanticsEnabled: false,
    (tester) async {
      final publisher = _Publisher()..publication = staged('published');
      await _pump(tester, publisher);
      await tester.enterText(find.byType(TextField).at(1), 'Unsaved subtitle');
      await tester.pump();
      await _tap(tester, 'Unpublish');
      await _tap(tester, 'Unpublish collection');
      expect(publisher.unpublishCalls, 1);
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        'Unsaved subtitle',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a draft that only changed who is credited is still offered back',
    semanticsEnabled: false,
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'library_book.draft.folder': jsonEncode({
          'title': 'My study',
          'subtitle': '',
          'author': 'Owner',
          'year': '',
          'about': 'A chess study',
          'authorCredit': 'other',
        }),
      });
      await _pump(tester, _Publisher());
      expect(find.text('Continue where you left off?'), findsOneWidget);
      await _tap(tester, 'Continue');
      // Someone else is chosen again: its photo picker is back.
      expect(find.text('Author photo'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'looking without typing leaves no draft behind',
    semanticsEnabled: false,
    (tester) async {
      await _pump(tester, _Publisher());
      for (final index in [0, 1, 4]) {
        await tester.ensureVisible(find.byType(TextField).at(index));
        await tester.tap(find.byType(TextField).at(index));
        await tester.pump();
      }
      // Past the stash debounce, then close the dialog.
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('library_book.draft.folder'), isNull);
      expect(tester.takeException(), isNull);
    },
  );

  test('what a picture slot refuses before reading a file', () {
    expect(imageDropRefusal(name: 'a.PNG', bytes: 10), isNull);
    expect(imageDropRefusal(name: 'a.jpeg', bytes: 10), isNull);
    expect(
      imageDropRefusal(name: 'book.pgn', bytes: 10),
      'Use a JPEG, PNG or WebP image.',
    );
    expect(
      imageDropRefusal(name: 'noending', bytes: 10),
      'Use a JPEG, PNG or WebP image.',
    );
    expect(
      imageDropRefusal(name: 'a.png', bytes: imageDropMaxBytes + 1),
      'Choose an image smaller than 25 MB.',
    );
    expect(
      imageDropRefusal(name: 'a.png', bytes: 0),
      'This image could not be read. Choose another one.',
    );
  });

  testWidgets(
    'removing the last co-author of a saved book still tells the server',
    semanticsEnabled: false,
    (tester) async {
      final publisher =
          _Publisher()
            ..publication = const LibraryBookPublication(
              status: 'draft',
              bookId: 'book-1',
              gameCount: 5,
              metadata: LibraryBookMetadata(
                title: 'My study',
                author: 'Owner',
                about: 'A chess study',
                coAuthors: [BookAuthor(name: 'Judit Polgar')],
                sendAuthorList: true,
              ),
            );
      await _pump(tester, publisher);
      expect(find.text('Judit Polgar'), findsWidgets);
      final remove = find.byKey(const ValueKey('book_coauthor_remove_0'));
      await tester.ensureVisible(remove);
      await tester.pumpAndSettle();
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('book_coauthor_name_0')), findsNothing);
      await _tap(tester, 'Submit');
      expect(publisher.saves.single.metadata.toJson()['authors'], [
        {'name': 'Owner'},
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'coauthor account selection and biography survive a save',
    semanticsEnabled: false,
    (tester) async {
      final publisher =
          _Publisher()
            ..suggestions = const [
              AuthorSuggestion(
                id: 'account:writer',
                name: 'Writer',
                userId: '11111111-1111-4111-8111-111111111111',
                authProject: 'production',
              ),
            ];
      await _pump(tester, publisher);
      await _tap(tester, 'Add an author');
      await tester.enterText(
        find.byKey(const ValueKey('book_coauthor_name_0')).first,
        'Wri',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await _tapSegment(tester, 'Writer');
      final biography =
          find.byKey(const ValueKey('book_coauthor_about_0')).first;
      await tester.ensureVisible(biography);
      await tester.enterText(biography, 'A chess coach.');
      await _tap(tester, 'Submit');
      final author = publisher.saves.single.metadata.coAuthors.single;
      expect(author.credit, AuthorCredit.self);
      expect(author.userId, '11111111-1111-4111-8111-111111111111');
      expect(author.about, 'A chess coach.');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'changing a linked coauthor name clears its account',
    semanticsEnabled: false,
    (tester) async {
      final publisher =
          _Publisher()
            ..publication = const LibraryBookPublication(
              status: 'draft',
              metadata: LibraryBookMetadata(
                title: 'Study',
                author: 'Owner',
                about: 'A chess study',
                coAuthors: [
                  BookAuthor(
                    name: 'Writer',
                    credit: AuthorCredit.self,
                    userId: 'writer-id',
                    authProject: 'project',
                    about: 'A coach.',
                  ),
                ],
              ),
            );
      await _pump(tester, publisher);
      final field = find.byKey(const ValueKey('book_coauthor_name_0')).first;
      await tester.ensureVisible(field);
      await tester.enterText(field, 'New Writer');
      await _tap(tester, 'Submit');
      final author = publisher.saves.single.metadata.coAuthors.single;
      expect(author.userId, isNull);
      expect(author.credit, AuthorCredit.other);
      expect(author.about, 'A coach.');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'resuming a draft preserves coauthor accounts and biographies',
    semanticsEnabled: false,
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'library_book.draft.folder': jsonEncode({
          'authorCredit': 'self',
          'coAuthors': [
            {
              'name': 'Writer',
              'credit': 'self',
              'userId': 'writer-id',
              'authProject': 'project',
              'about': 'A coach.',
            },
          ],
        }),
      });
      final publisher = _Publisher();
      await _pump(tester, publisher);
      await _tap(tester, 'Continue');
      await _tap(tester, 'Submit');
      final author = publisher.saves.single.metadata.coAuthors.single;
      expect(author.userId, 'writer-id');
      expect(author.credit, AuthorCredit.self);
      expect(author.about, 'A coach.');
      expect(tester.takeException(), isNull);
    },
  );
}
