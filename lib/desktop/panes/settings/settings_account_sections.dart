import 'package:chessever/desktop/panes/chess_username.dart';
import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/chat/chat_api.dart';
import 'package:chessever/desktop/panes/settings/settings_system_sections.dart';
import 'package:chessever/desktop/services/auth/desktop_auth_service.dart';
import 'package:chessever/desktop/services/auth/desktop_guest_upgrade.dart';
import 'package:chessever/desktop/services/billing/premium_current_plan.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/desktop_supabase_init.dart';
import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/services/microsoft_store.dart';
import 'package:chessever/desktop/state/botvinnik_dock.dart';
import 'package:chessever/desktop/state/current_user_profile.dart';
import 'package:chessever/desktop/state/settings_account.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_ai_consent_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_delete_account_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_user_profile_button.dart';
import 'package:chessever/desktop/widgets/paywall/mac_app_store_plans.dart';
import 'package:chessever/desktop/widgets/settings/settings_primitives.dart';
import 'package:chessever/desktop/widgets/sign_in_with_apple_button.dart';
import 'package:chessever/desktop/widgets/sign_in_with_google_button.dart';
import 'package:chessever/providers/guest_session_provider.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';

/// Whether Supabase started, so account rows can say why they are missing.
final settingsBackendAvailableProvider = Provider<bool>(
  (ref) => DesktopSupabaseInit.isInitialized,
);

// ─── Account ─────────────────────────────────────────────────────────────────

class SettingsAccountSection extends HookConsumerWidget {
  const SettingsAccountSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final backend = ref.watch(settingsBackendAvailableProvider);
    final account = ref.watch(settingsAccountProvider);
    final usernameOwner = useChessUsernameOwner();
    final signingIn = useState(false);
    final error = useState<String?>(null);

    Future<void> signIn(DesktopAccountProvider provider) async {
      error.value = null;
      signingIn.value = true;
      try {
        // Same path as the guest reminder: the guest clock clears only once
        // a permanent account is confirmed.
        final signedIn = await signInDesktopPermanentAccount(
          ref,
          provider,
          surface: 'settings',
        );
        if (!signedIn) {
          error.value = 'Sign-in did not finish. Please try again.';
        }
      } catch (e, st) {
        ErrorReporter.report(e, stackTrace: st, tag: 'auth.settings');
        error.value = desktopSignInErrorMessage(e);
      } finally {
        if (context.mounted) signingIn.value = false;
      }
    }

    const header = SettingsSectionHeader(
      icon: Icons.person_outline_rounded,
      title: 'Account',
    );

    if (!backend) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          SettingsGroup(
            children: [
              SettingsRow(
                label: 'Accounts are unavailable',
                description:
                    'ChessEver could not reach its server when it started, so '
                    'sign-in and sync are off until the next launch. Everything '
                    'else on this page still works.',
              ),
            ],
          ),
        ],
      );
    }

    final signInButtons = _SignInButtons(
      busy: signingIn.value,
      onGoogle: () => unawaited(signIn(DesktopAccountProvider.google)),
      onApple: () => unawaited(signIn(DesktopAccountProvider.apple)),
    );
    final errorLine =
        error.value == null
            ? null
            : Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                error.value!,
                style: TextStyle(
                  color: context.chessColors.danger,
                  fontSize: 12.5,
                ),
              ),
            );

    if (account == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          SettingsGroup(
            children: [
              SettingsRow(
                label: 'Not signed in',
                description:
                    'Sign in to keep Toby, your repertoire, prep and Premium '
                    'with you on every device.',
                below: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [signInButtons, if (errorLine != null) errorLine],
                ),
              ),
            ],
          ),
        ],
      );
    }

    if (account.isAnonymous) {
      final guestAge = ref
          .watch(guestSessionProvider)
          .valueOrNull
          ?.ageAt(DateTime.now());
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          SettingsGroup(
            children: [
              SettingsRow(
                label: 'Guest',
                description: settingsGuestAccountCopy(guestAge),
                leading: const _InitialsAvatar(initials: 'G'),
                below: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [signInButtons, if (errorLine != null) errorLine],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SettingsGroup(
            children: [
              SettingsRow(
                label: 'Delete guest account',
                description:
                    'Removes this guest and everything saved under it.',
                trailing: SettingsButton(
                  key: const ValueKey('desktop-delete-account-open'),
                  label: 'Delete guest account…',
                  tone: SettingsButtonTone.danger,
                  onPress:
                      signingIn.value
                          ? null
                          : () => unawaited(
                            showDesktopDeleteAccountDialog(context),
                          ),
                ),
              ),
            ],
          ),
        ],
      );
    }

    final provider = account.signInProviderLabel;
    final identityLine = [
      if (account.displayName != null && account.email != null) account.email!,
      if (provider != null) 'Signed in with $provider',
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        SettingsGroup(
          children: [
            SettingsRow(
              label: account.displayName ?? account.email ?? 'Signed in',
              description: identityLine.isEmpty ? null : identityLine,
              leading: const DesktopUserAvatar(size: 40),
              trailing: SettingsButton(
                label: 'Edit profile',
                onPress: () => openCurrentUserProfileTab(ref),
              ),
            ),
            if (usernameOwner != null)
              ChessUsernameSettings(owner: usernameOwner),
            SettingsRow(
              label: 'Linked chess accounts',
              description:
                  'Lichess, Chess.com and your FIDE record, for your prep and '
                  'game imports.',
              onTap: () => openCurrentUserProfileTab(ref),
              trailing: const SettingsValueChevron(),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsGroup(
          children: [
            SettingsRow(
              label: 'Sign out',
              description:
                  'Board, sound and shortcut settings stay on this device.',
              trailing: SettingsButton(
                label: 'Sign out…',
                icon: Icons.logout_rounded,
                onPress: () => unawaited(_confirmSignOut(context, account)),
              ),
            ),
            SettingsRow(
              label: 'Delete account',
              description:
                  'Permanently deletes your account and synced data. It does '
                  'not cancel ${!kIsWeb && isMacAppStore ? 'a store' : 'an App Store or Google Play'} subscription; cancel '
                  'that in the store first.',
              trailing: SettingsButton(
                key: const ValueKey('desktop-delete-account-open'),
                label: 'Delete account…',
                tone: SettingsButtonTone.danger,
                onPress:
                    () => unawaited(
                      showDesktopDeleteAccountDialog(
                        context,
                        email: account.email,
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

/// Guest account line: how long they have been a guest, and what signing in
/// carries over (the guest merge moves favorites, folders and analyses).
String settingsGuestAccountCopy(Duration? guestAge) {
  const carry =
      'Sign in and your favorites and saved analyses move to your account.';
  if (guestAge == null || guestAge.isNegative) return carry;
  final days = guestAge.inDays;
  if (days < 1) return 'Guest since today. $carry';
  return 'Guest for ${days == 1 ? '1 day' : '$days days'}. $carry';
}

class _SignInButtons extends StatelessWidget {
  const _SignInButtons({
    required this.busy,
    required this.onGoogle,
    required this.onApple,
  });

  final bool busy;
  final VoidCallback onGoogle;
  final VoidCallback onApple;

  @override
  Widget build(BuildContext context) {
    final google = SignInWithGoogleButton(
      label: busy ? 'Signing in…' : 'Sign in with Google',
      height: 36,
      onPressed: busy ? null : onGoogle,
    );
    final apple = SignInWithAppleButton(
      title: SignInWithAppleTitle.signIn,
      height: 36,
      onPressed: busy ? null : onApple,
    );
    // The store edition signs in with Apple natively; it leads there.
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: !kIsWeb && isMacAppStore ? [apple, google] : [google, apple],
    );
  }
}

class _InitialsAvatar extends StatelessWidget {
  const _InitialsAvatar({required this.initials});
  final String initials;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        shape: BoxShape.circle,
        border: Border.all(
          color: context.chessColors.foreground.withValues(alpha: 0.12),
        ),
      ),
      child: Text(
        initials,
        style: TextStyle(
          color: context.chessColors.secondary,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

Future<void> _confirmSignOut(
  BuildContext context,
  SettingsAccount account,
) async {
  final confirmed = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Sign out',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 140),
    pageBuilder:
        (ctx, _, _) => FTheme(
          data: ctx.chessColors.forui,
          child: Center(
            child: Container(
              width: 420,
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              decoration: BoxDecoration(
                color: ctx.chessColors.panel,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: ctx.chessColors.divider),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.4),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Sign out?',
                      style: TextStyle(
                        color: ctx.chessColors.foreground,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      account.email == null
                          ? 'You can sign back in any time. Settings on this '
                              'device stay as they are.'
                          : 'You will be signed out of ${account.email}. You '
                              'can sign back in any time; settings on this '
                              'device stay as they are.',
                      style: TextStyle(
                        color: ctx.chessColors.secondary,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        DesktopDialogButton(
                          label: 'Cancel',
                          onPress: () => Navigator.of(ctx).pop(false),
                        ),
                        const SizedBox(width: 8),
                        DesktopDialogButton(
                          label: 'Sign out',
                          tone: DesktopDialogButtonTone.primary,
                          onPress: () => Navigator.of(ctx).pop(true),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
  );
  if (confirmed == true) {
    await DesktopAuthService.instance.signOut();
  }
}

// ─── Premium ─────────────────────────────────────────────────────────────────

const String kAppStoreSubscriptionsUrl =
    'https://apps.apple.com/account/subscriptions';
const String kGooglePlaySubscriptionsUrl =
    'https://play.google.com/store/account/subscriptions';

/// Where one Premium member manages billing, decided by who bills them.
/// [unknown] is a membership honoured without a live answer (offline grace)
/// or from a store this page does not know: it shows only its date.
enum SettingsBillingHome { web, appStore, googlePlay, mobileApp, unknown }

SettingsBillingHome settingsBillingHome(String? provider) => switch (provider) {
  'stripe' => SettingsBillingHome.web,
  'apple' => SettingsBillingHome.appStore,
  'google' => SettingsBillingHome.googlePlay,
  'revenuecat' => SettingsBillingHome.mobileApp,
  _ => SettingsBillingHome.unknown,
};

class SettingsPremiumSection extends HookConsumerWidget {
  const SettingsPremiumSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = ref.watch(subscriptionProvider);
    final backend = ref.watch(settingsBackendAvailableProvider);
    final opening = useState(false);
    final error = useState<String?>(null);
    useEffect(() {
      // The shared notifier refreshes on its own timer; opening Settings
      // asks once more so the plan row is current.
      Future.microtask(() {
        if (context.mounted && ref.read(settingsBackendAvailableProvider)) {
          unawaited(ref.read(subscriptionProvider.notifier).refresh());
        }
      });
      return null;
    }, const []);

    const header = SettingsSectionHeader(
      icon: Icons.workspace_premium_outlined,
      title: 'Premium',
    );

    Future<void> openUrl(Uri uri) async {
      error.value = null;
      opening.value = true;
      try {
        final ok = await launchDesktopWebUrl(uri);
        if (!ok) error.value = 'Could not open ${uri.host} in your browser.';
      } catch (e) {
        error.value = '$e';
      } finally {
        if (context.mounted) opening.value = false;
      }
    }

    Future<void> seePlans() async {
      error.value = null;
      try {
        await showDesktopPremiumPaywall(
          context,
          surface: 'settings_subscription',
        );
        if (context.mounted) {
          unawaited(ref.read(subscriptionProvider.notifier).refresh());
        }
      } catch (_) {
        if (context.mounted) error.value = 'Could not load Premium. Try again.';
      }
    }

    final storeEdition = !kIsWeb && isMacAppStore;
    Widget planRow;
    if (!backend) {
      planRow = const SettingsRow(
        label: 'Membership can’t be checked',
        description:
            'ChessEver could not reach its server when it started. Your '
            'membership is unchanged; it shows again after the next launch.',
      );
    } else if (sub.isLoading && !sub.isSubscribed) {
      planRow = const _LoadingPlanRow();
    } else if (!sub.isSubscribed && sub.error != null) {
      // An unanswered check is not "Free": never offer a second purchase
      // to a member who is only offline.
      planRow = SettingsRow(
        label: 'Membership not checked',
        description:
            'Your membership could not be verified just now. Check your '
            'connection and try again.',
        trailing: SettingsButton(
          label: 'Try again',
          onPress:
              () =>
                  unawaited(ref.read(subscriptionProvider.notifier).refresh()),
        ),
      );
    } else if (!sub.isSubscribed) {
      planRow = SettingsRow(
        label: 'Free',
        description:
            'Premium opens the full games database, opening explorer games, '
            'Toby and unlimited libraries, on every device.',
        trailing:
            storeEdition
                ? null
                : SettingsButton(
                  label: 'See plans',
                  tone: SettingsButtonTone.primary,
                  onPress: () => unawaited(seePlans()),
                ),
        below: storeEdition ? const MacAppStorePlans() : null,
      );
    } else {
      final home = settingsBillingHome(sub.provider);
      final expiry = sub.expirationDate;
      final grace = sub.inBillingGracePeriod;
      final ending = !sub.willRenew && expiry != null;
      final billedBy = switch (home) {
        SettingsBillingHome.appStore => 'Billed by the App Store',
        SettingsBillingHome.unknown => null,
        // This edition names no other place that sells Premium.
        _ when storeEdition => 'Billed outside the Mac App Store',
        SettingsBillingHome.web => 'Billed on chessever.com',
        SettingsBillingHome.googlePlay => 'Billed by Google Play',
        SettingsBillingHome.mobileApp => 'Bought in the ChessEver phone app',
      };
      final when =
          expiry == null
              ? 'No end date'
              : home == SettingsBillingHome.unknown
              ? 'Premium until ${settingsFormatDate(expiry)}'
              : ending
              ? 'Ends ${settingsFormatDate(expiry)}, won’t renew'
              : sub.inTrial
              ? 'Free trial, first payment ${settingsFormatDate(expiry)}'
              : 'Renews ${settingsFormatDate(expiry)}';
      final description =
          grace
              ? 'Your last payment didn’t go through. Premium stays on while '
                  'you update it.'
              : [when, if (billedBy != null) billedBy].join(' · ');
      // The store edition sends only App Store members to Apple; every other
      // member is told where they subscribed, without a website link.
      // A claimed gift has no Stripe customer, so the billing page could
      // only answer with an error.
      final gift = PremiumMembership.of(sub)?.gift ?? false;
      final Uri? manage = switch (home) {
        _ when gift => null,
        SettingsBillingHome.appStore => Uri.parse(kAppStoreSubscriptionsUrl),
        _ when storeEdition => null,
        SettingsBillingHome.web => desktopAccountWebUri(),
        SettingsBillingHome.googlePlay => Uri.parse(
          kGooglePlaySubscriptionsUrl,
        ),
        SettingsBillingHome.mobileApp || SettingsBillingHome.unknown => null,
      };
      final manageLabel = switch (home) {
        _ when grace => 'Update payment',
        SettingsBillingHome.web => 'Manage on chessever.com',
        SettingsBillingHome.appStore => 'Manage in the App Store',
        SettingsBillingHome.googlePlay => 'Manage in Google Play',
        SettingsBillingHome.mobileApp || SettingsBillingHome.unknown => '',
      };
      final hint = switch (home) {
        _ when manage != null || gift => null,
        SettingsBillingHome.unknown => null,
        _ when storeEdition =>
          'Manage it with the provider you used to subscribe.',
        SettingsBillingHome.web =>
          'Manage it on chessever.com/account in a browser.',
        SettingsBillingHome.googlePlay || SettingsBillingHome.mobileApp =>
          'Manage it in the App Store or Google Play on the phone you '
              'subscribed with.',
        _ => null,
      };
      planRow = SettingsRow(
        label: 'ChessEver Premium',
        caption: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SettingsStatusChip(
                  label:
                      grace
                          ? 'Payment issue'
                          : ending
                          ? 'Ending'
                          : 'Active',
                  tone:
                      grace
                          ? SettingsChipTone.problem
                          : ending
                          ? SettingsChipTone.neutral
                          : SettingsChipTone.positive,
                ),
                Text(description, style: kSettingsDescriptionStyle(context)),
              ],
            ),
            if (hint != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(hint, style: kSettingsDescriptionStyle(context)),
              ),
          ],
        ),
        trailing:
            manage == null
                ? null
                : SettingsButton(
                  label: opening.value ? 'Opening…' : manageLabel,
                  trailingIcon: Icons.open_in_new_rounded,
                  tone:
                      grace
                          ? SettingsButtonTone.primary
                          : SettingsButtonTone.neutral,
                  onPress:
                      opening.value ? null : () => unawaited(openUrl(manage)),
                ),
        // The store edition keeps its plans and Restore purchases in reach
        // for members too, as before.
        below: storeEdition ? const MacAppStorePlans() : null,
      );
    }

    final showGift = !storeEdition && !isMicrosoftStore && backend;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        SettingsGroup(
          children: [
            planRow,
            if (showGift)
              SettingsRow(
                label: 'Gift Premium',
                description: 'Send a Premium membership to another player.',
                onTap: () => openSettingsLink(context, '/gift'),
                trailing: const SettingsValueChevron(),
              ),
          ],
        ),
        if (error.value != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(
              error.value!,
              style: TextStyle(
                color: context.chessColors.danger,
                fontSize: 12.5,
              ),
            ),
          ),
      ],
    );
  }
}

class _LoadingPlanRow extends StatelessWidget {
  const _LoadingPlanRow();

  @override
  Widget build(BuildContext context) {
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        borderRadius: BorderRadius.circular(4),
      ),
    );
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [bar(120, 10), const SizedBox(height: 8), bar(220, 8)],
        ),
      ),
    );
  }
}

String settingsFormatDate(DateTime when) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[when.month - 1]} ${when.day}, ${when.year}';
}

// ─── Botvinnik ───────────────────────────────────────────────────────────────

/// Whether the Botvinnik section exists in this build.
bool get settingsShowsBotvinnik => ChatApi.buildEnabled;

class SettingsBotvinnikSection extends ConsumerWidget {
  const SettingsBotvinnikSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(botvinnikEnabledProvider).valueOrNull ?? true;
    final account = ref.watch(settingsAccountProvider);
    final permanent = account?.isPermanent == true;
    final sharing =
        permanent
            ? ref.watch(settingsAiSharingProvider(account!.userId)).valueOrNull
            : null;
    void setEnabled(bool value) {
      unawaited(ref.read(botvinnikEnabledProvider.notifier).setEnabled(value));
      if (!value) ref.read(botvinnikDockProvider.notifier).close();
    }

    Future<void> review() async {
      await showBotvinnikAiConsent(context);
      if (account != null) {
        ref.invalidate(settingsAiSharingProvider(account.userId));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeader(
          icon: Icons.forum_outlined,
          title: 'Botvinnik',
        ),
        SettingsGroup(
          children: [
            SettingsRow(
              label: 'Show Botvinnik',
              description:
                  'The chess assistant in the sidebar and on event and player '
                  'pages. Your chats stay saved while it is hidden.',
              onToggle: () => setEnabled(!enabled),
              toggled: enabled,
              trailing: SettingsSwitch(value: enabled, onChange: setEnabled),
            ),
            SettingsRow(
              label: 'Share chats to improve Botvinnik',
              enabled: permanent,
              description:
                  !permanent
                      ? 'Available when you sign in.'
                      : sharing == null
                      ? 'Checking…'
                      : sharing
                      ? 'Allowed. You can change this any time.'
                      : 'Not allowed. Your chats stay private to you.',
              trailing: SettingsButton(
                label: 'Review…',
                onPress: permanent ? () => unawaited(review()) : null,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
