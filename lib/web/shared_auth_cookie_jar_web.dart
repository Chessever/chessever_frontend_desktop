import 'dart:js_interop';

import 'package:chessever/web/shared_auth_session.dart';
import 'package:chessever/web/web_mount.dart';
import 'package:web/web.dart' as web;

/// Hosts that serve the browser build and share [chesseverComHost]'s cookies:
/// app.chessever.com, and chessever.com (or www.) under /webapp.
const _sharedHosts = {
  'app.$chesseverComHost',
  chesseverComHost,
  'www.$chesseverComHost',
};

/// The shared jar on the chessever.com hosts. Elsewhere (localhost, previews)
/// the page keeps its sign-in in its own localStorage, as before.
SharedAuthCookieJar? sharedAuthCookieJar() {
  final location = web.window.location;
  if (location.protocol != 'https:') return null;
  if (!_sharedHosts.contains(location.hostname)) return null;
  return _DocumentCookieJar();
}

/// Runs [callback] whenever the page becomes visible or focused again. The
/// listeners are added in the capture phase on window, ahead of the Flutter
/// engine's, so the session is caught up before the resumed auto refresh.
void onPageShown(void Function() callback) {
  void handler(web.Event _) {
    if (web.document.visibilityState == 'visible') callback();
  }

  final listener = handler.toJS;
  web.window.addEventListener(
    'visibilitychange',
    listener,
    web.AddEventListenerOptions(capture: true),
  );
  web.window.addEventListener(
    'focus',
    listener,
    web.AddEventListenerOptions(capture: true),
  );
  web.window.addEventListener(
    'pageshow',
    listener,
    web.AddEventListenerOptions(capture: true),
  );
}

class _DocumentCookieJar implements SharedAuthCookieJar {
  _DocumentCookieJar();

  // Chrome caps cookie lifetimes at 400 days.
  static const _maxAgeSeconds = 400 * 24 * 60 * 60;
  static const _attributes =
      '; Domain=$chesseverComHost; Path=/; Secure; SameSite=Lax';

  String? _cachedRawHeader;
  Map<String, String> _cachedCookies = const <String, String>{};

  Map<String, String> _snapshot() {
    final raw = web.document.cookie;
    if (raw == _cachedRawHeader) return _cachedCookies;
    _cachedRawHeader = raw;
    if (raw.isEmpty) {
      return _cachedCookies = const <String, String>{};
    }
    final parsed = <String, String>{};
    for (final pair in raw.split(';')) {
      final eq = pair.indexOf('=');
      if (eq < 0) continue;
      final key = pair.substring(0, eq).trim();
      if (key.isEmpty || parsed.containsKey(key)) continue;
      parsed[key] = pair.substring(eq + 1).trim();
    }
    return _cachedCookies = parsed;
  }

  @override
  String? read(String name) => _snapshot()[name];

  @override
  void write(String name, String value) {
    _cachedRawHeader = null;
    web.document.cookie = '$name=$value; Max-Age=$_maxAgeSeconds$_attributes';
  }

  @override
  void delete(String name) {
    _cachedRawHeader = null;
    web.document.cookie = '$name=; Max-Age=0$_attributes';
  }
}

/// A native reward WebView seeds only its own window. Never fall back to
/// another user's browser cookie or persist a phone refresh token on disk.
String? takeFriendSession() {
  final store = web.window.sessionStorage;
  final value = store.getItem('friend-session');
  store.removeItem('friend-session');
  return value;
}
