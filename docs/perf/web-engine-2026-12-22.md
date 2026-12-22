# Web engine and browser limits · 22 December 2026

Why we do not fork Flutter or Chromium for smoothness. Read from the web engine of Flutter 3.51.0-0.1.pre (engine `e98d27d956`) and measured on chessever.com: M4 Max, 120 Hz, 1728 wide at 2x, Chrome 159. One frame at 120 Hz has 8.3 ms.

**How a frame is drawn.** The app's Dart code runs on the page thread. The scene goes to a skwasm worker, which draws every layer again at full canvas size and hands back one bitmap per canvas. There is no partial redraw (flutter/flutter#196633). A video or other embedded page adds a second full-size bitmap. One frame is drawn while at most one newer frame waits.

**What it costs here.** In normal frames drawing takes 1-3 ms and the Dart side, scene included, about 1 ms, so steady scrolling holds 115-125 fps. In the heavy frames the engine's own scene work is 3-4 ms of 70-130. The freezes on tab switches and page openings are Dart: one frame that builds and lays out too much. A forked engine would leave them as they are.

**Already in our Flutter:** the fixes for the threaded renderer, #190048 and #194139. Not yet in it: #195104 and #196104, which stop embedded pages from flashing when they come and go.

**What can fake a slow site**
- Energy Saver, on by default in Chrome and Helium: at 20% battery or less without a charger, every page gets 30 fps. An empty page measured 33.3 ms a frame with it and 8.3 ms without.
- The first time a new kind of drawing appears, its shader is compiled and the worker waits. Single waits of 56, 85 and 121 ms were seen, most were under 1 ms. Dart timings do not show them; `PERF_GL` in `scripts/perf/web_frames.mjs` does.

**Drawing pauses, found 23 December** (`scripts/perf/pauses`; test Chrome, live 23.19.43, other work running on the Mac)
- The pauses are shader compiles. The drawing worker stops for 50-120 ms for each shader it has never seen, several in a row on a new page. The browser keeps compiled shaders, but starts again after a browser update.
- Same Home run: 2,078 ms of waiting and pauses up to 365 ms with an empty store, 29 ms and 34 ms at most with a full one, at the same load. An event page with a full store had nothing above 28 ms at load 52, so a busy Mac alone does not do it.
- A full store still misses a shader now and then: five of 54-70 ms on one tour of the site.
- Not the cause: garbage collection (mostly 8-18 ms, off the drawing worker), uploads (13 ms at most), canvas resizes (2, at start), a stopped clock (21 ms at most).
- Seen once in 10 runs: 306 ms while Chrome saved the compiled app to its store (V8, `TriggerCachingAfterTimeout`). That lock is in the browser.
- Compiling the known shaders in a worker of its own while the app loads (`docs/agents/web.md`) removes most of it. Below.

**With and without the shader preparation, 23 December.** Production build, signed out, alternating runs on an M4 Max shared with other work (load 12-50). First visits had a new browser profile, 50 Mbit/s and shaders no store had seen; the run was Home, Events, an event and a board. Median, worst in brackets.

| Run | | First picture | Usable | Pauses over 50 ms | Longest pause | Waiting for shaders |
|---|---|---|---|---|---|---|
| First visit, 5 each | without | 2,967 (3,257) | 7,781 (9,736) | 15 (18) | 1,281 (1,940) | 5,336 (5,798) |
| | with | 2,169 (3,123) | 3,612 (4,104) | 7 (10) | 211 (678) | 978 (1,521) |
| | half the list missing | 2,874 (3,390) | 4,216 (5,312) | 17 (17) | 535 (887) | 2,850 (3,339) |
| First visit, page 4x slower, 4 each | without | 3,534 (3,768) | 5,385 (5,851) | 20 (23) | 776 (959) | 4,019 (4,212) |
| | with | 3,696 (4,000) | 5,874 (6,113) | 22 (33) | 391 (622) | 1,026 (1,105) |
| Phone-size window, Home only, 4 each | without | 3,316 (3,325) | 4,124 (4,387) | 8 (9) | 779 (804) | 3,154 (3,307) |
| | with | 2,348 (2,422) | 3,475 (3,781) | 6 (8) | 148 (162) | 1,122 (1,185) |
| Repeat visit, 7 each | without | 533 (711) | 1,548 (1,825) | 1 (2) | 71 (88) | 66 (100) |
| | with | 543 (676) | 543 (1,890) | 1 (2) | 62 (99) | 57 (104) |

- "Usable" is the end of the last pause over 50 ms before a quiet second. On repeat visits it jumps between 0.5 and 1.8 s in both, because one pause is right around 50 ms.
- A slow processor starts slightly later with it, which is why it is limited to Apple silicon Macs with 8 cores and 8 GB. The slowdown leaves the GPU process at full speed, so a weak computer has not been measured.
- With the shaders already stored but the note gone, the start was the same: 601 ms with, 620 without.

**Before fixing anything,** profile a build made with `scripts/build_web.sh --no-strip-wasm`, and count what a widget test creates and removes. Time in a widget's own `build` says little: the board page's took 1.2 ms while a tab switch created over 2,000 widgets under it.

**Look at this again** if drawing goes above 5 ms a frame in `web_frames.mjs`, or when a Flutter release brings partial redraw to the web.
