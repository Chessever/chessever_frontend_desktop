import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/services/auth/desktop_auth_browser.dart';
import 'package:chessever/desktop/services/auth/desktop_guest_upgrade.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';
import 'package:chessever/desktop/widgets/sign_in_with_apple_button.dart';
import 'package:chessever/desktop/widgets/sign_in_with_google_button.dart';
import 'package:chessever/theme/app_theme.dart';

/// Desktop sign-in for Botvinnik, one of the two places a permanent account
/// is required. Signs in as every other button does, so what the guest made
/// comes along, and works inside the shell without any mobile route. Returns true once a
/// non-anonymous session exists.
///
/// In the browser it is the one visitor sign-in sheet with Botvinnik's copy
/// (its bullets keep "Your draft stays in the composer"), which also merges
/// the visitor's guest work into the account. The native apps keep this
/// modal.
Future<bool> showBotvinnikSignIn(BuildContext context) async {
  if (kIsWeb || debugBotvinnikUsesVisitorGate) {
    final signedIn = await requestVisitorGate(
      context,
      VisitorGateAction.botvinnik,
    );
    return signedIn || botvinnikHasPermanentSession();
  }
  await showDesktopModal<bool>(
    context,
    maxWidth: 400,
    title: 'Sign in to use Botvinnik',
    builder: (_) => const _BotvinnikSignInBody(),
  );
  return botvinnikHasPermanentSession();
}

/// Test seam: takes the browser's visitor-sheet path outside the browser.
@visibleForTesting
bool debugBotvinnikUsesVisitorGate = false;

bool botvinnikHasPermanentSession() {
  try {
    final user = Supabase.instance.client.auth.currentUser;
    return user != null && !user.isAnonymous;
  } catch (_) {
    return false;
  }
}

class _BotvinnikSignInBody extends ConsumerStatefulWidget {
  const _BotvinnikSignInBody();

  @override
  ConsumerState<_BotvinnikSignInBody> createState() =>
      _BotvinnikSignInBodyState();
}

class _BotvinnikSignInBodyState extends ConsumerState<_BotvinnikSignInBody> {
  DesktopAccountProvider? _busy;
  String? _error;

  Future<void> _signIn(DesktopAccountProvider provider) async {
    setState(() {
      _busy = provider;
      _error = null;
    });
    try {
      await signInDesktopPermanentAccount(ref, provider, surface: 'botvinnik');
      if (!mounted) return;
      if (botvinnikHasPermanentSession()) {
        Navigator.of(context).pop(true);
        return;
      }
      setState(() => _error = 'Sign-in did not finish. Try again.');
    } catch (error) {
      if (kDebugMode) debugPrint('[Botvinnik] sign-in failed: $error');
      if (mounted) {
        setState(
          () =>
              _error =
                  error is DesktopGuestDataCaptureException
                      ? desktopSignInErrorMessage(error)
                      : 'Sign-in did not finish. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Chats and your daily allowance live on your ChessEver account. '
            'Your draft stays in the composer.',
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 20),
          SignInWithGoogleButton(
            label:
                _busy == DesktopAccountProvider.google
                    ? (kIsWeb
                        ? 'Taking you to Google'
                        : DesktopAuthBrowser.inApp
                        ? 'Signing in'
                        : 'Opening browser')
                    : 'Continue with Google',
            onPressed:
                _busy == null
                    ? () => _signIn(DesktopAccountProvider.google)
                    : null,
          ),
          const SizedBox(height: 10),
          SignInWithAppleButton(
            onPressed:
                _busy == null
                    ? () => _signIn(DesktopAccountProvider.apple)
                    : null,
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: TextStyle(
                  color: context.chessColors.error,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
