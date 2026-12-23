import 'package:chessever/web/web_analytics.dart';
import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/shell/compact_web_layout.dart';

import 'holiday_strip_stub.dart'
    if (dart.library.js_interop) 'holiday_strip_web.dart'
    as browser;

/// Mirrors seasonal-skin.ts and premium-offer.ts on chessever.com.
/// Both Central time cutoffs fall on the following day in UTC.
/// web/index.html shows the same strip before the app boots: keep its
/// dates and dismissal key in step with these.
enum HolidayPhase {
  before,
  sale,
  gift,
  ended;

  /// The sale's code: 27% off the first monthly or annual payment and off
  /// gifts, never Lifetime. Checkout is asked to apply it while [sale] runs.
  static const saleCode = 'HOLIDAYS27';

  static final start = DateTime.utc(2026, 12);
  static final saleEnd = DateTime.utc(2027, 1, 1, 5, 59);
  static final end = DateTime.utc(2027, 1, 8, 5, 59);

  static HolidayPhase at(DateTime now) {
    if (now.isBefore(start)) return before;
    if (now.isBefore(saleEnd)) return sale;
    if (now.isBefore(end)) return gift;
    return ended;
  }

  DateTime? get next => switch (this) {
    before => start,
    sale => saleEnd,
    gift => end,
    ended => null,
  };
}

/// Whether the site wears its winter look at [now]: the strip, the snow, the
/// night on the gift and Premium pages. It starts and ends with the season,
/// and `chessever-season` in web/index.html turns all of it off at once.
/// Prices and the sale never depend on it.
bool seasonLookOn(DateTime now) =>
    browser.seasonSwitchOn() &&
    switch (HolidayPhase.at(now)) {
      HolidayPhase.sale || HolidayPhase.gift => true,
      HolidayPhase.before || HolidayPhase.ended => false,
    };

/// The holidays turn into New Year on December 29, where the visitor is. The
/// strip in web/index.html and the gift card's front change on the same day.
bool newYearLookOn(DateTime now) {
  final here = now.toLocal();
  return seasonLookOn(now) &&
      (here.month == 1 || (here.month == 12 && here.day >= 29));
}

/// Builds with the season's look on or off, and turns it off by itself on a
/// page left open past the season's end.
class SeasonBuilder extends StatefulWidget {
  const SeasonBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, bool on) builder;

  @override
  State<SeasonBuilder> createState() => _SeasonBuilderState();
}

class _SeasonBuilderState extends State<SeasonBuilder> {
  Timer? _end;
  late bool _on;

  @override
  void initState() {
    super.initState();
    _check();
  }

  void _check() {
    final now = DateTime.now();
    _on = seasonLookOn(now);
    if (!_on) return;
    final left = HolidayPhase.end.difference(now);
    // Browser timeouts use signed 32-bit milliseconds.
    const longest = Duration(days: 24);
    _end = Timer(left > longest ? longest : left, () => setState(_check));
  }

  @override
  void dispose() {
    _end?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _on);
}

/// The strip's height on a wide window.
const double kHolidayStripHeight = 36;

/// The strip's height in the browser's touch layout: tall enough that its
/// links and close button give a finger a 44 px target (strip.css).
const double kCompactHolidayStripHeight = 44;

/// Website paths the strip links to that the app shows itself.
const Set<String> _inAppStripPaths = {'/premium', '/gift'};

/// Whether a link from the strip names a page the app opens in place
/// (chessever.com/premium, /gift) instead of loading the site again.
bool isInAppHolidayStripLink(Uri uri) {
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'https' && scheme != 'http') return false;
  final host = uri.host.toLowerCase();
  if (host != 'chessever.com' && host != 'www.chessever.com') return false;
  final path =
      uri.path.length > 1 && uri.path.endsWith('/')
          ? uri.path.substring(0, uri.path.length - 1)
          : uri.path;
  return _inAppStripPaths.contains(path) && !uri.hasQuery;
}

/// Keep the shell mounted when a long-running game crosses a cutoff.
class HolidayStripLayout extends StatefulWidget {
  const HolidayStripLayout({
    super.key,
    required this.child,
    this.now = DateTime.now,
    this.buildStrip,
    this.isDismissed = browser.isDismissed,
    this.saveDismissal = browser.saveDismissal,
    this.modalDepth,
    this.openLink,
  });

  final Widget child;
  final DateTime Function() now;

  /// Draws the strip; the browser's HTML strip when null.
  final Widget Function(HolidayPhase, VoidCallback)? buildStrip;
  final bool Function() isDismissed;
  final VoidCallback saveDismissal;

  /// How many dialogs, sheets and menus the app's navigator has open. The
  /// HTML strip is a platform view: the browser hands it every tap inside
  /// its box, even where a sheet is drawn over it, so it stops taking input
  /// while this is above zero.
  final ValueListenable<int>? modalDepth;

  /// Opens a chessever.com page from the strip inside the app (Premium,
  /// Gift Premium). Without it the strip's links load the website.
  final void Function(Uri)? openLink;

  @override
  State<HolidayStripLayout> createState() => _HolidayStripLayoutState();
}

class _HolidayStripLayoutState extends State<HolidayStripLayout> {
  late HolidayPhase _phase;
  late bool _dismissed;
  late final AppLifecycleListener _listener;
  final ValueNotifier<bool> _covered = ValueNotifier<bool>(false);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _dismissed = widget.isDismissed();
    _listener = AppLifecycleListener(onResume: _refresh);
    widget.modalDepth?.addListener(_syncCovered);
    _syncCovered();
    _schedule();
  }

  @override
  void didUpdateWidget(HolidayStripLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.modalDepth != widget.modalDepth) {
      oldWidget.modalDepth?.removeListener(_syncCovered);
      widget.modalDepth?.addListener(_syncCovered);
      _syncCovered();
    }
  }

  void _syncCovered() => _covered.value = (widget.modalDepth?.value ?? 0) > 0;

  void _refresh() => setState(_schedule);

  void _schedule() {
    _timer?.cancel();
    final now = widget.now();
    _phase = HolidayPhase.at(now);
    if (_dismissed) return;
    final next = _phase.next;
    if (next == null) return;
    // Browser timeouts use signed 32-bit milliseconds.
    final delay = next.difference(now);
    const maxDelay = Duration(days: 24);
    _timer = Timer(delay > maxDelay ? maxDelay : delay, _refresh);
  }

  void _dismiss() {
    WebEvent.promotionDismiss.track(WebPlacement.promotion);
    _timer?.cancel();
    setState(() => _dismissed = true);
    widget.saveDismissal();
  }

  /// Takes a plain click on a strip link the app can show itself.
  bool _openInApp(String href) {
    final open = widget.openLink;
    final uri = Uri.tryParse(href);
    if (open == null || uri == null || !isInAppHolidayStripLink(uri)) {
      return false;
    }
    open(uri);
    return true;
  }

  @override
  void dispose() {
    widget.modalDepth?.removeListener(_syncCovered);
    _covered.dispose();
    _listener.dispose();
    _timer?.cancel();
    super.dispose();
  }

  Widget _strip() =>
      widget.buildStrip?.call(_phase, _dismiss) ??
      _BrowserHolidayStrip(
        key: ValueKey(_phase),
        phase: _phase,
        dismiss: _dismiss,
        openInApp: _openInApp,
        covered: _covered,
      );

  @override
  Widget build(BuildContext context) {
    final shown =
        !_dismissed &&
        browser.seasonSwitchOn() &&
        (_phase == HolidayPhase.sale || _phase == HolidayPhase.gift);
    final height =
        isCompactWebLayout(context)
            ? kCompactHolidayStripHeight
            : kHolidayStripHeight;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (shown)
          // The strip is the page's top edge: it keeps clear of a notch or
          // rounded corner, and the shell below no longer needs to.
          DecoratedBox(
            decoration: const BoxDecoration(color: Color(0xff0e171d)),
            child: SafeArea(
              bottom: false,
              child: SizedBox(height: height, child: _strip()),
            ),
          ),
        Expanded(
          key: const ValueKey('workspace'),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: shown,
            child: widget.child,
          ),
        ),
      ],
    );
  }
}

/// The HTML strip (web/index.html templates, web/holiday/strip.css) as a
/// platform view, made inert while a dialog or sheet covers it.
class _BrowserHolidayStrip extends StatefulWidget {
  const _BrowserHolidayStrip({
    super.key,
    required this.phase,
    required this.dismiss,
    required this.openInApp,
    required this.covered,
  });

  final HolidayPhase phase;
  final VoidCallback dismiss;
  final bool Function(String href) openInApp;
  final ValueListenable<bool> covered;

  @override
  State<_BrowserHolidayStrip> createState() => _BrowserHolidayStripState();
}

class _BrowserHolidayStripState extends State<_BrowserHolidayStrip> {
  Object? _element;

  @override
  void initState() {
    super.initState();
    widget.covered.addListener(_applyCovered);
  }

  @override
  void didUpdateWidget(_BrowserHolidayStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.covered != widget.covered) {
      oldWidget.covered.removeListener(_applyCovered);
      widget.covered.addListener(_applyCovered);
      _applyCovered();
    }
  }

  void _applyCovered() {
    final element = _element;
    if (element != null) browser.setCovered(element, widget.covered.value);
  }

  @override
  void dispose() {
    widget.covered.removeListener(_applyCovered);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'holiday-${widget.phase.name}',
    onElementCreated: (element) {
      _element = element;
      browser.bindStrip(
        element,
        dismiss: () => widget.dismiss(),
        openInApp: (href) => widget.openInApp(href),
      );
      _applyCovered();
    },
  );
}
