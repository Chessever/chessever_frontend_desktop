import 'dart:js_interop';

import 'package:web/web.dart' as web;

const _dismissedKey = 'chessever:holiday-strip:2026:dismissed';
bool _dismissed = false;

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

void bindDismissButton(Object element, void Function() dismiss) {
  final button = (element as web.HTMLElement).shadowRoot?.querySelector(
    '.site-season__close',
  );
  button?.addEventListener('click', ((web.Event _) => dismiss()).toJS);
}
