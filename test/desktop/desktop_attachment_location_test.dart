import 'dart:async';

import 'package:chessever/desktop/news/news_providers.dart'
    show
        DesktopNewsFeed,
        desktopNewsFeedProvider,
        desktopNewsSelectedArticleIdProvider;
import 'package:chessever/desktop/reports/reports_providers.dart'
    show reportsQueryProvider;
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/desktop_build_identity.dart';
import 'package:chessever/desktop/services/desktop_file_open_service.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/services/editorial/editorial_links.dart';
import 'package:chessever/desktop/services/position_board.dart';
import 'package:chessever/desktop/services/editorial/inbox_provider.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/community_likes_providers.dart';
import 'package:chessever/desktop/state/desktop_smart_games.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/library_destination.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart'
    show rightRailActivePageProvider;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'attachment sources agree on pages, identities and encoded query values',
    () {
      for (final entry
          in {
            'events/current': '/events?filter=all',
            'events/upcoming': '/events?filter=all&status=upcoming',
            'events/past': '/events?filter=all&status=past',
            'profile': '/app/profile',
            'home/discovery': '/home',
            'my-space/prep': '/players',
            'my-space/likes': '/my-likes',
            'my-space/library': '/databases',
            'favorites/events': '/favorites/list',
            'board': '/analysis',
            'settings': '/app/settings',
            'settings/board': '/app/settings/board',
            'settings/engine': '/app/settings/engine',
            'my-prep': '/players',
            'library/database': '/databases/twic',
            'inbox/edition': '/app/inbox/edition',
            'players/123/games?name=Test': '/player/123/games?name=Test',
            'games/chess.com%3A189867634532': '/games/chess.com:189867634532',
            'games/chess.com:189867634532': '/games/chess.com:189867634532',
            'games/uuid?src=gamebase': '/games/uuid?src=gamebase',
            'collections/book?tab=players': '/collections/book?tab=players',
            'miniatures/games?date=2026-10-10':
                '/app/miniatures/games?date=2026-10-10',
            'likes/week?view=players': '/app/likes/week?view=players',
            'broadcast/group/id/team/Team%20One':
                '/broadcast/group/id/team/Team%20One',
            'broadcast/group/id/round/round2':
                '/broadcast/group/id/round/round2',
            'my-prep/id?tab=build-tree': '/my-prep/id?tab=build-tree',
            'smart-events/gm?tab=events': '/smart-events/gm?tab=events',
            'countrymen/rankings?country=NOR':
                '/countrymen/rankings?country=NOR',
          }.entries) {
        final path = entry.key;
        for (final candidate in [
          '/app/$path',
          'https://chessever.com/app/$path',
          'https://www.chessever.com/app/$path',
          'https://app.chessever.com/app/$path',
          'https://chessever.com/webapp/app/$path',
          'com.chessever.app://app/$path',
          '${DesktopBuildIdentity.current.urlScheme}://app/$path',
        ]) {
          final link = desktopAttachmentLocation(editorialLink(candidate)!);
          expect(link?.website, false, reason: candidate);
          expect(
            link?.location.toString(),
            'https://chessever.com${entry.value}',
            reason: candidate,
          );
        }
      }
    },
  );

  test('only recognized origins and pages enter the workspace', () {
    for (final candidate in [
      'https://chessever.com.evil.test/app/feed',
      'https://user@chessever.com/app/feed',
      'https://chessever.com:444/app/feed',
      'javascript://app/feed',
      'https://chessever.com/account',
      'https://chessever.com/pricing',
      'https://chessever.com/player',
    ]) {
      expect(
        desktopAttachmentLocation(Uri.parse(candidate)),
        isNull,
        reason: candidate,
      );
    }
    expect(
      desktopAttachmentLocation(
        Uri.parse('https://chessever.com/app/collections/id/unknown'),
      )?.website,
      true,
    );
  });

  test(
    'missing workspace surfaces preserve the full handoff and article identities',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final opened = <Uri>[];
      Future<bool> open(Uri uri) async {
        opened.add(uri);
        return true;
      }

      for (final entry
          in {
            'feed': '/app/feed',
            'calendar?date=2026-11-08': '/app/calendar?date=2026-11-08',
          }.entries) {
        expect(
          await openDesktopAttachment(
            Uri.parse('com.chessever.app://app/${entry.key}'),
            container,
            openWebsite: open,
          ),
          true,
        );
        expect(
          await openDesktopWebLocation(
            Uri.parse('/app/${entry.key}'),
            container,
            openWebsite: open,
          ),
          true,
        );
        expect(
          opened.skip(opened.length - 2),
          everyElement(Uri.parse('https://chessever.com${entry.value}')),
        );
      }
    },
  );

  test(
    'News and Reports links open their workspace tabs, not the website',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final website = <Uri>[];
      Future<bool> open(Uri uri) async {
        website.add(uri);
        return true;
      }

      // A ChessEver article, by public address and by app link.
      for (final link in [
        'https://chessever.com/news/828/a-slug',
        'com.chessever.app://app/news/828',
      ]) {
        expect(
          await openDesktopAttachment(
            Uri.parse(link),
            container,
            openWebsite: open,
          ),
          true,
        );
        expect(container.read(desktopTabsProvider).active?.kind, TabKind.news);
        expect(container.read(desktopNewsSelectedArticleIdProvider), '828');
      }
      // A partner article keeps its publisher in the key.
      expect(
        await openDesktopWebLocation(
          Uri.parse('/news/partners/rookreview/170140/title'),
          container,
          openWebsite: open,
        ),
        true,
      );
      expect(
        container.read(desktopNewsSelectedArticleIdProvider),
        'rookreview:170140',
      );
      // The bare list.
      expect(
        await openDesktopWebLocation(
          Uri.parse('/app/news'),
          container,
          openWebsite: open,
        ),
        true,
      );
      expect(container.read(desktopNewsSelectedArticleIdProvider), isNull);

      // Auxiliary News is not offered: its list address and its article
      // links open ChessEver's News list, with no story selected.
      expect(
        await openDesktopWebLocation(
          Uri.parse('/app/auxnews'),
          container,
          openWebsite: open,
        ),
        true,
      );
      expect(container.read(desktopNewsFeedProvider), DesktopNewsFeed.main);
      expect(container.read(desktopNewsSelectedArticleIdProvider), isNull);
      expect(
        await openDesktopAttachment(
          Uri.parse('https://chessever.com/auxnews/623/a-slug'),
          container,
          openWebsite: open,
        ),
        true,
      );
      expect(container.read(desktopNewsFeedProvider), DesktopNewsFeed.main);
      expect(container.read(desktopNewsSelectedArticleIdProvider), isNull);
      // A main News link still opens its article.
      await openDesktopWebLocation(
        Uri.parse('/news/828'),
        container,
        openWebsite: open,
      );
      expect(container.read(desktopNewsFeedProvider), DesktopNewsFeed.main);
      expect(container.read(desktopNewsSelectedArticleIdProvider), '828');

      // The phone's shared Reports form selects the type and the day.
      expect(
        await openDesktopWebLocation(
          Uri.parse('/app/reports/missed_chance?date=2026-10-01'),
          container,
          openWebsite: open,
        ),
        true,
      );
      expect(container.read(desktopTabsProvider).active?.kind, TabKind.reports);
      final reportQuery = container.read(reportsQueryProvider);
      expect(reportQuery.types, ['missed_chance']);
      expect(reportQuery.dateFrom, DateTime.utc(2026, 10, 1));
      expect(reportQuery.dateTo, DateTime.utc(2026, 10, 1));
      // Unknown or retired types open All.
      expect(
        await openDesktopWebLocation(
          Uri.parse('/app/reports/deadlock'),
          container,
          openWebsite: open,
        ),
        true,
      );
      expect(container.read(reportsQueryProvider).isDefault, isTrue);
      expect(website, isEmpty);
    },
  );

  test('links set real shell state in cold and reused workspaces', () async {
    final container = ProviderContainer(
      overrides: [
        inboxProvider.overrideWith((_) => InboxController.inactive()),
      ],
    );
    addTearDown(container.dispose);
    Future<bool> go(String path) => openDesktopAttachment(
      Uri.parse('https://chessever.com/app/$path'),
      container,
    );
    await go('my-space/likes');
    expect(container.read(libraryDestinationRequestProvider)?.$2, isNotNull);
    final library = container.read(desktopTabsProvider).activeId;
    await go('my-space/library');
    expect(container.read(desktopTabsProvider).activeId, library);
    expect(container.read(libraryDestinationRequestProvider), (2, null));
    await go('profile');
    expect(
      container.read(desktopTabsProvider).active?.kind,
      TabKind.userProfile,
    );
    await go('board');
    expect(container.read(desktopTabsProvider).active?.kind, TabKind.board);
    final scratch = container.read(desktopTabsProvider).activeId;
    await go('board?fen=4k3/8/8/8/8/8/8/4K3%20w%20-%20-%200%201');
    expect(container.read(desktopTabsProvider).activeId, isNot(scratch));
    await go('likes/players');
    expect(
      container.read(communityLikesSectionProvider),
      CommunityLikesSection.players,
    );
    await go('likes/about');
    expect(
      container.read(communityLikesSectionProvider),
      CommunityLikesSection.about,
    );
    await go('inbox/edition-1');
    final id = container.read(desktopTabsProvider).activeId!;
    expect(container.read(desktopInboxSelectionProvider(id))?.$2, 'edition-1');
    await go('inbox');
    expect(container.read(desktopInboxSelectionProvider(id)), null);
    await go('search');
    expect(container.read(desktopSearchRequestedProvider), isTrue);
    // Explorer links open a new board on the position, its Explorer showing.
    for (final (link, pgn) in [
      ('explorer?moves=e4%20e5', '1.e4 e5 *'),
      ('explorer?moves=1.e4%20e5', '1.e4 e5 *'),
      ('openings/C20', '1.e4 e5 *'),
      ('openings/C20?moves=e2e4.e7e5.g1f3', '1.e4 e5 2.Nf3 *'),
      ('explorer', '*'),
    ]) {
      final before = container.read(desktopTabsProvider).activeId;
      expect(await go(link), true, reason: link);
      final tab = container.read(desktopTabsProvider).active!;
      expect(tab.id, isNot(before), reason: link);
      expect(tab.kind, TabKind.board, reason: link);
      expect(container.read(rightRailActivePageProvider(tab.id)), 1);
      final game = container.read(boardTabGameArgsByTabIdProvider)[tab.id]!;
      expect(game.pgn, pgn, reason: link);
    }
    await go('positions?fen=4k3/8/8/8/8/8/8/4K3%20w%20-%20-%200%201');
    final lone = container.read(desktopTabsProvider).activeId!;
    expect(
      container.read(boardTabGameArgsByTabIdProvider)[lone]!.pgn,
      '[SetUp "1"]\n[FEN "4k3/8/8/8/8/8/8/4K3 w - - 0 1"]\n\n*',
    );
    expect(await go('positions?fen=missing'), false);
    // Play from here on an opening page: the board and its own dialog. A line
    // that cannot be read opens the Play page.
    await go('play?moves=e2e4.c7c5');
    final play = container.read(desktopTabsProvider).active!;
    expect(play.kind, TabKind.board);
    expect(container.read(playFromHereRequestProvider)?.tabId, play.id);
    expect(
      container.read(boardTabGameArgsByTabIdProvider)[play.id]!.pgn,
      '1.e4 c5 *',
    );
    await go('play?moves=e2e5');
    expect(container.read(desktopTabsProvider).active!.kind, TabKind.play);
    expect(desktopLinkedSmartPreset('super-gm')?.minElo, 2700);
    expect(desktopLinkedSmartPreset('classical')?.formatsAndStates, {
      'standard',
    });
  });

  test('web-only broadcast pages hand off, lichess shapes stay workspace', () {
    for (final path in [
      'broadcast/editor',
      'broadcast/signin',
      'broadcast/some-hub',
      'broadcast/4TdB92Cj/teams',
      'openings',
      'openings/sicilian-defense/najdorf-variation',
    ]) {
      final link = desktopAttachmentLocation(
        Uri.parse('https://chessever.com/$path'),
      );
      expect(link?.website, true, reason: path);
    }
    // The desktop workspace reservations under /broadcast/ stay in-app.
    for (final path in [
      'broadcast/hubs',
      'broadcast/settings',
      'broadcast/settings?section=board',
    ]) {
      final link = desktopAttachmentLocation(
        Uri.parse('https://chessever.com/$path'),
      );
      expect(link?.website, false, reason: path);
    }
    // Lichess-shaped paths are workspace links the router reads.
    for (final path in [
      'broadcast/tour/round-6/AbCd1234/xYz45678',
      'broadcast/tour/round-6/AbCd1234',
    ]) {
      final link = desktopAttachmentLocation(
        Uri.parse('https://chessever.com/$path'),
      );
      expect(link?.website, false, reason: path);
      expect(link?.location.path, '/$path', reason: path);
    }
  });

  test(
    'OS cold-start delivery waits for shell, coalesces duplicates and drains in order',
    () async {
      final first = Uri.parse('https://chessever.com/app/feed');
      final second = Uri.parse('https://chessever.com/app/news');
      final opened = <Uri>[];
      final gate = Completer<void>();
      final delivery = DesktopAttachmentDelivery((uri) async {
        opened.add(uri);
        if (uri == first) await gate.future;
        return true;
      });
      delivery.deliver(first);
      delivery.deliver(first);
      final done = delivery.deliver(second);
      expect(opened, isEmpty);
      delivery.ready();
      await Future<void>.delayed(Duration.zero);
      expect(opened, [first]);
      gate.complete();
      await done;
      expect(opened, [first, second]);
      expect(
        DesktopFileOpenService.attachmentLinksFromSingleInstancePayload(
          '{"links":["https://example.com/pricing","https://chessever.com/app/feed"]}',
        ),
        [first],
      );
    },
  );

  test('files from the system wait for the app and open one by one', () async {
    final opened = <String>[];
    final reading = Completer<void>();
    final delivery = DesktopAttachmentDelivery((_) async {
      opened.add('link');
      return true;
    });
    unawaited(
      delivery
          .deliverFiles(() async {
            opened.add('first');
            await reading.future;
            throw StateError('locked');
          })
          .catchError((Object _) {}),
    );
    final second = delivery.deliverFiles(() async => opened.add('second'));
    await pumpEventQueue();
    expect(opened, isEmpty);

    delivery.ready();
    await delivery.deliver(Uri.parse('https://chessever.com/app/feed'));
    expect(opened, ['first', 'link'], reason: 'a long import holds up no link');

    reading.complete();
    await second;
    expect(opened, ['first', 'link', 'second']);
  });
}
