import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/panes/library_pane.dart';
import 'package:chessever/desktop/panes/player_workspace_pane.dart';

Widget buildLibraryPane() => const LibraryPane();

Widget buildDatabaseWorkspacePane(String tabId) =>
    DatabaseWorkspacePane(tabId: tabId);

Widget buildPlayerWorkspacePane({
  Key? key,
  String? tabId,
  String? pinnedPlayerId,
  String? hostTabId,
}) => PlayerWorkspacePane(
  key: key,
  tabId: tabId,
  pinnedPlayerId: pinnedPlayerId,
  hostTabId: hostTabId,
);
