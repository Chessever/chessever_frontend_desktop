import 'dart:async';

import 'package:chessground/chessground.dart' show PieceSet;
import 'package:dartchess/dartchess.dart' show PieceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart'
    show showVisitorGateSheet;
import 'package:chessever/desktop/auth/visitor_gate.dart'
    show VisitorGateAction;
import 'package:chessever/desktop/panes/contest_street.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart'
    show PremiumHeadline;
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/services/desktop_supabase_init.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/settings/settings_primitives.dart';
import 'package:chessever/theme/app_theme.dart';

import 'package:flutter/foundation.dart' show kIsWeb;

part 'referral_contest.dart';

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
                  ? query.view == 'summary'
                      ? const SizedBox.shrink()
                      : const SettingsRow(
                        label: 'Rewards aren’t available for this account yet.',
                      )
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

/// The accounts the server last said have rewards, so Settings opens with the
/// section in place the second time.
final _withRewards = <String>{};

/// Whether this account has rewards. False until the server says so, and
/// always in the Mac App Store edition: referrals earn Premium on the website.
bool useRewardsAvailable(WidgetRef ref) {
  final owner = _useOwner();
  if (owner == null || !kIsWeb && isMacAppStore) return false;
  final data =
      ref
          .watch(_dashboard((owner: owner, view: 'summary', offset: 0)))
          .valueOrNull;
  if (data != null) {
    data['available'] == false
        ? _withRewards.remove(owner)
        : _withRewards.add(owner);
  }
  return _withRewards.contains(owner);
}

class RewardSummary extends HookConsumerWidget {
  const RewardSummary({super.key, this.profile = false});
  final bool profile;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owner = _useOwner();
    void open(TabKind kind) =>
        ref.read(desktopTabsProvider.notifier).open(kind, reuseExisting: true);
    if (owner == null || !kIsWeb && isMacAppStore) {
      return const SizedBox.shrink();
    }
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
                if (contestWebEnabled) const _ContestBanner(),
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
                label: 'ChessEver points',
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
    useEffect(() {
      if (!copied.value) return null;
      final timer = Timer(
        const Duration(seconds: 2),
        () => copied.value = false,
      );
      return timer.cancel;
    }, [copied.value]);
    final link = 'https://chessever.com/r/$code';
    return SettingsRow(
      label: 'Your referral link',
      caption: SelectableText(
        link,
        style: TextStyle(
          color: context.chessColors.accent,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
      trailing: DesktopDialogButton(
        label: copied.value ? 'Copied' : 'Copy',
        icon: copied.value ? Icons.check_rounded : Icons.copy_rounded,
        tone: DesktopDialogButtonTone.primary,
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
    void refresh() => ref.invalidate(_dashboard(query));
    final content = _data(ref, query, (data) {
      final rows = (data['rows'] as List).cast<Map<String, dynamic>>();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Overview(points: points, data: data),
          if (!points || (rows.isEmpty && offset.value == 0)) ...[
            const SizedBox(height: 18),
            SettingsGroup(
              children: [
                _LinkRow(code: data['code'] as String),
                if (!points && data['sending'] == true)
                  _Invite(
                    onSent: () {
                      offset.value = 0;
                      ref.invalidate(_dashboard);
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: 26),
          Text(
            points ? 'Points history' : 'Friends and invitations',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: colors.foreground,
            ),
          ),
          const SizedBox(height: 12),
          SettingsGroup(
            children: [
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(26),
                  child: Column(
                    children: [
                      Icon(
                        points
                            ? Icons.emoji_events_outlined
                            : Icons.people_outline_rounded,
                        size: 32,
                        color: colors.accent,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        offset.value > 0
                            ? 'End of history'
                            : points
                            ? 'No points earned yet'
                            : 'No invitations yet',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.foreground,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (offset.value == 0) ...[
                        const SizedBox(height: 6),
                        Text(
                          points
                              ? 'Share your link above to earn your first 100 points.'
                              : 'Email invitations appear here right away. People who use your link appear after they join.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colors.secondary,
                            fontSize: 13,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              for (final row in rows) _Activity(row: row),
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
    });
    if (!isCompactWebLayout(context)) {
      // The app's page: the title on the shared grid, the history under it in
      // a short column that starts on the same edge.
      return ColoredBox(
        color: colors.background,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              inset: PageGrid.gutter,
              title: points ? 'ChessEver points' : 'Referrals',
              stackTabsBelow: 0,
              actions: [
                DesktopDialogIconButton(
                  icon: Icons.refresh_rounded,
                  tooltip: 'Refresh',
                  onPress: refresh,
                ),
              ],
            ),
            Expanded(
              child: ListView(
                padding: PageGrid.sides(context, bottom: 28),
                children: [
                  Align(
                    alignment: AlignmentDirectional.topStart,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: content,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return ColoredBox(
      color: colors.background,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      points ? 'ChessEver points' : 'Referrals',
                      style: TextStyle(
                        color: colors.foreground,
                        fontSize: 23,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.6,
                      ),
                    ),
                  ),
                  DesktopDialogIconButton(
                    icon: Icons.refresh_rounded,
                    tooltip: 'Refresh',
                    onPress: refresh,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              content,
            ],
          ),
        ),
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.points, required this.data});
  final bool points;
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final accent = points ? const Color(0xffffd581) : const Color(0xff8ae6e0);
    final format = NumberFormat.decimalPattern();
    String amount(String key) => format.format(data[key] as num);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          colors:
              points
                  ? const [Color(0xff192036), Color(0xff37304c)]
                  : const [Color(0xff102832), Color(0xff164e57)],
        ),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.white, fontSize: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              alignment: Alignment.centerLeft,
              children: [
                Positioned(
                  right: -12,
                  child: Transform.rotate(
                    angle: -.16,
                    child: SizedBox.square(
                      dimension: 140,
                      child: CustomPaint(painter: _BoardPattern(accent)),
                    ),
                  ),
                ),
                Positioned(
                  right: 16,
                  child: Image(
                    image:
                        PieceSet.cburnettAssets[points
                            ? PieceKind.whiteQueen
                            : PieceKind.whiteKnight]!,
                    width: 74,
                    height: 74,
                    excludeFromSemantics: true,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 96, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        points ? 'Total points' : 'Referral points',
                        style: TextStyle(
                          color: accent,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          amount(points ? 'balance' : 'referralPoints'),
                          style: const TextStyle(
                            fontSize: 42,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'Earn 100 points when a friend joins and verifies their account within 30 days.',
                style: const TextStyle(height: 1.45, color: Color(0xffedf4fa)),
              ),
            ),
            const SizedBox(height: 18),
            Container(
              color: const Color(0x26000000),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Row(
                children: [
                  for (final metric in [
                    if (points)
                      ('referralPoints', 'From referrals')
                    else
                      ('clicks', 'Link clicks'),
                    ('joined', 'Friends joined'),
                  ])
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            amount(metric.$1),
                            style: TextStyle(
                              color: accent,
                              fontSize: 21,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            metric.$2,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xffd7e2ed),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BoardPattern extends CustomPainter {
  const _BoardPattern(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color.withValues(alpha: .09);
    final side = size.width / 5;
    for (var i = 0; i < 25; i += 2) {
      canvas.drawRect(
        Rect.fromLTWH(i % 5 * side, i ~/ 5 * side, side, side),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BoardPattern oldDelegate) => color != oldDelegate.color;
}

class _Activity extends StatelessWidget {
  const _Activity({required this.row});
  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final c = context.chessColors;
    final positive =
        c.isLight ? const Color(0xff116744) : const Color(0xff84e5b6);
    final pending =
        c.isLight ? const Color(0xff865100) : const Color(0xffffcf77);
    final amount = row['amount'] as int;
    final delta = "${amount > 0 ? '+' : ''}$amount";
    final (icon, label, ink) = switch (row['status']) {
      'pending' => (Icons.schedule_rounded, 'Pending', pending),
      'expired' => (Icons.history_rounded, 'Expired', c.secondary),
      'joined' => (Icons.person_add_alt_1_rounded, 'Joined · $delta', positive),
      _ => (
        Icons.emoji_events_outlined,
        '$delta pts',
        amount > 0 ? positive : c.secondary,
      ),
    };
    final date = DateTime.parse(row['at_time'] as String).toLocal();
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: ink.withValues(alpha: .11),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: ink),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 440;
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: ink.withValues(alpha: .09),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(9),
                  child: Icon(icon, size: 19, color: ink),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row['label'] as String,
                      style: TextStyle(
                        fontSize: 14,
                        color: c.foreground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      DateFormat.yMMMd().add_jm().format(date),
                      style: TextStyle(color: c.metadata, fontSize: 12),
                    ),
                    if (stacked) ...[const SizedBox(height: 8), badge],
                  ],
                ),
              ),
              if (!stacked) ...[const SizedBox(width: 12), badge],
            ],
          ),
        );
      },
    );
  }
}

/// Asks the server to email one invitation. Returns whether it was recorded,
/// and what to tell the sender.
Future<(bool, String)> _inviteByEmail(String text) async {
  final address = text.trim();
  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(address)) {
    return (false, 'Enter a valid email address.');
  }
  try {
    await Supabase.instance.client.rpc(
      'friend_invite',
      params: {'p_email': address},
    );
    return (true, 'Invitation recorded for $address.');
  } catch (_) {
    return (false, 'Could not invite this friend. Try again later.');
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
      busy.value = true;
      final (sent, text) = await _inviteByEmail(email.text);
      if (!context.mounted) return;
      busy.value = false;
      message.value = text;
      if (!sent) return;
      email.clear();
      onSent();
    }

    return SettingsRow(
      label: 'Invite by email',
      description: message.value,
      stacked: true,
      below: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 460;
          final field = FTextField(
            controller: email,
            hint: 'Friend’s email address',
            keyboardType: TextInputType.emailAddress,
          );
          final button = DesktopDialogButton(
            label: busy.value ? 'Sending…' : 'Send invitation',
            icon: Icons.send_outlined,
            fillWidth: narrow,
            onPress: busy.value ? null : send,
            tone: DesktopDialogButtonTone.primary,
          );
          return narrow
              ? Column(children: [field, const SizedBox(height: 10), button])
              : Row(
                children: [
                  Expanded(child: field),
                  const SizedBox(width: 12),
                  button,
                ],
              );
        },
      ),
    );
  }
}

void refreshFriendRewards(WidgetRef ref) => ref.invalidate(_dashboard);
