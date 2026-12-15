import 'dart:async';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// One foreground directory selection per shell. Nothing identifying the tab,
/// event or game leaves the app.
final eventBoardTimingProvider = Provider<EventBoardTiming>((ref) {
  final timing = EventBoardTiming._(
    (id) => ref.read(desktopTabsProvider).activeId == id,
  );
  ref.listen(desktopTabsProvider.select((state) => state.activeId), (_, _) {
    timing._cancel();
  });
  ref.listen(eventLocationByTabProvider, (previous, next) {
    final id = timing._tabId;
    if (id == null || previous?[id] == next[id]) return;
    // The default Games response updates /events/<slug> to /games. Keep that
    // same selection, but never count a later choice of another tab or round.
    final before = previous?[id];
    if (before != null &&
        before.section == null &&
        next[id] == selectEventSection(before, EventSection.games)) {
      return;
    }
    timing._cancel();
  });
  ref.onDispose(timing._cancel);
  return timing;
});

class EventBoardTiming {
  EventBoardTiming._(this._active);

  final bool Function(String) _active;
  String? _tabId;
  AppLifecycleListener? _visibility;
  Timer? _expiry;
  bool _hasDetails = false;
  bool _scheduled = false;

  bool isPending(String tabId) => _tabId == tabId;

  void start(String tabId) {
    _cancel();
    if (!_active(tabId) || !WebBoardSignal.start.send()) return;
    _tabId = tabId;
    _visibility = AppLifecycleListener(onHide: _cancel);
    // Events with no available boards must not leave a sample open forever.
    _expiry = Timer(const Duration(minutes: 1), _cancel);
  }

  void cancel(String tabId) {
    if (_tabId == tabId) _cancel();
  }

  void detailsReady(String tabId) {
    if (_tabId != tabId || _hasDetails) return;
    _hasDetails = true;
    if (!WebBoardSignal.details.send()) _cancel();
  }

  void detailFailed(String tabId, {required bool timedOut}) {
    if (_tabId != tabId || _hasDetails || _scheduled) return;
    _finish(
      timedOut ? WebBoardSignal.detailTimeout : WebBoardSignal.detailError,
    );
  }

  void boardBuilt(String tabId) {
    if (_tabId != tabId || _scheduled) return;
    _scheduled = true;
    // A new tap can reuse even the same tab before this frame completes.
    final selection = _visibility;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_visibility != selection) return;
      _finish(_active(tabId) ? WebBoardSignal.ready : WebBoardSignal.cancel);
    });
  }

  void _cancel() => _finish(WebBoardSignal.cancel);

  void _finish(WebBoardSignal signal) {
    if (_tabId == null) return;
    _tabId = null;
    _hasDetails = false;
    _scheduled = false;
    _expiry?.cancel();
    _expiry = null;
    _visibility?.dispose();
    _visibility = null;
    signal.send();
  }
}
