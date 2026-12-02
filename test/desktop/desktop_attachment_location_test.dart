import 'dart:async';

import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/desktop_build_identity.dart';
import 'package:chessever/desktop/services/desktop_file_open_service.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/services/editorial/editorial_links.dart';
import 'package:chessever/desktop/services/editorial/inbox_provider.dart';
import 'package:chessever/desktop/state/community_likes_providers.dart';
import 'package:chessever/desktop/state/desktop_smart_games.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/library_destination.dart';
import 'package:chessever/desktop/state/opening_explorer_seed.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'attachment sources agree on pages, identities and encoded query values',
    () {
      for (final entry
          in {
            'events/current': '/broadcast?tab=current',
            'events/past': '/broadcast?tab=past',
            'profile': '/account',
            'my-space/prep': '/players',
            'my-space/likes': '/my-likes',
            'my-space/library': '/databases',
            'favorites/events': '/favorites/list',
            'board': '/analysis',
            'settings/board': '/broadcast/settings?section=board',
            'my-prep': '/players',
            'library/database': '/databases/twic',
            'inbox/edition': '/app/inbox/edition',
            'players/123/games?name=Test': '/player/123/games?name=Test',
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
            'news/partners/chess-news/123/a-slug':
                '/news/partners/chess-news/123/a-slug',
            'calendar?date=2026-11-08': '/app/calendar?date=2026-11-08',
            'reports/turning-points?date=2026-10-01':
                '/app/reports/turning-points?date=2026-10-01',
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
    await go('explorer?moves=e4%20e5');
    expect(container.read(openingExplorerSeedProvider)?.moves, [
      'e2e4',
      'e7e5',
    ]);
    expect(await go('positions?fen=missing'), false);
    expect(desktopLinkedSmartPreset('super-gm')?.minElo, 2700);
    expect(desktopLinkedSmartPreset('classical')?.formatsAndStates, {
      'standard',
    });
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
}
