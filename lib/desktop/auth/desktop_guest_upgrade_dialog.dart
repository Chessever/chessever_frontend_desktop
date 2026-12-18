import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/services/auth/desktop_auth_browser.dart';
import 'package:chessever/desktop/services/auth/desktop_guest_unsaved_work.dart';
import 'package:chessever/desktop/services/auth/desktop_guest_upgrade.dart';
import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/sign_in_with_apple_button.dart';
import 'package:chessever/desktop/widgets/sign_in_with_google_button.dart';
import 'package:chessever/theme/app_theme.dart';

String _guestDaysLabel(int days) => days == 1 ? '1 day' : '$days days';

/// Shared forui route and surface for guest account prompts. The body scrolls
/// on short browser windows so the sign-in and "Not now" controls stay usable.
Future<T?> _showGuestAccountDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  required double maxWidth,
  String? semanticsLabel,
  bool barrierDismissible = true,
}) {
  return showDesktopDialog<T>(
    context,
    barrierDismissible: barrierDismissible,
    builder:
        (dialogContext) => FDialog.raw(
          semanticsLabel: semanticsLabel,
          constraints: BoxConstraints(
            maxWidth: maxWidth,
            maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.85,
          ),
          builder:
              (bodyContext, _) => DesktopScrollHost(
                child: SingleChildScrollView(child: builder(bodyContext)),
              ),
        ),
  );
}

/// The file name with its parent folder, e.g. `Downloads/analysis.pgn`.
String _shortExportPath(String path) {
  final separator = RegExp(r'[\\/]');
  final last = path.lastIndexOf(separator);
  if (last <= 0) return path;
  return path.substring(path.lastIndexOf(separator, last - 1) + 1);
}

/// First browser entry, then day 7 and weekly after: a dismissible account
/// prompt. Returns `true` when the guest signed in from it.
Future<bool> showDesktopGuestReminder(
  BuildContext context, {
  required int guestDays,
  bool initial = false,
}) async {
  final upgraded = await _showGuestAccountDialog<bool>(
    context,
    maxWidth: 440,
    builder:
        (dialogContext) => _GuestAccountBody(
          surface: initial ? 'guest_initial' : 'guest_reminder',
          title: 'Keep your chess, wherever you play',
          message:
              initial
                  ? 'Sign in with a free account to keep your chess on every '
                      'device. Or choose Not now to try ChessEver as a guest '
                      'for 28 days.'
                  : '${_guestDaysLabel(guestDays)} as a guest. '
                      'A free account keeps it all safe, on every device.',
          dismissLabel: 'Not now',
          onDone: (signedIn) => Navigator.of(dialogContext).pop(signedIn),
        ),
  );
  return upgraded == true;
}

/// Day 28: sign-in is required. The modal cannot be dismissed, but the shell
/// stays mounted underneath it: no tab is closed and no draft is discarded.
/// Unsaved board analysis can be exported to PGN before signing in.
Future<void> showDesktopGuestRequiredSignIn(
  BuildContext context, {
  required int guestDays,
}) async {
  await _showGuestAccountDialog<bool>(
    context,
    maxWidth: 460,
    barrierDismissible: false,
    builder:
        (dialogContext) => PopScope(
          canPop: false,
          child: _GuestAccountBody(
            surface: 'guest_required',
            title: 'Sign in to keep going',
            message:
                '${_guestDaysLabel(guestDays)} as a guest. Sign in with a '
                'free account to keep using ChessEver. Your open boards stay '
                'exactly as they are.',
            offerUnsavedExport: true,
            onDone: (signedIn) {
              if (signedIn) Navigator.of(dialogContext).pop(true);
            },
          ),
        ),
  );
}

/// Purchasing needs a permanent account. Returns `true` when the window acts
/// for one, asking a guest to sign in first. The caller then continues the
/// purchase it was about to start.
Future<bool> ensureDesktopPermanentAccountForPurchase(
  BuildContext context,
) async {
  if (desktopCurrentUserIsPermanent()) return true;
  final signedIn = await _showGuestAccountDialog<bool>(
    context,
    maxWidth: 440,
    builder:
        (dialogContext) => _GuestAccountBody(
          surface: 'purchase',
          title: 'Sign in to subscribe',
          message:
              'Premium belongs to an account, so it follows you to every '
              'device. Sign in with a free account and checkout continues.',
          dismissLabel: 'Cancel',
          onDone: (signedIn) => Navigator.of(dialogContext).pop(signedIn),
        ),
  );
  return signedIn == true && desktopCurrentUserIsPermanent();
}

/// Replaces account-only pane content until the browser has signed in.
class WebAccountSignInPane extends ConsumerWidget {
  const WebAccountSignInPane({
    super.key,
    required this.action,
    required this.child,
  });

  final String action;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(webVisitorProvider)) return child;

    return ColoredBox(
      color: context.chessColors.background,
      child: Center(
        child: DesktopScrollHost(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: context.chessColors.panel,
                  border: Border.all(color: context.chessColors.divider),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: _GuestAccountBody(
                  surface: 'web_account_pane',
                  title: 'Sign in to $action',
                  message: 'Continue with a free ChessEver account.',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GuestAccountBody extends ConsumerStatefulWidget {
  const _GuestAccountBody({
    required this.surface,
    required this.title,
    required this.message,
    this.onDone,
    this.dismissLabel,
    this.offerUnsavedExport = false,
  });

  final String surface;
  final String title;
  final String message;
  final String? dismissLabel;
  final bool offerUnsavedExport;
  final ValueChanged<bool>? onDone;

  @override
  ConsumerState<_GuestAccountBody> createState() => _GuestAccountBodyState();
}

class _GuestAccountBodyState extends ConsumerState<_GuestAccountBody> {
  DesktopAccountProvider? _busyProvider;
  bool _exporting = false;
  String? _error;
  String? _exportedPath;
  bool _completed = false;

  void _complete(bool signedIn) {
    if (_completed) return;
    _completed = true;
    widget.onDone?.call(signedIn);
  }

  List<DesktopUnsavedBoard> _unsavedBoards() {
    if (!widget.offerUnsavedExport) return const [];
    final tabs = ref.read(desktopTabsProvider).tabs;
    return collectDesktopUnsavedBoards(
      retainedSessions: ref.read(boardPaneSessionByTabIdProvider),
      liveReaders: ref.read(boardPaneSnapshotReadersProvider),
      titlesByTabId: {for (final tab in tabs) tab.id: tab.title},
      excludedTabIds: {
        for (final entry in ref.read(boardTabGameArgsByTabIdProvider).entries)
          if (entry.value.accessContext?.isCollectionContent ?? false)
            entry.key,
      },
    );
  }

  Future<void> _signIn(DesktopAccountProvider provider) async {
    setState(() {
      _busyProvider = provider;
      _error = null;
    });
    try {
      final signedIn = await signInDesktopPermanentAccount(
        ref,
        provider,
        surface: widget.surface,
      );
      if (!mounted) return;
      if (signedIn) {
        _complete(true);
        return;
      }
      setState(() => _error = 'Sign-in did not finish. Please try again.');
    } catch (e, st) {
      ErrorReporter.report(e, stackTrace: st, tag: 'auth.guest_upgrade');
      if (mounted) setState(() => _error = desktopSignInErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busyProvider = null);
    }
  }

  Future<void> _export(List<DesktopUnsavedBoard> boards) async {
    setState(() {
      _exporting = true;
      _error = null;
    });
    try {
      final path = await exportDesktopUnsavedBoards(boards);
      if (mounted && path != null) setState(() => _exportedPath = path);
    } catch (e, st) {
      ErrorReporter.report(e, stackTrace: st, tag: 'auth.guest_export');
      if (mounted) setState(() => _error = 'Could not write the PGN file.');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onDone != null) {
      ref.listen<DesktopAccountIdentity>(desktopAccountIdentityProvider, (
        previous,
        next,
      ) {
        if (!next.isPermanent) return;
        final binding = WidgetsBinding.instance;
        binding.addPostFrameCallback((_) {
          if (mounted) _complete(true);
        });
        binding.ensureVisualUpdate();
      });
    }
    final busy = _busyProvider != null;
    final unsaved = _unsavedBoards();
    final exportedPath = _exportedPath;

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.title,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.message,
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          if (unsaved.isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    exportedPath != null
                        ? 'Saved to ${_shortExportPath(exportedPath)}.'
                        : unsaved.length == 1
                        ? '1 board has unsaved analysis.'
                        : '${unsaved.length} boards have unsaved analysis.',
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                DesktopDialogButton(
                  label:
                      _exporting
                          ? 'Exporting…'
                          : exportedPath != null
                          ? 'Export again'
                          : 'Export as PGN',
                  tone: DesktopDialogButtonTone.secondary,
                  onPress: busy || _exporting ? null : () => _export(unsaved),
                ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          SignInWithGoogleButton(
            // The same height as the Apple button below it.
            height: 40,
            onPressed:
                busy
                    ? null
                    : () => unawaited(_signIn(DesktopAccountProvider.google)),
          ),
          const SizedBox(height: 8),
          SignInWithAppleButton(
            // Never smaller than the Google button above it (Apple HIG).
            height: 40,
            onPressed:
                busy
                    ? null
                    : () => unawaited(_signIn(DesktopAccountProvider.apple)),
          ),
          if (busy) ...[
            const SizedBox(height: 12),
            Text(
              switch ((_busyProvider, DesktopAuthBrowser.inApp)) {
                (DesktopAccountProvider.google, _) when kIsWeb =>
                  'Taking you to Google…',
                (_, _) when kIsWeb => 'Taking you to Apple…',
                (DesktopAccountProvider.google, false) =>
                  'Finish signing in with Google in your browser.',
                (DesktopAccountProvider.google, true) =>
                  'Finish signing in with Google in the sign-in window.',
                (_, false) => 'Finish signing in with Apple in your browser.',
                (_, true) => 'Finish signing in with Apple.',
              },
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: context.chessColors.error, fontSize: 12),
            ),
          ],
          if (widget.dismissLabel != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: DesktopDialogButton(
                label: widget.dismissLabel!,
                tone: DesktopDialogButtonTone.ghost,
                // Dismissing mid sign-in matches Esc and the barrier.
                onPress: () => _complete(false),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A general sign-in prompt for guests, used by the shared
/// `showAuthUpgradeSheet` helper. Returns `true` when the window acts for a
/// permanent account afterwards, including when it already did.
Future<bool> showDesktopAccountSignIn(
  BuildContext context, {
  required String surface,
  required String title,
  required String message,
}) async {
  if (desktopCurrentUserIsPermanent()) return true;
  final signedIn = await _showGuestAccountDialog<bool>(
    context,
    maxWidth: 440,
    semanticsLabel: title,
    builder:
        (dialogContext) => _GuestAccountBody(
          surface: surface,
          title: title,
          message: message,
          dismissLabel: 'Not now',
          onDone: (signedIn) => Navigator.of(dialogContext).pop(signedIn),
        ),
  );
  return signedIn == true && desktopCurrentUserIsPermanent();
}
