# Board smoothness on the website · 24 December 2026

Measured on an M4 Max, 120 Hz, 1700 x 938 at 2x, Chrome 159, with other work running on the Mac: load 18-43 for the dragged piece, 85-820 for the other effects unless noted. ChessEver and lichess.org ran one after the other in the same window. The screen was captured and the pieces found in every picture, so the numbers are what the eye gets, not what the app believes it drew.

## The dragged piece

With real macOS mouse events our piece showed where the hand had been 36 ms ago; on lichess it was 20 ms, on an empty page 17.5 ms. In a drag of four seconds we had 18, 21, 29 and 26 gaps over 25 ms, lichess 2, 0, 2 and 4.

**Cause.** The app needs under 2 ms for a frame. Its picture comes back from the drawing worker about 1.5 ms after the frame began, but the browser has closed that frame by then and shows the picture with the next one, 8.75 ms later on average and up to 16. An element of the page that is moved from the pointer event goes out in the same frame. Faster Dart code cannot remove that wait.

**Change.** On the website the browser draws the dragged piece (`lib/web/board_drag_piece_web.dart`, through `DragPieceLayer` in chessground). Flutter still decides the piece, the target and the move. The element stays after the release until Flutter's picture with the landed piece is put on the canvas, so the piece never blinks. Touch, a board in a second window and pieces that are not loaded yet use the Flutter piece. With scripted input at load 20 the new piece was 18.5 ms behind the hand and the old one 28. Off switch: `_drags` in that file, or for one browser `localStorage['chessever.drag-piece'] = 'flutter'`.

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
- **Moving pieces:** a cubic curve in 180 ms puts most of the way into a few pictures. The slide now takes 220 ms on a gentler curve.

## Stepping through a game

A real game of 93 half-moves with notation, clocks and marks, stepped with buttons, arrow keys, quick presses and Play. Every number comes from the frames Chrome reports as shown.

**Cause.** No frame waited longer than 25 ms, on our board or on lichess. What looks like lag is the size of the steps: over a whole game the longest move jumped 74 px between two pictures (calculated), on lichess 46. On top of that most slides missed one beat, 16.7 instead of 8.3 ms, mostly at the start or the end: the first frame after a press lays out the whole board page, 5 ms on a calm Mac and 8-12 on a busy one.

**Change.** On the website the browser's compositor runs the slide (`DragPieceLayer.slide`), so a late Flutter frame does not hold it up. A new step in mid-slide starts where the piece is; a piece that has arrived goes back to the board, however fast the steps follow. The board draws the slide itself when something lies above it (a dialog, a video, the 3D board), and in a second window. Off switch: `_slides` in `lib/web/board_drag_piece_web.dart`, or `localStorage['chessever.sliding-piece'] = 'flutter'`.

| | New | Before | lichess |
|---|---|---|---|
| Slides that miss one beat | 15 of 42 (load 10) | 27 of 42 (load 11) | 14 of 28 (load 69) |
| Longest jump in one game, calculated | 38 px | 74 px | 46 px |
| 95% of pictures are this close to the ideal path, load 10 | 5 px | 14 px | - |
| Pictures per slide, page slowed 4x, load 29-33 | 19 of 24 | 11 of 17 | - |

The missed beats vary between runs; one earlier pair showed no gain. Chrome sometimes stamps two frames onto one screen refresh and skips the next, on lichess too.

**The hand-over.** The browser's piece may go only when Flutter's picture with the landed piece is on the canvas. On a busy page an older picture can still be on its way, so the second picture after the hand-over is the first safe one. Waiting for one made the piece blink on a page slowed 4x.

**Still open:** about a third of the slides miss one beat. Resizing the window or flipping the board in mid-slide can leave the moving piece out of one picture. Not measured: promotion while stepping, engine off, Safari, Firefox, 60 Hz screens, a real mouse on the new build, premove marks, move badges and an arriving live move.

## Traps

- Scripted input hides the delay of the dragged piece: it said "within 2 ms of lichess". Use real mouse events with the window in front, and ask before taking over the pointer.
- macOS events posted to a browser in the background mostly do not arrive.
- Chrome reports fractions of a pixel for a real mouse. `package:web` types `clientX` as int, and reading it that way throws.
- A recorder that counts pictures for a while after the release reports idle time as a gap. Most of the 76-293 ms gaps in the first recording were that.
- A screen capture of a window behind others records at 60 Hz and seems to lose every second picture, on lichess too. Count frames in a Chrome trace (`Display::FrameDisplayed`).
- Slow the page down with DevTools' 4x throttle to find hand-over faults: it showed the blink at once and does not load the Mac.
- Gaps between changes say nothing about an effect that appears at once: it changes once per square. Measure how soon and how strongly it shows.
- Signed-out visitors get a dialog at the 20th half-move. It covers the board and looks like a frozen drag.
- A click on lichess's engine switch keeps the keyboard focus there; its arrow keys then do nothing.
