import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';

/// Which website page each site-page tab shows, by tab id.
final desktopSitePageByTabIdProvider = StateProvider<Map<String, SitePage>>(
  (ref) => const {},
);

/// Address of a carried page, including the requested filters and fragment.
final desktopSitePageLocationByTabIdProvider = StateProvider<Map<String, Uri>>(
  (ref) => const {},
);

/// A section a site-page tab should scroll to (the `#fragment` of the link
/// that opened it), by tab id. The page view consumes and clears its entry.
final desktopSitePageAnchorByTabIdProvider = StateProvider<Map<String, String>>(
  (ref) => const {},
);

/// The page a site-page tab shows. A tab restored from a previous session
/// has no map entry, so its title (the page's label) names it.
SitePage? sitePageForTab(DesktopTab tab, Map<String, SitePage> byTabId) {
  final mapped = byTabId[tab.id];
  if (mapped != null) return mapped;
  for (final page in SitePage.values) {
    if (page.label == tab.title) return page;
  }
  return SitePage.formerLabels[tab.title];
}

/// Opens [page] in its own tab, reusing the tab already showing it.
String openSitePage(
  StateController<Map<String, SitePage>> pages,
  DesktopTabsNotifier tabs,
  List<DesktopTab> openTabs,
  SitePage page, {
  bool focus = true,
}) {
  for (final tab in openTabs) {
    if (tab.kind == TabKind.sitePage &&
        sitePageForTab(tab, pages.state) == page) {
      if (focus) tabs.activate(tab.id);
      return tab.id;
    }
  }
  final tabId = tabs.open(
    TabKind.sitePage,
    title: page.label,
    reuseExisting: false,
    focus: focus,
  );
  pages.state = {...pages.state, tabId: page};
  return tabId;
}
