import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:chessever/desktop/auth/web_pgn_access.dart';

import 'package:chessever/desktop/services/local_chess_file_access.dart';
import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/desktop/services/mac_sandbox_file_picker.dart';
import 'package:chessever/desktop/services/web_file_intake.dart';
import 'package:chessever/desktop/state/local_chess_library.dart'
    show localChessOpenErrorMessage;
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/theme/app_theme.dart';

/// Wraps a child widget with a drag-drop overlay for chess files/folders.
///
/// When the user drags recognized chess files or a folder over the window, a
/// translucent overlay previews the drop target. On release,
/// [onChessPathsDropped] is invoked with the list of relevant paths so the
/// active pane can decide what to do (load into board, stage a save-to-library
/// import, or browse the folder in-place).
///
/// This replaces the mobile [`receive_sharing_intent`] integration which
/// is Android/iOS only — desktop users get content into the app via OS
/// drag-and-drop, file associations, and explicit open-file commands.
/// Above zero while a surface that takes its own file drops is open over the
/// app (a picture slot in a dialog). The chess-file zones underneath then stay
/// quiet: no overlay behind the dialog, no import of what was dropped on it.
final ValueNotifier<int> chessFileDropHolds = ValueNotifier<int>(0);

class LocalChessDropZone extends StatefulWidget {
  const LocalChessDropZone({
    super.key,
    required this.child,
    required this.onChessPathsDropped,
    this.enabled = true,
  });

  final Widget child;
  final FutureOr<void> Function(List<String> paths) onChessPathsDropped;
  final bool enabled;

  @override
  State<LocalChessDropZone> createState() => _LocalChessDropZoneState();
}

class _LocalChessDropZoneState extends State<LocalChessDropZone> {
  bool _hovering = false;
  bool _dropInFlight = false;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: chessFileDropHolds,
      builder: (context, holds, _) => _zone(held: holds > 0),
    );
  }

  Widget _zone({required bool held}) {
    return DropTarget(
      enable: widget.enabled && !held,
      onDragEntered: (_) => setState(() => _hovering = true),
      onDragExited: (_) => setState(() => _hovering = false),
      onDragDone: (details) async {
        if (_dropInFlight) return;
        setState(() => _hovering = false);
        _dropInFlight = true;
        try {
          final List<String> paths;
          if (kIsWeb) {
            if (!await ensureWebPgnAccess(context, importing: true) ||
                !mounted) {
              return;
            }
            paths = await copyDroppedChessFilesIntoAppStorage(details.files);
          } else {
            await MacSandboxFilePicker.retain(
              details.files.map((file) => file.path),
            );
            paths = await localChessDropPaths(details.files.map((x) => x.path));
          }
          if (paths.isEmpty || !mounted) return;
          await Future<void>.sync(() => widget.onChessPathsDropped(paths));
        } catch (error) {
          if (mounted) {
            showDesktopToast(
              context,
              localChessOpenErrorMessage(error),
              error: true,
            );
          }
        } finally {
          _dropInFlight = false;
        }
      },
      child: Stack(
        children: [
          widget.child,
          if (_hovering && !held)
            const Positioned.fill(child: IgnorePointer(child: _DropOverlay())),
        ],
      ),
    );
  }
}

@visibleForTesting
Future<List<String>> localChessDropPaths(Iterable<String> rawPaths) async {
  final paths = <String>[];
  for (final rawPath in rawPaths) {
    final path = rawPath.trim();
    if (path.isEmpty) continue;
    if (looksLikeLocalChessFile(path)) {
      paths.add(path);
      continue;
    }
    try {
      final probe = await probeLocalChessPathInWorker(path);
      if (probe.isDirectory) paths.add(path);
    } on LocalChessFileAccessException {
      // Preserve the path so the library intake flow can surface the same
      // actionable drive/network guidance instead of silently dropping it.
      paths.add(path);
    }
  }
  return List<String>.unmodifiable(paths);
}

class _DropOverlay extends StatelessWidget {
  const _DropOverlay();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.chessColors.accent.withValues(alpha: 0.10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          decoration: BoxDecoration(
            color: context.chessColors.panel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.chessColors.accent, width: 2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 32,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.file_download_rounded,
                size: 36,
                color: context.chessColors.accent,
              ),
              const SizedBox(height: 12),
              Text(
                'Drop chess files or folders',
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                localChessDropFormatsMessage,
                style: TextStyle(
                  color: context.chessColors.muted,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
