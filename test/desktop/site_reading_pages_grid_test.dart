import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/editorial/editorial_links.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_registry.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/site_pages/widgets/site_blocks.dart';
import 'package:chessever/desktop/site_pages/widgets/site_fide_player_search.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';

import 'support/phone_screenshots.dart';

Future<void> _mount(WidgetTester tester, SitePage page, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final theme = ThemeData.dark();
  final app = ProviderScope(
    overrides: [
      desktopEditorialLinkOpenerProvider.overrideWithValue((_, _) async {}),
    ],
    child: MaterialApp(
      theme: theme.copyWith(
        textTheme: theme.textTheme.apply(fontFamily: 'packages/forui/Inter'),
      ),
      home: Scaffold(
        backgroundColor: kBlackColor,
        body: CompactWebLayout(
          enabled: true,
          child: RepaintBoundary(
            key: phoneShotKey,
            child: SitePageView(
              key: ValueKey(page),
              document: sitePageDocument(page),
            ),
          ),
        ),
      ),
    ),
  );
  if (page == SitePage.learn) {
    // Learn reads its guides from an asset: load it for real, as the page
    // asks for it.
    const guides = 'assets/site_pages/learn_guides.json';
    rootBundle.evict(guides);
    await tester.runAsync(() async {
      await tester.pumpWidget(app);
      await rootBundle.loadString(guides);
    });
  } else {
    await tester.pumpWidget(app);
  }
  await tester.pumpAndSettle();
}

Finder _inPage(Finder finder) =>
    find.descendant(of: find.byType(CustomScrollView), matching: finder);

/// The reading pages (About, FAQ, Privacy, Terms, FIDE profiles, use-cases,
/// MCP setup, Terminal, Learn) sit on the app's page grid: the app
/// background, the page title in the app's title style, and the title and
/// the text on one left edge, the grid's. `WAVE2_SHOTS_DIR=<dir>` writes the
/// top of About, Privacy and Learn at 1280, 768 and 375 px
/// (`WAVE2_BEFORE=1` skips the checks, for the old layout).
void main() {
  final shots = Platform.environment['WAVE2_SHOTS_DIR'];
  final before = Platform.environment['WAVE2_BEFORE'] == '1';

  setUpAll(loadPhoneFonts);

  const pages = [
    SitePage.about,
    SitePage.faq,
    SitePage.privacy,
    SitePage.terms,
    SitePage.fidePlayerProfiles,
    SitePage.openingTraining,
    SitePage.gameAnalysis,
    SitePage.mcpSetup,
    SitePage.tui,
    SitePage.learn,
  ];
  const shotPages = {SitePage.about, SitePage.privacy, SitePage.learn};

  for (final size in const [
    Size(1280, 860),
    Size(1000, 860),
    Size(768, 900),
    Size(375, 760),
  ]) {
    for (final page in pages) {
      testWidgets(
        '${page.name} sits on the page grid at ${size.width.toInt()}px',
        (tester) async {
          await _mount(tester, page, size);
          if (shots != null && shotPages.contains(page) && size.width != 1000) {
            await capturePhoneShot(
              tester,
              shots,
              '${page.name}-${size.width.toInt()}',
            );
          }
          expect(tester.takeException(), isNull);
          if (before) return;

          // One background, the app's.
          for (final color in const [kBlackColor, kPopUpColor]) {
            expect(
              find.byWidgetPredicate(
                (w) => w is ColoredBox && w.color == color,
              ),
              findsNothing,
            );
          }
          expect(
            find.byWidgetPredicate(
              (w) => w is ColoredBox && w.color == kBackgroundColor,
            ),
            findsWidgets,
          );

          // The page title in the app's title style, on the grid's edge.
          final document = sitePageDocument(page);
          final title = _inPage(find.text(document.title));
          expect(title, findsOneWidget);
          expect(
            tester.widget<Text>(title).style?.fontSize,
            PageTitleRow.titleStyle.fontSize,
          );
          final edge = PageGrid.inset(size.width);
          expect(tester.getTopLeft(title).dx, closeTo(edge, 0.5));

          // The body starts on the same edge.
          final body = switch (page) {
            SitePage.learn => find.byType(DesktopSearchField),
            SitePage.fidePlayerProfiles => find.byType(SiteFidePlayerSearch),
            _ => _inPage(find.byType(SiteHeadingText)),
          };
          for (var i = 0; i < 20 && body.evaluate().isEmpty; i++) {
            await tester.drag(
              find.byType(CustomScrollView),
              const Offset(0, -200),
            );
            await tester.pumpAndSettle();
          }
          expect(tester.getTopLeft(body.first).dx, closeTo(edge, 0.5));
          if (page == SitePage.learn) {
            expect(find.byType(DesktopSegmentedTabs<String?>), findsOneWidget);
            if (shots != null && size.width != 1000) {
              await tester.ensureVisible(body.first);
              await tester.pumpAndSettle();
              await capturePhoneShot(
                tester,
                shots,
                'learn-${size.width.toInt()}-guides',
              );
            }
          }

          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, -20000),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('Watch paints the app background', (tester) async {
    if (before) return;
    await tester.runAsync(() async {});
    await _mount(tester, SitePage.watchAbout, const Size(1280, 860));
    expect(
      find.byWidgetPredicate((w) => w is ColoredBox && w.color == kPopUpColor),
      findsNothing,
    );
  });
}
