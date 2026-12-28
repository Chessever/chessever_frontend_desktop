import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/auth/visitor_gate_picture.dart';
import 'package:chessever/desktop/services/auth/desktop_guest_upgrade.dart';
import 'package:chessever/desktop/setup/web_setup_dialog.dart'
    show WebSetupSignInButtons;
import 'package:chessever/desktop/site_pages/widgets/gift_scene.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/theme/app_theme.dart';

/// The colours of the sheets beside or under a scene.
Color visitorSheetColor(BuildContext context) =>
    context.chessColors.isLight ? Colors.white : const Color(0xFF0F1A2C);

/// Their edge.
Color visitorSheetEdge(BuildContext context) =>
    context.chessColors.isLight
        ? PremiumTone.of(context).edge
        : const Color(0xFF2C3B57);

/// The one visitor sheet's contents: what was pressed, in a scene, and the
/// free account that opens it. Beside each other in a wide window, else the
/// scene above.
class VisitorGateCard extends StatelessWidget {
  const VisitorGateCard({
    super.key,
    required this.action,
    this.about,
    this.heading,
    this.bullets,
    required this.busy,
    this.waiting,
    this.problem,
    required this.onSignIn,
    this.onDismiss,
  });

  static const maxWidth = 880.0;
  static const _askWidth = 372.0;
  static const _wideFrom = 700.0;

  final VisitorGateAction action;
  final VisitorGateAbout? about;

  /// Above the bullets, in the place of the action's own.
  final String? heading;

  /// In the place of the action's own.
  final List<String>? bullets;

  final bool busy;

  /// What the sign-in is waiting for.
  final String? waiting;
  final String? problem;
  final ValueChanged<DesktopAccountProvider> onSignIn;

  /// Null where there is nothing to go back to.
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide =
          box.maxWidth >= _wideFrom &&
          MediaQuery.textScalerOf(context).scale(14) <= 18;
      if (!wide) {
        return Stack(
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _scene(context, box.maxWidth, false),
                _ask(context, false),
              ],
            ),
            if (onDismiss != null)
              Positioned(
                top: 10,
                right: 10,
                child: _Close(
                  onDismiss!,
                  color: visitorSheetColor(context).withValues(alpha: .86),
                ),
              ),
          ],
        );
      }
      // The words beside it decide the height, and the scene fills it.
      final side = box.maxWidth - _askWidth;
      return Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: side,
            child: _scene(context, side, true),
          ),
          Padding(
            padding: EdgeInsets.only(left: side),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 478),
              child: Center(heightFactor: 1, child: _ask(context, true)),
            ),
          ),
          if (onDismiss != null)
            Positioned(top: 12, right: 12, child: _Close(onDismiss!)),
        ],
      );
    },
  );

  Widget _scene(BuildContext context, double width, bool wide) {
    final contest = action.picture == VisitorPicture.contest;
    final (first, second) = action.headlineFor(about);
    final words = Padding(
      padding:
          wide
              ? const EdgeInsets.fromLTRB(26, 0, 26, 32)
              : const EdgeInsets.fromLTRB(16, 0, 16, 15),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PremiumHeadline(
            first,
            second: second,
            size: wide ? 46 : 35,
            color: PremiumTone.scene.ink,
            emphasis:
                contest ? const Color(0xFFFFD9A0) : PremiumTone.scene.emphasis,
            align: TextAlign.center,
          ),
          if (action.line.isNotEmpty) ...[
            SizedBox(height: wide ? 10 : 5),
            Text(
              action.line,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: const Color(0xFFE3EEF4),
                fontSize: wide ? 15 : 14,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
    if (contest) {
      return ColoredBox(
        color: GiftScene.sky,
        child: Column(
          mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            VisitorContestStreet(width: width),
            if (wide) Expanded(child: Center(child: words)) else words,
          ],
        ),
      );
    }
    // A phone browser shows 550 to 750 px: the picture gives way first, so
    // that both buttons are in sight.
    final picture = (MediaQuery.sizeOf(context).height * .92 - 412).clamp(
      104.0,
      176.0,
    );
    return PaywallSceneLayout(
      least: wide ? 0 : picture,
      most: wide ? double.infinity : picture,
      backdrop: PaywallBackdrop(
        PaywallScene(action.art, PaywallSubject.lineup),
      ),
      picture: Padding(
        padding: EdgeInsets.only(top: wide ? 18 : 6, bottom: wide ? 0 : 5),
        child: VisitorGatePicture(action, about: about),
      ),
      words: words,
    );
  }

  Widget _ask(BuildContext context, bool wide) {
    final colors = context.chessColors;
    final tone = PremiumTone.of(context);
    final quiet = TextStyle(color: colors.secondary, fontSize: 13, height: 1.4);
    final heading = this.heading ?? (wide ? action.heading : null);
    return Padding(
      padding:
          wide
              ? const EdgeInsets.fromLTRB(28, 34, 28, 22)
              : const EdgeInsets.fromLTRB(18, 15, 18, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (heading != null) ...[
            Padding(
              // Leaves the close button its corner.
              padding: EdgeInsets.only(right: wide ? 24 : 0),
              child: Text(
                heading,
                style: TextStyle(
                  color: colors.foreground,
                  fontSize: wide ? 20 : 17,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            SizedBox(height: wide ? 14 : 10),
          ],
          Column(
            key:
                action == VisitorGateAction.upgrade
                    ? null
                    : const ValueKey('visitor-free-account-benefits'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: wide ? 12 : 7,
            children: [
              for (final bullet in bullets ?? action.bullets)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 11,
                  children: [
                    Icon(Icons.check_rounded, size: 20, color: tone.accent),
                    Expanded(
                      child: Text(
                        bullet,
                        style: TextStyle(
                          color: colors.foreground,
                          fontSize: wide ? 15 : 14.5,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          SizedBox(height: wide ? 24 : 15),
          WebSetupSignInButtons(
            busy: busy,
            height: 46,
            radius: 23,
            onSignIn: onSignIn,
          ),
          if ((busy ? waiting : problem) case final text?) ...[
            const SizedBox(height: 10),
            Semantics(
              liveRegion: true,
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: busy ? quiet : quiet.copyWith(color: colors.error),
              ),
            ),
          ],
          const SizedBox(height: 11),
          Text(action.note, textAlign: TextAlign.center, style: quiet),
          if (onDismiss != null) ...[
            const SizedBox(height: 4),
            DesktopDialogButton(
              label: 'Not now',
              tone: DesktopDialogButtonTone.ghost,
              fillWidth: true,
              // Dismissing mid sign-in matches Esc and the barrier.
              onPress: onDismiss,
            ),
          ],
        ],
      ),
    );
  }
}

class _Close extends StatelessWidget {
  const _Close(this.onPress, {this.color = Colors.transparent});

  final VoidCallback onPress;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    child: DesktopDialogIconButton(
      icon: Icons.close_rounded,
      tooltip: 'Close',
      onPress: onPress,
    ),
  );
}

/// The height a visitor's dialog may take of a window.
double visitorDialogMaxHeight(BuildContext context) =>
    math.max(0, MediaQuery.sizeOf(context).height - 32);
