import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';

import 'package:chessever/desktop/desktop_app.dart'
    show desktopRootNavigatorKey;
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/utils/host_platform.dart';

const _windowsDialog = MethodChannel('chessever.desktop/library_import');

/// Shows the system's open dialog and returns the picked file paths, empty on
/// cancel. Not for the browser, which has no paths to give. A dialog that
/// cannot be shown is told to the reader here, and picks nothing.
Future<List<String>> pickDesktopFiles({
  required String title,
  required List<String> extensions,
  bool multiple = true,
}) async {
  try {
    return await _pickFiles(title, extensions, multiple);
  } catch (error) {
    _tellDialogFailed(error);
    return const [];
  }
}

Future<List<String>> _pickFiles(
  String title,
  List<String> extensions,
  bool multiple,
) async {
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
/// Failures as in [pickDesktopFiles].
Future<String?> pickDesktopFolder({required String title}) async {
  try {
    return await _pickFolder(title);
  } catch (error) {
    _tellDialogFailed(error);
    return null;
  }
}

Future<String?> _pickFolder(String title) async {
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
/// Empty on cancel, null when there is no runner to ask or its dialog failed:
/// the package's own dialog opens then.
Future<List<String>?> _pickOnWindowThread(Map<String, Object> request) async {
  try {
    final paths = await _windowsDialog.invokeListMethod<String>(
      'open',
      request,
    );
    return paths ?? const [];
  } on MissingPluginException {
    return null;
  } on PlatformException catch (error) {
    debugPrint('Windows file dialog: ${error.message} (${error.details})');
    _tell(
      'The Windows file dialog reported an error. '
      'Please choose again in the older one.',
    );
    return null;
  }
}

void _tellDialogFailed(Object error) {
  debugPrint('File dialog: $error');
  _tell('Could not open the file dialog. Please try again.', error: true);
}

void _tell(String message, {bool error = false}) {
  final context = desktopRootNavigatorKey.currentContext;
  if (context == null) return;
  showDesktopToast(
    context,
    message,
    error: error,
    duration: const Duration(seconds: 8),
  );
}

List<String> pickedFilePaths(Iterable<PlatformFile> files) => files
    .map((file) => file.path)
    .whereType<String>()
    .where((path) => path.trim().isNotEmpty)
    .toList(growable: false);
