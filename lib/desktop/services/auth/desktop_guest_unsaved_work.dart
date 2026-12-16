import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import 'package:chessever/desktop/services/board_unsaved_analysis_guard.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart'
    show exportGameToPgn;

/// A board tab holding analysis that has not been saved anywhere yet.
@immutable
class DesktopUnsavedBoard {
  const DesktopUnsavedBoard({
    required this.tabId,
    required this.title,
    required this.pgn,
  });

  final String tabId;
  final String title;
  final String pgn;
}

/// Collects every board tab with unsaved analysis, preferring the mounted
/// pane's live reader because the retained session can lag the latest edit.
///
/// Read-only: nothing here closes a tab or clears a session.
List<DesktopUnsavedBoard> collectDesktopUnsavedBoards({
  required Map<String, BoardPaneSession> retainedSessions,
  required Map<String, ({Object? seed, BoardPaneSession session}) Function()>
  liveReaders,
  required Map<String, String> titlesByTabId,
  Set<String> excludedTabIds = const <String>{},
}) {
  // [excludedTabIds] are boards whose game may not leave the app (a game
  // read from a published collection): analysis on them is not exported.
  final tabIds = <String>{
    ...retainedSessions.keys,
    ...liveReaders.keys,
  }.difference(excludedTabIds);
  final result = <DesktopUnsavedBoard>[];
  for (final tabId in tabIds) {
    BoardPaneSession? session;
    final reader = liveReaders[tabId];
    if (reader != null) {
      try {
        session = reader().session;
      } catch (_) {
        session = null;
      }
    }
    session ??= retainedSessions[tabId];
    if (!boardSessionHasUnsavedAnalysis(session)) continue;
    final pgn = exportGameToPgn(boardSessionUserGame(session!)).trim();
    if (pgn.isEmpty) continue;
    final title = titlesByTabId[tabId]?.trim();
    result.add(
      DesktopUnsavedBoard(
        tabId: tabId,
        title: title == null || title.isEmpty ? 'Board' : title,
        pgn: pgn,
      ),
    );
  }
  return result;
}

/// One PGN file holding every unsaved board, games separated by a blank line.
String combineDesktopUnsavedBoardsPgn(List<DesktopUnsavedBoard> boards) {
  return '${boards.map((board) => board.pgn.trim()).join('\n\n')}\n';
}

/// Asks where to write the unsaved boards and writes them. Returns the written
/// path, or `null` when the user cancelled the save dialog.
Future<String?> exportDesktopUnsavedBoards(
  List<DesktopUnsavedBoard> boards,
) async {
  if (boards.isEmpty) return null;
  final saved = await FilePicker.saveFile(
    dialogTitle: 'Export unsaved analysis as PGN',
    fileName: 'chessever-unsaved-analysis.pgn',
    bytes: Uint8List.fromList(utf8.encode(combineDesktopUnsavedBoardsPgn(boards))),
    mimeType: 'application/x-chess-pgn',
    darwinOptions: const DarwinOptions(saveExtensions: ['pgn']),
    windowsOptions: const WindowsOptions(saveExtensions: ['pgn']),
    linuxOptions: const LinuxOptions(saveExtensions: ['pgn']),
  );
  if (saved == null) return null;
  return saved.scheme == 'file' ? saved.toFilePath() : saved.toString();
}
