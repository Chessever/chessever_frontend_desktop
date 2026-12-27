import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/services/desktop_build_identity.dart';
import 'package:chessever/desktop/services/desktop_file_open_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DesktopFileOpenService', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('chessever_file_open_');
    });

    tearDown(() async {
      if (await temp.exists()) {
        await temp.delete(recursive: true);
      }
    });

    test('filters startup arguments to local chess paths', () async {
      final pgn = File('${temp.path}/round.pgn');
      final compressedPgn = File('${temp.path}/rounds.pgn.bz2');
      final zip = File('${temp.path}/database.zip');
      final cbz = File('${temp.path}/archive.cbz');
      final cbh = File('${temp.path}/database.cbh');
      final ignored = File('${temp.path}/notes.txt');
      final ignoredGzip = File('${temp.path}/notes.gz');
      await pgn.writeAsString('[Event "x"]\n\n*');
      await compressedPgn.writeAsBytes(const <int>[31, 139, 8, 0]);
      await zip.writeAsBytes(const <int>[80, 75, 3, 4]);
      await cbz.writeAsBytes(const <int>[1, 2, 3]);
      await cbh.writeAsBytes(const <int>[0, 1, 2, 3]);
      await ignored.writeAsString('not chess');
      await ignoredGzip.writeAsBytes(const <int>[31, 139, 8, 0]);

      final paths =
          await DesktopFileOpenService.chessPathsFromArguments(<String>[
            '--some-engine-flag',
            '/updated',
            ignored.path,
            ignoredGzip.path,
            pgn.path,
            compressedPgn.path,
            pgn.path,
            zip.path,
            Uri.file(cbz.path).toString(),
            cbh.path,
            temp.path,
            '${temp.path}/missing.pgn',
          ]);

      expect(paths, <String>[
        pgn.path,
        compressedPgn.path,
        cbh.path,
        temp.path,
        '${temp.path}/missing.pgn',
      ]);
    });

    test('files opened while the app starts wait for the window', () async {
      Future<void> openFromFinder(String path) =>
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .handlePlatformMessage(
                'chessever.desktop/file_open',
                const StandardMethodCodec().encodeMethodCall(
                  MethodCall('openFiles', <String>[path]),
                ),
                (_) {},
              );
      final service = DesktopFileOpenService.instance;
      final launched = '${temp.path}/launched.pgn';
      final early = '${temp.path}/early.pgn';
      final later = '${temp.path}/later.pgn';

      final initial = await service.start(initialArguments: [launched]);
      expect(initial, [launched]);
      // The rest of the boot is still running: nothing listens yet.
      await openFromFinder(early);
      await openFromFinder(launched);

      final opened = <List<String>>[];
      service.listenForOpenPaths(opened.add, initialPaths: initial);
      expect(opened, [
        [launched, early],
      ]);

      await openFromFinder(later);
      await pumpEventQueue();
      expect(opened, [
        [launched, early],
        [later],
      ]);
    });

    test('coerces platform channel payloads', () async {
      final pgn = File('${temp.path}/prep.pgn');
      await pgn.writeAsString('[Event "Prep"]\n\n*');

      expect(
        await DesktopFileOpenService.chessPathsFromPlatformPayload(<Object?>[
          pgn.path,
          7,
          null,
          '${temp.path}/missing.txt',
        ]),
        <String>[pgn.path],
      );
    });

    test('keeps raw Windows drive paths from file-association argv', () async {
      const windowsPath = r'C:\Users\Player\Documents\round.pgn';

      expect(
        await DesktopFileOpenService.chessPathsFromArguments(<String>[
          windowsPath,
        ]),
        const <String>[windowsPath],
      );
    });

    test('does not treat empty launches as single-instance handoffs', () async {
      final pgn = File('${temp.path}/round.pgn');
      await pgn.writeAsString('[Event "x"]\n\n*');

      expect(
        await DesktopFileOpenService.hasForwardableSingleInstancePayload(
          const [],
        ),
        isFalse,
      );
      expect(
        await DesktopFileOpenService.hasForwardableSingleInstancePayload(
          // Engine/runtime flags must not be treated as chess file handoffs.
          <String>['--verbose', 'https://example.com/billing/success'],
        ),
        isFalse,
      );
      expect(
        await DesktopFileOpenService.hasForwardableSingleInstancePayload(
          <String>[pgn.path],
        ),
        isTrue,
      );
    });
    // Windows and Linux open a return from Stripe by starting the app again.
    // It used to stay there, so paying opened a second ChessEver.
    test('a return from checkout reaches the app that is open', () async {
      final scheme = DesktopBuildIdentity.current.urlScheme;
      for (final path in [
        'success?session_id=cs_test_example',
        'cancel',
        'collection-success?session_id=cs_test_example',
        'collection-cancel',
      ]) {
        final link = '$scheme://billing/$path';
        expect(
          await DesktopFileOpenService.hasForwardableSingleInstancePayload([
            link,
          ]),
          isTrue,
          reason: link,
        );
        final payload = DesktopFileOpenService.singleInstancePayloadForPaths(
          const [],
          links: [Uri.parse(link)],
        );
        expect(
          DesktopFileOpenService.attachmentLinksFromSingleInstancePayload(
            payload,
          ),
          [Uri.parse(link)],
        );
      }
      for (final link in [
        '$scheme://billing/anything-else',
        'another-app://billing/success',
      ]) {
        expect(
          await DesktopFileOpenService.hasForwardableSingleInstancePayload([
            link,
          ]),
          isFalse,
          reason: link,
        );
      }
    });
    test(
      'encodes single-instance handoff payloads as filtered chess paths',
      () async {
        final pgn = File('${temp.path}/round.pgn');
        final ignored = File('${temp.path}/notes.txt');
        await pgn.writeAsString('[Event "x"]\n\n*');
        await ignored.writeAsString('not chess');

        final payload = DesktopFileOpenService.singleInstancePayloadForPaths(
          <String>[pgn.path, ignored.path, pgn.path],
        );

        expect(
          await DesktopFileOpenService.chessPathsFromSingleInstancePayload(
            payload,
          ),
          <String>[pgn.path],
        );
        expect(
          await DesktopFileOpenService.chessPathsFromSingleInstancePayload(
            'not-json',
          ),
          isEmpty,
        );
      },
    );
  });
}
