/// How an author offers their own collection (CONTRACT §11): who reads it
/// (the five modes), what it costs (the ladder), and who may take the PGN
/// off the board and how much of it (§8, §10 and the §12 top switch:
/// restricted by default, open to the book or decided per game).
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
import 'package:flutter/foundation.dart' show immutable, kIsWeb;
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/library_book_publication.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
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
    ...offerPatchFrom(before),
    ...copyPatchFrom(before),
  };

  /// The offer triple, when the mode or a price changed; else empty.
  Map<String, Object?> offerPatchFrom(CollectionOfferSettings before) =>
      sameOfferAs(before)
          ? const <String, Object?>{}
          : {
            'access': mode.apiValue,
            'priceTier': sentPriceTier,
            'premiumPriceTier': sentPremiumPriceTier,
          };

  /// `{copyRules}` alone, when the copy rules changed; else empty. A body
  /// holding only these keeps a published book published (§10.2).
  Map<String, Object?> copyPatchFrom(CollectionOfferSettings before) =>
      copyRules == before.copyRules
          ? const <String, Object?>{}
          : {'copyRules': copyRules.toJson()};
}

/// One game of the author's collection as the console lists it, with what a
/// copy of it holds (CONTRACT §10.2): [copyOverride], its own entry in
/// `gameCopy` (null when it follows the book), and who may copy it
/// (CONTRACT §12): [accessOverride], its own entry in `gameAccess` (null
/// when it has none, which reads as restricted), and [access], the
/// effective reader the server sent.
@immutable
class CollectionGameCopyRow {
  const CollectionGameCopyRow({
    required this.card,
    this.copyOverride,
    this.accessOverride,
    this.access,
  });

  final CollectionGameCard card;
  final CollectionCopyLevel? copyOverride;

  /// The game's own `metadata.gameAccess` entry, or null when it has none.
  final CollectionGameAccess? accessOverride;

  /// Who may copy this game now, as the server resolved it (its entry,
  /// else restricted). Null from a server that does not send one.
  final CollectionGameAccess? access;

  String get id => card.id;

  /// Who may copy this game: its own entry, else the server's effective
  /// answer, else restricted (a missing entry never opens a game).
  CollectionGameAccess get effectiveAccess =>
      accessOverride ?? access ?? CollectionGameAccess.restricted;

  /// Reads one card of `GET /api/superadmin/collections/:id/games`.
  factory CollectionGameCopyRow.fromConsoleJson(Map<String, dynamic> json) =>
      CollectionGameCopyRow(
        card: CollectionGameCard.fromJson(json),
        copyOverride: CollectionCopyLevel.tryParse(json['copyOverride']),
        accessOverride: CollectionGameAccess.tryParse(json['accessOverride']),
        access: CollectionGameAccess.tryParse(json['access']),
      );

  CollectionGameCopyRow withOverride(CollectionCopyLevel? level) =>
      CollectionGameCopyRow(
        card: card,
        copyOverride: level,
        accessOverride: accessOverride,
        access: access,
      );

  CollectionGameCopyRow withAccess(CollectionGameAccess? access) =>
      CollectionGameCopyRow(
        card: card,
        copyOverride: copyOverride,
        accessOverride: access,
        access: access,
      );
}

/// Gamebase takes at most this many `gameCopy` entries in one PATCH.
const int kCollectionGameCopyMax = 500;

/// The `gameCopy` PATCH bodies that give [gameIds] the level [level] (null
/// removes their entry, so they follow the book), at most
/// [kCollectionGameCopyMax] games each. Each body holds only `gameCopy`, so
/// a published book stays published (§10.2).
List<Map<String, Object?>> collectionGameCopyBodies(
  Iterable<String> gameIds,
  CollectionCopyLevel? level,
) {
  final ids = <String>{
    for (final id in gameIds)
      if (id.trim().isNotEmpty) id.trim(),
  }.toList(growable: false);
  return [
    for (var start = 0; start < ids.length; start += kCollectionGameCopyMax)
      {
        'gameCopy': {
          for (final id in ids.skip(start).take(kCollectionGameCopyMax))
            id: level?.wireName,
        },
      },
  ];
}

/// Gamebase takes at most this many `gameAccess` entries in one PATCH.
const int kCollectionGameAccessMax = 500;

/// The `gameAccess` PATCH bodies that give [gameIds] the access [access]
/// (null removes their entry, which then reads as restricted), at most
/// [kCollectionGameAccessMax] games each. Each body holds only `gameAccess`,
/// so a published book stays published (§12, as §10.2 for `gameCopy`).
List<Map<String, Object?>> collectionGameAccessBodies(
  Iterable<String> gameIds,
  CollectionGameAccess? access,
) {
  final ids = <String>{
    for (final id in gameIds)
      if (id.trim().isNotEmpty) id.trim(),
  }.toList(growable: false);
  return [
    for (var start = 0; start < ids.length; start += kCollectionGameAccessMax)
      {
        'gameAccess': {
          for (final id in ids.skip(start).take(kCollectionGameAccessMax))
            id: access?.wireName,
        },
      },
  ];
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
  // The Mac App Store edition has no ads.
  CollectionMode.premium when !kIsWeb && isMacAppStore =>
    'Premium members read it. Others can subscribe.',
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
  const CollectionOfferException(
    this.message, {
    this.code,
    this.statusCode,
    this.copyRulesSaved = false,
  });

  final String message;
  final String? code;
  final int? statusCode;

  /// The copy rules of the same save were sent and accepted before the
  /// offer was refused: the form keeps them as saved.
  final bool copyRulesSaved;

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
  ///
  /// The offer is checked only when it changed. When the copy rules and the
  /// offer both changed, the copy rules are saved first on their own; an
  /// offer refused after that throws a [CollectionOfferException] with
  /// [CollectionOfferException.copyRulesSaved] set.
  Future<CollectionOfferSettings> save(
    String bookId, {
    required CollectionOfferSettings before,
    required CollectionOfferSettings after,
  });

  /// Every game of the collection, in its order, with its copy level.
  Future<List<CollectionGameCopyRow>> listGames(String bookId);

  /// Gives [gameIds] the copy level [level] (null: the book's), in bodies
  /// holding only `gameCopy`, [kCollectionGameCopyMax] games at a time.
  Future<void> setGameCopy(
    String bookId,
    Iterable<String> gameIds,
    CollectionCopyLevel? level,
  );

  /// Gives [gameIds] the access [access] (null: no entry of their own,
  /// which reads as restricted), in bodies holding only `gameAccess`,
  /// [kCollectionGameAccessMax] games at a time (CONTRACT §12).
  Future<void> setGameAccess(
    String bookId,
    Iterable<String> gameIds,
    CollectionGameAccess? access,
  );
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
    final offer = after.offerPatchFrom(before);
    final copy = after.copyPatchFrom(before);
    if (offer.isEmpty && copy.isEmpty) return before;
    // An offer that did not change is not the author's to fix: a book left
    // on a sold mode while selling is closed still takes copy rules.
    if (offer.isNotEmpty) {
      final problem = after.problem;
      if (problem != null) throw CollectionOfferException(problem);
    }
    if (offer.isNotEmpty && copy.isNotEmpty) {
      // Copy rules first, alone, so a refused offer never takes them with
      // it (and a copy-only body keeps a live book live, §10.2).
      await _request(bookId, 'PATCH', body: copy);
      try {
        await _request(bookId, 'PATCH', body: offer);
      } on CollectionOfferException catch (e) {
        throw CollectionOfferException(
          'The copy rules were saved. How readers get it was not: '
          '${e.message}',
          code: e.code,
          statusCode: e.statusCode,
          copyRulesSaved: true,
        );
      }
    } else {
      await _request(bookId, 'PATCH', body: offer.isEmpty ? copy : offer);
    }
    // The console's own view, with the status a mode change set.
    return _request(bookId, 'GET');
  }

  /// The most games one read asks for (gamebase's own cap), and the most
  /// reads, so a runaway answer cannot loop for ever.
  static const int _gamesPage = 200;
  static const int _gamesPagesMax = 100;

  @override
  Future<List<CollectionGameCopyRow>> listGames(String bookId) async {
    final endpoint = _endpointFor(bookId);
    final rows = <CollectionGameCopyRow>[];
    for (var page = 0; page < _gamesPagesMax; page++) {
      final Map<String, dynamic>? data;
      try {
        final response = await _dio.get<Map<String, dynamic>>(
          '${endpoint.base}/api/superadmin/collections/'
          '${Uri.encodeComponent(bookId)}/games',
          queryParameters: {'limit': _gamesPage, 'offset': rows.length},
          options: Options(
            followRedirects: false,
            maxRedirects: 0,
            headers: endpoint.headers,
          ),
        );
        final raw = response.data?['data'];
        data = raw is Map ? Map<String, dynamic>.from(raw) : null;
      } on DioException catch (error) {
        throw collectionOfferErrorFrom(
          error.response?.statusCode,
          error.response?.data,
          saving: false,
        );
      }
      final items = data?['items'];
      if (data == null || items is! List) {
        throw const CollectionOfferException(
          "Couldn't read this collection's games.",
        );
      }
      for (final item in items) {
        if (item is Map) {
          rows.add(
            CollectionGameCopyRow.fromConsoleJson(
              Map<String, dynamic>.from(item),
            ),
          );
        }
      }
      // `total` decides when it is given: a server that pages by fewer than
      // [_gamesPage] games still has its later pages read. A short page
      // ends the read only when there is no total.
      final total = data['total'];
      if (items.isEmpty ||
          (total is num ? rows.length >= total : items.length < _gamesPage)) {
        break;
      }
    }
    return rows;
  }

  @override
  Future<void> setGameCopy(
    String bookId,
    Iterable<String> gameIds,
    CollectionCopyLevel? level,
  ) async {
    for (final body in collectionGameCopyBodies(gameIds, level)) {
      await _request(bookId, 'PATCH', body: body);
    }
  }

  @override
  Future<void> setGameAccess(
    String bookId,
    Iterable<String> gameIds,
    CollectionGameAccess? access,
  ) async {
    for (final body in collectionGameAccessBodies(gameIds, access)) {
      await _request(bookId, 'PATCH', body: body);
    }
  }

  ({String base, Map<String, String> headers}) _endpointFor(String bookId) {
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
    return endpoint;
  }

  Future<CollectionOfferSettings> _request(
    String bookId,
    String method, {
    Map<String, Object?>? body,
  }) async {
    final endpoint = _endpointFor(bookId);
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
