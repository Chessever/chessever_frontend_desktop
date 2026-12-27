import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:web/web.dart' as web;
import 'package:chessever/desktop/services/auth/desktop_auth_browser.dart';
import 'package:chessever/web/shared_auth_cookie_jar.dart';
import 'package:chessever/web/web_analytics.dart';

/// Whether a sign-in window is open and this page waits for its session.
bool get accountWindowOpen => _openWindows > 0;
int _openWindows = 0;

/// Keep the initiating workspace alive. Only use this on hosts where
/// SharedAuthSessionSync already observes the callback's session. No token
/// or message passes between windows. A blocked popup uses normal redirect.
Future<Session?>? openAccountWindow(
  OAuthProvider provider,
  String redirect,
  String? scopes,
) {
  if (sharedAuthCookieJar() == null) return null;
  final popup = web.window.open(
    'about:blank',
    '_blank',
    'popup,width=520,height=720',
  );
  if (popup == null) return null;
  popup.opener = null;
  return _waitForAccount(popup, provider, redirect, scopes);
}

Future<Session?> _waitForAccount(
  web.Window popup,
  OAuthProvider provider,
  String redirect,
  String? scopes,
) async {
  final auth = Supabase.instance.client.auth;
  final started = DateTime.now();
  final previousUser = auth.currentUser?.id;
  _openWindows++;
  try {
    final response = await auth.getOAuthSignInUrl(
      provider: provider,
      redirectTo: redirect,
      scopes: scopes,
    );
    popup.location.replace(response.url);
    final deadline = DateTime.now().add(const Duration(minutes: 5));
    DateTime? closed;
    while (DateTime.now().isBefore(deadline)) {
      final session = auth.currentSession;
      if (session != null && !session.user.isAnonymous) {
        // Count only the initiating window's successful account transition.
        if (session.user.id != previousUser) {
          trackWebAccountResult(
            started: started,
            completed: DateTime.now(),
            created: DateTime.tryParse(session.user.createdAt),
          );
        }
        return session;
      }
      if (popup.closed) {
        // Allow one last shared-cookie poll after a manual close.
        closed ??= DateTime.now();
        if (DateTime.now().difference(closed) > const Duration(seconds: 3)) {
          throw const DesktopSignInCancelled();
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    throw TimeoutException('Sign-in timed out.');
  } finally {
    _openWindows--;
    if (!popup.closed) popup.close();
  }
}
