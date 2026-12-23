import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart' show FIcons;
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/billing/premium_current_plan.dart';
import 'package:chessever/desktop/services/billing/premium_trial.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/paywall/premium_scene.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

/// A place to start with a new membership.
enum PremiumFirstStep {
  prepare(
    'Prepare for an opponent',
    'Any player’s games and openings.',
    FIcons.userSearch,
    '/players',
  ),
  replay(
    'Replay a finished event',
    'Every game, move by move.',
    FIcons.history,
    '/app/events/past',
  ),
  openings(
    'Explore an opening',
    'Past move 10, as deep as it goes.',
    FIcons.bookOpen,
    '/explorer',
  );

  const PremiumFirstStep(this.title, this.detail, this.icon, this.path);
  final String title;
  final String detail;
  final IconData icon;
  final String path;
}

/// Welcomes a new member. Completes with true when they go on to what they
/// were doing, and with false when they opened one of the first steps instead.
Future<bool> showPremiumWelcome(
  BuildContext context, {
  bool resumes = false,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final membership = container.read(subscriptionProvider);
  final step = await Navigator.of(
    context,
    rootNavigator: true,
  ).push<PremiumFirstStep>(
    DesktopDialogRoute(
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      // A paid membership is not dismissed by a stray click.
      barrierDismissible: false,
      barrierLabel: 'Welcome to Premium',
      barrierColor: PremiumScene.promoted.tint,
      pageBuilder:
          (context, _, _) => PremiumWelcome(
            membership: membership,
            resumes: resumes,
            onDone: ([step]) => Navigator.of(context).pop(step),
          ),
    ),
  );
  if (step == null) return true;
  unawaited(
    openDesktopWebLocation(Uri.https('chessever.com', step.path), container),
  );
  return false;
}

class PremiumWelcome extends StatelessWidget {
  const PremiumWelcome({
    super.key,
    required this.membership,
    required this.onDone,
    this.resumes = false,
    this.now,
  });

  final SubscriptionState membership;
  final void Function([PremiumFirstStep? step]) onDone;

  /// The reader was on their way to something Premium opens.
  final bool resumes;
  final DateTime? now;

  /// "Annual · Renews Dec 23, 2027"
  String? get _plan {
    final member = PremiumMembership.of(membership);
    if (member == null) return null;
    final line = [
      if (member.period case final period?) period.title,
      if (member.lifetime)
        'Yours for good'
      else if (premiumRenewalLine(member, now: now ?? DateTime.now())
          case final renewal?)
        renewal,
    ].join(' · ');
    return line.isEmpty ? null : line;
  }

  Uri? get _manage {
    final member = PremiumMembership.of(membership);
    if (member == null || member.lifetime || member.gift) return null;
    return premiumManageSubscriptionUri(
      member.store,
      storeEdition: !kIsWeb && isMacAppStore,
    );
  }

  @override
  Widget build(BuildContext context) {
    const scene = PremiumScene.promoted;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): onDone,
        const SingleActivator(LogicalKeyboardKey.escape): onDone,
      },
      child: Focus(
        autofocus: true,
        child: Material(
          color: scene.tint,
          child: LayoutBuilder(
            builder: (context, box) {
              final wide =
                  box.maxWidth >= 900 &&
                  MediaQuery.textScalerOf(context).scale(14) <= 20;
              return wide ? _wide(context, box) : _narrow(context, box);
            },
          ),
        ),
      ),
    );
  }

  Widget _wide(BuildContext context, BoxConstraints box) {
    final height = box.maxHeight;
    // The scene is 780 pixels wide; past that it would only get softer.
    final huge = box.maxWidth >= 2000 && height >= 1100;
    final art = (box.maxWidth * .5).clamp(440.0, huge ? 1180.0 : 940.0);
    final page = box.maxWidth.clamp(0.0, huge ? 2100.0 : 1560.0);
    final side = (box.maxWidth - page) / 2;
    return Stack(
      children: [
        Positioned(
          right: side,
          top: 0,
          bottom: 0,
          width: art,
          child: const PremiumScenePanel(PremiumScene.promoted),
        ),
        Positioned.fill(
          right: side + art * .86,
          left: side,
          child: DesktopScrollHost(
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: height),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      (page * .06).clamp(40, 96),
                      48,
                      0,
                      48,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: huge ? 680 : 560),
                      child: _words(
                        context,
                        size:
                            huge
                                ? 144
                                : height < 720
                                ? 72
                                : (page > 1300 ? 104 : 84),
                        wide: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _narrow(BuildContext context, BoxConstraints box) {
    final art = (box.maxWidth * 1.02).clamp(300.0, 520.0);
    return Stack(
      children: [
        Positioned.fill(
          child: PremiumSceneBackdrop(
            PremiumScene.promoted,
            lift: .12,
            fadeFrom: art * .62,
            fadeTo: art,
          ),
        ),
        Positioned.fill(
          child: DesktopScrollHost(
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(16, art * .74, 16, 12),
                      child: _words(
                        context,
                        size: box.maxWidth < 360 ? 48 : 56,
                        wide: false,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _words(
    BuildContext context, {
    required double size,
    required bool wide,
  }) {
    const tone = PremiumTone.scene;
    final align = wide ? TextAlign.start : TextAlign.center;
    final manage = _manage;
    final plan = _plan;
    final trial = membership.inTrial;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PremiumHeadline(
          'You’ve been',
          second: 'promoted.',
          size: size,
          color: tone.ink,
          emphasis: tone.emphasis,
          align: align,
        ),
        SizedBox(height: wide ? 18 : 12),
        Text(
          trial
              ? premiumTrialStartedMessage(
                membership.expirationDate,
                now: now ?? DateTime.now(),
              )
              : 'Premium is active on every device you sign in to.',
          textAlign: align,
          style: TextStyle(
            color: tone.quiet,
            fontSize: wide ? 18 : 15.5,
            height: 1.45,
          ),
        ),
        SizedBox(height: wide ? 30 : 18),
        for (final step in PremiumFirstStep.values) ...[
          _Step(step, onPress: () => onDone(step)),
          const SizedBox(height: 8),
        ],
        SizedBox(height: wide ? 20 : 10),
        Align(
          alignment: wide ? Alignment.centerLeft : Alignment.center,
          child: SizedBox(
            width: wide ? 320 : double.infinity,
            child: WebPremiumCheckoutButton(
              label:
                  resumes ? 'Continue where you left off' : 'Start exploring',
              tone: tone,
              onPress: onDone,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          alignment: wide ? WrapAlignment.start : WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          children: [
            // The first payment's date is in the sentence above.
            if (plan != null && !trial)
              Text(plan, style: TextStyle(color: tone.quiet, fontSize: 14)),
            if (manage != null)
              DesktopKeyboardAction(
                label: kPremiumManageSubscriptionLabel,
                focusRingRadius: 6,
                onPress: () => unawaited(launchDesktopWebUrl(manage)),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 11),
                  child: Text(
                    kPremiumManageSubscriptionLabel,
                    style: TextStyle(
                      color: Color(0xFF8FE2FB),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _Step extends StatefulWidget {
  const _Step(this.step, {required this.onPress});

  final PremiumFirstStep step;
  final VoidCallback onPress;

  @override
  State<_Step> createState() => _StepState();
}

class _StepState extends State<_Step> {
  bool _over = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    onEnter: (_) => setState(() => _over = true),
    onExit: (_) => setState(() => _over = false),
    child: DesktopKeyboardAction(
      label: '${widget.step.title}. ${widget.step.detail}',
      focusRingRadius: 16,
      onPress: widget.onPress,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        decoration: BoxDecoration(
          color: _over ? const Color(0x2EFFFFFF) : const Color(0x17FFFFFF),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          spacing: 16,
          children: [
            Icon(widget.step.icon, size: 22, color: const Color(0xFF5FD8F9)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.step.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15.5,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    widget.step.detail,
                    style: const TextStyle(
                      color: Color(0xFFC9D6DF),
                      fontSize: 13.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(FIcons.chevronRight, size: 18, color: Color(0xFFC9D6DF)),
          ],
        ),
      ),
    ),
  );
}
