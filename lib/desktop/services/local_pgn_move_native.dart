import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

typedef _PathsC = Int32 Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _Paths = int Function(Pointer<Utf8>, Pointer<Utf8>);

/// Local PGN renames never overwrite an existing file, even if another process
/// creates the destination after validation. File.rename alone cannot promise it.
///
/// A disk can lack the first ways: exFAT and FAT sticks have no hard links, and
/// network drives often know neither. Each way leaves [source] whole when it
/// fails, so the next one may try. Killed at any moment, the games are there
/// under the old name, the new one or, between link and unlink, both.
void moveLocalPgnWithoutReplacing(String source, String destination) {
  if (Platform.isWindows) return _moveOnWindows(source, destination);
  _refuseExisting(destination);
  for (final move in [_renameExclusively, _linkAndUnlink]) {
    if (move(source, destination)) return;
    // A network drive can report a failure for a move it has made.
    if (!_exists(source) && _exists(destination)) return;
    _refuseExisting(destination);
  }
  moveLocalPgnThroughPlaceholder(source, destination);
}

bool _exists(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false) !=
    FileSystemEntityType.notFound;

void _refuseExisting(String destination) {
  if (!_exists(destination)) return;
  throw FileSystemException(
    'Cannot rename database; destination already exists.',
    destination,
  );
}

void _moveOnWindows(String source, String destination) {
  final move = DynamicLibrary.open('kernel32.dll').lookupFunction<
    Int32 Function(Pointer<Utf16>, Pointer<Utf16>),
    int Function(Pointer<Utf16>, Pointer<Utf16>)
  >('MoveFileW');
  final from = source.toNativeUtf16();
  final to = destination.toNativeUtf16();
  try {
    if (move(from, to) == 0) {
      throw FileSystemException(
        'Cannot rename database; destination may exist or file is in use.',
        destination,
      );
    }
  } finally {
    calloc.free(from);
    calloc.free(to);
  }
}

T _withPaths<T>(
  String source,
  String destination,
  T Function(Pointer<Utf8> from, Pointer<Utf8> to) body,
) {
  final from = source.toNativeUtf8();
  final to = destination.toNativeUtf8();
  try {
    return body(from, to);
  } finally {
    calloc.free(from);
    calloc.free(to);
  }
}

/// One step in the kernel. False when this disk or system does not know it.
bool _renameExclusively(String source, String destination) {
  final libc = DynamicLibrary.process();
  return _withPaths(source, destination, (from, to) {
    if (Platform.isMacOS) {
      if (!libc.providesSymbol('renamex_np')) return false;
      const renameExcl = 4;
      return libc.lookupFunction<
            Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Uint32),
            int Function(Pointer<Utf8>, Pointer<Utf8>, int)
          >('renamex_np')(from, to, renameExcl) ==
          0;
    }
    if (!libc.providesSymbol('renameat2')) return false;
    const atFdCwd = -100, renameNoReplace = 1;
    return libc.lookupFunction<
          Int32 Function(Int32, Pointer<Utf8>, Int32, Pointer<Utf8>, Uint32),
          int Function(int, Pointer<Utf8>, int, Pointer<Utf8>, int)
        >('renameat2')(atFdCwd, from, atFdCwd, to, renameNoReplace) ==
        0;
  });
}

/// link is exclusive, unlike POSIX rename. False when it was refused.
bool _linkAndUnlink(String source, String destination) {
  final libc = DynamicLibrary.process();
  final link = libc.lookupFunction<_PathsC, _Paths>('link');
  final unlink = libc.lookupFunction<
    Int32 Function(Pointer<Utf8>),
    int Function(Pointer<Utf8>)
  >('unlink');
  return _withPaths(source, destination, (from, to) {
    if (link(from, to) != 0) return false;
    // The old name can be gone although its removal was reported as failed.
    // The new name is then the only one, and stays.
    if (unlink(from) != 0 && _exists(source)) {
      unlink(to);
      throw FileSystemException('Cannot remove old database name.', source);
    }
    return true;
  });
}

/// For disks without either: takes the new name with an empty file of our own,
/// which only one process can do, and renames over that.
@visibleForTesting
void moveLocalPgnThroughPlaceholder(String source, String destination) {
  final place = File(destination)..createSync(exclusive: true);
  try {
    if (place.lengthSync() != 0) _refuseExisting(destination);
    File(source).renameSync(destination);
  } catch (_) {
    if (place.existsSync()) {
      // Take back the empty file, and nothing that anybody has written.
      if (place.lengthSync() == 0) {
        place.deleteSync();
      } else if (!_exists(source)) {
        return;
      }
    }
    rethrow;
  }
}
