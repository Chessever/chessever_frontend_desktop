import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/auth/web_game_view.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_header_icon_button.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/game_view_storage.dart';
import 'package:chessever/web/visitor_nudge_storage.dart' as storage;
import 'package:chessever/web/web_analytics.dart';

/// When the soft "create a free account" nudge may appear for a signed-out
/// chessever.com visitor.
///
/// Only two numbers are kept in the browser (localStorage, falling back to
/// this page's memory when storage is denied): when the nudge was last shown
/// and how many times it was closed. Nothing identifies the visitor.
class VisitorNudgeMemory {
  VisitorNudgeMemory({
    this.read = storage.readVisitorNudge,
    this.write = storage.writeVisitorNudge,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const key = 'chessever:visitor-nudge:v1';

  /// Distinct games watched before the nudge may appear. Games one and two
  /// never show it.
  static const threshold = 3;

  /// At most one appearance in this window.
  static const cooldown = Duration(hours: 24);

  /// Closing it this many times retires it for good.
  static const maxDismissals = 3;

  final String? Function(String) read;
  final void Function(String, String) write;
  final DateTime Function() _now;

  // Survives within the page when the browser refuses storage.
  static String? _pageCopy;

  @visibleForTesting
  static void debugReset() => _pageCopy = null;

  ({int shownAt, int dismissals}) _load() {
    String? raw;
    try {
      raw = read(key);
    } catch (_) {
      // Denied storage: fall back to this page's copy.
    }
    raw ??= _pageCopy;
    try {
      if (raw != null && raw.length <= 200) {
        final saved = jsonDecode(raw);
        if (saved is Map) {
          final shownAt = saved['s'];
          final dismissals = saved['d'];
          return (
            shownAt: shownAt is int ? shownAt : 0,
            dismissals: dismissals is int ? dismissals : 0,
          );
        }
      }
    } catch (_) {
      // A corrupt value reads as never shown.
    }
    return (shownAt: 0, dismissals: 0);
  }

  void _save(int shownAt, int dismissals) {
    final raw = jsonEncode({'s': shownAt, 'd': dismissals});
    _pageCopy = raw;
    try {
      write(key, raw);
    } catch (_) {
      // The page copy keeps the cap for this visit.
    }
  }

  /// Whether a visitor who has watched [viewed] distinct games may see it.
  bool eligible(int viewed) {
    if (viewed < threshold || viewed >= GameViewAllowance.limit) return false;
    final saved = _load();
    if (saved.dismissals >= maxDismissals) return false;
    final since = _now().millisecondsSinceEpoch - saved.shownAt;
    // A clock that moved backwards counts as recent.
    return since >= cooldown.inMilliseconds;
  }

  void markShown() => _save(_now().millisecondsSinceEpoch, _load().dismissals);

  void markDismissed() {
    final saved = _load();
    _save(saved.shownAt, saved.dismissals + 1);
  }
}

final visitorNudgeMemoryProvider = Provider((_) => VisitorNudgeMemory());

/// Copy of the nudge card.
const kVisitorNudgeMessage =
    'Enjoying the games? Create a free account to like games, follow players '
    'and get your own Library.';
const kVisitorNudgeAction = 'Create free account';

/// Lays a soft, dismissible account nudge over the bottom of a board for
/// signed-out web visitors who have watched a few games.
///
/// It never blocks the board: the card floats at the bottom edge, has its
/// own close button and appears at most once a day, never again after
/// [VisitorNudgeMemory.maxDismissals] closes, never while a dialog sits over
/// the board, and never for a signed-in reader or the native apps (they see
/// [child] unchanged).
class VisitorNudgeHost extends ConsumerStatefulWidget {
  const VisitorNudgeHost({super.key, required this.tabId, required this.child});

  /// The board tab this host sits in; null means always in front.
  final String? tabId;
  final Widget child;

  /// How often the watched-games counter is read while waiting.
  static const pollInterval = Duration(seconds: 5);

  @override
  ConsumerState<VisitorNudgeHost> createState() => _VisitorNudgeHostState();
}

class _VisitorNudgeHostState extends ConsumerState<VisitorNudgeHost> {
  Timer? _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(VisitorNudgeHost.pollInterval, (_) => _check());
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  void _check() {
    if (!mounted || _visible) return;
    if (!ref.read(webVisitorProvider)) return;
    final tabId = widget.tabId;
    if (tabId != null &&
        ref.read(desktopTabsProvider.select((s) => s.activeId)) != tabId) {
      return;
    }
    // Never under, or behind, another dialog or sheet.
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final memory = ref.read(visitorNudgeMemoryProvider);
    if (!memory.eligible(ref.read(gameViewAllowanceProvider).viewed)) return;
    memory.markShown();
    _timer?.cancel();
    setState(() => _visible = true);
    WebEvent.visitorNudgeView.track(WebPlacement.board);
  }

  void _dismiss() {
    ref.read(visitorNudgeMemoryProvider).markDismissed();
    setState(() => _visible = false);
  }

  Future<void> _create() async {
    WebEvent.visitorNudgeClick.track(WebPlacement.board);
    final memory = ref.read(visitorNudgeMemoryProvider);
    setState(() => _visible = false);
    final signedIn = await requestVisitorGate(
      context,
      VisitorGateAction.generic,
    );
    // Declining the sheet is a close too, so Create then Not now cannot bring
    // the card back every day without end.
    if (!signedIn) memory.markDismissed();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Signing in mid-visit takes the card away at once, and for good: a later
    // sign-out does not bring this showing back.
    ref.listen<bool>(webVisitorProvider, (_, visitor) {
      if (!visitor && _visible) setState(() => _visible = false);
    });
    final show = _visible && ref.watch(webVisitorProvider);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        if (show)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: VisitorNudgeCard(
                  onCreate: () => unawaited(_create()),
                  onDismiss: _dismiss,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The slim nudge card: one line of value, the accent "Create free account"
/// pill and a close button.
class VisitorNudgeCard extends StatelessWidget {
  const VisitorNudgeCard({
    super.key,
    required this.onCreate,
    required this.onDismiss,
  });

  final VoidCallback onCreate;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final message = Text(
      kVisitorNudgeMessage,
      style: TextStyle(
        color: context.chessColors.secondary,
        fontSize: 13,
        fontWeight: FontWeight.w500,
        height: 1.35,
      ),
    );
    final create = DesktopToolbarPillButton(
      label: kVisitorNudgeAction,
      icon: Icons.person_add_alt_1_outlined,
      tone: DesktopToolbarPillTone.primary,
      height: 34,
      onPress: onCreate,
    );
    final close = DesktopHeaderIconButton(
      message: 'Close',
      icon: Icons.close_rounded,
      unboxed: true,
      onPress: onDismiss,
    );
    return Semantics(
      container: true,
      label: 'Create a free ChessEver account',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.chessColors.divider),
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 18,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 440) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: message,
                          ),
                        ),
                        close,
                      ],
                    ),
                    const SizedBox(height: 8),
                    Align(alignment: Alignment.centerLeft, child: create),
                  ],
                );
              }
              return Row(
                children: [
                  Icon(
                    Icons.favorite_border_rounded,
                    size: 18,
                    color: context.chessColors.accent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: message),
                  const SizedBox(width: 12),
                  create,
                  const SizedBox(width: 4),
                  close,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
