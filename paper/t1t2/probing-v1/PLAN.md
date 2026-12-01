# Warehouse probing tests for §9: plan fixed before launch

2026-11-25. In the warehouse, planner − OLF-cm (P) is unresolved, −0.11
[−0.74, 0.53] ([PAPER-A-OUTLINE.md F5, §9](../../PAPER-A-OUTLINE.md)). §9 lists
three rival explanations it cannot separate:

- (a) information arrives without a dedicated action;
- (b) a 1 s lookahead is too short to value slowing down in order to see;
- (c) fully observed leaf rollouts hand every view the hidden mover's position.

This batch tests (b) and (c). It cannot test (a), which would need a different
sensor model. Nothing here runs before the author approves this file.

## The variants (`WareHouse/warehouse_robots/policies.jl`, `run.jl`)

| Label | Change from the corrected suite | Nominal leaf rollouts per decision |
|---|---|---|
| planner-d3 | depth 3 (1.5 s lookahead) | 3·6·3·6·3 = 972 leaves × 24 = 23,328 |
| planner-olf-cm-d3 | depth 3, no observation branching, n_leaf 864 | 3·3·3 = 27 leaves × 864 = 23,328 |
| planner-sl | sensor-limited leaves, depth 2 | 54 × 24 = 1,296 |
| planner-olf-cm-sl | sensor-limited leaves, depth 2, no branching, n_leaf 144 | 9 × 144 = 1,296 |

**Sensor-limited leaves** (`leaf = :sensor`). The rollout policy acts on what
the sensor would show:
- the ego's own state, which odometry always reports;
- each mover only while the rack leaves line of sight.

An occluded mover is taken from a guess particle. That particle is drawn
independently from the same leaf belief and propagated alongside the true
particle; movers are dynamically independent of the ego (SPEC.md §3). Every
block, the guess takes the true ego fields and any in-sight mover fields.
Readings are noise-free and always detected, so the change removes only the
occluded-mover information. Each rollout block costs two transitions instead of
one.

Defaults are unchanged (`leaf = :state`, depth 2). Every other setting is as in
the corrected suite: 60 particles, n_obs 6, roll_h 20, the survival-conditioned
filter with full-history recovery (`recovery_suite.jl`).

## Declared runs

| Policies | Seeds | Salts | Episodes |
|---|---|---|---|
| planner-d3, planner-olf-cm-d3, planner-sl, planner-olf-cm-sl | 1–200 (the seeds of F5) | `0`, `11400714819323198485` (-r2), `13787848793156543929` (-r3) | 2,400 |

Chunks of 10 seeds for the depth-3 variants (120 jobs) and of 50 for the
sensor-limited ones (24 jobs). The depth-2 rows (planner, planner-olf-cm, ce-mean)
are reused from [corrected-v1/warehouse](../corrected-v1/warehouse/).

## Family and decision rule (fixed now)

- `P_sl = planner-sl − planner-olf-cm-sl`
- `P_d3 = planner-d3 − planner-olf-cm-d3`

Replicates are averaged within each seed, then the paired t-test runs over 200
seeds with a two-sided p, Holm-adjusted across these two. A contrast is
**resolved** only when its mean is positive and its Holm p < 0.05. The labels
stay *exploratory* (development seeds) even though the family is declared now.

Descriptive, no test: each variant minus its depth-2 counterpart (cost of the
change), collision risk differences (seed-clustered bootstrap, 20,000,
Xoshiro(1)), seconds per decision.

| P_sl | P_d3 | What §9 says |
|---|---|---|
| resolved | not | The fully observed leaves were hiding the value of probing: (c). |
| not | resolved | A longer lookahead finds it: (b), at 1.5 s. |
| resolved | resolved | Both contribute. |
| not | not | Neither (c) nor a 1.5 s lookahead explains it. (a) is left by elimination and remains untested. Longer horizons are not ruled out. "Unresolved" is not "absent". |

All outcomes are reported. No extension of seeds, budgets or depth after launch.

## Checks before launch

| Check | Pass condition | Result |
|---|---|---|
| Regression | With the new code, seeds 1–3 of planner, planner-olf-cm (salt 0) and planner-r2 reproduce corrected-v1 `ret` and `actions` exactly | **pass**: 9/9 episodes identical |
| Sensor view | `sensed_view(s, g)` equals the true mover fields when visible and the guess's when occluded; ego fields always true | **pass**: `WareHouse/warehouse_robots/validate_sensor_leaves.jl` (also: with guess = truth the sensor rollout equals the state rollout) |
| Smoke and timing | All four variants complete seed 1; seconds per decision recorded. **Stop and report** if planner-d3 exceeds 15 s per decision (1.7× the estimate below) | **pass**: planner-d3 8.96 s, planner-olf-cm-d3 7.47 s, planner-sl 1.06 s, planner-olf-cm-sl 1.00 s per decision |
| Cross-host (if not demeter2) | seeds 1–3 of planner reproduce corrected-v1 on the launch host | not needed: launch host is demeter2 |

Checks run 2026-11-25 on demeter2 by `paper/t1t2/precheck_d5b_s9.py`; outputs in
`precheck/` (`result.json`, logs).

## Cost

Measured in the corrected suite: planner 0.50 s per decision, OLF-cm 0.44 s,
about 22 decisions per episode.

- Sensor-limited leaves double the rollout cost. That gives about 20 s per
  episode, so ~7 CPU-hours for 1,200 episodes.
- Depth 3 is about 18× (rollouts dominate): ~9 s per decision for planner-d3,
  ~8 s for OLF-cm-d3. That is ~200 s and ~170 s per episode, so ~62 CPU-hours
  for 1,200 episodes.
- Total about 70 CPU-hours: roughly 2 hours of wall time on 40 single-threaded
  workers at `nice -n 19`, plus about 90 s of model loading per job.

Host: demeter2, launched together with ce-margin-v1 by `paper/t1t2/run_d5b_s9.py`
(crack jobs queued first). Host rules set by the author: at most 48 of our jobs
at once; yield to other load (`paper/t1t2/hostguard.py`); stop everything if
MemAvailable falls to 50 GB. Measured at about 2 GB per job.
