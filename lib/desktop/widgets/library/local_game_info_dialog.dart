import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/desktop/services/local_library_game_updater.dart';
import 'package:chessever/desktop/state/local_chess_library.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/event_info_popover.dart';
import 'package:chessever/desktop/widgets/library/library_save_to_folder_dialog.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';

/// Right-click → "Game info" on a local database row: shows every PGN tag the
/// import kept for [game], reusing the board's event-info body so both
/// surfaces render headers identically.
Future<void> showLocalGameInfoDialog(
  BuildContext context,
  LocalChessGame game,
) {
  final headers = <String, String>{
    for (final entry in game.game.metadata.entries)
      entry.key: entry.value?.toString() ?? '',
  };
  return showDesktopDialog<void>(
    context,
    child: Center(
      child: DesktopScrollHost(
        child: SingleChildScrollView(child: EventInfoBody(headers: headers)),
      ),
    ),
  );
}

/// The details of a game in the reader's own PGN file, ready to edit. Falls
/// back to the read-only info where the file cannot be written.
Future<void> showLocalGameDetailsEditor(
  BuildContext context,
  WidgetRef ref,
  LocalChessGame row, {
  Future<void> Function()? onRefresh,
}) async {
  if (!isLocalLibraryPgnUpdateSupported(row.sourcePath)) {
    return showLocalGameInfoDialog(context, row);
  }
  final ChessGame game;
  final String revision;
  try {
    game = ChessGame.fromPgn(row.id, row.rawPgn);
    revision = row.recordRevision;
  } catch (_) {
    return showLocalGameInfoDialog(context, row);
  }
  String name(String key) {
    final value = game.metadata[key]?.toString().trim() ?? '';
    return value.isEmpty ? key : value;
  }

  await showLibrarySaveToFolderDialog(
    context: context,
    ref: ref,
    games: [game],
    detailsOnly: true,
    updateTarget: LibraryUpdateTarget(
      title: '${name('White')} vs ${name('Black')}',
      subtitle: row.fileName,
      onUpdate: (edited) async {
        final library = ref.read(localChessLibraryProvider.notifier);
        final outcome = await updateLocalLibraryPgnGame(
          target: LocalLibraryGameUpdateTarget(
            sourcePath: row.sourcePath,
            indexInFile: row.indexInFile,
            fileGameCount: row.fileGameCount,
            pgnFingerprint: row.pgnFingerprint,
            recordRevision: revision,
          ),
          game: edited,
          repository: ref.read(localChessDatabaseRepositoryProvider),
        );
        await library.refreshSavedFile(
          outcome.sourcePath,
          warning: outcome.cacheRefreshWarning,
        );
        await onRefresh?.call();
      },
    ),
  );
}
