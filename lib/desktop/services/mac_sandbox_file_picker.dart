import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

import 'package:chessever/desktop/services/mac_app_store.dart';

/// Retains user-selected file/folder access across sandboxed app launches.
/// The native side owns security-scoped URLs for the lifetime of the process.
class MacSandboxFilePicker extends FilePickerPlatform {
  MacSandboxFilePicker(this._delegate);

  final FilePickerPlatform _delegate;
  static const _channel = MethodChannel('chessever.desktop/sandbox_files');

  static Future<void> initialize() async {
    if (!isMacAppStore || FilePickerPlatform.instance is MacSandboxFilePicker) {
      return;
    }
    // The native side restores the saved bookmarks when it attaches the
    // channel (DesktopSandboxFileAccess.attach), before Dart runs.
    FilePickerPlatform.instance = MacSandboxFilePicker(
      FilePickerPlatform.instance,
    );
  }

  static Future<void> retain(Iterable<String> paths) async {
    if (!isMacAppStore) return;
    await _channel.invokeMethod<void>('retain', paths.toList(growable: false));
  }

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    final file = await _delegate.pickFile(
      dialogTitle: dialogTitle,
      initialDirectory: initialDirectory,
      type: type,
      allowedExtensions: allowedExtensions,
      onFileLoading: onFileLoading,
      compressionQuality: compressionQuality,
      androidOptions: androidOptions,
      darwinOptions: darwinOptions,
      windowsOptions: windowsOptions,
      linuxOptions: linuxOptions,
      webOptions: webOptions,
    );
    if (file?.path case final path?) await retain([path]);
    return file;
  }

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    final files = await _delegate.pickFiles(
      dialogTitle: dialogTitle,
      initialDirectory: initialDirectory,
      type: type,
      allowedExtensions: allowedExtensions,
      onFileLoading: onFileLoading,
      compressionQuality: compressionQuality,
      androidOptions: androidOptions,
      darwinOptions: darwinOptions,
      windowsOptions: windowsOptions,
      linuxOptions: linuxOptions,
      webOptions: webOptions,
    );
    if (files.isNotEmpty)
      await retain(files.map((f) => f.path).whereType<String>());
    return files;
  }

  @override
  Future<List<String>> pickFileAndDirectoryPaths({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
  }) async {
    final paths = await _delegate.pickFileAndDirectoryPaths(
      dialogTitle: dialogTitle,
      initialDirectory: initialDirectory,
      type: type,
      allowedExtensions: allowedExtensions,
    );
    if (paths.isNotEmpty) await retain(paths);
    return paths;
  }

  @override
  Future<Uri?> pickDirectory({
    String? dialogTitle,
    String? initialDirectory,
    AndroidOptions androidOptions = const AndroidOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    final uri = await _delegate.pickDirectory(
      dialogTitle: dialogTitle,
      initialDirectory: initialDirectory,
      androidOptions: androidOptions,
      windowsOptions: windowsOptions,
      linuxOptions: linuxOptions,
      webOptions: webOptions,
    );
    if (uri != null && uri.scheme == 'file') {
      await retain([uri.toFilePath()]);
    }
    return uri;
  }

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    String? initialDirectory,
    AndroidOptions androidOptions = const AndroidOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    final path = await _delegate.getDirectoryPath(
      dialogTitle: dialogTitle,
      initialDirectory: initialDirectory,
      androidOptions: androidOptions,
      windowsOptions: windowsOptions,
      linuxOptions: linuxOptions,
      webOptions: webOptions,
    );
    if (path != null) await retain([path]);
    return path;
  }

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    @Deprecated(
      'Use saveExtensions in DarwinOptions, WindowsOptions and LinuxOptions instead.',
    )
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) => _delegate.saveFile(
    fileName: fileName,
    bytes: bytes,
    mimeType: mimeType,
    dialogTitle: dialogTitle,
    initialDirectory: initialDirectory,
    // ignore: deprecated_member_use
    allowedExtensions: allowedExtensions,
    onFileSaving: onFileSaving,
    darwinOptions: darwinOptions,
    windowsOptions: windowsOptions,
    linuxOptions: linuxOptions,
    webOptions: webOptions,
  );

  @override
  bool get supportsSaveFileFromStream => _delegate.supportsSaveFileFromStream;

  @override
  Future<Uri?> saveFileFromStream({
    required String fileName,
    required Stream<Uint8List> data,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) => _delegate.saveFileFromStream(
    fileName: fileName,
    data: data,
    mimeType: mimeType,
    dialogTitle: dialogTitle,
    initialDirectory: initialDirectory,
    onFileSaving: onFileSaving,
    darwinOptions: darwinOptions,
    windowsOptions: windowsOptions,
    linuxOptions: linuxOptions,
    webOptions: webOptions,
  );

  @override
  Future<void> clearTemporaryFiles() => _delegate.clearTemporaryFiles();

  @override
  Future<void> skipEntitlementsChecks() => _delegate.skipEntitlementsChecks();
}
