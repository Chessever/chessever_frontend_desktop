# Phase 4 · Board move controls · 12 December 2026

> Historical Board experiment. The [final study](../../results-2026-12-12.md) records the current recommendation. Archive names refer to local captures.

## Original experiment

**Reuse unchanged move controls when a piece lands.** A new position can supply fresh callbacks to all of the navigation buttons, even though only a few controls have changed visually. Each button now keeps its last tooltip, focus, semantics and gesture widgets when the visual inputs, hover and focus state match. Pointer and keyboard activation read the current enabled flag and callback. This keeps one subtree per mounted button. If a new visual field is added, include it in the comparison.

This is the follow-up to the engine-header experiment in the desktop/web frontend. The two diffs are independent. For these measurements the header change is present in both builds. The control uses `6526d8f7` (23.6.0+793) plus that header change. The candidate adds only the move-control change. The later `23e519ee` update to main did not touch either affected Dart file. The benchmark runner and fixtures are outside the shipping app.

## Baseline and debug counters

| Foreground board replay | Steps | Before | After | Change |
|---|---:|---:|---:|---:|
| Piece release | 8 | 7,143 | 5,323 | −25.5% |
| Within those releases, descendants attributed to `_SegmentBar` | 8 | 3,008 | 1,188 | −60.5% |
| Analysis update, including pointer down | 48 | 2,792 | 2,792 | 0 |
| Other pointer motion | 184 | 2,756 | 2,756 | 0 |
| Full pass | 240 | 12,691 | 10,871 | −14.3% |
| Mean builds per step | | 52.88 | 45.30 | −7.58 |

The release count includes the toolbar subset. The 1,820 fewer element builds all occurred on release steps. The earlier main-only replay counted 15,639 builds, giving a combined reduction of 30.5% across both local changes. These debug counters measure work requested of Flutter, independently of profile frame times. They do not establish an FPS gain. The separate focused test observed 9 → 0 redundant tooltip builds on a callbacks-only update.

## Matched profile protocol

The local fixture opens a 33-ply game in the foreground BoardPane. Each pass performs eight legal mouse drags of 30 frames each while replaying 48 three-line engine updates. The position, last move and notation index must match at each release. The first pass follows setup and priming, then a second pass runs in the same process. It measures an already mounted board. It excludes app launch and network time.

- Windows profile with Impeller OpenGLES and local Chrome 159.0.8154.59 Wasm profile with hardware-accelerated Skwasm, cross-origin isolation and D3D11. Ryzen 5 5600X, RTX 4060, Flutter 3.51.0-0.1.pre.
- Both run at DPR 1 on the secondary screen, 1,440 × 900 outer window, 1,424 × 805 web or 1,424 × 861 Windows client, 1,100 × 680 fixture, 512 × 512 board. Chrome uses a fresh profile. Its client height differs from the earlier header report, so compare timing only within this experiment.
- Runs are serial. The driver waits for quiet CPU and build processes, tests both launch orders and discards competing work. The checks include window placement and activation. Diagnostic holds, screenshots, debug counters and traces are excluded from timings.
- Times are milliseconds, nearest-rank p50/p90/p99 across captured frames. The four counts per entry are build over 8.33 ms, raster over 8.33 ms, either over 8.33 ms and either over 16.67 ms. A frame over both stages contributes once to the either count. These counts are workload indicators. The display cannot certify 120 Hz presentation. RSS is the median of end-of-pass samples in MiB, using the native process or the largest Chrome renderer in the test profile. RSS is sensitive to collection timing.
- Release rows select steps 29, 59, …, 239. The seven in-script successors start the next drag and also receive analysis. The extra successor after the final move is kept separate. Subsets overlap. No interpolation is used for missing timings.

## Profile results

**Decision.** Review this patch for the reduction in redundant button work. The evidence for faster releases on the first pass is mixed. Chrome’s first-pass release median was lower in three of four pairs. Pooled across all 32 releases it rose from 9.799 to 9.945 ms, and the worst observed release rose from 17.164 to 20.199 ms. Release build misses fell from 26 to 22 of 32. On repeat, pooled release median fell from 9.425 to 8.105 ms. Every repeat miss was a release, with 23 → 16 out of 32 releases over budget. The number fell in two pairs and was unchanged in two. No missed build or raster budget occurred during the 160 in-motion analysis updates in either pass on either platform.

Chrome’s whole-pass build p99 was lower in two of four first-pass pairs and three of four repeat pairs. First-pass raster p99 rose from 8.320 to 9.191 ms, with only one pair improving. Neither Chrome pass meets the 8.33 ms build target consistently. Windows stayed below the threshold for both stages across all 3,840 frame records. Windows build p99 was lower in four of four first-pass and three of four repeat pairs. These are small samples, with no claim of a reliable change in memory or perceived smoothness.

Four launch pairs per platform ran in alternating order, two each way. First and repeat refer to passes inside each launch. The first Chrome control attempt was discarded for 46.4% mean CPU before comparing results. Retained runs used zero measured compiler CPU seconds, with mean load ranging from 12.7% to 26.9% on Chrome and 6.7% to 13.6% on Windows. The patched first Chrome pass in pair `ba2` did not report one FrameTiming at step 62. This leaves 7,679 of 7,680 requested timings across both platforms and both builds. All 256 releases were captured.

### Full replay, before → after

| Platform and pass | Steps | Timed | Build ms | Raster ms | Over budget | RSS MiB |
|---|---|---|---|---|---|---|
| Chrome Wasm first | All | 960 → 959 | 1.595/5.385/12.540 → 1.475/5.110/11.981 | 1.550/1.961/8.320 → 1.525/1.966/9.191 | 33/9/42/9 → 28/11/39/10 | 230.1 → 229.7 |
| Chrome Wasm repeat | All | 960 → 960 | 1.416/4.049/10.985 → 1.205/4.035/9.195 | 1.375/1.681/2.210 → 1.255/1.580/2.045 | 23/0/23/0 → 16/0/16/0 | 263.9 → 263.3 |
| Windows first | All | 960 → 960 | 0.575/2.104/4.184 → 0.572/2.093/3.969 | 1.918/2.264/2.750 → 1.928/2.163/2.661 | 0/0/0/0 → 0/0/0/0 | 204.2 → 204.5 |
| Windows repeat | All | 960 → 960 | 0.544/2.047/4.043 → 0.588/2.080/3.848 | 1.874/2.109/2.849 → 1.916/2.138/2.646 | 0/0/0/0 → 0/0/0/0 | 211.0 → 208.5 |

### Release and related steps

For the release and next-drag subsets the p99 is the largest observed sample. Full per-launch distributions and the final successor frame are in `frames-timing.md` in the evidence archive.

| Platform and pass | Steps | Timed | Build ms | Raster ms | Over budget | RSS MiB |
|---|---|---|---|---|---|---|
| Chrome Wasm first | Update during motion | 160 → 160 | 3.080/4.134/5.170 → 2.995/4.275/5.299 | 1.576/1.916/2.470 → 1.570/1.890/2.265 | 0/0/0/0 → 0/0/0/0 | – |
| Chrome Wasm first | Piece release | 32 → 32 | 9.799/13.475/17.164 → 9.945/13.110/20.199 | 1.930/2.165/5.194 → 1.976/2.570/6.450 | 26/0/26/1 → 22/0/22/2 | – |
| Chrome Wasm first | Other motion | 736 → 735 | 1.435/5.061/8.050 → 1.320/4.530/7.955 | 1.521/1.926/7.795 → 1.491/1.925/7.545 | 7/5/12/4 → 6/7/13/4 | – |
| Chrome Wasm first | Next drag begins | 28 → 28 | 3.175/4.160/5.140 → 2.886/3.870/5.365 | 1.600/21.284/24.644 → 1.634/21.910/26.026 | 0/4/4/4 → 0/4/4/4 | – |
| Chrome Wasm repeat | Update during motion | 160 → 160 | 2.599/3.500/4.945 → 2.395/3.105/4.330 | 1.416/1.631/2.075 → 1.305/1.616/2.225 | 0/0/0/0 → 0/0/0/0 | – |
| Chrome Wasm repeat | Piece release | 32 → 32 | 9.425/12.196/13.296 → 8.105/10.250/12.031 | 1.541/1.816/2.315 → 1.366/1.770/1.960 | 23/0/23/0 → 16/0/16/0 | – |
| Chrome Wasm repeat | Other motion | 736 → 736 | 1.265/3.605/6.165 → 1.085/3.785/5.661 | 1.355/1.694/2.210 → 1.226/1.571/2.005 | 0/0/0/0 → 0/0/0/0 | – |
| Chrome Wasm repeat | Next drag begins | 28 → 28 | 2.655/3.550/4.170 → 2.415/3.440/3.866 | 1.426/1.685/2.136 → 1.289/1.440/1.794 | 0/0/0/0 → 0/0/0/0 | – |
| Windows first | Update during motion | 160 → 160 | 0.502/0.695/2.157 → 0.515/0.632/2.496 | 1.899/2.144/2.582 → 1.906/2.052/2.534 | 0/0/0/0 → 0/0/0/0 | – |
| Windows first | Piece release | 32 → 32 | 2.210/2.797/3.711 → 2.138/2.689/2.854 | 2.061/2.671/3.589 → 2.038/2.308/2.725 | 0/0/0/0 → 0/0/0/0 | – |
| Windows first | Other motion | 736 → 736 | 0.584/1.719/2.721 → 0.579/1.673/2.717 | 1.913/2.210/2.695 → 1.924/2.134/2.570 | 0/0/0/0 → 0/0/0/0 | – |
| Windows first | Next drag begins | 28 → 28 | 4.057/4.609/5.296 → 3.750/5.334/5.518 | 2.391/2.611/2.750 → 2.366/2.810/2.872 | 0/0/0/0 → 0/0/0/0 | – |
| Windows repeat | Update during motion | 160 → 160 | 0.485/0.598/1.059 → 0.523/0.638/0.774 | 1.869/2.066/2.752 → 1.904/2.088/2.553 | 0/0/0/0 → 0/0/0/0 | – |
| Windows repeat | Piece release | 32 → 32 | 2.167/2.682/2.914 → 2.231/2.678/2.768 | 1.905/2.313/2.501 → 1.939/2.128/2.392 | 0/0/0/0 → 0/0/0/0 | – |
| Windows repeat | Other motion | 736 → 736 | 0.563/1.665/2.530 → 0.601/1.765/2.534 | 1.871/2.108/2.864 → 1.915/2.152/2.652 | 0/0/0/0 → 0/0/0/0 | – |
| Windows repeat | Next drag begins | 28 → 28 | 3.972/4.315/5.270 → 3.794/4.070/5.027 | 1.942/2.125/2.432 → 1.949/2.169/2.276 | 0/0/0/0 → 0/0/0/0 | – |

### First-use raster stalls

In all eight fresh Chrome processes, steps 30 and 61 exceeded 16.67 ms of raster work. Across controls these steps took 20.825–28.774 ms. Across the candidate they took 21.310–33.420 ms. Neither spike recurred in the repeat passes. The two steps fall just after the first and second releases. Neither is the release frame. Such rare stalls can be invisible in whole-pass p99.

### What the two slow frames were doing

A separate instrumented replay recorded linked WebGL programs and timed calls in the Skwasm worker. The shader fingerprints matched across the two builds. Both first passes linked six programs during the script. Neither repeat pass linked any. The following values are **diagnostic only**. They never enter the profile tables above.

| Zero-based step | Control raster ms | Control inside program queries ms | Candidate raster ms | Candidate inside program queries ms |
|---|---:|---:|---:|---:|
| 30 | 22.941 | 17.145 | 22.440 | 16.355 |
| 61 | 24.244 | 14.825 | 27.305 | 16.305 |

For each interval the script reconstructs the raster end from the Flutter vsync timestamp and total span, then subtracts the raster duration. It counts only WebGL `getProgramParameter` calls longer than 0.7 ms that fit entirely inside this interval on the document clock. The query followed a new `linkProgram` in each case. Step 30 contained one such query and step 61 contained three. The checks at these steps on repeat totaled zero above the recording threshold.

Separately, Chrome CPU traces put 19.071 and 18.371 ms of sampled program-query time in the two longest candidate worker messages, and 18.173 and 17.763 ms in the control. These two diagnostics point to synchronous first-use graphics waits in both builds. They do not identify the precise paint operation that triggered each shader, prove that all of the wait is compilation, or predict a saving of 16 ms. The trace-enabled passes returned 236 timings in each Chrome run and 239 in each Windows run. The native timeline covers the early part of the script.

## Verification and limits

- The new regression failed on the original controls with nine tooltip rebuilds. After the change the focused VM suite passed 46 tests. All six toolbar cases passed again after tightening the focus assertion. Seven headless Chrome Wasm checks passed. The checks cover keyboard focus, current callbacks on Enter and click, disabled navigation, playing state, the unseen-move indicator and width changes.
- One instrumented board replay and 25 scene, visual and cancellation checks passed, including 11 unchanged goldens. No skipped cases in these focused runs. The wider suite was not rerun for this small diff. The previous header report documents 19 pre-existing Toby failures on both sides.
- Held profile checks on Windows and Chrome matched all eight move positions and eight readings, including score, three SAN lines and arrows. All 17 Chrome toolbar crops matched exactly. Fifteen full frames matched exactly. The remaining two each differed by 50 pixels inside the animated eval gauge at x=203–227, y=365–383. No tolerance was applied. Windows was checked by markers, without a native screenshot comparison. An earlier Chrome check with missing assets and zero frames under high load was discarded. A preliminary Windows check briefly took focus on the second screen. The disposable runner was corrected to launch without activation before measurement.
- `flutter analyze --no-pub` exited 1 on both sides. Each reported the same 39 warnings and 881 informational diagnostics, zero errors and zero new findings. No usable Windows `dartr` was available. No commit, version change, push or deployment.
- This replay uses recorded analysis and no live search, broadcast, backend, sound, opening explorer or Toby. It does not evaluate playing strength, live-engine contention, card scrolling, Home navigation, mobile, macOS, Linux, production or physical 120 Hz presentation. There is no 10× speed claim.

## Next work in impact order

1. **Chrome first-use painting.** Isolate the drawing operation behind the repeated shader fingerprints at steps 30 and 61 with separate fixture-only toggles for highlights, arrows, gauge and notation effects. An app-level experiment could prepare just the confirmed drawing operation when idle. A useful outcome would be fewer 20–33 ms spikes without moving the stall to board open or the first input. Reject any change that adds visible differences, extra input delay or a memory regression. A renderer-level asynchronous pipeline is higher cost, requires driver-level confirmation across GPUs and renderer support, and remains a proposal.
2. **Chrome release builds.** All 16 repeat misses on the candidate were on release. Of the remaining 5,323 debug builds on drops, 1,188 were attributed to the navigation bar, 936 to the board area and 832 to the resizable split view. Profile these separately with an active engine before changing layout or retaining more widget state. Validate move choice, keyboard routing, responsive resizing and live updates under a real three-line search. No engine scheduling change is justified by a recorded-input fixture.
3. **Game-card scrolling.** Keep the For You banner experiment separate until pixel-equivalence holds on fresh and mixed wheel input. Retain the existing atlas, piece cache, board repaint isolation and wheel behavior. Consider the callback and visual-state separation on mobile only if profiling shows the same rebuild pattern there. No mobile repository change is included.

## Reproduction

Use the companion `phase4-release-kit.zip` in a short, unused Windows path outside a Git checkout. The README covers the SDK, local caches, environment, isolated data and monitor geometry. Use the desktop repository as the source. The script exports two disposable builds. Do not apply the generated Windows benchmark runner to the app. For fresh measurements run the following from the extracted `release-kit` directory after setting `$Repo`.

```powershell
$env:CE120_ARMS = (Get-Location).Path
$env:CHESSEVER_DEV_ISOLATED = '1'
$env:PYTHONUTF8 = '1'
.\reproduce.ps1 -Repo $Repo
# Run the counter, golden and held diagnostic steps in README.md first.
Push-Location driver
python -u pairs.py 2
python board_report.py
python drops.py
python spikes.py
python -u series.py trace
Pop-Location
```

For offline verification, extract the kit and `phase4-release-evidence.zip` together into a **separate** fresh directory. From `release-kit/driver` run `python verify_images.py`, `python board_report.py`, `python drops.py` and `python spikes.py`. The per-launch report, CPU logs, missing indices, screenshots and raw frame IDs can be inspected without opening any windows. The kit includes `rail-final.patch` for code and tests, separate app-only and test-only patches, the fixed header patch and the exact fixture. The local review patch adds this report.

The separate `phase4-release-traces.zip` includes `release-kit/trace-waits.log` and `release-kit/gl-summary2.log`. Run `python trace_waits.py` and `python gl_summary.py` in the combined `release-kit/driver` directory to recompute them. Under that directory the traces are as follows.

| Capture | Control | Candidate |
|---|---|---|
| Chrome performance | `web-controls-traceBoard.json` | `web-release-traceBoard.json` |
| Windows VM timeline | `native-controls-tracetimeline-getVMTimeline.json` | `native-release-tracetimeline-getVMTimeline.json` |
| WebGL diagnostic | `web-controls-probeGL.gl.json` | `web-release-probeGL.gl.json` |

## Individual pairs

The tag prefix `ab` means control first and `ba` means candidate first. All rows read control → candidate, including the reversed orders. `ab1r1` is the replacement for the discarded Chrome launch.

| Platform | Order | Pass | Timed | Build ms | Raster ms | Over budget | End MiB | Missing steps |
|---|---|---|---|---|---|---|---|---|
| Chrome | ab1r1 | first | 240 → 240 | 1.780/5.685/13.475 → 1.565/5.180/12.435 | 1.680/2.044/7.961 → 1.591/1.940/9.095 | 10/2/12/2 → 7/3/10/2 | 228.8 → 231.5 | none → none |
| Chrome | ab1r1 | repeat | 240 → 240 | 1.750/4.660/9.480 → 1.309/4.035/9.685 | 1.505/1.834/2.305 → 1.345/1.716/2.085 | 6/0/6/0 → 6/0/6/0 | 262.1 → 265.7 | none → none |
| Chrome | ba1 | first | 240 → 240 | 1.260/5.099/8.534 → 1.260/5.095/8.681 | 1.366/1.780/8.320 → 1.419/1.765/7.545 | 5/2/7/2 → 4/2/6/2 | 228.8 → 229.2 | none → none |
| Chrome | ba1 | repeat | 240 → 240 | 1.086/3.494/11.000 → 1.130/3.811/10.180 | 1.180/1.441/1.705 → 1.214/1.515/1.895 | 6/0/6/0 → 6/0/6/0 | 261.2 → 261.1 | none → none |
| Chrome | ab2 | first | 240 → 240 | 1.464/5.011/12.640 → 1.265/4.651/11.589 | 1.476/1.929/7.795 → 1.360/1.814/9.411 | 9/2/11/3 → 8/3/11/2 | 232.6 → 228.9 | none → none |
| Chrome | ab2 | repeat | 240 → 240 | 1.541/4.289/11.690 → 1.201/3.910/7.700 | 1.435/1.724/2.405 → 1.254/1.571/1.965 | 5/0/5/0 → 2/0/2/0 | 266.4 → 262.8 | none → none |
| Chrome | ba2 | first | 240 → 239 | 1.660/5.454/12.870 → 1.720/5.315/14.394 | 1.591/1.941/8.350 → 1.666/2.185/9.191 | 9/3/12/2 → 9/3/12/4 | 231.3 → 230.2 | none → 62 |
| Chrome | ba2 | repeat | 240 → 240 | 1.311/3.875/10.994 → 1.200/4.330/8.105 | 1.379/1.625/2.165 → 1.226/1.500/1.915 | 6/0/6/0 → 2/0/2/0 | 265.7 → 263.8 | none → none |
| Windows | ab1 | first | 240 → 240 | 0.493/2.037/3.996 → 0.539/2.034/3.900 | 1.881/2.102/2.449 → 1.915/2.159/2.661 | 0/0/0/0 → 0/0/0/0 | 205.8 → 204.8 | none → none |
| Windows | ab1 | repeat | 240 → 240 | 0.573/1.970/4.043 → 0.562/2.053/3.716 | 1.880/2.118/2.751 → 1.904/2.088/2.646 | 0/0/0/0 → 0/0/0/0 | 211.5 → 209.2 | none → none |
| Windows | ba1 | first | 240 → 240 | 0.524/2.051/4.142 → 0.536/2.138/3.948 | 1.874/2.080/2.578 → 1.894/2.097/2.595 | 0/0/0/0 → 0/0/0/0 | 204.6 → 206.0 | none → none |
| Windows | ba1 | repeat | 240 → 240 | 0.543/2.004/4.194 → 0.533/2.025/3.782 | 1.862/2.089/2.574 → 1.878/2.111/2.590 | 0/0/0/0 → 0/0/0/0 | 210.5 → 208.0 | none → none |
| Windows | ab2 | first | 240 → 240 | 0.646/2.107/4.276 → 0.542/2.057/3.736 | 1.967/2.368/2.911 → 1.916/2.130/2.605 | 0/0/0/0 → 0/0/0/0 | 203.2 → 204.2 | none → none |
| Windows | ab2 | repeat | 240 → 240 | 0.515/2.032/3.951 → 0.560/2.078/3.815 | 1.873/2.046/2.497 → 1.900/2.113/2.612 | 0/0/0/0 → 0/0/0/0 | 212.0 → 209.0 | none → none |
| Windows | ba2 | first | 240 → 240 | 0.621/2.177/4.561 → 0.627/2.148/4.478 | 1.995/2.391/2.944 → 1.993/2.228/2.827 | 0/0/0/0 → 0/0/0/0 | 203.9 → 202.8 | none → none |
| Windows | ba2 | repeat | 240 → 240 | 0.544/2.113/3.991 → 0.652/2.181/3.998 | 1.874/2.255/3.483 → 1.981/2.182/2.651 | 0/0/0/0 → 0/0/0/0 | 209.9 → 207.1 | none → none |
