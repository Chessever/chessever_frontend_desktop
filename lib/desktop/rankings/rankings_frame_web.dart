import 'dart:js_interop';

import 'package:chessever/desktop/auth/desktop_guest_gate.dart';
import 'package:chessever/web/web_mount.dart';
import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import 'rankings_location.dart';

// Flutter draws its menus above the frame, but the browser still sends taps
// to the embedded page unless it gives up input until the last menu closes.
VoidCallback bindRankingsFrameInput(web.HTMLIFrameElement frame) {
  final observer = DesktopGuestGateObserver.instance;
  void sync() {
    frame.inert = observer.isModalOpen;
    frame.style.pointerEvents = observer.isModalOpen ? 'none' : 'auto';
  }

  observer.modalDepth.addListener(sync);
  sync();
  return () => observer.modalDepth.removeListener(sync);
}

class RankingsFrame extends StatefulWidget {
  const RankingsFrame({
    super.key,
    required this.location,
    required this.light,
    required this.navigate,
    required this.onFocus,
  });

  final RankingsLocation location;
  final bool light;
  final ValueChanged<RankingsLocation> navigate;
  final ValueChanged<bool> onFocus;

  @override
  State<RankingsFrame> createState() => _RankingsFrameState();
}

class _RankingsFrameState extends State<RankingsFrame> {
  late final JSFunction _listener = _message.toJS;
  late RankingsLocation _showing;
  web.HTMLIFrameElement? _frame;
  VoidCallback? _unbindInput;
  Key _key = UniqueKey();
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _showing = widget.location;
    web.window.addEventListener('message', _listener);
  }

  @override
  void dispose() {
    _unbindInput?.call();
    web.window.removeEventListener('message', _listener);
    super.dispose();
  }

  void _sendSite() {
    if (!_ready) return;
    // PhoneWorkspaceDock is in the Column below the frame, so even when
    // visible it covers zero pixels. Flutter resizes the iframe for us.
    _frame?.contentWindow?.postMessage(
      {
        'chessever': 'site',
        'theme': widget.light ? 'light' : 'dark',
        'dock': 0,
      }.jsify(),
      web.window.location.origin.toJS,
    );
  }

  void _message(web.MessageEvent event) {
    final source = _frame?.contentWindow;
    if (!mounted ||
        source == null ||
        event.origin != web.window.location.origin ||
        event.source != source) {
      return;
    }
    final data = event.data?.dartify();
    if (data is! Map) return;
    switch (data['chessever']) {
      case 'ready':
        _ready = true;
        _sendSite();
      case 'focus':
        if (data['on'] case final bool on) {
          widget.onFocus(on);
          _sendSite();
        }
      case 'go':
      case 'here':
        final hash = data['hash'] ?? '';
        if (hash is! String ||
            (hash.isNotEmpty && !RegExp(r'^#[a-z0-9-]+$').hasMatch(hash))) {
          return;
        }
        final here = data['chessever'] == 'here';
        final page =
            here
                ? widget.location.page
                : switch (data['to']) {
                  'lists' => RankingsPage.timeMachine,
                  'game' => RankingsPage.game,
                  _ => null,
                };
        if (page == null) return;
        final next = rankingsLocation(
          page,
          anchor: hash.isEmpty ? null : hash.substring(1),
        );
        // This frame already moved to this month. Only the outer URL and
        // the saved Back entry need updating.
        if (here) _showing = next;
        if (next != widget.location) widget.navigate(next);
    }
  }

  @override
  void didUpdateWidget(RankingsFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.location != _showing) {
      // A new frame parses the fragment at startup without navigating the
      // old iframe, which would insert a second browser history entry.
      _showing = widget.location;
      _frame = null;
      _ready = false;
      _key = UniqueKey();
    } else if (widget.light != oldWidget.light) {
      _sendSite();
    }
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    key: _key,
    tagName: 'iframe',
    onElementCreated: (element) {
      final frame = element as web.HTMLIFrameElement;
      _unbindInput?.call();
      _unbindInput = bindRankingsFrameInput(frame);
      _frame = frame;
      frame
        ..title =
            widget.location.page == RankingsPage.game
                ? 'Rankings game'
                : 'Time Machine'
        ..allow = 'clipboard-write; web-share'
        ..src = webBrowserPath(
          rankingsFrameUri(widget.location).toString(),
          webMountPath,
        );
      frame.style
        ..width = '100%'
        ..height = '100%'
        ..border = '0';
    },
  );
}
