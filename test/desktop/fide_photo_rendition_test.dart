import 'package:chessever/desktop/widgets/fide_photo_rendition.dart';
import 'package:flutter_test/flutter_test.dart';

const _source =
    'https://oelbsuggrzyqwzmvidju.supabase.co/storage/v1/render/image/public/'
    'player-photos/fide/1503014.jpg?width=300&height=300&resize=cover&quality=80';

/// A player photo is fetched at the size it is drawn, from the same render
/// URL the photo service returns (300 px, about 170 KB), never larger.
void main() {
  test('asks the render endpoint for the drawn size, in a few steps', () {
    final url = Uri.parse(fidePhotoRendition(_source, 104)!);
    expect(url.queryParameters['width'], '128');
    expect(url.queryParameters['height'], '128');
    expect(url.queryParameters['resize'], 'cover');
    expect(url.queryParameters['quality'], '80');
    expect(url.path, Uri.parse(_source).path);
    expect(fidePhotoRenditionStep(1), 64);
    expect(fidePhotoRenditionStep(64), 64);
    expect(fidePhotoRenditionStep(65), 96);
    expect(fidePhotoRenditionStep(190), 192);
  });

  test('keeps the source when the drawn size needs it', () {
    expect(fidePhotoRendition(_source, 250), _source);
    expect(fidePhotoRendition(_source, 900), _source);
  });

  test('leaves other URLs and missing photos alone', () {
    const other = 'https://example.com/photo.jpg?width=300';
    expect(fidePhotoRendition(other, 64), other);
    expect(fidePhotoRendition(null, 64), isNull);
    expect(fidePhotoRendition('', 64), '');
  });
}
