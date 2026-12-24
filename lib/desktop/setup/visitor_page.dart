import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/services/auth/desktop_guest_upgrade.dart';
import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:chessever/desktop/setup/web_setup_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/web_analytics.dart';

/// The pages a visitor finds where an account's own pages are. Favorites,
/// Library and Repertoire let them pick first, and the free account is what
/// keeps the picks; Inbox and Profile show an example.

/// Signing in from one of these pages.
mixin VisitorSignIn<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  VisitorGateAction get gate;

  bool signingIn = false;
  String? signInProblem;

  /// Keeps the picks in the browser once more: they last half an hour from
  /// here, and a sign-in can leave the page.
  void keepPicks() {}

  Future<void> signIn(DesktopAccountProvider provider) async {
    WebEvent.visitorSignupStart.track(gate.placement);
    keepPicks();
    setState(() {
      signingIn = true;
      signInProblem = null;
    });
    try {
      final done = await signInDesktopPermanentAccount(
        ref,
        provider,
        surface: gate.surface,
      );
      if (!done) signInProblem = 'Sign-in did not finish. Please try again.';
    } catch (error, stack) {
      ErrorReporter.report(
        error,
        stackTrace: stack,
        tag: 'visitor_page.sign_in',
      );
      signInProblem = desktopSignInErrorMessage(error);
    } finally {
      if (mounted) setState(() => signingIn = false);
    }
  }
}

/// The quiet white of a line on a scene.
const _onScene = Color(0xFFE3EEF4);

/// A page's headline and the line under it.
class VisitorWords extends StatelessWidget {
  const VisitorWords(
    this.first,
    this.second,
    this.line, {
    super.key,
    required this.size,
    this.lines = true,
  });

  final String first;
  final String second;
  final String line;
  final double size;

  /// The headline in two lines, the second one italic.
  final bool lines;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      PremiumHeadline(
        lines ? first : '$first $second',
        second: lines ? second : null,
        size: size,
        color: PremiumTone.scene.ink,
        emphasis: PremiumTone.scene.emphasis,
        align: TextAlign.center,
      ),
      SizedBox(height: lines ? 12 : 3),
      Text(
        line,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: _onScene,
          fontSize: lines ? 16 : 14,
          height: 1.4,
        ),
      ),
    ],
  );
}

/// The picks on a scene, and beside them (below, in a narrow window) the list
/// they come from.
class VisitorPicksPage extends StatelessWidget {
  const VisitorPicksPage({
    super.key,
    required this.art,
    required this.picture,
    required this.words,
    this.under,
    required this.list,
    required this.keep,
    this.pictureRoom = 330,
    this.pictureMost = 280,
  });

  final PaywallArt art;

  /// The picks so far.
  final Widget Function(bool wide) picture;
  final (String, String, String) words;

  /// Under the words, where there is room.
  final Widget? under;
  final Widget list;
  final Widget Function(bool wide) keep;

  /// What the words around the picture need of a wide page's height, and the
  /// most the picture takes of the rest.
  final double pictureRoom;
  final double pictureMost;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 860;
      // A shorter window scrolls instead of squeezing the list away.
      final height = math.max(box.maxHeight, wide ? 470.0 : 600.0);
      final page = SizedBox(
        height: height,
        child:
            wide
                ? _wide(context, Size(box.maxWidth, height))
                : _narrow(context, height),
      );
      if (height <= box.maxHeight) return page;
      return DesktopScrollHost(child: SingleChildScrollView(child: page));
    },
  );

  Widget _wide(BuildContext context, Size size) {
    final roomy = size.width >= 1200;
    final (first, second, line) = words;
    return Stack(
      fit: StackFit.expand,
      children: [
        PaywallBackdrop(
          PaywallScene(art, PaywallSubject.lineup),
          wide: true,
          alignment: const Alignment(0, -.35),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Padding(
              // Clear of the Botvinnik button in the corner.
              padding: EdgeInsets.fromLTRB(28, 24, roomy ? 40 : 92, 24),
              child: Row(
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder:
                          (context, column) => FittedBox(
                            fit: BoxFit.scaleDown,
                            child: SizedBox(
                              width: column.maxWidth,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    height: (size.height - pictureRoom).clamp(
                                      120.0,
                                      pictureMost,
                                    ),
                                    child: picture(true),
                                  ),
                                  const SizedBox(height: 14),
                                  VisitorWords(
                                    first,
                                    second,
                                    line,
                                    size: (size.width * .06).clamp(50.0, 80.0),
                                  ),
                                  if (under case final under?) under,
                                ],
                              ),
                            ),
                          ),
                    ),
                  ),
                  SizedBox(width: roomy ? 56 : 20),
                  SizedBox(
                    width: roomy ? 470 : 420,
                    height: math.min(size.height - 48, 620),
                    child: _sheet(
                      context,
                      wide: true,
                      radius: BorderRadius.circular(24),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _narrow(BuildContext context, double height) {
    final (first, second, line) = words;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              // On behind the sheet's round corners.
              bottom: -26,
              child: PaywallBackdrop(PaywallScene(art, PaywallSubject.lineup)),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: (height * .22).clamp(130, 190),
                  child: picture(false),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: VisitorWords(
                    first,
                    second,
                    line,
                    size: 34,
                    lines: false,
                  ),
                ),
              ],
            ),
          ],
        ),
        Expanded(
          child: _sheet(
            context,
            wide: false,
            radius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
        ),
      ],
    );
  }

  Widget _sheet(
    BuildContext context, {
    required bool wide,
    required BorderRadius radius,
  }) => DecoratedBox(
    decoration: BoxDecoration(
      color:
          context.chessColors.isLight ? Colors.white : const Color(0xFF0F1A2C),
      borderRadius: radius,
      boxShadow: const [
        BoxShadow(
          color: Color(0x73000000),
          blurRadius: 48,
          offset: Offset(0, 20),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: radius,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 18),
          Expanded(child: list),
          Divider(height: 1, color: PremiumTone.of(context).track),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
            child: keep(wide),
          ),
        ],
      ),
    ),
  );
}

/// A pressable line of a list, led by a small board.
class VisitorBoardLine extends StatelessWidget {
  const VisitorBoardLine({
    super.key,
    required this.label,
    required this.title,
    required this.line,
    required this.board,
    required this.icon,
    required this.picked,
    required this.onTap,
  });

  /// What pressing it does.
  final String label;
  final String title;
  final String line;
  final Widget board;
  final IconData icon;
  final bool picked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return Opacity(
      opacity: onTap == null && !picked ? .5 : 1,
      child: WebSetupLine(
        label: label,
        selected: picked,
        onTap: onTap,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: board,
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.foreground,
                    fontSize: 15,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.secondary,
                    fontSize: 13,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            icon,
            size: 24,
            color: picked ? colors.accent : colors.secondary,
          ),
        ],
      ),
    );
  }
}

/// How many picks are left, and the account that keeps them.
class VisitorKeep extends StatelessWidget {
  const VisitorKeep({
    super.key,
    required this.picked,
    required this.of,
    required this.count,
    required this.title,
    required this.line,
    required this.busy,
    required this.problem,
    required this.bars,
    required this.onSignIn,
  });

  final int picked;
  final int of;
  final String count;
  final String title;
  final String line;
  final bool busy;
  final String? problem;

  /// Draws the picks as bars too, where the line has room.
  final bool bars;
  final Future<void> Function(DesktopAccountProvider) onSignIn;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final tone = PremiumTone.of(context);
    final quiet = TextStyle(color: colors.secondary, fontSize: 13, height: 1.4);
    return Column(
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 5,
          children: [
            for (var i = 0; bars && i < of; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 24,
                height: 5,
                decoration: BoxDecoration(
                  color: i < picked ? tone.accent : tone.track,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            Padding(
              padding: EdgeInsets.only(left: bars ? 6 : 0),
              child: Semantics(
                liveRegion: true,
                child: Text(count, style: quiet),
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: colors.foreground,
            fontSize: 17,
            height: 1.3,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(line, textAlign: TextAlign.center, style: quiet),
        const SizedBox(height: 12),
        WebSetupSignInButtons(
          busy: busy,
          radius: 22,
          onSignIn: (provider) => unawaited(onSignIn(provider)),
        ),
        VisitorSignInNote(
          busy: busy,
          problem: problem,
          style: quiet,
          error: colors.error,
        ),
      ],
    );
  }
}

/// What the sign-in is waiting for, or why it did not finish.
class VisitorSignInNote extends StatelessWidget {
  const VisitorSignInNote({
    super.key,
    required this.busy,
    required this.problem,
    required this.style,
    required this.error,
  });

  final bool busy;
  final String? problem;
  final TextStyle style;
  final Color error;

  @override
  Widget build(BuildContext context) {
    final text = busy ? 'Finish signing in in the other window.' : problem;
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        liveRegion: true,
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: busy ? style : style.copyWith(color: error),
        ),
      ),
    );
  }
}

/// An example of what the page holds, on a scene, and the way in. For the
/// pages with nothing to pick.
class VisitorExamplePage extends StatelessWidget {
  const VisitorExamplePage({
    super.key,
    required this.art,
    required this.example,
    required this.caption,
    required this.words,
    this.note,
    required this.busy,
    required this.problem,
    required this.onSignIn,
  });

  final PaywallArt art;
  final Widget Function(double height) example;

  /// Says that the example is one.
  final String caption;
  final (String, String, String) words;

  /// A smaller line under the buttons.
  final String? note;
  final bool busy;
  final String? problem;
  final Future<void> Function(DesktopAccountProvider) onSignIn;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 860;
      final beside = box.maxWidth >= 660;
      final (first, second, line) = words;
      const small = TextStyle(color: Color(0xFFD5E1E8), fontSize: 13);
      return Stack(
        fit: StackFit.expand,
        children: [
          PaywallBackdrop(
            PaywallScene(art, PaywallSubject.board),
            wide: wide,
            alignment: wide ? const Alignment(0, -.35) : Alignment.topCenter,
          ),
          DesktopScrollHost(
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      example(box.maxHeight),
                      const SizedBox(height: 12),
                      Text(caption, style: small),
                      const SizedBox(height: 16),
                      VisitorWords(
                        first,
                        second,
                        line,
                        // Low windows keep the buttons in sight.
                        size: math
                            .min(box.maxWidth * .12, box.maxHeight * .1)
                            .clamp(40.0, 76.0),
                      ),
                      const SizedBox(height: 22),
                      SizedBox(
                        width: beside ? 590 : 420,
                        child: WebSetupSignInButtons(
                          busy: busy,
                          radius: 22,
                          beside: beside,
                          onSignIn: (provider) => unawaited(onSignIn(provider)),
                        ),
                      ),
                      VisitorSignInNote(
                        busy: busy,
                        problem: problem,
                        style: small,
                        error: const Color(0xFFFFB4AB),
                      ),
                      if (note case final note?) ...[
                        const SizedBox(height: 14),
                        Text(note, textAlign: TextAlign.center, style: small),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
