import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart' show XFile;

import 'package:chessever/desktop/services/library_pgn_import_picker.dart';
import 'package:chessever/desktop/services/windows_file_picker_warmup.dart';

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
  test(
    'Windows prepares the import dialog only once across Library visits',
    () async {
      final preparation = warmUpWindowsFilePicker();
      expect(warmUpWindowsFilePicker(), same(preparation));
      await preparation;
      expect(warmUpWindowsFilePicker(), same(preparation));
    },
    skip: !Platform.isWindows,
  );

  testWidgets('dispatches immediately and ignores clicks until cancellation', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    final pending = Completer<List<String>?>();
    var launches = 0;
    Future<List<String>?> open() => pickLibraryPgnDatabasePathsWithRecovery(
      context,
      pick: () {
        launches++;
        return pending.future;
      },
    );

    final first = open();
    expect(launches, 1);
    expect(pickingLibraryFiles.value, isTrue);
    expect(await open(), isNull);
    expect(launches, 1);
    pending.complete(null);
    expect(await first, isNull);
    expect(pickingLibraryFiles.value, isFalse);
    expect(await open(), isNull);
    expect(launches, 2);
  });

  testWidgets('a picker error releases Import for another selection', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    await expectLater(
      pickLibraryPgnDatabasePathsWithRecovery(
        context,
        pick: () => throw StateError('picker failed'),
      ),
      throwsStateError,
    );
    expect(pickingLibraryFiles.value, isFalse);
    const files = ['one.pgn', 'two.cbv'];
    expect(
      await pickLibraryPgnDatabasePathsWithRecovery(
        context,
        pick: () async => files,
      ),
      files,
    );
    expect(pickingLibraryFiles.value, isFalse);
  });

  group('library PGN import picker helpers', () {
    test('extracts non-empty file paths without mutating them', () {
      final files = <PlatformFile>[
        _TestPlatformFile(name: 'one.pgn', path: ' /tmp/one.pgn '),
        _TestPlatformFile(name: 'web.pgn'),
        _TestPlatformFile(name: 'blank.pgn', path: '   '),
        _TestPlatformFile(name: 'two.pgn', path: '/tmp/two.pgn'),
      ];

      expect(libraryPgnImportPathsFromResult(files), <String>[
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
