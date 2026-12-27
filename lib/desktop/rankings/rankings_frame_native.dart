import 'dart:async';

import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/widgets/desktop_rankings_button.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_all/webview_all.dart';
import 'package:webview_all_windows/webview_all_windows.dart';

import 'rankings_location.dart';

class RankingsFrame extends StatefulWidget {
  const RankingsFrame({
    super.key,
    required this.location,
    required this.light,
    required this.navigate,
    required ValueChanged<bool> onFocus,
  });

  final RankingsLocation location;
  final bool light;
  final ValueChanged<RankingsLocation> navigate;

  @override
  State<RankingsFrame> createState() => _RankingsFrameState();
}

class _RankingsFrameState extends State<RankingsFrame> {
  static final _site = Uri.https('chessever.com');
  WebViewController? _controller;
  bool _failed = false;

  Uri get _page => _site.resolveUri(rankingsFrameUri(widget.location));

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final controller = WebViewController();
      if (mounted) setState(() => _controller = controller);
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (mounted) {
              final url = Uri.tryParse(request.url);
              if (url != null &&
                  url.scheme == 'https' &&
                  url.host == _site.host &&
                  url.port == _site.port) {
                if (url.path == _page.path) return NavigationDecision.navigate;
                final next = parseRankingsLocation(url);
                if (next != null && next.page.isHistory) widget.navigate(next);
              }
            }
            return NavigationDecision.prevent;
          },
          onPageFinished: (_) => _theme(),
          onWebResourceError: (error) {
            if (error.isForMainFrame == true) _fallback();
          },
        ),
      );
      if (mounted) await controller.loadRequest(_page);
    } catch (_) {
      _fallback();
    }
  }

  void _retry() {
    setState(() {
      _failed = false;
      _controller = null;
    });
    unawaited(_start());
  }

  void _fallback() {
    if (mounted) setState(() => _failed = true);
  }

  Future<void> _theme() async {
    if (!mounted) return;
    try {
      await _controller?.runJavaScript(
        "document.documentElement.dataset.theme = '${widget.light ? 'light' : 'dark'}';",
      );
    } catch (_) {
      // A navigation may have already discarded this document.
    }
  }

  @override
  void didUpdateWidget(RankingsFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.location != oldWidget.location) {
      _failed = false;
      unawaited(
        _controller?.loadRequest(_page).catchError((Object _) => _fallback()),
      );
    } else if (widget.light != oldWidget.light) {
      unawaited(_theme());
    }
  }

  @override
  void dispose() {
    final platform = _controller?.platform;
    if (platform is WindowsWebViewController) unawaited(platform.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (_failed || controller == null) {
      return Center(
        child: DesktopRankingsButton(
          onPress:
              isMacAppStore
                  ? _retry
                  : () => launchUrl(
                    _site.resolveUri(rankingsUri(widget.location)),
                    mode: LaunchMode.externalApplication,
                  ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              isMacAppStore
                  ? 'This page could not be loaded. Try again'
                  : 'Open on chessever.com',
            ),
          ),
        ),
      );
    }
    return WebViewWidget(controller: controller);
  }
}
