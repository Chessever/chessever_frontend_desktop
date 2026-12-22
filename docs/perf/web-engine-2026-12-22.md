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
- Trial, not shipped: a worker of its own compiles the known list (98 shaders, 15 KB compressed) while the app loads, with `KHR_parallel_shader_compile`. It draws nothing. On a simulated first visit, waiting fell from 4,240 ms to 139 ms and pauses above 50 ms from 20-23 to 3. On a repeat visit it delayed the first drawing by 100-400 ms, so it may run only once per browser version. Measured on Chrome only; the list belongs to one Flutter version.

**Before fixing anything,** profile a build made with `scripts/build_web.sh --no-strip-wasm`, and count what a widget test creates and removes. Time in a widget's own `build` says little: the board page's took 1.2 ms while a tab switch created over 2,000 widgets under it.

**Look at this again** if drawing goes above 5 ms a frame in `web_frames.mjs`, or when a Flutter release brings partial redraw to the web.
