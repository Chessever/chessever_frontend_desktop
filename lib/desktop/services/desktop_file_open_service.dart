import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/desktop_build_identity.dart';
import 'package:chessever/desktop/services/local_chess_file_access.dart';
import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/utils/host_platform.dart';

/// A return from Stripe that this build answers. Windows and Linux deliver it
/// by starting the app again, so it must reach the window that is already
/// open; otherwise a paid reader ends up with a second ChessEver.
bool isDesktopBillingReturn(Uri uri) =>
    uri.scheme == DesktopBuildIdentity.current.urlScheme &&
    uri.host == 'billing' &&
    const {
      '/success',
      '/cancel',
      '/portal-return',
      '/collection-success',
      '/collection-cancel',
    }.contains(uri.path);

class DesktopFileOpenService {
  DesktopFileOpenService._();

  static final DesktopFileOpenService instance = DesktopFileOpenService._();
  static const MethodChannel _channel = MethodChannel(
    'chessever.desktop/file_open',
  );
  static const int _singleInstancePort = int.fromEnvironment(
    'CHESSEVER_SINGLE_INSTANCE_PORT',
    defaultValue: 47683,
  );
  static const String _newInstanceFlag = '--new-instance';

  final _controller = StreamController<List<String>>.broadcast();
  final _uris = StreamController<Uri>.broadcast();
  final _pendingUris = <Uri>[];

  /// Subscribing and replaying are synchronous: an OS delivery made during
  /// startup survives until the primary window's navigation is ready.
  void listenForForwardedLinks(void Function(Uri) onLink) {
    _uris.stream.listen(onLink);
    _pendingUris.forEach(onLink);
    _pendingUris.clear();
  }

  /// Paths delivered before [listenForOpenPaths]: by the OS, or by a second
  /// launch that handed its files over.
  final _pendingPaths = <String>[];
  bool _started = false;
  ServerSocket? _singleInstanceServer;

  /// Opens [initialPaths] (what [start] returned) together with every path
  /// delivered since, then each later delivery.
  ///
  /// [start] runs beside the rest of the boot, long before the primary window
  /// can open a file. Subscribing and replaying are synchronous, so nothing
  /// delivered in between is lost.
  void listenForOpenPaths(
    void Function(List<String>) onPaths, {
    List<String> initialPaths = const <String>[],
  }) {
    _controller.stream.listen(onPaths);
    final waiting = _dedupePaths(<String>[
      ...initialPaths,
      ..._takePendingPaths(),
    ]);
    if (waiting.isNotEmpty) onPaths(waiting);
  }

  Future<bool> forwardToPrimaryIfRunning({
    List<String> initialArguments = const <String>[],
  }) async {
    if (!kReleaseMode) return false;
    if (initialArguments.contains(_newInstanceFlag)) return false;

    final paths = await chessPathsFromArguments(initialArguments);
    final links = _attachmentArguments(initialArguments);
    if (paths.isEmpty && links.isEmpty) {
      await _startSingleInstanceServer();
      return false;
    }

    try {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        _singleInstancePort,
        timeout: const Duration(milliseconds: 250),
      );
      socket.write(singleInstancePayloadForPaths(paths, links: links));
      await socket.flush();
      await socket.close();
      return true;
    } on Object {
      await _startSingleInstanceServer();
      return false;
    }
  }

  Future<void> _startSingleInstanceServer() async {
    if (_singleInstanceServer != null) return;
    try {
      final server = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        _singleInstancePort,
        shared: false,
      );
      _singleInstanceServer = server;
      server.listen(_handleSingleInstanceClient);
    } on Object {
      // If another process owns the handoff port but did not accept the quick
      // probe above, keep booting rather than blocking ChessEver startup.
    }
  }

  void _handleSingleInstanceClient(Socket socket) {
    unawaited(() async {
      try {
        final payload = await utf8.decoder.bind(socket).join();
        for (final uri in attachmentLinksFromSingleInstancePayload(payload)) {
          if (_uris.hasListener) {
            _uris.add(uri);
          } else {
            _pendingUris.add(uri);
          }
        }
        _deliverPaths(await chessPathsFromSingleInstancePayload(payload));
      } finally {
        await socket.close();
      }
    }());
  }

  void _deliverPaths(List<String> paths) {
    if (paths.isEmpty) return;
    if (_controller.hasListener) {
      _controller.add(paths);
    } else {
      _pendingPaths.addAll(paths);
    }
  }

  Future<List<String>> start({
    List<String> initialArguments = const <String>[],
  }) async {
    final initialPaths = await chessPathsFromArguments(initialArguments);
    if (_started) return _dedupePaths(initialPaths);
    _started = true;

    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'openFiles':
          _deliverPaths(await chessPathsFromPlatformPayload(call.arguments));
        default:
          throw MissingPluginException(
            'No handler for ${call.method} on chessever.desktop/file_open',
          );
      }
    });

    if (hostIsMacOS) {
      try {
        final pending = await _channel.invokeMethod<List<dynamic>>(
          'takeInitialOpenFiles',
        );
        return _dedupePaths(<String>[
          ...initialPaths,
          ..._takePendingPaths(),
          ...await chessPathsFromPlatformPayload(pending),
        ]);
      } on MissingPluginException {
        return _dedupePaths(<String>[...initialPaths, ..._takePendingPaths()]);
      } catch (_) {
        return _dedupePaths(<String>[...initialPaths, ..._takePendingPaths()]);
      }
    }

    return _dedupePaths(<String>[...initialPaths, ..._takePendingPaths()]);
  }

  List<String> _takePendingPaths() {
    if (_pendingPaths.isEmpty) return const <String>[];
    final paths = List<String>.of(_pendingPaths);
    _pendingPaths.clear();
    return paths;
  }

  @visibleForTesting
  static Future<bool> hasForwardableSingleInstancePayload(
    Iterable<String> initialArguments,
  ) async {
    return _attachmentArguments(initialArguments).isNotEmpty ||
        (await chessPathsFromArguments(initialArguments)).isNotEmpty;
  }

  static List<Uri> _attachmentArguments(Iterable<String> arguments) => [
    for (final arg in arguments)
      if (Uri.tryParse(arg) case final Uri uri)
        if (desktopAttachmentLocation(uri) != null ||
            isDesktopBillingReturn(uri))
          uri,
  ];

  @visibleForTesting
  static List<Uri> attachmentLinksFromSingleInstancePayload(String payload) {
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map && decoded['links'] is List) {
        return _attachmentArguments(
          (decoded['links'] as List).whereType<String>(),
        );
      }
    } on FormatException {
      // Ignore malformed handoffs the same way as the file receiver does.
    }
    return const [];
  }

  @visibleForTesting
  static String singleInstancePayloadForPaths(
    List<String> paths, {
    List<Uri> links = const [],
  }) {
    return '${jsonEncode(<String, Object>{
      'paths': paths,
      if (links.isNotEmpty) 'links': [for (final link in links) link.toString()],
    })}\n';
  }

  @visibleForTesting
  static Future<List<String>> chessPathsFromSingleInstancePayload(
    String payload,
  ) async {
    try {
      final decoded = jsonDecode(payload.trim());
      if (decoded is Map<String, Object?>) {
        return await chessPathsFromPlatformPayload(decoded['paths']);
      }
    } on Object {
      return const <String>[];
    }
    return const <String>[];
  }

  static Future<List<String>> chessPathsFromPlatformPayload(
    Object? payload,
  ) async {
    if (payload is! Iterable) return const <String>[];
    return chessPathsFromArguments(payload.whereType<String>());
  }

  static Future<List<String>> chessPathsFromArguments(
    Iterable<String> arguments,
  ) async {
    final paths = <String>[];
    for (final argument in arguments) {
      final path = await _pathFromArgument(argument);
      if (path != null) paths.add(path);
    }
    return _dedupePaths(paths);
  }

  static List<String> _dedupePaths(Iterable<String> paths) {
    final uniquePaths = <String>[];
    final seen = <String>{};

    for (final path in paths) {
      final key = localChessInputPathKey(path);
      if (!seen.add(key)) continue;
      uniquePaths.add(path);
    }

    return uniquePaths;
  }

  static Future<String?> _pathFromArgument(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.startsWith('--')) return null;

    final maybeUri = Uri.tryParse(trimmed);
    final isWindowsDrivePath = RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(trimmed);
    if (maybeUri != null &&
        maybeUri.hasScheme &&
        maybeUri.scheme != 'file' &&
        !isWindowsDrivePath) {
      return null;
    }
    final path =
        maybeUri != null && maybeUri.scheme == 'file'
            ? maybeUri.toFilePath(windows: hostIsWindows)
            : trimmed;

    // Recognized files go through the import worker even when missing or
    // locked so the user receives its actionable error instead of a silent
    // startup drop. Only directory detection needs an external-path probe.
    if (looksLikeLocalChessFile(path)) return path;
    try {
      final probe = await probeLocalChessPathInWorker(path);
      if (probe.isDirectory) return path;
    } on LocalChessFileAccessException {
      // Let the normal library intake flow report unavailable drives/shares;
      // startup itself must remain able to render.
      return path;
    }

    return null;
  }
}
