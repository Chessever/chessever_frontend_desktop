import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/widgets/board_share_dialog.dart';

void main() {
  group('boardShareDisplayEvent', () {
    test('returns broadcast name when available', () {
      expect(
        boardShareDisplayEvent({
          'Event': 'Round 9: Board 1',
          'BroadcastName': 'Chicago Open 2026',
        }),
        'Chicago Open 2026',
      );
    });

    test('falls back to event when broadcast name is absent', () {
      expect(
        boardShareDisplayEvent({'Event': 'Round 9: Board 1'}),
        'Round 9: Board 1',
      );
    });

    test('treats empty and unknown values as absent', () {
      expect(
        boardShareDisplayEvent({'BroadcastName': ' ', 'Event': '?'}),
        isNull,
      );
    });

    test('a pairing label gives way to the broadcast slug (Trello #1540)', () {
      expect(
        boardShareDisplayEvent({
          'Event': 'Runde 6: Leonidas, Robert - Falge-Schoenfeld, Almut',
          'White': 'Leonidas, Robert',
          'Black': 'Falge-Schoenfeld, Almut',
          'Site':
              'https://lichess.org/broadcast/43-munsterland-open-34-challengers-2026-challengers/runde-2/2WOr8Rqf/mZ5OWphw',
        }),
        '43 Munsterland Open 34 Challengers 2026 Challengers',
      );
    });
  });

  group('BoardShareRaster', () {
    test('reuses the supplied live capture for copy and download', () async {
      final liveCapture = Uint8List.fromList([1, 2, 3, 4]);
      var fallbackCaptureCalls = 0;
      final raster = BoardShareRaster(
        liveBoardPngBytes: liveCapture,
        fallbackCapture: () async {
          fallbackCaptureCalls++;
          return Uint8List.fromList([9, 9, 9]);
        },
      );

      final copiedBytes = await raster.bytes();
      final downloadedBytes = await raster.bytes();

      expect(identical(copiedBytes, liveCapture), isTrue);
      expect(identical(downloadedBytes, liveCapture), isTrue);
      expect(fallbackCaptureCalls, 0);
    });

    test('captures a non-live fallback only once per dialog session', () async {
      final fallbackCapture = Uint8List.fromList([5, 6, 7]);
      var fallbackCaptureCalls = 0;
      final raster = BoardShareRaster(
        liveBoardPngBytes: null,
        fallbackCapture: () async {
          fallbackCaptureCalls++;
          return fallbackCapture;
        },
      );

      final firstExport = await raster.bytes();
      final secondExport = await raster.bytes();

      expect(identical(firstExport, fallbackCapture), isTrue);
      expect(identical(secondExport, fallbackCapture), isTrue);
      expect(fallbackCaptureCalls, 1);
    });
  });

  test('cloud GIF photo MIME detection uses image signatures', () {
    expect(
      cloudGifPhotoMimeType(
        Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10]),
      ),
      'image/png',
    );
    expect(
      cloudGifPhotoMimeType(Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0])),
      'image/jpeg',
    );
    expect(
      cloudGifPhotoMimeType(
        Uint8List.fromList([
          0x52,
          0x49,
          0x46,
          0x46,
          0,
          0,
          0,
          0,
          0x57,
          0x45,
          0x42,
          0x50,
        ]),
      ),
      'image/webp',
    );
    expect(cloudGifPhotoMimeType(Uint8List.fromList([1, 2, 3])), isNull);
  });
}
