import 'dart:async';
import 'dart:io' as io;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:share_plus/share_plus.dart';

import 'package:chessever/utils/host_platform.dart';
import 'package:chessever/web/text_download.dart';

/// Desktop-native sharing helpers for the board pane.
///
/// Handles image capture, GIF generation, clipboard, and disk save
/// without depending on mobile-specific game models.
class BoardShareService {
  BoardShareService._();

  /// Share PNG bytes via the native share sheet.
  static Future<void> sharePngBytes(Uint8List bytes, {String? subject}) async {
    if (kIsWeb) {
      // The browser's share sheet takes the bytes; there is no temp file.
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              mimeType: 'image/png',
              name: 'chessever_position.png',
            ),
          ],
          subject: subject ?? 'ChessEver Position',
        ),
      );
      return;
    }
    final tempDir = await getTemporaryDirectory();
    final file = io.File('${tempDir.path}/chessever_share.png');
    await file.writeAsBytes(bytes);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        subject: subject ?? 'ChessEver Position',
        sharePositionOrigin: const Rect.fromLTWH(0, 0, 1, 1),
      ),
    );
  }

  /// Save PNG bytes to a user-chosen path (desktop Save dialog).
  static Future<void> savePngBytesToDisk(
    Uint8List bytes, {
    String defaultName = 'chessever_position.png',
  }) async {
    final fileName = _ensureExtension(defaultName, 'png');
    if (kIsWeb) {
      downloadBytesFile(fileName, bytes, 'image/png');
      return;
    }
    if (hostIsMacOS || hostIsWindows || hostIsLinux) {
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save Position Image',
        fileName: fileName,
        bytes: bytes,
        mimeType: 'image/png',
        darwinOptions: const DarwinOptions(saveExtensions: ['png']),
        windowsOptions: const WindowsOptions(saveExtensions: ['png']),
        linuxOptions: const LinuxOptions(saveExtensions: ['png']),
      );
      if (saved != null) return;
    }
    // Fallback to Downloads / temp
    final dir = await getDownloadsDirectory() ?? await getTemporaryDirectory();
    final file = io.File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes);
  }

  /// Copy [text] to the system clipboard and optionally show a toast.
  static Future<void> copyToClipboard(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
  }

  /// Copy PNG bytes to the system clipboard.
  /// Call it in the click itself, with [png] still being drawn if need be: a
  /// browser may refuse the clipboard later ([copyPngToClipboard]).
  static Future<void> copyPngBytesToClipboard(FutureOr<Uint8List> png) async {
    if (kIsWeb) return copyPngToClipboard(png);
    final bytes = await png;
    if (hostIsLinux) {
      await _copyPngBytesToLinuxClipboard(bytes);
      return;
    }
    await Pasteboard.writeImage(bytes);
  }

  static Future<void> _copyPngBytesToLinuxClipboard(Uint8List bytes) async {
    Future<bool> hasCommand(String command) async {
      final result = await io.Process.run('which', [command]);
      return result.exitCode == 0;
    }

    if (await hasCommand('wl-copy')) {
      final process = await io.Process.start('wl-copy', [
        '--type',
        'image/png',
      ]);
      process.stdin.add(bytes);
      await process.stdin.close();
      final exitCode = await process.exitCode;
      if (exitCode == 0) return;
    }

    if (await hasCommand('xclip')) {
      final process = await io.Process.start('xclip', [
        '-selection',
        'clipboard',
        '-t',
        'image/png',
        '-i',
      ]);
      process.stdin.add(bytes);
      await process.stdin.close();
      final exitCode = await process.exitCode;
      if (exitCode == 0) return;
    }

    throw UnsupportedError(
      'Image clipboard requires wl-copy or xclip on Linux',
    );
  }

  /// Save a generated GIF file via the native Save dialog, streaming chunks
  /// when supported so large recordings avoid full-file memory copies.
  static Future<String?> saveGifFileToDisk(
    io.File source, {
    String defaultName = 'chessever_game.gif',
  }) async {
    if (!(hostIsMacOS || hostIsWindows || hostIsLinux)) return null;
    final fileName = _ensureExtension(defaultName, 'gif');
    const darwinOptions = DarwinOptions(saveExtensions: ['gif']);
    const windowsOptions = WindowsOptions(saveExtensions: ['gif']);
    const linuxOptions = LinuxOptions(saveExtensions: ['gif']);
    final Uri? saved;
    if (FilePicker.supportsSaveFileFromStream) {
      saved = await FilePicker.saveFileFromStream(
        fileName: fileName,
        data: source.openRead().map(Uint8List.fromList),
        mimeType: 'image/gif',
        dialogTitle: 'Save Game GIF',
        darwinOptions: darwinOptions,
        windowsOptions: windowsOptions,
        linuxOptions: linuxOptions,
      );
    } else {
      final bytes = await source.readAsBytes();
      saved = await FilePicker.saveFile(
        fileName: fileName,
        bytes: bytes,
        mimeType: 'image/gif',
        dialogTitle: 'Save Game GIF',
        darwinOptions: darwinOptions,
        windowsOptions: windowsOptions,
        linuxOptions: linuxOptions,
      );
    }
    if (saved == null) return null;
    return saved.scheme == 'file' ? saved.toFilePath() : saved.toString();
  }
}

String _ensureExtension(String path, String extension) {
  final normalizedExtension =
      extension.startsWith('.') ? extension.toLowerCase() : '.$extension';
  return path.toLowerCase().endsWith(normalizedExtension)
      ? path
      : '$path$normalizedExtension';
}
