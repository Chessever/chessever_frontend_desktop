import 'dart:async';
import 'dart:convert';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:http/http.dart' as http;

import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/mobile_store_links.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_icon.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/svg_asset.dart';
import 'package:chessever/web/app_offer_stub.dart'
    if (dart.library.js_interop) 'package:chessever/web/app_offer_web.dart'
    as browser;
import 'package:chessever/web/web_mount.dart';

typedef AppStoreRatings = ({double? ios, double? android});

enum PhoneAppMessage {
  better('better_in_app', 'Better in the app'),
  // Keep the last phrase together when narrow screens need two lines.
  alerts('favorite_alerts', 'Get alerts when favorites\u00a0play'),
  smoother('smoother_live_chess', 'Live chess, even\u00a0smoother'),
  moves('never_miss_move', 'Never miss a move');

  const PhoneAppMessage(this.id, this.label);
  final String id;
  final String label;

  // Distribute first impressions across all four messages. A returning
  // visitor advances only after actually seeing the previous message.
  static PhoneAppMessage next(String? previous) {
    final last = values.indexWhere((message) => message.id == previous);
    return values[last < 0
        ? Random().nextInt(values.length)
        : (last + 1) % values.length];
  }
}

Future<AppStoreRatings> loadAppRatings() async {
  final uri = Uri.base.resolve(
    webBrowserPath('/_rankings/app-ratings', webMountPath),
  );
  final response = await http.get(uri).timeout(const Duration(seconds: 5));
  if (response.statusCode != 200) return (ios: null, android: null);
  final data = jsonDecode(response.body) as Map<String, dynamic>;
  double? score(Object? value) =>
      value is num && value >= 1 && value <= 5 ? value.toDouble() : null;
  return (ios: score(data['ios']), android: score(data['android']));
}

Uri? mobileAppDestination(TargetPlatform platform) => switch (platform) {
  TargetPlatform.iOS => Uri.parse(mobileAppStoreUrl),
  TargetPlatform.android => Uri.parse(mobileGooglePlayUrl),
  _ => null,
};

bool appOfferPage(TabKind? kind) => switch (kind) {
  TabKind.tournaments ||
  TabKind.events ||
  TabKind.eventDetail ||
  TabKind.tournamentDetail ||
  TabKind.rankings ||
  TabKind.playerProfile => true,
  _ => false,
};

/// One invitation per browsing session. Home and regular pages have different
/// docks, but share one clock, one decision and one pair of rating requests.
class PhoneAppOfferHost extends StatefulWidget {
  const PhoneAppOfferHost({
    super.key,
    required this.page,
    required this.child,
    this.canShow = browser.canOfferApp,
    this.snooze = browser.snoozeAppOffer,
    this.ratings = loadAppRatings,
    this.openStore = launchDesktopAttachmentWebsite,
    this.now = DateTime.now,
    this.lastMessage = browser.lastAppMessage,
    this.rememberMessage = browser.rememberAppMessage,
    this.track = browser.trackAppOffer,
  });

  // Null when the user is signed in, playing, typing, in chat or on desktop.
  final TabKind? page;
  final Widget child;
  final bool Function(DateTime) canShow;
  final void Function(DateTime) snooze;
  final Future<AppStoreRatings> Function() ratings;
  final Future<bool> Function(Uri) openStore;
  final DateTime Function() now;
  final String? Function() lastMessage;
  final void Function(String) rememberMessage;
  final void Function(String event, String variant, String platform) track;

  static PhoneAppBanner? bannerOf(BuildContext context, {required bool home}) {
    final offer = context.dependOnInheritedWidgetOfExactType<_Offer>();
    return offer?.home == home ? offer?.banner : null;
  }

  @override
  State<PhoneAppOfferHost> createState() => _PhoneAppOfferHostState();
}

class _PhoneAppOfferHostState extends State<PhoneAppOfferHost>
    with WidgetsBindingObserver {
  static const _dwell = Duration(seconds: 45);
  static const _idle = Duration(seconds: 1);
  Duration _remaining = _dwell;
  Timer? _timer;
  DateTime? _started;
  DateTime? _lastScroll;
  bool _busy = false;
  bool _eligible = false;
  bool _finished = false;
  PhoneAppMessage? _message;
  bool _opening = false;
  AppStoreRatings _scores = (ios: null, android: null);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(PhoneAppOfferHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted) setState(_update);
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _update() {
    if (_finished) return;
    final size = MediaQuery.sizeOf(context);
    final eligible =
        widget.page != null &&
        appOfferPage(widget.page) &&
        mobileAppDestination(defaultTargetPlatform) != null &&
        size.height >= 560 &&
        size.width >= 310 &&
        size.height > size.width &&
        MediaQuery.viewInsetsOf(context).bottom == 0 &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        ModalRoute.isCurrentOf(context) != false;
    if (_eligible == eligible) return;
    _eligible = eligible;
    if (!eligible) {
      _timer?.cancel();
      if (_message != null) {
        _finished = true;
        _message = null;
      }
      final start = _started;
      if (start != null) _remaining -= widget.now().difference(start);
      _started = null;
      return;
    }
    if (_busy) return;
    if (!widget.canShow(widget.now())) {
      _finished = true;
      return;
    }
    _started = widget.now();
    _timer = Timer(_remaining, _prepare);
  }

  Future<void> _prepare() async {
    _busy = true;
    _started = null;
    _remaining = Duration.zero;
    try {
      _scores = await widget.ratings();
    } catch (_) {
      // The offer is useful even when neither store publishes a score.
    }
    if (!mounted) return;
    _busy = false;
    _showWhenIdle();
  }

  bool _scroll(ScrollNotification event) {
    if (!_finished &&
        _message == null &&
        _eligible &&
        (event is ScrollUpdateNotification || event is ScrollEndNotification)) {
      _lastScroll = widget.now();
    }
    return false;
  }

  void _showWhenIdle() {
    if (!mounted || !_eligible || _finished) return;
    final now = widget.now();
    if (_lastScroll case final last?) {
      final wait = _idle - now.difference(last);
      if (wait > Duration.zero) {
        _timer = Timer(wait, _showWhenIdle);
        return;
      }
    }
    // Another tab may have displayed or dismissed it during the delay.
    if (!widget.canShow(now)) {
      _finished = true;
      return;
    }
    final message = PhoneAppMessage.next(widget.lastMessage());
    setState(() => _message = message);
    widget.snooze(now.add(const Duration(days: 1)));
    widget.rememberMessage(message.id);
    _track('impression');
    if (!MediaQuery.accessibleNavigationOf(context)) {
      _timer = Timer(const Duration(seconds: 22), _finish);
    }
  }

  void _track(String event) {
    final message = _message;
    if (message == null) return;
    widget.track(
      event,
      message.id,
      defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
    );
  }

  void _finish() {
    _timer?.cancel();
    setState(() {
      _message = null;
      _finished = true;
    });
  }

  void _close() {
    widget.snooze(widget.now().add(const Duration(days: 7)));
    _track('dismiss');
    _finish();
  }

  Future<void> _open() async {
    if (_opening) return;
    final link = mobileAppDestination(defaultTargetPlatform);
    if (link == null) return;
    _opening = true;
    _track('click');
    // Keep the launch in the tap callback for the mobile browser.
    var opened = false;
    try {
      opened = await widget.openStore(link);
    } catch (_) {}
    if (!mounted) return;
    _opening = false;
    if (!opened) {
      showDesktopToast(context, "Couldn't open the store.", error: true);
      return;
    }
    widget.snooze(widget.now().add(const Duration(days: 7)));
    _finish();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _scroll,
        child: _Offer(
          home: widget.page == TabKind.tournaments,
          banner: switch (_message) {
            final message? => PhoneAppBanner(
              message: message,
              scores: _scores,
              onGet: _open,
              onClose: _close,
            ),
            null => null,
          },
          child: widget.child,
        ),
      );
}

class _Offer extends InheritedWidget {
  const _Offer({
    required this.banner,
    required this.home,
    required super.child,
  });
  final PhoneAppBanner? banner;
  final bool home;
  @override
  bool updateShouldNotify(_Offer oldWidget) =>
      banner != oldWidget.banner || home != oldWidget.home;
}

class PhoneAppOfferSlot extends StatelessWidget {
  const PhoneAppOfferSlot({super.key, required this.home});
  final bool home;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration:
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 210),
    alignment: Alignment.topCenter,
    curve: Curves.easeOutCubic,
    child:
        PhoneAppOfferHost.bannerOf(context, home: home) ??
        const SizedBox(width: double.infinity, height: 0),
  );
}

/// Compact, in-flow companion to the phone dock. The two ratings are
/// independent so a missing store never gets a placeholder score.
class PhoneAppBanner extends StatelessWidget {
  const PhoneAppBanner({
    super.key,
    required this.message,
    required this.scores,
    required this.onGet,
    required this.onClose,
  });
  final PhoneAppMessage message;
  final AppStoreRatings scores;
  final VoidCallback onGet;
  final VoidCallback onClose;

  static bool _stack(BuildContext context, double width) =>
      MediaQuery.textScalerOf(context).scale(14) > 15.5 || width < 292;

  // The floating Home dock needs more room when the call to action
  // wraps onto a second row. Other pages lay the banner out in flow.
  static double clearance(BuildContext context) =>
      _stack(context, MediaQuery.sizeOf(context).width - 24)
          ? 80 + MediaQuery.textScalerOf(context).scale(60)
          : 100;
  static const _radius = BorderRadius.all(Radius.circular(20));

  @override
  Widget build(BuildContext context) {
    final phone = defaultTargetPlatform == TargetPlatform.iOS;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 5),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 448),
        child: LayoutBuilder(
          builder: (context, box) {
            final small = box.maxWidth < 360;
            final stack = _stack(context, box.maxWidth);
            final mark = Container(
              width: small ? 40 : 50,
              height: small ? 40 : 50,
              padding: EdgeInsets.all(small ? 7 : 8),
              decoration: BoxDecoration(
                color: const Color(0xff0b141a),
                borderRadius: BorderRadius.circular(small ? 12 : 14),
                border: Border.all(color: const Color(0x504ad9ff)),
                boxShadow: const [
                  BoxShadow(color: Color(0x280fb4e5), blurRadius: 16),
                ],
              ),
              child: Image.asset(
                'assets/pngs/chessever-logo-mark.png',
                excludeFromSemantics: true,
              ),
            );
            final ratings = Wrap(
              spacing: small ? 7 : 12,
              runSpacing: 3,
              children: [
                if (scores.ios case final value?)
                  _Rating('apple', 'App Store', value),
                if (scores.android case final value?)
                  _Rating('play', 'Google Play', value),
              ],
            );
            final hasScores = scores.ios != null || scores.android != null;
            final get = DesktopTappable(
              key: const ValueKey('phone-get-app'),
              onPress: onGet,
              semanticsLabel:
                  phone
                      ? 'Get ChessEver on the App Store'
                      : 'Get ChessEver on Google Play',
              borderRadius: BorderRadius.circular(20),
              child: ExcludeSemantics(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Center(
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 36),
                      padding: EdgeInsets.symmetric(
                        horizontal: small ? 9 : 15,
                        vertical: 6,
                      ),
                      decoration: const BoxDecoration(
                        borderRadius: _radius,
                        gradient: LinearGradient(
                          colors: [Color(0xff54ddfa), Color(0xff15bce9)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: const Center(
                        child: Text(
                          'Get app',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xff07151d),
                            fontFamily: 'Geist',
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            final close = DesktopTappable(
              key: const ValueKey('phone-close-app-offer'),
              onPress: onClose,
              semanticsLabel: 'Dismiss app suggestion',
              borderRadius: BorderRadius.circular(22),
              child: SizedBox.square(
                dimension: 44,
                child: Center(
                  child: Icon(
                    FIcons.x,
                    size: 18,
                    color: context.chessColors.secondary,
                  ),
                ),
              ),
            );
            return DecoratedBox(
              decoration: const BoxDecoration(
                borderRadius: _radius,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xff123445),
                    Color(0xff19232c),
                    Color(0xff201f25),
                  ],
                  stops: [0, .54, 1],
                ),
                border: Border.fromBorderSide(
                  BorderSide(color: Color(0x504fa7c6)),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Color(0x50000000),
                    blurRadius: 12,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: _radius,
                child: CustomPaint(
                  painter: const _BoardLight(),
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: small ? 10 : 13,
                      top: 10,
                      bottom: 10,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            mark,
                            SizedBox(width: small ? 8 : 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text.rich(
                                    TextSpan(
                                      text: 'Chess',
                                      children: [
                                        TextSpan(
                                          text: 'Ever',
                                          style: TextStyle(
                                            color: Color(0xff44d7ff),
                                          ),
                                        ),
                                      ],
                                    ),
                                    style: TextStyle(
                                      fontFamily: 'Geist',
                                      fontWeight: FontWeight.w800,
                                      fontSize: 17,
                                      letterSpacing: -.6,
                                      height: 1.16,
                                      color: context.chessColors.foreground,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    message.label,
                                    style: const TextStyle(
                                      color: Color(0xffd9e3e8),
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      height: 1.24,
                                    ),
                                  ),
                                  if (!stack && hasScores) ...[
                                    const SizedBox(height: 6),
                                    ratings,
                                  ],
                                ],
                              ),
                            ),
                            if (!stack) ...[const SizedBox(width: 4), get],
                            close,
                          ],
                        ),
                        if (stack)
                          Padding(
                            padding: const EdgeInsets.only(right: 12, top: 6),
                            child: Row(
                              children: [
                                Expanded(child: ratings),
                                const SizedBox(width: 6),
                                Flexible(child: get),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Rating extends StatelessWidget {
  const _Rating(this.asset, this.label, this.score);
  final String asset, label;
  final double score;
  @override
  Widget build(BuildContext context) {
    final value = score.toStringAsFixed(1);
    return Semantics(
      label: 'US $label rating $value out of 5',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DesktopIcon('assets/marketing/store-$asset.svg', size: 14),
            const SizedBox(width: 4),
            Text(
              value,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontFamily: 'Geist',
                fontSize: 12,
                height: 1.15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 3),
            const DesktopIcon(
              SvgAsset.starFilledIcon,
              size: 12,
              color: Color(0xffffcc65),
            ),
          ],
        ),
      ),
    );
  }
}

class _BoardLight extends CustomPainter {
  const _BoardLight();
  @override
  void paint(Canvas canvas, Size size) {
    final brush = Paint();
    const square = 17.0;
    canvas.translate(-18, 4);
    canvas.rotate(-.20);
    for (var col = 0; col < 7; col++) {
      brush.color = kPrimaryColor.withValues(alpha: (7 - col) * .017);
      for (var row = 0; row < 8; row++) {
        if ((row + col).isEven) {
          canvas.drawRect(
            Rect.fromLTWH(col * square, row * square, square, square),
            brush,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_BoardLight oldDelegate) => false;
}
