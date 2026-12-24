import 'package:chessever/web/web_analytics.dart';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

const _dismissedKey = 'chessever:holiday-strip:2026:dismissed';
bool _dismissed = false;

/// The season's one off switch: `chessever-season` in web/index.html.
final bool _switchOn =
    web.document
        .querySelector('meta[name="chessever-season"]')
        ?.getAttribute('content') !=
    'off';

bool seasonSwitchOn() => _switchOn;

bool isDismissed() {
  try {
    return _dismissed || web.window.localStorage.getItem(_dismissedKey) == '1';
  } catch (_) {
    return _dismissed;
  }
}

void saveDismissal() {
  _dismissed = true;
  try {
    web.window.localStorage.setItem(_dismissedKey, '1');
  } catch (_) {
    // Keep the dismissal for this page when browser storage is unavailable.
  }
}

/// Wires the strip's close button and links. A plain click on a Premium or
/// gift link opens that page in the app ([openInApp] returns true) instead
/// of reloading the site; a modified or middle click keeps the browser's
/// own behavior (new tab, new window), and crawlers still read the href.
void bindStrip(
  Object element, {
  required void Function() dismiss,
  required bool Function(String href) openInApp,
}) {
  final root = (element as web.HTMLElement).shadowRoot;
  WebEvent.promotionView.track(WebPlacement.promotion);
  root?.addEventListener(
    'click',
    ((web.MouseEvent event) {
      final target = event.target;
      if (!target.isA<web.Element>()) return;
      final link = (target as web.Element).closest('a');
      if (link == null) return;
      WebEvent.promotionClick.track(WebPlacement.promotion);
      if (event.defaultPrevented ||
          event.button != 0 ||
          event.metaKey ||
          event.ctrlKey ||
          event.shiftKey ||
          event.altKey) {
        return;
      }
      final href = (link as web.HTMLAnchorElement).href;
      if (openInApp(href)) event.preventDefault();
    }).toJS,
  );
  final button = root?.querySelector('.site-season__close');
  button?.addEventListener('click', ((web.Event _) => dismiss()).toJS);
}

/// While a dialog or sheet is drawn over the strip, the browser would still
/// send taps in the strip's box to the strip (a platform view sits above
/// Flutter's input layer). Inert, it lets them through to Flutter, and the
/// keyboard skips it.
void setCovered(Object element, bool covered) {
  final host = element as web.HTMLElement;
  host.inert = covered;
  host.style.pointerEvents = covered ? 'none' : '';
}
