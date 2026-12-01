# Warehouse D5a · known payload

This exploratory development-seed experiment estimates the change in the warehouse planner's achieved discounted return when it learns the true payload mass before its first action. We will report the signed effect in either direction.

## Experiment

The `known-payload` arm uses the ordinary corrected survival-aware planner with its full belief, observation branching, state-conditioned leaves, 60 particles, depth 2, 6 observation samples, 24 leaf samples, and a 20-block rollout horizon. There is one mover, a maximum of 60 half-second blocks, and a discount of 0.98 per block.

The initial prior draws payload independently of the mover's command and arrival time. The environment and policy use separate Xoshiro streams. The policy draws its ordinary prior particles and replaces only their mass with the revealed value. This preserves the exact conditional prior and the same initial mover draws as for the paired ordinary planner. Each prediction starts with that fixed mass. Roughening consumes the ordinary mass-jitter draw to preserve the order of mover draws and applies only mover jitter. Resampling, lidar rejuvenation, and full-history survival recovery preserve the revealed mass. Recovery fixes mass in every prior proposal before replaying the actions, survival observations and sensor likelihoods. The corrected replay uses 512 surviving candidates and caps proposal draws at 100,000. Every known-arm live root, filter prediction, completed update and recovery checks particle-level mass equality. The existing suite also checks terminal mass before each live decision.

The 200 environment seeds are 20260809 plus indices 1–200. For each of the following replicates run indices 1–50, 51–100, 101–150, and 151–200. Each worker uses one Julia compute thread. The environment reset and RNG, planner budget, sensor model, dynamics and reward are shared with the archived planner.

| Known-payload label | Archived planner label | Policy salt |
|---|---|---:|
| known-payload | planner | 0 |
| known-payload-r2 | planner-r2 | 11400714819323198485 |
| known-payload-r3 | planner-r3 | 13787848793156543929 |

## Pairing and estimates

Require one complete status and one outcome for each of the 600 seed–salt combinations in each arm. Match environment seed, initial mass, mover position, and mover command at the CSV precision. Inspect failures before computing contrasts. For each seed, average its three within-salt differences (known payload minus ordinary planner). Report the mean of these 200 independent seed summaries. Use the suite's two-sided 95% Student-t interval (199 degrees of freedom) for the return difference. Express the collision indicator difference in percentage points and use the suite's percentile bootstrap interval, resampling 200 entire seed summaries with replacement 20,000 times with Julia Xoshiro(1). Report per-replicate collision counts, completion, recovery and live-root survival checks. An interval spanning zero leaves that effect unresolved at this budget.

## Archive compatibility

Before implementation the current model, filter, recovery, recovery driver, and pinned environment Project and Manifest matched the archived files byte for byte. The runner had gained additional planner registrations. The planner had gained an optional sensor-limited leaf, with the original rollout expression retained on the default state-leaf branch. Repository bridge code and generated warehouse physics match the archived baseline commit. The pre-implementation diff covers all eight files compared. The preflight also runs the ordinary planner on archived seed 20260810 with salt 0 and compares its initial hidden fields, action sequence and discounted return at the archive's ten-significant-digit precision.

## Reproduction

From the repository root, use Julia 1.12.6 with `WareHouse/warehouse_robots/env` and a depot containing the Manifest packages. Set `JULIA_BIN` to that executable. The launcher sets the worker, planner and seed settings and verifies completed chunks. The pilot runs the first 50 episodes. The second launch uses its measured duration and the currently available host capacity for the remaining eleven chunks. Source hashes, local package source, environment files, archived comparator hashes and execution settings are recorded in the launch manifest and snapshot.

```sh
JULIA_NUM_THREADS=1 POLICY_SALT=0 K_MOVERS=1 "$JULIA_BIN" --startup-file=no --project=WareHouse/warehouse_robots/env WareHouse/warehouse_robots/validate_known_payload.jl
python3 paper/t1t2/known-payload-v1/run.py pilot
python3 paper/t1t2/known-payload-v1/run.py remaining
PLOT=0 JULIA_NUM_THREADS=1 "$JULIA_BIN" --startup-file=no --project=WareHouse/warehouse_robots/env paper/t1t2/known-payload-v1/analyze.jl
```

The runner writes into a fresh output directory when `D5A_OUT` is set. The analyzer reads its runs and writes results there. The archived planner comparison always comes from `corrected-v1/warehouse`.
