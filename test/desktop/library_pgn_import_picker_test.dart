import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart' show XFile;

import 'package:chessever/desktop/services/library_pgn_import_picker.dart';

// The platform interface throws on every pick, so a second dialog is a failure.
final class _UnexpectedFallbackPicker extends FilePickerPlatform {}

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

  group('Windows Library import', () {
    const channel = MethodChannel('chessever.desktop/library_import');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() {
      final previous = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _UnexpectedFallbackPicker();
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        FilePickerPlatform.instance = previous;
      });
    });

    test('filters chess files and preserves Unicode paths in order', () async {
      const paths = [r'C:\Games\対局.cbv', r'C:\Games\Žofia 2.pgn'];
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return paths;
      });

      expect(await pickLibraryPgnDatabasePaths(), paths);
      expect(calls.single.method, 'pickFiles');
      expect(calls.single.arguments, '*.pgn;*.bz2;*.zst;*.cbh;*.cbv');
    });

    test('cancel returns null without opening another picker', () async {
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (_) async {
        calls++;
        return null;
      });

      expect(await pickLibraryPgnDatabasePaths(), isNull);
      expect(calls, 1);
    });

    test('propagates a native picker error', () async {
      messenger.setMockMethodCallHandler(channel, (_) async {
        throw PlatformException(code: 'dialog_failed');
      });

      await expectLater(
        pickLibraryPgnDatabasePaths(),
        throwsA(
          isA<PlatformException>().having(
            (e) => e.code,
            'code',
            'dialog_failed',
          ),
        ),
      );
    });
  }, skip: !Platform.isWindows);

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
