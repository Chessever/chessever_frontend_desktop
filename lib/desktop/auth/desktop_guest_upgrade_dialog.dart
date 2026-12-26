import 'package:chessever/desktop/state/direct_screen_preview.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/desktop_nav_icons.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/desktop_pane_navigation.dart';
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
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/sign_in_with_apple_button.dart';
import 'package:chessever/desktop/widgets/sign_in_with_google_button.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/web_analytics.dart';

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
///
/// A visitor sees a feature preview instead of a bare wall: the feature's
/// icon, what it is for, three things a free account gets them, the sign-in
/// buttons and links to public pages, so the pane is never a dead end. The
/// content mounts in place once the visitor signs in.
///
/// [gate] picks the catalog copy. Older callers pass only [action] (the
/// free-text "open your library" form); it is mapped onto the catalog and
/// still names the action above the buttons.
class WebAccountSignInPane extends ConsumerStatefulWidget {
  const WebAccountSignInPane({
    super.key,
    this.action,
    this.gate,
    this.preview,
    required this.child,
  }) : assert(action != null || gate != null);

  final String? action;
  final VisitorGateAction? gate;

  /// The visitor's own page for this pane, in place of the sign-in card.
  final Widget? preview;
  final Widget child;

  VisitorGateAction get resolvedGate =>
      gate ?? VisitorGateAction.fromLegacy(action!);

  @override
  ConsumerState<WebAccountSignInPane> createState() =>
      _WebAccountSignInPaneState();
}

class _WebAccountSignInPaneState extends ConsumerState<WebAccountSignInPane> {
  bool _viewTracked = false;

  void _open(DesktopPane pane) => openDesktopPaneFromContainer(
    ProviderScope.containerOf(context, listen: false),
    pane,
  );

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(webVisitorProvider) ||
        DirectScreenScope.watch(context, ref) != null) {
      _viewTracked = false;
      return widget.child;
    }
    final gate = widget.resolvedGate;
    if (!_viewTracked) {
      _viewTracked = true;
      WebEvent.visitorGateView.track(gate.placement);
    }
    if (widget.preview case final preview?) return preview;
    final action = widget.action;

    return ColoredBox(
      color: context.chessColors.background,
      child: LayoutBuilder(
        builder:
            (context, constraints) => DesktopScrollHost(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 24,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight:
                        constraints.maxHeight.isFinite
                            ? (constraints.maxHeight - 48).clamp(
                              0,
                              double.infinity,
                            )
                            : 0,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: context.chessColors.panel,
                              border: Border.all(
                                color: context.chessColors.divider,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: _GuestAccountBody(
                              surface: gate.surface,
                              title: gate.title,
                              message: gate.value,
                              gate: gate,
                              large: true,
                              actionLine:
                                  action != null ? 'Sign in to $action' : null,
                            ),
                          ),
                          const SizedBox(height: 20),
                          _VisitorExploreRow(onOpen: _open),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
      ),
    );
  }
}

/// Public pages that work without an account, under a visitor preview.
class _VisitorExploreRow extends StatelessWidget {
  const _VisitorExploreRow({required this.onOpen});

  final ValueChanged<DesktopPane> onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          'Meanwhile, explore',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: context.chessColors.hint,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            DesktopToolbarPillButton(
              label: 'Live events',
              icon: DesktopNavIcons.events,
              tooltip: 'Live and upcoming events',
              onPress: () => onOpen(DesktopPane.events),
            ),
            DesktopToolbarPillButton(
              label: 'Collections',
              icon: DesktopNavIcons.collections,
              tooltip: 'Curated game collections',
              onPress: () => onOpen(DesktopPane.collections),
            ),
            DesktopToolbarPillButton(
              label: 'Rankings',
              icon: DesktopNavIcons.rankings,
              tooltip: 'Live player rankings',
              onPress: () => onOpen(DesktopPane.rankings),
            ),
          ],
        ),
      ],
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
    this.gate,
    this.large = false,
    this.actionLine,
  });

  final String surface;
  final String title;
  final String message;
  final String? dismissLabel;
  final bool offerUnsavedExport;
  final ValueChanged<bool>? onDone;

  /// A visitor gate: the catalog icon, bullets and trust line around the
  /// buttons. Null keeps the native guest prompt's plain layout.
  final VisitorGateAction? gate;

  /// The full-pane preview's larger icon and title.
  final bool large;

  /// A short line naming the action, above the sign-in buttons.
  final String? actionLine;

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
    final gate = widget.gate;
    if (gate != null) {
      WebEvent.visitorSignupStart.track(gate.placement);
      // Survives a redirect sign-in, which leaves the page.
      rememberVisitorGateAction(gate);
    }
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
      // Settling here means the page never left (popup sign-in, Back from
      // the provider, failure): the caller already has its answer, so a
      // remembered gate must not replay on a later page load.
      if (gate != null) takePendingVisitorGateAction();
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

  String _busyMessage() => switch ((_busyProvider, DesktopAuthBrowser.inApp)) {
    (DesktopAccountProvider.google, _) when kIsWeb => 'Taking you to Google…',
    (_, _) when kIsWeb => 'Taking you to Apple…',
    (DesktopAccountProvider.google, false) =>
      'Finish signing in with Google in your browser.',
    (DesktopAccountProvider.google, true) =>
      'Finish signing in with Google in the sign-in window.',
    (_, false) => 'Finish signing in with Apple in your browser.',
    (_, true) => 'Finish signing in with Apple.',
  };

  /// The free-account benefits and footer always go together. A visitor
  /// signing in to buy Premium sees only the plan details and controls.
  Widget _buildGate(BuildContext context, VisitorGateAction gate, bool busy) {
    final large = widget.large;
    final showFreeAccountInfo = gate.bullets.isNotEmpty;
    final iconSize = large ? 72.0 : 56.0;
    return Padding(
      padding:
          large
              ? const EdgeInsets.fromLTRB(24, 28, 24, 22)
              : const EdgeInsets.fromLTRB(22, 24, 22, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              key: const ValueKey('visitor-gate-icon'),
              width: iconSize,
              height: iconSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: context.chessColors.accent.withValues(alpha: 0.12),
                border: Border.all(
                  color: context.chessColors.accent.withValues(alpha: 0.35),
                ),
              ),
              child: Icon(
                gate.icon,
                size: iconSize * 0.46,
                color: context.chessColors.accent,
              ),
            ),
          ),
          SizedBox(height: large ? 18 : 14),
          Semantics(
            header: true,
            child: Text(
              widget.title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: large ? 24 : 19,
                fontWeight: FontWeight.w700,
                height: 1.25,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.message,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 14,
              height: 1.45,
            ),
          ),
          if (showFreeAccountInfo) ...[
            const SizedBox(height: 18),
            DecoratedBox(
              key: const ValueKey('visitor-free-account-benefits'),
              decoration: BoxDecoration(
                color: context.chessColors.hover.withValues(alpha: 0.55),
                border: Border.all(color: context.chessColors.divider),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'A free account gets you',
                      style: TextStyle(
                        color: context.chessColors.hint,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    for (final bullet in gate.bullets) ...[
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: EdgeInsets.only(top: 1),
                            child: Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: context.chessColors.accent,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              bullet,
                              style: TextStyle(
                                color: context.chessColors.foreground,
                                fontSize: 13,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 20),
          if (widget.actionLine != null) ...[
            Text(
              widget.actionLine!,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
          ],
          SignInWithGoogleButton(
            height: 44,
            onPressed:
                busy
                    ? null
                    : () => unawaited(_signIn(DesktopAccountProvider.google)),
          ),
          const SizedBox(height: 8),
          SignInWithAppleButton(
            // Never smaller than the Google button above it (Apple HIG).
            height: 44,
            onPressed:
                busy
                    ? null
                    : () => unawaited(_signIn(DesktopAccountProvider.apple)),
          ),
          if (busy) ...[
            const SizedBox(height: 12),
            Text(
              _busyMessage(),
              textAlign: TextAlign.center,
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
              textAlign: TextAlign.center,
              style: TextStyle(color: context.chessColors.error, fontSize: 12),
            ),
          ],
          if (widget.dismissLabel != null) ...[
            const SizedBox(height: 8),
            DesktopDialogButton(
              label: widget.dismissLabel!,
              tone: DesktopDialogButtonTone.ghost,
              fillWidth: true,
              // Dismissing mid sign-in matches Esc and the barrier.
              onPress: () => _complete(false),
            ),
          ],
          if (showFreeAccountInfo) ...[
            const SizedBox(height: 10),
            Text(
              kVisitorGateTrustLine,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.chessColors.hint, fontSize: 11.5),
            ),
          ],
        ],
      ),
    );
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
    final gate = widget.gate;
    if (gate != null) return _buildGate(context, gate, busy);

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
              _busyMessage(),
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
///
/// In the browser (and whenever [gate] is given) this is the visitor sheet,
/// with [title] and [message] over the catalog copy of [gate], else of the
/// catalog entry for [surface]. The native guest prompt keeps its look.
Future<bool> showDesktopAccountSignIn(
  BuildContext context, {
  required String surface,
  required String title,
  required String message,
  VisitorGateAction? gate,
}) async {
  if (desktopCurrentUserIsPermanent()) return true;
  if (gate != null || kIsWeb) {
    return showVisitorGateSheet(
      context,
      gate ??
          VisitorGateAction.fromSurface(surface) ??
          VisitorGateAction.generic,
      title: title,
      message: message,
      surface: surface,
    );
  }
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

/// The one visitor sign-in sheet for [action]: a bottom sheet at phone width,
/// a centered dialog otherwise. Prefer `requestVisitorGate`, which also skips
/// signed-in readers and repeated taps.
///
/// Reports `visitor_gate_view` when shown and `visitor_gate_dismiss` when it
/// closes without an account. Resolves `true` only when the window acts for
/// a permanent account; the sheet closes itself when that happens elsewhere
/// (the sign-in popup).
Future<bool> showVisitorGateSheet(
  BuildContext context,
  VisitorGateAction action, {
  String? title,
  String? message,
  String? surface,
}) async {
  if (desktopCurrentUserIsPermanent()) return true;
  WebEvent.visitorGateView.track(action.placement);
  final heading = title ?? action.title;
  Widget body(BuildContext routeContext) => _GuestAccountBody(
    surface: surface ?? action.surface,
    title: heading,
    message: message ?? action.value,
    gate: action,
    dismissLabel: 'Not now',
    onDone: (signedIn) => Navigator.of(routeContext).pop(signedIn),
  );

  final bool? signedIn;
  if (isCompactWebViewport(MediaQuery.sizeOf(context))) {
    signedIn = await showDesktopBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      mainAxisMaxRatio: 0.92,
      barrierLabel: heading,
      builder:
          (sheetContext) => FTheme(
            data: sheetContext.chessColors.forui,
            child: _VisitorGateSheetFrame(child: body(sheetContext)),
          ),
    );
  } else {
    signedIn = await _showGuestAccountDialog<bool>(
      context,
      maxWidth: 460,
      semanticsLabel: heading,
      builder: body,
    );
  }
  final ok = signedIn == true && desktopCurrentUserIsPermanent();
  if (!ok) WebEvent.visitorGateDismiss.track(action.placement);
  return ok;
}

/// The phone bottom sheet's surface: rounded top, a grab handle, safe-area
/// padding at the bottom and a scrolling body on short screens.
class _VisitorGateSheetFrame extends StatelessWidget {
  const _VisitorGateSheetFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      child: DecoratedBox(
        key: const ValueKey('visitor-gate-sheet'),
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          border: Border(top: BorderSide(color: context.chessColors.divider)),
        ),
        child: SafeArea(
          top: false,
          child: DesktopScrollHost(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 8),
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: context.chessColors.secondary.withValues(
                          alpha: 0.4,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
