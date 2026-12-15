import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:chessever/desktop/events/event_artwork.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const cover = 'https://image.lichess.org/display?path=event.webp&sig=abc';
  const official = 'https://chessever.com/events/cover.webp';
  late ui.Image thumbnail;
  late ui.Image artwork;
  setUpAll(() async {
    thumbnail = await createTestImage(width: 8, height: 5);
    artwork = await createTestImage(width: 16, height: 9);
  });
  tearDownAll(() {
    thumbnail.dispose();
    artwork.dispose();
  });

  Future<void> seed(String url, int width, Future<ImageInfo> source) async {
    // Match Home's CachedNetworkImage with its actual memCacheWidth.
    final key = await ResizeImage(
      CachedNetworkImageProvider(url),
      width: width,
    ).obtainKey(ImageConfiguration.empty);
    imageCache.putIfAbsent(key, () => OneFrameImageStreamCompleter(source));
    addTearDown(() => imageCache.evict(key));
  }

  Widget hero(String? image, {String? tourImage}) => MediaQuery(
    data: const MediaQueryData(devicePixelRatio: 1),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: EventHeroArtwork(image: image, width: 176, tourImage: tourImage),
      ),
    ),
  );

  int? paintedWidth(WidgetTester tester) =>
      tester.widget<RawImage>(find.byType(RawImage)).image?.width;

  test('keeps signed URLs intact and resolves website covers', () {
    expect(eventArtworkUrl(' $cover '), cover);
    expect(eventArtworkUrl('/events/cover.webp'), official);
    expect(eventArtworkUrl('  '), isNull);
    expect(eventArtworkUrl('http://example.org/event'), isNull);
    expect(eventArtworkUrl('https://user@example.org/event'), isNull);
  });

  testWidgets(
    'first frame reuses the decoded Home banner at its original width',
    (tester) async {
      await seed(
        cover,
        512,
        SynchronousFuture(ImageInfo(image: artwork.clone())),
      );
      await tester.pumpWidget(hero(null, tourImage: cover));
      expect(paintedWidth(tester), 16);
      expect(
        tester.getSize(find.byType(EventHeroArtwork)),
        const Size(176, 99),
      );
      await tester.pumpWidget(hero(cover));
      expect(paintedWidth(tester), 16);
    },
  );

  testWidgets('a small card stays visible while its larger decode is pending', (
    tester,
  ) async {
    await seed(
      cover,
      128,
      SynchronousFuture(ImageInfo(image: thumbnail.clone())),
    );
    final pending = Completer<ImageInfo>.sync();
    await seed(cover, 256, pending.future);
    await tester.pumpWidget(hero(cover));
    expect(paintedWidth(tester), 8);
    pending.complete(ImageInfo(image: artwork.clone()));
    await tester.pump();
    expect(paintedWidth(tester), 16);
  });

  testWidgets('an existing tour cover bridges only its own catalog request', (
    tester,
  ) async {
    await seed(
      cover,
      128,
      SynchronousFuture(ImageInfo(image: thumbnail.clone())),
    );
    final pending = Completer<ImageInfo>.sync();
    await seed(official, 256, pending.future);
    await tester.pumpWidget(hero('/events/cover.webp', tourImage: cover));
    expect(paintedWidth(tester), 8);
    await tester.pumpWidget(hero('/events/cover.webp'));
    expect(paintedWidth(tester), isNot(8));
    pending.complete(ImageInfo(image: artwork.clone()));
    await tester.pump();
    expect(paintedWidth(tester), 16);
  });
}
