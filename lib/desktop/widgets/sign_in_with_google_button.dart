import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:chessever/desktop/widgets/sign_in_provider_button.dart';
import 'package:chessever/utils/svg_asset.dart';

/// The Sign in with Google button, drawn on the same white surface as
/// [SignInWithAppleButton] so the two read as one pair wherever they sit
/// together: same height, corners, title style, hover and press.
///
/// Google's branding asks for the standard four-colour G on a white (or
/// dark) button with near-black text; the G here is that mark
/// ([SvgAsset.googleColorIcon]), centred in a slot as wide as Apple's logo
/// artwork and about as tall as Apple's glyph (40% of the button height).
/// Give it the same [height] as the Apple button it sits with.
class SignInWithGoogleButton extends StatelessWidget {
  const SignInWithGoogleButton({
    super.key,
    required this.onPressed,
    this.label = 'Continue with Google',
    this.height = 44,
    this.borderRadius = 8,
  });

  /// Called when the button is pressed; `null` disables the button.
  final VoidCallback? onPressed;

  /// "Continue with Google", "Sign in with Google", or a progress message
  /// while the sign-in page opens.
  final String label;
  final double height;
  final double borderRadius;

  /// The G's share of [SvgAsset.googleColorIcon]: the file draws it at 68%
  /// on a white disc, which disappears on the white button.
  static const double _markShareOfFile = 0.68 * 22 / 24;

  @override
  Widget build(BuildContext context) {
    final fileSize = (height * 0.40 / _markShareOfFile).roundToDouble();
    return SignInProviderSurface(
      onPressed: onPressed,
      label: label,
      height: height,
      borderRadius: borderRadius,
      mark: Center(
        child: SvgPicture.asset(
          SvgAsset.googleColorIcon,
          width: fileSize,
          height: fileSize,
        ),
      ),
    );
  }
}
