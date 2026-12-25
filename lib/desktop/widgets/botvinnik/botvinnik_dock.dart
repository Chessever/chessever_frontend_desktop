import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/widgets/scroll_edge_arrows.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/chat/chat_api.dart';
import 'package:chessever/chat/chat_references.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/editorial/editorial_links.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_mark.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_sign_in.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_ai_consent_dialog.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_report_dialog.dart';
import 'package:chessever/desktop/state/botvinnik_chat.dart';
import 'package:chessever/desktop/state/botvinnik_dock.dart';
import 'package:chessever/desktop/state/botvinnik_reference_router.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/desktop/widgets/stepped_blink.dart';
import 'package:chessever/desktop/widgets/tournament_category_switcher.dart'
    show tournamentCategoryLabel;
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import '../motion_translate.dart';

const _tabular = [FontFeature.tabularFigures()];

/// The one text gutter every dock row shares, so the allowance line, body,
/// error line and composer start and end on the same edges.
const double _kDockGutter = 20;

/// Quiet 11-12px captions (disclaimer, keyboard hint, reset time). About 6:1
/// on the dock surface, still a step below [kWhiteColor70] body copy.
Color _captionColor(BuildContext context) =>
    context.chessColors.isLight
        ? context.chessColors.hint
        : kWhiteColor.withValues(alpha: 0.55);

final botvinnikDockVisibleProvider = Provider<bool>(
  (ref) =>
      ChatApi.buildEnabled &&
      ref.watch(botvinnikDockProvider.select((dock) => dock.open)) &&
      (ref.watch(botvinnikEnabledProvider).valueOrNull ?? true),
);

/// Mounts the Botvinnik chat drawer as a floating right-side overlay (or full
/// screen on [compact] phone layouts). Renders nothing while the drawer is
/// closed, Botvinnik is switched off in Settings, or the build has the chatbot
/// disabled.
class BotvinnikDockHost extends ConsumerWidget {
  const BotvinnikDockHost({
    super.key,
    this.visible = true,
    this.compact = false,
  });

  /// False while the board focus mode hides the rest of the shell chrome.
  final bool visible;
  final bool compact;

  static const Key scrimKey = ValueKey('botvinnik-floating-scrim');
  static const Key drawerKey = ValueKey('botvinnik-floating-drawer');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!visible || !ref.watch(botvinnikDockVisibleProvider)) {
      return const SizedBox.shrink();
    }
    if (compact) {
      return const SizedBox.expand(child: BotvinnikDock(compact: true));
    }
    // The width is the user's drag-resized split, clamped by the notifier and
    // bounded to the available viewport width so the drawer never overflows.
    final requestedWidth = ref.watch(
      botvinnikDockProvider.select((dock) => dock.width),
    );
    return SizedBox.expand(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth = constraints.maxWidth;
          final width =
              maxWidth.isFinite
                  ? math.min(requestedWidth, maxWidth)
                  : requestedWidth;
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: GestureDetector(
                  key: scrimKey,
                  behavior: HitTestBehavior.opaque,
                  onTap: () => ref.read(botvinnikDockProvider.notifier).close(),
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.22),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: width,
                child: DecoratedBox(
                  key: drawerKey,
                  decoration: BoxDecoration(
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 28,
                        offset: const Offset(-6, 0),
                      ),
                    ],
                  ),
                  child: const BotvinnikDock(),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class BotvinnikDock extends ConsumerStatefulWidget {
  const BotvinnikDock({super.key, this.compact = false});

  final bool compact;

  @override
  ConsumerState<BotvinnikDock> createState() => _BotvinnikDockState();
}

class _BotvinnikDockState extends ConsumerState<BotvinnikDock> {
  late final FocusNode _composerFocus = FocusNode(
    debugLabel: 'botvinnik-composer',
    onKeyEvent: _handleComposerKey,
  );

  @override
  void initState() {
    super.initState();
    unawaited(
      Future<void>.microtask(() {
        if (!mounted) return;
        unawaited(
          ref.read(botvinnikChatControllerProvider.notifier).ensureLoaded(),
        );
        if (!widget.compact) _composerFocus.requestFocus();
      }),
    );
  }

  @override
  void dispose() {
    _composerFocus.dispose();
    super.dispose();
  }

  /// Enter sends; Shift+Enter falls through so the field inserts a newline.
  /// An active IME composition keeps Enter for itself.
  KeyEventResult _handleComposerKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.enter &&
        key != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    final chat = ref.read(botvinnikChatControllerProvider.notifier);
    if (chat.draft.value.composing.isValid) return KeyEventResult.ignored;
    unawaited(_send());
    return KeyEventResult.handled;
  }

  Future<void> _send() =>
      _handleResult(ref.read(botvinnikChatControllerProvider.notifier).send());

  Future<void> _sendSuggestion(String prompt) => _handleResult(
    ref.read(botvinnikChatControllerProvider.notifier).sendSuggestion(prompt),
  );

  bool _consentDialogOpen = false;

  Future<void> _handleResult(Future<BotvinnikSendResult> pending) async {
    final result = await pending;
    if (!mounted) return;
    if (result == BotvinnikSendResult.signInRequired) {
      await _signIn();
    } else if (result == BotvinnikSendResult.consentRequired) {
      if (_consentDialogOpen) return;
      _consentDialogOpen = true;
      try {
        final allowed = await showBotvinnikAiConsent(context);
        if (mounted && allowed) await _send();
      } finally {
        _consentDialogOpen = false;
      }
    } else if (result == BotvinnikSendResult.reconciled) {
      showDesktopToast(context, 'That question already reached Botvinnik.');
    }
  }

  Future<void> _signIn() async {
    final signedIn = await showBotvinnikSignIn(context);
    if (!mounted) return;
    if (signedIn) {
      final chat = ref.read(botvinnikChatControllerProvider.notifier);
      final state = ref.read(botvinnikChatControllerProvider);
      if (!state.loaded && !state.loading) unawaited(chat.load());
      unawaited(ref.read(botvinnikQuotaProvider.notifier).refresh());
    }
    _composerFocus.requestFocus();
  }

  Future<void> _openPlans() async {
    final purchased = await showDesktopPremiumPaywall(
      context,
      decision: const DesktopAccessDecision(
        DesktopAccess.premiumRequired,
        DesktopAccessReason.premiumBotvinnikAllowance,
      ),
      surface: 'botvinnik',
    );
    if (!mounted) return;
    if (purchased) {
      unawaited(ref.read(botvinnikQuotaProvider.notifier).refresh());
    }
    _composerFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(botvinnikDockProvider.select((dock) => dock.focusRequest), (
      _,
      _,
    ) {
      if (!widget.compact) _composerFocus.requestFocus();
    });
    final chat = ref.watch(botvinnikChatControllerProvider);
    final controller = ref.read(botvinnikChatControllerProvider.notifier);
    // Select only what the body reads. Watching the whole dock state rebuilt
    // the header, composer and every visible message on each resize-drag
    // delta, because the width lives in the same state.
    final showingHistoryPref = ref.watch(
      botvinnikDockProvider.select((dock) => dock.showingHistory),
    );
    final user = ref.watch(currentUserProvider);
    final quota = ref.watch(botvinnikQuotaProvider);
    final signedIn =
        user != null && !user.isAnonymous && controller.hasPermanentSession;
    final access = chatComposerAccess(
      isSignedIn: signedIn,
      quota: quota.valueOrNull,
    );
    final showingHistory = showingHistoryPref && signedIn;
    final ValueChanged<String>? onSuggestion =
        switch (botvinnikSuggestionAction(access)) {
          BotvinnikSuggestionAction.send => _sendSuggestion,
          BotvinnikSuggestionAction.openPlans => (_) => unawaited(_openPlans()),
          BotvinnikSuggestionAction.disabled => null,
        };

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape):
            () => ref.read(botvinnikDockProvider.notifier).close(),
      },
      child: FocusTraversalGroup(
        child: DecoratedBox(
          decoration: BoxDecoration(color: context.chessColors.panel),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!widget.compact) const _DockResizeEdge(),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _DockHeader(
                      conversationTitle:
                          chat.selected == null || chat.selected!.isDraft
                              ? null
                              : chat.selected!.title,
                      signedIn: signedIn,
                      showingHistory: showingHistory,
                      sending: chat.sending,
                    ),
                    if (signedIn) _AllowanceLine(quota: quota),
                    Divider(height: 1, color: context.chessColors.divider),
                    Expanded(
                      child:
                          showingHistory
                              ? _HistoryList(
                                conversations: chat.conversations,
                                selectedId: chat.selected?.id,
                                loading: chat.loading,
                              )
                              : _ConversationBody(
                                state: chat,
                                signedIn: signedIn,
                                onSuggestion: onSuggestion,
                              ),
                    ),
                    if (chat.error != null)
                      _ErrorLine(
                        message: chat.error!,
                        onDismiss: controller.dismissError,
                      ),
                    _Composer(
                      compact: widget.compact,
                      controller: controller.draft,
                      focusNode: _composerFocus,
                      access: access,
                      quota: quota.valueOrNull,
                      sending: chat.sending,
                      screenContext: chat.screenContext,
                      onSend: _send,
                      onSignIn: _signIn,
                      onOpenPlans: _openPlans,
                      onClearContext: () => controller.setScreenContext(null),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The dock's left edge: a 1px seam that doubles as the resize handle.
class _DockResizeEdge extends ConsumerStatefulWidget {
  const _DockResizeEdge();

  @override
  ConsumerState<_DockResizeEdge> createState() => _DockResizeEdgeState();
}

class _DockResizeEdgeState extends ConsumerState<_DockResizeEdge> {
  bool _active = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      onEnter: (_) => setState(() => _active = true),
      onExit: (_) => setState(() => _active = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap:
            () => ref
                .read(botvinnikDockProvider.notifier)
                .setWidth(kBotvinnikDockDefaultWidth),
        onHorizontalDragUpdate: (details) {
          final notifier = ref.read(botvinnikDockProvider.notifier);
          notifier.setWidth(
            ref.read(botvinnikDockProvider).width - details.delta.dx,
          );
        },
        child: SizedBox(
          width: 6,
          child: Align(
            alignment: Alignment.centerLeft,
            // Lights on the shared hover spring instead of snapping.
            child: SingleMotionBuilder(
              value: _active ? 1.0 : 0.0,
              motion: DesktopMotion.hover,
              builder:
                  (context, h, child) => ColoredBox(
                    color:
                        Color.lerp(
                          context.chessColors.divider,
                          context.chessColors.foreground.withValues(
                            alpha: 0.22,
                          ),
                          h.clamp(0.0, 1.0),
                        )!,
                    child: child,
                  ),
              child: const SizedBox(width: 1, height: double.infinity),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockHeader extends ConsumerWidget {
  const _DockHeader({
    required this.conversationTitle,
    required this.signedIn,
    required this.showingHistory,
    required this.sending,
  });

  final String? conversationTitle;
  final bool signedIn;
  final bool showingHistory;
  final bool sending;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dock = ref.read(botvinnikDockProvider.notifier);
    final chat = ref.read(botvinnikChatControllerProvider.notifier);
    return Padding(
      // Left 14 + the mark's ~6px transparent margin puts its ink on the
      // gutter; right 9 + the 40px icon box's inset does the same.
      padding: EdgeInsets.fromLTRB(14, 8, _kDockGutter - 11, signedIn ? 0 : 6),
      child: Row(
        children: [
          const BotvinnikMark(size: 30),
          // The asset carries ~6px of transparent margin at this size, so a
          // small gap gives an optical ~10px between the mark and the title.
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Botvinnik',
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  showingHistory
                      ? 'Your chats'
                      : conversationTitle ?? 'New chat',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          _DockIconButton(
            icon: Icons.history_rounded,
            tooltip: signedIn ? 'Your chats' : 'Sign in to see your chats',
            selected: showingHistory,
            onPress:
                signedIn && !sending
                    ? () => dock.showHistory(!showingHistory)
                    : null,
          ),
          _DockIconButton(
            icon: Icons.add_comment_outlined,
            tooltip: 'New chat',
            onPress:
                sending
                    ? null
                    : () {
                      chat.startNewConversation();
                      dock.showHistory(false);
                      dock.requestComposerFocus();
                    },
          ),
          _DockIconButton(
            icon: Icons.close_rounded,
            tooltip: 'Close Botvinnik (Esc)',
            onPress: dock.close,
          ),
        ],
      ),
    );
  }
}

/// The account's daily allowance as the API reports it. Every figure here is
/// read from [ChatQuotaStatus]; nothing is assumed.
class _AllowanceLine extends ConsumerWidget {
  const _AllowanceLine({required this.quota});

  final AsyncValue<ChatQuotaStatus?> quota;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final base = TextStyle(
      color: context.chessColors.secondary,
      fontSize: 12,
      height: 1.3,
      fontFeatures: _tabular,
    );
    final value = quota.valueOrNull;
    Widget line;
    if (quota.hasError && value == null) {
      line = Row(
        children: [
          Expanded(
            child: Text(
              "Couldn't load today's allowance.",
              style: base,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // Pull the 8px label inset back so "Retry" ends on the gutter.
          Transform.translate(
            offset: const Offset(8, 0),
            child: _DockTextButton(
              label: 'Retry',
              onPress:
                  () => ref.read(botvinnikQuotaProvider.notifier).refresh(),
            ),
          ),
        ],
      );
    } else if (value == null) {
      line = Text(' ', style: base);
    } else {
      line = Row(
        children: [
          Expanded(
            child: Text.rich(
              botvinnikAllowanceSpan(
                value,
                foreground: context.chessColors.foreground,
              ),
              style: base,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (value.resetsAt != null && value.limit > 0) ...[
            const SizedBox(width: 12),
            Text(
              botvinnikResetLabel(value.resetsAt!, DateTime.now()),
              style: base.copyWith(color: _captionColor(context)),
            ),
          ],
        ],
      );
    }
    // Loading, figures and the error with its 40px Retry target all share
    // one fixed row, so nothing below moves when the allowance settles.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _kDockGutter),
      child: SizedBox(
        height: 40,
        child: Align(alignment: Alignment.centerLeft, child: line),
      ),
    );
  }
}

/// Allowance status for the header. Numbers come from [quota]. The header
/// only states where the allowance stands; the limit, the reopen time and
/// the offer live in the composer notice, so no sentence appears twice.
@visibleForTesting
TextSpan botvinnikAllowanceSpan(
  ChatQuotaStatus quota, {
  Color foreground = kWhiteColor,
}) {
  final strong = TextStyle(color: foreground, fontWeight: FontWeight.w600);
  final access = chatComposerAccess(isSignedIn: true, quota: quota);
  final number = NumberFormat.decimalPattern();
  switch (access) {
    case ChatComposerAccess.upgradeRequired:
      return const TextSpan(text: 'Botvinnik messages are not in your plan');
    case ChatComposerAccess.exhausted:
      // Short enough to sit beside the reset time in a 340px dock.
      return TextSpan(
        children: [
          TextSpan(text: 'No', style: strong),
          TextSpan(
            text:
                quota.isPremium
                    ? ' Premium messages left today'
                    : ' messages left today',
          ),
        ],
      );
    case ChatComposerAccess.enabled:
    case ChatComposerAccess.signedOut:
      return TextSpan(
        children: [
          TextSpan(text: quota.isPremium ? 'Premium: ' : ''),
          TextSpan(text: number.format(quota.remaining), style: strong),
          TextSpan(
            text: ' of ${number.format(quota.limit)} messages left today',
          ),
        ],
      );
  }
}

enum _ResetDay { today, tomorrow, later }

_ResetDay _resetDay(DateTime local, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  if (day == today) return _ResetDay.today;
  if (day.difference(today).inDays == 1) return _ResetDay.tomorrow;
  return _ResetDay.later;
}

@visibleForTesting
String botvinnikResetLabel(DateTime resetsAt, DateTime now) {
  final local = resetsAt.toLocal();
  final time = DateFormat.Hm().format(local);
  return switch (_resetDay(local, now)) {
    _ResetDay.today => 'Resets $time',
    _ResetDay.tomorrow => 'Resets tomorrow $time',
    _ResetDay.later => 'Resets ${DateFormat.MMMd().format(local)}',
  };
}

/// The exhausted notice's second sentence. No-break spaces hold the time to
/// its preposition, so a wrap never leaves "05:54." alone on a line.
@visibleForTesting
String botvinnikSendingOpensAgain(DateTime resetsAt, DateTime now) {
  const glue = '\u00A0';
  final local = resetsAt.toLocal();
  final time = DateFormat.Hm().format(local);
  final when = switch (_resetDay(local, now)) {
    _ResetDay.today => 'at$glue$time',
    _ResetDay.tomorrow => 'tomorrow at$glue$time',
    _ResetDay.later =>
      'on$glue${DateFormat.MMMd().format(local).replaceAll(' ', glue)}',
  };
  return 'Sending opens again $when.';
}

class _ConversationBody extends StatelessWidget {
  const _ConversationBody({
    required this.state,
    required this.signedIn,
    required this.onSuggestion,
  });

  final BotvinnikChatState state;
  final bool signedIn;

  /// Null while the account cannot send (an exhausted allowance).
  final ValueChanged<String>? onSuggestion;

  @override
  Widget build(BuildContext context) {
    if (signedIn && state.loading && state.messages.isEmpty) {
      return Center(
        child: SizedBox.square(
          dimension: 18,
          child: DesktopSpinner(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
          ),
        ),
      );
    }
    if (state.messages.isEmpty) {
      return _EmptyConversation(
        screenContext: state.screenContext,
        onSuggestion: state.sending ? null : onSuggestion,
      );
    }
    return _MessageList(state: state);
  }
}

class _EmptyConversation extends StatelessWidget {
  const _EmptyConversation({
    required this.screenContext,
    required this.onSuggestion,
  });

  final ChatScreenContext? screenContext;
  final ValueChanged<String>? onSuggestion;

  @override
  Widget build(BuildContext context) {
    final subject = botvinnikContextSubject(screenContext);
    final suggestions = chatSuggestionsForScreen(screenContext?.screen);
    // On a short screen the page runs under the composer: it fades out at
    // that edge, so the last line reads as more below rather than as cut by
    // the Premium notice.
    return ScrollEdgeArrows(
      background: context.chessColors.panel,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              subject == null ? 'Ask about live chess' : 'Ask about $subject',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 20,
                fontWeight: FontWeight.w600,
                height: 1.25,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Events, rounds, games and standings. Ask in any language.',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 22),
            for (final suggestion in suggestions) ...[
              _SuggestionRow(
                suggestion: suggestion,
                onPress:
                    onSuggestion == null
                        ? null
                        : () => onSuggestion!(suggestion.prompt),
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 14),
            Text(
              'Botvinnik can make mistakes. Check important results.',
              style: TextStyle(color: _captionColor(context), fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

/// Human name of what a launch was about, if the context carries one.
///
/// A tournament launch names the event, then the selected category when it
/// adds something ("Norway Chess 2026, Women"). A bare tour name ("Open") or
/// a full "Event | Open" string is never the subject on its own.
@visibleForTesting
String? botvinnikContextSubject(ChatScreenContext? context) {
  if (context == null) return null;
  String? clean(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  if (context.screen == 'tournament') {
    final event = clean(context.eventName);
    final tour = clean(context.tournamentName);
    final category = tour == null ? null : tournamentCategoryLabel(tour);
    if (event == null) return category;
    if (category == null || category == event) return event;
    return '$event, $category';
  }

  return clean(context.gameLabel) ??
      clean(context.playerName) ??
      clean(context.tournamentName) ??
      clean(context.eventName);
}

/// What a suggestion row does for each gate. A row never promises a send the
/// account cannot make, and a blocked click never overwrites the draft.
enum BotvinnikSuggestionAction {
  /// Put the prompt in the composer and send it (sign-in keeps it as a draft).
  send,

  /// The plan has no Botvinnik messages: show the plans, leave the draft.
  openPlans,

  /// The allowance is used up: the rows render muted and do nothing.
  disabled,
}

@visibleForTesting
BotvinnikSuggestionAction botvinnikSuggestionAction(ChatComposerAccess access) {
  switch (access) {
    case ChatComposerAccess.enabled:
    case ChatComposerAccess.signedOut:
      return BotvinnikSuggestionAction.send;
    case ChatComposerAccess.upgradeRequired:
      return BotvinnikSuggestionAction.openPlans;
    case ChatComposerAccess.exhausted:
      return BotvinnikSuggestionAction.disabled;
  }
}

class _SuggestionRow extends StatefulWidget {
  const _SuggestionRow({required this.suggestion, required this.onPress});

  final ChatSuggestion suggestion;
  final VoidCallback? onPress;

  @override
  State<_SuggestionRow> createState() => _SuggestionRowState();
}

class _SuggestionRowState extends State<_SuggestionRow>
    with DeferredPointerStateMixin<_SuggestionRow> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPress != null;
    final hovered = enabled && _hovered;
    return CursorAware(
      mode: enabled ? CursorMode.hover : CursorMode.pointer,
      child: MouseRegion(
        onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
        onExit:
            (_) => setStateAfterPointerEvent(() {
              _hovered = false;
              _pressed = false;
            }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPress,
          onTapDown: (_) => setStateAfterPointerEvent(() => _pressed = true),
          onTapUp: (_) => setStateAfterPointerEvent(() => _pressed = false),
          onTapCancel: () => setStateAfterPointerEvent(() => _pressed = false),
          child: Semantics(
            button: true,
            enabled: enabled,
            label: widget.suggestion.label,
            // Fill and arrow colour ride one hover spring, the same one the
            // arrow's nudge uses, so the row lights as the arrow lifts.
            child: SingleMotionBuilder(
              value: hovered ? 1.0 : 0.0,
              motion: DesktopMotion.hover,
              builder: (context, h, _) {
                final t = h.clamp(0.0, 1.0);
                return Container(
                  padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
                  decoration: BoxDecoration(
                    color: Color.lerp(
                      context.chessColors.hover.withValues(alpha: 0),
                      context.chessColors.hover,
                      t,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: context.chessColors.divider),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.suggestion.label,
                              style: TextStyle(
                                color:
                                    enabled
                                        ? context.chessColors.foreground
                                        : context.chessColors.muted,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              widget.suggestion.prompt,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                // A muted row dims as one unit, so the prompt
                                // never outshines its own label.
                                color:
                                    enabled
                                        ? context.chessColors.secondary
                                        : context.chessColors.muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      SingleMotionBuilder(
                        value: _pressed ? 0.0 : (hovered ? 2.5 : 0.0),
                        motion:
                            _pressed ? DesktopMotion.tap : DesktopMotion.hover,
                        builder:
                            (context, shift, child) => MotionTranslate(
                              offset: Offset(shift, -shift),
                              child: child,
                            ),
                        child: Icon(
                          Icons.north_east_rounded,
                          size: 15,
                          color: Color.lerp(
                            context.chessColors.muted,
                            context.chessColors.foreground,
                            t,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _MessageList extends ConsumerStatefulWidget {
  const _MessageList({required this.state});

  final BotvinnikChatState state;

  @override
  ConsumerState<_MessageList> createState() => _MessageListState();
}

class _MessageListState extends ConsumerState<_MessageList> {
  final ScrollController _scroll = DesktopScrollController();

  /// True while the reader sits at the bottom. Streaming only follows the
  /// answer in that case; a reader who scrolled up stays where they are.
  bool _following = true;
  bool _showJump = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _jumpToEnd();
  }

  @override
  void didUpdateWidget(covariant _MessageList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.state;
    final next = widget.state;
    final conversationChanged = previous.selected?.id != next.selected?.id;
    final grew = next.messages.length > previous.messages.length;
    if (conversationChanged || (grew && next.sending)) _following = true;
    final contentChanged =
        grew ||
        conversationChanged ||
        (next.messages.isNotEmpty &&
            previous.messages.isNotEmpty &&
            next.messages.last.content != previous.messages.last.content);
    if (_following && contentChanged) _jumpToEnd();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final atEnd = position.maxScrollExtent - position.pixels <= 32;
    if (atEnd != _following || atEnd == _showJump) {
      setState(() {
        _following = atEnd;
        _showJump = !atEnd;
      });
    }
  }

  void _jumpToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final router = ref.watch(botvinnikReferenceRouterProvider);
    final messages = state.messages;
    return Stack(
      children: [
        Positioned.fill(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            itemCount: messages.length,
            itemBuilder: (context, index) {
              final message = messages[index];
              final streaming = state.sending && index == messages.length - 1;
              return Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child:
                    message.role == 'user'
                        ? _UserMessage(message: message)
                        : _AssistantMessage(
                          message: message,
                          // Selection changes before history finishes loading.
                          // Old messages must not acquire the new chat's IDs.
                          conversationId:
                              state.loading ? null : state.selected?.id,
                          streaming: streaming,
                          feedbackPending: state.feedbackPending.contains(
                            message.id,
                          ),
                          router: router,
                        ),
              );
            },
          ),
        ),
        if (_showJump)
          Positioned(
            right: _kDockGutter,
            bottom: 12,
            // The pill floats over scrolling answer text, so it sits on an
            // opaque dock-surface backing instead of the toolbar's clear fill.
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.chessColors.panel,
                borderRadius: BorderRadius.circular(8),
              ),
              child: DesktopToolbarPillButton(
                label: 'Latest',
                icon: Icons.arrow_downward_rounded,
                height: 40,
                onPress: () {
                  setState(() {
                    _following = true;
                    _showJump = false;
                  });
                  _jumpToEnd();
                },
              ),
            ),
          ),
      ],
    );
  }
}

class _UserMessage extends StatelessWidget {
  const _UserMessage({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 40),
      child: Align(
        alignment: Alignment.centerRight,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.chessColors.hover,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            child: SelectionArea(
              child: Text(
                message.content,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AssistantMessage extends ConsumerWidget {
  const _AssistantMessage({
    required this.message,
    required this.conversationId,
    required this.streaming,
    required this.feedbackPending,
    required this.router,
  });

  final ChatMessage message;
  final String? conversationId;
  final bool streaming;
  final bool feedbackPending;
  final BotvinnikReferenceRouter router;

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: message.content));
    if (context.mounted) showDesktopToast(context, 'Message copied');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chat = ref.read(botvinnikChatControllerProvider.notifier);
    final user = ref.watch(currentUserProvider);
    final reportConversationId = conversationId;
    final openable = [
      for (final reference in message.references)
        if (router.canOpen(reference)) reference,
    ];
    final markdown =
        integrateChatReferences(
          normalizeChatMarkdown(message.content),
          openable,
        ).markdown;
    final persisted = message.id.isNotEmpty && !message.id.startsWith('local-');
    final waiting = message.content.isEmpty && streaming;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Botvinnik',
          style: TextStyle(
            color: context.chessColors.secondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        if (waiting)
          Row(
            children: [
              Text(
                'Thinking',
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 13.5,
                ),
              ),
              SizedBox(width: 6),
              _StreamingCaret(),
            ],
          )
        else
          SelectionArea(
            child: MarkdownBody(
              data: markdown,
              softLineBreak: true,
              styleSheet: _markdownStyle(context),
              onTapLink: (text, href, title) {
                final reference = chatReferenceForHref(href, openable);
                if (reference != null) {
                  unawaited(router.open(ref, reference));
                  return;
                }
                final uri = safeChatSourceUri(href);
                if (uri == null) return;
                if (!kIsWeb && isMacAppStore && isBlockedInStoreEdition(uri)) {
                  unawaited(
                    ref.read(desktopEditorialLinkOpenerProvider)(context, uri),
                  );
                  return;
                }
                unawaited(launchDesktopWebUrl(uri));
              },
            ),
          ),
        if (!streaming && message.content.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                Transform.translate(
                  // Pull the first 40px hit area back so its glyph sits on
                  // the text's left edge.
                  offset: const Offset(-12, 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _DockIconButton(
                        icon: Icons.content_copy_rounded,
                        iconSize: 15,
                        tooltip: 'Copy message',
                        onPress: () => _copy(context),
                      ),
                      if (persisted) ...[
                        _DockIconButton(
                          icon:
                              message.feedback == 'like'
                                  ? Icons.thumb_up_alt_rounded
                                  : Icons.thumb_up_alt_outlined,
                          iconSize: 15,
                          tooltip: 'Helpful',
                          selected: message.feedback == 'like',
                          onPress:
                              feedbackPending
                                  ? null
                                  : () => chat.setFeedback(message, 'like'),
                        ),
                        _DockIconButton(
                          icon:
                              message.feedback == 'dislike'
                                  ? Icons.thumb_down_alt_rounded
                                  : Icons.thumb_down_alt_outlined,
                          iconSize: 15,
                          tooltip: 'Not helpful',
                          selected: message.feedback == 'dislike',
                          onPress:
                              feedbackPending
                                  ? null
                                  : () => chat.setFeedback(message, 'dislike'),
                        ),
                        if (message.role == 'assistant' &&
                            user != null &&
                            !user.isAnonymous &&
                            reportConversationId != null &&
                            reportConversationId.isNotEmpty &&
                            !reportConversationId.startsWith('local-'))
                          BotvinnikReportAction(
                            key: ValueKey(
                              'report-${user.id}-$reportConversationId-${message.id}',
                            ),
                            accountId: user.id,
                            conversationId: reportConversationId,
                            messageId: message.id,
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

MarkdownStyleSheet _markdownStyle(BuildContext context) {
  final body = TextStyle(
    color: context.chessColors.foreground,
    fontSize: 13.5,
    height: 1.5,
  );
  return MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
    p: body,
    a: TextStyle(
      color: context.chessColors.accent,
      fontWeight: FontWeight.w500,
    ),
    strong: TextStyle(
      color: context.chessColors.foreground,
      fontWeight: FontWeight.w600,
    ),
    em: TextStyle(
      color: context.chessColors.foreground,
      fontStyle: FontStyle.italic,
    ),
    h1: body.copyWith(fontSize: 17, fontWeight: FontWeight.w600, height: 1.3),
    h2: body.copyWith(fontSize: 15.5, fontWeight: FontWeight.w600, height: 1.3),
    h3: body.copyWith(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3),
    listBullet: body.copyWith(color: context.chessColors.secondary),
    tableHead: body.copyWith(fontWeight: FontWeight.w600, fontSize: 12.5),
    tableBody: body.copyWith(fontSize: 12.5, fontFeatures: _tabular),
    tableHeadAlign: TextAlign.left,
    tableColumnWidth: const _ContentShareColumnWidth(),
    tableBorder: TableBorder.all(color: context.chessColors.divider),
    tableCellsPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    code: TextStyle(
      color: context.chessColors.foreground,
      fontSize: 12.5,
      backgroundColor: context.chessColors.hover,
    ),
    codeblockDecoration: BoxDecoration(
      color: context.chessColors.background,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: context.chessColors.divider),
    ),
    blockquoteDecoration: BoxDecoration(
      color: context.chessColors.hover,
      borderRadius: BorderRadius.circular(8),
    ),
    horizontalRuleDecoration: BoxDecoration(
      border: Border(top: BorderSide(color: context.chessColors.divider)),
    ),
    blockSpacing: 10,
  );
}

/// A table column that starts at its content width and shares spare width in
/// proportion to that content, so "Magnus Carlsen" keeps its line while "5.5"
/// stays narrow. When the table is too wide, columns shrink in the same
/// proportion down to their longest word. Unlike [IntrinsicColumnWidth] it
/// keeps the table inside the dock instead of scrolling it sideways.
class _ContentShareColumnWidth extends TableColumnWidth {
  const _ContentShareColumnWidth();

  static const _content = IntrinsicColumnWidth();

  @override
  double minIntrinsicWidth(Iterable<RenderBox> cells, double containerWidth) =>
      _content.minIntrinsicWidth(cells, containerWidth);

  @override
  double maxIntrinsicWidth(Iterable<RenderBox> cells, double containerWidth) =>
      _content.maxIntrinsicWidth(cells, containerWidth);

  @override
  double? flex(Iterable<RenderBox> cells) {
    final width = _content.maxIntrinsicWidth(cells, double.infinity);
    return width > 1 ? width : 1;
  }
}

/// The pulse beside "Thinking" before the first words arrive. Once text
/// streams, the send button's spinner carries progress, so no caret trails
/// the answer. The answer itself never waits on an animation.
///
/// Stepped every 900 ms rather than ticked: a slow reply no longer asks for a
/// frame at the display's refresh rate while it waits.
class _StreamingCaret extends StatelessWidget {
  const _StreamingCaret();

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return SteppedBlink(
      interval: const Duration(milliseconds: 900),
      enabled: !reduceMotion,
      child: SizedBox(
        width: 7,
        height: 15,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.chessColors.accent,
            borderRadius: BorderRadius.all(Radius.circular(1.5)),
          ),
        ),
      ),
    );
  }
}

class _HistoryList extends ConsumerWidget {
  const _HistoryList({
    required this.conversations,
    required this.selectedId,
    required this.loading,
  });

  final List<ChatConversation> conversations;
  final String? selectedId;
  final bool loading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (conversations.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        child: Text(
          loading ? 'Loading your chats' : 'No chats yet.',
          style: TextStyle(color: context.chessColors.secondary, fontSize: 13),
        ),
      );
    }
    final chat = ref.read(botvinnikChatControllerProvider.notifier);
    final dock = ref.read(botvinnikDockProvider.notifier);
    return DesktopScrollHost(
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        itemCount: conversations.length,
        itemBuilder: (context, index) {
          final conversation = conversations[index];
          return _ConversationRow(
            conversation: conversation,
            selected: conversation.id == selectedId,
            onOpen: () {
              dock.showHistory(false);
              unawaited(chat.select(conversation));
            },
            onDelete: () => unawaited(_confirmAndDelete(context, conversation)),
          );
        },
      ),
    );
  }

  Future<void> _confirmAndDelete(
    BuildContext context,
    ChatConversation conversation,
  ) async {
    final chat = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(botvinnikChatControllerProvider.notifier);
    if (!conversation.isDraft &&
        !await showBotvinnikDeleteChatConfirmation(context, conversation)) {
      return;
    }
    await chat.delete(conversation);
  }
}

/// Deleting a chat removes it from the account for good, so the dock asks
/// first, like every other permanent delete on desktop. Esc, the close
/// button and the barrier all cancel. Returns true only on Delete.
Future<bool> showBotvinnikDeleteChatConfirmation(
  BuildContext context,
  ChatConversation conversation,
) async {
  final confirmed = await showDesktopModal<bool>(
    context,
    title: 'Delete this chat?',
    maxWidth: 420,
    builder: (_) => _DeleteChatBody(title: conversation.title),
  );
  return confirmed == true;
}

class _DeleteChatBody extends StatelessWidget {
  const _DeleteChatBody({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final name = title.trim().isEmpty ? 'This chat' : title.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: name,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const TextSpan(
                  text:
                      ' and its answers are deleted from your ChessEver '
                      'account. This cannot be undone.',
                ),
              ],
            ),
            style: TextStyle(
              color: context.chessColors.secondary,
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
                tone: DesktopDialogButtonTone.ghost,
                onPress: () => Navigator.of(context).pop(false),
              ),
              const SizedBox(width: 8),
              DesktopDialogButton(
                label: 'Delete',
                tone: DesktopDialogButtonTone.danger,
                onPress: () => Navigator.of(context).pop(true),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ConversationRow extends StatefulWidget {
  const _ConversationRow({
    required this.conversation,
    required this.selected,
    required this.onOpen,
    required this.onDelete,
  });

  final ChatConversation conversation;
  final bool selected;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  State<_ConversationRow> createState() => _ConversationRowState();
}

class _ConversationRowState extends State<_ConversationRow>
    with DeferredPointerStateMixin<_ConversationRow> {
  bool _hovered = false;

  Future<void> _showMenu(Offset position) async {
    final action = await showDesktopContextMenu<String>(
      context: context,
      position: position,
      entries: const [
        DesktopContextMenuItem(
          value: 'open',
          icon: Icons.chat_outlined,
          label: 'Open chat',
        ),
        DesktopContextMenuItem(
          value: 'delete',
          icon: Icons.delete_outline_rounded,
          label: 'Delete chat',
          destructive: true,
        ),
      ],
    );
    if (!mounted) return;
    if (action == 'open') widget.onOpen();
    if (action == 'delete') widget.onDelete();
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: CursorAware(
        mode: CursorMode.hover,
        child: MouseRegion(
          onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
          onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onOpen,
            onSecondaryTapUp: (details) => _showMenu(details.globalPosition),
            // Fill, title colour and the delete control's fade ride one
            // hover spring, like the sidebar rows this list mirrors.
            child: SingleMotionBuilder(
              value: _hovered ? 1.0 : 0.0,
              motion: DesktopMotion.hover,
              builder: (context, h, _) {
                final t = h.clamp(0.0, 1.0);
                final fg =
                    selected
                        ? context.chessColors.accent
                        : Color.lerp(
                          context.chessColors.secondary,
                          context.chessColors.foreground,
                          t,
                        )!;
                return Container(
                  padding: const EdgeInsets.only(left: 12),
                  decoration: BoxDecoration(
                    color:
                        selected
                            ? context.chessColors.accent.withValues(
                              alpha: 0.10 + 0.06 * t,
                            )
                            : Color.lerp(
                              context.chessColors.hover.withValues(alpha: 0),
                              context.chessColors.hover,
                              t,
                            ),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color:
                          selected
                              ? context.chessColors.accent.withValues(
                                alpha: 0.35,
                              )
                              : Colors.transparent,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.conversation.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: fg,
                            fontSize: 13,
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w500,
                          ),
                        ),
                      ),
                      // The slot is always reserved so rows never shift on hover.
                      Opacity(
                        opacity: selected ? 1 : t,
                        child: IgnorePointer(
                          ignoring: !(_hovered || selected),
                          child: _DockIconButton(
                            icon: Icons.delete_outline_rounded,
                            iconSize: 16,
                            tooltip: 'Delete chat',
                            onPress: widget.onDelete,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(_kDockGutter, 4, 8, 0),
        child: Row(
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 15,
              color: context.chessColors.error,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 12,
                ),
              ),
            ),
            _DockIconButton(
              icon: Icons.close_rounded,
              iconSize: 15,
              tooltip: 'Dismiss',
              onPress: onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.compact,
    required this.controller,
    required this.focusNode,
    required this.access,
    required this.quota,
    required this.sending,
    required this.screenContext,
    required this.onSend,
    required this.onSignIn,
    required this.onOpenPlans,
    required this.onClearContext,
  });

  final bool compact;
  final TextEditingController controller;
  final FocusNode focusNode;
  final ChatComposerAccess access;
  final ChatQuotaStatus? quota;
  final bool sending;
  final ChatScreenContext? screenContext;
  final VoidCallback onSend;
  final VoidCallback onSignIn;
  final VoidCallback onOpenPlans;
  final VoidCallback onClearContext;

  @override
  Widget build(BuildContext context) {
    final subject = botvinnikContextSubject(screenContext);
    final notice = botvinnikComposerNotice(access, quota, DateTime.now());
    final blocked =
        access == ChatComposerAccess.exhausted ||
        access == ChatComposerAccess.upgradeRequired;
    final offerPremium =
        access == ChatComposerAccess.upgradeRequired ||
        (access == ChatComposerAccess.exhausted && quota?.isPremium == false);
    return Padding(
      padding: const EdgeInsets.fromLTRB(_kDockGutter, 8, _kDockGutter, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (notice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      notice,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 12.5,
                        height: 1.4,
                        fontFeatures: _tabular,
                      ),
                    ),
                  ),
                  if (access == ChatComposerAccess.signedOut) ...[
                    const SizedBox(width: 10),
                    DesktopToolbarPillButton(
                      label: 'Sign in',
                      icon: Icons.login_rounded,
                      height: 40,
                      tone: DesktopToolbarPillTone.primary,
                      onPress: onSignIn,
                    ),
                  ],
                  if (offerPremium) ...[
                    const SizedBox(width: 10),
                    DesktopToolbarPillButton(
                      label: 'See Premium',
                      icon: Icons.workspace_premium_outlined,
                      height: 40,
                      tone: DesktopToolbarPillTone.primary,
                      tooltip: 'See Premium plans',
                      onPress: onOpenPlans,
                    ),
                  ],
                ],
              ),
            ),
          if (subject != null)
            Row(
              children: [
                Text(
                  'About ',
                  style: TextStyle(color: _captionColor(context), fontSize: 12),
                ),
                Expanded(
                  child: Text(
                    subject,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 12,
                    ),
                  ),
                ),
                // 5px = the composer's 1px border + 4px inset, so this glyph
                // centres over the send button below it.
                Padding(
                  padding: const EdgeInsets.only(right: 5),
                  child: _DockIconButton(
                    icon: Icons.close_rounded,
                    iconSize: 14,
                    tooltip: 'Stop sending this context',
                    onPress: sending ? null : onClearContext,
                  ),
                ),
              ],
            ),
          _ComposerField(
            compact: compact,
            controller: controller,
            focusNode: focusNode,
            canSend: !blocked && !sending,
            sending: sending,
            onSend: onSend,
          ),
          const SizedBox(height: 6),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              final count = value.text.characters.length;
              final showCount = count >= kChatComposerMaxLength * 0.8;
              if (compact && !showCount) return const SizedBox.shrink();
              return Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (!compact)
                    Expanded(
                      child: Text(
                        'Enter to send, Shift+Enter for a new line',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _captionColor(context),
                          fontSize: 11,
                        ),
                      ),
                    ),
                  if (showCount)
                    Text(
                      '${NumberFormat.decimalPattern().format(count)} / '
                      '${NumberFormat.decimalPattern().format(kChatComposerMaxLength)}',
                      style: TextStyle(
                        color:
                            count >= kChatComposerMaxLength
                                ? context.chessColors.error
                                : _captionColor(context),
                        fontSize: 11,
                        fontFeatures: _tabular,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Copy shown above the composer for each gate, or null when sending is open.
@visibleForTesting
String? botvinnikComposerNotice(
  ChatComposerAccess access,
  ChatQuotaStatus? quota,
  DateTime now,
) {
  switch (access) {
    case ChatComposerAccess.enabled:
      return null;
    case ChatComposerAccess.signedOut:
      return 'Botvinnik needs a ChessEver account. Your draft stays here.';
    case ChatComposerAccess.upgradeRequired:
      // The header already says the plan has no messages; this is the offer.
      // No-break space: the last two words wrap together, never "allowance."
      // alone beside the See Premium button.
      return 'Premium adds a daily Botvinnik\u00A0allowance.';
    case ChatComposerAccess.exhausted:
      final limit = quota?.limit ?? 0;
      final plan = quota?.isPremium ?? false ? 'Premium ' : '';
      final used =
          'You have used all ${NumberFormat.decimalPattern().format(limit)} '
          '${plan}messages for today.';
      final resetsAt = quota?.resetsAt;
      if (resetsAt == null) return used;
      return '$used ${botvinnikSendingOpensAgain(resetsAt, now)}';
  }
}

class _ComposerField extends StatefulWidget {
  const _ComposerField({
    required this.compact,
    required this.controller,
    required this.focusNode,
    required this.canSend,
    required this.sending,
    required this.onSend,
  });

  final bool compact;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool canSend;
  final bool sending;
  final VoidCallback onSend;

  @override
  State<_ComposerField> createState() => _ComposerFieldState();
}

class _ComposerFieldState extends State<_ComposerField> {
  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(covariant _ComposerField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocus);
      widget.focusNode.addListener(_onFocus);
    }
  }

  void _onFocus() => setState(() {});

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focused = widget.focusNode.hasFocus;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      decoration: BoxDecoration(
        color: context.chessColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color:
              focused
                  ? context.chessColors.accent.withValues(alpha: 0.45)
                  : context.chessColors.divider,
        ),
      ),
      // Outer radius 12 = send button radius 8 + 4px inset, so the corners
      // stay concentric.
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Padding(
              // 10 + a 19.6px line + 10 matches the 40px send button, so
              // one line of text centres on it; more lines grow upward.
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: TextField(
                controller: widget.controller,
                focusNode: widget.focusNode,
                minLines: 1,
                maxLines: widget.compact ? 3 : 8,
                maxLength: kChatComposerMaxLength,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                buildCounter:
                    (
                      context, {
                      required currentLength,
                      required isFocused,
                      maxLength,
                    }) => null,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                cursorColor: context.chessColors.accent,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 13.5,
                  height: 1.45,
                ),
                decoration: const InputDecoration.collapsed(
                  hintText: 'Ask Botvinnik',
                  hintStyle: TextStyle(
                    color: Color(0x73FFFFFF), // white at 0.45, about 4.5:1
                    fontSize: 13.5,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: widget.controller,
            builder: (context, value, _) {
              final ready = widget.canSend && value.text.trim().isNotEmpty;
              return _SendButton(
                sending: widget.sending,
                onPress: ready ? widget.onSend : null,
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SendButton extends StatefulWidget {
  const _SendButton({required this.sending, required this.onPress});

  final bool sending;
  final VoidCallback? onPress;

  @override
  State<_SendButton> createState() => _SendButtonState();
}

class _SendButtonState extends State<_SendButton>
    with DeferredPointerStateMixin<_SendButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPress != null;
    final hovered = enabled && _hovered;
    return DesktopTooltip(
      message: widget.sending ? 'Botvinnik is answering' : 'Send (Enter)',
      child: CursorAware(
        mode: enabled ? CursorMode.hover : CursorMode.pointer,
        child: MouseRegion(
          onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
          onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onPress,
            child: Semantics(
              button: true,
              enabled: enabled,
              label: 'Send',
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color:
                      enabled
                          ? context.chessColors.accent.withValues(
                            alpha: hovered ? 0.16 : 0.10,
                          )
                          : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color:
                        enabled
                            ? context.chessColors.accent.withValues(alpha: 0.35)
                            : context.chessColors.divider,
                  ),
                ),
                child:
                    widget.sending
                        ? SizedBox.square(
                          dimension: 16,
                          child: DesktopSpinner(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation(
                              context.chessColors.accent,
                            ),
                          ),
                        )
                        : Icon(
                          Icons.arrow_upward_rounded,
                          size: 18,
                          color:
                              enabled
                                  ? context.chessColors.accent
                                  : context.chessColors.muted,
                        ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 40x40 icon control in the sidebar vocabulary: transparent at rest, black-3
/// on hover, brand tint when selected, muted when disabled.
class _DockIconButton extends StatefulWidget {
  const _DockIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPress,
    this.selected = false,
    this.iconSize = 18,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPress;
  final bool selected;
  final double iconSize;

  @override
  State<_DockIconButton> createState() => _DockIconButtonState();
}

class _DockIconButtonState extends State<_DockIconButton>
    with DeferredPointerStateMixin<_DockIconButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPress != null;
    final hovered = enabled && _hovered;
    return DesktopTooltip(
      message: widget.tooltip,
      child: CursorAware(
        mode: enabled ? CursorMode.hover : CursorMode.pointer,
        child: MouseRegion(
          onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
          onExit:
              (_) => setStateAfterPointerEvent(() {
                _hovered = false;
                _pressed = false;
              }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onPress,
            onTapDown: (_) => setStateAfterPointerEvent(() => _pressed = true),
            onTapUp: (_) => setStateAfterPointerEvent(() => _pressed = false),
            onTapCancel:
                () => setStateAfterPointerEvent(() => _pressed = false),
            child: Semantics(
              button: true,
              enabled: enabled,
              selected: widget.selected,
              label: widget.tooltip,
              // Fill and glyph colour ride one hover spring (the fill used
              // to fade over 120 ms while the glyph snapped white); the
              // selected state blends in on its own spring so toggling
              // History fades fill, border and glyph together.
              child: SingleMotionBuilder(
                value: widget.selected ? 1.0 : 0.0,
                motion: DesktopMotion.hover,
                builder:
                    (context, sv, _) => SingleMotionBuilder(
                      value: hovered ? 1.0 : 0.0,
                      motion: DesktopMotion.hover,
                      builder: (context, h, _) {
                        final t = h.clamp(0.0, 1.0);
                        final s = sv.clamp(0.0, 1.0);
                        final fg =
                            !enabled
                                ? context.chessColors.muted
                                : Color.lerp(
                                  Color.lerp(
                                    context.chessColors.secondary,
                                    context.chessColors.foreground,
                                    t,
                                  )!,
                                  context.chessColors.accent,
                                  s,
                                )!;
                        final bg = Color.lerp(
                          Color.lerp(
                            context.chessColors.hover.withValues(alpha: 0),
                            context.chessColors.hover,
                            t,
                          ),
                          context.chessColors.accent.withValues(
                            alpha: 0.10 + 0.06 * t,
                          ),
                          s,
                        );
                        final borderColor = context.chessColors.accent
                            .withValues(alpha: 0.35 * s);
                        return Container(
                          width: 40,
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: bg,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: borderColor),
                          ),
                          child: SingleMotionBuilder(
                            value: _pressed ? 0.94 : 1.0,
                            motion: DesktopMotion.tap,
                            // Rasterized only while the press dip is in flight, so
                            // the glyph scales smoothly and stays crisp at rest.
                            builder:
                                (context, scale, child) => Transform.scale(
                                  scale: scale,
                                  filterQuality:
                                      (scale - 1).abs() < 0.0002
                                          ? null
                                          : FilterQuality.medium,
                                  child: child,
                                ),
                            child: Icon(
                              widget.icon,
                              size: widget.iconSize,
                              color: fg,
                            ),
                          ),
                        );
                      },
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockTextButton extends StatefulWidget {
  const _DockTextButton({required this.label, required this.onPress});

  final String label;
  final VoidCallback onPress;

  @override
  State<_DockTextButton> createState() => _DockTextButtonState();
}

class _DockTextButtonState extends State<_DockTextButton>
    with DeferredPointerStateMixin<_DockTextButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return CursorAware(
      mode: CursorMode.hover,
      child: MouseRegion(
        onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
        onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPress,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            child: Center(
              widthFactor: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: SingleMotionBuilder(
                  value: _hovered ? 1.0 : 0.0,
                  motion: DesktopMotion.hover,
                  builder:
                      (context, h, _) => Text(
                        widget.label,
                        style: TextStyle(
                          color:
                              Color.lerp(
                                context.chessColors.accent,
                                context.chessColors.foreground,
                                h.clamp(0.0, 1.0),
                              )!,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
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
