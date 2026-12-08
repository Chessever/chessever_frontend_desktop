import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/services/auth/desktop_auth_browser.dart';
import 'package:chessever/desktop/services/auth/desktop_auth_service.dart';
import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_icon.dart';
import 'package:chessever/desktop/widgets/sign_in_with_apple_button.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/svg_asset.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';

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
              const Text(
                'Sign in to explore ChessEver',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: kWhiteColor,
                  fontSize: 21,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 24),
            ],
            _AuthButton(
              iconAsset: SvgAsset.googleColorIcon,
              label:
                  signingIn.value
                      ? (kIsWeb
                          ? 'Taking you to Google…'
                          : DesktopAuthBrowser.inApp
                          ? 'Signing in…'
                          : 'Opening browser…')
                      : 'Continue with Google',
              primary: true,
              touchLayout: touchLayout,
              disabled: signingIn.value,
              onTap: handleGoogleSignIn,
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
                  color: kRedColor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: kRedColor.withValues(alpha: 0.4)),
                ),
                child: Text(
                  errorText,
                  style: const TextStyle(color: kRedColor, fontSize: 12),
                ),
              ),
            ],
          ],
        ),
      ),
    );
    if (!compact) {
      return Scaffold(
        backgroundColor: kBackgroundColor,
        body: Center(child: form),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: kBlack2Color,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kDividerColor),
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

class _AuthButton extends StatefulWidget {
  const _AuthButton({
    required this.iconAsset,
    required this.label,
    required this.primary,
    required this.touchLayout,
    required this.disabled,
    required this.onTap,
  });

  /// Path to a project SVG under `assets/svgs/` — the brand mark for the
  /// auth provider.
  final String iconAsset;
  final String label;
  final bool primary;
  final bool touchLayout;
  final bool disabled;
  final VoidCallback? onTap;

  @override
  State<_AuthButton> createState() => _AuthButtonState();
}

class _AuthButtonState extends State<_AuthButton> {
  bool _hovered = false;
  bool _pressed = false;

  void _setHovered(bool hovered) {
    if (_hovered == hovered) return;
    setState(() {
      _hovered = hovered;
      if (!hovered) _pressed = false;
    });
  }

  void _setStates(FWidgetStatesDelta delta) {
    final pressed = delta.current.contains(WidgetState.pressed);
    if (_pressed == pressed) return;
    setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    final scale =
        widget.disabled
            ? 1.0
            : _pressed
            ? 0.97
            : _hovered && !widget.touchLayout
            ? 1.02
            : 1.0;

    return FTheme(
      data: FThemes.zinc.dark,
      child: ClickCursor(
        enabled: !widget.disabled,
        // One hover spring drives the fill, border and shadow so the surface
        // eases in step with the scale instead of snapping beside it.
        child: SingleMotionBuilder(
          value: !widget.disabled && _hovered ? 1.0 : 0.0,
          motion: DesktopMotion.hover,
          builder:
              (context, hover, _) => SingleMotionBuilder(
                value: scale,
                motion: _pressed ? DesktopMotion.tap : DesktopMotion.hover,
                builder:
                    (context, value, child) =>
                        MotionScale(scale: value, child: child),
                child: FButton(
                  style: _welcomeAuthButtonStyle(
                    primary: widget.primary,
                    hover: hover.clamp(0.0, 1.0),
                  ),
                  onPress: widget.disabled ? null : widget.onTap,
                  onHoverChange: widget.disabled ? null : _setHovered,
                  onStateChange: widget.disabled ? null : _setStates,
                  mainAxisSize: MainAxisSize.max,
                  child: Flexible(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DesktopIcon(
                          widget.iconAsset,
                          size: 20,
                          color: widget.primary ? null : kWhiteColor,
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            widget.label,
                            textAlign: TextAlign.center,
                            overflow:
                                widget.touchLayout
                                    ? null
                                    : TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
        ),
      ),
    );
  }
}

FBaseButtonStyle Function(FButtonStyle style) _welcomeAuthButtonStyle({
  required bool primary,
  required double hover,
}) {
  final hovered = BoxDecoration(
    color: primary ? kPrimaryColor : kBlack2Color,
    borderRadius: BorderRadius.circular(10),
    border:
        primary
            ? Border.all(color: kLightYellowColor.withValues(alpha: 0.55))
            : Border.all(color: kWhiteColor.withValues(alpha: 0.22)),
    boxShadow: [
      BoxShadow(
        color:
            primary
                ? kPrimaryColor.withValues(alpha: 0.18)
                : Colors.black.withValues(alpha: 0.22),
        blurRadius: 16,
        offset: const Offset(0, 5),
      ),
    ],
  );
  final rest = BoxDecoration(
    color: primary ? kPrimaryColor.withValues(alpha: 0.92) : kBlack3Color,
    borderRadius: BorderRadius.circular(10),
    border: primary ? null : Border.all(color: kDividerColor),
  );
  return FButtonStyle.ghost(
    (style) => style.copyWith(
      decoration: FWidgetStateMap({
        WidgetState.disabled: BoxDecoration(
          color: (primary ? kPrimaryColor : kBlack3Color).withValues(
            alpha: 0.40,
          ),
          borderRadius: BorderRadius.circular(10),
          border: primary ? null : Border.all(color: kDividerColor),
        ),
        // Keyboard presses (no pointer hover) still show the full hover look.
        WidgetState.pressed: hovered,
        WidgetState.any: BoxDecoration.lerp(rest, hovered, hover)!,
      }),
      // The press scale above is the only press motion: forui's own
      // unfiltered 0.97 tappable bounce would stack on it and re-shape the
      // label glyphs every frame.
      tappableStyle:
          (tappable) => tappable.copyWith(motion: (_) => FTappableMotion.none),
      contentStyle:
          (content) => content.copyWith(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            spacing: 12,
            textStyle: FWidgetStateMap({
              WidgetState.disabled: TextStyle(
                color:
                    primary
                        ? kBackgroundColor.withValues(alpha: 0.48)
                        : kWhiteColor.withValues(alpha: 0.38),
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1,
              ),
              WidgetState.any: TextStyle(
                color: primary ? kBackgroundColor : kWhiteColor,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1,
              ),
            }),
          ),
    ),
  );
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
