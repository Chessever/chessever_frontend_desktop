# Build Smart Games List rows near the viewport

**Smart Games List · Desktop and Wasm frontend · December 12, 2026**

**Review Smart Games List by itself.** The patch limits work to rows near the viewport. In the 400-game single-date first pass it reduced Chrome build p99 from 11.790 to 3.610 ms and Windows build p99 from 18.106 to 1.959 ms. Over all three fixtures and both passes, either-stage overruns fell from 2,557 to zero in 11,496 received frames per version. Every observed patched frame also fit 8.33 ms when its two stage durations were added. Windows missed the first callback of each pass on both versions. No missing sample was treated as zero.

For many shorter dates, the first framework frame arrived earlier but Chrome occasionally spent more time creating rows during scrolling. Release still needs the normal review, outstanding test failures accounted for in CI and a check in the actual app with live data. This workstation cannot certify 120 Hz presentation.

## Scope and trade-off

The old expanded table paints every row of a visible date. The patch creates rows only around the viewport, in one decorated sliver with a 30 px heading, 38 px rows and exact total extent. This keeps the heading and row divider in the same paint order. The keyboard helper can locate an unmounted row from its date header. The batch stream, route continuation, lock rules and game ordering are unchanged.

For 400 games on one date the framework called row paint 96,000 → 4,524 times in the separate debug run, a 21.22× reduction. The first-pass build p99 improved by 3.27× in Chrome and 9.24× on Windows. These ratios measure work on one fixture. FPS was outside the scope of this test.

For 20 groups of 20 games, median first-framework time fell 619 → 185 ms in Chrome and 355 → 140 ms on Windows. Chrome first-pass scroll build p99 rose 2.365 → 3.335 ms. Raster p99 fell 2.160 → 1.765 ms, and paired sum p99 rose 3.710 → 4.810 ms. Windows build p99 improved 2.318 → 1.941 ms. Neither version exceeded the 8.33 ms combined budget in this fixture. The 96-game single-date case improved on both platforms.

To isolate the extra Chrome work, a separate debug run counted row layouts at each of the same 240 offsets. Exactly 68 steps had a new row layout. They matched the 68 steps with more than one widget build. At those same offsets in Chrome profiles, median first-pass build rose from 1.147 to 2.188 ms. The other 172 steps improved from 1.140 to 0.956 ms. Seven of the ten slowest candidate steps on first pass and all ten on repeat coincided with row construction. This is an association across deterministic replays. The profile did not have the debug counters attached. Keeping the current lazy behavior is justified by the opening gain and the observed frame margin. A hybrid or additional cache would require separate evidence.

## First-pass results

| Platform | List | Pairs | Framework frame ms | Build p99 | Raster p99 | Sum p99 | Either >8.33 | Frames |
|---|---|---|---|---|---|---|---|---|
| Chrome Wasm | 400 · 20 dates | 4 | 619.178 → 184.725 | 2.365 → 3.335 | 2.160 → 1.765 | 3.71 → 4.81 | 0 → 0 | 960 → 960 |
| Chrome Wasm | 96 · one date | 4 | 280.063 → 176.808 | 4.399 → 3.824 | 1.976 → 1.810 | 6.13 → 5.464 | 0 → 0 | 960 → 960 |
| Chrome Wasm | 400 · one date | 4 | 725.942 → 309.93 | 11.790 → 3.610 | 2.690 → 1.790 | 14.375 → 4.925 | 343 → 0 | 960 → 960 |
| Windows · release workflow SDK | 400 · one date | 4 | 513.642 → 305.791 | 18.106 → 1.959 | 4.445 → 2.845 | 21.732 → 4.182 | 956 → 0 | 956 → 956 |
| Windows · release workflow SDK | 400 · 20 dates | 4 | 354.54 → 140.151 | 2.318 → 1.941 | 2.576 → 2.334 | 4.42 → 3.845 | 0 → 0 | 956 → 956 |
| Windows · release workflow SDK | 96 · one date | 4 | 126.954 → 88.818 | 4.720 → 2.060 | 2.797 → 2.523 | 6.926 → 4.34 | 0 → 0 | 956 → 956 |

Each cell reads main → candidate. Framework frame measures the median from mounting the fixture through the first Flutter endOfFrame. It excludes launch, network, settling time and physical presentation. Timing columns are milliseconds. Either counts a frame once if build or raster exceeded 1000/120 ms. Sum p99 combines timings on the same frame. Build and raster can overlap.

On repeat, the 400-game single-date build p99 fell 11.535 → 3.024 ms in Chrome and 17.154 → 2.005 ms on Windows. Its either-stage overruns fell from 302 to zero in Chrome and 956 to zero on Windows. The [detailed results](https://github.com/Chessever/chessever_frontend_desktop/blob/perf/phase4-rendering-study/docs/perf/results-2026-12-12.md) and interactive report include both passes, memory snapshots and individual paired runs.

## Correctness and release checks

- On the timed revision 23e519ee, two of the six new cases reproduced the problem on main. All six passed with the patch. The 31-file VM run recorded 266 passes, one browser-only skip and two failures. Both failures, Ctrl/Cmd-click in DefaultGamesTable and the Miniatures rating range slider, reproduced on unchanged main. All 21 focused Chrome Wasm tests passed, including the browser-only case. The temporary Wasm launcher reported a missing font manifest. Visual evidence comes from separate runs.
- On d4dc2513 the Smart Games candidate passed all six VM cases and all 21 focused Chrome Wasm cases. All three Dart files passed formatting. No usable Windows dartr binary was available. Flutter analysis exited 1 on both versions with zero errors, 39 warnings and 881 infos. The 920 diagnostic messages were identical after normalizing paths, location and order.
- The full patched VM run on d4dc2513 recorded **6,944 passes, 36 skips, 184 failures and one additional unfinished test**. Flutter omitted the unfinished test from its numeric failure count. Some skips require a different OS or private fixtures. The sole remaining worker was waiting in the stop-timeout case of steady_engine_session_test.dart. Its fake engine had already logged that it had finished. The worker was ended after 157 seconds. No passing result is inferred from a timeout.
- Rerunning all 60 affected files on unmodified d4dc2513 returned 765 passes, three skips, 184 failures and one unfinished test. The identical pending engine worker was ended after 154 seconds. There were 183 common failing test names and the same unfinished case. The candidate alone initially failed a Play right-drag arrow origin assertion (expected square 12, observed 51). The main rerun alone failed a mocked player-download duration assertion by 1 ms. The tests use separate frontend fixtures. Only the affected files were rerun on main.
- Both initially unmatched failures proved intermittent on **both** versions. Two isolated runs per version gave arrow failures of 0/2 on main and 1/2 patched, and duration failures of 1/2 on each. Eight further repetitions per version in a shared test process gave the same arrow mismatch 2/8 on main and 6/8 patched, with no duration mismatch. The observed rate difference is unresolved. These are small, dependent samples. Every failure name and the stalled case were observed on unchanged main at least once. That does not establish a green suite or equal failure rates.
- A separate check on 6eca5941 passed eight of eight cases, comprising the six Smart Games checks and two extra probes for switching List → Card → Grid → List while scrolled and opening the selected game after an offscreen data replacement. The first probe initially searched for List widgets in Card view, then exposed a pending SQLite settings timer in the test environment. The corrected test uses the appropriate hit-testable widget in each layout and supplies offline engine preferences. All eight passed without changing application code. The two additional probes live only in the evidence package.

The six regression tests cover nearby row lifetime, visible and offscreen live results, Home/End and mixed pointer and keyboard scrolling, board opening with the ordered continuation, filtering, group collapse and replacement. Both previously failing assertions passed with the patch. The earlier VM visual run matched all 36 Smart Games images at 1×, 1.5× and 2×.

Windows PrintWindow captured only the application client, with all nine pairs matching on the release SDK and all nine matching on the original SDK. Both versions on the latter emitted the Impeller error noted above. A comparison cannot rule out a defect present in both arms.

The Chrome checks used exact full-frame RGB comparison at the start, at 1,308 px and at 2,880 px across three List cases plus Card and Grid. Flutter waits 600 ms before a 300 ms scrollbar fade. The default screenshot followed a 440 ms hold and a 380 ms driver delay. The later checks used a 600 ms or a 40 ms driver delay instead. No crop, mask or tolerance was used for pass counts.

| Chrome capture | Matched | Observation |
|---|---|---|
| During fade | 11 / 15 | Four differences were confined to x=1252–1259, the eight-pixel scrollbar thumb. Maximum channel change was 5 of 255. |
| Late capture | 14 / 15 | All nine List views matched. The Grid initial capture caught the second version 24 px into the scroll. The shift is consistent with a capture reaching the compositor after the initial 750 ms hold. |
| Before fade | 15 / 15 | All 15 matched, including the prior four scrollbar cases and the Grid initial state. |

The five mismatches remain in the package. Comparisons are limited to the fixture and sampled positions. Isolated List rendering does not prove parity of every live session.

## Reproduce

The timed reference is 23e519ee. The replay kit and raw captures are retained locally. Use the kit to build separate main and patched profiles. The benchmark uses an 1100 × 680 offline fixture at DPR 1 and 240 steps of 12 px. The four launch pairs per fixture alternate AB, BA, AB, BA, with a repeat after remounting in each process. Only paired runs passing the CPU checks are scored. Windows returned 239 timings per pass and Chrome returned all 240. Chrome ran locally served Wasm with Skwasm, hardware acceleration and cross-origin isolation. All runs used the secondary display of a 60 Hz Windows host.

Use the original Flutter d040ef5c for Chrome and the workflow SDK c9a30373 for the separate Windows list exports. The Windows test_api override is confined to those disposable builds. The original SDK comparison on Windows was excluded because both versions reported missing Impeller text atlas bounds. The workflow SDK changes the diagnostic logging level, so silence there does not prove a renderer fix. No macOS or physical high-refresh measurement was taken.

In a patched desktop checkout with locked dependencies, run the first command. In the corresponding replay driver directories, run the other two serially with the machine idle.

~~~powershell
flutter test --no-pub -r expanded -j 1 test/desktop/smart_games_list_test.dart
python trial.py web current precise smartWeb 4 smart short day
python trial.py native pinmain pinrows pinWin 4 day smart short
~~~

To check the saved numbers without a rebuild, extract replay.zip, measurements.zip and correctness.zip together and run python -B driver/regenerate.py ../verified in rendering. The trace manifests are in rendering/driver. Use Entry for 20 dates and Day for one large date. The heavily instrumented Rows reference trace lost its end marker. Both Entry recordings have complete marks. All statistical results use separate untraced runs.

The review branch starts at 6eca5941. Its two production files match the tested candidate. Keep board and For You experiments separate. Reverting this change restores the original table and keyboard behavior.
