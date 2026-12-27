import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/theme/app_theme.dart';

/// Width-to-height ratio of the leading mark slot: Apple's medium
/// left-aligned logo file is 31×44, and the Google mark sits in a slot of
/// the same width so both titles start at the same place.
const double kSignInProviderMarkAspectRatio = 31 / 44;

/// The title style every third-party sign-in button shares.
///
/// Apple's HIG sets it for [SignInWithAppleButton]: black, 43% of the button
/// height, in the system font. The Google button uses the same style so the
/// pair reads as one control. A browser gives Flutter no system font to draw
/// with (the title fell back to Roboto, fetched from Google Fonts), so the
/// web build sets both titles in Inter, the face the rest of the web app
/// uses (lib/desktop/desktop_app.dart).
TextStyle signInProviderTitleStyle(double height) => TextStyle(
  color: Colors.black,
  fontSize: (height * 0.43).roundToDouble(),
  fontWeight: FontWeight.w500,
  height: 1,
  letterSpacing: 0,
  fontFamily: kIsWeb ? 'packages/forui/Inter' : null,
);

/// The white surface of the Sign in with Apple and Google buttons.
///
/// [SignInWithAppleButton] defines it (Apple's white style on dark
/// backgrounds and its white style with an outline on light ones); [SignInWithGoogleButton] draws the same one, so the two
/// buttons always match: white fill, the provider's mark in a leading slot
/// [markWidth] wide and as tall as the button, the title after it with 8% of
/// the width clear on its trailing side (centred in that room when the
/// button is given a width), a tight shadow on hover, a dimmer
/// button while pressed and a focus ring for the keyboard. Enter and Space
/// activate it through the app's default shortcuts: [ActivateIntent] on
/// desktop and for Space in the browser, [ButtonActivateIntent] for Enter in
/// the browser (`WidgetsApp`'s web shortcuts). Screen readers get the tap
/// action on the button node itself.
class SignInProviderSurface extends StatefulWidget {
  const SignInProviderSurface({
    super.key,
    required this.onPressed,
    required this.label,
    required this.mark,
    required this.height,
    required this.borderRadius,
    this.minWidth = 140,
  });

  /// Called when the button is pressed; `null` disables the button.
  final VoidCallback? onPressed;

  /// The title, also read by screen readers.
  final String label;

  /// The provider's mark, laid out in a [markWidth] × [height] slot.
  final Widget mark;
  final double height;
  final double borderRadius;
  final double minWidth;

  double get markWidth => height * kSignInProviderMarkAspectRatio;

  @override
  State<SignInProviderSurface> createState() => _SignInProviderSurfaceState();
}

class _SignInProviderSurfaceState extends State<SignInProviderSurface> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final height = widget.height;
    final radius = BorderRadius.circular(widget.borderRadius);

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      // The child nodes, which carried the tap action, are excluded, so the
      // button node answers a screen reader's activation itself.
      onTap: widget.onPressed,
      excludeSemantics: true,
      child: FocusableActionDetector(
        enabled: enabled,
        onShowFocusHighlight: (focused) => setState(() => _focused = focused),
        onShowHoverHighlight:
            (hovered) => setState(() {
              _hovered = hovered;
              if (!hovered) _pressed = false;
            }),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onPressed?.call();
              return null;
            },
          ),
          ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
            onInvoke: (_) {
              widget.onPressed?.call();
              return null;
            },
          ),
        },
        child: ClickCursor(
          enabled: enabled,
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
                constraints: BoxConstraints(minWidth: widget.minWidth),
                // White fill, black mark and title. Apple allows a bezel and
                // shadow, so hover only casts a tight shadow below; the fill
                // never changes colour.
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: radius,
                  boxShadow: [
                    if (enabled && _hovered)
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.32),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                  ],
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: radius,
                  border:
                      _focused
                          ? Border.all(
                            color: context.chessColors.accent,
                            width: 2,
                          )
                          // Apple's outline for light backgrounds, where the
                          // white fill alone has no edge.
                          : context.chessColors.isLight
                          ? Border.all(color: Colors.black)
                          : null,
                ),
                child: ClipRRect(
                  borderRadius: radius,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final trailingMargin =
                          constraints.hasBoundedWidth
                              ? constraints.maxWidth * 0.08
                              : height * 0.4;
                      // Given a width (a stretched column, an Expanded), the
                      // mark keeps the leading edge and the title is centred
                      // in the room after it, so stacked buttons line up
                      // their marks and their titles whatever the title's
                      // length. Left to size itself, the button hugs them.
                      final filled = constraints.hasTightWidth;
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // The mark sits centred in a square as tall as the
                          // button, so it is as far from the leading edge as
                          // from the top and bottom, clear of the corner.
                          SizedBox(width: (height - widget.markWidth) / 2),
                          SizedBox(
                            width: widget.markWidth,
                            height: height,
                            child: widget.mark,
                          ),
                          Flexible(
                            fit: filled ? FlexFit.tight : FlexFit.loose,
                            child: Text(
                              widget.label,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.fade,
                              textAlign: TextAlign.center,
                              style: signInProviderTitleStyle(height),
                            ),
                          ),
                          SizedBox(width: trailingMargin),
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
