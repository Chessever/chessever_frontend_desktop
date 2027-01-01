import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:chessever/desktop/shell/desktop_nav_icons.dart';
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
    this.numbered = true,
  });

  final DesktopPane pane;
  final String label;
  final String paletteTitle;
  final String? paletteSubtitle;
  final IconData icon;

  /// Hidden discovery routes remain available to the command palette and URLs.
  final bool showInSidebar;

  /// Whether the sidebar row has a number shortcut. A row added between the
  /// others goes without, so the numbers people know stay where they are.
  final bool numbered;
}

const List<DesktopMainRoute> desktopMainRoutes = [
  DesktopMainRoute(
    pane: DesktopPane.tournaments,
    label: 'Home',
    paletteTitle: 'Open Home',
    paletteSubtitle: 'Live broadcasts and recent events',
    icon: DesktopNavIcons.home,
  ),
  DesktopMainRoute(
    pane: DesktopPane.events,
    label: 'Events',
    paletteTitle: 'Open Events',
    paletteSubtitle: 'Browse live, upcoming, and past chess events',
    icon: DesktopNavIcons.events,
  ),
  DesktopMainRoute(
    pane: DesktopPane.rankings,
    label: 'Rankings',
    paletteTitle: 'Open Rankings',
    paletteSubtitle: 'Browse FIDE player and federation rankings',
    icon: DesktopNavIcons.rankings,
  ),
  DesktopMainRoute(
    pane: DesktopPane.headToHead,
    numbered: false,
    label: 'Head to Head',
    paletteTitle: 'Open Head to Head',
    paletteSubtitle: 'The score of two players and their games',
    icon: DesktopNavIcons.headToHead,
  ),
  DesktopMainRoute(
    pane: DesktopPane.library,
    label: 'Library',
    paletteTitle: 'Open Library',
    paletteSubtitle: 'Search games, players, openings',
    icon: DesktopNavIcons.library,
  ),
  DesktopMainRoute(
    pane: DesktopPane.collections,
    showInSidebar: false,
    label: 'Collections',
    paletteTitle: 'Open Collections',
    paletteSubtitle: 'Annotated game collections by their authors',
    icon: DesktopNavIcons.collections,
  ),
  DesktopMainRoute(
    pane: DesktopPane.favorites,
    showInSidebar: false,
    label: 'Favorites',
    paletteTitle: 'Open Favorites',
    icon: DesktopNavIcons.favorites,
  ),
  DesktopMainRoute(
    pane: DesktopPane.players,
    label: 'Prep',
    paletteTitle: 'Open Prep',
    paletteSubtitle: 'Prep a player from ChessEver, Lichess, and Chess.com',
    icon: DesktopNavIcons.prepare,
  ),
  DesktopMainRoute(
    pane: DesktopPane.countrymen,
    showInSidebar: false,
    label: 'Countrymen',
    paletteTitle: 'Open Countrymen',
    icon: DesktopNavIcons.countrymen,
  ),
  DesktopMainRoute(
    pane: DesktopPane.board,
    label: 'Board',
    paletteTitle: 'Open Board',
    paletteSubtitle: 'Analysis board and notation',
    icon: DesktopNavIcons.board,
  ),
  DesktopMainRoute(
    pane: DesktopPane.play,
    label: 'Play',
    paletteTitle: 'Open Play',
    paletteSubtitle: 'Play the engine and manage local tournaments',
    icon: DesktopNavIcons.play,
  ),
  DesktopMainRoute(
    pane: DesktopPane.inbox,
    showInSidebar: false,
    label: 'Inbox',
    paletteTitle: 'Open Inbox',
    paletteSubtitle: 'Updates and chess tips from the ChessEver team',
    icon: DesktopNavIcons.inbox,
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
    icon: DesktopNavIcons.repertoire,
  ),
  DesktopMainRoute(
    pane: DesktopPane.news,
    showInSidebar: false,
    label: 'News',
    paletteTitle: 'Open News',
    icon: DesktopNavIcons.news,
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
    this.numbered = true,
  });

  final String label;
  final IconData icon;
  final DesktopPane? pane;
  final SitePage? page;
  final String? primaryShortcutKey;
  final bool numbered;
}

final desktopSidebarRoutes = <DesktopSidebarEntry>[
  for (final route in desktopMainRoutes)
    if (route.showInSidebar) ...[
      DesktopSidebarEntry(
        label: route.label,
        icon: route.icon,
        pane: route.pane,
        numbered: route.numbered,
      ),
      if (route.pane == DesktopPane.events)
        const DesktopSidebarEntry(
          label: 'Creators',
          icon: DesktopNavIcons.creators,
          page: SitePage.creators,
        ),
    ],
];

final _numberedRoutes = [
  for (final entry in desktopSidebarRoutes)
    if (entry.numbered) entry,
];

String desktopPrimaryShortcutLabel(String key, {bool? isMacOS}) {
  final usesMacOS = isMacOS ?? keyboardUsesMacModifiers;
  return usesMacOS ? '⌘$key' : 'Ctrl+$key';
}

int? desktopMainRouteShortcutNumber(DesktopPane pane) =>
    _shortcutNumber(_numberedRoutes.indexWhere((route) => route.pane == pane));

int? _shortcutNumber(int index) {
  if (index < 0 || index >= desktopMainRouteShortcutKeys.length) return null;
  return (index + 1) % 10;
}

/// Null in a browser, which keeps ⌘/Ctrl+1–8 for its own tabs.
String? desktopMainRouteShortcutLabel(DesktopPane pane, {bool? isMacOS}) {
  final number = desktopMainRouteShortcutNumber(pane);
  if (number == null || kIsWeb) return null;
  return desktopPrimaryShortcutLabel('$number', isMacOS: isMacOS);
}

String? desktopSidebarShortcutLabel(
  DesktopSidebarEntry entry, {
  bool? isMacOS,
}) {
  final number =
      kIsWeb ? null : _shortcutNumber(_numberedRoutes.indexOf(entry));
  final key = number?.toString() ?? entry.primaryShortcutKey;
  return key == null
      ? null
      : desktopPrimaryShortcutLabel(key, isMacOS: isMacOS);
}

Iterable<({LogicalKeyboardKey key, DesktopPane? pane, SitePage? page})>
desktopMainRouteShortcutBindings() sync* {
  final routes = _numberedRoutes;
  for (var i = 0; i < routes.length; i++) {
    if (i >= desktopMainRouteShortcutKeys.length) break;
    yield (
      key: desktopMainRouteShortcutKeys[i],
      pane: routes[i].pane,
      page: routes[i].page,
    );
  }
}
