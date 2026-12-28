import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart' show FIcons;
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart'
    show SiteHrefHandler;
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';

/// The site pages that close with the free-account invitation for
/// signed-out chessever.com visitors. Premium and Gift Premium have their
/// own calls to action, and the legal and directory pages are not pitches.
const Set<SitePage> kSiteVisitorSignUpPages = {
  SitePage.about,
  SitePage.faq,
  SitePage.apps,
  SitePage.desktop,
  SitePage.mobile,
  SitePage.download,
  SitePage.openingTraining,
  SitePage.gameAnalysis,
  SitePage.followchessAlternative,
  SitePage.chessbaseAlternative,
};

const String kSiteVisitorSignUpHeadline = 'Follow every move. Free.';
const String kSiteVisitorSignUpButton = 'Create a free account';
const String kSiteVisitorSignUpWatch = 'Watch live chess';
const List<(IconData, String)> kSiteVisitorSignUpBenefits = [
  (FIcons.activity, 'Live boards with engine'),
  (FIcons.heart, 'Save & like games'),
  (FIcons.users, 'Follow players'),
];

/// The closing section of a site page for a signed-out visitor: one line
/// on what a free account is for, three benefits, and the visitor sheet
/// one tap away. Signed-in readers and the native apps get nothing here
/// ([webVisitorProvider] is false for them).
class SiteVisitorSignUp extends ConsumerWidget {
  const SiteVisitorSignUp({
    super.key,
    required this.onLink,
    this.padding = EdgeInsets.zero,
  });

  /// Opens the secondary "Watch live chess" link, like every page link.
  final SiteHrefHandler onLink;

  /// Space around the section, applied only when it shows.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(webVisitorProvider)) return const SizedBox.shrink();
    void createAccount() =>
        unawaited(requestVisitorGate(context, VisitorGateAction.generic));
    void watch() => onLink('/events');
    return Padding(
      padding: padding,
      child: Semantics(
        container: true,
        label: 'Create a free ChessEver account',
        child: DecoratedBox(
          key: const ValueKey('site-visitor-sign-up'),
          decoration: BoxDecoration(
            color: context.chessColors.panel,
            border: Border.all(color: context.chessColors.divider),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(PageGrid.space6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    kSiteVisitorSignUpHeadline,
                    style: PageTitleRow.titleStyle.copyWith(fontSize: 24),
                  ),
                ),
                const SizedBox(height: PageGrid.space2),
                Text(
                  'A free account keeps your favorites, library and analysis safe.',
                  style: PageTitleRow.subtitleStyle,
                ),
                const SizedBox(height: PageGrid.space4),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (icon, label) in kSiteVisitorSignUpBenefits)
                      _BenefitChip(icon: icon, label: label),
                  ],
                ),
                const SizedBox(height: PageGrid.space6),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DesktopKeyboardAction(
                      label: kSiteVisitorSignUpButton,
                      onPress: createAccount,
                      focusRingRadius: 8,
                      child: DesktopToolbarPillButton(
                        label: kSiteVisitorSignUpButton,
                        icon: FIcons.userPlus,
                        tone: DesktopToolbarPillTone.primary,
                        height: 38,
                        onPress: createAccount,
                      ),
                    ),
                    DesktopKeyboardAction(
                      label: kSiteVisitorSignUpWatch,
                      onPress: watch,
                      focusRingRadius: 8,
                      child: DesktopToolbarPillButton(
                        label: kSiteVisitorSignUpWatch,
                        icon: FIcons.tv,
                        height: 38,
                        onPress: watch,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: PageGrid.space3),
                Text(
                  kVisitorGateTrustLine,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BenefitChip extends StatelessWidget {
  const _BenefitChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.chessColors.accent.withValues(alpha: 0.10),
      border: Border.all(
        color: context.chessColors.accent.withValues(alpha: 0.35),
      ),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: context.chessColors.accent),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}
