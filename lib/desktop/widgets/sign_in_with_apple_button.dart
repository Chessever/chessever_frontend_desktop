import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/utils/svg_asset.dart';

/// The custom Sign in with Apple button, built to Apple's Human Interface
/// Guidelines ("Creating a custom Sign in with Apple button").
///
/// App Review evaluates every custom Sign in with Apple button, so the rules
/// below are not a style choice — change them only against the current HIG:
///
/// - The logo is Apple's own left-aligned artwork, downloaded unmodified from
///   Apple Design Resources ([SvgAsset.signInWithAppleLogo]). Never draw or
///   substitute an Apple logo of our own.
/// - The logo file is drawn at the full button height, uncropped, with no
///   added vertical padding; its built-in padding spaces it from the title.
/// - The white style is the one Apple specifies for dark backgrounds, which
///   is every surface in this app. Logo and title are both black.
/// - The title is only "Sign in with Apple", "Sign up with Apple" or
///   "Continue with Apple" — never a progress message. Show progress beside
///   the button instead.
/// - The title is 43% of the button height, in the system font, with at
///   least 8% of the button width clear on its trailing side.
/// - At least 140pt wide and 30pt tall, and never smaller than the other
///   sign-in buttons it sits with.
class SignInWithAppleButton extends StatefulWidget {
  const SignInWithAppleButton({
    super.key,
    required this.onPressed,
    this.title = SignInWithAppleTitle.continueWith,
    this.height = 44,
    this.borderRadius = 8,
  }) : assert(height >= minHeight);

  /// Apple's minimum button height, in logical pixels.
  static const double minHeight = 30;

  /// Apple's minimum button width, in logical pixels.
  static const double minWidth = 140;

  /// Width-to-height ratio of the medium left-aligned logo file (31×44).
  static const double logoAspectRatio = 31 / 44;

  /// Title font size as a fraction of the button height (Apple HIG).
  static const double titleHeightRatio = 0.43;

  /// Called when the button is pressed; `null` disables the button.
  final VoidCallback? onPressed;
  final SignInWithAppleTitle title;
  final double height;
  final double borderRadius;

  @override
  State<SignInWithAppleButton> createState() => _SignInWithAppleButtonState();
}

/// The three titles Apple allows on a Sign in with Apple button.
enum SignInWithAppleTitle {
  signIn('Sign in with Apple'),
  signUp('Sign up with Apple'),
  continueWith('Continue with Apple');

  const SignInWithAppleTitle(this.text);

  final String text;
}

class _SignInWithAppleButtonState extends State<SignInWithAppleButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final height = widget.height;
    final logoWidth = height * SignInWithAppleButton.logoAspectRatio;
    final fontSize = (height * SignInWithAppleButton.titleHeightRatio)
        .roundToDouble();
    final radius = BorderRadius.circular(widget.borderRadius);

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.title.text,
      excludeSemantics: true,
      child: ClickCursor(
        enabled: enabled,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit:
              (_) => setState(() {
                _hovered = false;
                _pressed = false;
              }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onPressed,
            onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
            onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
            onTapCancel:
                enabled ? () => setState(() => _pressed = false) : null,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 120),
              opacity:
                  !enabled
                      ? 0.55
                      : _pressed
                      ? 0.82
                      : 1,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                height: height,
                constraints: const BoxConstraints(
                  minWidth: SignInWithAppleButton.minWidth,
                ),
                // White fill, black logo and title. Apple allows a bezel and
                // shadow, so hover only lifts the button with a shadow.
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: radius,
                  boxShadow: [
                    if (enabled && _hovered)
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.28),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: radius,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final trailingMargin =
                          constraints.hasBoundedWidth
                              ? constraints.maxWidth * 0.08
                              : height * 0.4;
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // Apple's artwork at the full button height. Its
                          // padding is part of the file: no crop, no inset.
                          SvgPicture.asset(
                            SvgAsset.signInWithAppleLogo,
                            width: logoWidth,
                            height: height,
                            fit: BoxFit.fill,
                          ),
                          Flexible(
                            child: Padding(
                              padding: EdgeInsets.only(right: trailingMargin),
                              child: Text(
                                widget.title.text,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.fade,
                                // Default family: the system font on macOS.
                                style: TextStyle(
                                  color: Colors.black,
                                  fontSize: fontSize,
                                  fontWeight: FontWeight.w500,
                                  height: 1,
                                  letterSpacing: 0,
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
