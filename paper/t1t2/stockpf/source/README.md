# The warehouse decision system on stock POMDPs.jl components (n = 200, paired)

Run 2026-11-25 on demeter2 to answer the review point that the warehouse's headline result came
from a hand-written planner and filter, not from the POMDPs.jl stack the paper claims to serve.
Tables: [RESULTS.md](RESULTS.md) (generated; do not edit by hand).

## What runs

- **Planner:** POMCPOW 0.3.11, the configuration of the interop matrix and of paper A's `pomcpow`
  row: 1000 tree queries, `max_depth = 10` blocks, `MaxUCB(10)`, `k_observation = 4`,
  `alpha_observation = 0.25`, random rollouts; on `AllSamplesTerminal` the default action is
  `:slow` (paper A's fallback).
- **Filter:** ParticleFilters 0.6.1 `BootstrapFilter(pomdp, 60; postprocess)`. The postprocess
  (`WarehousePostprocess` in `run_stockpf.jl`, ~40 lines plus `roughen` from
  `WareHouse/warehouse_robots/filter.jl`) does three things: roughens the hidden constants as the
  warehouse filter does (payload +1.2 kg sd, speed command ×exp(0.02 ε), mover position 0.03 m),
  redraws the mover's position from a visible lidar reading more than 3σ away (the warehouse
  filter's rejuvenation), and gives zero weight to particles that are terminal while the real
  episode continues. Jittered particles are reweighted by the reading.
- **Physics:** every call goes through DecisionSystems' `transition`: the environment step, the
  filter's prediction, POMCPOW's generative model.
- **Setups:** `slow-zone` (tuned rule, R = 3 m, θ = 4 m), `pf-pomcpow` (above, unpooled),
  `pf-pomcpow-pool` (same, `DecisionPOMDP(...; pool = 1)` for planner and filter),
  `pf-pomcpow-raw` (stock filter, no postprocess).

## Pairing with paper A

Seeds `SEED + 1 … SEED + 200`, `SEED = 20260809`; environment stream `Xoshiro(seed)`, policy stream
`Xoshiro(seed ⊻ 0x5deece66d)`; the episode loop copies paper A's `run_episode`
(`~/.julia/dev/DecisionSystems-t1-t2.jl/WareHouse/warehouse_robots/run.jl`). `model.jl` is
byte-identical between the two checkouts. Check: the `slow-zone` rerun matches paper A's per-seed
return, action string and payload on 200 of 200 seeds, so paired differences against paper A's
rows (`planner`, `pomcpow`) are valid.

## Stock-filter failures and how they are recorded

Without the postprocess, the stock filter (a) throws `all weights are zero` or `all states in the
particle collection were terminal` on some updates, and (b) sometimes returns a belief whose
weights are all zero, which POMCPOW cannot sample. The first full run crashed on three workers
(files in `runs/superseded/`). The final rule, applied to every setup: a refused or zero-weight
update is counted (`n_filter_error`) and the previous belief is kept. All 200 `pf-pomcpow-raw`
episodes were rerun under that rule (`*_raw3.csv`); the other setups never triggered it.

## Environment and commands

Julia 1.12.6 (`~/.julia/juliaup-depots/juliahub.com/juliaup2/juliaup/julia-1.12.6+0.x64.linux.gnu`),
depot `JULIA_DEPOT_PATH="$TMPDIR/jldepot_wh:$HOME/.julia"`, project = paper A's `env-pomcpow`
(SciMLBase 3.45.0, ModelingToolkit 11.38.2, OrdinaryDiffEq 7.3.0, POMCPOW 0.3.11, ParticleFilters
0.6.1) with `DecisionSystems` and `WareHouse` repointed to this checkout (with the integrator pool).
48 single-threaded worker processes, one policy each (round-robin split), on a 64-core machine
shared with other users: decision times are under that load.

    POLICIES=slow-zone,pf-pomcpow,pf-pomcpow-pool,pf-pomcpow-raw FIRST=1 LAST=200 \
      WORKER=$w WORKERS=48 OUT=paper/stockpf/runs \
      julia --startup-file=no --project=<env> paper/stockpf/run_stockpf.jl      # w = 1..48
    RUNS=paper/stockpf/runs julia --startup-file=no --project=<env> \
      paper/stockpf/analyze_stockpf.jl > paper/stockpf/RESULTS.md

Wall time: 3 min 15 s for the 800 episodes on 48 workers (about 90 s of it loading the model).

## Numbers not in RESULTS.md (computed from the same CSVs)

- `pf-pomcpow-raw`: final payload belief has a median of 1 distinct value among 60 particles
  (≤ 3 in all 200 episodes); 21 refused updates in 3 episodes; 11 `AllSamplesTerminal` fallbacks
  in 3 episodes; mean |posterior mean − true payload| at episode end 2.04 kg.
- `pf-pomcpow`: median 60 distinct payload values, median final sd 3.76 kg, mean |error| 1.91 kg;
  no refused updates, no fallbacks.
- Roughening and rejuvenation were switched off together in `pf-pomcpow-raw`; their separate
  effects are not measured.
