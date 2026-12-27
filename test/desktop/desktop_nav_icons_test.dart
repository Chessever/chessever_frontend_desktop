import 'package:chessever/desktop/shell/desktop_main_routes.dart';
import 'package:chessever/desktop/shell/desktop_nav_icons.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_sidebar_download_button.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
