import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

import 'package:chessever/utils/host_platform.dart';

const _windowsDialog = MethodChannel('chessever.desktop/library_import');

/// Shows the system's open dialog and returns the picked file paths, empty on
/// cancel. Not for the browser, which has no paths to give.
Future<List<String>> pickDesktopFiles({
  required String title,
  required List<String> extensions,
  bool multiple = true,
}) async {
  if (hostIsWindows) {
    final paths = await _pickOnWindowThread({
      'title': title,
      'pattern': extensions.map((ext) => '*.$ext').join(';'),
      'multiple': multiple,
    });
    if (paths != null) return paths;
  }
  if (multiple) {
    return pickedFilePaths(
      await FilePicker.pickFiles(
        dialogTitle: title,
        type: FileType.custom,
        allowedExtensions: extensions,
        windowsOptions: const WindowsOptions(lockParentWindow: true),
        linuxOptions: const LinuxOptions(lockParentWindow: true),
      ),
    );
  }
  final file = await FilePicker.pickFile(
    dialogTitle: title,
    type: FileType.custom,
    allowedExtensions: extensions,
    windowsOptions: const WindowsOptions(lockParentWindow: true),
    linuxOptions: const LinuxOptions(lockParentWindow: true),
  );
  return pickedFilePaths([if (file != null) file]);
}

/// Shows the system's folder dialog and returns the folder, null on cancel.
Future<String?> pickDesktopFolder({required String title}) async {
  if (hostIsWindows) {
    final paths = await _pickOnWindowThread({'title': title, 'folder': true});
    if (paths != null) return paths.firstOrNull;
  }
  final directory = await FilePicker.pickDirectory(
    dialogTitle: title,
    windowsOptions: const WindowsOptions(lockParentWindow: true),
    linuxOptions: const LinuxOptions(lockParentWindow: true),
  );
  final path = directory?.toFilePath() ?? '';
  return path.isEmpty ? null : path;
}

/// The package shows its dialog from a worker thread, where it can stall for a
/// long time while Windows passes focus messages between it and the Flutter
/// window. The runner shows it on the window's own thread instead.
///
/// Empty on cancel, null when there is no runner to ask.
Future<List<String>?> _pickOnWindowThread(Map<String, Object> request) async {
  try {
    final paths = await _windowsDialog.invokeListMethod<String>(
      'open',
      request,
    );
    return paths ?? const [];
  } on MissingPluginException {
    return null;
  }
}

List<String> pickedFilePaths(Iterable<PlatformFile> files) => files
    .map((file) => file.path)
    .whereType<String>()
    .where((path) => path.trim().isNotEmpty)
    .toList(growable: false);
