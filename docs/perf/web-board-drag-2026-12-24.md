# Board smoothness on the website · 24 December 2026

Measured on an M4 Max, 120 Hz, 1700 x 938 at 2x, Chrome 159, with other work running on the Mac: load 18-43 for the dragged piece, 85-820 for the other effects unless noted. ChessEver and lichess.org ran one after the other in the same window. The screen was captured and the pieces found in every picture, so the numbers are what the eye gets, not what the app believes it drew.

## The dragged piece

With real macOS mouse events our piece showed where the hand had been 36 ms ago; on lichess it was 20 ms, on an empty page 17.5 ms. In a drag of four seconds we had 18, 21, 29 and 26 gaps over 25 ms, lichess 2, 0, 2 and 4.

**Cause.** The app needs under 2 ms for a frame. Its picture comes back from the drawing worker about 1.5 ms after the frame began, but the browser has closed that frame by then and shows the picture with the next one, 8.75 ms later on average and up to 16. An element of the page that is moved from the pointer event goes out in the same frame. Faster Dart code cannot remove that wait.

**Change.** On the website the browser draws the dragged piece (`lib/web/board_drag_piece_web.dart`, through `DragPieceLayer` in chessground). Flutter still decides the piece, the target and the move. The element stays after the release until Flutter's picture with the landed piece is put on the canvas, so the piece never blinks. Touch, a board in a second window and pieces that are not loaded yet use the Flutter piece. With scripted input at load 20 the new piece was 18.5 ms behind the hand and the old one 28. Off switch: `_enabled` in that file, or for one browser `localStorage['chessever.drag-piece'] = 'flutter'`.

**What it was not.** Mouse events reach the page 14 ms late, but on lichess and on an empty page too.

## The rest of the board

| Effect | ChessEver before | lichess, engine on |
|---|---|---|
| Frame around the hovered piece, mouse moving (115 ms on each square) | at full strength on 8 of 20 squares | has none |
| Select, deselect | at once | at once |
| Capture, castling: gaps over 25 ms | 2 of 56, 0 of 61 | 0 of 93, 0 of 89 |
| Taking a move back | 0 of 57 | 1 of 85 |
| Arrow key held | 1 of 234 | 39 of 378 |
| Resizing the board | 3 of 106 | 19 of 60 (engine off) |
| Largest visible jump of a piece on a four-square move, three runs at load 42-67 | 85, 88, 88 px; now 53, 57, 57 | 56 px in one run |
| Check highlight, promotion picker | at once | at once; the picker fades in, 3 of 55 |

- **Hovered piece:** the frame was built again for every square and faded in from nothing over 240 ms, so it never caught up with a moving mouse: on average it showed at a third of its strength. It is now painted at once and rebuilds nothing: 20 of 20 squares, 31 ms after the mouse enters.
- **Moving pieces:** the frame rate was right, but a cubic curve in 180 ms puts most of the way into a few pictures. The gentler curve takes the same time. By calculation the largest step at 120 Hz goes from 45 to 29 px; lichess takes 300 ms and has 28.

**Still open:** a move the reader plays costs one frame of 10-15 ms in our own code, which starts the slide a little late. Premove marks, move badges, autoplay, the eval bar and an arriving live move are not measured yet, and neither is a run with a real mouse on the new build.

## Traps

- Scripted input hides the delay of the dragged piece: it said "within 2 ms of lichess". Use real mouse events with the window in front, and ask before taking over the pointer.
- macOS events posted to a browser in the background mostly do not arrive.
- Chrome reports fractions of a pixel for a real mouse. `package:web` types `clientX` as int, and reading it that way throws.
- A recorder that counts pictures for a while after the release reports idle time as a gap. Most of the 76-293 ms gaps in the first recording were that.
- Gaps between changes say nothing about an effect that appears at once: it changes once per square. Measure how soon and how strongly it shows.
- Signed-out visitors get a dialog at the 20th half-move. It covers the board and looks like a frozen drag.
- A click on lichess's engine switch keeps the keyboard focus there; its arrow keys then do nothing.
