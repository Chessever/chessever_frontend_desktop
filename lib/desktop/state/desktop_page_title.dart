import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';

/// The active workspace's page title for Flutter's application switcher
/// description, which also sets the browser tab title.
final desktopPageTitleProvider = Provider<String?>((ref) {
  final tab = ref.watch(desktopTabsProvider.select((tabs) => tabs.active));
  if (tab == null || tab.id == desktopHomeTabId) return null;
  if (tab.kind == TabKind.events) return 'Chess Events';
  if (tab.kind != TabKind.eventDetail) return tab.title;

  final section = ref.watch(
    eventLocationByTabProvider.select(
      (locations) => locations[tab.id]?.section,
    ),
  );
  if (section == null ||
      section == EventSection.about ||
      tab.title == TabKind.eventDetail.defaultTitle) {
    return tab.title;
  }
  return '${tab.title} ${section.label}';
});
