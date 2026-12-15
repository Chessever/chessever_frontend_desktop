import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/panes/settings_pane.dart';

/// The Board settings tab ([TabKind.boardSettings], the board ⋯ menu, the
/// `openBoardSettings` shortcut and `?section=board`). Board preferences now
/// live on the Settings page, so this opens it at the Board section. The tab
/// kind stays because restored sessions and links still name it.
class BoardSettingsPane extends StatelessWidget {
  const BoardSettingsPane({super.key});

  @override
  Widget build(BuildContext context) =>
      const SettingsPane(initialSection: SettingsSectionId.board);
}
