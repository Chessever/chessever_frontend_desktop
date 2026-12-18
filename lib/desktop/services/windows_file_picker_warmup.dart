import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

Future<void>? _warmup;

/// Prime the shell once per session. The real picker never waits for this.
Future<void> warmUpWindowsFilePicker() {
  if (!Platform.isWindows) return Future<void>.value();
  return _warmup ??= Isolate.run(_prepareFileDialog);
}

void _prepareFileDialog() {
  // Keep COM creation, use and disposal on the same worker thread.
  final hr = CoInitializeEx(COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
  if (hr.isError) return;
  try {
    using((arena) {
      final dialog = arena.com<IFileOpenDialog>(FileOpenDialog);
      // Resolve Windows' starting location without showing a window, changing
      // the user's last folder, or enumerating any files.
      final folder = dialog.getFolder();
      if (folder != null) arena.adopt(folder);
    });
  } finally {
    CoUninitialize();
  }
}
