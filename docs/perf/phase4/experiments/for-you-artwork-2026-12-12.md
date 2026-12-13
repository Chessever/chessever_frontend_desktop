# ChessEver · Phase 4 For You artwork results · 12 December 2026

> Historical For You experiment. The [final study](../../results-2026-12-12.md) records the current recommendation. Archive names refer to local captures.

**Keep the artwork change experimental.** It consistently reduced first-use spikes on this Chrome configuration, but eight partial-scroll images changed and the worst wheel raster time increased in both mixed-input pairs. The candidate remains in the local review kit. The application checkout retains its original rendering. No change to the application is proposed here.

## What the candidate does

The tall For You summary already has a 9 px rounded mask around the whole card. In the candidate the inner artwork clip has 1 px top corners under that mask, retaining a square lower seam. It only applies on web. Native, side covers, list order, navigation, scroll input, image caching and board rendering stay as before. On this Flutter SDK, a zero-radius rounded rectangle is converted to a rectangular clip in the display list. Keeping a nonzero radius changes how Skwasm clips the artwork as it leaves the viewport. A straightforward ClipRect substitution changed 551 pixels by up to eight color levels even at rest and was rejected.

## What changed in profile builds

See [the baseline](for-you-artwork-baseline-2026-12-12.md) for the host, input, frame selection and rerun commands. A → B always means control → candidate, including rows measured in reverse order. Values are ms except counts and RSS. Stage counts are build over 8.33 / raster over 8.33 / either over 8.33 / either over 16.67 ms. Work p99 uses paired sums. The 8.33 ms target is a screening threshold for this 60 Hz host.

### Chrome Wasm

| Script | Timed | Build p50/90/99 | Raster p50/90/99 | Stage counts | Work p99 | Work >8.33 | End MiB |
|---|---:|---|---|---|---:|---:|---:|
| ab · Event Grid | 240 → 240 | 0.605/1.015/5.605 → 0.645/1.080/5.475 | 1.640/2.350/3.555 → 1.675/2.485/3.730 | 0/1/1/1 → 0/1/1/1 | 8.100 → 8.010 | 1 → 2 | 206.4 → 194.7 |
| ab · For You | 239 → 240 | 0.625/1.125/6.390 → 0.725/1.280/6.040 | 2.225/2.585/6.900 → 2.425/3.075/5.260 | 1/2/3/2 → 1/0/1/0 | 11.275 → 8.415 | 6 → 3 | 243.4 → 233.4 |
| ab · For You repeat | 240 → 240 | 0.645/1.035/5.154 → 0.620/1.025/4.945 | 2.210/2.590/3.320 → 2.200/2.615/3.345 | 0/0/0/0 → 0/0/0/0 | 7.249 → 7.270 | 1 → 0 | 248.5 → 245.2 |
| ab · For You wheel | 239 → 238 | 0.565/1.125/5.049 → 0.580/1.145/5.040 | 2.510/3.135/4.340 → 2.505/3.275/4.425 | 0/1/1/1 → 0/2/2/1 | 7.940 → 8.290 | 1 → 2 | 260.4 → 264.0 |
| ba · Event Grid | 240 → 240 | 0.570/1.075/5.210 → 0.554/1.060/5.326 | 1.545/2.425/3.625 → 1.545/2.470/3.500 | 0/1/1/1 → 0/1/1/1 | 8.040 → 8.006 | 2 → 1 | 192.3 → 189.3 |
| ba · For You | 239 → 240 | 0.575/1.000/6.595 → 0.580/0.925/5.745 | 2.145/2.520/6.665 → 2.140/2.515/3.076 | 1/2/3/2 → 0/0/0/0 | 12.525 → 8.155 | 6 → 2 | 246.7 → 243.4 |
| ba · For You repeat | 240 → 240 | 0.670/1.080/4.915 → 0.524/0.849/4.755 | 2.235/2.715/3.245 → 2.000/2.235/3.289 | 0/0/0/0 → 0/0/0/0 | 7.070 → 6.845 | 0 → 0 | 247.7 → 245.2 |
| ba · For You wheel | 239 → 239 | 0.630/1.230/5.305 → 0.580/1.119/5.470 | 2.645/3.650/4.590 → 2.530/3.244/12.700 | 1/2/3/2 → 0/3/3/1 | 18.060 → 13.110 | 5 → 5 | 256.3 → 254.7 |
| cold · For You wheel | 237 → 240 | 0.710/1.885/8.185 → 0.670/1.270/8.450 | 3.280/5.485/36.500 → 3.220/4.431/6.120 | 2/5/7/5 → 3/1/4/1 | 37.155 → 12.750 | 20 → 11 | 208.1 → 210.3 |
| cold · Wheel repeat | 240 → 240 | 0.585/0.945/6.290 → 0.525/0.930/5.890 | 2.850/3.440/4.739 → 2.755/3.425/5.100 | 0/0/0/0 → 0/1/1/0 | 9.650 → 9.200 | 6 → 7 | 251.7 → 257.8 |
| coldreverse · For You wheel | 238 → 240 | 0.804/1.659/9.646 → 0.720/1.415/8.356 | 3.555/4.965/25.186 → 3.340/4.789/8.784 | 4/4/8/5 → 3/3/6/1 | 32.751 → 14.172 | 17 → 14 | 208.3 → 210.5 |
| coldreverse · Wheel repeat | 240 → 240 | 0.580/0.974/7.180 → 0.515/0.814/6.221 | 2.916/3.425/5.095 → 2.685/3.140/3.866 | 1/2/3/2 → 0/0/0/0 | 16.303 → 8.581 | 12 → 5 | 251.8 → 257.0 |

- On the first trackpad scroll after Event Grid, paired work p99 fell 11.275 → 8.415 and 12.525 → 8.155 ms. Only the second pair clears the target. Over-budget work fell from six samples in each control to three and two. The full run still included a 20.380 ms candidate sample when the next row entered at step 22 in the first pair.
- With wheel as the first interaction, p99 fell 37.155 → 12.750 and 32.751 → 14.172 ms. Both remain above budget. The wheel repeat also missed budget on both candidate runs. The largest wheel spikes after trackpad were worse in both pairs, even though p99 moved in different directions. A p99 alone hides the one or two longest frames in a 240-step script.
- Neither the relative changes nor the absolute measurements establish 10× faster rendering. End RSS differences are inconsistent.

### Windows

| Script | Timed | Build p50/90/99 | Raster p50/90/99 | Stage counts | Work p99 | Work >8.33 | End MiB |
|---|---:|---|---|---|---:|---:|---:|
| retry · Event Grid | 239 → 239 | 0.299/0.507/3.164 → 0.252/0.403/2.687 | 2.760/3.347/4.536 → 2.584/2.919/3.323 | 0/0/0/0 → 0/0/0/0 | 5.801 → 5.283 | 0 → 0 | 182.4 → 181.7 |
| retry · For You | 239 → 239 | 0.299/0.558/3.443 → 0.307/0.595/3.433 | 4.746/5.937/7.286 → 4.793/6.107/7.752 | 0/0/0/0 → 0/1/1/0 | 8.041 → 8.289 | 1 → 1 | 203.4 → 209.0 |
| retry · For You repeat | 239 → 239 | 0.323/0.642/3.157 → 0.312/0.611/2.947 | 4.882/6.219/7.372 → 4.803/6.149/7.195 | 0/2/2/0 → 0/1/1/0 | 7.810 → 7.926 | 2 → 2 | 206.7 → 211.7 |
| retry · For You wheel | 239 → 239 | 0.227/0.562/3.244 → 0.231/0.557/2.747 | 4.845/5.977/6.496 → 4.840/6.196/7.456 | 0/0/0/0 → 0/2/2/0 | 7.348 → 8.567 | 0 → 3 | 211.7 → 219.7 |

The native condition selects the original geometry. One Windows pair is a variance check. For You wheel crosses the screening threshold in this pair. Do not infer a native speedup or attribute a slowdown to web shader selection.

### First 22 steps on Chrome

The boundary is set by the first trackpad row mount in the control. Wheel easing covers different distances at the same steps. Use the full-run table for the primary comparison. These short windows show peaks and counts. Missing timings remain unfilled.

| Input | Steps | Timed | Peak raster | Peak work | Work >8.33 | Work >16.67 |
|---|---:|---:|---:|---:|---:|---:|
| ab · For You | 0–21 | 21 → 22 | 35.845 → 6.820 | 36.480 → 7.510 | 3 → 0 | 2 → 0 |
| ab · For You wheel | 0–21 | 21 → 20 | 34.575 → 50.175 | 35.085 → 50.980 | 1 → 2 | 1 → 2 |
| ba · For You | 0–21 | 21 → 22 | 36.225 → 7.294 | 36.895 → 8.014 | 3 → 0 | 2 → 0 |
| ba · For You wheel | 0–21 | 21 → 21 | 34.345 → 40.116 | 34.905 → 40.536 | 1 → 4 | 1 → 1 |
| cold · For You wheel | 0–21 | 20 → 22 | 36.880 → 22.495 | 37.535 → 23.685 | 5 → 3 | 5 → 1 |
| coldreverse · For You wheel | 0–21 | 20 → 22 | 39.150 → 23.455 | 39.815 → 24.295 | 8 → 2 | 5 → 1 |

### CPU and distance

Mean/peak CPU and first wheel end offset for each matched pair, shown control → candidate. Every retained pair had zero compiler CPU seconds. Fixed trackpad offsets were identical at every step. Wheel inputs and final offsets were matched, while animation positions between inputs depend on the frame timestamps.

- web ab 19.5/41.1% (2880.00 px) → 21.1/40.9% (2880.00 px)
- web ba 18.5/53.6% (2880.00 px) → 13.4/43.0% (2880.00 px)
- web cold 18.8/52.2% (2880.00 px) → 17.8/45.5% (2880.00 px)
- web coldreverse 18.2/38.2% (2880.00 px) → 16.5/42.4% (2880.00 px)
- native retry 20.3/37.9% (2880.00 px) → 17.0/26.9% (2880.00 px)

### Rebuild counts in a separate VM test

| Scene | Total builds | Per step | LiveDesktopGameCard builds |
|---|---:|---:|---:|
| Event Grid | 1,665 → 1,665 | 6.94 → 6.94 | 24 → 24 |
| For You trackpad | 3,176 → 3,176 | 13.23 → 13.23 | 27 → 27 |
| For You wheel | 3,176 → 3,176 | 13.23 → 13.23 | 27 → 27 |

These are native widget counts and include row mounts. The VM retains the original clip. They do not measure Chrome rebuilds or presentation rate.

## Why the input order matters

In a separate diagnostic launch, a local WebGL interceptor recorded program links during the first 300 ms of each scene. There were seven → one on trackpad, zero → zero on the repeat and three → three on wheel. The wheel programs had different source signatures. Removing the summary in a temporary build eliminated the six suspect programs. Removing the mini board alone retained them. Those diagnostic builds were never used for timing.

Chrome DevTools Performance traces independently show the following sampled time in the Skwasm worker’s `glGetProgramiv` and `glGetShaderiv` wrappers. Values are summed V8 sample deltas, which can include waits. The table uses the first 300 ms from each measured scene marker. These are instrumented windows, separate from the timed builds and from the link-count run.

| Input | Sampled status checks, ms | Longest worker message, ms | ANGLE task starts |
|---|---:|---:|---:|
| Trackpad | 61.537 → 3.845 | 44.431 → 8.003 | 42 → 6 |
| Repeat | 0 → 0 | 2.990 → 4.415 | 0 → 0 |
| Wheel after trackpad | 30.407 → 48.985 | 36.826 → 57.806 | 18 → 30 |

The roughly 16× reduction is confined to the sampled status checks in one trackpad window. The mixed wheel trace had 30 ANGLE task starts over each full scene. More of those tasks occurred early on the candidate. This is consistent with earlier work being concentrated in the first wheel frames. It does not establish driver compilation time or a general speedup. The web renderer can coalesce pending frames, and measured build intervals can overlap unfinished prior raster work. A large build time on its own is insufficient evidence to change widget invalidation.

To repeat the worker breakdown use the kit's `trace_waits.py` on the two JSON files in the trace archive. Include `'CE120.wheel'` in its scene list for the wheel row. Run `python paired.py web-p3both-ab.log` on a single uninstrumented launch to inspect missing IDs, early outliers and previous-frame overlap.

## Correctness and tooling

- 219 focused VM tests passed, with three phone-browser cases skipped on VM. Six Chrome Wasm tests passed, including all three skipped cases, both wheel cancellation cases and the new artwork geometry regression. The SDK's Windows launcher uses the kit's temporary root test wrapper. The geometry test checks that the artwork's bottom seam stays square and that the top arcs lie within the parent mask. This alone cannot establish pixel equality.
- The external VM harness passed 25 checks, comprising 13 scripted workloads, 11 visual comparisons and one cancellation test. The Windows initial client image matched exactly.
- Chrome comparisons were strict. The 15 checks at offsets 0, 480 and 960 all matched. Of 36 additional checks including partial clipping, 28 matched and eight failed. The two comparison commands returned 2. No thresholds or goldens were relaxed. Repeated initial views are included in the 51 comparisons.
- No usable Windows `dartr` on PATH. `flutter analyze --no-pub` returned 1 with zero errors, 39 warnings and 881 infos. The normalized diagnostics matched the prior 920, ignoring source line shifts. Formatting and `git diff --check` passed on the saved patch. Some tests logged offline fixture diagnostics including HTTP 400 and uninitialized Supabase messages. No production calls were used to collect measurements.

| Chrome viewport and scale | Scroll px | Pixels changed | Largest channel difference out of 255 |
|---|---:|---:|---:|
| 1280 × 800 at 1× | 120 | 232 | 2 |
| 1216 × 768 at 1× | 84 | 233 | 2 |
| 1216 × 768 at 1× | 120 | 232 | 2 |
| 1424 × 749 at 1.25× | 60 | 99 | 2 |
| 1280 × 800 at 1.5× | 84 | 87 | 2 |
| 1280 × 800 at 1.5× | 120 | 443 | 1 |
| 1320 × 760 at 2× | 84 | 511 | 2 |
| 1320 × 760 at 2× | 120 | 511 | 2 |

The effect occurs at multiple scales. A screen-density cutoff would miss several failures. The simulated images use fallback artwork. Real network photos, flag artwork and image transitions remain unverified.

## Next changes in impact order

1. **Web artwork and fractional wheel offsets.** Keep the existing pixels as the reference. The exploratory runs separated the summary from the mini-board path. Trace program creation at the exact fractional wheel offsets and test a paint-only alternative against both input orders, sizes, photos, flags and the intermediate positions above. Require evidence that work is not just moved to initial load. Do not merge the 1 px workaround as it stands.
2. **Full foreground BoardPane drag.** Prior direct-board measurements found a roughly 21 ms first-drop raster spike on Chrome under both real worker and replay input. Exercise the actual provider, SAN formatting, notation insertion and arrows. Reuse the existing board surface fixture with deterministic tabs, settings and streams. First replay three PV lines, gauge and two arrows over eight drops. Repeat with the bundled engine on Windows and with the real Wasm worker in Chrome. Alternate a fresh process and an untimed priming pass, verifying the position and displayed notation after each drop. Report drop peaks separately from the 240-step distribution. The direct harness bypasses production throttling.
3. **Incoming preview rows and remaining game-card surfaces.** A first incoming row at step 22 had 15.120 ms of build work in one candidate run. Instrument provider emissions, mount and layout around those steps before changing lazy construction. Retest Search, collections and the actual grouped routes with live moves, clocks and filter changes. This phase measured only Event Grid and For You.
4. **Hardware validation.** Repeat the same scripts on 120 Hz Windows and macOS with frame presentation evidence. Linux, macOS, other GPUs and high-refresh delivery are unmeasured here. No portable mobile change is supported by this web clip experiment. The input-order and first-drop probes are worth adapting separately.

### Renderer proposals only

| Proposal | Potential benefit | Cost and decision evidence |
|---|---|---|
| Upstream Skwasm clip specialization or program reuse | Reduce the first visible clip's tens-of-ms stalls if the same paths are confirmed. No demonstrated gain from an engine change. | High. Supply a minimal renderer reproduction, strict edge-image comparisons across GPU backends and cold/warm traces. No fork or custom engine pin. |
| Warm only programs proven necessary on an actual device | Shift part of first-use latency off the input path. Cannot remove the underlying work. | Medium to high. Compare time to first usable screen, total worker time, memory and both scroll orders. Reject readback or startup stalls. No production warm-up was added. |

The earlier grouped game-card, wheel, board and live-card work is already represented in desktop main at `6526d8f7`. The evidence here concerns a separate local experiment. Gamebase and the mobile checkout were not changed.
