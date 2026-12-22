import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'game_view_storage_stub.dart'
    if (dart.library.js_interop) 'game_view_storage_web.dart'
    as storage;

/// Only use partner records the website has already stored on this origin.
PremiumAttribution readPremiumAttribution() => PremiumAttribution.fromStorage(
  read: storage.read,
  write: storage.write,
  now: DateTime.now(),
);

/// Codes checkout refused, as `code|interval`. They stay refused until the
/// page reloads; the website's stored record is left as it is, because a code
/// can cover one plan and not the other.
final _refusedPromos = <String>{};

class PremiumAttribution {
  const PremiumAttribution() : _promo = null, _partner = null, _write = null;

  const PremiumAttribution._(this._promo, this._partner, this._write);

  final String? _promo;
  final Map<String, String>? _partner;
  final void Function(String, String)? _write;

  bool get hasPromo => _discount != null;

  String? get _discount => _promo ?? _partner?['af_sub2'];

  /// Checkout refused this code for [interval]: expired, used up, switched
  /// off, or not valid on that plan.
  void refusePromo(String interval) {
    if (_discount case final code?) _refusedPromos.add('$code|$interval');
  }

  /// What applies to a purchase of [interval]: without a code checkout has
  /// refused for it. The partner stays credited.
  PremiumAttribution forPlan(String interval) {
    if (!_refusedPromos.contains('$_discount|$interval')) return this;
    return PremiumAttribution._(
      null,
      _partner == null ? null : ({..._partner}..remove('af_sub2')),
      _write,
    );
  }

  Map<String, Object?> get checkoutFields => {
    if (_promo != null) 'promo_code': _promo,
    if (_partner != null) 'affiliate_attribution': _partner,
  };

  @visibleForTesting
  factory PremiumAttribution.fromStorage({
    required String? Function(String) read,
    required void Function(String, String) write,
    required DateTime now,
  }) {
    // Match the website's affiliate-attribution.ts validity window. Keep a
    // broken record from suppressing a valid one under the other key.
    Map<String, dynamic>? record(String key) {
      try {
        final raw = read(key);
        if (raw == null || raw.length > 16384) return null;
        final data = jsonDecode(raw);
        if (data is! Map<String, dynamic>) return null;
        final stamp = data['captured_at'];
        if (stamp is! String || stamp.length > 32) return null;
        final captured = DateTime.tryParse(stamp);
        if (captured == null || !captured.isUtc) return null;
        final age = now.difference(captured);
        if (age < const Duration(minutes: -1) ||
            age > const Duration(days: 14)) {
          return null;
        }
        return data;
      } catch (_) {
        return null;
      }
    }

    final promo = _code(record('chessever_web_promo_code')?['code']);
    final partner = record('chessever_web_affiliate_attribution');
    final code = _code(partner?['affiliate_code'], min: 1);
    if (partner == null ||
        code == null ||
        partner['af_status'] != 'Non-organic') {
      return PremiumAttribution._(promo, null, write);
    }
    // Never forward raw URLs, referrers, unknown keys or nested values.
    final fields = <String, String>{
      'affiliate_code': code,
      'af_status': 'Non-organic',
      'captured_at': partner['captured_at'] as String,
      'af_sub1': code,
      if (_code(partner['deep_link_sub1'], min: 1) == code)
        'deep_link_sub1': code,
      if (promo ?? _code(partner['af_sub2']) case final discount?)
        'af_sub2': discount,
    };
    for (final key in const [
      'pid',
      'media_source',
      'campaign',
      'c',
      'af_channel',
      'af_ad',
    ]) {
      final value = partner[key];
      if (value is String &&
          RegExp(r'^[a-zA-Z0-9_ .-]{1,128}$').hasMatch(value)) {
        fields[key] = value;
      }
    }
    return PremiumAttribution._(promo, Map.unmodifiable(fields), write);
  }

  static String? _code(Object? value, {int min = 3}) {
    if (value is! String) return null;
    final code = value.trim().toLowerCase();
    return code.length >= min && RegExp(r'^[a-z0-9_-]{1,48}$').hasMatch(code)
        ? code
        : null;
  }

  /// The website clears this hint on confirmed payment. The server receipt
  /// determines revenue. [amount] is the regular USD price for the full term.
  void rememberCheckout({
    required int tier,
    required String interval,
    required double amount,
  }) {
    if (tier < 1 ||
        tier > 3 ||
        !const {'month', 'year', 'lifetime'}.contains(interval) ||
        !amount.isFinite ||
        amount <= 0) {
      return;
    }
    try {
      _write?.call(
        'chessever_pending_stripe_checkout',
        jsonEncode({
          'tier': tier,
          'interval': interval,
          'amount': amount,
          'currency': 'USD',
          if (_partner != null) 'affiliate_code': _partner['affiliate_code'],
          'created_at': DateTime.now().toUtc().toIso8601String(),
        }),
      );
    } catch (_) {
      // Disabled or full browser storage must never interrupt checkout.
    }
  }
}
