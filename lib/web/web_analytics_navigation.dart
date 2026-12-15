import 'package:chessever/web/web_analytics_stub.dart'
    if (dart.library.js_interop) 'package:chessever/web/web_analytics_web.dart';

typedef WebAnalyticsBoard = ({String? game, String? selection});

/// Keep private tab and game identity here. The bridge receives only a fixed
/// instruction to align, compare sanitized routes, or count a new selection.
class WebAnalyticsNavigation {
  WebAnalyticsNavigation({void Function(String, String) send = sendWebEvent})
    : _send = send;

  final void Function(String, String) _send;
  ({String? tab, WebAnalyticsBoard? board})? _previous;

  void reset() => _previous = null;

  void record({
    required String? tab,
    required WebAnalyticsBoard? board,
    bool silent = false,
  }) {
    final previous = _previous;
    _previous = (tab: tab, board: board);
    if (previous == null || silent) {
      // Initial load was counted by the document. Also absorb redirects.
      _send('page_view', 'sync');
    } else if (previous.tab != tab ||
        (board != null && previous.board != board)) {
      _send('page_view', 'new');
    } else {
      // Moving or flipping on the same board can change the address.
      _send('page_view', board == null ? 'navigate' : 'sync');
    }
  }
}
