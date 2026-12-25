import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_all/webview_all.dart';
import 'package:webview_all_windows/webview_all_windows.dart';
import 'package:webview_all_wkwebview/webview_all_wkwebview.dart';
// Runs on window_manager's nativeapi-backed legacy bridge.
// ignore_for_file: deprecated_member_use
import 'package:chessever/web/shims/window_manager.dart';

import 'framed_page.dart';

bool get board3DFrameSupported =>
    Platform.isMacOS || Platform.isWindows || Platform.isLinux;

const board3DCameraPermissionPrompt =
    'Your system may ask for camera permission next.';

Future<bool> enterBoard3DFullScreen() async {
  try {
    if (!board3DFrameSupported || await windowManager.isFullScreen()) {
      return false;
    }
    await windowManager.setFullScreen(true);
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> leaveBoard3DFullScreen() async {
  try {
    await windowManager.setFullScreen(false);
  } catch (_) {
    // The window can close before the native request arrives.
  }
}

VoidCallback listenForBoard3DFullScreenExit(VoidCallback onExit) => () {};

/// The native web view takes no focus away from the app's window state.
bool board3DPageHasFocus() => false;

VoidCallback listenForBoard3DPageFocus(ValueChanged<bool> onChange) => () {};

Widget board3DControlShield(Widget child) => child;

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
  HttpServer? _server;
  WebViewController? _controller;
  StreamSubscription<String>? _subscription;
  bool _ready = false;
  bool _cameraRequested = false;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _subscription = widget.commands.listen((message) {
      if (message == '{"type":"startCamera"}') _cameraRequested = true;
      if (message == '{"type":"stopCamera"}') _cameraRequested = false;
      unawaited(_send(message));
    });
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      if (Platform.isWindows) {
        await WindowsWebViewController.ensureEnvironment(
          additionalArguments: '--autoplay-policy=no-user-gesture-required',
        );
      }
      if (!mounted) return;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      if (!mounted) {
        await server.close(force: true);
        return;
      }
      _server = server;
      final random = Random.secure();
      final token = base64UrlEncode(
        List<int>.generate(24, (_) => random.nextInt(256)),
      );
      final address = Uri.parse('http://127.0.0.1:${server.port}/$token/');
      server.listen((request) => unawaited(_serve(request, address)));
      final page = address.resolve('index.html');
      final params =
          Platform.isMacOS
              ? WebKitWebViewControllerCreationParams(
                allowsInlineMediaPlayback: true,
                mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
              )
              : const PlatformWebViewControllerCreationParams();
      final controller = WebViewController.fromPlatformCreationParams(
        params,
        onPermissionRequest: (request) {
          final cameraOnly =
              request.types.length == 1 &&
              request.types.contains(WebViewPermissionResourceType.camera);
          final grant = mounted && _cameraRequested && cameraOnly;
          unawaited(
            _respondToPermission(grant ? request.grant() : request.deny()),
          );
        },
      );
      _controller = controller;
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest:
              (request) =>
                  request.url == page.toString() ||
                          (_closing && request.url == 'about:blank')
                      ? NavigationDecision.navigate
                      : NavigationDecision.prevent,
          onWebResourceError: (error) {
            if (mounted && error.isForMainFrame == true) {
              widget.onMessage('{"type":"error"}');
            }
          },
        ),
      );
      await controller.addJavaScriptChannel(
        widget.page.channel,
        onMessageReceived: (event) {
          if (!mounted) return;
          if (event.message == '{"type":"ready"}') {
            _ready = true;
            unawaited(_send(widget.stateMessage));
          }
          if (event.message == '{"type":"cameraStopped"}') {
            _cameraRequested = false;
          }
          widget.onMessage(event.message);
        },
      );
      if (!mounted) return;
      setState(() {});
      await controller.loadRequest(page);
    } catch (_) {
      if (mounted) widget.onMessage('{"type":"error"}');
    }
  }

  Future<void> _respondToPermission(Future<void> decision) async {
    try {
      await decision;
    } catch (_) {
      if (mounted) widget.onMessage('{"type":"cameraStopped"}');
    }
  }

  static const _contentTypes = {
    'html': 'text/html',
    'js': 'text/javascript',
    'mjs': 'text/javascript',
    'wasm': 'application/wasm',
    'css': 'text/css',
    'json': 'application/json',
    'webp': 'image/webp',
    'bin': 'application/octet-stream',
    'glb': 'model/gltf-binary',
    'task': 'application/octet-stream',
  };

  Future<void> _serve(HttpRequest request, Uri address) async {
    final response = request.response;
    try {
      if (request.method != 'GET' ||
          request.headers.host != address.host ||
          request.headers.port != address.port ||
          !request.uri.path.startsWith(address.path)) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      final relative = request.uri.path.substring(address.path.length);
      final type = _contentTypes[relative.split('.').last];
      if (type == null ||
          !RegExp(r'^[a-zA-Z0-9_./-]+$').hasMatch(relative) ||
          relative
              .split('/')
              .any((part) => part.isEmpty || part == '..' || part == '.')) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      final bytes = await rootBundle.load(
        'assets/${widget.page.folder}/$relative',
      );
      response.headers.set(HttpHeaders.contentTypeHeader, type);
      response.headers.set('X-Content-Type-Options', 'nosniff');
      response.headers.set('Cross-Origin-Resource-Policy', 'same-origin');
      response.add(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    } catch (_) {
      response.statusCode = HttpStatus.notFound;
    } finally {
      await response.close();
    }
  }

  Future<void> _send(String message) async {
    if (!_ready) return;
    try {
      await _controller?.runJavaScript(
        'window.receive${widget.page.channel}(${jsonEncode(message)})',
      );
    } catch (_) {
      if (mounted) widget.onMessage('{"type":"error"}');
    }
  }

  @override
  void didUpdateWidget(Board3DFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.stateMessage != oldWidget.stateMessage) {
      unawaited(_send(widget.stateMessage));
    }
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    unawaited(_server?.close(force: true));
    final controller = _controller;
    if (controller != null) unawaited(_closeFrame(controller));
    super.dispose();
  }

  Future<void> _closeFrame(WebViewController controller) async {
    final page = widget.page;
    try {
      await controller.runJavaScript(
        'window.receive${page.channel}?.(\'{"type":"stopCamera"}\')',
      );
    } catch (_) {
      // Native view teardown also releases any remaining media tracks.
    }
    final platform = controller.platform;
    if (platform is WindowsWebViewController) {
      try {
        await platform.dispose();
      } catch (_) {
        // The Windows controller may already have been torn down.
      }
    } else if (page == FramedPage.eventsGlobe) {
      // The native view lives until Dart collects its controller. Emptying it
      // gives the page's memory back now.
      _closing = true;
      try {
        await controller.loadRequest(Uri.parse('about:blank'));
      } catch (_) {
        // The view may already be gone.
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return controller == null
        ? const SizedBox.expand()
        : IgnorePointer(
          ignoring: !widget.interactive,
          child: WebViewWidget(controller: controller),
        );
  }
}
