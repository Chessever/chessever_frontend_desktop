import 'dart:async';

import 'package:flutter/widgets.dart';

/// Mirrors seasonal-skin.ts and premium-offer.ts on chessever.com.
/// Both Central time cutoffs fall on the following day in UTC.
enum HolidayPhase {
  before,
  sale,
  gift,
  ended;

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

/// Keep the shell mounted when a long-running game crosses a cutoff.
class HolidayStripLayout extends StatefulWidget {
  const HolidayStripLayout({
    super.key,
    required this.child,
    this.now = DateTime.now,
    this.buildStrip = _webStrip,
  });

  final Widget child;
  final DateTime Function() now;
  final Widget Function(HolidayPhase) buildStrip;

  static Widget _webStrip(HolidayPhase phase) => HtmlElementView.fromTagName(
    key: ValueKey(phase),
    tagName: 'holiday-${phase.name}',
  );

  @override
  State<HolidayStripLayout> createState() => _HolidayStripLayoutState();
}

class _HolidayStripLayoutState extends State<HolidayStripLayout> {
  late HolidayPhase _phase;
  late final AppLifecycleListener _listener;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onResume: _refresh);
    _schedule();
  }

  void _refresh() => setState(_schedule);

  void _schedule() {
    _timer?.cancel();
    final now = widget.now();
    _phase = HolidayPhase.at(now);
    final next = _phase.next;
    if (next == null) return;
    // Browser timeouts use signed 32-bit milliseconds.
    final delay = next.difference(now);
    const maxDelay = Duration(days: 24);
    _timer = Timer(delay > maxDelay ? maxDelay : delay, _refresh);
  }

  @override
  void dispose() {
    _listener.dispose();
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_phase == HolidayPhase.sale || _phase == HolidayPhase.gift)
        SizedBox(height: 36, child: widget.buildStrip(_phase)),
      Expanded(key: const ValueKey('workspace'), child: widget.child),
    ],
  );
}
