import 'package:flutter/material.dart';

import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:chessever/theme/app_theme.dart';

/// The desktop paywall while the reader pays in their browser. It stands
/// where the price stood, and always offers a way on and a way back.
class PremiumCheckoutWaiting extends StatelessWidget {
  const PremiumCheckoutWaiting({
    super.key,
    required this.plan,
    required this.checking,
    required this.slow,
    required this.onReopen,
    required this.onCheck,
    required this.onBack,
    this.onStartOver,
    this.message,
  });

  /// "Annual · $99.99"
  final String plan;
  final bool checking;

  /// No payment has arrived for a while. It may still come.
  final bool slow;
  final String? message;
  final VoidCallback onReopen;
  final VoidCallback onCheck;
  final VoidCallback onBack;

  /// Set once the reader had to open the page again: Stripe may have closed
  /// it by then, and only a new checkout helps.
  final VoidCallback? onStartOver;

  @override
  Widget build(BuildContext context) {
    final tone = PremiumTone.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 40),
          child: PremiumHeadline(
            slow ? 'Still waiting' : 'Finish in',
            second: slow ? 'for your payment.' : 'your browser.',
            size: 34,
            color: tone.ink,
            emphasis: tone.emphasis,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          slow
              ? 'If you paid, Premium can take a few more minutes. If you '
                  'closed the page, open it again.'
              : 'The payment page is open. Premium starts here by itself as '
                  'soon as you have paid.',
          style: TextStyle(color: tone.quiet, fontSize: 15, height: 1.5),
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: tone.plot,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            spacing: 12,
            children: [
              if (!slow)
                SizedBox.square(
                  dimension: 16,
                  child: DesktopSpinner(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation(tone.accent),
                    backgroundColor: tone.track,
                  ),
                ),
              Expanded(
                child: Text(
                  plan,
                  style: TextStyle(
                    color: tone.ink,
                    fontSize: 15,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        WebPremiumCheckoutButton(
          tone: tone,
          label: 'Open checkout again',
          onPress: checking ? null : onReopen,
        ),
        const SizedBox(height: 10),
        DesktopKeyboardAction(
          label: checking ? 'Checking' : 'I have paid, check now',
          focusRingRadius: 26,
          onPress: checking ? null : onCheck,
          child: Container(
            constraints: const BoxConstraints(minHeight: 50),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: tone.track,
              borderRadius: BorderRadius.circular(26),
            ),
            child: Text(
              checking ? 'Checking…' : 'I have paid, check now',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: checking ? tone.quiet : tone.ink,
                fontSize: 15.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        if (message != null) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Text(
              message!,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 13.5,
                height: 1.45,
              ),
            ),
          ),
        ],
        const SizedBox(height: 6),
        if (onStartOver != null)
          DesktopDialogButton(
            label: 'The page has expired? Start again',
            tone: DesktopDialogButtonTone.ghost,
            fillWidth: true,
            onPress: checking ? null : onStartOver,
          ),
        DesktopDialogButton(
          label: 'Back to plans',
          tone: DesktopDialogButtonTone.ghost,
          fillWidth: true,
          onPress: checking ? null : onBack,
        ),
      ],
    );
  }
}
