# Warehouse robots at an occluded crossing

Talk demo: an ego robot crosses an intersection where a storage rack hides
cross-traffic. Every 0.5 s it picks a speed setpoint (`:fast`/`:slow`/`:stop`);
braking is motor-limited physics whose stopping distance depends on a hidden
payload mass, and the occluded mover's position/speed are hidden until line of
sight clears the rack. A belief-space planner (particle filter + sparse
lookahead) is benchmarked against a tuned slow-zone-plus-reactive-stop
incumbent. Value of information here is *slowing down to see*.

## Status

See [STATUS.md](STATUS.md) for the live handoff (current numbers, the
calibration and debugging history, next steps).

- **Physics: the real Dyad model.** `model.jl` builds the POMDP on the compiled
  `WareHouse.Floor` system from [`../dyad/WarehouseRobot.dyad`](../dyad/WarehouseRobot.dyad)
  — DC-motor drive, PI speed controller with smooth torque saturation, smooth
  rolling/viscous resistance, `der(s) = v` kinematics. Meets every SPEC.md §6
  target: braking from 1.6 m/s is 0.75 m empty → 1.88 m at 90 kg (monotone),
  speed tracking within 5% in 1.20 s, one 0.5 s block solve in 29.7 µs.
- **Decision layer: the planner wins.** On 60 paired episodes it returns 8.10
  against the tuned incumbent's 7.38, with 4× fewer stops (1.5 vs 5.8) and 25%
  fewer blocks (22.1 vs 29.6), winning 58/60. Two caveats: it still collides in
  3% of episodes where the incumbent collides in 0%, and because those two
  collisions dominate the variance the paired difference (+0.73 ± 2.24) is *not*
  significant at 60 episodes.
- **Animation for the talk: built.** Three-panel same-episode split screen in
  `figures/`.

## Run it

Everything runs in the demo environment `env/`, which dev-links both
DecisionSystems (the repo root) and WareHouse (the Dyad project) — the demo is
the only place the two meet, so it owns the environment rather than either
package.

Use the **stock Julia 1.12 channel**. The default `dyad-*` channels ship a
sysimage that pins SciMLBase/OrdinaryDiffEqCore and overrides the resolved
Manifest, which then fails to precompile; see STATUS.md.

```
# from the DecisionSystems.jl repo root:
julia +1.12 --project=WareHouse/warehouse_robots/env WareHouse/warehouse_robots/run.jl
EPISODES=20 julia +1.12 --project=WareHouse/warehouse_robots/env WareHouse/warehouse_robots/run.jl
PLANNER=0  julia +1.12 --project=WareHouse/warehouse_robots/env WareHouse/warehouse_robots/run.jl
```

The planner costs ~11 s/episode on the Dyad physics (the per-block solve is
within budget; MTK's generated RHS is ~3.7× the hand-written stand-in it
replaced), so a 60-episode run takes ~11 minutes.

Animation:

```
julia +1.12 --project=WareHouse/warehouse_robots/env WareHouse/warehouse_robots/animate.jl
```

Writes `figures/crossing.{gif,mp4}` plus three stills (`_start`, `_sighted` —
the frame where line of sight opens and the belief collapses — and `_end`).
With no `SEED` set it scans seeds and picks the most talk-worthy episode: the
one where run-fast comes closest to (or hits) the mover, tie-broken toward the
heaviest payload. Knobs: `SEED`, `SCAN`, `FPS`, `PANELS` (3 or 2), `SZ_R`,
`SZ_THETA`, `OUT`.

`K_MOVERS=3` runs the SPEC §3 stretch variant: three parallel west→east lanes
1.6 m apart, all occluded by the same rack, crossed in turn. The decision layer
and the incumbent handle it (0% collision); the planner does not yet (40%) — see
STATUS.md.

```
K_MOVERS=3 julia +1.12 --project=WareHouse/warehouse_robots/env WareHouse/warehouse_robots/run.jl
```

Planner diagnostics (Q-values per block against the true state, on an episode
the planner loses):

```
EPISODES=60 julia +1.12 --project=WareHouse/warehouse_robots/env WareHouse/warehouse_robots/diagnostics.jl
```

## Files

- `SPEC.md` — Dyad model specification (DyadAgent's contract) + bridge interface
- `model.jl` — geometry, occlusion sensor, economics, the Dyad-backed
  `PhysicsModel` + `DecisionPOMDP`, and the symbolic→position map (`IU`) that
  keeps every other file independent of the compiled unknown ordering
- `filter.jl` — bootstrap particle filter with observation-driven rejuvenation,
  ensemble propagation
- `policies.jl` — baselines + belief-space sparse-lookahead planner
- `run.jl` — seeded evaluation harness, baseline tuning, results table
- `animate.jl` — three-panel same-episode animation for the talk
- `diagnostics.jl` — per-block Q-value dump on a losing episode
- `env/` — the demo's project environment (DecisionSystems + WareHouse + Plots)
- `figures/` — rendered animation and stills (generated)
