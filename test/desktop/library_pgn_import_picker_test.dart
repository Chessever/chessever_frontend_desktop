import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart' show XFile;

import 'package:chessever/desktop/services/desktop_open_dialog.dart';
import 'package:chessever/desktop/services/library_pgn_import_picker.dart';

final class _TestPlatformFile extends PlatformFile {
  _TestPlatformFile({required this.name, this.path})
    : uri = path == null ? Uri.parse('blob:web/$name') : Uri.file(path);

  @override
  final String name;

  @override
  final String? path;

  @override
  final Uri uri;

  @override
  XFile get xFile => throw UnimplementedError();

  @override
  int? lengthSync() => 10;

  @override
  Future<int?> length() async => 10;

  @override
  Future<Uint8List> readAsBytes() async => Uint8List(0);

  @override
  Stream<Uint8List> readAsByteStream() => const Stream.empty();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('library PGN import picker helpers', () {
    test('extracts non-empty file paths without mutating them', () {
      final files = <PlatformFile>[
        _TestPlatformFile(name: 'one.pgn', path: ' /tmp/one.pgn '),
        _TestPlatformFile(name: 'web.pgn'),
        _TestPlatformFile(name: 'blank.pgn', path: '   '),
        _TestPlatformFile(name: 'two.pgn', path: '/tmp/two.pgn'),
      ];

      expect(pickedFilePaths(files), <String>[
        ' /tmp/one.pgn ',
        '/tmp/two.pgn',
      ]);
    });

    test('uses filename label for a single PGN', () {
      expect(
        libraryPgnImportSourceLabel(<String>[r'C:\Users\Vasif\test.pgn']),
        'test.pgn',
      );
    });
  });
}
