# Phase 4 rendering review

The [Smart Games List change](smart-list-2026-12-12.md) was the only application change proposed from this study. It landed in 23.6.9 through [#424](https://github.com/Chessever/chessever_frontend_desktop/pull/424). These documents keep the measurements and four alternatives that remain on hold. None of the experiments is applied to the app.

## Evidence

- [Paired results, limitations and next steps](../results-2026-12-12.md) cover the Smart Games List and board runs. [The baseline](../baseline-2026-12-12.md) explains the protocol and separates widget counts from timing.
- [Download the interactive chart](review.html) and open the raw HTML locally. It is self-contained. Select a fixture, platform and pass, then inspect a step to compare build and raster work. [The 160 measured passes](passes.csv) include the load, order, missing frames and p99 for each run.
- The original application source was 23e519ee. The full VM suite ran on d4dc2513. The two Smart Games files were unchanged on 6eca5941, where eight focused checks passed. The 60 Hz host cannot establish actual 120 Hz presentation. macOS was unmeasured.
- Raw browser and VM traces, screenshots, full logs and replay archives stay local. The reproduction sections describe their filenames and commands.

## Experimental changes for inspection

Each patch contains only its production and test hunks. Its report describes the original isolated comparison. The later combined board results take precedence for release decisions.

| Experiment | What to review | Decision |
|---|---|---|
| [Engine header](experiments/phase4-board-controls.patch) · [report](experiments/phase4-board-2026-12-12.md) | Scope rebuilds while the analysis lines update. | Hold. The two board changes together did not consistently reduce missed frames. |
| [Notation controls](experiments/phase4-release.patch) · [report](experiments/phase4-release-2026-12-12.md) | Reduce control work on a move. | Hold. Chrome still exceeded the build budget on 28 of 32 first-pass live releases. |
| [For You artwork](experiments/artwork-candidate.patch) · [report](experiments/for-you-artwork-2026-12-12.md) | Reduce first-use graphics work. | Hold. Eight intermediate images changed and the worst wheel spike increased in both mixed-input pairs. |
| [For You subscriptions](experiments/for-you-cache.patch) · [report](experiments/for-you-cache-2026-12-12.md) | Defer the fallback cache lookup. | Hold. Reads fell 654 → 328 without a consistent timing gain. |

To inspect one patch in a disposable desktop checkout, use the following commands with its filename. The two For You trials are independent. The combined board run used both board changes.

~~~powershell
git apply --stat docs/perf/phase4/experiments/phase4-board-controls.patch
git apply --check docs/perf/phase4/experiments/phase4-board-controls.patch
~~~
