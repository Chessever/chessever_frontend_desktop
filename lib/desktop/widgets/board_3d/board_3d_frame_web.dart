import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import 'framed_page.dart';

bool get board3DFrameSupported => true;

const board3DCameraPermissionPrompt =
    'Your browser may ask for camera permission next.';

Future<bool> enterBoard3DFullScreen() async {
  final root = web.document.documentElement;
  if (root == null || web.document.fullscreenElement != null) return false;
  try {
    await root.requestFullscreen().toDart;
    return web.document.fullscreenElement != null;
  } catch (_) {
    return false;
  }
}

Future<void> leaveBoard3DFullScreen() async {
  if (web.document.fullscreenElement == null) return;
  try {
    await web.document.exitFullscreen().toDart;
  } catch (_) {
    // The browser or its permission UI may already have exited fullscreen.
  }
}

VoidCallback listenForBoard3DFullScreenExit(VoidCallback onExit) {
  final listener =
      ((web.Event _) {
        if (web.document.fullscreenElement == null) onExit();
      }).toJS;
  web.document.addEventListener('fullscreenchange', listener);
  return () => web.document.removeEventListener('fullscreenchange', listener);
}

/// Whether this page, its 3D frame included, has the keyboard focus.
///
/// A press inside the frame moves the focus there. Flutter only sees its own
/// window blur and reports the app as inactive.
bool board3DPageHasFocus() => web.document.hasFocus();

final List<ValueChanged<bool>> _focusListeners = [];

/// Reports the page's focus whenever a 3D frame gains or loses it: once the
/// focus is inside the frame, leaving for another window blurs only the frame.
VoidCallback listenForBoard3DPageFocus(ValueChanged<bool> onChange) {
  _focusListeners.add(onChange);
  return () => _focusListeners.remove(onChange);
}

void _watchFrameFocus(web.HTMLIFrameElement frame) {
  final report =
      ((web.Event _) {
        // The focus has arrived at its new place only after this event.
        Timer.run(() {
          final focused = board3DPageHasFocus();
          for (final listener in _focusListeners.toList()) {
            listener(focused);
          }
        });
      }).toJS;
  frame.contentWindow
    ?..addEventListener('focus', report)
    ..addEventListener('blur', report);
}

/// A transparent platform view between the controls and the iframe lets
/// browser pointer events reach Flutter where the two layers overlap.
Widget board3DControlShield(Widget child) => Stack(
  children: [
    Positioned.fill(
      child: HtmlElementView.fromTagName(
        tagName: 'div',
        isVisible: false,
        onElementCreated: (element) {
          (element as web.HTMLElement).style
            ..width = '100%'
            ..height = '100%'
            ..pointerEvents = 'auto';
        },
      ),
    ),
    child,
  ],
);

class Board3DFrame extends StatefulWidget {
  const Board3DFrame({
    super.key,
    required this.stateMessage,
    required this.commands,
    required this.onMessage,
    required this.interactive,
    this.page = FramedPage.board,
  });

  final FramedPage page;
  final String stateMessage;
  final Stream<String> commands;
  final ValueChanged<String> onMessage;
  final bool interactive;

  @override
  State<Board3DFrame> createState() => _Board3DFrameState();
}

class _Board3DFrameState extends State<Board3DFrame> {
  late final Uri _page = Uri.parse(web.document.baseURI).resolve(
    web.document
            .querySelector('meta[name="${widget.page.meta}"]')
            ?.getAttribute('content') ??
        'assets/assets/${widget.page.folder}/index.html',
  );
  late final JSFunction _listener;
  StreamSubscription<String>? _subscription;
  web.HTMLIFrameElement? _frame;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _listener =
        ((web.MessageEvent event) {
          final frame = _frame;
          if (!mounted ||
              frame == null ||
              event.origin != _page.origin ||
              event.source != frame.contentWindow) {
            return;
          }
          final data = event.data;
          if (data == null || !data.typeofEquals('string')) return;
          final message = (data as JSString).toDart;
          if (message == '{"type":"ready"}') {
            _ready = true;
            _send(widget.stateMessage);
          }
          widget.onMessage(message);
        }).toJS;
    web.window.addEventListener('message', _listener);
    _subscription = widget.commands.listen(_send);
  }

  void _send(String message) {
    if (_ready) {
      _frame?.contentWindow?.postMessage(message.toJS, _page.origin.toJS);
    }
  }

  @override
  void didUpdateWidget(Board3DFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    _frame?.style.pointerEvents = widget.interactive ? 'auto' : 'none';
    if (widget.stateMessage != oldWidget.stateMessage) {
      _send(widget.stateMessage);
    }
  }

  @override
  void dispose() {
    _send('{"type":"stopCamera"}');
    web.window.removeEventListener('message', _listener);
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'iframe',
    onElementCreated: (element) {
      final frame = element as web.HTMLIFrameElement;
      _frame = frame;
      frame
        ..title = widget.page.title
        ..allow =
            widget.page == FramedPage.board
                ? "camera 'self'; microphone 'none'"
                : ''
        ..src = _page.toString()
        ..addEventListener(
          'load',
          ((web.Event _) => _watchFrameFocus(frame)).toJS,
        );
      frame.style
        ..width = '100%'
        ..height = '100%'
        ..border = '0'
        ..pointerEvents = widget.interactive ? 'auto' : 'none';
    },
  );
}
