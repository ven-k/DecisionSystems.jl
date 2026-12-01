# T1/T2 correction record — 2026-11-19

Execution of [CLAIMS-FIX-PLAN.md](../CLAIMS-FIX-PLAN.md), starting at baseline
`b84f80a328cb2aea6d3905f492517ffde87dccb2`. Historical CSVs and generated
results are preserved in their original directories. Code changes remain in
the working tree; source snapshots and SHA-256 hashes identify the code used.

**Complete:** 9,400 corrected belief-policy episodes and 200 known-C diagnostics;
992 focused checks passed. See the [combined scorecard](SCORECARD.md). Historical
inputs and generated results are unchanged. All 338,214 live roots had zero
terminal probability; 12 depletion events were recovered explicitly, with no
unresolved support or numerical failures.

- [Baseline capture](manifest.json) records pre-existing working-tree changes
  and environment hashes. Stock Julia 1.12.6 is used throughout.
- [Crack semantic validation](crack/validation/tests.log): 81 checks passed;
  [statistical validation](crack/validation/statistics.log): 14 checks passed.
- [Historical replay](crack/validation/baseline_replay.csv) reproduces the
  three reported OLF returns and terminal masses. [Corrected replay](crack/validation/corrected_replay.csv)
  is deterministic, with no terminal mass at live decision roots.
- [OLF support preflight](crack/preflight/REPORT.md): 200/200 seeds completed,
  zero support failures or numerical errors; 182.42 seconds after startup.
- [First full attempt](crack/attempt-without-recovery/REPORT.md): 3,191/3,200
  completed outcomes, nine support failures, no numerical errors. Retained as
  an incomplete diagnostic dataset; excluded from final comparisons.
- [Recovery validation](crack/recovery-validation/METHOD.md): 269 checks passed, including an independent prior-quadrature check of sensor-likelihood weighting.
  [Repeated OLF preflight](crack/preflight-recovery/REPORT.md): 200/200 completed,
  no recovery needed, every return and action history exactly reproduced.
- [Crack suite manifest](crack/manifest.json): complete rerun of the fixed
  3,200 episodes plus 200 known-C diagnostics, complete with full-history
  recovery enabled. Nine depletion events recovered; zero unresolved support
  failures or numerical errors. [Corrected crack scorecard](crack/SCORECARD.md):
  both predeclared primary return comparisons pass the Holm rule, with the
  separate safety tradeoff against the incumbent retained.
- [Warehouse audit](warehouse/audit/REPORT.md) found a revived terminal trajectory
  at seed 2/block 15, despite zero final terminal mass, and live terminal mass
  at block 21. The correction passed 616 checks. [All 6,200 retained belief-policy
  runs](warehouse/manifest.json), including both POMCPOW configurations, completed
  with the shared corrected filter and validated full-history recovery. Three
  depletion events were recovered; 133,555 live roots passed the invariant checks.
  The [incomplete attempt without recovery](warehouse/attempt-without-recovery/ATTEMPT-WITHOUT-RECOVERY.md)
  retained 1,213 statuses (one support failure); no selected subset enters the
  final comparison. [Recovery validation](warehouse/recovery-validation/METHOD.md)
  documents 12 additional checks and the low-ESS limitation.
- [Warehouse historical reanalysis](warehouse/historical-reanalysis/RESULTS.md)
  preserves historical outcomes, uses seed-clustered risk differences, and
  reproduces the separate posterior spread and accuracy statistics. It is
  not a corrected-filter experiment.

The `known-c` controller receives C once and reconstructs crack length from
A0 and its action history, including the operating block after repair. It
receives no current-state truth and does not roughen C. The original root
parameter substitutions retain their labels, but are not conditional oracles.

The full crack planner schedules 288 nominal leaf rollouts per decision,
plain OLF 32, and OLF-cm 288 (`n_leaf=72`). Actual rollout starts, transition
evaluations and decision seconds are logged. Equal nominal counts do not
imply equal wall time or estimator variance. Fully observed leaf rollouts
remain unchanged.

Survival conditioning uses only the observed continuation flag. Log weights
avoid sensor-likelihood underflow. Unsupported survival throws an explicit
failure. With validated recovery enabled, prior proposals replay the entire
observed history, reject every contradicted survival event, and weight every
sensor reading. An unrecovered episode stops and retains its partial trace and
status; no partial return is treated as a completed outcome. The analyzer rejects
missing, duplicate, unsupported, or numerically failed corrected runs.

For corrected crack returns, only planner − CE-mean and planner − OLF-cm are
primary: positive mean and Holm-adjusted two-sided paired-t p < 0.05 are both
required. All other contrasts are exploratory. Per-seed replicate averages
are the statistical units for return and safety; the bootstrap resamples
whole seeds 20,000 times using Xoshiro(1). Exact rate intervals and McNemar
summaries are per replicate. A zero-event arm remains zero throughout the bootstrap, which cannot bound its
unseen risk; per-replicate exact rate intervals are retained.

Reproduction commands (from repository root; temporary writable Julia depot):

```sh
export JULIA_DEPOT_PATH=/tmp/claims-fix-depot:/home/ven-k/.julia
export JULIA_NUM_THREADS=1
julia +1.12 --startup-file=no --project=WareHouse/warehouse_robots/env examples/crack_inspection/validate_corrections.jl
julia +1.12 --startup-file=no --project=WareHouse/warehouse_robots/env paper/t1t2/validate_statistics.jl
# correction_suite.jl accepts POLICY, LABEL, POLICY_SALT, FIRST, LAST and OUT.
# run_corrections.py checks the fixed preflight and refuses to overwrite results.
python3 paper/t1t2/run_corrections.py
# After a failed attempt, validated recovery and the repeated fixed preflight:
python3 paper/t1t2/rerun_with_recovery.py
CORRECTED=1 RUNS=paper/t1t2/corrected-v1/crack/runs OUT=paper/t1t2/corrected-v1/crack julia +1.12 --startup-file=no --project=WareHouse/warehouse_robots/env examples/crack_inspection/analyze.jl
```

Separate warmed decision timings and actual work counts: [TIMING.md](crack/TIMING.md).

Warehouse recovery suite and restart commands:

```sh
python3 paper/t1t2/restart_warehouse_with_recovery.py
# After an infrastructure interruption, retain all finished chunks (including
# failures), archive partial chunks, and resume under identical source hashes:
python3 paper/t1t2/resume_warehouse_corrections.py
python3 paper/t1t2/summarize_warehouse_corrections.py
CORRECTED=1 PLOT=1 GKSwstype=100 RUNS=paper/t1t2/corrected-v1/warehouse/runs OUT=paper/t1t2/corrected-v1/warehouse julia +1.12 --startup-file=no --project=WareHouse/warehouse_robots/env WareHouse/warehouse_robots/analyze.jl
```

The exact experiment sources remain immutable under each `source-at-launch/`.
After the runs, a few full-line comments were corrected without changing any
executable line; [the before/after hashes](post_run_comment_edits.json) record
those editorial-only changes. Analysis versions and generated artifact hashes
are recorded separately in each `analysis_manifest.json`.
