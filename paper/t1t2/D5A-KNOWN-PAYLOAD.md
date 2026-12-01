# D5a warehouse known-payload experiment

Exploratory, on development seeds. Compare the corrected warehouse planner with the same planner told the true payload before its first decision. The signed contrast is known-payload minus planner. Report either sign. With an approximate planner, this measures the change in achieved return from revealing payload. An improvement is an empirical reference point for this configuration.

## Implement and validate

1. In `WareHouse/warehouse_robots/`, register a separate `known-payload` arm in `run.jl` using the full-belief planner. The existing `payload-oracle` changes only the input to a decision after filtering. Use the corrected survival-aware entry point `recovery_suite.jl`. Check the current driver, filter, recovery and planner against the archived sources in `paper/t1t2/corrected-v1/warehouse/source-at-launch/` before reusing the archived planner outcomes.
2. At episode start, reveal only `s0.mp`. Draw the remaining particle fields from the initial-state distribution conditional on that mass using the policy RNG. Verify the initial prior factorization in `model.jl`. Keep mass fixed in prediction, resampling and roughening. Preserve the existing mover uncertainty, lidar updates, mover roughening and rejuvenation. In `recovery.jl`, draw full-history replay proposals from that same conditional prior.
3. Smoke-test initialization, a normal update and a forced recovery. Assert every particle's payload equals the supplied value after each path, live decisions have zero terminal mass, and the mover starts with spread. Replay at least one archived ordinary planner episode with the matching salt and compare initial hidden values, actions and return.

## Run

Use the corrected one-mover settings, 60 particles, depth 2, 6 observation samples, 24 leaf samples, rollout horizon 20. Use environment seeds 20260809 + (1 through 200) and the three policy salts below. This gives 600 episodes, split into chunks 1–50, 51–100, 101–150 and 151–200 for each salt. Create a new output directory such as `paper/t1t2/known-payload-v1/` for the plan, source hashes, environment, runs and results. Record the exact implementation and analysis settings before the full batch.

| Label | POLICY_SALT |
|---|---|
| known-payload | 0 |
| known-payload-r2 | 11400714819323198485 |
| known-payload-r3 | 13787848793156543929 |

After registering and validating the arm, the first chunk can be launched from the repository root with

```sh
OUT="$PWD/paper/t1t2/known-payload-v1/runs" POLICY=known-payload LABEL=known-payload \
  POLICY_SALT=0 FIRST=1 LAST=50 K_MOVERS=1 JULIA_NUM_THREADS=1 \
  julia +1.12 --startup-file=no --project=WareHouse/warehouse_robots/env \
  WareHouse/warehouse_robots/recovery_suite.jl
```

For each remaining chunk change FIRST and LAST. For each replicate change LABEL and POLICY_SALT together. The runner writes a status row per attempted episode. Check all 600 unique seed/replicate statuses and inspect any failure before computing a comparison. The archived planner averaged about 11 seconds per episode, suggesting roughly 110 single-worker minutes for simulation, plus startup and validation. Measure one chunk before scheduling the rest.

## Analyze and hand back

Match the new episodes to the three ordinary planner replicates in `corrected-v1/warehouse/runs/` by seed index and salt. Verify that environment seed, initial payload, mover position and speed command match each pair. Average the three paired differences within each seed. Report mean paired discounted-return difference with the suite's 95% Student-t interval across 200 seeds, and collision-risk difference in percentage points with its whole-seed bootstrap interval (20,000 resamples, Xoshiro seed 1). Include descriptive collision counts per replicate, completion and recovery counts, and the payload and survival checks. Link the generated results for §6. An interval spanning zero leaves the effect unresolved at this budget.

The completed §6 experiment includes all 600 matched episodes. [Results and intervals](known-payload-v1/RESULTS.md) · [Run settings and source hashes](known-payload-v1/manifest.json) · [Analysis provenance](known-payload-v1/analysis_manifest.json)
