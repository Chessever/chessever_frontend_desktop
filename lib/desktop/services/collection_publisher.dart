/// A publisher's own books on the console route (CONTRACT §11): create a
/// book, edit its details, sections and games, submit it for review, and
/// read how it does. This is the partner dashboard's Collections surface
/// (partner.chessever.com) on desktop and web, through the same gamebase
/// proxy and member bearer as Library publishing: gamebase decides who may
/// act (`GET /me`), a publisher only ever sees their own books, and any
/// change other than copy rules sends a published book back to review.
///
/// Library publication never writes these; this client is for books that
/// live on the console route, including books a folder publication created.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' show GZipDecoder, GZipEncoder;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Headers;

import 'package:chessever/desktop/services/collection_offer_publisher.dart';
import 'package:chessever/desktop/services/library_book_publication.dart';
import 'package:chessever/repository/gamebase/collections/collections_models.dart';

/// Who the signed-in account is on the console route.
@immutable
class PublisherIdentity {
  const PublisherIdentity({required this.role, this.userId, this.email});

  /// `superadmin`, `publisher`, or null when the account may not publish.
  final String? role;
  final String? userId;
  final String? email;

  bool get canPublish => role == 'publisher' || role == 'superadmin';
  bool get isSuperadmin => role == 'superadmin';

  factory PublisherIdentity.fromJson(Map<String, dynamic> json) =>
      PublisherIdentity(
        role: json['role'] is String ? json['role'] as String : null,
        userId: json['userId'] as String?,
        email: json['email'] as String?,
      );
}

/// Which slice of collections a superadmin is reviewing or managing.
enum AdminBookFilter {
  review,
  all,
  draft,
  published,
  archived;

  String get label => switch (this) {
    AdminBookFilter.review => 'In review',
    AdminBookFilter.all => 'All',
    AdminBookFilter.draft => 'Drafts',
    AdminBookFilter.published => 'Published',
    AdminBookFilter.archived => 'Archived',
  };

  String? get statusParam => switch (this) {
    AdminBookFilter.draft => 'draft',
    AdminBookFilter.published => 'published',
    AdminBookFilter.archived => 'archived',
    AdminBookFilter.review || AdminBookFilter.all => null,
  };
}

/// Parameters for one superadmin list read.
@immutable
class AdminBooksQuery {
  const AdminBooksQuery({
    this.filter = AdminBookFilter.review,
    this.query = '',
    this.limit = 50,
    this.offset = 0,
  });

  final AdminBookFilter filter;
  final String query;
  final int limit;
  final int offset;

  @override
  bool operator ==(Object other) =>
      other is AdminBooksQuery &&
      other.filter == filter &&
      other.query == query &&
      other.limit == limit &&
      other.offset == offset;

  @override
  int get hashCode => Object.hash(filter, query, limit, offset);
}

/// One page of books returned by `GET /api/superadmin/collections`.
@immutable
class CollectionBookPage {
  const CollectionBookPage({
    required this.items,
    required this.total,
    this.limit = 50,
    this.offset = 0,
  });

  final List<OwnBook> items;
  final int total;
  final int limit;
  final int offset;

  bool get hasMore => offset + items.length < total;
}

/// One page of games returned by `GET /api/superadmin/collections/:id/games`.
@immutable
class PublisherGamesPage {
  const PublisherGamesPage({
    required this.items,
    required this.total,
    this.limit = 50,
    this.offset = 0,
  });

  final List<CollectionGameCopyRow> items;
  final int total;
  final int limit;
  final int offset;

  bool get hasMore => offset + items.length < total;
}

/// One audit-log entry returned by `GET /api/superadmin/collections/:id/audit`.
@immutable
class CollectionAuditEntry {
  const CollectionAuditEntry({
    required this.id,
    required this.action,
    this.actorEmail,
    this.actorUserId,
    this.detail = const {},
    this.createdAt,
  });

  final String id;
  final String action;
  final String? actorEmail;
  final String? actorUserId;
  final Map<String, dynamic> detail;
  final DateTime? createdAt;

  factory CollectionAuditEntry.fromJson(Map<String, dynamic> json) =>
      CollectionAuditEntry(
        id: json['id']?.toString() ?? '',
        action: json['action']?.toString() ?? '',
        actorEmail: json['actorEmail'] as String?,
        actorUserId: json['actorUserId'] as String?,
        detail:
            json['detail'] is Map
                ? Map<String, dynamic>.from(json['detail'] as Map)
                : const {},
        createdAt:
            json['createdAt'] is String
                ? DateTime.tryParse(json['createdAt'] as String)?.toLocal()
                : null,
      );
}

/// One book, as the console list reads it (own books or superadmin queue).
@immutable
class OwnBook {
  const OwnBook({
    required this.collection,
    required this.status,
    this.review = LibraryBookReview.none,
    this.createdBy,
    this.updatedAt,
    this.offer,
    this.authoringRequirementsVersion,
  });

  final Collection collection;
  final String status;
  final LibraryBookReview review;
  final String? createdBy;
  final String? updatedAt;
  final CollectionOfferSettings? offer;
  final int? authoringRequirementsVersion;

  String get id => collection.id;
  bool get isPublished => status == 'published';
  bool get isArchived => status == 'archived';
  bool get inReview => status == 'draft' && review.state == LibraryBookReviewState.pending;
  bool get changesRequested =>
      status == 'draft' &&
      review.state == LibraryBookReviewState.changesRequested;

  /// Where the book stands, in the words the list and editor use.
  String get stageLine {
    if (isArchived) return 'Taken down by ChessEver';
    if (isPublished) {
      return 'Published · ${collection.gameCount} '
          '${collection.gameCount == 1 ? 'game' : 'games'} in Collections';
    }
    return switch (review.state) {
      LibraryBookReviewState.pending =>
        'In review · waiting for ChessEver approval',
      LibraryBookReviewState.changesRequested =>
        'Changes requested · edit and resubmit',
      LibraryBookReviewState.none => 'Private draft · only you can see it',
    };
  }

  /// Short status badge text for dense admin/review lists.
  String get statusLabel {
    if (isArchived) return 'Archived';
    if (isPublished) return 'Published';
    return switch (review.state) {
      LibraryBookReviewState.pending => 'In review',
      LibraryBookReviewState.changesRequested => 'Changes requested',
      LibraryBookReviewState.none => 'Draft',
    };
  }

  factory OwnBook.fromJson(Map<String, dynamic> json) => OwnBook(
    collection: Collection.fromJson(json),
    status: json['status'] as String? ?? 'draft',
    review: LibraryBookReview.fromJson(json['review']),
    createdBy: json['createdBy'] as String?,
    updatedAt: json['updatedAt'] as String?,
    offer: CollectionOfferSettings.fromConsoleJson(json),
    authoringRequirementsVersion:
        (json['authoringRequirementsVersion'] as num?)?.toInt(),
  );
}

/// One book as its editor reads it: the catalog summary, the metadata the
/// form edits, and where the book stands.
@immutable
class PublisherBookDetail {
  const PublisherBookDetail({
    required this.collection,
    required this.metadata,
    required this.status,
    this.review = LibraryBookReview.none,
    this.createdBy,
    this.updatedBy,
    this.publishedBy,
    this.updatedAt,
    this.offer,
    this.authoringRequirementsVersion,
  });

  final Collection collection;
  final LibraryBookMetadata metadata;
  final String status;
  final LibraryBookReview review;
  final String? createdBy;
  final String? updatedBy;
  final String? publishedBy;

  /// Raw ISO timestamp as returned by Gamebase, sent back as `ifUpdatedAt`
  /// when a superadmin approves a pending submission.
  final String? updatedAt;
  final CollectionOfferSettings? offer;
  final int? authoringRequirementsVersion;

  String get id => collection.id;
  bool get isPublished => status == 'published';
  bool get isArchived => status == 'archived';
  bool get inReview => status == 'draft' && review.state == LibraryBookReviewState.pending;
  bool get changesRequested =>
      status == 'draft' &&
      review.state == LibraryBookReviewState.changesRequested;

  /// Required details missing before this book can be published (mirrors
  /// Gamebase's `publicationDetailsMissing`).
  List<String> get publicationIssues {
    final req = authoringRequirementsVersion;
    if (req != 1 && req != 2) return const [];
    return [
      if (metadata.author.trim().isEmpty) 'an author credit',
      if (metadata.about.trim().isEmpty) 'a description',
      if (req == 2 && metadata.coverUrl.trim().isEmpty) 'a cover',
    ];
  }

  OwnBook get ownBook => OwnBook(
    collection: collection,
    status: status,
    review: review,
    createdBy: createdBy,
    updatedAt: updatedAt,
    offer: offer,
    authoringRequirementsVersion: authoringRequirementsVersion,
  );

  factory PublisherBookDetail.fromJson(Map<String, dynamic> json) =>
      PublisherBookDetail(
        collection: Collection.fromJson(json),
        metadata: LibraryBookMetadata.fromJson(json),
        status: json['status'] as String? ?? 'draft',
        review: LibraryBookReview.fromJson(json['review']),
        createdBy: json['createdBy'] as String?,
        updatedBy: json['updatedBy'] as String?,
        publishedBy: json['publishedBy'] as String?,
        updatedAt: json['updatedAt'] as String?,
        offer: CollectionOfferSettings.fromConsoleJson(json),
        authoringRequirementsVersion:
            (json['authoringRequirementsVersion'] as num?)?.toInt(),
      );
}

/// One day of a book's readers (gamebase aggregates them; a gamebase
/// without the route sends lifetime totals only, see [CollectionStats]).
@immutable
class CollectionStatsDay {
  const CollectionStatsDay({
    required this.date,
    this.views,
    this.newReaders = 0,
    this.stars = 0,
  });

  final String date;
  final int? views;
  final int newReaders;
  final int stars;
}

/// A book's reads and stars over a range (`GET /:id/stats`).
@immutable
class CollectionStats {
  const CollectionStats({
    this.views,
    this.newReaders = 0,
    this.stars = 0,
    this.days = const [],
  });

  /// Lifetime reads when the range could not be counted day by day.
  final int? views;
  final int newReaders;
  final int stars;
  final List<CollectionStatsDay> days;

  factory CollectionStats.fromJson(Map<String, dynamic> json) {
    int amount(Object? raw) => raw is num ? raw.toInt() : 0;
    final range = json['range'];
    final rangeMap = range is Map ? Map<String, dynamic>.from(range) : null;
    final totals = json['totals'];
    final totalsMap = totals is Map ? Map<String, dynamic>.from(totals) : null;
    final days = json['days'];
    return CollectionStats(
      views:
          rangeMap?['views'] is num
              ? (rangeMap!['views'] as num).toInt()
              : totalsMap?['views'] is num
              ? (totalsMap!['views'] as num).toInt()
              : null,
      newReaders: amount(rangeMap?['newReaders'] ?? totalsMap?['readers']),
      stars: amount(rangeMap?['stars'] ?? totalsMap?['stars']),
      days: [
        if (days is List)
          for (final day in days)
            if (day is Map)
              CollectionStatsDay(
                date: day['date']?.toString() ?? '',
                views:
                    day['views'] is num ? (day['views'] as num).toInt() : null,
                newReaders: amount(day['newReaders']),
                stars: amount(day['stars']),
              ),
      ],
    );
  }
}

/// What one book earned over a range (the app's
/// `affiliate_collection_stats` RPC, authored scope).
@immutable
class CollectionSalesFigures {
  const CollectionSalesFigures({
    this.purchases = 0,
    this.refunds = 0,
    this.grossUsdCents = 0,
    this.netUsdCents = 0,
  });

  final int purchases;
  final int refunds;
  final int grossUsdCents;
  final int netUsdCents;

  factory CollectionSalesFigures.fromJson(Map<String, dynamic> json) {
    int amount(Object? raw) {
      final value =
          raw is num
              ? raw.toInt()
              : raw is String
              ? int.tryParse(raw) ?? 0
              : 0;
      return value;
    }

    return CollectionSalesFigures(
      purchases: amount(json['purchases']),
      refunds: amount(json['refunds']),
      grossUsdCents: amount(json['grossUsdCents'] ?? json['gross_usd_cents']),
      netUsdCents: amount(json['netUsdCents'] ?? json['net_usd_cents']),
    );
  }
}

/// The answer to an import check or one applied slice: what the file would
/// do (or did), entry range by entry range.
@immutable
class CollectionImportPlan {
  const CollectionImportPlan({
    this.gamesIn = 0,
    this.added = 0,
    this.updated = 0,
    this.unchanged = 0,
    this.failed = 0,
    this.sectionsCreated = 0,
    this.planHash,
    this.batches = const [],
    this.issues = const [],
  });

  final int gamesIn;
  final int added;
  final int updated;
  final int unchanged;
  final int failed;
  final int sectionsCreated;
  final String? planHash;

  /// The entry ranges one apply runs in, when the server plans them.
  final List<({int start, int end})> batches;

  /// Entries that will not import, or file-level warnings, in words.
  final List<String> issues;

  factory CollectionImportPlan.fromJson(Map<String, dynamic> json) {
    int amount(Object? raw) => raw is num ? raw.toInt() : 0;
    final batches = json['batches'];
    final errors = json['errors'] ?? json['issues'];
    return CollectionImportPlan(
      gamesIn: amount(json['gamesIn'] ?? json['entries'] ?? json['games']),
      added: amount(json['added']),
      updated: amount(json['updated']),
      unchanged: amount(json['unchanged']),
      failed: amount(json['failed']),
      sectionsCreated: amount(json['sectionsCreated']),
      planHash: json['planHash'] as String?,
      batches: [
        if (batches is List)
          for (final batch in batches)
            if (batch is Map && batch['start'] is num && batch['end'] is num)
              (
                start: (batch['start'] as num).toInt(),
                end: (batch['end'] as num).toInt(),
              ),
      ],
      issues: [
        if (errors is List)
          for (final error in errors)
            if (error is Map)
              (error['message'] ?? error['label'] ?? '').toString()
            else
              error.toString(),
      ].where((line) => line.trim().isNotEmpty).toList(growable: false),
    );
  }

  /// The ranges an apply runs in: the server's batches, or one call when
  /// the file fits, otherwise 1,000 entries at a time.
  List<({int start, int end})>? get applyRanges {
    if (batches.length > 1) return batches;
    if (gamesIn <= kCollectionImportApplySize) return null;
    return [
      for (var start = 0; start < gamesIn; start += kCollectionImportApplySize)
        (
          start: start,
          end:
              gamesIn < start + kCollectionImportApplySize
                  ? gamesIn
                  : start + kCollectionImportApplySize,
        ),
    ];
  }
}

/// Entries one import apply carries (gamebase plans the same slices).
const int kCollectionImportApplySize = 1000;

/// A chosen PGN file as the import routes take it: its bytes gzip+base64
/// when that is smaller, else base64 (partner's two transports).
@immutable
class CollectionImportUpload {
  const CollectionImportUpload({required this.body, required this.fileName});

  final Map<String, String> body;
  final String fileName;
}

/// Prepares [bytes] (one picked file) for import. A `.gz` file is decoded
/// first; a zip is refused in words, as partner's importer refuses it.
CollectionImportUpload prepareCollectionImportUpload(
  Uint8List bytes, {
  required String fileName,
}) {
  var data = bytes;
  var name = fileName;
  if (name.toLowerCase().endsWith('.gz')) {
    data = Uint8List.fromList(GZipDecoder().decodeBytes(data));
    name = name.substring(0, name.length - 3);
  }
  if (data.length >= 4 &&
      data[0] == 0x50 &&
      data[1] == 0x4b &&
      data[2] == 0x03 &&
      data[3] == 0x04) {
    throw const CollectionPublisherException(
      'This is a zip file. Unzip it and choose the .pgn inside.',
    );
  }
  final compressed = GZipEncoder().encode(data);
  final body =
      compressed.length < data.length
          ? {'pgnGzip': base64Encode(compressed)}
          : {'pgnBase64': base64Encode(data)};
  return CollectionImportUpload(
    body: body,
    fileName: name.length > 255 ? name.substring(0, 255) : name,
  );
}

/// The console refused or could not be reached.
class CollectionPublisherException implements Exception {
  const CollectionPublisherException(
    this.message, {
    this.code,
    this.statusCode,
  });

  final String message;
  final String? code;
  final int? statusCode;

  /// The account is not a publisher (yet): the server says so at `/me` and
  /// on every write, and the UI answers by not offering the surface.
  bool get notPublisher =>
      code == 'not_superadmin' ||
      code == 'not_publisher' ||
      code == 'publisher_required' ||
      statusCode == 403;

  @override
  String toString() =>
      'CollectionPublisherException($code, $statusCode): $message';
}

abstract class CollectionPublisher {
  bool get isConfigured;

  /// Who the signed-in account is. Throws with
  /// [CollectionPublisherException.notPublisher] for a reader account.
  Future<PublisherIdentity> me();

  /// The publisher's own books, newest first.
  Future<List<OwnBook>> listOwnBooks();

  /// Superadmin book listing across all authors: the review queue
  /// (`filter: AdminBookFilter.review`, oldest waiting first) or all/filtered
  /// books.
  Future<CollectionBookPage> listBooks({
    AdminBookFilter filter = AdminBookFilter.all,
    String query = '',
    int limit = 50,
    int offset = 0,
  });

  /// Creates an empty draft book and answers its id. The create form asks
  /// only title, subtitle, author and about (partner's new-collection
  /// form); everything else is set in the editor.
  Future<String> createBook({
    required String title,
    String subtitle = '',
    String author = '',
    String about = '',
  });

  Future<PublisherBookDetail> loadBook(String bookId);

  /// Sends a metadata diff (never offer or copy keys: those save on their
  /// own through the offer fields). Answers the book as the console reads it.
  Future<PublisherBookDetail> patchBook(
    String bookId,
    Map<String, Object?> body,
  );

  Future<PublisherBookDetail> submitBook(String bookId);

  /// Superadmin approval: publishes [bookId]. When reviewing a waiting
  /// submission, pass [ifUpdatedAt] and [ifPending] = true so Gamebase refuses
  /// with 409 `stale_review` if the author edited or withdrew it meanwhile.
  Future<PublisherBookDetail> publishBook(
    String bookId, {
    String? ifUpdatedAt,
    bool ifPending = false,
  });

  /// Superadmin rejection: sends a pending submission back to its author as a
  /// private draft with [note] (1..1,000 chars).
  Future<PublisherBookDetail> requestChanges(
    String bookId, {
    required String note,
  });

  Future<PublisherBookDetail> unpublishBook(String bookId);
  Future<PublisherBookDetail> archiveBook(String bookId);
  Future<PublisherBookDetail> restoreBook(String bookId);

  /// Games inside [bookId] as the console sees them, for inspecting submitted
  /// content before approving.
  Future<PublisherGamesPage> listBookGames(
    String bookId, {
    int limit = 50,
    int offset = 0,
  });

  /// Raw annotated PGN of one game inside [bookId], for superadmin review.
  Future<String> getGamePgn(String bookId, String gameId);

  /// Audit log of [bookId], newest first.
  Future<List<CollectionAuditEntry>> listAudit(
    String bookId, {
    int limit = 50,
  });

  Future<void> uploadCover(String bookId, Uint8List image);
  Future<void> removeCover(String bookId);
  Future<void> uploadAuthorPhoto(
    String bookId,
    Uint8List image, {
    int index = 0,
  });
  Future<void> removeAuthorPhoto(String bookId, {int index = 0});

  /// Replaces the section tree with [sections] (whole-tree write) and
  /// deletes [deleteIds].
  Future<PublisherBookDetail> saveSections(
    String bookId, {
    required List<Map<String, Object?>> sections,
    List<String> deleteIds = const [],
  });

  Future<CollectionImportPlan> importPreview(
    String bookId,
    CollectionImportUpload upload, {
    required String onExisting,
  });

  Future<CollectionImportPlan> importApply(
    String bookId,
    CollectionImportUpload upload, {
    required String onExisting,
    String? expectPlanHash,
    ({int start, int end})? range,
  });

  Future<CollectionStats> stats(String bookId, {String? from, String? to});

  /// What [bookId] earned in the range, authored scope. Null when the
  /// sales RPC is not deployed on this app's Supabase.
  Future<CollectionSalesFigures?> salesFor(
    String bookId, {
    required String from,
    required String to,
  });
}

class GamebaseCollectionPublisher implements CollectionPublisher {
  GamebaseCollectionPublisher({
    required Dio dio,
    required ({String base, Map<String, String> headers})? Function() endpoint,
    bool Function()? configured,
    Future<Object?> Function(String from, String to)? salesRpc,
  }) : _dio = dio,
       _endpoint = endpoint,
       _configured = configured,
       _salesRpc = salesRpc;

  final Dio _dio;
  final ({String base, Map<String, String> headers})? Function() _endpoint;
  final bool Function()? _configured;
  final Future<Object?> Function(String from, String to)? _salesRpc;

  @override
  bool get isConfigured => _configured?.call() ?? true;

  static final RegExp _id = RegExp(r'^[0-9a-fA-F-]{36}$');

  ({String base, Map<String, String> headers}) _endpointFor([String? bookId]) {
    if (bookId != null && !_id.hasMatch(bookId)) {
      throw const CollectionPublisherException(
        'This collection is not on ChessEver yet.',
        code: 'no_book',
      );
    }
    final endpoint = isConfigured ? _endpoint() : null;
    if (endpoint == null) {
      throw const CollectionPublisherException(
        'Sign in to publish a collection.',
        code: 'not_configured',
      );
    }
    return endpoint;
  }

  Future<Map<String, dynamic>> _data(
    String path, {
    String method = 'GET',
    Map<String, Object?>? body,
    Map<String, Object?>? query,
    String? bookId,
  }) async {
    final endpoint = _endpointFor(bookId);
    try {
      final response = await _dio.request<Map<String, dynamic>>(
        '${endpoint.base}/api/superadmin$path',
        queryParameters: query,
        data: body,
        options: Options(
          method: method,
          followRedirects: false,
          maxRedirects: 0,
          headers: endpoint.headers,
          contentType: body == null ? null : Headers.jsonContentType,
        ),
      );
      final data = response.data?['data'];
      if (data is! Map) {
        throw const CollectionPublisherException(
          "Couldn't read this collection.",
        );
      }
      return Map<String, dynamic>.from(data);
    } on DioException catch (error) {
      throw collectionPublisherErrorFrom(
        error.response?.statusCode,
        error.response?.data,
      );
    }
  }

  @override
  Future<PublisherIdentity> me() async =>
      PublisherIdentity.fromJson(await _data('/me'));

  @override
  Future<List<OwnBook>> listOwnBooks() async {
    final books = <OwnBook>[];
    for (var offset = 0; offset < 1000; offset += 100) {
      final data = await _data(
        '/collections',
        query: {'kind': 'book', 'owner': 'me', 'limit': 100, 'offset': offset},
      );
      final items = data['items'];
      if (items is! List) {
        throw const CollectionPublisherException(
          "Couldn't read your collections.",
        );
      }
      for (final item in items) {
        if (item is Map) {
          books.add(OwnBook.fromJson(Map<String, dynamic>.from(item)));
        }
      }
      final total = data['total'];
      if (items.isEmpty || (total is num && books.length >= total)) break;
    }
    return books;
  }

  @override
  Future<CollectionBookPage> listBooks({
    AdminBookFilter filter = AdminBookFilter.all,
    String query = '',
    int limit = 50,
    int offset = 0,
  }) async {
    final trimmed = query.trim();
    final data = await _data(
      '/collections',
      query: {
        'kind': 'book',
        if (filter == AdminBookFilter.review) 'review': 'pending',
        if (filter.statusParam != null) 'status': filter.statusParam!,
        if (trimmed.isNotEmpty) 'q': trimmed,
        'limit': limit,
        'offset': offset,
      },
    );
    final items = data['items'];
    if (items is! List) {
      throw const CollectionPublisherException(
        "Couldn't load the collections list.",
      );
    }
    final parsed = [
      for (final item in items)
        if (item is Map) OwnBook.fromJson(Map<String, dynamic>.from(item)),
    ];
    final total =
        data['total'] is num ? (data['total'] as num).toInt() : parsed.length;
    return CollectionBookPage(
      items: parsed,
      total: total,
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
  }) async {
    final detail = PublisherBookDetail.fromJson(
      await _data(
        '/collections',
        method: 'POST',
        body: {
          'kind': 'book',
          'authoringRequirementsVersion': 2,
          'title': title.trim(),
          if (subtitle.trim().isNotEmpty) 'subtitle': subtitle.trim(),
          if (author.trim().isNotEmpty) 'author': author.trim(),
          if (about.trim().isNotEmpty) 'about': about.trim(),
          'access': 'premium',
        },
      ),
    );
    return detail.id;
  }

  @override
  Future<PublisherBookDetail> loadBook(String bookId) async =>
      PublisherBookDetail.fromJson(
        await _data(
          '/collections/${Uri.encodeComponent(bookId)}',
          bookId: bookId,
        ),
      );

  @override
  Future<PublisherBookDetail> patchBook(
    String bookId,
    Map<String, Object?> body,
  ) async => PublisherBookDetail.fromJson(
    await _data(
      '/collections/${Uri.encodeComponent(bookId)}',
      method: 'PATCH',
      body: body,
      bookId: bookId,
    ),
  );

  Future<PublisherBookDetail> _lifecycle(
    String bookId,
    String action, {
    Map<String, Object?> body = const {},
  }) async => PublisherBookDetail.fromJson(
    await _data(
      '/collections/${Uri.encodeComponent(bookId)}/$action',
      method: 'POST',
      body: body,
      bookId: bookId,
    ),
  );

  @override
  Future<PublisherBookDetail> submitBook(String bookId) =>
      _lifecycle(bookId, 'submit');

  @override
  Future<PublisherBookDetail> publishBook(
    String bookId, {
    String? ifUpdatedAt,
    bool ifPending = false,
  }) => _lifecycle(
    bookId,
    'publish',
    body: {
      if (ifUpdatedAt != null && ifUpdatedAt.isNotEmpty)
        'ifUpdatedAt': ifUpdatedAt,
      if (ifPending) 'ifPending': true,
    },
  );

  @override
  Future<PublisherBookDetail> requestChanges(
    String bookId, {
    required String note,
  }) async {
    final trimmed = note.trim();
    if (trimmed.isEmpty) {
      throw const CollectionPublisherException(
        'Say what needs to change before sending the collection back.',
        code: 'validation',
        statusCode: 400,
      );
    }
    return _lifecycle(bookId, 'request-changes', body: {'note': trimmed});
  }

  @override
  Future<PublisherBookDetail> unpublishBook(String bookId) =>
      _lifecycle(bookId, 'unpublish');

  @override
  Future<PublisherBookDetail> archiveBook(String bookId) =>
      _lifecycle(bookId, 'archive');

  @override
  Future<PublisherBookDetail> restoreBook(String bookId) =>
      _lifecycle(bookId, 'restore');

  @override
  Future<PublisherGamesPage> listBookGames(
    String bookId, {
    int limit = 50,
    int offset = 0,
  }) async {
    final data = await _data(
      '/collections/${Uri.encodeComponent(bookId)}/games',
      query: {'limit': limit, 'offset': offset},
      bookId: bookId,
    );
    final items = data['items'];
    if (items is! List) {
      throw const CollectionPublisherException(
        "Couldn't load this collection's games.",
      );
    }
    final parsed = [
      for (final item in items)
        if (item is Map)
          CollectionGameCopyRow.fromConsoleJson(
            Map<String, dynamic>.from(item),
          ),
    ];
    final total =
        data['total'] is num ? (data['total'] as num).toInt() : parsed.length;
    return PublisherGamesPage(
      items: parsed,
      total: total,
      limit: limit,
      offset: offset,
    );
  }

  @override
  Future<String> getGamePgn(String bookId, String gameId) async {
    if (!_id.hasMatch(gameId)) {
      throw const CollectionPublisherException(
        'Invalid game identifier.',
        code: 'validation',
        statusCode: 400,
      );
    }
    final endpoint = _endpointFor(bookId);
    try {
      final response = await _dio.get<String>(
        '${endpoint.base}/api/superadmin/collections/${Uri.encodeComponent(bookId)}/games/${Uri.encodeComponent(gameId)}/pgn',
        options: Options(
          responseType: ResponseType.plain,
          followRedirects: false,
          maxRedirects: 0,
          headers: {...endpoint.headers, 'Accept': 'text/plain'},
        ),
      );
      return response.data ?? '';
    } on DioException catch (error) {
      throw collectionPublisherErrorFrom(
        error.response?.statusCode,
        error.response?.data,
      );
    }
  }

  @override
  Future<List<CollectionAuditEntry>> listAudit(
    String bookId, {
    int limit = 50,
  }) async {
    final data = await _data(
      '/collections/${Uri.encodeComponent(bookId)}/audit',
      query: {'limit': limit},
      bookId: bookId,
    );
    final items = data['items'];
    if (items is! List) return const [];
    return [
      for (final item in items)
        if (item is Map)
          CollectionAuditEntry.fromJson(Map<String, dynamic>.from(item)),
    ];
  }

  Future<void> _image(
    String bookId,
    String path,
    Uint8List image, {
    Map<String, Object?>? query,
  }) async {
    await _data(
      '/collections/${Uri.encodeComponent(bookId)}/$path',
      method: 'POST',
      query: query,
      body: {'image': base64Encode(image)},
      bookId: bookId,
    );
  }

  @override
  Future<void> uploadCover(String bookId, Uint8List image) =>
      _image(bookId, 'cover', image);

  @override
  Future<void> removeCover(String bookId) async {
    await _data(
      '/collections/${Uri.encodeComponent(bookId)}/cover',
      method: 'DELETE',
      bookId: bookId,
    );
  }

  @override
  Future<void> uploadAuthorPhoto(
    String bookId,
    Uint8List image, {
    int index = 0,
  }) => _image(
    bookId,
    'author-photo',
    image,
    query: index == 0 ? null : {'index': index},
  );

  @override
  Future<void> removeAuthorPhoto(String bookId, {int index = 0}) async {
    await _data(
      '/collections/${Uri.encodeComponent(bookId)}/author-photo',
      method: 'DELETE',
      query: index == 0 ? null : {'index': index},
      bookId: bookId,
    );
  }

  @override
  Future<PublisherBookDetail> saveSections(
    String bookId, {
    required List<Map<String, Object?>> sections,
    List<String> deleteIds = const [],
  }) async => PublisherBookDetail.fromJson(
    await _data(
      '/collections/${Uri.encodeComponent(bookId)}/sections',
      method: 'PUT',
      body: {
        'sections': sections,
        if (deleteIds.isNotEmpty) 'delete': deleteIds,
      },
      bookId: bookId,
    ),
  );

  Map<String, Object?> _importBody(
    CollectionImportUpload upload, {
    required String onExisting,
    bool preview = false,
    String? expectPlanHash,
    ({int start, int end})? range,
  }) => {
    ...upload.body,
    'grouping': 'auto',
    'intros': 'sections',
    'onExisting': onExisting,
    'fileName': upload.fileName,
    if (preview) 'preview': true,
    if (expectPlanHash != null) 'expectPlanHash': expectPlanHash,
    if (range != null) 'range': {'start': range.start, 'end': range.end},
  };

  @override
  Future<CollectionImportPlan> importPreview(
    String bookId,
    CollectionImportUpload upload, {
    required String onExisting,
  }) async => CollectionImportPlan.fromJson(
    await _data(
      '/collections/${Uri.encodeComponent(bookId)}/import',
      method: 'POST',
      query: const {'dryRun': 'true'},
      body: _importBody(upload, onExisting: onExisting, preview: true),
      bookId: bookId,
    ),
  );

  @override
  Future<CollectionImportPlan> importApply(
    String bookId,
    CollectionImportUpload upload, {
    required String onExisting,
    String? expectPlanHash,
    ({int start, int end})? range,
  }) async => CollectionImportPlan.fromJson(
    await _data(
      '/collections/${Uri.encodeComponent(bookId)}/import',
      method: 'POST',
      body: _importBody(
        upload,
        onExisting: onExisting,
        expectPlanHash: expectPlanHash,
        range: range,
      ),
      bookId: bookId,
    ),
  );

  @override
  Future<CollectionStats> stats(
    String bookId, {
    String? from,
    String? to,
  }) async => CollectionStats.fromJson(
    await _data(
      '/collections/${Uri.encodeComponent(bookId)}/stats',
      query: {
        if (from != null && from.isNotEmpty) 'from': from,
        if (to != null && to.isNotEmpty) 'to': to,
      },
      bookId: bookId,
    ),
  );

  @override
  Future<CollectionSalesFigures?> salesFor(
    String bookId, {
    required String from,
    required String to,
  }) async {
    final rpc = _salesRpc;
    if (rpc == null) return null;
    final Object? raw;
    try {
      raw = await rpc(from, to);
    } catch (_) {
      return null;
    }
    // One object per scope (`{authored: {collections: [...]}}`), or a
    // one-row set wrapped in an array, as the RPC has answered both ways.
    Map<String, dynamic>? scoped(Object? value) {
      if (value is Map) {
        final authored = value['authored'];
        if (authored is Map) return Map<String, dynamic>.from(authored);
        final collections = value['collections'];
        if (collections is List) return Map<String, dynamic>.from(value);
      }
      if (value is List && value.length == 1) return scoped(value.first);
      return null;
    }

    final authored = scoped(raw);
    final collections = authored?['collections'];
    if (collections is! List) return null;
    for (final entry in collections) {
      if (entry is Map &&
          (entry['collectionId'] ?? entry['collection_id']) == bookId) {
        return CollectionSalesFigures.fromJson(
          Map<String, dynamic>.from(entry),
        );
      }
    }
    return const CollectionSalesFigures();
  }
}

/// The author's words for a console refusal.
CollectionPublisherException collectionPublisherErrorFrom(
  int? statusCode,
  Object? payload,
) {
  final raw = payload is Map ? payload['error'] : null;
  final code =
      raw is String
          ? raw
          : raw is Map
          ? raw['code']?.toString()
          : null;
  final said = raw is Map ? raw['message'] : null;
  final message = switch (code) {
    'route_not_allowed' ||
    'method_not_allowed' => 'Publishing collections is not available here yet.',
    'not_superadmin' || 'not_publisher' || 'publisher_required' =>
      'Your account cannot publish collections yet. Ask ChessEver to make '
          'you a publisher.',
    'forbidden_field' => 'ChessEver sets this for now. Nothing was changed.',
    'paid_disabled' => 'Selling collections is not open yet.',
    'invalid_offer' =>
      said is String && said.trim().isNotEmpty
          ? said.trim()
          : 'Check the prices: the Premium price must be lower.',
    'taken_down' =>
      'ChessEver took this collection down. Ask ChessEver to restore it.',
    'plan_changed' =>
      'The collection changed after the check. Check the file again.',
    'stale_review' =>
      'This collection changed after you opened it. Reload it, then decide.',
    _ => switch (statusCode) {
      401 => 'Your session expired. Sign in again to continue.',
      403 => 'You do not have permission to change this collection.',
      404 => 'This collection is not on ChessEver yet.',
      409 =>
        said is String && said.trim().isNotEmpty && said.length <= 240
            ? said.trim()
            : 'This collection changed after you opened it. Reload it and try again.',
      400 || 422 =>
        said is String && said.trim().isNotEmpty && said.length <= 240
            ? said.trim()
            : "ChessEver couldn't accept these settings.",
      _ => "Couldn't reach ChessEver. Retry when connected.",
    },
  };
  return CollectionPublisherException(
    message,
    code: code,
    statusCode: statusCode,
  );
}

final collectionPublisherProvider = Provider<CollectionPublisher>((ref) {
  final books = ref.watch(libraryBookPublisherProvider);
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(minutes: 3),
    ),
  );
  ref.onDispose(() => dio.close());
  return GamebaseCollectionPublisher(
    dio: dio,
    configured:
        () => books is GamebaseLibraryBookPublisher && books.isConfigured,
    endpoint:
        () =>
            books is GamebaseLibraryBookPublisher
                ? books.memberEndpoint()
                : null,
    salesRpc: (from, to) async {
      final data = await Supabase.instance.client.rpc(
        'affiliate_collection_stats',
        params: {'p_from': from, 'p_to': to},
      );
      return data;
    },
  );
});

/// The signed-in publisher's own books, for the Collections "My books"
/// view. Invalidated after any editor change.
final ownBooksProvider = FutureProvider<List<OwnBook>>((ref) async {
  final publisher = ref.watch(collectionPublisherProvider);
  if (!publisher.isConfigured) {
    throw const CollectionPublisherException(
      'Sign in to publish a collection.',
      code: 'not_configured',
    );
  }
  return publisher.listOwnBooks();
});

/// Whether the signed-in account may publish, as the console sees it.
/// Null while asking, false for a reader account or an unreachable build:
/// the Collections publisher surface simply is not offered then.
final publisherIdentityProvider = FutureProvider<PublisherIdentity?>((
  ref,
) async {
  final publisher = ref.watch(collectionPublisherProvider);
  if (!publisher.isConfigured) return null;
  try {
    return await publisher.me();
  } catch (_) {
    return null;
  }
});

/// How many submitted collections are currently waiting for superadmin review.
/// Resolves to 0 for non-superadmins or unreachable endpoints.
final pendingReviewCountProvider = FutureProvider<int>((ref) async {
  final identity = await ref.watch(publisherIdentityProvider.future);
  if (identity == null || !identity.isSuperadmin) return 0;
  final publisher = ref.watch(collectionPublisherProvider);
  if (!publisher.isConfigured) return 0;
  try {
    final page = await publisher.listBooks(
      filter: AdminBookFilter.review,
      limit: 1,
    );
    return page.total;
  } catch (_) {
    return 0;
  }
});

/// Superadmin collection list for one filter/search/page query.
final adminBooksProvider =
    FutureProvider.family<CollectionBookPage, AdminBooksQuery>((
      ref,
      query,
    ) async {
      final publisher = ref.watch(collectionPublisherProvider);
      if (!publisher.isConfigured) {
        throw const CollectionPublisherException(
          'Sign in to review collections.',
          code: 'not_configured',
        );
      }
      return publisher.listBooks(
        filter: query.filter,
        query: query.query,
        limit: query.limit,
        offset: query.offset,
      );
    });
