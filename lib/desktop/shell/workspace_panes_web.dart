import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/panes/library_pane.dart'
    deferred as library_panes
    show LibraryPane, DatabaseWorkspacePane;
import 'package:chessever/desktop/panes/player_workspace_pane.dart'
    deferred as players
    show PlayerWorkspacePane;
import 'package:chessever/desktop/widgets/deferred_workspace_pane.dart';

Widget buildLibraryPane() => DeferredWorkspacePane(
  key: const ValueKey('library'),
  label: 'Library',
  module: _library,
  builder: (_) => library_panes.LibraryPane(),
);

Widget buildDatabaseWorkspacePane(String tabId) => DeferredWorkspacePane(
  key: ValueKey(tabId),
  label: 'Database',
  module: _library,
  builder: (_) => library_panes.DatabaseWorkspacePane(tabId: tabId),
);

Widget buildPlayerWorkspacePane({
  Key? key,
  String? tabId,
  String? pinnedPlayerId,
  String? hostTabId,
}) => DeferredWorkspacePane(
  key: key,
  label: 'Players',
  module: _players,
  builder:
      (_) => players.PlayerWorkspacePane(
        tabId: tabId,
        pinnedPlayerId: pinnedPlayerId,
        hostTabId: hostTabId,
      ),
);

final _library = DeferredWorkspaceModule(() => library_panes.loadLibrary());
final _players = DeferredWorkspaceModule(() => players.loadLibrary());
