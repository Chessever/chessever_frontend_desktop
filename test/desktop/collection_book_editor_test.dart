// The standalone book editor: a details edit saves only its diff, and
// the lifecycle follows the same dirty rule as partner's editor (no
// submit while edits are unsaved). The sections editor sends the whole
// tree with client keys for new sections.
import 'dart:typed_data';

import 'package:chessever/desktop/services/collection_offer_publisher.dart';
import 'package:chessever/desktop/services/collection_publisher.dart';
import 'package:chessever/desktop/widgets/collections/collection_admin_review_view.dart';
import 'package:chessever/desktop/widgets/collections/collection_book_editor.dart';
import 'package:chessever/desktop/widgets/collections/collection_sections_editor.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/repository/gamebase/collections/collections_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _bookId = '11111111-2222-4333-8444-555555555555';

Map<String, Object?> _detailJson() => {
  'id': _bookId,
  'slug': 'my-study',
  'kind': 'book',
  'status': 'draft',
  'title': 'My study',
  'subtitle': null,
  'author': 'Ann',
  'annotator': null,
  'coverUrl': null,
  'publisher': null,
  'publishedYear': null,
  'gameCount': 2,
  'viewCount': 12,
  'starCount': 2,
  'sectionCount': 0,
  'annotatedCount': 0,
  'plyTotal': 40,
  'players': [],
  'ecos': [],
  'updatedAt': '2026-01-02T00:00:00.000Z',
  'about': 'A study',
  'foreword': null,
  'authors': [
    {'name': 'Ann'},
  ],
  'authorBio': null,
  'authorLinks': <String, Object?>{},
  'sections': [],
  'unsortedCount': 2,
  'review': {'state': 'none'},
};

class _FakePublisher implements CollectionPublisher {
  _FakePublisher({this.role = 'publisher', PublisherBookDetail? initialDetail})
    : detail = initialDetail ?? PublisherBookDetail.fromJson(_detailJson());

  final String role;
  Map<String, Object?>? patchedBody;
  ({String? ifUpdatedAt, bool ifPending})? publishedWith;
  String? requestedChangesNote;
  PublisherBookDetail detail;

  @override
  bool get isConfigured => true;

  @override
  Future<PublisherIdentity> me() async =>
      PublisherIdentity(role: role, userId: 'u1', email: 'staff@chessever.com');

  @override
  Future<List<OwnBook>> listOwnBooks() async => [detail.ownBook];

  @override
  Future<CollectionBookPage> listBooks({
    AdminBookFilter filter = AdminBookFilter.all,
    String query = '',
    int limit = 50,
    int offset = 0,
  }) async {
    final matches =
        filter == AdminBookFilter.review
            ? (detail.inReview ? [detail.ownBook] : <OwnBook>[])
            : [detail.ownBook];
    return CollectionBookPage(
      items: matches,
      total: matches.length,
      limit: limit,
      offset: offset,
    );
  }

  @override
  Future<String> createBook({
    required String title,
    String subtitle = '',
    String author = '',
    String about = '',
  }) async => _bookId;

  @override
  Future<PublisherBookDetail> loadBook(String bookId) async => detail;

  @override
  Future<PublisherBookDetail> patchBook(
    String bookId,
    Map<String, Object?> body,
  ) async {
    patchedBody = body;
    detail = PublisherBookDetail.fromJson(
      _detailJson()..['about'] = body['about'] ?? 'A study',
    );
    return detail;
  }

  @override
  Future<PublisherBookDetail> submitBook(String bookId) async => detail;

  @override
  Future<PublisherBookDetail> publishBook(
    String bookId, {
    String? ifUpdatedAt,
    bool ifPending = false,
  }) async {
    publishedWith = (ifUpdatedAt: ifUpdatedAt, ifPending: ifPending);
    detail = PublisherBookDetail.fromJson(
      _detailJson()..['status'] = 'published',
    );
    return detail;
  }

  @override
  Future<PublisherBookDetail> requestChanges(
    String bookId, {
    required String note,
  }) async {
    requestedChangesNote = note;
    detail = PublisherBookDetail.fromJson(
      _detailJson()
        ..['review'] = {
          'state': 'changes_requested',
          'note': note,
          'decidedAt': '2026-12-10T11:00:00.000Z',
        },
    );
    return detail;
  }

  @override
  Future<PublisherBookDetail> unpublishBook(String bookId) async => detail;
  @override
  Future<PublisherBookDetail> archiveBook(String bookId) async => detail;
  @override
  Future<PublisherBookDetail> restoreBook(String bookId) async => detail;
  @override
  Future<PublisherGamesPage> listBookGames(
    String bookId, {
    int limit = 50,
    int offset = 0,
  }) async => const PublisherGamesPage(items: [], total: 0);
  @override
  Future<String> getGamePgn(String bookId, String gameId) async =>
      '[Event "Sample"]\n\n1. e4 e5 *';
  @override
  Future<List<CollectionAuditEntry>> listAudit(
    String bookId, {
    int limit = 50,
  }) async => const [];
  @override
  Future<void> uploadCover(String bookId, Uint8List image) async {}
  @override
  Future<void> removeCover(String bookId) async {}
  @override
  Future<void> uploadAuthorPhoto(
    String bookId,
    Uint8List image, {
    int index = 0,
  }) async {}
  @override
  Future<void> removeAuthorPhoto(String bookId, {int index = 0}) async {}
  @override
  Future<PublisherBookDetail> saveSections(
    String bookId, {
    required List<Map<String, Object?>> sections,
    List<String> deleteIds = const [],
  }) async => detail;
  @override
  Future<CollectionImportPlan> importPreview(
    String bookId,
    CollectionImportUpload upload, {
    required String onExisting,
  }) async => const CollectionImportPlan();
  @override
  Future<CollectionImportPlan> importApply(
    String bookId,
    CollectionImportUpload upload, {
    required String onExisting,
    String? expectPlanHash,
    ({int start, int end})? range,
  }) async => const CollectionImportPlan();
  @override
  Future<CollectionStats> stats(
    String bookId, {
    String? from,
    String? to,
  }) async => const CollectionStats();
  @override
  Future<CollectionSalesFigures?> salesFor(
    String bookId, {
    required String from,
    required String to,
  }) async => null;
}

class _FakeOfferPublisher implements CollectionOfferPublisher {
  @override
  bool get isConfigured => true;

  @override
  Future<CollectionOfferSettings> load(String bookId) async =>
      const CollectionOfferSettings(
        mode: CollectionMode.premium,
        copyRules: CollectionCopyRules.defaults,
        paidEnabled: true,
        status: 'draft',
      );

  @override
  Future<CollectionOfferSettings> save(
    String bookId, {
    required CollectionOfferSettings before,
    required CollectionOfferSettings after,
  }) async => after;

  @override
  Future<List<CollectionGameCopyRow>> listGames(String bookId) async => [];

  @override
  Future<void> setGameCopy(
    String bookId,
    Iterable<String> gameIds,
    CollectionCopyLevel? level,
  ) async {}

  @override
  Future<void> setGameAccess(
    String bookId,
    Iterable<String> gameIds,
    CollectionGameAccess? access,
  ) async {}
}

Widget _app(_FakePublisher publisher, {required Widget home}) => ProviderScope(
  overrides: [
    collectionPublisherProvider.overrideWithValue(publisher),
    collectionOfferPublisherProvider.overrideWithValue(_FakeOfferPublisher()),
  ],
  child: MaterialApp(home: FTheme(data: FThemes.zinc.dark, child: home)),
);

Finder _fieldWithLabel(String label) => find.descendant(
  of: find.ancestor(
    of: find.text(label),
    matching: find.byType(FTextFormField),
  ),
  matching: find.byType(EditableText),
);

void main() {
  testWidgets('editor saves only the changed detail and gates submit on it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final publisher = _FakePublisher();
    await tester.pumpWidget(
      _app(
        publisher,
        home: Builder(
          builder:
              (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed:
                        () =>
                            showCollectionBookEditor(context, bookId: _bookId),
                    child: const Text('Open editor'),
                  ),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();

    expect(find.text('Submit for review'), findsOneWidget);
    final submit = find.widgetWithText(
      DesktopToolbarPillButton,
      'Submit for review',
    );
    expect(tester.widget<DesktopToolbarPillButton>(submit).onPress, isNotNull);

    await tester.ensureVisible(_fieldWithLabel('Description'));
    await tester.enterText(_fieldWithLabel('Description'), 'New about');
    await tester.pump();

    // Unsaved details hold the submit back, as partner's editor does.
    expect(tester.widget<DesktopToolbarPillButton>(submit).onPress, isNull);

    await tester.tap(find.widgetWithText(DesktopDialogButton, 'Save details'));
    await tester.pumpAndSettle();
    expect(publisher.patchedBody, {'about': 'New about'});
    expect(find.text('Collection saved.'), findsOneWidget);
    // Saved: the submit is offered again.
    expect(tester.widget<DesktopToolbarPillButton>(submit).onPress, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sections editor sends new sections with client keys', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    List<Map<String, Object?>>? saved;
    List<String>? savedDeletes;
    const part = CollectionSection(
      id: 'part-1',
      kind: CollectionSectionKind.part,
      label: 'Part I',
      gameCount: 2,
    );
    await tester.pumpWidget(
      _app(
        _FakePublisher(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: CollectionSectionsEditor(
              sections: const [part],
              unsortedCount: 0,
              enabled: true,
              onSave: (sections, deleteIds) async {
                saved = sections;
                savedDeletes = deleteIds;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Part · Part I'), findsOneWidget);

    await tester.tap(find.text('Add chapter'));
    await tester.pump();
    await tester.tap(find.text('Save contents'));
    await tester.pumpAndSettle();

    expect(savedDeletes, isEmpty);
    expect(saved, hasLength(2));
    expect(saved!.first['id'], 'part-1');
    expect(saved!.last['clientKey'], startsWith('new-'));
    expect(saved!.last['kind'], 'chapter');
    expect(tester.takeException(), isNull);
  });

  testWidgets('superadmin can approve and publish a pending submission', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final pendingDetail = PublisherBookDetail.fromJson({
      ..._detailJson(),
      'createdBy': 'partner@example.test',
      'mode': 'paid_discount',
      'priceTier': 3,
      'premiumPriceTier': 2,
      'paidEnabled': true,
      'review': {
        'state': 'pending',
        'submittedAt': '2026-12-10T10:00:00.000Z',
      },
    });
    final publisher = _FakePublisher(
      role: 'superadmin',
      initialDetail: pendingDetail,
    );

    await tester.pumpWidget(
      _app(
        publisher,
        home: Builder(
          builder:
              (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed:
                        () => showCollectionBookEditor(
                          context,
                          bookId: _bookId,
                          isSuperadmin: true,
                        ),
                    child: const Text('Review submission'),
                  ),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('Review submission'));
    await tester.pumpAndSettle();

    expect(find.text('Pending review · Superadmin decision'), findsOneWidget);
    expect(find.textContaining('Sold, \$29.99 (\$19.99 with Premium)'), findsOneWidget);
    expect(find.byKey(const ValueKey('superadmin-approve-button')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('superadmin-approve-button')));
    await tester.pumpAndSettle();

    expect(publisher.publishedWith, (
      ifUpdatedAt: '2026-01-02T00:00:00.000Z',
      ifPending: true,
    ));
    expect(
      find.text('Approved and published. Readers can now see this collection.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('superadmin can request changes with a note on a pending submission', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final pendingDetail = PublisherBookDetail.fromJson({
      ..._detailJson(),
      'createdBy': 'partner@example.test',
      'review': {
        'state': 'pending',
        'submittedAt': '2026-12-10T10:00:00.000Z',
      },
    });
    final publisher = _FakePublisher(
      role: 'superadmin',
      initialDetail: pendingDetail,
    );

    await tester.pumpWidget(
      _app(
        publisher,
        home: const Scaffold(body: CollectionAdminReviewView()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('My study'), findsOneWidget);
    expect(find.text('Review'), findsOneWidget);

    await tester.tap(find.widgetWithText(DesktopToolbarPillButton, 'Review'));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('superadmin-request-changes-button')),
    );
    await tester.pumpAndSettle();

    final noteField = find.descendant(
      of: find.byKey(const ValueKey('superadmin-review-note-field')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(noteField, 'Please add annotations to game 2.');
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('superadmin-send-back-confirm')));
    await tester.pumpAndSettle();

    expect(publisher.requestedChangesNote, 'Please add annotations to game 2.');
    expect(
      find.text(
        'Sent back to the author with your note. It is a private draft again.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
