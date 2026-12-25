import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:forui/forui.dart';
import 'package:chessever/desktop/services/desktop_supabase_init.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/settings/settings_primitives.dart';
import 'package:chessever/theme/app_theme.dart';
import 'friend_rewards.dart' show refreshFriendRewards, useRewardsAvailable;

final _identity = FutureProvider.autoDispose.family<String, String>((
  ref,
  owner,
) async {
  final client = Supabase.instance.client;
  if (client.auth.currentUser?.id != owner) throw StateError('Account changed');
  final result = await client.rpc('my_chess_username') as Map<String, dynamic>;
  return result['username'] as String;
});

/// The account whose username Settings shows, or null when it has none:
/// guests and accounts without a confirmed email.
String? useChessUsernameOwner() {
  final auth =
      DesktopSupabaseInit.isInitialized ? Supabase.instance.client.auth : null;
  useStream(useMemoized(() => auth?.onAuthStateChange, [auth]));
  final user = auth?.currentUser;
  return user == null || user.isAnonymous || user.emailConfirmedAt == null
      ? null
      : user.id;
}

/// The username row of the Account group. It keeps its place while it loads
/// and when it fails, so the rows under it never move.
class ChessUsernameSettings extends HookConsumerWidget {
  const ChessUsernameSettings({super.key, required this.owner});

  final String owner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = _identity(owner);
    final referral = useRewardsAvailable(ref);
    return ref
        .watch(query)
        .when(
          loading:
              () =>
                  const SettingsRow(label: 'Username', description: 'Loading…'),
          error:
              (_, _) => SettingsRow(
                label: 'Username',
                description: 'Could not load your username.',
                trailing: SettingsButton(
                  label: 'Retry',
                  onPress: () => ref.invalidate(query),
                ),
              ),
          data:
              (name) => _UsernameRow(
                key: ValueKey((owner, name)),
                owner: owner,
                name: name,
                referral: referral,
              ),
        );
  }
}

class _UsernameRow extends HookConsumerWidget {
  const _UsernameRow({
    super.key,
    required this.owner,
    required this.name,
    required this.referral,
  });

  final String owner;
  final String name;

  /// Whether this account takes part in referrals.
  final bool referral;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editing = useState(false);
    final saving = useState(false);
    final input = useTextEditingController(text: name);
    final error = useState<String?>(null);
    final profile = Uri.https('chessever.com', '/@$name');
    final invite = Uri.https('chessever.com', '/r/$name');
    Future<void> copy(Uri url) async {
      await Clipboard.setData(ClipboardData(text: url.toString()));
      if (context.mounted) {
        showDesktopToast(
          context,
          url == profile ? 'Profile link copied' : 'Referral link copied',
        );
      }
    }

    Future<void> save() async {
      final value = input.text.trim().toLowerCase().replaceFirst(
        RegExp(r'^@'),
        '',
      );
      if (!RegExp(r'^[a-z][a-z0-9_]{2,23}$').hasMatch(value)) {
        error.value =
            'Use 3–24 letters (a–z), numbers or underscores. Start with a letter.';
        return;
      }
      if (saving.value) return;
      saving.value = true;
      error.value = null;
      try {
        final client = Supabase.instance.client;
        if (client.auth.currentUser?.id != owner) {
          throw StateError('Account changed');
        }
        await client.rpc(
          'my_chess_username',
          params: {'p_username': value, 'p_expected_owner': owner},
        );
        if (!context.mounted) return;
        editing.value = false;
        ref.invalidate(_identity(owner));
        refreshFriendRewards(ref);
      } on PostgrestException catch (e) {
        if (context.mounted) {
          error.value = switch (e.code) {
            '23505' => 'That username is taken. Try another.',
            '22023' => 'That username is reserved. Try another.',
            'P0001' => 'Too many username changes. Try again later.',
            _ => 'Could not save your username. Please try again.',
          };
        }
      } catch (_) {
        if (context.mounted) {
          error.value = 'Could not save your username. Please try again.';
        }
      } finally {
        if (context.mounted) saving.value = false;
      }
    }

    Future<void> viewProfile() async {
      try {
        if (await launchUrl(profile, mode: LaunchMode.externalApplication)) {
          return;
        }
      } catch (_) {}
      if (context.mounted) {
        showDesktopToast(
          context,
          'Could not open your profile. Copy the link instead.',
          error: true,
        );
      }
    }

    if (editing.value) {
      return SettingsRow(
        label: 'Username',
        description:
            'Your name and username are public.'
            '${referral ? ' Old referral links keep working.' : ''}',
        below: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: FTextField(
                controller: input,
                hint: 'Username',
                autofocus: true,
                autocorrect: false,
                enabled: !saving.value,
                onSubmit: (_) => save(),
              ),
            ),
            if (error.value case final message?) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: TextStyle(
                    color: context.chessColors.danger,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                SettingsButton(
                  label: 'Save',
                  tone: SettingsButtonTone.primary,
                  busy: saving.value,
                  onPress: saving.value ? null : save,
                ),
                SettingsButton(
                  label: 'Cancel',
                  onPress:
                      saving.value
                          ? null
                          : () {
                            error.value = null;
                            editing.value = false;
                          },
                ),
              ],
            ),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder:
          (context, box) => SettingsRow(
            label: 'Username',
            caption: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '@$name',
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Your name and username are public.',
                  style: kSettingsDescriptionStyle(context),
                ),
              ],
            ),
            trailing: Wrap(
              alignment:
                  box.maxWidth < kSettingsStackBelowWidth
                      ? WrapAlignment.start
                      : WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                SettingsButton(
                  label: 'Edit',
                  onPress: () {
                    input.text = name;
                    error.value = null;
                    editing.value = true;
                  },
                ),
                // The public profile is a page of the website.
                if (kIsWeb || !isMacAppStore)
                  SettingsButton(label: 'View profile', onPress: viewProfile),
                SettingsButton(
                  label: 'Copy profile link',
                  onPress: () => copy(profile),
                ),
                if (referral)
                  SettingsButton(
                    label: 'Copy referral link',
                    onPress: () => copy(invite),
                  ),
              ],
            ),
          ),
    );
  }
}
