# Phase 4 · Board panel results · 12 December 2026

> Historical Board experiment. The [final study](../../results-2026-12-12.md) records the current recommendation. Archive names refer to local captures.

## Original experiment

[Full patch](phase4-board-controls.patch) · Replay kit (local archive) · Evidence (local archive) · Diagnostic traces (local archive)

**Reuse the engine panel’s header controls between analysis updates.** The regular and split headers now reuse the settings, power and optional picture-in-picture widgets for the life of one outer panel build. The score, depth, lines and responsive layout still read the latest analysis. Changing settings, the selected state, position or callback can rebuild those controls normally. No persistent cache was added.

The baseline section below covers the fixture, timings and exclusions. The patch is local to the desktop/web frontend. The separate scrolling experiments are held.

| 240-step foreground board | Main builds | Patched builds | Change |
|---|---:|---:|---:|
| 48 engine-update frames | 5,740 | 2,792 | −51.4% |
| 184 other pointer frames | 2,756 | 2,756 | 0 |
| 8 release frames | 7,143 | 7,143 | 0 |
| Entire pass | 15,639 | 12,691 | −18.9% |
| Mean per step | 65.16 | 52.88 | −12.28 |

These are debug element builds. Separately, both header regressions saw 9 → 0 button rebuilds over three depth changes while the displayed depth changed three times. The count improvement alone cannot establish a change in frame time or perceived smoothness.

**Review recommendation.** The case for this patch is narrower than a general scrolling or dragging speedup. It removes measured redundant work with no new persistent state. The frame-time evidence is mixed. Across the four matched pairs, the pooled Chrome build p99 went from 12.045 to 11.375 ms on first pass and 8.980 to 8.386 ms on repeat. In each pass only two of four individual pairs had a lower build p99. Repeat raster p99 rose from 1.915 to 2.095 ms. Windows repeat build p99 improved in all four pairs, while its pooled first-pass build p99 rose from 4.646 to 4.725 ms. Chrome still exceeds the 8.33 ms target.

The pooled build p90 for engine updates during motion moved from 4.666 to 4.345 ms on first Chrome pass and 3.756 to 3.131 ms on repeat. Each fell in two of four Chrome pairs. There were zero stage misses in these in-motion update frames before and after on both platforms. This makes release and first-use work the more important targets.

## Profile results

Each cell shows main → patch. Build and raster show p50 / p90 / p99 in ms. The miss column counts build / raster / either over 8.33 ms, then either over 16.67 ms.

| Surface | Timed frames | Build | Raster | Misses | RSS MiB |
|---|---:|---|---|---|---|
| Chrome Wasm first | 959 → 959 | 1.644/5.715/12.045 → 1.505/5.354/11.375 | 1.610/2.110/8.659 → 1.525/2.040/8.535 | 37/10/47/9 → 29/11/40/8 | 230.8 → 230.7 |
| Chrome Wasm repeat | 960 → 960 | 1.226/4.151/8.980 → 1.209/3.934/8.386 | 1.211/1.580/1.915 → 1.240/1.575/2.095 | 14/0/14/0 → 10/0/10/0 | 261.4 → 262.9 |
| Windows first | 960 → 960 | 0.645/2.318/4.646 → 0.564/2.073/4.725 | 1.967/2.548/3.329 → 1.825/2.206/3.071 | 0/0/0/0 → 1/0/1/0 | 213.3 → 205.9 |
| Windows repeat | 960 → 960 | 0.568/2.187/4.436 → 0.521/2.038/4.158 | 1.863/2.480/2.980 → 1.792/2.055/2.794 | 0/0/0/0 → 0/0/0/0 | 216.4 → 214.2 |

Each arm returned 3,839 of 3,840 scheduled timings across both platforms. Chrome's `ba1` first pass lacks step 31 on main and step 62 on the patch. No other timings in the 240-step windows were missing.

## What still costs time

On Chrome, 19 of 32 first-pass releases exceeded the build budget after the patch. All 10 remaining repeat-pass misses were releases. The patch leaves the release rebuild count unchanged. Differences in release timing cannot confidently be attributed to the header change.

The largest first-pass raster stalls recur at zero-based steps 30 and 61 on both versions in all four Chrome pairs. Those steps come immediately after the first release and two frames after the second. Their raster work ranged from 21.879 to 35.554 ms. They did not recur on repeat. A p99 value can hide these few large stalls. Investigate first-use drawing around the opening moves before attributing the cost to a renderer.

On Windows, the single patched first-pass miss was an 8.523 ms build on the step after a release. This step also starts the next drag and delivers a new reading. A release-only measurement misses that work.

In the table below, drag updates exclude pointer down. They are the 40 in-motion reading changes per pass. The next step is measured after each of the first seven drops, overlapping the following drag. These are subsets of the table above. On the 28- and 32-step subsets, nearest-rank p99 is the observed maximum.

| Surface | Input | Frames per arm | Build | Raster | Misses |
|---|---|---:|---|---|---|
| Chrome Wasm first | drag update | 160 | 3.205/4.666/5.855 → 2.905/4.345/5.235 | 1.631/2.025/2.371 → 1.541/1.965/2.340 | 0/0/0/0 → 0/0/0/0 |
| Chrome Wasm first | release | 32 | 9.856/15.305/18.946 → 8.569/13.140/16.116 | 1.985/4.026/6.625 → 1.915/5.140/5.654 | 26/0/26/1 → 19/0/19/0 |
| Chrome Wasm first | next step | 28 | 3.320/5.444/6.099 → 3.161/4.181/5.354 | 1.605/25.875/29.804 → 1.545/23.360/29.341 | 0/4/4/4 → 0/4/4/4 |
| Chrome Wasm repeat | drag update | 160 | 2.446/3.756/4.304 → 2.394/3.131/4.194 | 1.285/1.634/2.095 → 1.300/1.571/2.170 | 0/0/0/0 → 0/0/0/0 |
| Chrome Wasm repeat | release | 32 | 7.935/10.175/12.024 → 7.536/9.341/11.914 | 1.380/1.711/1.801 → 1.321/1.625/1.855 | 14/0/14/0 → 10/0/10/0 |
| Chrome Wasm repeat | next step | 28 | 2.480/3.775/4.700 → 2.570/3.190/3.571 | 1.396/1.750/1.940 → 1.320/1.985/2.311 | 0/0/0/0 → 0/0/0/0 |
| Windows first | drag update | 160 | 0.539/0.752/2.850 → 0.485/0.670/2.226 | 1.934/2.276/3.840 → 1.814/2.188/2.848 | 0/0/0/0 → 0/0/0/0 |
| Windows first | release | 32 | 2.567/3.387/4.351 → 2.158/2.812/3.006 | 2.059/2.781/3.163 → 1.924/2.412/3.131 | 0/0/0/0 → 0/0/0/0 |
| Windows first | next step | 28 | 4.275/5.780/6.207 → 4.139/6.117/8.523 | 2.046/2.536/3.203 → 2.020/2.752/3.450 | 0/0/0/0 → 1/0/1/0 |
| Windows repeat | drag update | 160 | 0.481/0.660/2.401 → 0.463/0.596/2.606 | 1.856/2.468/3.117 → 1.784/2.025/2.423 | 0/0/0/0 → 0/0/0/0 |
| Windows repeat | release | 32 | 2.265/2.919/3.019 → 2.091/2.692/3.636 | 1.947/2.480/2.927 → 1.828/2.262/2.962 | 0/0/0/0 → 0/0/0/0 |
| Windows repeat | next step | 28 | 4.144/5.890/6.770 → 3.949/5.215/5.394 | 1.906/2.794/2.986 → 1.822/2.465/2.613 | 0/0/0/0 → 0/0/0/0 |

## Reading the numbers

The comparison uses the first two complete, load-checked pairs per order on each platform. Within a platform, both launches in a pair must pass. A background job on Windows cannot change the validity of an already finished Chrome pair. Tags beginning with `ab` ran main first, `ba` ran the patch first. The evidence folder contains the selected tags in `driver/pairs.json`, each individual run and an `excluded` folder. An incomplete Windows replay logged e2e4 before the first timed step and only delivered 43 of 48 updates. Its cause is unknown. That replay is excluded along with the load-rejected attempts.

All times are milliseconds from Flutter FrameTiming, with p50 / p90 / p99 by nearest rank over returned rows. Jank counts are stage-budget misses. The first pair of counts is build / raster over 8.33 ms. The second pair counts either stage over 8.33 / 16.67 ms. Stages can overlap. No sums are used to infer presentation. RSS is the median end sample in MiB. Chrome uses the largest renderer working set in that browser process tree, Windows uses the app process. These snapshots are too coarse to infer an allocation or leak improvement.

These measurements cannot certify 120 Hz display, physical input latency, live engine contention, an actual broadcast, macOS, other GPUs or mobile. Other card lists have supplementary debug and visual checks only in this phase. There is no measured 10× frame-time improvement.

## Verification

- Both new regression cases failed on unchanged main with nine header-icon builds over three depth updates, then passed with zero. The tests require every new depth to appear. They also change the picture-in-picture selection and callback when changing position, then exercise the replacement callback. The split case uses a stub Toby view and an 800 px panel. In an earlier 550 px split probe both versions hid depth by design when it did not fit.
- Windows VM passed 51 focused tests across 10 files. Chrome Wasm passed all 13 panel tests through a test-root wrapper. These overlap the VM set. An initial combined Wasm invocation failed in setup and teardown because the existing desktop board suite requires `Directory.systemTemp` and native SQLite. Its board behavior was exercised separately in the profile replays.
- The separate VM replay check passed alongside the earlier single-layout panel suite. All 25 scene, cancellation and golden checks passed, including 11 reference images. The full board replay validated all eight positions and 48 emissions per pass. In separate held runs, Windows and Chrome agreed on the moves, notation positions, three SAN lines, gauge values and arrows.
- The 17 paired Chrome images at each of two capture delays had identical engine-header pixels. At 160 ms, 8 of 17 full images matched exactly. At 580 ms, 12 of 17 matched exactly. The remaining five differed by 49–50 pixels each within the evaluation gauge. The earlier captures also showed ongoing clock and board transitions. No application golden was refreshed. Full-frame parity remains unproven.
- The separate `toby_board_pane_test.dart` suite passed 4 and failed 19 on both revisions, with matching failing descriptions including a position-games table overflow. The failures leave a gap in full Toby integration coverage. No test skips were added.
- `flutter analyze --no-pub` exited 1 on both trees with 39 warnings and 881 informational findings, no errors. The diagnostics match after normalizing checkout paths and source coordinates. No usable `dartr` was on PATH. Git whitespace and application checks passed.

## For You remains separate

An instrumented Chrome probe counted WebGL program links in the first 300 ms of synthetic scrolling. Against nine on the ordinary community fallback, the clipping sweep found only one option with fewer links, an offscreen anti-aliased layer with six. It changed 8,854 / 10,503 / 10,568 / 9,749 pixels at offsets 0 / 60 / 84 / 120 on a 1280 × 800 surface. The unmodified control matched the four references. The candidate is excluded. This also leaves the earlier mixed wheel result and edge differences unresolved.

A separate fixture that actually selects provider artwork showed nine links for the community fallback, five for a US flag and five for a packaged WebP illustration. Source type also changes between the community and provider fixtures. These are single diagnostic counts, sensitive to the observation window. They cannot show how much time a user would save. The first sweep's old flag and image modes bypassed the provider and were excluded. Any further banner work needs a pixel-identical candidate tested on all three art paths with fresh wheel, fresh trackpad and mixed input.

## Next work in priority order

1. Profile the notation controls on release. The navigation bar accounts for 3,008 of 7,143 debug builds on those steps. Measure the release and its successor independently. Verify enabled states, callbacks, shortcut labels, unseen-live indicators and menu overflow as the active move changes. Check time and rebuild counts separately.
2. Investigate the first few Chrome drag and display frames. Trace shader work and asynchronous SAN formatting against first-use misses, including a separate active-search run. Retest the real foreground pane under live three-line load before making a smoothness claim.
3. Continue For You banner work separately only with pixel-equivalent output and fresh and mixed wheel input. Keep the previous cache and clipping experiments out of the board patch.

A renderer change might reduce cold shader stalls, with a high cost in engine maintenance and backend validation. It needs a trace tying a repeatable stall to the renderer and a working prototype with unchanged images. Altering engine update frequency could reduce build pressure but risks stale lines and changes analysis behavior. Require a matched active-search replay, update-age and search-throughput checks first. There is no basis for changing either here. The reusable idea for mobile is to test whether controls rebuild on analysis ticks before porting anything. No mobile code was inspected or changed.

## Reproduction and evidence

The companion board kit includes a README. From an unused copy of the kit on Windows, set `$env:CE120_ARMS` to its directory, set `$env:CHESSEVER_DEV_ISOLATED='1'`, and run `.\reproduce.ps1 -Repo $Repo` with a local desktop Git repository. Run the held checks from the README first. From `driver` run `python -u pairs.py 2`, then `python board_report.py`, then `python -u series.py trace`. Keep all other heavy jobs idle.

The kit contains `panel-review.patch` (app and tests), `panel-only.patch` (profile builds), the diagnostic entry point, runner scripts and reproduction instructions. The app does not import the kit. For offline verification, extract the evidence and kit together, change to `board-kit/driver` and run `python board_report.py`, `python verify_images.py` and `python verify_images.py verify2`.

- The evidence archive has `board-kit/board-results.md` for per-run p50/p90/p99, missing step indices, load, per-stage counts, RSS and the frame groups. The raw `.log`, `.csv` and `.run` records and comparison PNGs are under `board-kit/driver`. The two VM count logs are `owners.log` and `pane-controls.log`.
- The diagnostic traces live in the separate traces archive under `board-kit/driver`. Use `web-mainPane-traceBoard.json` and `web-controls-traceBoard.json` for Chrome, `native-mainPane-tracetimeline-getVMTimeline.json` and `native-controls-tracetimeline-getVMTimeline.json` for Windows. The VM traces sample the early timeline. Trace captures were excluded from all timing statistics.

## Baseline and protocol

**Question.** When engine output changes during a drag, what else does the desktop board rebuild? This phase uses the same desktop Flutter code for Windows and the Chrome Wasm target. It excludes Home → Event navigation. The previous For You clip and image-cache experiments are excluded from both arms.

## Control and replay

The control is the checked-out main revision `6526d8f7` (23.6.0+793). The only production difference in the candidate is `lib/desktop/widgets/engine_panel.dart`. No search code, image cache, painter, navigation or remote data changed.

The foreground BoardPane displays an offline 33-ply PGN with clocks and notation. The scene is 1100 × 680 logical pixels with a 512 × 512 board at DPR 1. It uses the app’s normal pointer handling, board annotations, engine panel, asynchronous SAN formatter, evaluation gauge, PV arrows, notation ladder and navigation controls. Sound, the opening explorer and Toby are off. A FEN-specific provider replays a three-line Stockfish 19 recording. It does not run a live search or include network activity.

Each pass starts at the initial position and plays e4 e5 Nf3 d6 d4 Bg4 dxe5 Bxf3. Each move has a pointer down, 28 motion steps and a release. Six readings at depths 8–13 arrive every five steps, including the pointer down. Every pass checks the mainline, notation pointer, played move and FEN after each drop. The 240 scheduled frames are split as follows.

| Frame group | Steps | Debug builds on main | What happens |
|---|---:|---:|---|
| Engine updates | 48 | 5,740 | Includes eight pointer downs. May include deferred work from a preceding drop. |
| Other pointer motion | 184 | 2,756 | No new reading on this step. |
| Release | 8 | 7,143 | Includes move application, the change of position and navigation state. |
| All | 240 | 15,639 | 65.16 builds per scheduled step. |

The owner counter assigns each rebuilt element to the nearest named ancestor. On engine updates it attributed 1,982 builds to EnginePanel and 1,296 to the quick toggle. The 96 header-icon button builds came from two controls on each of 48 updates. This pane has no picture-in-picture button. On release, 3,008 builds were under the notation navigation bar (`_SegmentBar`). These debug counts identify where to investigate. They do not measure time spent, dropped frames or presentation rate.

## Timing protocol

Windows Flutter 3.51.0-0.1.pre used Impeller OpenGLES and a 1424 × 861 client. Chrome 159.0.8154.59 used a 1424 × 749 client, cross-origin isolation, local Skwasm and an accelerated NVIDIA GeForce RTX 4060 via ANGLE D3D11. Both were on the same 60 Hz Windows workstation with an AMD Ryzen 5 5600X. The board and replay geometry matched across all runs. Use each platform’s own control for timing comparisons.

A fresh process first mounts the scene, then repeats it in that process. The first pass starts dragging after the board has mounted and the first reading has been primed. Launch time is excluded. The repeat is a fresh scene in the same process. Verification runs with extra pauses check the three SAN lines, gauge and first-move arrows separately. Timed passes allow asynchronous work to proceed normally. They have no screenshot captures, trace switches, widget counters or graphics probes.

Each process was launched individually. Only completed, load-checked pairs are reported. The runner logs CPU once a second and rejects observed compiler activity, excessive other Python work or high system load. Several early Chrome attempts were excluded due to competing Python workloads. Small CPU bursts between polls cannot be ruled out. Missing Flutter timings are omitted without filling them in. An extra frame after the final release is kept in the raw records outside the 240-step distribution.

The separate board kit contains the matching `test/perf` fixture, `reproduce.ps1`, driver scripts and full commands. Reproduce on a clean export of the control. Apply only `panel-only.patch` to the second arm. The review patch also contains the two tests.

## Individual launch pairs

All rows are main → patch, including when the patch ran first. The separate evidence report retains missing indices, end RSS and CPU.

| Surface | Tag | Timed | Build | Raster | Misses |
|---|---|---|---|---|---|
| Chrome Wasm first | ab1r2 | 240 → 240 | 1.610/5.805/11.855 → 1.670/5.710/11.269 | 1.696/2.105/9.665 → 1.645/2.151/8.426 | 9/3/12/2 → 7/3/10/2 |
| Chrome Wasm repeat | ab1r2 | 240 → 240 | 0.995/3.780/7.935 → 1.390/4.595/8.386 | 1.150/1.440/1.680 → 1.364/1.661/2.311 | 1/0/1/0 → 3/0/3/0 |
| Chrome Wasm first | ba1 | 239 → 239 | 1.730/5.775/12.045 → 1.580/5.804/12.580 | 1.666/2.220/7.571 → 1.540/2.041/8.535 | 9/2/11/2 → 9/3/12/2 |
| Chrome Wasm repeat | ba1 | 240 → 240 | 1.351/3.985/10.274 → 1.196/3.890/9.341 | 1.319/1.630/1.940 → 1.250/1.466/1.735 | 7/0/7/0 → 4/0/4/0 |
| Chrome Wasm first | ab1r4 | 240 → 240 | 1.976/6.105/11.520 → 1.431/5.360/11.554 | 1.729/2.175/8.659 → 1.610/2.110/8.681 | 11/3/14/2 → 7/3/10/2 |
| Chrome Wasm repeat | ab1r4 | 240 → 240 | 1.520/4.530/9.480 → 1.140/3.934/8.595 | 1.450/1.711/1.980 → 1.300/1.670/2.170 | 6/0/6/0 → 3/0/3/0 |
| Chrome Wasm first | ba2r1 | 240 → 240 | 1.200/4.515/12.994 → 1.300/4.765/10.390 | 1.125/1.610/6.800 → 1.225/1.730/6.630 | 8/2/10/3 → 6/2/8/2 |
| Chrome Wasm repeat | ba2r1 | 240 → 240 | 1.000/3.700/6.565 → 1.060/3.634/6.769 | 0.860/1.119/1.539 → 0.904/1.161/1.580 | 0/0/0/0 → 0/0/0/0 |
| Windows first | ab1r4 | 240 → 240 | 0.645/2.357/5.569 → 0.546/1.842/5.557 | 2.126/3.073/3.835 → 1.776/2.253/2.782 | 0/0/0/0 → 0/0/0/0 |
| Windows repeat | ab1r4 | 240 → 240 | 0.566/2.230/5.343 → 0.676/2.179/4.871 | 2.015/2.719/3.193 → 1.911/2.391/2.962 | 0/0/0/0 → 0/0/0/0 |
| Windows first | ba1r2 | 240 → 240 | 0.624/2.209/4.209 → 0.614/2.151/5.731 | 1.985/2.506/2.942 → 1.904/2.583/3.428 | 0/0/0/0 → 1/0/1/0 |
| Windows repeat | ba1r2 | 240 → 240 | 0.638/2.266/4.428 → 0.491/1.908/3.949 | 1.993/2.549/3.098 → 1.772/1.913/2.199 | 0/0/0/0 → 0/0/0/0 |
| Windows first | ab2r2 | 240 → 240 | 0.710/2.460/4.447 → 0.489/2.065/4.107 | 2.035/2.259/2.433 → 1.827/2.035/2.387 | 0/0/0/0 → 0/0/0/0 |
| Windows repeat | ab2r2 | 240 → 240 | 0.526/2.145/3.960 → 0.492/1.958/3.838 | 1.795/1.986/2.172 → 1.819/1.988/2.315 | 0/0/0/0 → 0/0/0/0 |
| Windows first | ba2 | 240 → 240 | 0.489/2.209/4.230 → 0.619/2.108/4.224 | 1.814/2.018/2.270 → 1.795/2.181/2.568 | 0/0/0/0 → 0/0/0/0 |
| Windows repeat | ba2 | 240 → 240 | 0.535/2.209/4.161 → 0.488/2.041/4.078 | 1.783/1.953/2.266 → 1.759/1.910/2.134 | 0/0/0/0 → 0/0/0/0 |
