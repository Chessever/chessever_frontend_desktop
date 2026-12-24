import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'package:chessever/web/phone_image_cache.dart';

/// Whether a second of engine work goes unnoticed here: not on phones and
/// tablets, small computers, or with Save-Data on (the engine is a download).
bool reportPreviewEngineAllowed() {
  try {
    final navigator = web.window.navigator;
    if (isTouchFirstBrowser(
      coarsePrimaryPointer: web.window.matchMedia('(pointer: coarse)').matches,
      userAgent: navigator.userAgent,
      maxTouchPoints: navigator.maxTouchPoints,
    )) {
      return false;
    }
    final hints = navigator as JSObject;
    final connection = hints['connection'];
    if (connection.isA<JSObject>()) {
      final saveData = (connection as JSObject)['saveData'];
      if (saveData.isA<JSBoolean>() && (saveData as JSBoolean).toDart) {
        return false;
      }
    }
    // Only Chromium tells; elsewhere the core count decides alone.
    final memory = hints['deviceMemory'];
    if (memory.isA<JSNumber>() && (memory as JSNumber).toDartDouble < 4) {
      return false;
    }
    return navigator.hardwareConcurrency >= 4;
  } catch (_) {
    return false;
  }
}

Future<bool>? _switchedOff;

/// Asks the site's Worker once per page whether previews are switched off
/// (`docs/agents/web.md`). No clear answer means on.
Future<bool> reportPreviewSwitchedOff() => _switchedOff ??= _askSwitch();

Future<bool> _askSwitch() async {
  try {
    final response = await web.window
        .fetch('/game-report-preview'.toJS, web.RequestInit(cache: 'no-store'))
        .toDart
        .timeout(const Duration(milliseconds: 800));
    return response.status == 204;
  } catch (_) {
    return false;
  }
}
