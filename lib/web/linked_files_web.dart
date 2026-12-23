import 'dart:async';
import 'dart:io' as io;
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:path/path.dart' as p;
import 'package:web/web.dart' as web;

import 'package:chessever/utils/unfinished_work.dart';
import 'package:chessever/web/picked_web_file.dart';
import 'package:chessever/web/web_file_system.dart';

/// Whether the browser can hand back a file the app may write to again
/// (Chrome, Edge, Opera). Firefox and Safari import a copy instead.
bool get linkedFilesSupported =>
    web.window.getProperty<JSFunction?>('showOpenFilePicker'.toJS) != null;

/// App-storage path to the user's file it mirrors.
final Map<String, web.FileSystemFileHandle> _links = {};
final Map<String, Timer> _pendingWrites = {};
final Map<String, Future<void>> _writing = {};
final Map<String, void Function()> _unwritten = {};
bool _listening = false;

/// Picks chess files and offers write-back for editable PGNs.
Future<List<PickedWebFile>?> pickLinkedChessFiles({
  required List<String> allowedExtensions,
  required bool allowMultiple,
}) async {
  final otherExtensions = [
    for (final extension in allowedExtensions)
      if (extension != 'pgn') '.$extension',
  ];
  final options =
      {
        'multiple': allowMultiple,
        'types': [
          {
            'description': 'Chess files',
            'accept': {
              if (allowedExtensions.contains('pgn'))
                'application/x-chess-pgn': ['.pgn'],
              if (otherExtensions.isNotEmpty)
                'application/octet-stream': otherExtensions,
            },
          },
        ],
      }.jsify();
  final JSArray<web.FileSystemFileHandle> picked;
  try {
    picked =
        await web.window
            .callMethod<JSPromise<JSArray<web.FileSystemFileHandle>>>(
              'showOpenFilePicker'.toJS,
              options,
            )
            .toDart;
  } catch (_) {
    return null; // Cancelled (AbortError) or refused.
  }
  final files = <PickedWebFile>[];
  for (final handle in picked.toDart) {
    final extension = p.posix.extension(handle.name).toLowerCase();
    if (extension.isEmpty ||
        !allowedExtensions.contains(extension.substring(1))) {
      continue;
    }
    if (extension == '.pgn') {
      // Ask during the picker's user gesture so later saves can write back.
      // Declining still lets the user work on the browser copy.
      try {
        await handle
            .callMethod<JSPromise<JSString>>(
              'requestPermission'.toJS,
              {'mode': 'readwrite'}.jsify(),
            )
            .toDart;
      } catch (_) {}
    }
    final file = await handle.getFile().toDart;
    files.add(
      PickedWebFile(
        relativePath: file.name,
        readAsBytes:
            () async => (await file.arrayBuffer().toDart).toDart.asUint8List(),
        linkTo:
            extension == '.pgn'
                ? (path) {
                  _listen();
                  _links[path] = handle;
                }
                : null,
      ),
    );
  }
  return files;
}

void _listen() {
  if (_listening) return;
  _listening = true;
  WebFileSystem.instance.onFileChanged = (path) {
    if (!_links.containsKey(path)) return;
    // A save arrives as many small writes; send the settled file once.
    _pendingWrites[path]?.cancel();
    _unwritten[path] ??= UnfinishedWork.begin();
    _pendingWrites[path] = Timer(const Duration(milliseconds: 800), () async {
      _pendingWrites.remove(path);
      // One write at a time, so the newest is also the last to finish.
      final before = _writing[path] ?? Future<void>.value();
      final write = before.then((_) => _writeBack(path));
      _writing[path] = write;
      try {
        await write;
      } finally {
        if (identical(_writing[path], write)) {
          _writing.remove(path);
          // An edit made meanwhile has its own timer and stays counted.
          if (!_pendingWrites.containsKey(path)) {
            _unwritten.remove(path)?.call();
          }
        }
      }
    });
  };
}

Future<void> _writeBack(String path) async {
  final handle = _links[path];
  if (handle == null) return;
  final file = io.File(path);
  if (!file.existsSync()) {
    _links.remove(path); // Renamed or deleted in the app: no longer linked.
    return;
  }
  try {
    final bytes = file.readAsBytesSync();
    final stream = await handle.createWritable().toDart;
    await stream.write(bytes.toJS).toDart;
    await stream.close().toDart;
  } catch (e) {
    // No write permission (declined, or revoked): the app copy still holds
    // the change, and Export saves it.
    // ignore: avoid_print
    print('[web] could not write back $path: $e');
  }
}
