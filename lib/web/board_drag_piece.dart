// The piece under the mouse on chessever.com, drawn by the browser itself.
//
// Flutter's picture is finished about 1.5 ms after a frame starts, but the
// browser has closed that frame by then and shows it with the next one. An
// element moved from the pointer event goes out in the same frame. Measured
// with real mouse events: docs/perf/web-board-drag-2026-12-24.md.
//
// Off switch: `_enabled` in board_drag_piece_web.dart, or for one browser
// localStorage['chessever.drag-piece'] = 'flutter'.
import 'board_drag_piece_stub.dart'
    if (dart.library.js_interop) 'board_drag_piece_web.dart'
    as platform;

/// Lets the browser draw dragged pieces. Does nothing in the desktop apps.
void installBoardDragPiece() => platform.installBoardDragPiece();
