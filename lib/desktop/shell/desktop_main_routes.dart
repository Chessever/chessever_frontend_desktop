import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/utils/host_platform.dart';

@immutable
class DesktopMainRoute {
  const DesktopMainRoute({
    required this.pane,
    required this.label,
    required this.paletteTitle,
    required this.icon,
    this.paletteSubtitle,
    this.showInSidebar = true,
  });

  final DesktopPane pane;
  final String label;
  final String paletteTitle;
  final String? paletteSubtitle;
  final IconData icon;

  /// Hidden discovery routes remain available to the command palette and URLs.
  final bool showInSidebar;
}

const List<DesktopMainRoute> desktopMainRoutes = [
  DesktopMainRoute(
    pane: DesktopPane.tournaments,
    label: 'Home',
    paletteTitle: 'Open Home',
    paletteSubtitle: 'Live broadcasts and recent events',
    icon: Icons.home_outlined,
  ),
  DesktopMainRoute(
    pane: DesktopPane.events,
    label: 'Events',
    paletteTitle: 'Open Events',
    paletteSubtitle: 'Browse live, upcoming, and past chess events',
    icon: Icons.event_outlined,
  ),
  DesktopMainRoute(
    pane: DesktopPane.rankings,
    label: 'Rankings',
    paletteTitle: 'Open Rankings',
    paletteSubtitle: 'Browse FIDE player and federation rankings',
    icon: Icons.groups_outlined,
  ),
  DesktopMainRoute(
    pane: DesktopPane.library,
    label: 'Library',
    paletteTitle: 'Open Library',
    paletteSubtitle: 'Search games, players, openings',
    icon: Icons.menu_book_outlined,
  ),
  DesktopMainRoute(
    pane: DesktopPane.collections,
    showInSidebar: false,
    label: 'Collections',
    paletteTitle: 'Open Collections',
    paletteSubtitle: 'Annotated game collections by their authors',
    icon: Icons.auto_stories_outlined,
  ),
  DesktopMainRoute(
    pane: DesktopPane.favorites,
    showInSidebar: false,
    label: 'Favorites',
    paletteTitle: 'Open Favorites',
    icon: Icons.favorite_outline,
  ),
  DesktopMainRoute(
    pane: DesktopPane.players,
    label: 'Prepare',
    paletteTitle: 'Open Prepare',
    paletteSubtitle: 'Prep a player from ChessEver, Lichess, and Chess.com',
    icon: Icons.person_search_outlined,
  ),
  DesktopMainRoute(
    pane: DesktopPane.countrymen,
    showInSidebar: false,
    label: 'Countrymen',
    paletteTitle: 'Open Countrymen',
    icon: Icons.public_outlined,
  ),
  DesktopMainRoute(
    pane: DesktopPane.board,
    label: 'Board',
    paletteTitle: 'Open Board',
    paletteSubtitle: 'Analysis board and notation',
    icon: Icons.grid_4x4,
  ),
  DesktopMainRoute(
    pane: DesktopPane.play,
    label: 'Play',
    paletteTitle: 'Open Play',
    paletteSubtitle: 'Play the engine and manage local tournaments',
    icon: Icons.sports_esports_outlined,
  ),
  DesktopMainRoute(
    pane: DesktopPane.inbox,
    label: 'Inbox',
    paletteTitle: 'Open Inbox',
    paletteSubtitle: 'Updates and chess tips from the ChessEver team',
    icon: Icons.inbox_outlined,
  ),
  // Home's Discovery grid is Repertoire's door, as Collections' and
  // Favorites' are: no sidebar row and no number shortcut. The command
  // palette and /app/repertoire still open it.
  DesktopMainRoute(
    pane: DesktopPane.repertoire,
    showInSidebar: false,
    label: 'Repertoire',
    paletteTitle: 'Open Repertoire',
    paletteSubtitle: 'Your saved openings and positions, and their games',
    icon: Icons.account_tree_outlined,
  ),
  DesktopMainRoute(
    pane: DesktopPane.news,
    showInSidebar: false,
    label: 'News',
    paletteTitle: 'Open News',
    icon: Icons.newspaper_outlined,
  ),
];

const List<LogicalKeyboardKey> desktopMainRouteShortcutKeys = [
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
  LogicalKeyboardKey.digit0,
];

/// The sidebar and compact web menu share the same order. Creators opens a
/// site page through the existing URL handler, not a dedicated pane.
@immutable
class DesktopSidebarEntry {
  const DesktopSidebarEntry({
    required this.label,
    required this.icon,
    this.pane,
    this.page,
    this.primaryShortcutKey,
  });

  final String label;
  final IconData icon;
  final DesktopPane? pane;
  final SitePage? page;
  final String? primaryShortcutKey;
}

final desktopSidebarRoutes = <DesktopSidebarEntry>[
  for (final route in desktopMainRoutes)
    if (route.showInSidebar) ...[
      DesktopSidebarEntry(
        label: route.label,
        icon: route.icon,
        pane: route.pane,
      ),
      if (route.pane == DesktopPane.events)
        const DesktopSidebarEntry(
          label: 'Creators',
          icon: Icons.ondemand_video_outlined,
          page: SitePage.creators,
        ),
    ],
];

/// Inbox remains an auxiliary action without a number shortcut.
final _routesInShortcutOrder = desktopSidebarRoutes
    .where((route) => route.pane != DesktopPane.inbox)
    .toList(growable: false);

String desktopPrimaryShortcutLabel(String key, {bool? isMacOS}) {
  final usesMacOS = isMacOS ?? keyboardUsesMacModifiers;
  return usesMacOS ? '⌘$key' : 'Ctrl+$key';
}

int? desktopMainRouteShortcutNumber(DesktopPane pane) => _shortcutNumber(
  _routesInShortcutOrder.indexWhere((route) => route.pane == pane),
);

int? _shortcutNumber(int index) {
  if (index < 0 || index >= desktopMainRouteShortcutKeys.length) return null;
  return (index + 1) % 10;
}

String? desktopMainRouteShortcutLabel(DesktopPane pane, {bool? isMacOS}) {
  final number = desktopMainRouteShortcutNumber(pane);
  if (number == null) return null;
  return desktopPrimaryShortcutLabel('$number', isMacOS: isMacOS);
}

String? desktopSidebarShortcutLabel(
  DesktopSidebarEntry entry, {
  bool? isMacOS,
}) {
  final number = _shortcutNumber(_routesInShortcutOrder.indexOf(entry));
  final key = number?.toString() ?? entry.primaryShortcutKey;
  return key == null
      ? null
      : desktopPrimaryShortcutLabel(key, isMacOS: isMacOS);
}

Iterable<({LogicalKeyboardKey key, DesktopPane? pane, SitePage? page})>
desktopMainRouteShortcutBindings() sync* {
  final routes = _routesInShortcutOrder;
  for (var i = 0; i < routes.length; i++) {
    if (i >= desktopMainRouteShortcutKeys.length) break;
    yield (
      key: desktopMainRouteShortcutKeys[i],
      pane: routes[i].pane,
      page: routes[i].page,
    );
  }
}
