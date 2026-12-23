import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:chessever/desktop/services/desktop_supabase_init.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/settings/settings_primitives.dart';
import 'package:chessever/theme/app_theme.dart';

typedef _Query = ({String owner, String view, int offset});
final _dashboard = FutureProvider.autoDispose
    .family<Map<String, dynamic>, _Query>((ref, q) async {
      final client = Supabase.instance.client;
      if (client.auth.currentUser?.id != q.owner) {
        throw StateError('Account changed');
      }
      final timer = Timer(const Duration(minutes: 1), ref.invalidateSelf);
      ref.onDispose(timer.cancel);
      return await client.rpc(
            'friend_dashboard',
            params: {'p_view': q.view, 'p_offset': q.offset},
          )
          as Map<String, dynamic>;
    });

String? _useOwner() {
  final auth =
      DesktopSupabaseInit.isInitialized ? Supabase.instance.client.auth : null;
  useStream(useMemoized(() => auth?.onAuthStateChange, [auth]));
  final u = auth?.currentUser;
  return u == null || u.isAnonymous || u.emailConfirmedAt == null ? null : u.id;
}

Widget _data(
  WidgetRef ref,
  _Query query,
  Widget Function(Map<String, dynamic>) render,
) => ref
    .watch(_dashboard(query))
    .when(
      data:
          (data) =>
              data['available'] == false
                  ? const SizedBox.shrink()
                  : render(data),
      loading: () => const SettingsRow(label: 'Loading…'),
      error:
          (_, __) => SettingsRow(
            label: 'Could not load rewards',
            trailing: DesktopDialogButton(
              label: 'Retry',
              onPress: () => ref.invalidate(_dashboard(query)),
            ),
          ),
    );

class RewardSummary extends HookConsumerWidget {
  const RewardSummary({super.key, this.profile = false});
  final bool profile;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owner = _useOwner();
    void open(TabKind kind) =>
        ref.read(desktopTabsProvider.notifier).open(kind, reuseExisting: true);
    if (owner == null) return const SizedBox.shrink();
    return _data(
      ref,
      (owner: owner, view: 'summary', offset: 0),
      (data) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!profile) ...[
            const SettingsSectionHeader(
              icon: Icons.person_add_alt_1_outlined,
              title: 'Referral',
            ),
            SettingsGroup(
              children: [
                _LinkRow(code: data['code'] as String),
                SettingsRow(
                  label: 'View referral details',
                  onTap: () => open(TabKind.referrals),
                  trailing: const SettingsValueChevron(),
                ),
              ],
            ),
            const SizedBox(height: 20),
          ],
          SettingsGroup(
            children: [
              SettingsRow(
                label: 'Gamification points',
                leading: const Icon(Icons.emoji_events_outlined),
                onTap: () => open(TabKind.points),
                trailing: SettingsValueChevron(value: "${data['balance']}"),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

class _LinkRow extends HookWidget {
  const _LinkRow({required this.code});
  final String code;
  @override
  Widget build(BuildContext context) {
    final copied = useState(false);
    final link = 'https://chessever.com/r/$code';
    return SettingsRow(
      label: 'Your referral link',
      caption: SelectableText(link),
      trailing: DesktopDialogButton(
        label: copied.value ? 'Copied' : 'Copy',
        icon: Icons.copy_rounded,
        onPress: () async {
          await Clipboard.setData(ClipboardData(text: link));
          if (context.mounted) copied.value = true;
        },
      ),
    );
  }
}

class RewardDetails extends HookConsumerWidget {
  const RewardDetails({required this.points, super.key});
  final bool points;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owner = _useOwner();
    if (owner == null) {
      return const Center(
        child: Text('Sign in with a verified account to continue.'),
      );
    }
    return _History(
      key: ValueKey((owner, points)),
      owner: owner,
      points: points,
    );
  }
}

class _History extends HookConsumerWidget {
  const _History({super.key, required this.owner, required this.points});
  final String owner;
  final bool points;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offset = useState(0);
    final query = (
      owner: owner,
      view: points ? 'points' : 'referrals',
      offset: offset.value,
    );
    final colors = context.chessColors;
    return ColoredBox(
      color: colors.background,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            children: [
              SettingsSectionHeader(
                icon:
                    points
                        ? Icons.emoji_events_outlined
                        : Icons.person_add_alt_1_outlined,
                title: points ? 'Gamification points' : 'Referral',
                trailing: DesktopDialogButton(
                  label: 'Refresh',
                  onPress: () => ref.invalidate(_dashboard(query)),
                ),
              ),
              _data(ref, query, (data) {
                final rows =
                    (data['rows'] as List).cast<Map<String, dynamic>>();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      points
                          ? "${data['balance']} points"
                          : "${data['referralPoints']} referral points",
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        color: colors.foreground,
                      ),
                    ),
                    if (!points)
                      Text(
                        "${data['clicks']} link clicks   ·   ${data['joined']} friends joined",
                        style: TextStyle(color: colors.foreground),
                      ),
                    const SizedBox(height: 10),
                    Text(
                      'Earn 100 points when a friend joins and verifies a new account. Links and email invitations count for 30 days. Allow a few minutes for points to appear.',
                      style: TextStyle(color: colors.foreground),
                    ),
                    if (!points) ...[
                      const SizedBox(height: 18),
                      SettingsGroup(
                        children: [
                          _LinkRow(code: data['code']),
                          if (data['sending'] == true)
                            _Invite(
                              onSent: () {
                                offset.value = 0;
                                ref.invalidate(_dashboard);
                              },
                            )
                          else
                            const SettingsRow(
                              label:
                                  'Email invitations are currently unavailable.',
                            ),
                        ],
                      ),
                    ],
                    SettingsCaption(
                      points ? 'Points history' : 'Friends and invitations',
                    ),
                    SettingsGroup(
                      children: [
                        if (rows.isEmpty)
                          SettingsRow(
                            label:
                                offset.value > 0
                                    ? 'End of history'
                                    : points
                                    ? 'No points earned yet'
                                    : 'No invitations or signups yet',
                          ),
                        for (final row in rows)
                          SettingsRow(
                            label:
                                points && row['label'] == 'referral'
                                    ? 'Friend joined'
                                    : row['label'] as String,
                            description: DateFormat.yMMMd().add_jm().format(
                              DateTime.parse(
                                row['at_time'] as String,
                              ).toLocal(),
                            ),
                            trailing: Text(
                              row['amount'] == 0
                                  ? (row['status'] == 'pending'
                                      ? 'Pending'
                                      : 'Expired')
                                  : "${points ? '' : 'Joined · '}+${row['amount']}",
                              style: TextStyle(
                                color: colors.foreground,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      children: [
                        if (offset.value > 0)
                          DesktopDialogButton(
                            label: 'Newer',
                            onPress: () => offset.value -= 25,
                          ),
                        if (rows.length == 25)
                          DesktopDialogButton(
                            label: 'Older',
                            onPress: () => offset.value += 25,
                          ),
                      ],
                    ),
                  ],
                );
              }),
            ],
          ),
        ),
      ),
    );
  }
}

class _Invite extends HookWidget {
  const _Invite({required this.onSent});
  final VoidCallback onSent;
  @override
  Widget build(BuildContext context) {
    final email = useTextEditingController();
    final busy = useState(false);
    final message = useState<String?>(null);
    Future<void> send() async {
      final address = email.text.trim();
      if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(address)) {
        message.value = 'Enter a valid email address.';
        return;
      }
      busy.value = true;
      try {
        await Supabase.instance.client.rpc(
          'friend_invite',
          params: {'p_email': address},
        );
        if (!context.mounted) return;
        email.clear();
        message.value = 'Invitation recorded.';
        onSent();
      } catch (_) {
        if (context.mounted) {
          message.value = 'Could not invite this friend. Try again later.';
        }
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return SettingsRow(
      label: 'Invite a friend',
      description: message.value,
      stacked: true,
      below: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FTextField(
            controller: email,
            hint: 'Friend’s email address',
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 10),
          DesktopDialogButton(
            label: busy.value ? 'Sending…' : 'Send invitation',
            onPress: busy.value ? null : send,
            tone: DesktopDialogButtonTone.primary,
          ),
        ],
      ),
    );
  }
}
