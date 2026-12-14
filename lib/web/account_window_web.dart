import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:web/web.dart' as web;
import 'package:chessever/desktop/services/auth/desktop_auth_browser.dart';
import 'package:chessever/web/shared_auth_cookie_jar.dart';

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
      if (session != null && !session.user.isAnonymous) return session;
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
    if (!popup.closed) popup.close();
  }
}
