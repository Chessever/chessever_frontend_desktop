import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_past_event_access.dart';
import 'package:chessever/desktop/auth/web_prep_access.dart';
import 'package:chessever/desktop/auth/web_prep_source_access.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/phone_game_layout.dart'
    show PhoneGameBackFrame, goBackFromPhoneGame;
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart'
    show PaywallGame, paywallPlayer;
import 'package:chessever/theme/app_theme.dart';

/// Browser clean boards recheck membership; admitted native sessions retain
/// their lifetime. This is independent of archived-game classification.
final desktopBoardMembershipRecheckEnabledProvider = Provider<bool>(
  (_) => kIsWeb,
);

/// Board admission that belongs to a GAME's lifetime, not to an entitlement
/// poll.
///
/// * Native games retain their admitted lifetime. Web protected clean boards
///   recheck membership, so an old admission cannot outlive paid access.
/// * A tab with a draft or a committed save (restored session, detached
///   hand-off) is kept too: data is never hidden after downgrade.
/// * Anything else (restored state, detached boot, PiP restore, legacy
///   payloads) is decided here from the tab's provenance. Until it is
///   admitted the board content is NOT built, so no PGN hydrate, live stream
///   or engine starts. Rendering the locked surface opens no paywall, except
///   once for a game just picked on a web page ([pickedGameOfferProvider]).
class DesktopBoardAccessGate extends ConsumerStatefulWidget {
  const DesktopBoardAccessGate({
    super.key,
    required this.tabId,
    required this.child,
  });

  final String tabId;
  final Widget child;

  @override
  ConsumerState<DesktopBoardAccessGate> createState() =>
      _DesktopBoardAccessGateState();
}

class _DesktopBoardAccessGateState
    extends ConsumerState<DesktopBoardAccessGate> {
  String? _admittedKey;

  void _latch(String key) {
    _admittedKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _endOffer(key);
      final notifier = ref.read(boardTabAdmissionByTabIdProvider.notifier);
      if (notifier.state[widget.tabId] == key) return;
      notifier.update((m) => <String, String>{...m, widget.tabId: key});
    });
  }

  /// Whether this game's offer was still open. An admitted game ends it too:
  /// a pass that runs out later must not open a paywall by itself.
  bool _endOffer(String key) {
    final offer = ref.read(pickedGameOfferProvider.notifier);
    if (offer.state != (tabId: widget.tabId, key: key)) return false;
    offer.state = null;
    return true;
  }

  void _openPaywallOnce(
    String key,
    DesktopAccessDecision decision,
    DesktopAccessContext accessContext,
    PaywallGame? game,
  ) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_endOffer(key)) return;
      unawaited(
        showDesktopPaywall(
          context,
          decision,
          accessContext: accessContext,
          game: game,
          surface: 'game_link',
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final gated = _gate(context);
    // A phone game draws its own app bar; while the board cannot show
    // (opening, locked), keep one with Back over the surface.
    if (identical(gated, widget.child) || !isCompactWebLayout(context)) {
      return gated;
    }
    return PhoneGameBackFrame(child: gated);
  }

  Widget _gate(BuildContext context) {
    final tabId = widget.tabId;
    final args = ref.watch(
      boardTabGameArgsByTabIdProvider.select((m) => m[tabId]),
    );
    if (args == null) return widget.child;
    final key = boardAdmissionKey(args);
    final latched = ref.watch(
      boardTabAdmissionByTabIdProvider.select((m) => m[tabId] == key),
    );
    final retainedWork = ref.watch(
      boardPaneSessionByTabIdProvider.select((m) {
        final session = m[tabId];
        return session != null &&
            (session.dirtySinceLoad || session.hasCommittedSave);
      }),
    );
    if (retainedWork) {
      _admittedKey = key;
      return widget.child;
    }

    final sourcePath = args.librarySaveOrigin?.sourcePath;
    if (sourcePath != null) {
      final prepDecision = ref.watch(
        webPrepSourceAccessDecisionProvider(sourcePath),
      );
      if (prepDecision != null && !prepDecision.isAllowed) {
        return DesktopAccessLockedSurface(
          decision: prepDecision,
          accessContext: webPrepContentAccess,
          surface: 'prep_game',
        );
      }
    }

    if (ref.watch(directGamePreviewProvider) == (tabId: tabId, key: key)) {
      return widget.child;
    }

    var accessContext = args.admissionContext;
    final admitted = _admittedKey == key || latched;
    final immediateAccess =
        ref.watch(desktopPastEventAccessEnabledProvider)
            ? desktopGameEventAccessWithoutLookup(
              accessContext,
              args.sourceGame,
            )
            : accessContext;
    if (immediateAccess != null) {
      accessContext = immediateAccess;
    } else {
      final resolved = ref.watch(
        desktopGameIsPastProvider(
          desktopGameEventKey(args.sourceGame!, accessContext),
        ),
      );
      final value = resolved.valueOrNull;
      if (value == null) {
        // Event freshness is not membership. A board the user is already
        // watching stays mounted while it settles, and a fresh one shows a
        // neutral progress line: claiming a membership check here put
        // "Checking your membership" over live games on every tick.
        if (admitted) return widget.child;
        return resolved.hasError
            ? _BoardOpeningSurface(
              onRetry:
                  () => ref.invalidate(
                    desktopGameIsPastProvider(
                      desktopGameEventKey(args.sourceGame!, accessContext),
                    ),
                  ),
            )
            : const _BoardOpeningSurface();
      }
      accessContext = desktopGameEventAccessContext(accessContext, past: value);
    }
    final freeDecision = desktopAccessWithoutMembership(accessContext);
    final recheckProtectedWeb =
        ref.watch(desktopBoardMembershipRecheckEnabledProvider) &&
        !freeDecision.isAllowed;
    if (!recheckProtectedWeb && admitted) {
      _admittedKey = key;
      return widget.child;
    }
    // Free for everyone (an ordinary broadcast, a local file, an owned copy):
    // no membership read, no rebuild on entitlement polls.
    final decision =
        freeDecision.isAllowed
            ? freeDecision
            : ref.watch(desktopAccessDecisionProvider(accessContext));
    if (decision.isAllowed) {
      _latch(key);
      return widget.child;
    }
    final game = _pressedGame(args);
    if (ref.watch(pickedGameOfferProvider) == (tabId: tabId, key: key) &&
        (decision.mayOfferPurchase ||
            decision.outcome == DesktopAccess.accountRequired)) {
      _openPaywallOnce(key, decision, accessContext, game);
    }
    return DesktopAccessLockedSurface(
      decision: decision,
      accessContext: accessContext,
      surface: 'board_locked',
      game: game,
      // A phone game keeps Back in its own bar.
      onBack:
          isCompactWebLayout(context) ? null : () => goBackFromPhoneGame(ref),
    );
  }
}

/// The game behind [args], when both players are known by name.
PaywallGame? _pressedGame(BoardTabGameArgs args) {
  final source = args.sourceGame;
  if (source != null) return PaywallGame.of(source);
  bool unknown(String name) =>
      const {'', '?', 'White', 'Black'}.contains(name.trim());
  if (unknown(args.whiteName) || unknown(args.blackName)) return null;
  return PaywallGame(
    paywallPlayer(
      name: args.whiteName,
      title: args.whiteTitle,
      federation: args.whiteFederation,
      rating: args.whiteRating,
      fideId: args.whiteFideId,
    ),
    paywallPlayer(
      name: args.blackName,
      title: args.blackTitle,
      federation: args.blackFederation,
      rating: args.blackRating,
      fideId: args.blackFideId,
    ),
  );
}

/// Progress for a board that is still being admitted.
///
/// Deliberately says nothing about membership: event freshness is not an
/// entitlement check, and using the membership copy here made live boards
/// flash "Checking your membership" while a classification settled.
class _BoardOpeningSurface extends StatelessWidget {
  const _BoardOpeningSurface({this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final failed = onRetry != null;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!failed)
              SizedBox(
                width: 18,
                height: 18,
                child: DesktopSpinner(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    context.chessColors.accent,
                  ),
                  backgroundColor: context.chessColors.divider,
                ),
              ),
            if (failed) ...[
              Text(
                'Could not open this game',
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Check your connection and retry.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 13,
                ),
              ),
            ] else
              Text(
                'Opening this game',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 13,
                ),
              ),
            if (failed) ...[
              const SizedBox(height: 16),
              DesktopDialogButton(
                label: 'Retry',
                tone: DesktopDialogButtonTone.primary,
                onPress: onRetry,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
