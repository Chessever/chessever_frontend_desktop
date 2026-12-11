import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/services/desktop_build_identity.dart';
import 'package:chessever/desktop/services/desktop_deep_link_router.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/state/active_player.dart';

void main() {
  final currentScheme = DesktopBuildIdentity.current.urlScheme;

  test('Inbox links enter the native reading workspace', () {
    for (final url in [
      'https://chessever.com/inbox',
      'https://chessever.com/app/inbox/',
      '$currentScheme://inbox',
    ]) {
      expect(
        parseDesktopIncomingLink(Uri.parse(url))?.target,
        DesktopIncomingLinkTarget.inbox,
      );
    }
    expect(
      parseDesktopIncomingLink(
        Uri.parse('https://chessever.com.evil.test/inbox'),
      ),
      null,
    );
  });

  test(
    'player profile links select the requested editorial or overview tab',
    () {
      for (final section in [
        PlayerProfileSection.about,
        PlayerProfileSection.overview,
        PlayerProfileSection.news,
      ]) {
        for (final root in [
          'https://chessever.com/player/magnus-carlsen/1503014',
          '$currentScheme://player/1503014',
        ]) {
          final link = parseDesktopIncomingLink(
            Uri.parse('$root/${section.name}'),
          );
          expect(link?.profileSection, section);
        }
      }
    },
  );

  group('parseDesktopBroadcastDeepLink', () {
    test('parses chessever.com broadcast slug and tour id links', () {
      final parsed = parseDesktopBroadcastDeepLink(
        Uri.parse(
          'https://chessever.com/broadcast/45-zalakarosi-sakkfesztival--barczay-laszlo-emlekverseny/4TdB92Cj',
        ),
      );

      expect(parsed, isNotNull);
      expect(
        parsed!.slug,
        '45-zalakarosi-sakkfesztival--barczay-laszlo-emlekverseny',
      );
      expect(parsed.id, '4TdB92Cj');
    });

    test('parses legacy web links with only an event id', () {
      final parsed = parseDesktopBroadcastDeepLink(
        Uri.parse('https://www.chessever.com/broadcast/group_event_123'),
      );

      expect(parsed, isNotNull);
      expect(parsed!.slug, isNull);
      expect(parsed.id, 'group_event_123');
    });

    test('parses custom-scheme broadcast links', () {
      final parsed = parseDesktopBroadcastDeepLink(
        Uri.parse('$currentScheme://broadcast/event-slug/4TdB92Cj'),
      );

      expect(parsed, isNotNull);
      expect(parsed!.slug, 'event-slug');
      expect(parsed.id, '4TdB92Cj');
    });

    test('ignores unrelated chessever links', () {
      expect(
        parseDesktopBroadcastDeepLink(
          Uri.parse('https://chessever.com/pricing'),
        ),
        isNull,
      );
      expect(
        parseDesktopBroadcastDeepLink(
          Uri.parse('https://example.com/broadcast/x/y'),
        ),
        isNull,
      );
    });
  });

  group('parseDesktopGameDeepLink', () {
    test('parses web game links and keeps tour/round query context', () {
      final parsed = parseDesktopGameDeepLink(
        Uri.parse(
          'https://chessever.com/games/5Hkz1dp9?tour=12th-serbian-cup-svetozar-gligoric--open&round=round-5',
        ),
      );

      expect(parsed, isNotNull);
      expect(parsed!.id, '5Hkz1dp9');
      expect(parsed.tour, '12th-serbian-cup-svetozar-gligoric--open');
      expect(parsed.round, 'round-5');
    });

    test('parses custom-scheme game links', () {
      final parsed = parseDesktopGameDeepLink(
        Uri.parse('$currentScheme://games/5Hkz1dp9?tour=open&round=round-5'),
      );

      expect(parsed, isNotNull);
      expect(parsed!.id, '5Hkz1dp9');
      expect(parsed.tour, 'open');
      expect(parsed.round, 'round-5');
    });

    test('parses src=gamebase archive game links', () {
      final parsed = parseDesktopGameDeepLink(
        Uri.parse(
          'https://chessever.com/games/3f1d2c4b-5a6e-4f70-8a9b-0c1d2e3f4a5b?src=gamebase',
        ),
      );

      expect(parsed, isNotNull);
      expect(parsed!.id, '3f1d2c4b-5a6e-4f70-8a9b-0c1d2e3f4a5b');
      expect(parsed.fromGamebase, isTrue);
    });

    test('parses the fen query parameter of a pinned-game link', () {
      final parsed = parseDesktopGameDeepLink(
        Uri.parse(
          'https://chessever.com/games/5Hkz1dp9?fen=rnbqkbnr%2Fpppppppp%2F8%2F8%2F8%2F8%2FPPPPPPPP%2FRNBQKBNR%20w%20KQkq%20-%200%201',
        ),
      );

      expect(
        parsed?.fen,
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      );
    });

    test('drops a fen that is not a real position', () {
      final parsed = parseDesktopGameDeepLink(
        Uri.parse('https://chessever.com/games/5Hkz1dp9?fen=not-a-position'),
      );

      expect(parsed?.fen, isNull);
    });

    test('ignores unrelated game-looking links', () {
      expect(
        parseDesktopGameDeepLink(
          Uri.parse('https://example.com/games/5Hkz1dp9'),
        ),
        isNull,
      );
      expect(
        parseDesktopGameDeepLink(Uri.parse('https://chessever.com/pricing')),
        isNull,
      );
    });
  });

  test('desktopDeepLinkUrisFromArguments keeps only supported deep links', () {
    final uris = desktopDeepLinkUrisFromArguments([
      '--updated',
      'C:/Users/me/game.pgn',
      '$currentScheme://broadcast/event-slug/4TdB92Cj',
      'https://chessever.com/broadcast/slug/group_event_123',
      'https://chessever.com/games/5Hkz1dp9?tour=open&round=round-5',
      'https://chessever.com/pricing',
      '$currentScheme://broadcast/event-slug/4TdB92Cj',
    ]);

    expect(uris.map((uri) => uri.toString()), [
      '$currentScheme://broadcast/event-slug/4TdB92Cj',
      'https://chessever.com/broadcast/slug/group_event_123',
      'https://chessever.com/games/5Hkz1dp9?tour=open&round=round-5',
    ]);
  });

  test('isDesktopRoutableWebDeepLink only allows in-app web routes', () {
    expect(
      isDesktopRoutableWebDeepLink(
        Uri.parse('https://chessever.com/broadcast/slug/4TdB92Cj'),
      ),
      isTrue,
    );
    expect(
      isDesktopRoutableWebDeepLink(
        Uri.parse('https://chessever.com/games/5Hkz1dp9'),
      ),
      isTrue,
    );
    expect(
      isDesktopRoutableWebDeepLink(Uri.parse('https://chessever.com/account')),
      isFalse,
    );
  });

  group('desktopBrowserSafeUri', () {
    test('keeps app-associated account pages in the browser', () {
      final uri = desktopBrowserSafeUri(
        Uri.parse(
          'https://chessever.com/account?source=desktop_app&action=manage_subscription',
        ),
      );

      expect(uri.scheme, 'http');
      expect(uri.host, 'chessever.com');
      expect(uri.path, '/account');
      expect(uri.queryParameters['action'], 'manage_subscription');
    });

    test('does not rewrite non-ChessEver links', () {
      final uri = Uri.parse('https://checkout.stripe.com/c/pay/session');

      expect(desktopBrowserSafeUri(uri), uri);
    });
  });
}
