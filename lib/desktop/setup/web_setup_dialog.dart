import 'dart:async';
import 'dart:math' as math;

import 'package:country_picker/country_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/services/auth/desktop_guest_upgrade.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:chessever/desktop/services/mobile_store_links.dart';
import 'package:chessever/desktop/setup/web_setup.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart'
    show WebPremiumCheckoutButton;
import 'package:chessever/desktop/widgets/sign_in_with_apple_button.dart';
import 'package:chessever/desktop/widgets/sign_in_with_google_button.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/favorite_constants.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';

enum WebSetupStep { country, players, finish }

bool _open = false;

/// Whether the setup is on screen.
bool get webSetupIsOpen => _open;

/// Opens the setup, once at a time.
Future<void> showWebSetup(
  BuildContext context, {
  WebSetupStep step = WebSetupStep.country,
  WebSetupPicks picks = const WebSetupPicks(),
  WebSetupSaved? saved,
}) async {
  if (_open) return;
  _open = true;
  WebEvent.setupView.track(WebPlacement.account);
  final container = ProviderScope.containerOf(context, listen: false);
  final size = MediaQuery.sizeOf(context);
  try {
    final finished = await showDesktopModal<bool>(
      context,
      maxWidth: WebSetupView.maxWidth,
      maxHeight: math.min(size.height - 32, WebSetupView.maxHeight),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      builder: (_) => WebSetupView(step: step, picks: picks, saved: saved),
    );
    if (finished != true) WebEvent.setupDismiss.track(WebPlacement.account);
  } finally {
    _open = false;
    // Closed on the way: nothing to save for a later sign-in.
    container.read(webSetupStoreProvider.notifier).dropPicks();
  }
}

/// Country, players and, for a visitor, the free account that keeps them. An
/// account is shown the phone app instead, which sends the alerts.
///
/// The picture follows the choices: the flag, then the players as they are
/// picked. It stands beside the steps, or above them in a narrow window.
class WebSetupView extends ConsumerStatefulWidget {
  const WebSetupView({
    super.key,
    this.step = WebSetupStep.country,
    this.picks = const WebSetupPicks(),
    this.saved,
  });

  static const maxWidth = 980.0;
  static const maxHeight = 620.0;

  final WebSetupStep step;
  final WebSetupPicks picks;

  /// How saving [picks] went, when that was already done.
  final WebSetupSaved? saved;

  @override
  ConsumerState<WebSetupView> createState() => _WebSetupViewState();
}

class _WebSetupViewState extends ConsumerState<WebSetupView> {
  late WebSetupStep _step = widget.step;
  late String? _country = widget.picks.country;
  late List<WebSetupPlayer> _players = widget.picks.players;
  late WebSetupSaved? _result = widget.saved;

  bool get _saved => _result != null && _result != WebSetupSaved.failed;

  /// The account had no room for the picks.
  bool get _full => _result == WebSetupSaved.full;
  bool _saving = false;
  bool _signingIn = false;
  String? _problem;

  String get _countryCode =>
      _country ??
      ref.read(countryDropdownProvider).valueOrNull?.countryCode ??
      'US';

  WebSetupPicks get _picks =>
      WebSetupPicks(country: _countryCode, players: _players);

  void _go(WebSetupStep step) => setState(() {
    _step = step;
    _problem = null;
  });

  void _toggle(WebSetupPlayer player) => setState(() {
    final has = _players.any((p) => p.fideId == player.fideId);
    if (!has && _players.length >= kWebSetupPlayers) return;
    _players =
        has
            ? [
              for (final p in _players)
                if (p.fideId != player.fideId) p,
            ]
            : [..._players, player];
  });

  /// From the players on. A visitor's picks wait for the account; a
  /// signed-in reader's are saved here.
  Future<void> _finishPicks() async {
    if (ref.read(webVisitorProvider)) {
      ref.read(countryDropdownProvider.notifier).selectCountry(_countryCode);
      return _go(WebSetupStep.finish);
    }
    if (await _save()) _go(WebSetupStep.finish);
  }

  Future<bool> _save({bool fresh = false}) async {
    if (_saved) return true;
    setState(() {
      _saving = true;
      _problem = null;
    });
    final result = await saveWebSetup(ref.read, _picks, fresh: fresh);
    if (!mounted) return false;
    setState(() {
      _saving = false;
      _result = result;
      _problem =
          result == WebSetupSaved.failed
              ? 'Your players could not be saved. Please try again.'
              : null;
    });
    if (_saved) {
      ref.read(webSetupStoreProvider.notifier).markDone();
      WebEvent.setupComplete.track(WebPlacement.account);
    }
    return _saved;
  }

  Future<void> _signIn(DesktopAccountProvider provider) async {
    final store = ref.read(webSetupStoreProvider.notifier);
    WebEvent.visitorSignupStart.track(WebPlacement.account);
    // A blocked pop-up signs in on this page instead, which reloads it.
    store.keepPicks(_picks);
    setState(() {
      _signingIn = true;
      _problem = null;
    });
    try {
      final done = await signInDesktopPermanentAccount(
        ref,
        provider,
        surface: 'web_setup',
      );
      if (!mounted) return;
      if (done) {
        store.dropPicks();
        await _save(fresh: true);
      } else {
        _problem = 'Sign-in did not finish. Please try again.';
      }
    } catch (error, stack) {
      ErrorReporter.report(error, stackTrace: stack, tag: 'web_setup.sign_in');
      if (mounted) _problem = desktopSignInErrorMessage(error);
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  void _close({bool finished = false}) =>
      Navigator.of(context).maybePop(finished);

  void _openFavorites() {
    final tabs = ref.read(desktopTabsProvider.notifier);
    _close(finished: true);
    tabs.open(TabKind.favorites);
  }

  @override
  Widget build(BuildContext context) {
    final visitor = ref.watch(webVisitorProvider);
    final light = context.chessColors.isLight;
    final ground = light ? Colors.white : const Color(0xFF0F1A2C);
    // The country found for the reader, until they choose.
    ref.watch(countryDropdownProvider);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 760;
        final height =
            box.maxHeight.isFinite ? box.maxHeight : WebSetupView.maxHeight;
        final step = _body(context, visitor: visitor, wide: wide);
        // With the keyboard up a phone has room for the steps alone.
        final pictured = wide || height >= 480;
        final picture = _Picture(
          step: _step,
          country: _countryCode,
          players: _full ? const [] : _players,
          wide: wide,
          room: height,
        );
        final panel = ColoredBox(color: ground, child: step);
        return SizedBox(
          height: height,
          child: Stack(
            children: [
              Positioned.fill(
                child:
                    wide
                        ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(flex: 49, child: picture),
                            Expanded(flex: 51, child: panel),
                          ],
                        )
                        : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (pictured)
                              SizedBox(
                                height: math.min(height * .36, 270),
                                child: picture,
                              ),
                            Expanded(child: panel),
                          ],
                        ),
              ),
              Positioned(
                top: 12,
                right: 14,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: ground.withValues(alpha: .86),
                    shape: BoxShape.circle,
                  ),
                  child: DesktopDialogIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    onPress: _close,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _body(
    BuildContext context, {
    required bool visitor,
    required bool wide,
  }) {
    final tone = PremiumTone.of(context);
    final inset = wide ? 26.0 : 18.0;
    final problem =
        _problem == null
            ? null
            : Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _problem!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.chessColors.error,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ),
            );
    final content = switch (_step) {
      WebSetupStep.country => _CountryList(
        key: const ValueKey('country'),
        selected: _countryCode,
        inset: inset,
        onSelect: (code) => setState(() => _country = code),
      ),
      WebSetupStep.players => WebSetupPlayerList(
        key: const ValueKey('players'),
        country: _countryCode,
        picked: _players,
        inset: inset,
        onToggle: _saving ? null : _toggle,
      ),
      WebSetupStep.finish =>
        visitor
            ? _Account(
              inset: inset,
              players: _players,
              busy: _signingIn,
              onSignIn: (provider) => unawaited(_signIn(provider)),
            )
            : _saved
            ? _PhoneApp(
              inset: inset,
              players: _players,
              full: _full,
              code: wide,
            )
            : WebSetupNothing(_saving ? 'Saving your players…' : ''),
    };
    final signedOut = _step == WebSetupStep.finish && visitor;
    return SafeArea(
      top: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(inset, wide ? 26 : 14, 60, 14),
            child: _Progress(_step, tone: tone),
          ),
          Expanded(child: content),
          Padding(
            padding: EdgeInsets.fromLTRB(inset, 12, inset, wide ? 22 : 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (problem != null) problem,
                Row(
                  spacing: 10,
                  children: [
                    if (_step == WebSetupStep.players || signedOut)
                      DesktopDialogButton(
                        label: 'Back',
                        tone: DesktopDialogButtonTone.ghost,
                        onPress:
                            _saving || _signingIn
                                ? null
                                : () => _go(
                                  _step == WebSetupStep.players
                                      ? WebSetupStep.country
                                      : WebSetupStep.players,
                                ),
                      ),
                    Expanded(
                      child: switch (_step) {
                        WebSetupStep.country => WebPremiumCheckoutButton(
                          label: 'Continue',
                          tone: tone,
                          onPress: () => _go(WebSetupStep.players),
                        ),
                        WebSetupStep.players => WebPremiumCheckoutButton(
                          label: _saving ? 'Saving…' : 'Continue',
                          tone: tone,
                          onPress:
                              _saving || _players.isEmpty ? null : _finishPicks,
                        ),
                        WebSetupStep.finish when signedOut => Align(
                          alignment: Alignment.centerRight,
                          child: DesktopDialogButton(
                            label: 'Not now',
                            tone: DesktopDialogButtonTone.ghost,
                            onPress: _close,
                          ),
                        ),
                        // Signed in, and the picks did not reach the account.
                        WebSetupStep.finish when !_saved =>
                          WebPremiumCheckoutButton(
                            label: _saving ? 'Saving…' : 'Try again',
                            tone: tone,
                            onPress: _saving ? null : () => _save(fresh: true),
                          ),
                        WebSetupStep.finish => WebPremiumCheckoutButton(
                          label:
                              _players.isEmpty
                                  ? 'Start watching'
                                  : 'See my players',
                          tone: tone,
                          onPress:
                              _players.isEmpty
                                  ? () => _close(finished: true)
                                  : _openFavorites,
                        ),
                      },
                    ),
                    if (_step == WebSetupStep.players && _players.isEmpty)
                      DesktopDialogButton(
                        label: 'Skip',
                        tone: DesktopDialogButtonTone.ghost,
                        onPress: _saving ? null : _finishPicks,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Three bars: where the reader is.
class _Progress extends StatelessWidget {
  const _Progress(this.step, {required this.tone});

  final WebSetupStep step;
  final PremiumTone tone;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Step ${step.index + 1} of ${WebSetupStep.values.length}',
    child: Row(
      spacing: 6,
      children: [
        for (final each in WebSetupStep.values)
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: each == step ? 34 : 18,
            height: 5,
            decoration: BoxDecoration(
              color: each.index <= step.index ? tone.accent : tone.track,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
    ),
  );
}

/// The scene, the reader's choice in it and the step's words.
class _Picture extends StatelessWidget {
  const _Picture({
    required this.step,
    required this.country,
    required this.players,
    required this.wide,
    required this.room,
  });

  final WebSetupStep step;
  final String country;
  final List<WebSetupPlayer> players;
  final bool wide;
  final double room;

  @override
  Widget build(BuildContext context) {
    final scene = PaywallScene(
      step == WebSetupStep.finish ? PaywallArt.dawn : PaywallArt.dusk,
      step == WebSetupStep.country
          ? PaywallSubject.flag
          : PaywallSubject.lineup,
    );
    final (first, second, line) = switch (step) {
      WebSetupStep.country => (
        'Where are',
        'you from?',
        'Your country’s best players come first.',
      ),
      WebSetupStep.players => (
        'Pick your',
        'favorites.',
        'Follow up to $kWebSetupPlayers players, free.',
      ),
      WebSetupStep.finish when players.isEmpty => (
        'Your chess',
        'on every device.',
        'Favorites, likes and saved games, wherever you sign in.',
      ),
      WebSetupStep.finish => (
        'Your lineup',
        'is ready.',
        'All their games, live and finished, in Favorites.',
      ),
    };
    return PaywallSceneLayout(
      least: 0,
      backdrop: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        child: SizedBox.expand(
          key: ValueKey(scene.art),
          child: PaywallBackdrop(scene),
        ),
      ),
      picture:
          step == WebSetupStep.country
              ? AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                child: SizedBox.expand(
                  key: ValueKey(country),
                  child: PaywallPicture(scene, country: country),
                ),
              )
              : step == WebSetupStep.finish && players.isEmpty
              ? const PaywallPicture(
                PaywallScene(PaywallArt.dawn, PaywallSubject.board),
              )
              : WebSetupLineup(players, open: step == WebSetupStep.players),
      words: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, wide ? 34 : 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PremiumHeadline(
              wide ? first : '$first $second',
              second: wide ? second : null,
              size: wide ? 46 : 32,
              color: PremiumTone.scene.ink,
              emphasis: PremiumTone.scene.emphasis,
              align: TextAlign.center,
            ),
            SizedBox(height: wide ? 12 : 4),
            Text(
              line,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: const Color(0xFFE3EEF4),
                fontSize: wide ? 15 : 14,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The picked players as cards, and an empty place for each one still to pick.
/// The first pick stands in the middle.
class WebSetupLineup extends StatelessWidget {
  const WebSetupLineup(
    this.players, {
    super.key,
    required this.open,
    this.onRemove,
    this.onOpenPlace,
  });

  final List<WebSetupPlayer> players;

  /// Shows the places not taken yet.
  final bool open;

  /// Puts a button on each card that takes the player out again. Without one
  /// the lineup is only a picture.
  final ValueChanged<WebSetupPlayer>? onRemove;

  /// A press on a place not taken yet.
  final VoidCallback? onOpenPlace;

  @override
  Widget build(BuildContext context) {
    WebSetupPlayer? at(int i) => i < players.length ? players[i] : null;
    final three = open || players.length == 3;
    final order =
        three ? [at(1), at(0), at(2)] : [for (final player in players) player];
    return ExcludeSemantics(
      excluding: onRemove == null,
      child: MediaQuery.withNoTextScaling(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 14),
          child: FittedBox(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 10,
              children: [
                for (final (i, player) in order.indexed)
                  Padding(
                    // One player alone does not fill the picture.
                    padding:
                        order.length == 1
                            ? const EdgeInsets.symmetric(
                              horizontal: 54,
                              vertical: 16,
                            )
                            : EdgeInsets.only(bottom: three && i == 1 ? 18 : 0),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      transitionBuilder:
                          (child, animation) => FadeTransition(
                            opacity: animation,
                            child: ScaleTransition(
                              scale: Tween(begin: .92, end: 1.0).animate(
                                CurvedAnimation(
                                  parent: animation,
                                  curve: Curves.easeOutCubic,
                                ),
                              ),
                              child: child,
                            ),
                          ),
                      child:
                          player == null
                              ? _Place(
                                key: ValueKey('open-$i'),
                                width: three && i != 1 ? 108 : 126,
                                onTap: onOpenPlace,
                              )
                              : _LineupCard(
                                key: ValueKey(player.fideId),
                                player,
                                three && i != 1 ? 108 : 126,
                                onRemove: onRemove,
                              ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LineupCard extends StatelessWidget {
  const _LineupCard(
    this.player,
    this.width, {
    super.key,
    required this.onRemove,
  });

  final WebSetupPlayer player;
  final double width;
  final ValueChanged<WebSetupPlayer>? onRemove;

  @override
  Widget build(BuildContext context) {
    final card = PaywallPlayerCard(player.asFavorite, width);
    final remove = onRemove;
    if (remove == null) return card;
    return Stack(
      children: [
        // The list beside it already says who is picked.
        ExcludeSemantics(child: card),
        Positioned(
          top: 0,
          right: 0,
          child: DesktopTappable(
            semanticsLabel: 'Remove ${player.name}',
            onPress: () => remove(player),
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Container(
                width: 22,
                height: 22,
                decoration: const BoxDecoration(
                  color: Color(0xC70C0C0E),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.close_rounded,
                  size: 14,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Place extends StatelessWidget {
  const _Place({super.key, required this.width, this.onTap});

  final double width;

  /// For the pointer only: a keyboard is already on its way to the search.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final place = ExcludeSemantics(child: _place());
    if (onTap == null) return place;
    return ClickCursor(
      child: GestureDetector(
        onTap: onTap,
        excludeFromSemantics: true,
        child: place,
      ),
    );
  }

  Widget _place() => Container(
    width: width,
    height: width + 57,
    decoration: BoxDecoration(
      color: const Color(0x2E0C0C0E),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0x66FFFFFF), width: 1.5),
    ),
    child: Icon(
      Icons.favorite_border_rounded,
      size: width * .3,
      color: const Color(0xB3FFFFFF),
    ),
  );
}

class WebSetupSearch extends StatelessWidget {
  const WebSetupSearch({
    super.key,
    required this.controller,
    required this.hint,
    required this.inset,
    required this.onChanged,
    this.focusNode,
  });

  final FocusNode? focusNode;
  final TextEditingController controller;
  final String hint;
  final double inset;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(inset, 0, inset, 8),
    child: FTheme(
      data: context.chessColors.forui,
      child: FTextField(
        controller: controller,
        focusNode: focusNode,
        hint: hint,
        onChange: onChanged,
        autocorrect: false,
      ),
    ),
  );
}

/// One pressable line of a list.
class WebSetupLine extends StatefulWidget {
  const WebSetupLine({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.children,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final List<Widget> children;

  @override
  State<WebSetupLine> createState() => _WebSetupLineState();
}

class _WebSetupLineState extends State<WebSetupLine> {
  bool _over = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return Semantics(
      button: true,
      selected: widget.selected,
      enabled: widget.onTap != null,
      label: widget.label,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: FocusableActionDetector(
        enabled: widget.onTap != null,
        onShowFocusHighlight: (on) => setState(() => _focused = on),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => widget.onTap?.call(),
          ),
          ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
            onInvoke: (_) => widget.onTap?.call(),
          ),
        },
        child: ClickCursor(
          child: MouseRegion(
            onEnter: (_) => setState(() => _over = true),
            onExit: (_) => setState(() => _over = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                constraints: const BoxConstraints(minHeight: 48),
                margin: const EdgeInsets.symmetric(vertical: 1),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color:
                      widget.selected
                          ? colors.accent.withValues(alpha: .13)
                          : _over && widget.onTap != null
                          ? colors.hover
                          : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color:
                        _focused
                            ? colors.accent
                            : widget.selected
                            ? colors.accent.withValues(alpha: .45)
                            : Colors.transparent,
                    width: _focused ? 2 : 1,
                  ),
                ),
                child: Row(children: widget.children),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CountryList extends StatefulWidget {
  const _CountryList({
    super.key,
    required this.selected,
    required this.inset,
    required this.onSelect,
  });

  final String selected;
  final double inset;
  final ValueChanged<String> onSelect;

  @override
  State<_CountryList> createState() => _CountryListState();
}

class _CountryListState extends State<_CountryList> {
  static final _all =
      CountryService().getAll()..sort((a, b) => a.name.compareTo(b.name));

  final _search = TextEditingController();
  final _scroll = DesktopScrollController();
  String _query = '';

  /// Leads the list. It stays there when another one is chosen, so that rows
  /// do not jump under the pointer.
  late String _first = widget.selected;
  bool _chose = false;

  @override
  void didUpdateWidget(_CountryList old) {
    super.didUpdateWidget(old);
    // The reader's country was found after the list opened.
    if (!_chose && old.selected != widget.selected) _first = widget.selected;
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final rows =
        query.isEmpty
            ? [
              for (final country in _all)
                if (country.countryCode == _first) country,
              for (final country in _all)
                if (country.countryCode != _first) country,
            ]
            : [
              for (final country in _all)
                if (country.name.toLowerCase().contains(query) ||
                    country.countryCode.toLowerCase() == query)
                  country,
            ];
    final colors = context.chessColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WebSetupSearch(
          controller: _search,
          hint: 'Search countries',
          inset: widget.inset,
          onChanged: (value) => setState(() => _query = value),
        ),
        Expanded(
          child:
              rows.isEmpty
                  ? WebSetupNothing('No country called “${_query.trim()}”')
                  : ListView.builder(
                    controller: _scroll,
                    padding: EdgeInsets.symmetric(horizontal: widget.inset - 8),
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final country = rows[i];
                      final on = country.countryCode == widget.selected;
                      return WebSetupLine(
                        label: country.name,
                        selected: on,
                        onTap: () {
                          _chose = true;
                          widget.onSelect(country.countryCode);
                        },
                        children: [
                          FederationFlag(
                            federation: country.countryCode,
                            width: 30,
                            height: 20,
                            borderRadius: BorderRadius.circular(3),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              country.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.foreground,
                                fontSize: 15,
                                fontWeight:
                                    on ? FontWeight.w600 : FontWeight.w500,
                              ),
                            ),
                          ),
                          if (on)
                            Icon(
                              Icons.check_rounded,
                              size: 20,
                              color: colors.accent,
                            ),
                        ],
                      );
                    },
                  ),
        ),
      ],
    );
  }
}

class WebSetupPlayerList extends ConsumerStatefulWidget {
  const WebSetupPlayerList({
    super.key,
    required this.country,
    required this.picked,
    required this.inset,
    required this.onToggle,
    this.worldAfter,
    this.counts = true,
    this.searchFocus,
  });

  final String country;
  final List<WebSetupPlayer> picked;
  final double inset;
  final ValueChanged<WebSetupPlayer>? onToggle;

  /// How many of the country's players lead the list, before everyone else by
  /// rating. Null keeps all of them ahead of the world.
  final int? worldAfter;

  /// Says under the list how many are picked.
  final bool counts;
  final FocusNode? searchFocus;

  @override
  ConsumerState<WebSetupPlayerList> createState() => _WebSetupPlayerListState();
}

class _WebSetupPlayerListState extends ConsumerState<WebSetupPlayerList> {
  final _search = TextEditingController();
  final _scroll = DesktopScrollController();
  Timer? _typing;
  String _query = '';

  void _type(String value) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 280), () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  List<WebSetupPlayer> _ordered(List<WebSetupPlayer> rows) {
    final lead = widget.worldAfter;
    if (lead == null || _query.isNotEmpty) return rows;
    return [
      ...rows.take(lead),
      ...rows.skip(lead).toList()
        ..sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0)),
    ];
  }

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ask = (country: widget.country, query: _query);
    final players = ref.watch(webSetupPlayersProvider(ask));
    final full = widget.picked.length >= kWebSetupPlayers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WebSetupSearch(
          controller: _search,
          hint: 'Search any player',
          focusNode: widget.searchFocus,
          inset: widget.inset,
          onChanged: _type,
        ),
        Expanded(
          child: players.when(
            skipLoadingOnReload: true,
            loading:
                () => const Center(
                  child: SizedBox.square(
                    dimension: 20,
                    child: DesktopSpinner(strokeWidth: 2),
                  ),
                ),
            error:
                (_, _) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const WebSetupNothing('The players could not be loaded.'),
                      DesktopDialogButton(
                        label: 'Retry',
                        onPress:
                            () => ref.invalidate(webSetupPlayersProvider(ask)),
                      ),
                    ],
                  ),
                ),
            data: (found) {
              final rows = _ordered(found);
              return rows.isEmpty
                  ? WebSetupNothing('No player called “$_query”')
                  : ListView.builder(
                    controller: _scroll,
                    padding: EdgeInsets.symmetric(horizontal: widget.inset - 8),
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final player = rows[i];
                      final on = widget.picked.any(
                        (p) => p.fideId == player.fideId,
                      );
                      final toggle = widget.onToggle;
                      return WebSetupPlayerLine(
                        player,
                        picked: on,
                        onTap:
                            toggle == null || (full && !on)
                                ? null
                                : () => toggle(player),
                      );
                    },
                  );
            },
          ),
        ),
        if (widget.counts)
          Padding(
            padding: EdgeInsets.fromLTRB(widget.inset, 8, widget.inset, 0),
            child: Semantics(
              liveRegion: true,
              child: Text(
                '${widget.picked.length} of $kWebSetupPlayers picked',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 13,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class WebSetupPlayerLine extends ConsumerWidget {
  const WebSetupPlayerLine(
    this.player, {
    super.key,
    this.note,
    this.live = false,
    required this.picked,
    required this.onTap,
  });

  final WebSetupPlayer player;

  /// How the player is doing, after the rating.
  final String? note;

  /// [note] is about a game being played.
  final bool live;
  final bool picked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.chessColors;
    final dim = onTap == null && !picked;
    final title = player.title ?? '';
    return Opacity(
      opacity: dim ? .5 : 1,
      child: WebSetupLine(
        label: '${picked ? 'Unfollow' : 'Follow'} '
                '$title ${player.name}'
            .replaceAll('  ', ' '),
        selected: picked,
        onTap: onTap,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: PlayerInitialsAvatarCompact(
              photoUrl:
                  ref
                      .watch(playerPhotoProvider(int.tryParse(player.fideId)))
                      .valueOrNull,
              initials: getPlayerInitials(player.name),
              size: 42,
              borderRadius: 21,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      if (title.isNotEmpty)
                        TextSpan(
                          text: '$title ',
                          style: TextStyle(color: colors.highlight),
                        ),
                      TextSpan(text: player.name),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.foreground,
                    fontSize: 15,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Row(
                  spacing: 7,
                  children: [
                    if (player.federation case final federation?)
                      FederationFlag(
                        federation: federation,
                        width: 18,
                        height: 12,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    if (player.rating case final rating?)
                      Text(
                        '$rating',
                        style: TextStyle(
                          color: colors.secondary,
                          fontSize: 13,
                          height: 1.2,
                        ),
                      ),
                    if (note case final note?)
                      Flexible(
                        child: Text(
                          note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: live ? colors.accent : colors.secondary,
                            fontSize: 13,
                            height: 1.2,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            picked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            size: 23,
            color: picked ? colors.accent : colors.secondary,
          ),
        ],
      ),
    );
  }
}

class WebSetupNothing extends StatelessWidget {
  const WebSetupNothing(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: context.chessColors.secondary, fontSize: 14),
      ),
    ),
  );
}

/// The last step's column, centered where there is room.
class _Last extends StatelessWidget {
  const _Last({required this.inset, required this.children});

  final double inset;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder:
        (context, box) => DesktopScrollHost(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: inset),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          ),
        ),
  );
}

TextStyle _lead(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontSize: 21,
  height: 1.25,
  fontWeight: FontWeight.w700,
  letterSpacing: -.2,
);

TextStyle _quiet(BuildContext context) => TextStyle(
  color: context.chessColors.secondary,
  fontSize: 14.5,
  height: 1.45,
);

class _Account extends StatelessWidget {
  const _Account({
    required this.inset,
    required this.players,
    required this.busy,
    required this.onSignIn,
  });

  final double inset;
  final List<WebSetupPlayer> players;
  final bool busy;
  final ValueChanged<DesktopAccountProvider> onSignIn;

  @override
  Widget build(BuildContext context) => _Last(
    inset: inset,
    children: [
      Text(
        players.isEmpty ? 'Create a free account' : 'Keep them, free',
        textAlign: TextAlign.center,
        style: _lead(context),
      ),
      const SizedBox(height: 6),
      Text(
        players.isEmpty
            ? 'It keeps your favorites and games on every device.'
            : 'A free account keeps your players on every device.',
        textAlign: TextAlign.center,
        style: _quiet(context),
      ),
      const SizedBox(height: 22),
      WebSetupSignInButtons(busy: busy, height: 48, onSignIn: onSignIn),
      const SizedBox(height: 10),
      if (busy)
        Text(
          'Finish signing in in the other window.',
          textAlign: TextAlign.center,
          style: _quiet(context).copyWith(fontSize: 13),
        ),
    ],
  );
}

/// Google and Apple, one above the other.
class WebSetupSignInButtons extends StatelessWidget {
  const WebSetupSignInButtons({
    super.key,
    required this.busy,
    required this.onSignIn,
    this.height = 44,
    this.radius = 8,
    this.beside = false,
  });

  final bool busy;
  final ValueChanged<DesktopAccountProvider> onSignIn;
  final double height;
  final double radius;

  /// Side by side, where there is room for both.
  final bool beside;

  @override
  Widget build(BuildContext context) {
    final buttons = _buttons(context);
    return beside
        ? Row(
          spacing: 10,
          children: [for (final button in buttons) Expanded(child: button)],
        )
        : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: buttons,
        );
  }

  List<Widget> _buttons(BuildContext context) => [
    for (final button in [
      SignInWithGoogleButton(
        height: height,
        borderRadius: radius,
        onPressed: busy ? null : () => onSignIn(DesktopAccountProvider.google),
      ),
      SignInWithAppleButton(
        height: height,
        borderRadius: radius,
        onPressed: busy ? null : () => onSignIn(DesktopAccountProvider.apple),
      ),
    ])
      // White buttons, so the light theme needs their edge.
      DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border:
              context.chessColors.isLight
                  ? Border.all(color: const Color(0xFFC3D0D9))
                  : null,
        ),
        // Their titles are part of the providers' marks and do not wrap.
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.1,
          child: LayoutBuilder(
            builder:
                (_, box) =>
                    box.maxWidth < 280
                        ? FittedBox(child: SizedBox(width: 280, child: button))
                        : button,
          ),
        ),
      ),
  ];
}

/// The phone app sends the alerts, so an account is shown the way there.
class _PhoneApp extends StatelessWidget {
  const _PhoneApp({
    required this.inset,
    required this.players,
    required this.full,
    required this.code,
  });

  final double inset;
  final List<WebSetupPlayer> players;
  final bool full;

  /// Shows the code to scan with a phone.
  final bool code;

  @override
  Widget build(BuildContext context) => _Last(
    inset: inset,
    children: [
      Text(
        full
            ? 'You already follow $kFreeFavoriteLimit players'
            : players.isEmpty
            ? 'Take it with you'
            : 'Know when they play',
        textAlign: TextAlign.center,
        style: _lead(context),
      ),
      const SizedBox(height: 6),
      Text(
        full
            ? 'That is all a free account holds, so your new picks were not '
                'all added. You can change them in Favorites.'
            : players.isEmpty
            ? 'Follow live games in the phone app. '
                'Sign in there with the same account.'
            : 'The phone app tells you the moment your players start a game. '
                'Sign in there with the same account.',
        textAlign: TextAlign.center,
        style: _quiet(context),
      ),
      const SizedBox(height: 18),
      if (code) ...[
        Center(
          child: Semantics(
            label: 'Code to scan with a phone: chessever.com/app',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.asset(
                'assets/site_pages/app-qr.png',
                width: 132,
                height: 132,
                filterQuality: FilterQuality.none,
                excludeFromSemantics: true,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Scan with your phone',
          textAlign: TextAlign.center,
          style: _quiet(context).copyWith(fontSize: 13),
        ),
        const SizedBox(height: 14),
      ],
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final (icon, name, url) in const [
            (
              'assets/marketing/store-apple.svg',
              'App Store',
              mobileAppStoreUrl,
            ),
            (
              'assets/marketing/store-play.svg',
              'Google Play',
              mobileGooglePlayUrl,
            ),
          ])
            _Store(icon: icon, name: name, url: url),
        ],
      ),
    ],
  );
}

class _Store extends StatelessWidget {
  const _Store({required this.icon, required this.name, required this.url});

  final String icon;
  final String name;
  final String url;

  @override
  Widget build(BuildContext context) {
    final ink = context.chessColors.foreground;
    return FTheme(
      data: context.chessColors.forui,
      child: FButton(
        mainAxisSize: MainAxisSize.min,
        style: desktopDialogButtonStyle(
          context,
          tone: DesktopDialogButtonTone.secondary,
          radius: 20,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        ),
        onPress: () => unawaited(launchDesktopWebUrl(Uri.parse(url))),
        prefix: SvgPicture.asset(
          icon,
          width: 17,
          height: 17,
          colorFilter: ColorFilter.mode(ink, BlendMode.srcIn),
        ),
        child: Text(
          name,
          style: TextStyle(
            color: ink,
            fontSize: 14,
            height: 1.25,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
