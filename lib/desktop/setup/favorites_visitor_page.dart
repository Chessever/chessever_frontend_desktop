import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/services/auth/desktop_guest_upgrade.dart';
import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:chessever/desktop/setup/web_setup.dart';
import 'package:chessever/desktop/setup/web_setup_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/web_analytics.dart';

/// Favorites for a visitor: the setup's players step as a whole page. They
/// pick first, and the free account is what keeps the picks.
///
/// The picks are kept in the browser as they are made, so any way of signing
/// in brings them along: `WebSetupHost` saves them to the account.
class FavoritesVisitorPage extends ConsumerStatefulWidget {
  const FavoritesVisitorPage({super.key});

  @override
  ConsumerState<FavoritesVisitorPage> createState() =>
      _FavoritesVisitorPageState();
}

class _FavoritesVisitorPageState extends ConsumerState<FavoritesVisitorPage> {
  static const _gate = VisitorGateAction.viewFavorites;

  final _search = FocusNode();
  bool _signingIn = false;
  String? _problem;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggle(WebSetupPlayer player) {
    final picked = ref.read(webVisitorPicksProvider);
    final has = picked.any((p) => p.fideId == player.fideId);
    if (!has && picked.length >= kWebSetupPlayers) return;
    final next =
        has
            ? [
              for (final p in picked)
                if (p.fideId != player.fideId) p,
            ]
            : [...picked, player];
    ref.read(webVisitorPicksProvider.notifier).state = next;
    _keep(next);
  }

  /// No country: nobody was asked for one here.
  void _keep(List<WebSetupPlayer> players) {
    final store = ref.read(webSetupStoreProvider.notifier);
    players.isEmpty
        ? store.dropPicks()
        : store.keepPicks(WebSetupPicks(players: players));
  }

  Future<void> _signIn(DesktopAccountProvider provider) async {
    WebEvent.visitorSignupStart.track(_gate.placement);
    // They last half an hour from here, not from the last pick.
    _keep(ref.read(webVisitorPicksProvider));
    setState(() {
      _signingIn = true;
      _problem = null;
    });
    try {
      final done = await signInDesktopPermanentAccount(
        ref,
        provider,
        surface: _gate.surface,
      );
      if (!done) _problem = 'Sign-in did not finish. Please try again.';
    } catch (error, stack) {
      ErrorReporter.report(error, stackTrace: stack, tag: 'favorites.sign_in');
      _problem = desktopSignInErrorMessage(error);
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final picked = ref.watch(webVisitorPicksProvider);
    final country =
        ref.watch(countryDropdownProvider).valueOrNull?.countryCode ?? 'US';
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 860;
        // A shorter window scrolls instead of squeezing the list away.
        final height = math.max(box.maxHeight, wide ? 470.0 : 600.0);
        final page = SizedBox(
          height: height,
          child:
              wide
                  ? _wide(context, Size(box.maxWidth, height), picked, country)
                  : _narrow(context, height, picked, country),
        );
        if (height <= box.maxHeight) return page;
        return DesktopScrollHost(child: SingleChildScrollView(child: page));
      },
    );
  }

  Widget _wide(
    BuildContext context,
    Size size,
    List<WebSetupPlayer> picked,
    String country,
  ) {
    final roomy = size.width >= 1200;
    return Stack(
      fit: StackFit.expand,
      children: [
        const PaywallBackdrop(
          PaywallScene(PaywallArt.dusk, PaywallSubject.lineup),
          wide: true,
          alignment: Alignment(0, -.35),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Padding(
              // Clear of the Botvinnik button in the corner.
              padding: EdgeInsets.fromLTRB(28, 24, roomy ? 40 : 92, 24),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          height: (size.height - 330).clamp(120.0, 280.0),
                          child: _lineup(picked),
                        ),
                        const SizedBox(height: 14),
                        _Words(
                          ready: picked.length >= kWebSetupPlayers,
                          size: (size.width * .06).clamp(50.0, 80.0),
                          lines: true,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: roomy ? 56 : 20),
                  SizedBox(
                    width: roomy ? 470 : 420,
                    height: math.min(size.height - 48, 620),
                    child: _sheet(
                      context,
                      picked,
                      country,
                      wide: true,
                      radius: BorderRadius.circular(24),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _narrow(
    BuildContext context,
    double height,
    List<WebSetupPlayer> picked,
    String country,
  ) => Stack(
    children: [
      const Positioned.fill(
        child: PaywallBackdrop(
          PaywallScene(PaywallArt.dusk, PaywallSubject.lineup),
        ),
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: (height * .22).clamp(130, 190),
            child: _lineup(picked),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: _Words(
              ready: picked.length >= kWebSetupPlayers,
              size: 34,
              lines: false,
            ),
          ),
          Expanded(
            child: _sheet(
              context,
              picked,
              country,
              wide: false,
              radius: const BorderRadius.vertical(top: Radius.circular(24)),
            ),
          ),
        ],
      ),
    ],
  );

  Widget _lineup(List<WebSetupPlayer> picked) => WebSetupLineup(
    picked,
    open: true,
    onRemove: _signingIn ? null : _toggle,
    onOpenPlace: _search.requestFocus,
  );

  Widget _sheet(
    BuildContext context,
    List<WebSetupPlayer> picked,
    String country, {
    required bool wide,
    required BorderRadius radius,
  }) => DecoratedBox(
    decoration: BoxDecoration(
      color:
          context.chessColors.isLight ? Colors.white : const Color(0xFF0F1A2C),
      borderRadius: radius,
      boxShadow: const [
        BoxShadow(
          color: Color(0x73000000),
          blurRadius: 48,
          offset: Offset(0, 20),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: radius,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 18),
          Expanded(
            child: WebSetupPlayerList(
              country: country,
              picked: picked,
              inset: 18,
              worldAfter: 3,
              counts: false,
              searchFocus: _search,
              onToggle: _signingIn ? null : _toggle,
            ),
          ),
          Divider(height: 1, color: PremiumTone.of(context).track),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
            child: _Keep(
              picked: picked,
              busy: _signingIn,
              problem: _problem,
              bars: wide,
              onSignIn: (provider) => unawaited(_signIn(provider)),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Words extends StatelessWidget {
  const _Words({required this.ready, required this.size, required this.lines});

  final bool ready;
  final double size;

  /// The headline in two lines, the second one italic.
  final bool lines;

  @override
  Widget build(BuildContext context) {
    final (first, second) =
        ready ? ('Your lineup', 'is ready.') : ('Pick your', 'favorites.');
    return Column(
      children: [
        PremiumHeadline(
          lines ? first : '$first $second',
          second: lines ? second : null,
          size: size,
          color: PremiumTone.scene.ink,
          emphasis: PremiumTone.scene.emphasis,
          align: TextAlign.center,
        ),
        SizedBox(height: lines ? 12 : 3),
        Text(
          ready
              ? 'All their games, live and finished, in one place.'
              : 'See every game they play, live and finished.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: const Color(0xFFE3EEF4),
            fontSize: lines ? 16 : 14,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

/// How many picks are left, and the account that keeps them.
class _Keep extends StatelessWidget {
  const _Keep({
    required this.picked,
    required this.busy,
    required this.problem,
    required this.bars,
    required this.onSignIn,
  });

  final List<WebSetupPlayer> picked;
  final bool busy;
  final String? problem;

  /// Draws the picks as bars too, where the line has room.
  final bool bars;
  final ValueChanged<DesktopAccountProvider> onSignIn;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final tone = PremiumTone.of(context);
    final none = picked.isEmpty;
    final quiet = TextStyle(color: colors.secondary, fontSize: 13, height: 1.4);
    return Column(
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 5,
          children: [
            for (var i = 0; bars && i < kWebSetupPlayers; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 24,
                height: 5,
                decoration: BoxDecoration(
                  color: i < picked.length ? tone.accent : tone.track,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            Padding(
              padding: EdgeInsets.only(left: bars ? 6 : 0),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  picked.length >= kWebSetupPlayers
                      ? 'All $kWebSetupPlayers free picks used. '
                          'Premium has no limit.'
                      : '${picked.length} of $kWebSetupPlayers free picks',
                  style: quiet,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        Text(
          none
              ? 'Been here before?'
              : picked.length == 1
              ? 'Keep ${playerSurname(picked.single.name)}, free'
              : 'Keep them, free',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: colors.foreground,
            fontSize: 17,
            height: 1.3,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          none
              ? 'Sign in and your favorites are back.'
              : 'A free account keeps your players on every device.',
          textAlign: TextAlign.center,
          style: quiet,
        ),
        const SizedBox(height: 12),
        WebSetupSignInButtons(busy: busy, radius: 22, onSignIn: onSignIn),
        if (busy || problem != null) ...[
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              busy ? 'Finish signing in in the other window.' : problem!,
              textAlign: TextAlign.center,
              style: busy ? quiet : quiet.copyWith(color: colors.error),
            ),
          ),
        ],
      ],
    );
  }
}
