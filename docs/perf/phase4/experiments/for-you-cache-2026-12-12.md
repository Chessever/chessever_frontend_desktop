# For You snapshot subscriptions · 12 December 2026

> Historical For You experiment. The [final study](../../results-2026-12-12.md) records the current recommendation. Archive names refer to local captures.

## Experiment · Watch the For You fallback only when a row needs it

**Hold for local review.** The patch reliably reduces selector work. The evidence does not establish faster scrolling. First-scroll work p99 increased in three of four Windows pairs. Both Chrome orders still exceed the 8.33 ms target on first trackpad use, and the number of over-budget work samples rose by one in each order. Keep the artwork experiment separate and out of the app.

Over 240 steps, both the trackpad and wheel scripts went from 654 to 328 synchronous cache reads, 326 fewer (49.8%). Total widget builds and live-card builds were unchanged. These counters are from the VM widget harness. The profile builds use normal maps and no counting wrapper.

### What changed

- In `_ForYouEventSection.build`, defer the direct cache watch with a local `late final`. Both active and inactive rows already reach the event selector through `forYouEventSnapshotProvider`. The fallback still starts watching during build if loading or error actually needs it. Read-only presentation continues to bypass the cache.
- Three tests exercise the regular provider path, the loading fallback and the error fallback. They assert one lookup for an unrelated publication and updated visible game order when the selected entry changes. No persistent memoization, change to scrolling, ordering, drawing, navigation or engine code.
- Desktop main `6526d8f7` (23.6.0+793) is A. B uses the same source with this isolated change. Only the pane and its test are in the standalone patch.  The [earlier baseline](for-you-artwork-baseline-2026-12-12.md) and [artwork results](for-you-artwork-2026-12-12.md) cover a different fixture and should be read separately.

## Controlled workload

For You uses 40 local events with five games per event, fixed preview data and a silent game stream. The original benchmark overrode the row providers. This comparison runs those selectors, including the auto-refresh path. At steps 0, 5, …, 235 the fixture publishes a fresh snapshot map. It alternately removes and restores event 39, outside the visible range. All visible snapshots retain their identity. This stresses fan-out while scrolling. It does not estimate production update frequency or reproduce network traffic.

The debug counter wraps only the 48 synchronous publications. It excludes setup and later lookups during building. VM build totals use the same fixed 240 steps, or 13.39 and 13.40 builds per step for trackpad and wheel respectively. The Event Grid control reports 1,665 builds, 24 of them live cards, on both revisions.

| Script | Updates | Synchronous map lookups | Widget builds | Live card builds |
|---|---:|---:|---:|---:|
| For You | 48 | 654 → 328 | 3,214 → 3,214 | 27 → 27 |
| For You wheel | 48 | 654 → 328 | 3,215 → 3,215 | 27 → 27 |

## Profile timing results

Flutter 3.51.0-0.1.pre, engine e98d27d956, Windows x64 at 60 Hz, GeForce RTX 4060. The native development host was 1424 × 861. Visible Chrome 159.0.8154.59 used hardware ANGLE D3D11, isolated Skwasm and a local loopback server at 1424 × 749. The content area was 1100 × 680 at DPR 1 on both. Each fresh process ran Event Grid (400 games, no publications), For You, a remount of For You, then wheel. Chrome used fresh synthetic profiles. Each scene settled for 1.1 s. A script sent 240 × 12 px trackpad deltas or 24 × 120 px wheel inputs ten steps apart via Flutter. Every scene reached 2,880 px. Wheel animation can produce different intermediate offsets. Trackpad offsets matched at every step.

Each arrow reads control → candidate even when B ran first. Timed shows matched Flutter frame IDs out of 240 for each arm. Missing callbacks were excluded. They cannot establish display drops. Build and raster are separate nearest-rank p50/p90/p99 in ms. Stage counts give build over 8.33 / raster over 8.33 / either over 8.33 / either over 16.67 ms. Work sums build and raster on the same frame ID before ranking or counting. Thresholds use the exact 120 and 60 Hz periods. Stages can overlap between frames. End MiB is process RSS on Windows and the largest sampled Chrome renderer RSS at scene end. Memory varied, with no consistent saving.

The timed launches were serial with profiling instrumentation off. They passed the idle and load checks and recorded zero competing build or test CPU seconds. The evidence archive includes timing rows, counters and CPU load records. The replay kit includes the diagnostic commands. No timings from traces, image capture or widget tests enter this table.

### Interpretation

| For You scenario | Chrome Wasm | Windows profile |
|---|---|---|
| First trackpad | Work p99 changed 14.270 → 17.266 ms and 15.025 → 13.684 ms. Both miss budget. | Three of four pairs were slower. Work over budget increased from 10 of 956 to 26 of 957 samples across the four runs. |
| Repeat trackpad | Both p99 values rose slightly and remained inside budget. | All four p99 values fell, to 7.080–8.162 ms. Work over budget fell from 10 to 4 samples. |
| Wheel after trackpad | Both candidate p99 values were under budget. Both still had individual spikes above 32 ms. | Three lower p99 values and one small increase. One candidate run missed budget. Work over budget fell from 15 to 5 samples. |

I repeated both Windows launch orders after seeing 7.768 → 11.991 ms on the first reverse pair. The additional control-first and candidate-first pairs also had higher first-scroll p99. The control itself varied across launches. The results justify holding the candidate, without attributing this raster variation to a specific provider operation. A repeat scroll in the same process cannot substitute for first-use evidence.

### Chrome Wasm, control first

| Script | Timed | Build p50/90/99 | Raster p50/90/99 | Stage counts | Work p99 | Work >8.33 | End MiB |
|---|---:|---|---|---|---:|---:|---:|
| Event Grid | 240 → 240 | 0.665/1.105/5.715 → 0.660/1.194/5.440 | 1.705/2.590/3.490 → 1.725/2.650/4.325 | 0/1/1/1 → 0/1/1/1 | 9.310 → 8.060 | 4 → 2 | 188.6 → 193.5 |
| For You | 239 → 239 | 0.685/1.130/6.570 → 0.685/1.110/6.635 | 2.310/2.815/6.955 → 2.320/2.769/6.675 | 1/2/3/2 → 1/2/3/2 | 14.270 → 17.266 | 7 → 8 | 243.9 → 236.5 |
| For You repeat | 240 → 240 | 0.635/0.970/4.940 → 0.590/0.915/5.250 | 2.160/2.680/3.325 → 2.074/2.475/2.890 | 0/0/0/0 → 0/0/0/0 | 7.396 → 7.534 | 1 → 0 | 241.9 → 249.5 |
| For You wheel | 240 → 239 | 0.550/1.065/4.885 → 0.565/0.945/4.900 | 2.421/2.965/4.445 → 2.425/2.946/4.300 | 1/2/3/2 → 0/1/1/1 | 18.675 → 7.765 | 3 → 1 | 250.7 → 274.9 |

`web-cacheA-loadab1.log` → `web-cacheB-loadab1.log`. Mean CPU 18.6% → 18.9%, peak 49.6% → 56.2%.

### Chrome Wasm, candidate first

| Script | Timed | Build p50/90/99 | Raster p50/90/99 | Stage counts | Work p99 | Work >8.33 | End MiB |
|---|---:|---|---|---|---:|---:|---:|
| Event Grid | 240 → 240 | 0.550/1.119/5.515 → 0.681/1.121/6.905 | 1.546/2.640/4.021 → 1.720/2.750/3.960 | 0/1/1/1 → 0/1/1/1 | 8.515 → 9.027 | 3 → 4 | 190.8 → 191.8 |
| For You | 239 → 239 | 0.600/1.131/6.430 → 0.604/1.020/6.415 | 2.155/3.095/7.769 → 2.159/2.605/7.005 | 1/2/3/2 → 1/2/3/2 | 15.025 → 13.684 | 6 → 7 | 244.2 → 244.5 |
| For You repeat | 240 → 240 | 0.476/0.821/4.634 → 0.505/0.865/5.035 | 1.931/2.234/2.931 → 1.954/2.350/2.945 | 0/0/0/0 → 0/0/0/0 | 6.755 → 7.149 | 0 → 0 | 240.0 → 240.9 |
| For You wheel | 239 → 240 | 0.420/0.905/4.785 → 0.464/0.949/4.750 | 2.160/2.595/3.550 → 2.189/2.575/3.286 | 1/1/2/1 → 1/1/2/2 | 7.241 → 7.679 | 2 → 2 | 250.2 → 254.1 |

`web-cacheA-loadba1.log` → `web-cacheB-loadba1.log`. Mean CPU 12.5% → 14.7%, peak 48.6% → 50.6%.

### Windows profile, control first

| Script | Timed | Build p50/90/99 | Raster p50/90/99 | Stage counts | Work p99 | Work >8.33 | End MiB |
|---|---:|---|---|---|---:|---:|---:|
| Event Grid | 239 → 239 | 0.172/0.305/2.436 → 0.169/0.269/2.272 | 2.405/2.668/3.167 → 2.362/2.564/2.864 | 0/0/0/0 → 0/0/0/0 | 4.901 → 4.792 | 0 → 0 | 182.3 → 183.8 |
| For You | 239 → 239 | 0.220/0.516/3.335 → 0.248/0.566/3.441 | 4.451/5.818/6.655 → 4.433/6.059/7.363 | 0/1/1/0 → 0/1/1/0 | 8.262 → 7.850 | 1 → 1 | 209.0 → 209.6 |
| For You repeat | 239 → 239 | 0.236/0.477/3.068 → 0.253/0.503/2.856 | 4.421/5.799/7.366 → 4.338/5.604/6.138 | 0/0/0/0 → 0/0/0/0 | 7.918 → 7.080 | 1 → 0 | 217.1 → 213.3 |
| For You wheel | 239 → 239 | 0.182/0.456/2.806 → 0.160/0.378/2.483 | 4.560/5.862/7.741 → 4.313/5.203/6.470 | 0/0/0/0 → 0/0/0/0 | 8.048 → 7.262 | 1 → 0 | 226.6 → 224.4 |

`native-cacheA-loadab1.log` → `native-cacheB-loadab1.log`. Mean CPU 10.1% → 9.3%, peak 25.0% → 24.4%.

### Windows profile, candidate first

| Script | Timed | Build p50/90/99 | Raster p50/90/99 | Stage counts | Work p99 | Work >8.33 | End MiB |
|---|---:|---|---|---|---:|---:|---:|
| Event Grid | 239 → 239 | 0.196/0.281/2.411 → 0.175/0.287/2.371 | 2.394/2.611/2.952 → 2.386/2.615/2.977 | 0/0/0/0 → 0/0/0/0 | 4.839 → 4.790 | 0 → 0 | 182.8 → 182.5 |
| For You | 239 → 239 | 0.231/0.424/2.999 → 0.308/0.551/3.694 | 4.825/6.023/6.476 → 5.118/6.652/9.554 | 0/0/0/0 → 0/5/5/0 | 7.768 → 11.991 | 0 → 13 | 208.3 → 214.9 |
| For You repeat | 239 → 239 | 0.300/0.546/2.983 → 0.244/0.441/3.041 | 5.005/6.604/7.544 → 4.744/5.962/6.971 | 0/1/1/0 → 0/0/0/0 | 8.250 → 7.668 | 2 → 1 | 216.9 → 221.7 |
| For You wheel | 239 → 239 | 0.223/0.449/3.012 → 0.190/0.408/2.839 | 4.965/6.500/8.260 → 4.855/5.948/6.782 | 0/2/2/0 → 0/1/1/0 | 9.207 → 8.685 | 6 → 3 | 223.1 → 228.9 |

`native-cacheA-loadba1.log` → `native-cacheB-loadba1.log`. Mean CPU 11.4% → 9.3%, peak 26.9% → 32.3%.

### Windows replication, control first

| Script | Timed | Build p50/90/99 | Raster p50/90/99 | Stage counts | Work p99 | Work >8.33 | End MiB |
|---|---:|---|---|---|---:|---:|---:|
| Event Grid | 239 → 239 | 0.197/0.289/2.518 → 0.183/0.348/2.323 | 2.386/2.625/2.840 → 2.394/2.646/3.089 | 0/0/0/0 → 0/0/0/0 | 5.084 → 4.713 | 0 → 0 | 182.6 → 182.5 |
| For You | 239 → 240 | 0.335/0.562/3.548 → 0.278/0.611/3.485 | 5.246/6.709/8.617 → 4.988/6.568/10.559 | 0/4/4/0 → 0/5/5/0 | 9.419 → 11.223 | 8 → 10 | 214.7 → 212.9 |
| For You repeat | 239 → 239 | 0.273/0.498/3.094 → 0.227/0.430/2.481 | 4.861/6.108/6.889 → 4.790/6.098/7.597 | 0/1/1/0 → 0/1/1/0 | 8.706 → 8.162 | 3 → 2 | 222.1 → 221.3 |
| For You wheel | 239 → 239 | 0.213/0.423/3.119 → 0.189/0.407/2.464 | 4.878/6.346/8.755 → 4.719/5.829/6.952 | 0/3/3/0 → 0/0/0/0 | 9.638 → 7.985 | 6 → 1 | 231.9 → 230.4 |

`native-cacheA-recheckab1.log` → `native-cacheB-recheckab1.log`. Mean CPU 12.4% → 10.0%, peak 30.1% → 28.8%.

### Windows replication, candidate first

| Script | Timed | Build p50/90/99 | Raster p50/90/99 | Stage counts | Work p99 | Work >8.33 | End MiB |
|---|---:|---|---|---|---:|---:|---:|
| Event Grid | 239 → 239 | 0.189/0.292/2.350 → 0.195/0.326/2.381 | 2.538/2.879/3.698 → 2.599/2.920/3.510 | 0/0/0/0 → 0/0/0/0 | 4.917 → 4.932 | 0 → 0 | 182.6 → 182.0 |
| For You | 239 → 239 | 0.207/0.405/2.854 → 0.235/0.402/2.996 | 4.702/6.005/7.270 → 4.880/6.061/7.691 | 0/1/1/0 → 0/1/1/0 | 7.983 → 8.155 | 1 → 2 | 214.2 → 212.7 |
| For You repeat | 239 → 239 | 0.258/0.458/2.915 → 0.232/0.431/2.365 | 4.832/6.376/7.389 → 4.742/5.857/6.491 | 0/2/2/0 → 0/0/0/0 | 9.098 → 7.557 | 4 → 1 | 221.0 → 223.2 |
| For You wheel | 239 → 239 | 0.189/0.415/3.049 → 0.185/0.378/2.490 | 4.767/5.785/7.272 → 4.736/5.945/7.201 | 0/0/0/0 → 0/1/1/0 | 7.949 → 7.992 | 2 → 1 | 232.7 → 230.8 |

`native-cacheA-recheckba1.log` → `native-cacheB-recheckba1.log`. Mean CPU 8.2% → 9.8%, peak 21.2% → 25.4%.

### Matched steps during publication

This additional breakdown uses the original pairs only. Build p50/p90 uses the steps with a publication that had callbacks on both sides. This includes all frame build work, so it cannot isolate selector cost. The raster maximum in steps 0–21 and work p99 in steps 22–239 each use all shared step indices in their window. A peak on a step missing from either side will be absent from this breakdown. See the full per-arm results above for all available samples. All times are in ms. Here ab means control launched first and ba means candidate launched first.

| Host and order | Script | Shared publication steps | Build p50/p90 | First 22 peak raster | Work p99 after step 21 |
|---|---|---:|---|---|---|
| web ab | For You | 47 | 0.700/0.985 → 0.710/1.000 | 36.705 → 39.170 | 8.664 → 8.480 |
| web ab | For You repeat | 48 | 0.655/0.840 → 0.605/0.770 | 2.760 → 2.550 | 7.396 → 7.534 |
| web ab | For You wheel | 48 | 0.695/1.745 → 0.610/1.936 | 2.735 → 33.180 | 7.141 → 7.530 |
| web ba | For You | 47 | 0.605/1.115 → 0.640/0.970 | 38.129 → 36.565 | 8.309 → 8.669 |
| web ba | For You repeat | 48 | 0.485/0.776 → 0.530/0.850 | 3.205 → 2.245 | 6.755 → 7.149 |
| web ba | For You wheel | 48 | 0.520/1.534 → 0.515/1.485 | 43.944 → 32.425 | 7.044 → 6.824 |
| native ab | For You | 47 | 0.220/1.105 → 0.229/1.160 | 6.655 → 6.437 | 8.262 → 7.850 |
| native ab | For You repeat | 47 | 0.221/1.051 → 0.258/1.406 | 6.382 → 6.427 | 7.918 → 7.080 |
| native ab | For You wheel | 47 | 0.152/0.331 → 0.154/0.345 | 5.655 → 7.270 | 8.048 → 7.247 |
| native ba | For You | 47 | 0.224/1.184 → 0.297/1.233 | 6.590 → 7.938 | 7.768 → 11.991 |
| native ba | For You repeat | 47 | 0.305/1.531 → 0.248/1.093 | 6.235 → 6.645 | 8.250 → 7.668 |
| native ba | For You wheel | 47 | 0.202/0.356 → 0.183/0.274 | 5.946 → 9.292 | 9.207 → 8.081 |

## Why the web issue remains open

In the first 22 steps of the initial Chrome trackpad run, the largest raster samples were 36.705 → 39.170 ms and 38.129 → 36.565 ms. That interval precedes the first incoming row. After that interval both candidate trackpad p99 values still slightly exceed budget. Published-step build times also vary with run order. A lower selector count does not resolve either tail.

I tried variations of the upper artwork clip, accent geometry and clip placement in disposable copies. The raised upper bound matched the eight previously failing partial-scroll positions. In the short GPU probe it moved one program into initial paint, with 39 → 41 initial program links and 9 → 9 in the first 300 ms of input. This did not show less overall work. Removing the rounded accent saved one link but changed 181 pixels at rest. Neither edit is in the patch. No new image cache, shader warm-up, engine fork or paint workaround is proposed for review here.

Reopening unchanged Chrome on the same synthetic profile and origin can move the result substantially, even with a no-store server. The independent tables below use the original unmodified `p3both` fixture, without the 48 publications. Arrows in those two tables mean fresh profile → reopened profile, **same binary**. The first sequence runs grid, trackpad, repeat, wheel. The second starts with wheel. These are controls for run history, with no app improvement implied. I excluded rv1 and rv4 for competing Python activity and discarded rv3 because I started native compilation during the return run. Clean rv5 and rv6 ran separately.

### Independent browser-history controls

| Script | Timed | Build p50/90/99 | Raster p50/90/99 | Stage counts | Work p99 | Work >8.33 | End MiB |
|---|---:|---|---|---|---:|---:|---:|
| Event Grid | 240 → 240 | 0.710/1.150/5.534 → 0.605/1.015/5.660 | 1.791/2.605/4.285 → 1.645/2.245/3.045 | 0/1/1/1 → 0/0/0/0 | 7.955 → 7.715 | 1 → 2 | 191.5 → 189.2 |
| For You | 239 → 240 | 0.680/1.254/6.500 → 0.695/1.295/6.240 | 2.305/3.259/6.770 → 2.355/2.930/4.530 | 1/2/3/2 → 0/1/1/0 | 13.520 → 8.895 | 5 → 8 | 246.6 → 243.8 |
| For You repeat | 240 → 240 | 0.601/0.939/5.195 → 0.490/0.805/4.425 | 2.091/2.615/3.545 → 1.910/2.195/2.695 | 1/0/1/0 → 0/0/0/0 | 7.160 → 6.540 | 1 → 0 | 247.1 → 246.3 |
| For You wheel | 240 → 240 | 0.475/1.021/4.800 → 0.485/0.780/4.695 | 2.260/2.775/3.795 → 2.215/2.700/3.385 | 1/1/2/1 → 0/2/2/0 | 7.744 → 8.910 | 2 → 3 | 256.1 → 255.4 |

| Script | Timed | Build p50/90/99 | Raster p50/90/99 | Stage counts | Work p99 | Work >8.33 | End MiB |
|---|---:|---|---|---|---:|---:|---:|
| For You wheel | 238 → 240 | 0.649/1.411/7.105 → 0.605/1.010/6.005 | 2.664/4.254/23.525 → 2.505/3.355/9.375 | 1/4/5/3 → 0/3/3/0 | 28.745 → 10.365 | 13 → 11 | 205.9 → 208.1 |
| Wheel repeat | 240 → 240 | 0.466/0.815/5.245 → 0.510/0.800/5.165 | 2.180/2.496/3.396 → 2.235/2.720/3.360 | 1/2/3/1 → 0/0/0/0 | 14.009 → 7.875 | 3 → 0 | 253.6 → 253.5 |

## Independent trace evidence

In separate instrumented launches, For You was the first surface. Each Chrome trace recorded 54 ANGLE worker starts and three dedicated-worker messages longer than 8.33 ms during the initial 300 ms. The longest messages lasted 39.018 ms in A and 46.322 ms in B, with samples in the GL program and shader status calls. This identifies where the worker was sampled during the stall. It cannot establish driver compute time or comparable frame latency. The Windows VM timeline and CPU samples were taken in separate processes and cover only an early window. The CPU captures contain 160 and 172 samples. They are too sparse to measure the cost of an individual map lookup.

## Verification and reproduction

- With the new tests on the unmodified pane the loaded-row case failed as intended, with two reads instead of one. Both fallback tests passed. With the change all three passed. The focused VM suite passed 223 and skipped three browser-only cases. All eight selected Chrome Wasm tests passed, including those three and the three cache tests. Chrome used a temporary root-level wrapper to work around the SDK's nested test path handling on Windows.
- The independent fixture passed 25 checks on each arm, covering 13 scripted workloads, 11 goldens and one cancellation case. All 35 Chrome image pairs matched byte for byte at 1×, 1.25×, 1.5× and 2×. This includes all eight earlier artwork failures. The initial Windows client image also matched. The images use fallback artwork. Production photos, transitions and a full native scroll capture are unverified.
- No usable Windows `dartr` command was available. `flutter analyze --no-pub` exited 1 with zero errors, 39 warnings and 881 infos. Normalized diagnostics matched the previous 920 after ignoring line and column shifts. Formatting and `git diff --check` passed. Offline tests log Supabase initialization and HTTP 400 diagnostics, which are retained in the evidence.
- Local reproduction uses `for-you-cache-kit.zip`. From a clean desktop copy at `6526d8f7`, follow its README to install the offline fixture, build A, apply `cache-change.patch`, build B, run the tests and capture the images. Keep the two builds separate. Wait for builds and tests to finish before running timing commands. The independent trace commands are in the README.
- To audit without rebuilding, unpack `for-you-cache-evidence.zip` directly inside the extracted `cache-kit` directory, next to `cache_report.py`. Run `python cache_report.py` from there. This checks the profile log pairs, CPU samples, updates, final positions, screenshots and counts. For the separate Chrome trace analysis, extract `for-you-cache-traces.zip` there and run `python cache_trace.py web-cacheA-tracefeed.json web-cacheB-tracefeed.json`. The clip experiments use the prior Phase 4 fixture and have their own README. On a fresh extraction both the timing report and the Chrome trace summary reproduced byte for byte.

### Limits and next PRs in order of likely impact

1. **Web first scroll.** The early raster peak remains above 36 ms in both candidate trackpad runs. Reduce the affected artwork and fractional offsets to a minimal Skwasm case. Compare cold launch, return and repeated input, including initial-paint cost, flags and real photos. Reject any pixel change. A renderer-level program reuse change could reduce first-use stalls if compilation dominates. It is high cost and requires GPU traces on multiple drivers and an upstream proof before considering an engine change.
2. **Foreground board drag with live updates.** The earlier direct-board experiment had an approximately 21 ms first-drop raster spike on Chrome. Replay eight drops in the real BoardPane with SAN, notation, gauge, arrows and three engine lines. Assert displayed moves and positions. Run deterministic replay, then the actual Windows engine and Wasm worker separately. Capture every drop and first-use peak as well as frame percentiles. Board dragging was not profiled for this change.
3. **Incoming rows and other routes.** Instrument actual row mount, preview layout and text work around incoming rows. Then retest real grouped routes, Search and collections with live move, clock, result and filter changes. These were not profiled in this experiment. On mobile, check for the same duplicate subscription before porting the lazy fallback or its regression tests. No mobile code changed.

No 10× frame-time result or sustained 120 Hz presentation has been demonstrated here. This 60 Hz Windows workstation can screen frame work. macOS, Linux, other GPUs and high-refresh displays remain unmeasured. No backend, production, deployment or release action was taken.
