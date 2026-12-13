# ChessEver · Phase 4 For You artwork baseline · 12 December 2026

> Historical For You experiment. The [final study](../../results-2026-12-12.md) records the current recommendation. Archive names refer to local captures.

The open issue after the previous feed work is the first scroll through For You on Chrome. The first incoming row in the fixed trackpad script mounts at zero-based step 22. Two spikes occur much earlier as the top of the first summary card leaves the viewport.

## Test setup

- Control A is the retained Phase 3 combined binary (`p3both`). Its production `lib/` matches desktop main `6526d8f7`, version 23.6.0+793. The version and a logo test changed between the review tip and main. The control was built before that bump. The fixture sources match. Candidate B (`p4fix`) was built from that main with only the tall cover clip changed in production. No deployment or hosted traffic.
- Flutter 3.51.0-0.1.pre, engine e98d27d956, Windows x64 at 60 Hz, GeForce RTX 4060. Local Windows development profile host 1424 × 861. Local Chrome 159.0.8154.59 at 1424 × 749, visible, hardware ANGLE D3D11, cross-origin isolated Skwasm. Both have a 1100 × 680 logical content area at DPR 1.
- Fixed community-event data with fallback artwork, 40 events, five games per event. Event Grid uses 400 games. Each scene settles for 1.1 s after mounting. Then 240 step IDs drive 240 trackpad deltas of 12 px or 24 wheel inputs of 120 px, ten steps apart. The scroll target is 2,880 logical px. These timed inputs enter at Flutter's pointer binding. The separate Chrome image script uses trusted DOM wheel events. This fixture bypasses account, backend and live network updates.
- Each arm starts in its own process and Chrome profile. `ab` runs control then candidate and `ba` reverses the order. Both run Event Grid, first For You trackpad, repeated trackpad and wheel in that order. `cold` and `coldreverse` start with wheel and then repeat it in the same process. Compare the same scene and order. `retry` is a clean Windows control then candidate. The first Windows control was excluded because another Python job used 12.34 CPU seconds. Its files remain in the excluded folder.
- Timings come from Flutter FrameTiming in profile mode with no GL interception, tracing or widget profiling. No compilation ran during retained comparisons. Before each measurement the three one-second samples must average under 20% CPU, with peak below 25%. The runner rejects mean CPU above 40%, peak above 85%, or excess competing jobs. Accepted logs have zero measured compiler seconds. Full CSVs accompany the local evidence.

## How to read the tables

Build and raster are separate nearest-rank p50/p90/p99 in ms. The four stage counts are build over 8.33, raster over 8.33, either over 8.33, and either over 16.67 ms. Counts use the exact 120 and 60 Hz periods. Work is build plus raster for each matching frame ID, then the percentile or count is computed. Stages may overlap other frames. This is a work budget, not presentation FPS. Missing IDs are excluded and visible in Timed out of 240. A missing callback does not prove a dropped display frame. Memory is process RSS on Windows and the largest sampled Chrome renderer RSS at scene end, in MiB. Neither is a peak, isolated allocation count or GPU measurement.

### Chrome Wasm controls

| Script | Timed | Build p50/90/99 | Raster p50/90/99 | Stage counts | Work p99 | Work >8.33 | End MiB |
|---|---:|---|---|---|---:|---:|---:|
| ab · Event Grid | 240 | 0.605/1.015/5.605 | 1.640/2.350/3.555 | 0/1/1/1 | 8.100 | 1 | 206.4 |
| ab · For You | 239 | 0.625/1.125/6.390 | 2.225/2.585/6.900 | 1/2/3/2 | 11.275 | 6 | 243.4 |
| ab · For You repeat | 240 | 0.645/1.035/5.154 | 2.210/2.590/3.320 | 0/0/0/0 | 7.249 | 1 | 248.5 |
| ab · For You wheel | 239 | 0.565/1.125/5.049 | 2.510/3.135/4.340 | 0/1/1/1 | 7.940 | 1 | 260.4 |
| ba · Event Grid | 240 | 0.570/1.075/5.210 | 1.545/2.425/3.625 | 0/1/1/1 | 8.040 | 2 | 192.3 |
| ba · For You | 239 | 0.575/1.000/6.595 | 2.145/2.520/6.665 | 1/2/3/2 | 12.525 | 6 | 246.7 |
| ba · For You repeat | 240 | 0.670/1.080/4.915 | 2.235/2.715/3.245 | 0/0/0/0 | 7.070 | 0 | 247.7 |
| ba · For You wheel | 239 | 0.630/1.230/5.305 | 2.645/3.650/4.590 | 1/2/3/2 | 18.060 | 5 | 256.3 |
| cold · For You wheel | 237 | 0.710/1.885/8.185 | 3.280/5.485/36.500 | 2/5/7/5 | 37.155 | 20 | 208.1 |
| cold · Wheel repeat | 240 | 0.585/0.945/6.290 | 2.850/3.440/4.739 | 0/0/0/0 | 9.650 | 6 | 251.7 |
| coldreverse · For You wheel | 238 | 0.804/1.659/9.646 | 3.555/4.965/25.186 | 4/4/8/5 | 32.751 | 17 | 208.3 |
| coldreverse · Wheel repeat | 240 | 0.580/0.974/7.180 | 2.916/3.425/5.095 | 1/2/3/2 | 16.303 | 12 | 251.8 |

### Windows control

| Script | Timed | Build p50/90/99 | Raster p50/90/99 | Stage counts | Work p99 | Work >8.33 | End MiB |
|---|---:|---|---|---|---:|---:|---:|
| retry · Event Grid | 239 | 0.299/0.507/3.164 | 2.760/3.347/4.536 | 0/0/0/0 | 5.801 | 0 | 182.4 |
| retry · For You | 239 | 0.299/0.558/3.443 | 4.746/5.937/7.286 | 0/0/0/0 | 8.041 | 1 | 203.4 |
| retry · For You repeat | 239 | 0.323/0.642/3.157 | 4.882/6.219/7.372 | 0/2/2/0 | 7.810 | 2 | 206.7 |
| retry · For You wheel | 239 | 0.227/0.562/3.244 | 4.845/5.977/6.496 | 0/0/0/0 | 7.348 | 0 | 211.7 |

### Rebuilds

In the separate VM run, Event Grid had 1,665 widget builds and 24 LiveDesktopGameCard builds. The trackpad and wheel runs each had 3,176 widget builds and 27 LiveDesktopGameCard builds. Counts include mounts over 240 steps.

### Repeat the measurement

Use the included Phase 4 kit README from a clean copy of desktop main at the base above. Place the kit outside the checkout. The kit contains the Dart fixture, Windows CMake profile mapping, Python runner and reducers, unmerged candidate patch, Chrome probe, screenshot tools and original local golden references. Keep the profile builds and diagnostics separate. The record uses these commands after building the two arms as described in the README.

```powershell
$feed = 'eventGrid,home,homeWarm,wheel'
python run.py web p3both p4fix --only $feed --tag ab
python run.py web p4fix p3both --only $feed --tag ba
python run.py native p3both p4fix --only $feed --tag retry
python run.py web p3both p4fix --only wheel,wheelWarm --tag cold
python run.py web p4fix p3both --only wheel,wheelWarm --tag coldreverse
python paired.py web-p3both-ab.log web-p4fix-ab.log
python windows_report.py web-p3both-ab.log web-p4fix-ab.log
```

The [results and decision](for-you-artwork-2026-12-12.md) cover this experiment only. The retained hardware cannot establish 120 Hz presentation or performance on macOS, Linux, other GPUs or production.
