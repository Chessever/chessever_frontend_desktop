import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'game_view_storage_stub.dart'
    if (dart.library.js_interop) 'game_view_storage_web.dart'
    as storage;

/// The partner a visit came from, and the referral a later signup earns it.
///
/// The website did both on every page (affiliate-attribution.ts and
/// affiliate-signup-client.ts) until this app took over game and position
/// search links, where partners send most visitors. The record is the one
/// [PremiumAttribution] reads at checkout, with the same 14 days, and the
/// server still decides who is credited (`/api/affiliate/signup`).
class PartnerAttribution {
  PartnerAttribution({
    required String? Function(String) read,
    required void Function(String, String) write,
    required Future<String?> Function(String token, Map<String, String> record)
    post,
    DateTime Function() now = DateTime.now,
  }) : _read = read,
       _write = write,
       _post = post,
       _now = now;

  /// The browser's own storage and the live endpoint.
  static final browser = PartnerAttribution(
    read: storage.read,
    write: storage.write,
    post: _send,
  );

  static const _key = 'chessever_web_affiliate_attribution';
  static const _laterKey = 'chessever_web_affiliate_later';
  static const _maxLater = 3;
  static final _codes = RegExp(r'^[a-z0-9_-]{1,48}$');
  static final _plain = RegExp(r'^[a-zA-Z0-9_ .-]{1,128}$');
  static bool _started = false;

  final String? Function(String) _read;
  final void Function(String, String) _write;
  final Future<String?> Function(String, Map<String, String>) _post;
  final DateTime Function() _now;
  final _answered = <String>{};
  final _pending = <String, Future<void>>{};

  /// Credit signups from now on. Needs Supabase; [capture] does not, and runs
  /// first, with the address the page was opened at.
  static void start() {
    if (_started) return;
    _started = true;
    final auth = Supabase.instance.client.auth;
    void report(Session? session) {
      final user = session?.user;
      if (session == null || user == null || user.isAnonymous) return;
      unawaited(
        browser.signedIn(
          userId: user.id,
          createdAt: user.createdAt,
          token: session.accessToken,
        ),
      );
    }

    auth.onAuthStateChange.listen(
      (event) => report(event.session),
      onError: (Object _) {},
    );
    report(auth.currentSession);
  }

  /// The record a visit to [address] leaves, or null without a partner code.
  /// Never the address itself: a search address holds the visitor's position.
  @visibleForTesting
  static Map<String, String>? recordOf(Uri address, DateTime now) {
    final query = address.queryParameters;
    String? first(Iterable<String?> values) => values.firstWhere(
      (v) => v != null && v.trim().isNotEmpty,
      orElse: () => null,
    );
    final partner = query['partner']?.toLowerCase().replaceFirst(
      RegExp(r'^www\.'),
      '',
    );
    final code = first([
      query['af_sub1'],
      query['deep_link_sub1'],
      query['affiliate_code'],
      query['affiliate'],
      if (address.path.endsWith('/games/search')) query['referral'],
      if (partner == 'rookreview.com') 'rookreview',
      query['utm_source'],
    ])?.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '');
    if (code == null || !_codes.hasMatch(code)) return null;
    // A link handed on from another ChessEver page carries the first visit's
    // time, so the signup is not judged against a later click.
    final handed = DateTime.tryParse(query['deep_link_sub2'] ?? '')?.toUtc();
    final captured =
        handed != null &&
                !handed.isAfter(now.add(const Duration(minutes: 1))) &&
                now.difference(handed) <= const Duration(days: 14)
            ? handed
            : now.toUtc();
    return {
      'affiliate_code': code,
      'af_status': 'Non-organic',
      'captured_at': captured.toIso8601String(),
      'af_sub1': code,
      for (final key in const [
        'deep_link_sub1',
        'pid',
        'media_source',
        'campaign',
        'c',
        'af_channel',
        'af_ad',
        'af_sub2',
      ])
        if (query[key]?.trim() case final value? when _plain.hasMatch(value))
          key: value,
    };
  }

  /// Keep the first partner of the last 14 days. A different code that comes
  /// later waits behind it, in case the server turns the first one down: any
  /// `utm_source` is taken for a code here, and only the server knows which
  /// are partners.
  void capture(Uri address) {
    try {
      final now = _now();
      final record = recordOf(address, now);
      if (record == null) return;
      final first = _record(_decode(_read(_key)), now);
      if (first == null) {
        _write(_key, jsonEncode(record));
        return;
      }
      final later = _later(now);
      final known = [first, ...later].map((r) => r['affiliate_code']);
      if (known.contains(record['affiliate_code']) ||
          later.length >= _maxLater) {
        return;
      }
      _write(_laterKey, jsonEncode([...later, record]));
    } catch (_) {
      // Blocked or full storage: the visit goes on without a partner.
    }
  }

  /// Ask the server to credit the partner for this account, once. Sign-in,
  /// restored-session and token-refresh events all arrive here.
  Future<void> signedIn({
    required String userId,
    required String createdAt,
    required String token,
  }) {
    // A block body: returning the removed future would make it wait on itself.
    return _pending[userId] ??= _credit(userId, createdAt, token).whenComplete(
      () {
        _pending.remove(userId);
      },
    );
  }

  Future<void> _credit(String userId, String createdAt, String token) async {
    try {
      final marker = 'chessever_web_affiliate_signup:$userId';
      if (_read(marker) == '1') return;
      final now = _now();
      final first = _record(_decode(_read(_key)), now);
      final created = DateTime.tryParse(createdAt);
      for (final record in [if (first != null) first, ..._later(now)]) {
        final answer =
            '$userId|${record['affiliate_code']}|${record['captured_at']}';
        if (_answered.contains(answer)) continue;
        // The server only credits an account opened after the visit. Do not
        // ask for the others at every page load.
        final captured = DateTime.parse(record['captured_at']!);
        if (created != null &&
            created.isBefore(captured.subtract(const Duration(minutes: 5)))) {
          _answered.add(answer);
          continue;
        }
        final status = await _post(token, record);
        // No answer: a later sign-in event or page load asks again.
        if (status == null) return;
        _answered.add(answer);
        if (status == 'ignored') continue;
        _write(marker, '1');
        if (status == 'recorded' && !identical(record, first)) {
          // Checkout credits the partner the signup went to.
          _write(_key, jsonEncode(record));
          _write(_laterKey, '[]');
        }
        return;
      }
    } catch (_) {
      // Partner credit must never get in the way of signing in.
    }
  }

  List<Map<String, String>> _later(DateTime now) {
    final list = _decode(_read(_laterKey));
    if (list is! List) return const [];
    return [
      for (final item in list.take(_maxLater))
        if (_record(item, now) case final record?) record,
    ];
  }

  static Object? _decode(String? raw) {
    if (raw == null || raw.length > 16384) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  /// A stored record that is still valid, by the rules checkout applies.
  static Map<String, String>? _record(Object? data, DateTime now) {
    if (data is! Map) return null;
    final code = data['affiliate_code'];
    final stamp = data['captured_at'];
    if (code is! String || !_codes.hasMatch(code) || stamp is! String) {
      return null;
    }
    final captured = DateTime.tryParse(stamp);
    if (captured == null) return null;
    final age = now.difference(captured);
    if (age < const Duration(minutes: -1) || age > const Duration(days: 14)) {
      return null;
    }
    // Marketing fields only: never the address, the referrer or a position.
    return {
      for (final entry in data.entries)
        if (entry.key case final String key
            when !const {'landing_url', 'referrer', 'af_web_dp'}.contains(key))
          if (entry.value case final String value) key: value,
    };
  }

  static Future<String?> _send(String token, Map<String, String> record) async {
    try {
      final response = await http
          .post(
            Uri.https('chessever.com', '/api/affiliate/signup'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(record),
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      final status = (jsonDecode(response.body) as Map)['status'];
      return const {'recorded', 'existing', 'ignored'}.contains(status)
          ? status as String
          : null;
    } catch (_) {
      return null;
    }
  }
}
