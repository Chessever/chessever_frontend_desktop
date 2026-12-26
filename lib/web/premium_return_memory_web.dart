import 'dart:convert';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/web_auth_return_destination.dart';
import 'package:chessever/web/web_mount.dart';
import 'package:crypto/crypto.dart';
import 'package:web/web.dart' as web;

/// Read by `src/app/thank-you` in the website's repo: keep key and fields.
const _returnKey = 'chessever.premium.return.v1';
const _checkoutKey = 'chessever.premium.checkout.v1';
const _ttl = Duration(hours: 2);

int get _now => DateTime.now().millisecondsSinceEpoch;

bool _fresh(Object? at) =>
    at is int && _now - at >= 0 && _now - at < _ttl.inMilliseconds;

Map<String, dynamic>? _read(String key) {
  try {
    final raw = web.window.sessionStorage.getItem(key);
    if (raw == null || raw.length > 4096) return null;
    final data = jsonDecode(raw);
    return data is Map<String, dynamic> && _fresh(data['at']) ? data : null;
  } catch (_) {
    return null;
  }
}

void _write(String key, Map<String, Object?> value) {
  try {
    web.window.sessionStorage.setItem(key, jsonEncode({...value, 'at': _now}));
  } catch (_) {
    // Blocked storage costs the way back, never the purchase.
  }
}

void rememberPremiumReturn({RankingGameTarget? rankingGame}) {
  final path = safeWebAuthReturnDestination(Uri.base);
  if (path == null) return;
  final page = webAppPath(Uri.parse(path).path, webMountPath);
  if (const {'/premium', '/pricing', '/gift', '/thank-you'}.contains(page)) {
    return;
  }
  // "Sinquefield Cup 2026 | ChessEver": the part that names the page.
  final title = web.document.title.split(RegExp(r'\s[|·]\s')).first.trim();
  _write(_returnKey, {
    'path': path,
    if (rankingGame != null && _isGamesPage(path)) ...{
      'federation': rankingGame.federation,
      'game': rankingGame.gameId,
    },
    if (title.isNotEmpty && title != 'ChessEver')
      'title': title.length > 60 ? '${title.substring(0, 59)}…' : title,
  });
}

({String path, String? title})? readPremiumReturn() {
  final data = _read(_returnKey);
  final path = data?['path'];
  if (path is! String || !path.startsWith('/') || path.startsWith('//')) {
    return null;
  }
  final title = data!['title'];
  return (path: path, title: title is String ? title : null);
}

bool _isGamesPage(String path) => RegExp(
  r'^/chess-players/country/[a-z0-9-]+/games/?$',
).hasMatch(webAppPath(Uri.tryParse(path)?.path ?? '', chesseverComWebAppMount));

/// Supplemental fields on the existing same-tab, two-hour return record.
/// The receipt page still receives the normal destination and title. A
/// selection never goes into a URL, analytics payload or checkout request.
({RankingGameTarget game, String? account})? readRankingGameReturn() {
  final data = _read(_returnKey);
  if (data == null || data['path'] is! String || !_isGamesPage(data['path'])) {
    return null;
  }
  final game = rankingGameTarget(data['federation'], data['game']);
  final account = data['checkoutAccount'];
  if (game == null || (account != null && account is! String)) return null;
  return (game: game, account: account as String?);
}

void clearRankingGameReturn(RankingGameTarget game) {
  final data = _read(_returnKey);
  if (data == null ||
      rankingGameTarget(data['federation'], data['game']) != game) {
    return;
  }
  // Keep the original return address, title and expiration.
  data.remove('federation');
  data.remove('game');
  data.remove('checkoutAccount');
  data.remove('checkoutDigest');
  try {
    web.window.sessionStorage.setItem(_returnKey, jsonEncode(data));
  } catch (_) {}
}

({RankingGameTarget game, String? account})? takeRankingGameReturn(
  String federation, {
  Uri? activePage,
}) {
  final saved = readRankingGameReturn();
  if (saved == null || saved.game.federation != federation) return null;
  String appPath(Uri uri) => webAppPath(
    uri.path,
    chesseverComWebAppMount,
  ).replaceFirst(RegExp(r'/$'), '');
  final path = Uri.tryParse(readPremiumReturn()?.path ?? '');
  if (path == null || appPath(path) != appPath(activePage ?? Uri.base)) {
    return null;
  }
  clearRankingGameReturn(saved.game);
  return saved;
}

/// Set as the tab leaves for Stripe. Finding it on the Premium page means the
/// reader came back without going through /thank-you.
void rememberPremiumCheckout(
  String interval, {
  RankingGameTarget? rankingGame,
  String? account,
  Uri? checkout,
}) {
  _write(_checkoutKey, {'interval': interval});
  final saved = readRankingGameReturn();
  if (saved == null) return;
  if (rankingGame != saved.game || account == null) {
    clearRankingGameReturn(saved.game);
    return;
  }
  final data = _read(_returnKey);
  if (data == null) return;
  // /thank-you attributes its existing confirmed purchase only to this
  // checkout. A retry must never inherit the previous checkout's digest.
  // Neither the Stripe URL nor its session ID belongs in storage or GA.
  data.remove('checkoutDigest');
  final session =
      checkout?.origin == 'https://checkout.stripe.com'
          ? RegExp(
            r'^/c/pay/(cs_(?:live|test)_[a-zA-Z0-9_]{8,240})/?$',
          ).firstMatch(checkout!.path)?.group(1)
          : null;
  _write(_returnKey, {
    ...data,
    'checkoutAccount': account,
    if (session != null)
      'checkoutDigest': sha256.convert(utf8.encode(session)).toString(),
  });
}

String? takePremiumCheckout() {
  final interval = _read(_checkoutKey)?['interval'];
  try {
    web.window.sessionStorage.removeItem(_checkoutKey);
  } catch (_) {}
  return interval is String ? interval : null;
}
