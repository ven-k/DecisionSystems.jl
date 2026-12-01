# Fresh-seed confirmation of the crack primaries: plan fixed before launch

2026-11-25. Executes the last paragraph of
[CLAIMS-FIX-PLAN.md §6](../CLAIMS-FIX-PLAN.md): freeze the corrected code and
analysis, then run 200 previously unused seed indices with two salts.
Report this batch separately from the development-seed results in
[corrected-v1](../corrected-v1/). This file is written before any episode on
these seeds has run. Its SHA-256 is recorded in `crack/manifest.json` at launch.

## Seeds

Seed indices **201–400**, i.e. environment seeds `SEED + i` with
`SEED = 20260806`, giving 20261007 … 20261206.

They were checked as unused before launch:
- A scan of all 1,371 CSV files under `paper/` and `examples/` found no
  seed index in 201–400 and no crack seed in 20261007–20261206.
- The validation scripts use seed indices 1–3, 104, 105 and 167.
- Incumbent tuning used `1:n` with n ≤ 200.

Records cannot rule out an unrecorded interactive look; none is known.

## Frozen code

- Baseline commit `b84f80a`, plus the working tree as copied to demeter1.
- Executable crack sources are byte-identical to
  `corrected-v1/crack/source-at-launch/`, except `policies.jl`. That file
  differs only in full-line comments, as recorded in
  `corrected-v1/post_run_comment_edits.json` (current SHA-256 `9b645a55…`).
- Analysis is `examples/crack_inspection/analyze.jl` plus
  `paper/t1t2/seed_statistics.jl`, as used for the corrected crack results,
  with one change made for this batch: the expected seed range and three
  captions now read `SEED_FIRST`, `SEED_LAST` and `FRESH_SEEDS` from the
  environment. With defaults, the analyzer must reproduce the corrected
  crack outputs byte-for-byte (check below).
- Toolchain: Julia 1.12.6 (the version recorded by the corrected suite),
  environment `WareHouse/warehouse_robots/env`, with Manifest SHA-256
  `a54c8df7…` and Project SHA-256 `9adc4bff…`. Host: demeter1, single-threaded
  processes, `nice -n 19`.

## Checks required before launch

| Check | Pass condition | Result |
|---|---|---|
| Analyzer regression | Default-mode re-analysis of `corrected-v1/crack/runs` reproduces every output hash in `corrected-v1/crack/analysis_manifest.json` that the analyzer writes | **pass** (2026-11-25, demeter1): RESULTS.md, paired_differences.csv, primary_returns.csv, seed_averaged_returns.csv, seed_clustered_safety.csv all byte-identical. The other five listed files are written by other scripts. |
| Cross-host replay | On demeter1, seeds 1–3 of planner, ce-mean, planner-olf-cm (salt 0) and planner-r2 reproduce the corrected-suite `ret` and `actions` exactly | **pass**: 12/12 episodes identical in return (full printed precision) and action string |

If either check fails, nothing launches. The failure is diagnosed first.

## Declared runs

All runs use `examples/crack_inspection/recovery_suite.jl` (survival
conditioning with validated full-history recovery, for every belief policy),
in chunks of 50 seed indices.

| Group | Policies | Salts | Episodes |
|---|---|---|---|
| Belief variants | planner, planner-olf, planner-olf-cm, ce-mean, ce-map, prior-c, oracle-c, oracle-state | `0`, `11400714819323198485` (labels `-r2`) | 3,200 |
| Known-C diagnostic | known-c | `0` | 200 |
| Incumbents, fixed settings, no retuning | run-to-failure; periodic (k = 2, θ = 0.004); always-inspect (θ = 0.010) | `0` | 600 |

The budgets are unchanged: 50 particles, depth 2, n_obs 4, n_leaf 8
(OLF-cm 72), roll_h 20, roll_θ 0.015.

## Primary family and decision rule (unchanged from the corrected suite)

- `planner − ce-mean`
- `planner − planner-olf-cm`

Within each seed, average each policy's two replicates, then difference.
Use paired t over the 200 seeds, two-sided p, Holm-adjusted across these two.
An advantage is **resolved** only when its mean is positive **and** its
Holm-adjusted p < 0.05. Every other contrast is exploratory. Safety uses the
seed-clustered bootstrap (20,000 resamples, Xoshiro(1)), as in the corrected
suite.

| Result | What the paper may say |
|---|---|
| Both primaries resolved | The two crack primaries replicate on fresh seeds; the development-seed qualifier can be dropped for them. |
| `planner − ce-mean` resolved, `planner − planner-olf-cm` not | The CE gap replicates; the probing attribution does not replicate on fresh seeds. Report both batches. |
| `planner − ce-mean` not resolved | The CE gap does not replicate. Report both batches; the headline is withdrawn. |
| Known-C disagrees with oracle-state on any comparison | Stop oracle interpretation; diagnose the implementation. |
| Any unrecovered support or numerical failure, or a missing episode | The batch is incomplete and is reported as incomplete. No selected subset replaces it. |

No extension of the run budget, no re-run under other seeds, and no change to
the analysis after launch. All outcomes are reported, including unfavourable
ones. Development after seeing this batch makes it development data too.

---

## Deviation 1 — 2026-11-25, after launch, before any analysis

Approved by the author before any fresh-seed result was analysed or viewed.
The text above is unchanged; its launch hash was `910fd413…`.

**Observation.** The batch (`crack/manifest.json`, status `incomplete`)
completed all 3,200 belief-policy episodes, 200 known-C (400/400 agreement
with the state oracle) and 200 run-to-failure episodes. Every live root had
zero terminal mass, and 9 depletion events were recovered. All 400 periodic and
always-inspect episodes failed before their first block with
`BoundsError: attempt to access Int64 / Float64 at index [2]`.

**Cause.** With tracing on, `run_episode` merged the return value of
`observe!` into the trace row (`run.jl:76`). The incumbents return their last
field assignment (an `Int` or a `Float64`), not `nothing` or a NamedTuple.
The corrected suite never ran this path: it reused historical incumbent rows
produced without tracing.

**Fix.** One line in `run.jl`: only a NamedTuple is merged
(`st isa NamedTuple ? merge(row, st) : row`). For belief policies `observe!`
returns a NamedTuple or `nothing`, so their behaviour is unchanged; their runs
are not repeated. Run.jl SHA-256 at launch `48380314…`; with the fix `acb1582d…`.

**Equivalence check on development seeds 1–200** (`incumbent-fixcheck/`): with
the fix, periodic and always-inspect complete 200/200. Their action strings and
integer counts equal the historical rows on 200/200 seeds, and
|Δreturn| ≤ 5×10⁻⁹ (the historical files round returns to 7 decimals).

**Action.** The failed incumbent files are archived under
`crack/attempt-incumbents-trace-bug/`. Only periodic and always-inspect are
rerun on seeds 201–400 with the fixed `run.jl`. The completeness check,
known-C comparison and frozen analysis then run on the complete batch, as
declared. The primary family and decision rule are unchanged.
