import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/auth/desktop_auth_browser.dart';
import 'package:chessever/desktop/services/auth/desktop_auth_service.dart';
import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/sign_in_with_apple_button.dart';
import 'package:chessever/desktop/widgets/sign_in_with_google_button.dart';
import 'package:chessever/theme/app_theme.dart';

/// Welcome for a desktop window with no session at all: after an explicit
/// sign-out, or when the automatic guest session could not be created.
///
/// Minimal: brand logo, Google/Apple sign-in, and a quiet guest fallback.
class DesktopWelcomeScreen extends HookConsumerWidget {
  const DesktopWelcomeScreen({
    super.key,
    this.onContinueAsGuest,
    this.guestFailed = false,
    this.compact = false,
  });

  /// Creates a guest session. Hidden when null.
  final Future<void> Function()? onContinueAsGuest;

  /// The last attempt to create a guest session failed, so the screen says
  /// why it is still here instead of silently coming back.
  final bool guestFailed;

  /// Browser overlay form; native welcome presentation stays unchanged.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final touchLayout =
        compact && isCompactWebViewport(MediaQuery.sizeOf(context));
    final signingIn = useState<bool>(false);
    final lastError = useState<String?>(null);
    final errorText =
        lastError.value ??
        (guestFailed && !signingIn.value
            ? 'Could not start a guest session. Check your connection and '
                'try again.'
            : null);

    Future<void> handleGoogleSignIn() async {
      lastError.value = null;
      signingIn.value = true;
      try {
        await DesktopAuthService.instance.signInWithGoogle();
      } catch (e, st) {
        ErrorReporter.report(e, stackTrace: st, tag: 'auth.google');
        lastError.value = _friendly(e);
      } finally {
        signingIn.value = false;
      }
    }

    Future<void> handleAppleSignIn() async {
      lastError.value = null;
      signingIn.value = true;
      try {
        await DesktopAuthService.instance.signInWithApple();
      } catch (e, st) {
        ErrorReporter.report(e, stackTrace: st, tag: 'auth.apple');
        lastError.value = _friendly(e);
      } finally {
        signingIn.value = false;
      }
    }

    final form = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: compact ? 400 : 360),
      child: Padding(
        padding:
            touchLayout
                ? const EdgeInsets.symmetric(horizontal: 20, vertical: 24)
                : EdgeInsets.all(compact ? 28 : 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(compact ? 12 : 28),
                child: Image.asset(
                  'assets/pngs/new_app_logo.png',
                  width: compact ? 48 : 128,
                  height: compact ? 48 : 128,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.high,
                  cacheWidth:
                      ((compact ? 48 : 128) *
                              MediaQuery.devicePixelRatioOf(context))
                          .round(),
                  cacheHeight:
                      ((compact ? 48 : 128) *
                              MediaQuery.devicePixelRatioOf(context))
                          .round(),
                ),
              ),
            ),
            SizedBox(height: compact ? 18 : 40),
            if (compact) ...[
              Text(
                'Sign in to explore ChessEver',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 21,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 24),
            ],
            // One surface for both providers: same height, corners and title.
            SignInWithGoogleButton(
              label:
                  signingIn.value
                      ? (kIsWeb
                          ? 'Taking you to Google…'
                          : DesktopAuthBrowser.inApp
                          ? 'Signing in…'
                          : 'Opening browser…')
                      : 'Continue with Google',
              height: 44,
              borderRadius: 10,
              onPressed: signingIn.value ? null : handleGoogleSignIn,
            ),
            const SizedBox(height: 12),
            SignInWithAppleButton(
              // Never smaller than the Google button above it (Apple HIG).
              height: 44,
              borderRadius: 10,
              onPressed: signingIn.value ? null : handleAppleSignIn,
            ),
            if (onContinueAsGuest != null) ...[
              const SizedBox(height: 16),
              Center(
                child: DesktopDialogButton(
                  label: 'Continue as guest',
                  tone: DesktopDialogButtonTone.ghost,
                  onPress:
                      signingIn.value
                          ? null
                          : () => unawaited(onContinueAsGuest!()),
                ),
              ),
            ],
            if (errorText != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: context.chessColors.error.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: context.chessColors.error.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  errorText,
                  style: TextStyle(
                    color: context.chessColors.error,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
    if (!compact) {
      return Scaffold(
        backgroundColor: context.chessColors.background,
        body: Center(child: form),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.chessColors.divider),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 40,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: form,
    );
  }
}

String _friendly(Object error) {
  final str = error.toString();
  if (str.contains('GOOGLE_DESKTOP_CLIENT_ID') ||
      str.contains('GOOGLE_WEB_CLIENT_ID')) {
    return 'Google sign-in is not configured for this build. Pass '
        '--dart-define=GOOGLE_DESKTOP_CLIENT_ID=… and try again.';
  }
  if (str.contains('AuthorizationErrorCode.canceled') ||
      str.contains('canceled')) {
    return 'Sign-in was cancelled.';
  }
  if (str.contains('Apple sign-in is not available') ||
      str.contains('Sign in with Apple capability')) {
    return 'Apple sign-in is not available for this build. Make sure Apple '
        'OAuth is enabled in Supabase.';
  }
  if (str.contains('TimeoutException') || str.contains('timed out')) {
    if (kIsWeb || DesktopAuthBrowser.inApp) {
      return 'Sign-in timed out. Please try again.';
    }
    return 'Sign-in timed out. Try again — the browser tab may have closed. '
        'For Apple, also check that Supabase allows '
        'http://127.0.0.1:*/auth/callback as a redirect URL.';
  }
  if (str.contains('CSRF')) {
    return 'Security check failed during sign-in. Please retry.';
  }
  if (str.contains('token exchange failed') || str.contains('invalid_client')) {
    return 'Google rejected the token exchange. Use a Desktop-app OAuth '
        'client ID and its matching client secret from Google Cloud Console.';
  }
  if (str.contains('Invalid API key')) {
    return 'Supabase rejected this build\'s API key. Check '
        'SUPABASE_ANON_KEY in the --dart-define command, then rebuild and '
        'retry.';
  }
  if (str.contains('signInWithIdToken') ||
      str.contains('exchangeCodeForSession') ||
      str.contains('AuthApiException') ||
      str.contains('Unable to validate JWT')) {
    return 'Supabase rejected the provider sign-in. Make sure Google OAuth '
        'uses the desktop client ID, and Apple OAuth is enabled with its '
        'Services ID and secret in the Supabase dashboard.';
  }
  return 'Sign-in failed. Please try again.';
}
