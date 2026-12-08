/// How an author offers their own collection (CONTRACT §11): who reads it
/// (the five modes), what it costs (the ladder), and who may take the PGN
/// off the board and how much of it (§8 and §10).
///
/// Library publication never writes these (§2.5). They are read and set on
/// the console route for that one collection,
/// `GET` / `PATCH /api/superadmin/collections/:id`, through the same
/// gamebase proxy and the same member bearer as book publishing. Gamebase
/// decides who may set what: the owning publisher on their own book, a
/// superadmin on any; a paid mode only while paid collections are switched
/// on; and a change of mode or price sends a published book back to review.
library;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/library_book_publication.dart';
import 'package:chessever/repository/gamebase/collections/collection_price_ladder.dart';
import 'package:chessever/repository/gamebase/collections/collections_models.dart';

/// Every mode an author can choose, in the order the form lists them.
const List<CollectionMode> kCollectionOfferModes = [
  CollectionMode.free,
  CollectionMode.premium,
  CollectionMode.premiumOrPaid,
  CollectionMode.paid,
  CollectionMode.paidDiscount,
];

/// A collection's offer and copy rules as the console reads them.
@immutable
class CollectionOfferSettings {
  const CollectionOfferSettings({
    required this.mode,
    this.priceTier,
    this.premiumPriceTier,
    this.copyRules = CollectionCopyRules.defaults,
    this.paidEnabled = false,
    this.status,
  });

  final CollectionMode mode;

  /// The ladder tier readers pay. Only a sold mode has one.
  final int? priceTier;

  /// The exclusive Premium price. Only [CollectionMode.paidDiscount].
  final int? premiumPriceTier;

  final CollectionCopyRules copyRules;

  /// Whether gamebase sells collections at all (`COLLECTIONS_PAID_ENABLED`).
  /// While false a sold mode is refused, so the form leaves them out.
  final bool paidEnabled;

  /// The book's status as the console saw it (`draft`, `published`, …).
  final String? status;

  bool get isPublished => status == 'published';

  /// Reads the console's collection detail (`mode`, `priceTier`,
  /// `premiumPriceTier`, `paidEnabled`, `copyRules`). A server from before
  /// the modes sends `access` only.
  factory CollectionOfferSettings.fromConsoleJson(Map<String, dynamic> json) {
    final mode =
        CollectionMode.tryParse(json['mode']) ??
        CollectionMode.tryParse(json['accessOverride']) ??
        CollectionMode.tryParse(json['access']) ??
        CollectionMode.premium;
    int? tier(Object? raw) {
      final value = raw is num ? raw.toInt() : null;
      return isCollectionLadderTier(value) ? value : null;
    }

    return CollectionOfferSettings(
      mode: mode,
      priceTier: mode.isPaid ? tier(json['priceTier']) : null,
      premiumPriceTier:
          mode.hasPremiumPrice ? tier(json['premiumPriceTier']) : null,
      copyRules:
          CollectionCopyRules.tryParse(json['copyRules']) ??
          CollectionCopyRules.defaults,
      paidEnabled: json['paidEnabled'] == true,
      status: json['status'] is String ? json['status'] as String : null,
    );
  }

  CollectionOfferSettings copyWith({
    CollectionMode? mode,
    int? Function()? priceTier,
    int? Function()? premiumPriceTier,
    CollectionCopyRules? copyRules,
  }) => CollectionOfferSettings(
    mode: mode ?? this.mode,
    priceTier: priceTier == null ? this.priceTier : priceTier(),
    premiumPriceTier:
        premiumPriceTier == null ? this.premiumPriceTier : premiumPriceTier(),
    copyRules: copyRules ?? this.copyRules,
    paidEnabled: paidEnabled,
    status: status,
  );

  /// The tiers this offer actually sends: a mode keeps only the prices it
  /// has, so switching from a sold mode to Premium clears them.
  int? get sentPriceTier => mode.isPaid ? priceTier : null;
  int? get sentPremiumPriceTier =>
      mode.hasPremiumPrice ? premiumPriceTier : null;

  /// What is wrong with the offer, in the author's words, or null. Mirrors
  /// gamebase's `invalid_offer` check so nothing is sent that it refuses.
  String? get problem {
    if (mode.isPaid && !paidEnabled) {
      return 'Selling collections is not open yet. Choose Free or Premium.';
    }
    if (mode.isPaid && !isCollectionLadderTier(priceTier)) {
      return 'Choose a price.';
    }
    if (mode.hasPremiumPrice) {
      final premium = premiumPriceTier;
      if (!isCollectionLadderTier(premium)) {
        return 'Choose the Premium price.';
      }
      if (premium! >= priceTier!) {
        return 'The Premium price must be lower than the price.';
      }
    }
    return null;
  }

  /// Whether [other] offers the book the same way (mode and prices).
  bool sameOfferAs(CollectionOfferSettings other) =>
      other.mode == mode &&
      other.sentPriceTier == sentPriceTier &&
      other.sentPremiumPriceTier == sentPremiumPriceTier;

  /// The PATCH body that turns [before] into this: the offer triple only
  /// when the mode or a price changed (a change sends a published book
  /// back to review), the whole copy rules only when they changed (a
  /// copy-only change keeps it published, CONTRACT §10.2).
  Map<String, Object?> patchFrom(CollectionOfferSettings before) => {
    if (!sameOfferAs(before)) ...{
      'access': mode.apiValue,
      'priceTier': sentPriceTier,
      'premiumPriceTier': sentPremiumPriceTier,
    },
    if (copyRules != before.copyRules) 'copyRules': copyRules.toJson(),
  };
}

/// Words for the modes, as the author reads them in the form.
String collectionOfferModeLabel(CollectionMode mode) => switch (mode) {
  CollectionMode.free => 'Free for everyone',
  CollectionMode.premium => 'Premium members',
  CollectionMode.premiumOrPaid => 'Free with Premium, or buy it',
  CollectionMode.paid => 'Sold to everyone',
  CollectionMode.paidDiscount => 'Sold, Premium pays less',
};

/// The line under each mode: who reads and who pays.
String collectionOfferModeDetail(CollectionMode mode) => switch (mode) {
  CollectionMode.free => 'Every reader opens it, with no popup.',
  CollectionMode.premium =>
    'Premium members read it. Others can watch an ad or subscribe.',
  CollectionMode.premiumOrPaid =>
    'Premium members read it free. Others buy it at your price or subscribe.',
  CollectionMode.paid =>
    'Everyone buys it at your price, Premium members included.',
  CollectionMode.paidDiscount =>
    'Everyone buys it. Premium members pay an exclusive lower price.',
};

/// The console refused or could not be reached.
class CollectionOfferException implements Exception {
  const CollectionOfferException(this.message, {this.code, this.statusCode});

  final String message;
  final String? code;
  final int? statusCode;

  /// The account cannot set offers at all (not a publisher, or an older
  /// server that keeps the mode for staff). The form says so instead of
  /// offering choices that would be refused.
  bool get notAllowed =>
      code == 'not_superadmin' || code == 'forbidden' || statusCode == 403;

  /// This build's proxy or server does not carry the route yet.
  bool get unavailable =>
      code == 'route_not_allowed' ||
      code == 'method_not_allowed' ||
      code == 'not_configured';

  @override
  String toString() => 'CollectionOfferException($code, $statusCode): $message';
}

abstract class CollectionOfferPublisher {
  /// Whether this build may ask at all (a production account on the
  /// production proxy, or the explicit test setup).
  bool get isConfigured;

  Future<CollectionOfferSettings> load(String bookId);

  /// Sends what changed between [before] and [after], and answers the
  /// console's view afterwards. Nothing is sent when nothing changed.
  Future<CollectionOfferSettings> save(
    String bookId, {
    required CollectionOfferSettings before,
    required CollectionOfferSettings after,
  });
}

class GamebaseCollectionOfferPublisher implements CollectionOfferPublisher {
  GamebaseCollectionOfferPublisher({
    required Dio dio,
    required ({String base, Map<String, String> headers})? Function() endpoint,
    bool Function()? configured,
  }) : _dio = dio,
       _endpoint = endpoint,
       _configured = configured;

  final Dio _dio;
  final ({String base, Map<String, String> headers})? Function() _endpoint;
  final bool Function()? _configured;

  @override
  bool get isConfigured => _configured?.call() ?? true;

  static final RegExp _id = RegExp(r'^[0-9a-fA-F-]{36}$');

  @override
  Future<CollectionOfferSettings> load(String bookId) =>
      _request(bookId, 'GET');

  @override
  Future<CollectionOfferSettings> save(
    String bookId, {
    required CollectionOfferSettings before,
    required CollectionOfferSettings after,
  }) async {
    final problem = after.problem;
    if (problem != null) throw CollectionOfferException(problem);
    final body = after.patchFrom(before);
    if (body.isEmpty) return before;
    await _request(bookId, 'PATCH', body: body);
    // The console's own view, with the status a mode change set.
    return _request(bookId, 'GET');
  }

  Future<CollectionOfferSettings> _request(
    String bookId,
    String method, {
    Map<String, Object?>? body,
  }) async {
    if (!_id.hasMatch(bookId)) {
      throw const CollectionOfferException(
        'Save the collection first, then choose how it is offered.',
        code: 'no_book',
      );
    }
    final endpoint = isConfigured ? _endpoint() : null;
    if (endpoint == null) {
      throw const CollectionOfferException(
        'Sign in to choose how this collection is offered.',
        code: 'not_configured',
      );
    }
    try {
      final response = await _dio.request<Map<String, dynamic>>(
        '${endpoint.base}/api/superadmin/collections/${Uri.encodeComponent(bookId)}',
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
        // A PATCH answer is not read: [save] asks the console again.
        if (method == 'PATCH') {
          return const CollectionOfferSettings(mode: CollectionMode.premium);
        }
        throw const CollectionOfferException(
          "Couldn't read how this collection is offered.",
        );
      }
      return CollectionOfferSettings.fromConsoleJson(
        Map<String, dynamic>.from(data),
      );
    } on DioException catch (error) {
      throw collectionOfferErrorFrom(
        error.response?.statusCode,
        error.response?.data,
        saving: method == 'PATCH',
      );
    }
  }
}

/// The author's words for a console refusal.
CollectionOfferException collectionOfferErrorFrom(
  int? statusCode,
  Object? payload, {
  required bool saving,
}) {
  final raw = payload is Map ? payload['error'] : null;
  final code =
      raw is String
          ? raw
          : raw is Map
          ? raw['code']?.toString()
          : null;
  final said = raw is Map ? raw['message'] : null;
  final message = switch (code) {
    'route_not_allowed' || 'method_not_allowed' =>
      'Choosing how a collection is offered is not available here yet.',
    'not_superadmin' =>
      'Your account cannot set how collections are offered yet. Ask '
          'ChessEver to make you a publisher.',
    'forbidden_field' =>
      saving
          ? 'ChessEver sets the mode and price of this collection for now. '
              'Nothing was changed.'
          : 'ChessEver sets how this collection is offered for now.',
    'paid_disabled' =>
      'Selling collections is not open yet. Choose Free or Premium.',
    'invalid_offer' =>
      said is String && said.trim().isNotEmpty
          ? said.trim()
          : 'Check the prices: the Premium price must be lower.',
    'taken_down' =>
      'ChessEver took this collection down. Ask ChessEver to restore it.',
    _ => switch (statusCode) {
      401 => 'Your session expired. Sign in again to continue.',
      403 => 'You do not have permission to change this collection.',
      404 =>
        'This collection is not on ChessEver yet. Save it first, then '
            'choose how it is offered.',
      400 || 422 =>
        said is String && said.trim().isNotEmpty && said.length <= 240
            ? said.trim()
            : "ChessEver couldn't accept these settings.",
      _ =>
        saving
            ? "Couldn't save. Your choices are still here. Retry when connected."
            : "Couldn't load how this collection is offered. Retry when connected.",
    },
  };
  return CollectionOfferException(message, code: code, statusCode: statusCode);
}

final collectionOfferPublisherProvider = Provider<CollectionOfferPublisher>((
  ref,
) {
  final books = ref.watch(libraryBookPublisherProvider);
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 60),
    ),
  );
  ref.onDispose(() => dio.close());
  return GamebaseCollectionOfferPublisher(
    dio: dio,
    configured:
        () => books is GamebaseLibraryBookPublisher && books.isConfigured,
    endpoint:
        () =>
            books is GamebaseLibraryBookPublisher
                ? books.memberEndpoint()
                : null,
  );
});
