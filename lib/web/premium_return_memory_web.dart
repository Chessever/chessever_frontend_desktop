import 'dart:convert';

import 'package:chessever/desktop/auth/web_auth_return_destination.dart';
import 'package:chessever/web/web_mount.dart';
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

void rememberPremiumReturn() {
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

/// Set as the tab leaves for Stripe. Finding it on the Premium page means the
/// reader came back without going through /thank-you.
void rememberPremiumCheckout(String interval) =>
    _write(_checkoutKey, {'interval': interval});

String? takePremiumCheckout() {
  final interval = _read(_checkoutKey)?['interval'];
  try {
    web.window.sessionStorage.removeItem(_checkoutKey);
  } catch (_) {}
  return interval is String ? interval : null;
}
