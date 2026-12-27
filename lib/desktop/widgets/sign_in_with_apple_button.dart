import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:chessever/desktop/widgets/sign_in_provider_button.dart';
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
/// - The white style is the one Apple specifies for dark backgrounds. The
///   light look uses the white style with a black outline, the one Apple
///   specifies for white and light backgrounds. Logo and title are both black.
/// - The title is only "Sign in with Apple", "Sign up with Apple" or
///   "Continue with Apple" — never a progress message. Show progress beside
///   the button instead.
/// - The title is 43% of the button height, in the system font, with at
///   least 8% of the button width clear on its trailing side. (The web build
///   has no system font to draw with and uses Inter; see
///   [signInProviderTitleStyle].)
/// - At least 140pt wide and 30pt tall, and never smaller than the other
///   sign-in buttons it sits with.
///
/// The surface is [SignInProviderSurface], which [SignInWithGoogleButton]
/// shares so the two buttons always match.
class SignInWithAppleButton extends StatelessWidget {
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
  static const double logoAspectRatio = kSignInProviderMarkAspectRatio;

  /// Title font size as a fraction of the button height (Apple HIG).
  static const double titleHeightRatio = 0.43;

  /// Called when the button is pressed; `null` disables the button.
  final VoidCallback? onPressed;
  final SignInWithAppleTitle title;
  final double height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    return SignInProviderSurface(
      onPressed: onPressed,
      label: title.text,
      height: height,
      borderRadius: borderRadius,
      minWidth: minWidth,
      // Apple's artwork at the full button height. Its padding is part of
      // the file: no crop, no inset.
      mark: SvgPicture.asset(
        SvgAsset.signInWithAppleLogo,
        width: height * logoAspectRatio,
        height: height,
        fit: BoxFit.fill,
      ),
    );
  }
}

/// The three titles Apple allows on a Sign in with Apple button.
enum SignInWithAppleTitle {
  signIn('Sign in with Apple'),
  signUp('Sign up with Apple'),
  continueWith('Continue with Apple');

  const SignInWithAppleTitle(this.text);

  final String text;
}
