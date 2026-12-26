import 'package:chessever/desktop/state/tab_stream_sound.dart'
    show DesktopTabScope;
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/state/desktop_smart_games.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/opening_explorer_seed.dart';

/// A visit is local to this tab and destination. Never put it in history,
/// subscription state or an account provider. A board has its own game key.
typedef DirectScreenVisit = ({String tabId, Uri link, String? fen});

final directScreenPreviewProvider = StateProvider<DirectScreenVisit?>((ref) {
  final active = ref.watch(
    desktopTabsProvider.select((tabs) => (tabs.activeId, tabs.active?.kind)),
  );
  // Some tabs navigate without changing kind or id (e.g. a collection
  // section, Inbox message, or smart games preset).
  if (const {
    TabKind.inbox,
    TabKind.collectionWorkspace,
    TabKind.databaseWorkspace,
    TabKind.smartGames,
  }.contains(active.$2)) {
    ref.watch(desktopWebLocationProvider);
  }
  if (active.$2 == TabKind.smartGames && active.$1 != null) {
    ref.watch(desktopSmartEventViewProvider(active.$1!));
    ref.watch(
      desktopSmartEventTabStateByTabIdProvider.select(
        (states) => states[active.$1]?.request.criteriaKey,
      ),
    );
  }
  if (active.$2 == TabKind.players) {
    ref.watch(desktopWebLocationProvider);
    ref.watch(desktopTabsProvider.select((tabs) => tabs.active?.subtitle));
  }
  return null;
});

bool previewExplorerPosition(
  DirectScreenVisit? visit,
  String tabId,
  String fen,
) => visit != null && visit.tabId == tabId && visit.fen == fen;

// The router also reports handled errors and overlays as successful. Match
// the destination so a missed lookup cannot preview whatever was open before.
TabKind? _screenFor(Uri link) => switch (link.pathSegments) {
  ['app', 'inbox', _] => TabKind.inbox,
  ['my-likes'] => TabKind.library,
  ['favorites', 'games' || 'list'] => TabKind.favorites,
  ['databases' || 'folders', _] => TabKind.databaseWorkspace,
  ['collections', _] => TabKind.collectionWorkspace,
  ['my-prep', _] => TabKind.players,
  ['players', ...] => TabKind.players,
  ['smart-events', _] => TabKind.smartGames,
  ['explorer' || 'positions'] || ['openings', _] => TabKind.openingExplorer,
  _ => desktopWebListKind(link),
};

void updateScreenPreview(
  ProviderContainer container,
  Uri link, {
  required bool directEntry,
}) {
  final tab = container.read(desktopTabsProvider).active;
  if (tab == null || _screenFor(link) != tab.kind) return;
  if (!directEntry) {
    // Even a reused tab may now name another destination, e.g. My Likes
    // and Library share a tab and a canonical path.
    container.invalidate(directScreenPreviewProvider);
    return;
  }
  if (tab.kind == TabKind.board ||
      tab.kind == TabKind.play ||
      tab.kind == TabKind.news) {
    return;
  }
  container.read(directScreenPreviewProvider.notifier).state = (
    tabId: tab.id,
    link: link,
    fen:
        tab.kind == TabKind.openingExplorer
            ? container.read(openingExplorerSeedProvider)?.fen
            : null,
  );
}

/// Retained tabs can be mounted together. Only descendants of the linked
/// page may use its read preview, never another pane or a modal action.
abstract final class DirectScreenScope {
  static DirectScreenVisit? watch(BuildContext context, WidgetRef ref) {
    final scope = context.dependOnInheritedWidgetOfExactType<DesktopTabScope>();
    if (scope == null) return null;
    return ref.watch(
      directScreenPreviewProvider.select(
        (visit) => visit?.tabId == scope.tabId ? visit : null,
      ),
    );
  }

  static void leave(BuildContext context, WidgetRef ref) {
    final scope = context.getInheritedWidgetOfExactType<DesktopTabScope>();
    if (scope != null &&
        ref.read(directScreenPreviewProvider)?.tabId == scope.tabId) {
      ref.read(directScreenPreviewProvider.notifier).state = null;
    }
  }
}
