import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart';
import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/theme/app_theme.dart';

/// What the star dialog chose.
enum _StarAnswer { notify, quiet, off }

/// The star over the whole repertoire, as on the phone: off, starred
/// quietly, or starred with a push for each new game that reaches it.
///
/// Starring needs an account (the subscription is the account's). Notify me
/// is offered only where the server takes Repertoire alerts; a quiet star
/// offers the upgrade on its next press.
class RepertoireStarButton extends ConsumerStatefulWidget {
  const RepertoireStarButton({super.key, this.compact = false});

  final bool compact;

  @override
  ConsumerState<RepertoireStarButton> createState() =>
      _RepertoireStarButtonState();
}

class _RepertoireStarButtonState extends ConsumerState<RepertoireStarButton> {
  bool _busy = false;

  /// Only a true answer is cached, so a session that asked before the
  /// server gained alerts asks again rather than never offering Notify me.
  /// An unknown answer still offers it: a failed Notify me says so.
  Future<bool> _alertsAvailable(String account) async {
    if (ref.read(repertoireAlertsAvailableProvider) == true) return true;
    final answer = await ref.read(repertoireAlertProbeProvider)(account);
    if (!mounted) return false;
    if (answer == true) {
      ref.read(repertoireAlertsAvailableProvider.notifier).state = true;
    }
    return answer ?? true;
  }

  Future<_StarAnswer?> _ask({required bool upgrade}) => showDesktopDialog(
    context,
    builder:
        (dialogContext) => RepertoireDialogFrame(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  upgrade
                      ? 'Get notifications for this repertoire?'
                      : 'Star your repertoire',
                  style: RepertoireType.heading(context),
                ),
                const SizedBox(height: 10),
                Text(
                  'Notify me sends a push to the ChessEver app on your phone '
                  'when a new game reaches an opening or position you saved.',
                  style: RepertoireType.note(context),
                ),
                const SizedBox(height: 20),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    DesktopDialogButton(
                      label: upgrade ? 'Turn off star' : 'Just star',
                      onPress:
                          () => Navigator.of(
                            dialogContext,
                          ).pop(upgrade ? _StarAnswer.off : _StarAnswer.quiet),
                    ),
                    DesktopDialogButton(
                      label: 'Notify me',
                      tone: DesktopDialogButtonTone.primary,
                      onPress:
                          () => Navigator.of(
                            dialogContext,
                          ).pop(_StarAnswer.notify),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
  );

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final user = ref.read(currentUserProvider);
      if (user == null || user.isAnonymous) {
        // The web visitor sheet carries the catalog's Repertoire copy; the
        // native guest prompt keeps its own.
        final signedIn =
            kIsWeb
                ? await requestVisitorGate(
                  context,
                  VisitorGateAction.starRepertoire,
                )
                : await showDesktopAccountSignIn(
                  context,
                  surface: 'repertoire_star',
                  title: 'Sign in to star your repertoire',
                  message:
                      'Your star and its notifications belong to your account, so '
                      'they follow you to every ChessEver app.',
                );
        if (!signedIn || !mounted) return;
      }
      final account = ref.read(currentUserProvider)?.id;
      if (account == null || !mounted) return;
      final provider = myRepertoireProvider(account);
      final current = ref.read(provider);
      if (current.openings.isEmpty &&
          ref.read(repertoirePositionsProvider(account)).isEmpty) {
        showDesktopToast(
          context,
          'Save an opening or a position before starring your repertoire.',
        );
        return;
      }
      _StarAnswer? answer;
      switch (current.star) {
        case RepertoireStarChoice.off:
          answer =
              await _alertsAvailable(account) && mounted
                  ? await _ask(upgrade: false)
                  : _StarAnswer.quiet;
        case RepertoireStarChoice.quiet:
          answer =
              await _alertsAvailable(account) && mounted
                  ? await _ask(upgrade: true)
                  : _StarAnswer.off;
        case RepertoireStarChoice.notify:
          answer = _StarAnswer.off;
      }
      if (answer == null || !mounted) return;
      if (ref.read(currentUserProvider)?.id != account) return;
      if (ref.read(provider).star != current.star) return;
      final choice = switch (answer) {
        _StarAnswer.notify => RepertoireStarChoice.notify,
        _StarAnswer.quiet => RepertoireStarChoice.quiet,
        _StarAnswer.off => RepertoireStarChoice.off,
      };
      final saved = await ref.read(provider.notifier).setStar(choice);
      if (!mounted) return;
      if (!saved) {
        showDesktopToast(
          context,
          choice == RepertoireStarChoice.notify
              ? 'Could not turn on repertoire notifications. Try again or '
                  'choose Just star.'
              : 'Could not update your repertoire star. Try again.',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(currentUserProvider.select((user) => user?.id));
    final star =
        account == null
            ? RepertoireStarChoice.off
            : ref.watch(
              myRepertoireProvider(account).select((state) => state.star),
            );
    final (label, icon, tooltip) = switch (star) {
      RepertoireStarChoice.off => (
        'Star',
        Icons.star_outline_rounded,
        'Star your repertoire',
      ),
      RepertoireStarChoice.quiet => (
        'Starred',
        Icons.star_rounded,
        'Starred without notifications. Press to get them or unstar.',
      ),
      RepertoireStarChoice.notify => (
        'Notifying',
        Icons.notifications_active_outlined,
        'A push reaches your phone for each new game. Press to unstar.',
      ),
    };
    if (widget.compact) {
      return PhoneEventButton(
        label: tooltip,
        icon: Icon(
          icon,
          size: 24,
          color:
              star == RepertoireStarChoice.off
                  ? context.chessColors.foreground
                  : context.chessColors.accent,
        ),
        onPress: _toggle,
      );
    }
    return DesktopToolbarPillButton(
      label: label,
      icon: icon,
      tooltip: tooltip,
      busy: _busy,
      tone:
          star == RepertoireStarChoice.off
              ? DesktopToolbarPillTone.neutral
              : DesktopToolbarPillTone.primary,
      onPress: _busy ? null : _toggle,
    );
  }
}
