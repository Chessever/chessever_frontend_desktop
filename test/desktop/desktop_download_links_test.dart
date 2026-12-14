import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'all desktop installers stay external and use HTTPS on the first hop',
    () {
      for (final name in [
        'Chessever.dmg',
        'Chessever-intel.dmg',
        'Chessever-Setup.exe',
        'Chessever.deb',
      ]) {
        final installer = Uri.https(
          'chessever.com',
          '/updates/desktop/downloads/$name',
          {'source': 'desktop'},
        );
        expect(desktopAttachmentLocation(installer), isNull);
        expect(desktopBrowserSafeUri(installer), installer);
      }
    },
  );

  test('store links stay external and preserve the store identity', () {
    for (final url in [
      'https://apps.apple.com/us/app/chessever/id6752567269',
      'https://play.google.com/store/apps/details?id=com.chessEver.app',
    ]) {
      final store = Uri.parse(url);
      expect(desktopAttachmentLocation(store), isNull);
      expect(desktopBrowserSafeUri(store), store);
    }
  });
}
