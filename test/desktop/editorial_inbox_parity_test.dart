import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/services/editorial/editorial_links.dart';
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/shell/desktop_main_routes.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';

void main() {
  test(
    'mobile aliases, numbered shortcuts and access rules retain their destinations',
    () {
      expect(desktopMainRouteShortcutNumber(DesktopPane.inbox), isNull);
      expect(desktopMainRouteShortcutNumber(DesktopPane.collections), isNull);
      expect(desktopMainRouteShortcutNumber(DesktopPane.play), 8);
      for (final entry
          in {
            'inbox': '/app/inbox',
            'library': '/library',
            'my-prep': '/players',
            'my-likes': '/my-likes',
            'collections': '/collections',
          }.entries) {
        for (final prefix in ['', '/app']) {
          expect(
            desktopAttachmentLocation(
              Uri.parse('https://chessever.com$prefix/${entry.key}/'),
            )?.location.path,
            entry.value,
          );
        }
      }
      expect(
        desktopEditorialPageRequiresPremium(
          Uri.parse('https://chessever.com/play'),
        ),
        true,
      );
      expect(
        desktopEditorialPageRequiresPremium(
          Uri.parse('https://chessever.com/app/reports'),
        ),
        true,
      );
      for (final hub in ['feed', 'likes', 'miniatures', 'my-prep', 'library']) {
        expect(
          desktopEditorialPageRequiresPremium(
            Uri.parse('https://chessever.com/$hub'),
          ),
          false,
        );
      }
      expect(
        desktopAttachmentLocation(
          Uri.parse('https://chessever.com.evil.test/inbox'),
        ),
        null,
      );
      expect(
        desktopAttachmentLocation(Uri.parse('https://chessever.com:444/inbox')),
        null,
      );
    },
  );

  test('image and link policy matches the production mobile Inbox', () {
    expect(editorialLink('/app/inbox')?.host, 'chessever.com');
    expect(editorialLink('http://example.com/help')?.scheme, 'http');
    for (final unsafe in [
      'javascript:alert(1)',
      'data:text/html,test',
      'https://user@chessever.com/inbox',
    ]) {
      expect(editorialLink(unsafe), null);
    }
    expect(
      editorialImage(
        'https://oelbsuggrzyqwzmvidju.supabase.co/storage/v1/object/public/editorial-inbox/photo.png',
      ),
      isNotNull,
    );
    expect(editorialImage('/news/cover.jpg'), isNotNull);
    for (final unsafe in [
      'https://example.com/pixel.gif',
      'http://chessever.com/cover.jpg',
      'https://chessever.com:444/image',
      'https://oelbsuggrzyqwzmvidju.supabase.co/rest/v1/secrets',
    ]) {
      expect(editorialImage(unsafe), null);
    }
  });
}
