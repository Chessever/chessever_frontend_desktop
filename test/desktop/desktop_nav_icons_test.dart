import 'package:chessever/desktop/shell/desktop_main_routes.dart';
import 'package:chessever/desktop/shell/desktop_nav_icons.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/desktop_tab_bar.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_state.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_sidebar_download_button.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _StableEngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
}

void main() {
  group('tab icons come from the sidebar icon map', () {
    test('every sidebar row and its tab show the same icon', () {
      for (final entry in desktopSidebarRoutes) {
        final pane = entry.pane;
        final tabIcon =
            pane != null
                ? desktopTabIcon(tabKindForPane(pane))
                : desktopTabIcon(TabKind.sitePage, page: entry.page);
        expect(tabIcon, entry.icon, reason: entry.label);
      }
    });

    test('palette-only places match their tabs too', () {
      for (final route in desktopMainRoutes) {
        expect(
          desktopTabIcon(tabKindForPane(route.pane)),
          route.icon,
          reason: route.label,
        );
      }
    });

    test('the Creators tab is the sidebar Creators icon', () {
      final creators = desktopSidebarRoutes.singleWhere(
        (entry) => entry.page == SitePage.creators,
      );
      expect(creators.icon, DesktopNavIcons.creators);
      for (final page in [
        SitePage.creators,
        SitePage.watch,
        SitePage.watchAbout,
      ]) {
        expect(
          desktopTabIcon(TabKind.sitePage, page: page),
          creators.icon,
          reason: page.name,
        );
      }
      expect(desktopTabIcon(TabKind.watch), creators.icon);
    });

    test('footer and bottom buttons share the map', () {
      expect(
        desktopTabIcon(TabKind.sitePage, page: SitePage.desktop),
        DesktopSidebarDownloadButton.icon,
      );
      expect(
        desktopTabIcon(TabKind.sitePage, page: SitePage.premium),
        DesktopNavIcons.premium,
      );
      expect(desktopTabIcon(TabKind.settings), DesktopNavIcons.settings);
      expect(desktopTabIcon(TabKind.boardSettings), DesktopNavIcons.settings);
      expect(desktopTabIcon(TabKind.tournaments), DesktopNavIcons.home);
      expect(desktopHomeStripTab.kind, TabKind.tournaments);
    });

    test('only real documents get the document icon', () {
      for (final kind in TabKind.values) {
        if (kind == TabKind.sitePage) continue;
        expect(
          desktopTabIcon(kind),
          isNot(DesktopNavIcons.document),
          reason: kind.name,
        );
      }
      for (final page in SitePage.values) {
        final icon = desktopTabIcon(TabKind.sitePage, page: page);
        if (page == SitePage.privacy || page == SitePage.terms) {
          expect(icon, DesktopNavIcons.document, reason: page.name);
        } else {
          expect(icon, isNot(DesktopNavIcons.document), reason: page.name);
        }
      }
      expect(
        desktopTabIcon(
          TabKind.sitePage,
          location: Uri.parse(
            '/games/search?fen=8/8/8/8/8/8/8/K6k%20w%20-%20-',
          ),
        ),
        DesktopNavIcons.search,
      );
    });

    test('sidebar rows never share an icon', () {
      final icons = [for (final entry in desktopSidebarRoutes) entry.icon];
      expect(icons.toSet(), hasLength(icons.length));
    });
  });

  testWidgets('tab chips draw the shared icon at the sidebar size', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        engineSettingsProviderNew.overrideWith(_StableEngineSettings.new),
      ],
    );
    addTearDown(container.dispose);
    final tabs = container.read(desktopTabsProvider.notifier);
    final creators = openSitePage(
      container.read(desktopSitePageByTabIdProvider.notifier),
      tabs,
      container.read(desktopTabsProvider).tabs,
      SitePage.creators,
    );
    final rankings = tabs.open(TabKind.rankings);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: 900, height: 46, child: DesktopTabBar()),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    Icon iconOf(String tabId) => tester.widget<Icon>(
      find
          .descendant(
            of: find.byKey(ValueKey(tabId)),
            matching: find.byType(Icon),
          )
          .first,
    );

    final creatorsIcon = iconOf(creators);
    expect(creatorsIcon.icon, DesktopNavIcons.creators);
    expect(creatorsIcon.size, 18);
    // In the background: dimmed, as an unselected sidebar row.
    expect(creatorsIcon.color, isNot(iconOf(rankings).color));
    final rankingsIcon = iconOf(rankings);
    expect(rankingsIcon.icon, DesktopNavIcons.rankings);
    expect(rankingsIcon.size, 18);
    expect(find.text('Chess Creators'), findsOneWidget);
  });
}
