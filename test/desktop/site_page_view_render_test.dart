import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/panes/desktop_site_page_pane.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/services/editorial/editorial_links.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_registry.dart';
import 'package:chessever/desktop/site_pages/site_page_state.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/widgets/credited_player_portrait.dart';
import 'package:chessever/desktop/widgets/desktop_quick_list_toggles.dart';
import 'package:chessever/desktop/widgets/creator_channel_avatar.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';

import 'support/watch_library_fixture.dart';

const _doc = SitePageDocument(
  page: SitePage.about,
  title: 'Synthetic page',
  description: 'A standfirst that sets the page up.',
  updated: 'July 1, 2026',
  blocks: <SitePageBlock>[
    SiteParagraph(<SiteSpan>[
      SiteSpan('Read about '),
      SiteSpan('Premium plans', href: '/premium'),
      SiteSpan(' and '),
      SiteSpan('the bold part', bold: true),
      SiteSpan('.'),
    ]),
    SiteHeading('First section'),
    SiteList(<List<SiteSpan>>[
      <SiteSpan>[SiteSpan('Bullet one')],
      <SiteSpan>[SiteSpan('Bullet two')],
    ]),
    SiteList(<List<SiteSpan>>[
      <SiteSpan>[SiteSpan('Step one')],
      <SiteSpan>[SiteSpan('Step two')],
    ], ordered: true),
    SiteHeading('Facts', level: 3),
    SiteFacts(<SiteFact>[
      SiteFact('Platforms', 'macOS, Windows, Linux'),
      SiteFact('Price', 'Free to download'),
    ], title: 'Key facts'),
    SiteHeading('Questions'),
    SiteFaqs(<SiteFaq>[
      SiteFaq('Is it free?', <SiteSpan>[SiteSpan('Answer about pricing.')]),
      SiteFaq('Is it fast?', <SiteSpan>[SiteSpan('Answer about speed.')]),
    ]),
    SiteHeading('Comparison'),
    SiteTable(
      title: 'ChessEver vs others',
      columns: <String>['Feature', 'ColA', 'ColB'],
      rows: <List<String>>[
        <String>['Live boards', 'YesA1', 'NoB1'],
        <String>['A much longer row label that wraps', 'YesA2', 'NoB2'],
      ],
    ),
    SiteHeading('More'),
    SiteLinks(<SiteLink>[
      SiteLink(
        label: 'Read the FAQ',
        href: '/faq',
        description: 'Quick answers.',
      ),
    ], title: 'Related pages'),
    SiteCallToAction(label: 'Explore Desktop', href: '/desktop'),
  ],
);

Widget _app(
  Widget child,
  List<Uri> opened, {
  List<Override> extra = const [],
}) => ProviderScope(
  overrides: [
    desktopEditorialLinkOpenerProvider.overrideWithValue((context, uri) async {
      opened.add(uri);
    }),
    ...extra,
  ],
  child: MaterialApp(home: Scaffold(body: child)),
);

Future<void> _pump(
  WidgetTester tester,
  Widget child,
  List<Uri> opened, {
  Size size = const Size(1400, 900),
  List<Override> extra = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(child, opened, extra: extra));
  await tester.pump();
  // forui's tappables start short timers on press; let them finish.
  addTearDown(() => tester.pump(const Duration(seconds: 1)));
}

/// A page long enough that every section can reach the top edge.
SitePageDocument _longDoc() => SitePageDocument(
  page: SitePage.privacy,
  title: 'Long page',
  description: 'Many sections.',
  blocks: <SitePageBlock>[
    for (var s = 0; s < 8; s++) ...[
      SiteHeading('Section $s'),
      for (var p = 0; p < 6; p++)
        SiteParagraph(<SiteSpan>[
          SiteSpan('Paragraph $p of section $s. ' * 12),
        ]),
    ],
  ],
);

Future<void> _scrollTo(WidgetTester tester, Finder finder) =>
    tester.scrollUntilVisible(
      finder,
      200,
      scrollable:
          find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
    );

void main() {
  testWidgets('renders the header and every block type', (tester) async {
    final opened = <Uri>[];
    await _pump(tester, const SitePageView(document: _doc), opened);

    expect(find.text('Synthetic page'), findsOneWidget);
    expect(find.text('A standfirst that sets the page up.'), findsOneWidget);
    expect(find.text('Last updated July 1, 2026'), findsOneWidget);
    expect(find.text('On chessever.com'), findsOneWidget);
    expect(find.text('First section'), findsWidgets);
    expect(find.text('Bullet one'), findsOneWidget);
    expect(find.text('1.'), findsOneWidget);
    expect(find.text('2.'), findsOneWidget);
    expect(find.text('Platforms'), findsOneWidget);
    expect(find.text('macOS, Windows, Linux'), findsOneWidget);

    await _scrollTo(tester, find.text('Explore Desktop'));
    expect(find.text('Read the FAQ'), findsOneWidget);
    expect(find.text('Quick answers.'), findsOneWidget);
  });

  testWidgets('an inline link resolves against chessever.com and opens', (
    tester,
  ) async {
    final opened = <Uri>[];
    await _pump(tester, const SitePageView(document: _doc), opened);

    await tester.tapOnText(find.textRange.ofSubstring('Premium plans'));
    await tester.pump();
    expect(opened, [Uri.parse('https://chessever.com/premium')]);
  });

  testWidgets('an inline link opens from the keyboard', (tester) async {
    final opened = <Uri>[];
    await _pump(tester, const SitePageView(document: _doc), opened);

    final focus = tester.widget<Focus>(
      find
          .descendant(
            of: find.byType(SiteRichText).first,
            matching: find.byType(Focus),
          )
          .last,
    );
    focus.focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(opened, [Uri.parse('https://chessever.com/premium')]);
  });

  testWidgets('the call to action and related links open their pages', (
    tester,
  ) async {
    final opened = <Uri>[];
    await _pump(tester, const SitePageView(document: _doc), opened);

    await _scrollTo(tester, find.text('Explore Desktop'));
    await tester.tap(find.text('Explore Desktop'));
    await tester.pump();
    await tester.tap(find.text('Read the FAQ'));
    await tester.pump();
    expect(opened, [
      Uri.parse('https://chessever.com/desktop'),
      Uri.parse('https://chessever.com/faq'),
    ]);
  });

  testWidgets('a question opens and closes', (tester) async {
    final opened = <Uri>[];
    await _pump(tester, const SitePageView(document: _doc), opened);

    await _scrollTo(tester, find.text('Is it fast?'));
    expect(find.text('Answer about pricing.'), findsNothing);

    await tester.tap(find.text('Is it free?'));
    await tester.pumpAndSettle();
    expect(find.text('Answer about pricing.'), findsOneWidget);
    expect(find.text('Answer about speed.'), findsNothing);

    await tester.tap(find.text('Is it free?'));
    await tester.pumpAndSettle();
    expect(find.text('Answer about pricing.'), findsNothing);
  });

  testWidgets('table cells line up by column', (tester) async {
    final opened = <Uri>[];
    await _pump(tester, const SitePageView(document: _doc), opened);

    await _scrollTo(tester, find.text('NoB2'));
    double left(String text) => tester.getTopLeft(find.text(text)).dx;
    double top(String text) => tester.getTopLeft(find.text(text)).dy;

    expect(left('Live boards'), left('Feature'));
    expect(left('YesA1'), left('ColA'));
    expect(left('YesA2'), left('ColA'));
    expect(left('NoB1'), left('ColB'));
    expect(left('NoB2'), left('ColB'));
    // Cells of one row share a top edge, whatever the label's length.
    expect(top('YesA2'), top('A much longer row label that wraps'));
    expect(top('NoB2'), top('YesA2'));
    expect(left('ColA'), greaterThan(left('Feature')));
    expect(left('ColB'), greaterThan(left('ColA')));
  });

  testWidgets('wide panes list the headings and jump to one', (tester) async {
    final opened = <Uri>[];
    await _pump(tester, SitePageView(document: _longDoc()), opened);

    expect(find.text('On this page'), findsOneWidget);
    final toc = find.byKey(const ValueKey('site_toc_5'));
    expect(toc, findsOneWidget);
    await tester.tap(toc);
    await tester.pumpAndSettle();

    final heading = find.descendant(
      of: find.byType(CustomScrollView),
      matching: find.text('Section 5'),
    );
    expect(heading, findsOneWidget);
    final y = tester.getTopLeft(heading).dy;
    expect(y, greaterThanOrEqualTo(0));
    expect(y, lessThan(80));

    // The contents follow the section being read.
    final entry = tester.widget<Text>(
      find.descendant(of: toc, matching: find.text('Section 5')),
    );
    expect(entry.style?.fontWeight, FontWeight.w600);
  });

  testWidgets('narrow panes have no table of contents', (tester) async {
    final opened = <Uri>[];
    await _pump(
      tester,
      const SitePageView(document: _doc),
      opened,
      size: const Size(1000, 900),
    );
    expect(find.text('On this page'), findsNothing);
  });

  testWidgets('PageDown and End scroll the page', (tester) async {
    final opened = <Uri>[];
    await _pump(
      tester,
      const SitePageView(document: _doc),
      opened,
      size: const Size(900, 500),
    );
    final scrollable = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final focus = tester.widget<Focus>(
      find
          .descendant(
            of: find.byType(SiteRichText).first,
            matching: find.byType(Focus),
          )
          .last,
    );
    focus.focusNode!.requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(scrollable.position.pixels, greaterThan(0));

    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(
      scrollable.position.pixels,
      closeTo(scrollable.position.maxScrollExtent, 1),
    );
  });

  testWidgets('the pane shows the tab\'s page', (tester) async {
    final opened = <Uri>[];
    await _pump(
      tester,
      const DesktopSitePagePane(tabId: 'site-1'),
      opened,
      extra: [
        desktopSitePageByTabIdProvider.overrideWith(
          (ref) => const {'site-1': SitePage.faq},
        ),
      ],
    );
    expect(find.byType(SitePageView), findsOneWidget);
    expect(find.text("This page isn't available"), findsNothing);
  });

  testWidgets('Gift previews the recipient and immediate delivery', (
    tester,
  ) async {
    final opened = <Uri>[];
    await _pump(
      tester,
      SitePageView(document: sitePageDocument(SitePage.gift)),
      opened,
      size: const Size(1360, 1050),
    );
    expect(find.text('Give a year of chess.'), findsOneWidget);
    expect(find.text('Their time zone'), findsOneWidget);
    await tester.enterText(find.byType(EditableText).first, 'Professor Knight');
    await tester.tap(find.text('Right after I pay'));
    await tester.pumpAndSettle();
    expect(find.text('Professor Knight,'), findsOneWidget);
    expect(find.text('What Professor Knight will open'), findsOneWidget);
    expect(find.text('Arrives as soon as you pay.'), findsOneWidget);
    expect(find.text('Their time zone'), findsNothing);
    expect(opened, isEmpty);
    await tester.pump(const Duration(milliseconds: 250));
  });

  testWidgets('Watch keeps About and filter state in the same pane', (
    tester,
  ) async {
    final opened = <Uri>[];
    await http.runWithClient(
      () async {
        await _pump(
          tester,
          SitePageView(document: sitePageDocument(SitePage.watch)),
          opened,
          size: const Size(360, 850),
        );
        await tester.pumpAndSettle();
        expect(find.text('2 events'), findsOneWidget);
        await tester.tap(find.text('All languages'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Spanish'));
        await tester.pumpAndSettle();
        expect(find.text('1 event matching your filters'), findsOneWidget);
        expect(find.text('Spanish tournament'), findsOneWidget);
        expect(find.text('English tournament'), findsNothing);

        await tester.tap(find.text('About'));
        await tester.pumpAndSettle();
        expect(find.text('Event coverage'), findsOneWidget);
        expect(find.text('Spanish tournament'), findsNothing);
        expect(opened, isEmpty);

        await tester.tap(find.text('Streams'));
        await tester.pumpAndSettle();
        expect(find.text('Spanish tournament'), findsOneWidget);
        expect(find.text('English tournament'), findsNothing);

        await tester.enterText(
          find.descendant(
            of: find.byType(DesktopSearchField),
            matching: find.byType(EditableText),
          ),
          'no event',
        );
        await tester.pumpAndSettle();
        expect(find.text('No matching videos'), findsOneWidget);
        await tester.tap(find.text('Clear filters'));
        await tester.pumpAndSettle();
        expect(find.text('2 events'), findsOneWidget);
        expect(find.text('All languages'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
      () => MockClient((request) async {
        expect(request.url.path, '/_rankings/api/watch/streams');
        return http.Response(
          watchLibraryJson([
            watchEventJson(
              id: 'tour:english',
              name: 'English tournament',
              videos: [
                watchVideoJson(
                  path: '/watch/tour/english/video',
                  title: 'English video',
                ),
              ],
            ),
            watchEventJson(
              id: 'tour:spanish',
              name: 'Spanish tournament',
              languageContext: 'Spanish',
              videos: [
                watchVideoJson(
                  path: '/watch/tour/spanish/video',
                  title: 'Spanish video',
                  language: 'es',
                  languageLabel: 'Spanish',
                  countryCode: 'ES',
                ),
              ],
            ),
          ]),
          200,
        );
      }),
    );
  });

  testWidgets('Watch reads its library once and opens a video two ways', (
    tester,
  ) async {
    final opened = <Uri>[];
    final requests = <Uri>[];
    await http.runWithClient(
      () async {
        await _pump(
          tester,
          SitePageView(document: sitePageDocument(SitePage.watch)),
          opened,
        );
        await tester.pumpAndSettle();
        expect(find.text('Public tournament'), findsOneWidget);
        expect(find.text('1 event · 1 live'), findsOneWidget);
        expect(find.text('Live'), findsWidgets);
        expect(find.text('English commentary'), findsNothing);
        await tester.tap(find.text('Public tournament'));
        await tester.pumpAndSettle();
        expect(find.text('Watch with boards'), findsOneWidget);
        expect(find.text('Round commentary and analysis'), findsOneWidget);
        expect(
          find.text(
            'Some event videos could not be loaded. Try again shortly.',
          ),
          findsOneWidget,
        );
        await tester.ensureVisible(find.text('Open on YouTube'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Watch with boards').hitTestable());
        await tester.pumpAndSettle();
        expect(opened, [
          Uri.parse('https://chessever.com/watch/tour/test-tour/video'),
        ]);
        opened.clear();
        await tester.ensureVisible(find.text('Open on YouTube'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open on YouTube'));
        await tester.pumpAndSettle();
        expect(opened, [
          Uri.parse('https://www.youtube.com/watch?v=abcdefghijk'),
        ]);
        expect(find.text('Retry'), findsNothing);
        expect(requests.map((uri) => uri.path), [
          '/_rankings/api/watch/streams',
        ]);
      },
      () => MockClient((request) async {
        requests.add(request.url);
        return http.Response(
          watchLibraryJson(partial: true, [
            watchEventJson(
              id: 'tour:test-tour',
              name: 'Public tournament',
              videos: [
                watchVideoJson(
                  path: '/watch/tour/test-tour/video',
                  title: 'English commentary',
                  description: 'Round commentary and analysis',
                  live: true,
                ),
              ],
            ),
          ]),
          200,
        );
      }),
    );
  });

  testWidgets('creator portraits link to their credit only for the matching FIDE ID', (
    tester,
  ) async {
    final opened = <Uri>[];
    final photo = creatorPortraits['32009232']!;
    final key = NetworkImage(photo.thumbnail);
    final image =
        (await tester.runAsync(() => createTestImage(width: 32, height: 24)))!;
    imageCache.putIfAbsent(
      key,
      () => OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image))),
    );
    addTearDown(() => imageCache.evict(key));
    final unavailable = Completer<ImageInfo>();
    final otherKey = NetworkImage(creatorPortraits['659487']!.thumbnail);
    imageCache.putIfAbsent(
      otherKey,
      () => OneFrameImageStreamCompleter(unavailable.future),
    );
    addTearDown(() => imageCache.evict(otherKey));
    await http.runWithClient(
      () async {
        await _pump(
          tester,
          SitePageView(document: sitePageDocument(SitePage.creators)),
          opened,
        );
        await tester.pumpAndSettle();
        unavailable.completeError(StateError('Photo is unavailable'));
        await tester.pumpAndSettle();
        expect(find.text('JS'), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('Photo of Julien')), findsNothing);
        final source = find.bySemanticsLabel(
          'Photo of Anna Cramling Bellon by ${photo.credit}. View photo credit',
        );
        expect(source, findsWidgets);
        final rendered = find.descendant(
          of: source.first,
          matching: find.byType(RawImage),
        );
        expect(tester.getSize(rendered.first), const Size.square(40));
        expect(find.bySemanticsLabel(RegExp('Photo of Reused')), findsNothing);
        await tester.tap(source.first);
        await tester.pumpAndSettle();
        expect(find.text('Photo by ${photo.credit}'), findsOneWidget);
        await tester.tap(find.text('Original photo'));
        await tester.pumpAndSettle();
        expect(opened, [Uri.parse(photo.source)]);
        await tester.tap(find.text('Anna Cramling Bellon'));
        await tester.pumpAndSettle();
        expect(opened.last.path, '/player/anna-cramling-bellon/32009232');
      },
      () => MockClient(
        (_) async => http.Response(
          '<section class="sr-directory">'
          '<div class="sr-row"><a class="sr-player" title="Anna Cramling Bellon" href="/player/anna-cramling-bellon/32009232">Anna</a></div>'
          '<div class="sr-row"><a class="sr-player" title="Reused ID" href="/player/reused/32009232-reused">Other</a></div>'
          '<div class="sr-row"><a class="sr-player" title="Julien Song" href="/player/julien-song/659487">Julien</a></div>'
          '</section>',
          200,
        ),
      ),
    );
  });

  testWidgets(
    'phone portrait opens the credited license without expanding the row',
    (tester) async {
      final opened = <Uri>[];
      final photo = creatorPortraits['2614324']!;
      final key = NetworkImage(photo.thumbnail);
      final image =
          (await tester.runAsync(
            () => createTestImage(width: 36, height: 60),
          ))!;
      imageCache.putIfAbsent(
        key,
        () =>
            OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image))),
      );
      addTearDown(() => imageCache.evict(key));
      await http.runWithClient(
        () async {
          await _pump(
            tester,
            SitePageView(document: sitePageDocument(SitePage.creators)),
            opened,
            size: const Size(320, 700),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.bySemanticsLabel(RegExp('Photo of Andrea Botez')).first,
          );
          await tester.pumpAndSettle();
          expect(find.text('Photo by MattKC'), findsOneWidget);
          expect(find.text('AndreaBotezTwitchcon2022.jpg'), findsOneWidget);
          await tester.tap(find.text('CC BY-SA 4.0'));
          await tester.pumpAndSettle();
          expect(opened, [
            Uri.parse('https://creativecommons.org/licenses/by-sa/4.0/'),
          ]);
          expect(find.text('Linked accounts'), findsNothing);
        },
        () => MockClient(
          (_) async => http.Response(
            '<section class="sr-directory">'
            '<div class="sr-row"><a class="sr-player" title="Andrea Botez" href="/player/andrea-botez/2614324">Andrea</a></div>'
            '</section>',
            200,
          ),
        ),
      );
    },
  );

  testWidgets('shared player photo keeps its credit without a second crop', (
    tester,
  ) async {
    final photo = creatorPortraits['2614324']!;
    const url = 'https://example.test/fide/2614324.jpg';
    const key = NetworkImage(url);
    final image =
        (await tester.runAsync(
          () => createTestImage(width: 100, height: 100),
        ))!;
    imageCache.putIfAbsent(
      key,
      () => OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image))),
    );
    addTearDown(() => imageCache.evict(key));
    final opened = <String>[];
    await _pump(
      tester,
      Center(
        child: CreditedPlayerPortrait(
          photo: photo,
          name: 'Andrea Botez',
          storageUrl: url,
          size: 68,
          radius: 10,
          placeholder: const Text('AB'),
          onLink: opened.add,
        ),
      ),
      [],
    );
    await tester.pumpAndSettle();
    expect(find.image(key), findsOneWidget);
    expect(find.image(NetworkImage(photo.thumbnail)), findsNothing);
    expect(
      tester.widget<RawImage>(find.byType(RawImage)).alignment,
      Alignment.center,
    );
    await tester.tap(find.image(key));
    await tester.pumpAndSettle();
    expect(find.text('Photo by MattKC'), findsOneWidget);
    await tester.tap(find.text('Original photo'));
    await tester.pumpAndSettle();
    expect(opened, [photo.source]);
  });

  test(
    'channel avatars trust only reviewed IDs and original YouTube image URLs',
    () {
      const channel = 'UCLT1G7fG2LmiQeJ5Em7TprA';
      const url = 'https://yt3.googleusercontent.com/avatar=s800-c-k';
      const valid = {'image': url, 'channel': channel};
      final rows = parseChannelPortraits({
        '3301346': valid,
        '123': valid,
        '146960': {
          'image': 'https://yt3.ggpht.com.evil.example/a',
          'channel': channel,
        },
        '172545': {'image': url, 'channel': '../bad'},
        '307424': null,
      });
      expect(rows.keys, ['3301346']);
      expect(rows.values.single.image, url);
      expect(
        rows.values.single.channel,
        'https://www.youtube.com/channel/$channel',
      );
      expect(reviewedYouTubePlayers, hasLength(101));
    },
  );

  testWidgets(
    'YouTube photo links to the reviewed channel only when the stored portrait fails',
    (tester) async {
      const channel =
          'https://www.youtube.com/channel/UCLT1G7fG2LmiQeJ5Em7TprA';
      const avatar = 'https://yt3.googleusercontent.com/avatar=s800-c-k';
      // The 40 px avatar asks Google for 80 px, not the 800 px original.
      const shown = 'https://yt3.googleusercontent.com/avatar=s80-c-k';
      const stored = 'https://example.test/fide/3301346.jpg';
      for (final url in [shown, stored]) {
        final image =
            (await tester.runAsync(
              () => createTestImage(width: 100, height: 100),
            ))!;
        final key = NetworkImage(url);
        imageCache.putIfAbsent(
          key,
          () => OneFrameImageStreamCompleter(
            Future.value(ImageInfo(image: image)),
          ),
        );
        addTearDown(() => imageCache.evict(key));
      }
      final opened = <String>[];
      Future<void> pumpAvatar(String? source, String image) async {
        await tester.pumpWidget(const SizedBox.shrink());
        await _pump(
          tester,
          Center(
            child: CreatorChannelAvatar(
              key: ValueKey(source),
              id: '3301346',
              name: 'Alexandra Prado',
              storageUrl: source,
              size: 40,
              radius: 20,
              placeholder: const Text('AP'),
              onLink: opened.add,
            ),
          ),
          [],
          extra: [
            channelPortraitsProvider.overrideWith(
              (ref) async => {'3301346': (image: image, channel: channel)},
            ),
          ],
        );
        await tester.pumpAndSettle();
      }

      await pumpAvatar(stored, avatar);
      expect(find.image(const NetworkImage(stored)), findsOneWidget);
      expect(find.image(const NetworkImage(shown)), findsNothing);
      await pumpAvatar('https://example.test/missing.jpg', avatar);
      expect(find.image(const NetworkImage(shown)), findsOneWidget);
      await tester.tap(find.byType(CreatorChannelAvatar));
      await tester.pumpAndSettle();
      expect(opened, [channel]);
      await pumpAvatar(null, 'https://yt3.ggpht.com/fail');
      expect(find.text('AP'), findsOneWidget);
    },
  );

  test('each creator portrait has a source and a valid crop', () {
    for (final entry in creatorPortraits.entries) {
      expect(entry.key, matches(RegExp(r'^\d{4,12}$')));
      final photo = entry.value;
      final source = Uri.parse(photo.source);
      final thumbnail = Uri.parse(photo.thumbnail);
      expect(source.scheme, 'https');
      expect(thumbnail.scheme, 'https');
      expect(photo.credit, isNotEmpty);
      expect(photo.zoom, greaterThanOrEqualTo(1));
      expect(photo.alignment.x.abs(), lessThanOrEqualTo(1));
      expect(photo.alignment.y.abs(), lessThanOrEqualTo(1));
      if (source.host == 'www.flickr.com') {
        if (!source.path.startsWith('/photos/fide/')) {
          expect(photo.attribution, isNotNull);
        }
        expect(thumbnail.host, 'live.staticflickr.com');
        expect(
          thumbnail.pathSegments.last,
          startsWith('${source.pathSegments.last}_'),
        );
      } else {
        expect(source.host, 'commons.wikimedia.org');
        expect(thumbnail.host, 'thumb.wikimedia.org');
        if (photo.attribution == null) {
          expect(photo.credit, matches(RegExp('CC0|Public domain')));
        }
      }
      if (photo.attribution case final details?) {
        expect(details.title, isNotEmpty);
        expect(
          details.license.url,
          startsWith('https://creativecommons.org/licenses/by'),
        );
      }
    }
  });

  testWidgets(
    'Chess Creators reads the directory JSON and opens rows without a request',
    (tester) async {
      final requests = <Uri>[];
      final opened = <Uri>[];
      await http.runWithClient(
        () async {
          await _pump(
            tester,
            SitePageView(document: sitePageDocument(SitePage.creators)),
            opened,
          );
          await tester.pumpAndSettle();
          expect(requests, [
            Uri.https('app.chessever.com', '/_rankings/api/watch/creators', {
              'activity': 'all',
            }),
          ]);
          expect(find.text('Chess Creator'), findsOneWidget);
          // Average, total and YouTube.
          expect(find.text('12.5K'), findsNWidgets(3));
          expect(find.text('2,150'), findsOneWidget);
          expect(find.text('Live on YouTube'), findsOneWidget);
          await tester.tap(
            find.bySemanticsLabel('Expand accounts for Chess Creator').first,
          );
          await tester.pumpAndSettle();
          expect(find.text('Chess Channel'), findsOneWidget);
          expect(
            find.text('Commentary languages · English, German'),
            findsOneWidget,
          );
          expect(find.text('Watch with boards'), findsOneWidget);
          // The accounts came with the list.
          expect(requests, hasLength(1));
          await tester.tap(find.text('Chess Channel'));
          await tester.pumpAndSettle();
          expect(
            opened.last,
            Uri.parse('https://www.youtube.com/@chesscreator'),
          );
        },
        () => MockClient((request) async {
          requests.add(request.url);
          return http.Response(
            jsonEncode({
              'schema': 1,
              'partial': false,
              'creators': [
                {
                  'name': 'Chess Creator',
                  'path': '/player/chess-creator/123',
                  'title': 'IM',
                  'federation': {'code': 'USA', 'name': 'United States'},
                  'rating': 2150,
                  'languages': ['English', 'German'],
                  'audience': {
                    'average': 12500,
                    'total': 12500,
                    'rounded': true,
                    'platformCount': 1,
                    'knownCount': 1,
                  },
                  'youtube': {
                    'count': 12500,
                    'rounded': true,
                    'observedOn': '2026-11-28',
                  },
                  'twitch': {'count': null},
                  'watchPath': '/watch/tour/test-tour/video',
                  'channels': [
                    {
                      'provider': 'youtube',
                      'url': 'https://www.youtube.com/@chesscreator',
                      'displayName': 'Chess Channel',
                      'count': 12500,
                      'rounded': true,
                      'observedOn': '2026-11-28',
                      'live': {
                        'url': 'https://www.youtube.com/watch?v=abcdefghijk',
                      },
                    },
                  ],
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
    },
  );

  testWidgets('Chess Creators falls back to the website page when the JSON fails', (
    tester,
  ) async {
    final opened = <Uri>[];
    await http.runWithClient(
      () async {
        await _pump(
          tester,
          SitePageView(document: sitePageDocument(SitePage.creators)),
          opened,
        );
        // The title stands alone: no description while loading, and no
        // creator or channel count once the list arrives.
        final subtitle = find.textContaining(
          RegExp(r'Explore chess creators|^\d+ creators?\b|\d+ channels?$'),
        );
        expect(subtitle, findsNothing);
        await tester.pumpAndSettle();
        expect(subtitle, findsNothing);
        expect(find.text('Chess Creator'), findsOneWidget);
        expect(find.text('12K'), findsOneWidget);
        expect(find.text('Classical'), findsOneWidget);
        expect(find.text('Linked accounts'), findsNothing);
        await tester.tap(
          find.bySemanticsLabel('Expand accounts for Chess Creator').first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Linked accounts'), findsOneWidget);
        expect(find.bySemanticsLabel('YouTube Chess Channel'), findsWidgets);
        expect(find.text('Chess Channel'), findsOneWidget);
        expect(find.text('Observed Nov 28, 2026'), findsNothing);
        await tester.tap(find.text('Show dates'));
        await tester.pumpAndSettle();
        expect(find.text('Observed Nov 28, 2026'), findsOneWidget);
        expect(
          find.text('Shared channel · also linked to Another Creator'),
          findsOneWidget,
        );
        expect(find.text('Commentary languages · English'), findsOneWidget);
        expect(find.text('Watch with boards'), findsOneWidget);
        final methodology = find.bySemanticsLabel('About the rankings').first;
        await tester.tap(methodology);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Languages describe recorded commentary'),
          findsOneWidget,
        );
        await tester.tap(find.text('Chess Creator'));
        await tester.pumpAndSettle();
        expect(opened, [
          Uri.https('chessever.com', '/player/chess-creator/123'),
        ]);
        await tester.tap(find.text('Chess Channel'));
        await tester.pumpAndSettle();
        expect(opened.last, Uri.parse('https://www.youtube.com/@chesscreator'));
        await tester.tap(find.text('Live on YouTube'));
        await tester.pumpAndSettle();
        expect(
          opened.last,
          Uri.https('www.youtube.com', '/watch', {'v': 'abcdefghijk'}),
        );
      },
      () => MockClient((request) async {
        if (request.url.path == '/_rankings/api/watch/creators') {
          return http.Response('', 502);
        }
        expect(
          request.url,
          Uri.https('app.chessever.com', '/_rankings/watch/creators'),
        );
        return http.Response(
          '<section class="sr-directory"><div class="sr-entry"><div class="sr-row">'
          '<a class="sr-player" title="Chess Creator" href="/player/chess-creator/123">Name</a>'
          '<a class="sr-live-channel" aria-label="Watch Chess Creator live on YouTube" '
          'href="https://www.youtube.com/watch?v=abcdefghijk">YouTube</a>'
          '<span class="sr-shared-tooltip">Shared YouTube channel · also linked to Another Creator</span>'
          '<span data-metric="youtube">12K</span><span data-metric="rating">2,150</span>'
          '</div><div class="sr-details"><ul class="sr-accounts"><li>'
          '<span class="sr-account-link"><a href="https://www.youtube.com/@chesscreator" '
          'aria-label="YouTube Chess Channel" title="YouTube · Approximate 12K subscribers">Chess Channel</a>'
          '<span class="sr-account-observed">Observed Nov 28, 2026</span></span>'
          '<span class="sr-account-shared">Shared channel · also linked to Another Creator</span>'
          '</li></ul><dl class="sr-facts">'
          '<div><dt>Watch</dt><dd><a href="/watch/tour/test-tour/video">Watch with boards</a></dd></div>'
          '<div><dt>Commentary languages</dt><dd>English</dd></div>'
          '</dl></div></div></section>',
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        );
      }),
    );
  });

  testWidgets('creator ranks and metrics stay aligned when the sort column changes', (
    tester,
  ) async {
    await http.runWithClient(
      () async {
        await _pump(
          tester,
          SitePageView(document: sitePageDocument(SitePage.creators)),
          [],
        );
        await tester.pumpAndSettle();
        void checkColumns() {
          final center = tester.getCenter(find.text('#')).dx;
          for (final rank in ['1', '10']) {
            expect(tester.getCenter(find.text(rank)).dx, closeTo(center, .1));
          }
          for (final (header, value) in [
            ('Avg. audience', '8K'),
            ('Total audience', '16K'),
            ('YouTube', '12K'),
            ('Twitch', '4K'),
            ('Classical', '2,150'),
          ]) {
            expect(
              tester.getTopRight(find.text(value)).dx,
              closeTo(tester.getTopRight(find.text(header)).dx, .1),
              reason: header,
            );
            expect(
              tester.getCenter(find.text(value)).dy,
              closeTo(tester.getCenter(find.text('1')).dy, .1),
              reason: header,
            );
          }
        }

        checkColumns();
        await tester.tap(find.text('YouTube'));
        await tester.pumpAndSettle();
        checkColumns();
      },
      () => MockClient(
        (_) async => http.Response(
          '<section class="sr-directory">'
          '<div class="sr-row"><a class="sr-player" title="First" href="/player/first/123">First</a>'
          '<span data-metric="average" title="Average" data-sort-value="8000">8K</span>'
          '<span data-metric="total" title="Total" data-sort-value="16000">16K</span>'
          '<span data-metric="youtube" title="Subscribers" data-sort-value="12000">12K</span>'
          '<span data-metric="twitch" data-sort-value="4000">4K</span>'
          '<span data-metric="rating" title="FIDE">2,150</span></div>'
          '${List.generate(9, (i) => '<div class="sr-row"><a class="sr-player" title="Other $i" href="/player/other/$i">Other</a></div>').join()}'
          '</section>',
          200,
        ),
      ),
    );
  });

  testWidgets(
    'the narrow creator list exposes every metric without sideways scrolling',
    (tester) async {
      await http.runWithClient(
        () async {
          await _pump(
            tester,
            SitePageView(document: sitePageDocument(SitePage.creators)),
            [],
            size: const Size(390, 880),
          );
          await tester.pumpAndSettle();
          // The list never scrolls sideways (a toolbar control may, on a
          // row narrower than it).
          final sideways = find
              .byWidgetPredicate(
                (widget) =>
                    widget is SingleChildScrollView &&
                    widget.scrollDirection == Axis.horizontal,
              )
              .evaluate()
              .where(
                (element) =>
                    element.findAncestorWidgetOfExactType<PageToolbar>() ==
                    null,
              );
          expect(sideways, isEmpty);
          expect(find.text('Avg. audience'), findsOneWidget);
          await tester.tap(
            find.bySemanticsLabel('Expand accounts for Chess Creator').first,
          );
          await tester.pumpAndSettle();
          expect(find.text('Classical'), findsOneWidget);
          expect(find.text('2150'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
        () => MockClient(
          (_) async => http.Response(
            '<section class="sr-directory"><div class="sr-entry"><div class="sr-row">'
            '<a class="sr-player" title="Chess Creator" href="/player/chess-creator/123">Name</a>'
            '<span data-metric="rating">2150</span></div><div class="sr-details"></div></div></section>',
            200,
          ),
        ),
      );
    },
  );

  for (final width in [1400.0, 390.0, 320.0]) {
    testWidgets('creator filters fit and work in a ${width.toInt()} px pane', (
      tester,
    ) async {
      final requests = <Uri>[];
      await http.runWithClient(
        () async {
          await _pump(
            tester,
            SitePageView(document: sitePageDocument(SitePage.creators)),
            [],
            size: Size(width, 880),
          );
          await tester.pumpAndSettle();
          final liveLabel = find.text('Live first');
          final toggle = find.byType(DesktopLiveFirstButton);
          expect(tester.getSize(liveLabel).height, lessThan(24));
          expect(
            tester.getCenter(liveLabel).dy,
            closeTo(tester.getCenter(toggle).dy, 2),
          );
          expect(tester.widget<DesktopLiveFirstButton>(toggle).pressed, isTrue);
          await tester.tap(liveLabel);
          await tester.pumpAndSettle();
          expect(
            tester.widget<DesktopLiveFirstButton>(toggle).pressed,
            isFalse,
          );

          for (final (label, choice) in [
            ('All languages', 'English'),
            ('All genders', 'Women'),
          ]) {
            await tester.ensureVisible(find.text(label));
            await tester.pumpAndSettle();
            await tester.tap(find.text(label));
            await tester.pumpAndSettle();
            if (label == 'All languages') {
              expect(find.text('Search languages'), findsOneWidget);
            }
            await tester.tap(find.text(choice).last);
            await tester.pumpAndSettle();
            expect(find.text(choice), findsOneWidget);
          }

          final allCreators = find.text('All creators');
          await tester.ensureVisible(allCreators);
          await tester.pumpAndSettle();
          await tester.tap(allCreators);
          await tester.pumpAndSettle();
          final search = find.byWidgetPredicate(
            (widget) => widget is EditableText && !widget.readOnly,
          );
          await tester.ensureVisible(search);
          await tester.pumpAndSettle();
          final before = requests.length;
          await tester.enterText(search, 'Chess');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pumpAndSettle();
          // Search runs over the loaded list; it never asks the website.
          expect(requests, hasLength(before));
          // Filters run over the one list too: one read for the whole page.
          expect(requests.single.path, '/_rankings/api/watch/creators');
          expect(requests.single.queryParameters, {'activity': 'all'});
          expect(tester.takeException(), isNull);
        },
        () => MockClient((request) async {
          requests.add(request.url);
          return http.Response('{"schema":1,"creators":[]}', 200);
        }),
      );
    });
  }

  testWidgets('an indexed creator cohort opens with its website filters', (
    tester,
  ) async {
    final requests = <Uri>[];
    final opened = <Uri>[];
    final uri = Uri.parse(
      '/watch/creators/language/french?q=Botez&gender=women&activity=all',
    );
    await http.runWithClient(
      () async {
        await _pump(
          tester,
          SitePageView(
            document: sitePageDocument(SitePage.creators),
            location: uri,
          ),
          opened,
        );
        await tester.pumpAndSettle();
        expect(find.text('French-speaking Chess Creators'), findsOneWidget);
        expect(find.text('Botez'), findsOneWidget);
        // The cohort is filtered in the app, from the one list.
        expect(requests.single.path, '/_rankings/api/watch/creators');
        expect(requests.single.queryParameters, {'activity': 'all'});

        await tester.tap(find.text('About'));
        await tester.pumpAndSettle();
        expect(opened.single.path, '/watch/about');
      },
      () => MockClient((request) async {
        requests.add(request.url);
        return http.Response('{"schema":1,"creators":[]}', 200);
      }),
    );
  });

  testWidgets('a failed public directory offers retry and the website', (
    tester,
  ) async {
    await http.runWithClient(
      () async {
        await _pump(
          tester,
          SitePageView(document: sitePageDocument(SitePage.creators)),
          [],
        );
        await tester.pumpAndSettle();
        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('Open on chessever.com'), findsOneWidget);
      },
      () => MockClient((_) async => http.Response('upstream unavailable', 502)),
    );
  });

  testWidgets('an unknown page says so and offers the website', (tester) async {
    final opened = <Uri>[];
    await _pump(tester, const DesktopSitePagePane(tabId: 'missing'), opened);
    expect(find.text("This page isn't available"), findsOneWidget);
    expect(find.text('Open chessever.com'), findsOneWidget);
    expect(find.byType(SitePageView), findsNothing);
  });

  testWidgets('every carried page renders top to bottom', (tester) async {
    for (final page in SitePage.values) {
      final opened = <Uri>[];
      final document = sitePageDocument(page);
      await _pump(
        tester,
        SitePageView(key: ValueKey(page), document: document),
        opened,
      );
      final title = switch (page) {
        SitePage.apps => 'Your chess workspace.\nRight in your browser.',
        SitePage.desktop => 'Follow live chess.\nPrepare with confidence.',
        SitePage.mobile => 'Follow live chess\nwith ChessEver',
        SitePage.watch || SitePage.watchAbout => 'Watch',
        SitePage.premium => 'Everything you unlock.',
        _ => document.title,
      };
      expect(find.text(title), findsOneWidget, reason: page.name);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -20000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: page.name);
    }
  });

  ScrollPosition pagePosition(WidgetTester tester) =>
      tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;

  Finder pageText(String text) => find.descendant(
    of: find.byType(CustomScrollView),
    matching: find.text(text),
  );

  testWidgets('Learn searches written routes as well as feature names', (
    tester,
  ) async {
    final opened = <Uri>[];
    rootBundle.evict('assets/site_pages/learn_guides.json');
    await tester.runAsync(() async {
      await _pump(
        tester,
        SitePageView(document: sitePageDocument(SitePage.learn)),
        opened,
      );
      await rootBundle.loadString('assets/site_pages/learn_guides.json');
    });
    await tester.pumpAndSettle();
    expect(find.text('33 features'), findsOneWidget);
    final search = find.byType(EditableText);
    await tester.ensureVisible(search);
    await tester.enterText(search, 'Profile icon → Rankings');
    await tester.pumpAndSettle();
    expect(find.text('1 feature'), findsOneWidget);
    expect(find.text('Player rankings'), findsOneWidget);

    await tester.enterText(search, 'News about favorite players');
    await tester.pumpAndSettle();
    expect(find.text('1 feature'), findsOneWidget);
    expect(find.text('Get news about your favorite players'), findsOneWidget);
    final watch = find.text('Watch how it works');
    await tester.ensureVisible(watch);
    await tester.tap(watch);
    await tester.pumpAndSettle();
    expect(opened, [
      Uri.https('chessever.com', '/videos/learn/favorite-player-news.mp4'),
    ]);
  });

  testWidgets('the Chess.com archive shows recorded winners and earnings', (
    tester,
  ) async {
    rootBundle.evict('assets/site_pages/chesscom_events.json');
    await tester.runAsync(() async {
      await _pump(
        tester,
        SitePageView(document: sitePageDocument(SitePage.chesscomEvents)),
        [],
      );
      await rootBundle.loadString('assets/site_pages/chesscom_events.json');
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('recorded editions'), findsOneWidget);
    expect(find.textContaining('Latest saved result'), findsOneWidget);
    expect(find.text('Player earnings'), findsWidgets);
    expect(find.textContaining('Winner: Hikaru Nakamura'), findsWidgets);
    expect(find.text('Coverage & sources'), findsOneWidget);
  });

  testWidgets(
    'Chess.com archive opens edition games and player prize histories',
    (tester) async {
      final opened = <Uri>[];
      await tester.runAsync(() async {
        await rootBundle.loadString('assets/site_pages/chesscom_events.json');
        await _pump(
          tester,
          SitePageView(
            document: sitePageDocument(SitePage.chesscomEvents),
            location: Uri.parse(
              '/events/chesscom/editions/freestyle-friday-2026-11-13',
            ),
          ),
          opened,
        );
      });
      await tester.pumpAndSettle();
      expect(find.text('Prize recipients'), findsOneWidget);
      final games = find.textContaining('481 games');
      expect(games, findsOneWidget);
      await tester.ensureVisible(games);
      await tester.pumpAndSettle();
      await tester.tap(games.hitTestable());
      await tester.pumpAndSettle();
      expect(
        opened.single.path,
        '/broadcast/freestyle-friday-november-13-2026/rXBkZYjg',
      );

      await _pump(
        tester,
        SitePageView(
          document: sitePageDocument(SitePage.chesscomEvents),
          location: Uri.parse('/events/chesscom/players/hikaru-nakamura'),
        ),
        opened,
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Hikaru Nakamura prize money'),
        findsOneWidget,
      );
      expect(find.text('Prize history'), findsOneWidget);
    },
  );

  testWidgets(
    'the FIDE landing page searches by ID and opens the result profile',
    (tester) async {
      final opened = <Uri>[];
      const path = '/player/magnus-carlsen/1503014';
      await _pump(
        tester,
        SitePageView(document: sitePageDocument(SitePage.fidePlayerProfiles)),
        opened,
        extra: [
          rankingSearchProvider('1503014').overrideWith(
            (_) async => [
              RankedPlayer.fromJson({
                'fideId': 1503014,
                'name': 'Magnus Carlsen',
                'title': 'GM',
                'rating': 2837,
                'profilePath': path,
              }),
            ],
          ),
        ],
      );
      await tester.enterText(find.byType(EditableText), '1503014');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Magnus Carlsen'));
      await tester.pumpAndSettle();
      expect(opened.single.path, path);
    },
  );

  testWidgets('marketing pages render their original bundled hero images', (
    tester,
  ) async {
    for (final (page, asset) in [
      (SitePage.followchessAlternative, 'tournaments.png'),
      (SitePage.apps, 'workspace.webp'),
      (SitePage.chessbaseAlternative, 'opening-preparation.jpg'),
    ]) {
      await _pump(
        tester,
        SitePageView(key: ValueKey(page), document: sitePageDocument(page)),
        [],
        size: const Size(1440, 900),
      );
      expect(
        find.byWidgetPredicate((widget) {
          if (widget is! Image) return false;
          return switch (widget.image) {
            ResizeImage(imageProvider: AssetImage(:final assetName)) =>
              assetName == 'assets/marketing/$asset',
            _ => false,
          };
        }),
        findsWidgets,
      );
      expect(tester.takeException(), isNull, reason: page.name);
    }
  });

  testWidgets('Apps uses the website phone hero and scrolls to Mobile', (
    tester,
  ) async {
    await _pump(
      tester,
      SitePageView(document: sitePageDocument(SitePage.apps)),
      [],
      size: const Size(360, 720),
    );
    expect(find.text('Follow live chess.\nWherever you are.'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.semanticLabel ==
                'The ChessEver public tournament-following website on a phone',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Get the mobile app'));
    await tester.pumpAndSettle();
    expect(find.text('Take the game\nwith you.').hitTestable(), findsOneWidget);
    expect(pagePosition(tester).pixels, greaterThan(0));
  });

  testWidgets('Apps screenshots open a full-size viewer', (tester) async {
    await _pump(
      tester,
      SitePageView(document: sitePageDocument(SitePage.apps)),
      [],
      size: const Size(1200, 900),
    );
    final workspaceImage = find.byWidgetPredicate(
      (widget) =>
          widget is Image &&
          (widget.semanticLabel?.startsWith('ChessEver workspace') ?? false),
    );
    await tester.tap(workspaceImage.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Close'), findsOneWidget);
    expect(workspaceImage, findsNWidgets(2));
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(workspaceImage, findsOneWidget);
  });

  testWidgets('a tab\'s #fragment lands on its section, once', (tester) async {
    final opened = <Uri>[];
    await _pump(
      tester,
      const DesktopSitePagePane(tabId: 'site-1'),
      opened,
      extra: [
        desktopSitePageByTabIdProvider.overrideWith(
          (ref) => const {'site-1': SitePage.terms},
        ),
        desktopSitePageAnchorByTabIdProvider.overrideWith(
          (ref) => const {'site-1': 'billing', 'site-2': 'fair-use'},
        ),
      ],
    );
    await tester.pumpAndSettle();

    final heading = pageText('Billing Terms:');
    expect(heading, findsOneWidget);
    final y = tester.getTopLeft(heading).dy;
    expect(y, greaterThanOrEqualTo(0));
    expect(y, lessThan(120));
    expect(pagePosition(tester).pixels, greaterThan(0));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SitePageView)),
    );
    // Only this tab's entry is taken.
    expect(container.read(desktopSitePageAnchorByTabIdProvider), {
      'site-2': 'fair-use',
    });
  });

  testWidgets('a link into the same page scrolls there, not out', (
    tester,
  ) async {
    final opened = <Uri>[];
    final base = _longDoc();
    final document = SitePageDocument(
      page: base.page,
      title: base.title,
      description: base.description,
      blocks: <SitePageBlock>[
        const SiteParagraph(<SiteSpan>[
          SiteSpan('Jump to five', href: '#five'),
          SiteSpan(' or '),
          SiteSpan('jump to six', href: '/privacy-policy#six'),
        ]),
        for (final block in base.blocks)
          if (block case SiteHeading(:final text))
            SiteHeading(
              text,
              anchor: switch (text) {
                'Section 5' => 'five',
                'Section 6' => 'six',
                _ => null,
              },
            )
          else
            block,
      ],
    );
    await _pump(
      tester,
      SitePageView(document: document),
      opened,
      size: const Size(900, 700),
    );

    await tester.tapOnText(find.textRange.ofSubstring('Jump to five'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    var y = tester.getTopLeft(pageText('Section 5')).dy;
    expect(y, inInclusiveRange(0, 80));

    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    await tester.tapOnText(find.textRange.ofSubstring('jump to six'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    y = tester.getTopLeft(pageText('Section 6')).dy;
    expect(y, inInclusiveRange(0, 80));
  });

  testWidgets('wheel steps over the contents scroll the page', (tester) async {
    final opened = <Uri>[];
    await _pump(tester, SitePageView(document: _longDoc()), opened);
    final position = pagePosition(tester);
    expect(position.pixels, 0);

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final onEntry = tester.getCenter(find.byKey(const ValueKey('site_toc_2')));
    await tester.sendEventToBinding(pointer.hover(onEntry));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 300)));
    await tester.pumpAndSettle();
    final afterEntry = position.pixels;
    expect(afterEntry, greaterThan(0));

    // Under the entries the strip is the page's own.
    final below = Offset(onEntry.dx, 880);
    await tester.sendEventToBinding(pointer.hover(below));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 300)));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(afterEntry));
  });

  testWidgets('a trackpad swipe over the contents scrolls the page', (
    tester,
  ) async {
    final opened = <Uri>[];
    await _pump(tester, SitePageView(document: _longDoc()), opened);
    final position = pagePosition(tester);

    final onEntry = tester.getCenter(find.byKey(const ValueKey('site_toc_2')));
    final gesture = await tester.createGesture(
      kind: PointerDeviceKind.trackpad,
    );
    await gesture.panZoomStart(onEntry);
    for (var i = 1; i <= 10; i++) {
      await gesture.panZoomUpdate(onEntry, pan: Offset(0, -30.0 * i));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.panZoomEnd();
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(100));
  });

  testWidgets('the page takes keyboard focus without a click', (tester) async {
    final opened = <Uri>[];
    await _pump(
      tester,
      const DesktopSitePagePane(tabId: 'site-1'),
      opened,
      size: const Size(900, 500),
      extra: [
        desktopSitePageByTabIdProvider.overrideWith(
          (ref) => const {'site-1': SitePage.terms},
        ),
      ],
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(pagePosition(tester).pixels, greaterThan(0));
  });

  testWidgets('the page leaves a focused text field alone', (tester) async {
    final opened = <Uri>[];
    final field = FocusNode();
    addTearDown(field.dispose);
    await _pump(
      tester,
      Column(
        children: [
          TextField(focusNode: field),
          const Expanded(child: SitePageView(document: _doc)),
        ],
      ),
      opened,
      size: const Size(900, 500),
    );
    field.requestFocus();
    await tester.pump();
    // Showing the page again (a tab switch) must not take the field's focus.
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            TextField(focusNode: field),
            const Expanded(
              child: TickerMode(
                enabled: false,
                child: SitePageView(document: _doc),
              ),
            ),
          ],
        ),
        opened,
      ),
    );
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            TextField(focusNode: field),
            const Expanded(
              child: TickerMode(
                enabled: true,
                child: SitePageView(document: _doc),
              ),
            ),
          ],
        ),
        opened,
      ),
    );
    await tester.pump();
    expect(field.hasFocus, isTrue);
  });

  testWidgets('a table cell\'s link opens', (tester) async {
    final opened = <Uri>[];
    await _pump(
      tester,
      const SitePageView(
        document: SitePageDocument(
          page: SitePage.privacy,
          title: 'Table page',
          description: '',
          blocks: <SitePageBlock>[
            SiteTable(
              columns: <String>['Service', 'Data Shared'],
              rows: <List<String>>[
                <String>['Stripe', 'Billing details. Privacy policy'],
              ],
              cellSpans: <(int, int), List<SiteSpan>>{
                (0, 1): <SiteSpan>[
                  SiteSpan('Billing details. '),
                  SiteSpan(
                    'Privacy policy',
                    href: 'https://stripe.com/privacy',
                  ),
                ],
              },
            ),
          ],
        ),
      ),
      opened,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('site_table_grid')),
        matching: find.byType(SiteRichText),
      ),
      findsOneWidget,
    );
    await tester.tapOnText(find.textRange.ofSubstring('Privacy policy'));
    await tester.pump();
    expect(opened, [Uri.parse('https://stripe.com/privacy')]);
  });

  testWidgets('calls to action and bare links each share a row', (
    tester,
  ) async {
    final opened = <Uri>[];
    await _pump(
      tester,
      const SitePageView(
        document: SitePageDocument(
          page: SitePage.about,
          title: 'Row page',
          description: '',
          blocks: <SitePageBlock>[
            SiteCallToAction(label: 'Download for iOS', href: '/ios'),
            SiteCallToAction(label: 'Download for Android', href: '/android'),
            SiteLinks(<SiteLink>[
              SiteLink(label: 'Discord', href: 'https://discord.gg/x'),
              SiteLink(label: '@chesseverapp', href: 'https://x.com/x'),
            ]),
          ],
        ),
      ),
      opened,
    );
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    double left(String text) => tester.getTopLeft(find.text(text)).dx;
    expect(top('Download for Android'), top('Download for iOS'));
    expect(left('Download for Android'), greaterThan(left('Download for iOS')));
    expect(top('@chesseverapp'), top('Discord'));
    expect(left('@chesseverapp'), greaterThan(left('Discord')));
    // No standfirst for an empty description.
    expect(
      find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byWidgetPredicate(
          (w) => w is Text && w.data != null && w.data!.isEmpty,
        ),
      ),
      findsNothing,
    );
  });

  test('root-relative hrefs resolve against chessever.com', () {
    expect(
      resolveSiteHref('/premium'),
      Uri.parse('https://chessever.com/premium'),
    );
    expect(
      resolveSiteHref('mailto:info@chessever.com'),
      Uri.parse('mailto:info@chessever.com'),
    );
    expect(
      resolveSiteHref('https://lichess.org/'),
      Uri.parse('https://lichess.org/'),
    );
    expect(resolveSiteHref('  '), isNull);
  });
}
