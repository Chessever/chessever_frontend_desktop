import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/site_pages/site_page_registry.dart';
import 'package:chessever/desktop/site_pages/site_page_state.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';

/// A chessever.com content page (About, FAQ, Privacy, Terms and the
/// marketing pages) in its own tab, so the app can stand in for the website.
class DesktopSitePagePane extends ConsumerWidget {
  const DesktopSitePagePane({super.key, required this.tabId});

  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(
      desktopTabsProvider.select((state) {
        for (final tab in state.tabs) {
          if (tab.id == tabId) return tab;
        }
        return null;
      }),
    );
    final mapped = ref.watch(
      desktopSitePageByTabIdProvider.select((pages) => pages[tabId]),
    );
    final page =
        tab == null
            ? mapped
            : sitePageForTab(tab, mapped == null ? const {} : {tabId: mapped});
    if (page == null) return const SitePageUnavailable();
    return SitePageView(
      key: ValueKey('site_page_${page.name}'),
      document: sitePageDocument(page),
      tabId: tabId,
    );
  }
}
