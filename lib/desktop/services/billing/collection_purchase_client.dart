/// Buying one collection through Stripe Checkout, for the website downloads
/// and app.chessever.com (Trello #1457, CONTRACT §3.2 and §5).
///
/// Talks to the `collection-purchase` edge function with this account's
/// bearer, the way [DesktopBillingService] talks to `stripe-checkout`. The
/// function decides the price, builds the return URLs and grants the
/// purchase; this client only asks, opens Checkout, and confirms.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/services/desktop_env.dart';
import 'package:chessever/repository/gamebase/collections/collection_offer.dart';
import 'package:chessever/repository/gamebase/collections/collection_offers_channel.dart';

/// The edge function's slug.
const String kCollectionPurchaseFunction = 'collection-purchase';

/// Where Stripe sends the reader back (CONTRACT §3.2 `return_to`). The server
/// builds the URLs; the client names one of these.
const String kCollectionReturnDesktop = 'desktop';
const String kCollectionReturnDesktopDev = 'desktop-dev';
const String kCollectionReturnWeb = 'web';

/// `web` in the browser; on desktop `desktop` for a release build (the
/// `chessever://` scheme) and `desktop-dev` otherwise
/// (`chessever-development://`), matching [DesktopBuildIdentity.urlScheme].
String collectionCheckoutReturnTo({
  required bool isWeb,
  required bool isRelease,
}) {
  if (isWeb) return kCollectionReturnWeb;
  return isRelease ? kCollectionReturnDesktop : kCollectionReturnDesktopDev;
}

/// The browser is only ever handed a real Stripe Checkout page, the same
/// guard as the Premium checkout.
bool isStripeCheckoutUrl(String url) {
  final uri = Uri.tryParse(url);
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host == 'checkout.stripe.com' &&
      uri.userInfo.isEmpty &&
      !uri.hasPort;
}

/// A Checkout Session id as Stripe writes it. Anything else in a return
/// link is ignored.
final RegExp _sessionIdPattern = RegExp(r'^cs_[A-Za-z0-9_]{8,250}$');

bool isCollectionCheckoutSessionId(String? value) =>
    value != null && _sessionIdPattern.hasMatch(value);

/// The `collection` object of the function's answers.
@immutable
class CollectionPurchaseTarget {
  const CollectionPurchaseTarget({
    required this.id,
    required this.slug,
    required this.title,
    this.coverUrl,
  });

  final String id;
  final String slug;
  final String title;
  final String? coverUrl;

  static CollectionPurchaseTarget? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final slug = raw['slug']?.toString().trim() ?? '';
    if (slug.isEmpty) return null;
    final cover = raw['cover_url']?.toString().trim() ?? '';
    return CollectionPurchaseTarget(
      id: raw['id']?.toString().trim() ?? '',
      slug: slug,
      title: (raw['title']?.toString().trim() ?? '').ifEmpty(slug),
      coverUrl: cover.isEmpty ? null : cover,
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// One product of the `status` answer.
@immutable
class CollectionPurchaseQuote {
  const CollectionPurchaseQuote({
    required this.productId,
    required this.usdCents,
  });

  final String productId;
  final int usdCents;

  String get label => formatCollectionUsd(usdCents);

  static CollectionPurchaseQuote? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['product_id']?.toString().trim() ?? '';
    final cents = _int(raw['usd_cents']);
    if (id.isEmpty || cents == null || cents <= 0) return null;
    return CollectionPurchaseQuote(productId: id, usdCents: cents);
  }
}

/// `{action:"status"}`: what this account would pay, and whether it can.
@immutable
class CollectionPurchaseStatus {
  const CollectionPurchaseStatus({
    required this.mode,
    required this.owned,
    required this.salesOpen,
    required this.premiumEligible,
    this.viewerPrice,
    this.price,
    this.full,
    this.premium,
    this.collection,
  });

  final CollectionMode? mode;
  final bool owned;
  final bool salesOpen;
  final bool premiumEligible;
  final CollectionViewerPrice? viewerPrice;

  /// What this account pays (`product_id`, `usd_cents`).
  final CollectionPurchaseQuote? price;
  final CollectionPurchaseQuote? full;
  final CollectionPurchaseQuote? premium;
  final CollectionPurchaseTarget? collection;

  factory CollectionPurchaseStatus.fromJson(Map<String, dynamic> json) =>
      CollectionPurchaseStatus(
        mode: CollectionMode.tryParse(json['mode']),
        owned: json['owned'] == true,
        salesOpen: json['sales_open'] == true,
        premiumEligible: json['premium_eligible'] == true,
        viewerPrice: CollectionViewerPrice.tryParse(json['viewer_price']),
        price: CollectionPurchaseQuote.tryParse({
          'product_id': json['product_id'],
          'usd_cents': json['usd_cents'],
        }),
        full: CollectionPurchaseQuote.tryParse(json['full']),
        premium: CollectionPurchaseQuote.tryParse(json['premium']),
        collection: CollectionPurchaseTarget.tryParse(json['collection']),
      );
}

/// `{action:"checkout"}`: the Stripe page to open.
@immutable
class CollectionCheckout {
  const CollectionCheckout({required this.url, required this.sessionId});

  final String url;
  final String sessionId;
}

/// What `confirm` found for a Checkout Session.
enum CollectionConfirmState {
  /// Paid and recorded: the collection is the reader's.
  granted,

  /// Complete, but the payment has not cleared yet (a delayed method).
  processing,

  /// Not paid yet: Checkout is still open.
  open,

  /// Checkout ran out of time without a payment.
  expired,

  /// Paid, then refunded.
  refunded;

  static CollectionConfirmState? tryParse(Object? raw) => switch (raw
      ?.toString()
      .trim()
      .toLowerCase()) {
    'granted' => CollectionConfirmState.granted,
    'processing' => CollectionConfirmState.processing,
    'open' => CollectionConfirmState.open,
    'expired' => CollectionConfirmState.expired,
    'refunded' => CollectionConfirmState.refunded,
    _ => null,
  };

  /// Nothing more will change for this session: stop asking.
  bool get isFinal => this != processing && this != open;
}

/// `{action:"confirm"}`'s answer.
@immutable
class CollectionPurchaseConfirmation {
  const CollectionPurchaseConfirmation({
    required this.state,
    this.collection,
    this.amountMinor,
    this.currency,
  });

  final CollectionConfirmState state;
  final CollectionPurchaseTarget? collection;
  final int? amountMinor;
  final String? currency;

  bool get granted => state == CollectionConfirmState.granted;

  static CollectionPurchaseConfirmation? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final state = CollectionConfirmState.tryParse(raw['state']);
    if (state == null) return null;
    final currency = raw['currency']?.toString().trim() ?? '';
    return CollectionPurchaseConfirmation(
      state: state,
      collection: CollectionPurchaseTarget.tryParse(raw['collection']),
      amountMinor: _int(raw['amount_minor']),
      currency: currency.isEmpty ? null : currency,
    );
  }
}

/// The function refused: [code] is its machine-readable reason
/// (`already_owned`, `not_for_sale`, `sales_closed`, `sign_in_required`, …).
class CollectionPurchaseException implements Exception {
  const CollectionPurchaseException(this.code, {this.statusCode, this.message});

  final String code;
  final int? statusCode;
  final String? message;

  bool get alreadyOwned => code == 'already_owned';
  bool get salesClosed => code == 'sales_closed';
  bool get notForSale => code == 'not_for_sale';
  bool get signInRequired => code == 'sign_in_required';

  /// What the reader is told.
  String get userMessage => switch (code) {
    'already_owned' => 'You already own this collection.',
    'sales_closed' => 'Sales are paused. Please try again later.',
    'not_for_sale' => 'This collection is not for sale right now.',
    'sign_in_required' => 'Sign in to buy this collection.',
    'not_sold_here' => 'This collection is not sold in this app.',
    _ => "Couldn't start checkout. Please try again.",
  };

  @override
  String toString() =>
      'CollectionPurchaseException($code${statusCode == null ? '' : ', HTTP $statusCode'})';
}

/// Calls `collection-purchase`. Never used in the Mac App Store edition,
/// which sells nothing in v1: every call throws there.
class CollectionPurchaseClient {
  CollectionPurchaseClient({
    http.Client? client,
    Future<Session?> Function({required bool forceRefresh})? activeSession,
    String? baseUrl,
    String? channel,
    Duration timeout = const Duration(seconds: 20),
  }) : _http = client ?? http.Client(),
       _activeSessionOverride = activeSession,
       _baseUrlOverride = baseUrl,
       _channel = channel ?? currentCollectionOffersChannel(),
       _timeout = timeout;

  final http.Client _http;
  final Future<Session?> Function({required bool forceRefresh})?
  _activeSessionOverride;
  final String? _baseUrlOverride;
  final String _channel;
  final Duration _timeout;

  /// The channel this build buys through (`stripe` here).
  String get channel => _channel;

  /// Whether this build may sell at all.
  bool get sells => collectionChannelSells(_channel);

  String get _baseUrl {
    final override = _baseUrlOverride;
    if (override != null) return override.replaceFirst(RegExp(r'/+$'), '');
    final billing = DesktopEnv.maybeGet('BILLING_API_BASE');
    if (billing != null && billing.isNotEmpty) {
      return billing.replaceFirst(RegExp(r'/+$'), '');
    }
    final supabaseUrl = DesktopEnv.require('SUPABASE_URL');
    return '${supabaseUrl.replaceFirst(RegExp(r'/+$'), '')}/functions/v1';
  }

  Future<Session?> _activeSession({required bool forceRefresh}) async {
    final override = _activeSessionOverride;
    if (override != null) return override(forceRefresh: forceRefresh);
    final auth = Supabase.instance.client.auth;
    var session = auth.currentSession;
    if (session == null) return null;
    if (forceRefresh || session.isExpired) {
      final refreshed = await auth.refreshSession();
      session = refreshed.session ?? auth.currentSession;
    }
    return session;
  }

  /// What this account would pay for [collection] (a slug or an id).
  Future<CollectionPurchaseStatus> status(String collection) async {
    final body = await _post({
      'action': 'status',
      'collection': collection,
      'channel': _channel,
    });
    return CollectionPurchaseStatus.fromJson(body);
  }

  /// Creates (or reuses) a Checkout Session for [collection]. Only a real
  /// `https://checkout.stripe.com` page ever leaves this method.
  Future<CollectionCheckout> checkout(
    String collection, {
    required String returnTo,
  }) async {
    if (returnTo != kCollectionReturnDesktop &&
        returnTo != kCollectionReturnDesktopDev &&
        returnTo != kCollectionReturnWeb) {
      throw ArgumentError.value(returnTo, 'returnTo');
    }
    final body = await _post({
      'action': 'checkout',
      'collection': collection,
      'return_to': returnTo,
    }, forceRefresh: true);
    final url = body['url']?.toString() ?? '';
    final sessionId = body['session_id']?.toString() ?? '';
    if (!isStripeCheckoutUrl(url) ||
        !isCollectionCheckoutSessionId(sessionId)) {
      throw const CollectionPurchaseException('invalid_checkout');
    }
    return CollectionCheckout(url: url, sessionId: sessionId);
  }

  /// Asks the server what became of a Checkout Session. The server checks
  /// that the session belongs to this account and records a paid one.
  Future<CollectionPurchaseConfirmation> confirm(String sessionId) async {
    if (!isCollectionCheckoutSessionId(sessionId)) {
      throw const CollectionPurchaseException('invalid_session');
    }
    final body = await _post({'action': 'confirm', 'session_id': sessionId});
    final parsed = CollectionPurchaseConfirmation.tryParse(body);
    if (parsed == null) {
      throw const CollectionPurchaseException('invalid_confirmation');
    }
    return parsed;
  }

  Future<Map<String, dynamic>> _post(
    Map<String, Object?> payload, {
    bool forceRefresh = false,
  }) async {
    if (!sells) {
      throw const CollectionPurchaseException('not_sold_here');
    }
    final session = await _activeSession(forceRefresh: forceRefresh);
    if (session == null || session.user.isAnonymous) {
      throw const CollectionPurchaseException('sign_in_required');
    }
    final response = await _http
        .post(
          Uri.parse('$_baseUrl/$kCollectionPurchaseFunction'),
          headers: {
            'authorization': 'Bearer ${session.accessToken}',
            'content-type': 'application/json',
            'accept': 'application/json',
          },
          body: jsonEncode(payload),
        )
        .timeout(_timeout);
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      // A gateway can answer with an HTML error page.
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code =
          decoded is Map
              ? (decoded['code'] ?? decoded['error'])?.toString()
              : null;
      throw CollectionPurchaseException(
        code == null || code.isEmpty ? 'http_${response.statusCode}' : code,
        statusCode: response.statusCode,
        message:
            decoded is Map && decoded['message'] is String
                ? decoded['message'] as String
                : null,
      );
    }
    if (decoded is! Map) {
      throw CollectionPurchaseException(
        'invalid_response',
        statusCode: response.statusCode,
      );
    }
    return Map<String, dynamic>.from(decoded);
  }
}

int? _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

/// The client every dialog and return handler uses. A provider so a test can
/// stand in for the function.
final collectionPurchaseClientProvider = Provider<CollectionPurchaseClient>(
  (_) => CollectionPurchaseClient(),
);

/// Asks `confirm` every [period] until the session is settled or [timeout]
/// passes, while [active] holds. Yields each answer; a failed read is one
/// more wait, not an answer.
Stream<CollectionPurchaseConfirmation> pollCollectionConfirm(
  CollectionPurchaseClient client,
  String sessionId, {
  Duration period = const Duration(seconds: 3),
  Duration timeout = const Duration(minutes: 3),
  bool Function()? active,
  DateTime Function() now = DateTime.now,
}) async* {
  final deadline = now().add(timeout);
  while ((active?.call() ?? true) && now().isBefore(deadline)) {
    try {
      final answer = await client.confirm(sessionId);
      yield answer;
      if (answer.state.isFinal) return;
    } on CollectionPurchaseException catch (e) {
      // A session that is not this account's, or not a session at all,
      // will not change by asking again.
      if (e.statusCode == 403 || e.statusCode == 404) rethrow;
    } catch (_) {
      // Network trouble: ask again on the next beat.
    }
    if (!(active?.call() ?? true)) return;
    await Future<void>.delayed(period);
  }
}
