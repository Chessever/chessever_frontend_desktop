import 'package:chessever/desktop/events/live_games.dart';
import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/services/chesscom_archive.dart';
import 'package:chessever/desktop/services/chesscom_archive_feed.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_registry.dart';
import 'package:chessever/desktop/site_pages/site_page_state.dart';
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/web/visitor_computer.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  test(
    'live replay follows the main line and keeps the last complete position',
    () {
      final game = LiveLine('1. e4 {clock} e5 (1... c5) 2. Nf3 Nf6 3. Ke4 *');
      expect(game.uci, ['e2e4', 'e7e5', 'g1f3', 'g8f6']);
      expect(
        game.positions.last.split(' ').first,
        'rnbqkb1r/pppp1ppp/5n2/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R',
      );
    },
  );
  test('a live board sends Toby the clocks of the position it shows', () {
    final line = LiveLine(
      '1. e4 {[%clk 0:03:01]} e5 {[%clk 0:02:59]} 2. Nf3 {[%clk 0:02:40]} *',
    );
    const row = {'last_clock_white': 158, 'last_clock_black': 170};
    expect(line.clocksAfter(3, whiteToMove: false, feed: row), (
      whiteMs: 158000,
      blackMs: 170000,
    ));
    // Stepping back: the PGN's clocks, never the row's.
    expect(line.clocksAfter(2, whiteToMove: true), (
      whiteMs: 181000,
      blackMs: 179000,
    ));
    // One clock is missing: none is sent.
    expect(line.clocksAfter(1, whiteToMove: false), isNull);
    expect(
      LiveLine('1. e4 *').clocksAfter(
        1,
        whiteToMove: false,
        feed: const {'last_clock_white': 158, 'last_clock_black': null},
      ),
      isNull,
    );
  });

  group('a board on /live whose game ends', () {
    Map<String, dynamic> event(List<int> boards, {String round = 'Round 1'}) =>
        {
          'slug': 'open',
          'title': 'Open',
          'round': round,
          'games': [
            for (final board in boards)
              {'id': '$round-$board', 'board_nr': board, 'fen': 'live'},
          ],
        };
    Games row(String id, String status) => Games(
      id: id,
      roundId: 'r',
      roundSlug: 'r',
      tourId: 't',
      tourSlug: 't',
      status: status,
      fen: 'final',
      pgn: '1. e4 $status',
    );
    late LiveBoards boards;
    late Map<String, String> picked;
    LiveEventBoards show(Map<String, dynamic> event) =>
        boards.show([event], picked).single;
    setUp(() {
      boards = LiveBoards();
      picked = {'open': 'Round 1-2'};
    });

    test('stays in its place with its end, until another is opened', () {
      expect(show(event([1, 2, 3])).id, 'Round 1-2');
      expect(boards.toRead, isEmpty);
      var shown = show(event([1, 3]));
      expect(shown.id, 'Round 1-2');
      expect(shown.games.map((game) => game['board_nr']), [1, 2, 3]);
      expect(boards.toRead, {'Round 1-2'});
      boards.read(row('Round 1-2', '0-1'));
      shown = show(event([1, 3]));
      expect(boards.toRead, isEmpty);
      expect(shown.games[1]['status'], '0-1');
      expect(shown.games[1]['fen'], 'final');
      picked = {'open': 'Round 1-3'};
      shown = show(event([1, 3]));
      expect((shown.id, shown.games.length), ('Round 1-3', 2));
    });

    test('stays when it was the last one, for a reader who chose it', () {
      show(event([2]));
      expect(boards.show(const [], picked).single.id, 'Round 1-2');
      expect(boards.show(const [], const {}), isEmpty);
    });

    test('makes room for the next round, and for play that has moved on', () {
      show(event([1, 2]));
      show(event([1]));
      expect(show(event([1, 2], round: 'Round 2')).id, 'Round 2-1');
      // The board that took its place is held in the same way.
      expect(show(event([2], round: 'Round 2')).id, 'Round 2-1');
      boards.read(row('Round 2-1', '*'));
      expect(show(event([2], round: 'Round 2')).id, 'Round 2-2');
    });
  });

  test(
    'the Events globe has an address of its own, and Back leaves it',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      String shown() => container.read(desktopWebLocationProvider);
      const list = '/events?filter=all&status=upcoming';
      await openDesktopWebLocation(Uri.parse(list), container);
      expect(shown(), list);
      final back = captureDesktopWebPage(container);
      await openDesktopWebLocation(Uri.parse('$list&view=globe'), container);
      expect(shown(), '$list&view=globe');
      back();
      expect(shown(), list);
    },
  );

  test('the server can switch the globe off', () {
    expect(EventDirectoryPage({'groups': const []}).globe, isTrue);
    expect(
      EventDirectoryPage({'globe': false, 'groups': const []}).globe,
      isFalse,
    );
  });

  test('every carried page keeps its chessever.com path', () {
    // chessever_web_frontend/src/components/footer.tsx and the marketing
    // routes under src/app/.
    expect(SitePage.about.path, '/about');
    expect(SitePage.faq.path, '/faq');
    expect(SitePage.privacy.path, '/privacy-policy');
    expect(SitePage.terms.path, '/terms-of-use');
    expect(SitePage.apps.path, '/apps');
    expect(SitePage.followchessAlternative.path, '/followchess-alternative');
    expect(SitePage.chessbaseAlternative.path, '/chessbase-alternative');
    for (final page in SitePage.values) {
      expect(SitePage.ofPath(page.path), page);
      expect(SitePage.ofPath('${page.path}/'), page);
      expect(sitePageDocument(page).page, page);
    }
    expect(SitePage.ofPath('/news'), isNull);
  });

  test('public page URLs round-trip to their own app tabs', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    for (final page in SitePage.values) {
      final uri = page.webAppUri;
      expect(uri.origin, 'https://app.chessever.com');
      expect(uri.path, page.path);
      expect(await openDesktopWebLocation(uri, container), isTrue);
      final tab = container.read(desktopTabsProvider).active!;
      expect(tab.kind, TabKind.sitePage);
      expect(container.read(desktopWebLocationProvider), uri.path);
      expect(
        sitePageForTab(tab, container.read(desktopSitePageByTabIdProvider)),
        page,
      );
    }
    expect(
      container
          .read(desktopTabsProvider)
          .tabs
          .where((tab) => tab.kind == TabKind.sitePage),
      hasLength(SitePage.values.length),
    );
  });

  test('Chess.com addresses open the matching Events view', () async {
    final container = ProviderContainer(
      overrides: [
        chesscomArchiveProvider.overrideWith(
          (_) async => (
            editions: [
              ChesscomEdition.fromJson({
                'id': 'titled-tuesday-2026-12-01',
                'series': 'titled-tuesday',
                'name': 'Titled Tuesday',
                'date': '2026-12-01',
                'awards': [
                  {
                    'playerId': 'hikaru-nakamura',
                    'name': 'Hikaru Nakamura',
                    'category': 'placing',
                    'amount': 2500,
                    'fideId': '2016192',
                  },
                ],
              }),
            ],
            fallback: false,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    // Each old address, the view it opens and the address it then shows.
    for (final (path, series, period, leaderboard, year, query, shown) in [
      ('', null, 'current', false, null, '', ''),
      ('/titled-tuesday', 'titled-tuesday', 'current', false, null, '', null),
      ('/results', null, 'past', false, null, '', null),
      (
        '/thursday/results?year=all&q=Hikaru',
        'thursday',
        'past',
        false,
        null,
        'Hikaru',
        '/thursday/results?q=Hikaru',
      ),
      ('/results?year=2026', null, 'past', false, '2026', '', null),
      ('/earnings', null, 'current', true, null, '', null),
      (
        '/titled-tuesday/earnings?q=Nakamura&year=2026',
        'titled-tuesday',
        'current',
        true,
        '2026',
        'Nakamura',
        null,
      ),
      (
        '?series=titled-tuesday&view=earnings',
        'titled-tuesday',
        'current',
        true,
        null,
        '',
        '/titled-tuesday/earnings',
      ),
      // The website has no page for this series, so it stays a filter.
      (
        '/results?series=speed-chess-championship',
        'speed-chess-championship',
        'past',
        false,
        null,
        '',
        null,
      ),
      // An explicit path wins over the old selectors.
      (
        '/thursday/results?series=bullet-brawl&view=earnings',
        'thursday',
        'past',
        false,
        null,
        '',
        '/thursday/results',
      ),
      ('?status=upcoming', null, 'upcoming', false, null, '', null),
    ]) {
      final uri = Uri.parse('$chesscomArchiveRoot$path');
      expect(await openDesktopWebLocation(uri, container), isTrue);
      final tab = container.read(desktopTabsProvider).active!;
      expect(tab.kind, TabKind.events, reason: path);
      final view = container.read(eventDirectoryByTabProvider)[tab.id]!;
      expect(
        (
          view.filter,
          view.series,
          view.period.name,
          view.leaderboard,
          view.year,
          view.query,
        ),
        (
          EventDirectoryFilter.chesscom,
          series,
          period,
          leaderboard,
          year,
          query,
        ),
        reason: path,
      );
      expect(
        container.read(desktopWebLocationProvider),
        '$chesscomArchiveRoot${shown ?? path}',
      );
    }
    expect(container.read(desktopTabsProvider).tabs, hasLength(1));

    for (final (path, kind, shown) in [
      (
        '/editions/titled-tuesday-2026-12-01',
        TabKind.eventDetail,
        '/events/titled-tuesday/results?edition=titled-tuesday-2026-12-01',
      ),
      (
        '/editions/3-0-thursday-2026-12-17-3',
        TabKind.eventDetail,
        '/events/thursday/results?edition=3-0-thursday-2026-12-17-3',
      ),
      (
        '/editions/chesscom-open-2026-playoffs',
        TabKind.events,
        '/events/chesscom/chesscom-open/results',
      ),
      (
        '/players/hikaru-nakamura',
        TabKind.playerProfile,
        '/player/hikaru-nakamura/2016192/overview',
      ),
      (
        '/players/unknown-player',
        TabKind.events,
        '/events/chesscom/earnings?q=unknown+player',
      ),
    ]) {
      final uri = Uri.parse('$chesscomArchiveRoot$path');
      expect(await openDesktopWebLocation(uri, container), isTrue);
      expect(container.read(desktopTabsProvider).active?.kind, kind);
      expect(container.read(desktopWebLocationProvider), shown);
    }
  });

  test('the download alias retains its full app location', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final uri = Uri.parse('/download/app');
    expect(SitePage.ofPath(uri.path), SitePage.download);
    expect(await openDesktopWebLocation(uri, container), isTrue);
    expect(container.read(desktopWebLocationProvider), '/download/app');
    expect(container.read(desktopTabsProvider).active?.kind, TabKind.sitePage);
    expect(SitePage.ofPath('/download/windows'), isNull);
  });

  test(
    'website page links open one in-app tab per page, never the browser',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final website = <Uri>[];
      Future<bool> open(Uri uri) async {
        website.add(uri);
        return true;
      }

      expect(
        await openDesktopAttachment(
          Uri.parse('https://chessever.com/privacy-policy'),
          container,
          openWebsite: open,
        ),
        true,
      );
      final tabs = container.read(desktopTabsProvider);
      expect(tabs.active?.kind, TabKind.sitePage);
      expect(tabs.active?.title, 'Privacy policy');
      final privacyTab = tabs.active!.id;

      expect(
        await openDesktopWebLocation(
          Uri.parse('/terms-of-use'),
          container,
          openWebsite: open,
        ),
        true,
      );
      expect(container.read(desktopTabsProvider).active?.title, 'Terms of use');

      // Opening Privacy again returns to its tab instead of adding one.
      await openDesktopWebLocation(
        Uri.parse('/privacy-policy'),
        container,
        openWebsite: open,
      );
      final after = container.read(desktopTabsProvider);
      expect(after.active?.id, privacyTab);
      expect(after.tabs.where((t) => t.kind == TabKind.sitePage), hasLength(2));
      expect(website, isEmpty);
      expect(
        desktopAttachmentLocation(
          Uri.parse('https://chessever.com/faq'),
        )?.website,
        false,
      );
    },
  );

  test('a #section link records the anchor for the page tab', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    Future<bool> open(Uri uri) async => true;
    await openDesktopWebLocation(
      Uri.parse('/terms-of-use#billing'),
      container,
      openWebsite: open,
    );
    final tabId = container.read(desktopTabsProvider).active!.id;
    expect(
      container.read(desktopSitePageAnchorByTabIdProvider)[tabId],
      'billing',
    );
    // Reopening without a fragment clears a stale one.
    await openDesktopWebLocation(
      Uri.parse('/terms-of-use'),
      container,
      openWebsite: open,
    );
    expect(
      container.read(desktopSitePageAnchorByTabIdProvider).containsKey(tabId),
      isFalse,
    );
  });

  test(
    'creator cohort paths and queries survive tab and browser restores',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      const selected = '/watch/creators/language/french?gender=women&q=Botez';
      expect(
        await openDesktopWebLocation(Uri.parse(selected), container),
        isTrue,
      );
      expect(container.read(desktopWebLocationProvider), selected);
      final restore = captureDesktopWebPage(container);

      const other = '/watch/creators/language/german?activity=all';
      expect(await openDesktopWebLocation(Uri.parse(other), container), isTrue);
      expect(container.read(desktopWebLocationProvider), other);
      restore();
      expect(container.read(desktopWebLocationProvider), selected);
    },
  );

  test('Premium plan links stay in Flutter and retain the selection', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    for (final query in [
      'view=plans',
      'view=plans&interval=lifetime',
      'interval=month',
      'interval=year',
      'interval=lifetime',
    ]) {
      final uri = Uri.parse('https://chessever.com/premium?$query');
      expect(desktopAttachmentLocation(uri), (location: uri, website: false));
      expect(await openDesktopWebLocation(uri, container), isTrue);
      expect(container.read(desktopWebLocationProvider), '/premium?$query');
    }
    for (final query in [
      'action=checkout',
      'promo_code=partner',
      'return_to=desktop',
    ]) {
      final uri = Uri.parse('https://chessever.com/premium?$query');
      expect(desktopAttachmentLocation(uri), (location: uri, website: true));
    }
  });

  test('a restored tab finds its page by title', () {
    const tab = DesktopTab(id: 't9', kind: TabKind.sitePage, title: 'FAQ');
    expect(sitePageForTab(tab, const {}), SitePage.faq);
    expect(sitePageForTab(tab, const {'t9': SitePage.about}), SitePage.about);
  });

  test('a tab restored under a former label still finds its page', () {
    const tab = DesktopTab(
      id: 't10',
      kind: TabKind.sitePage,
      title: 'Give Premium',
    );
    expect(SitePage.gift.label, 'Gift Premium');
    expect(sitePageForTab(tab, const {}), SitePage.gift);
  });

  test('only a real computer is offered the desktop download first', () {
    String? computer(
      TargetPlatform platform, {
      String userAgent = 'Mozilla/5.0',
      bool touchFirst = false,
    }) => computerFor(
      platform: platform,
      userAgent: userAgent,
      touchFirst: touchFirst,
    );

    expect(computer(TargetPlatform.windows), 'windows');
    expect(computer(TargetPlatform.macOS), 'macos');
    expect(computer(TargetPlatform.linux), 'linux');
    expect(computer(TargetPlatform.android), isNull);
    expect(computer(TargetPlatform.iOS), isNull);
    // An Android tablet that asks for the desktop site, a Chromebook, and
    // search engines, which keep the page they know.
    expect(computer(TargetPlatform.linux, touchFirst: true), isNull);
    for (final agent in [
      'Mozilla/5.0 (X11; CrOS x86_64 14541.0.0) Chrome/143.0.0.0',
      'Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)',
      'facebookexternalhit/1.1',
    ]) {
      expect(computer(TargetPlatform.linux, userAgent: agent), isNull);
    }
    // The installed app is not a visitor.
    expect(visitorComputer(), isNull);
  });
}
