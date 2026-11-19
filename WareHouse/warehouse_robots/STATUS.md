# Handoff — warehouse_robots demo

State of play, the non-obvious decisions, and what's next. Static facts
(interface contract, file roles) live in [SPEC.md](SPEC.md) and
[README.md](README.md); this is the "what's going on / what's next".

## Bottom line: running on the real Dyad physics, and the planner wins — but not yet significantly

60 paired episodes, γ=0.98, horizon 60 blocks, **Dyad-compiled physics**:

```
policy                          return  coll%  goal%  stops  blocks
run-fast                          2.66    15%    85%    0.0    19.2
slow-zone+stop (tuned R=3, θ=4)   7.38     0%   100%    5.8    29.6
belief-planner                    8.10     3%    97%    1.5    22.1
paired planner − slow-zone: +0.73 ± 2.24 (95% CI), planner wins 58/60
```

The story: the planner matches the incumbent on throughput-adjusted return while
stopping **4× less** (1.5 vs 5.8) and finishing **25% sooner** (22.1 vs 29.6
blocks), because it slows only when its belief says the occluded mover is a
genuine threat rather than on a blanket schedule.

**What can and cannot be claimed from this table.** The stops and blocks
advantages are large and robust — quote those. The return difference is *not*
significant (+0.73 ± 2.24): two collisions at −60 dominate the variance.

And be careful with the collision comparison, which an earlier version of this
file overstated. 2 of 60 gives a 95% interval of roughly **1%–11%**; the
incumbent's 0 of 60 only bounds its rate below ~5%. Comparing 0/60 with 2/60 is
nowhere near significant (Fisher exact p ≈ 0.5). "The planner collides where the
incumbent doesn't" is NOT supported by this data — it is two draws from rates
these 60 episodes cannot distinguish. Nothing about collision rates is resolvable
at n=60.

**Is 3% even wrong?** Under the reward as specified, arguably not. The planner
maximizes expected discounted return and it wins on that measure; `C_COLL = 60`
prices a collision at 15 goal bonuses (~60 m of progress), and at that price
trading 3% collision for 7.5 fewer blocks and 4.3 fewer stops is *correct*
behaviour, which makes the incumbent's 0% over-conservative. Any claim that the
planner is "not safe enough" is a claim that the reward is mis-specified, not that
the planner is broken. `C_COLL = 60` was chosen for demo calibration, not from a
domain argument about warehouses — settling that is a modelling decision and the
first thing to do (see "What's next").

run-fast's 15% collision rate sits in the 15–30% band the demo needs (see
"Calibration" below), so the geometry did not need retuning after the physics
swap.

## What changed this session

### 1. The previous headline result was an artifact (fixed)

The last handoff reported the planner winning 9.61 vs 7.38 at 0% collision,
"paired-significant, 20/20". **The comparison was not paired.**
`reset!(::BeliefPlanner)` draws `n_particles` states from the same RNG that
`run_episode` then uses for the episode's initial state, so the planner ran a
*different episode* than the baselines at the same seed. Observed directly at
seed 20260810:

```
RunFast        sm=4.5938 vc=0.7308 mp=79.427
SlowZoneStop   sm=4.5938 vc=0.7308 mp=79.427
BeliefPlanner  sm=4.1676 vc=0.7381 mp=23.672   <- different episode
```

Fixed in [run.jl](run.jl): `rng` drives the environment (initial state,
transitions, observation noise), `prng = policy_seed(seed)` drives policy
internals. With that fix alone the planner *lost*: 3.16 return at 13% collision.

### 2. The real bug: the particle filter diverged (fixed — this was the big one)

[diagnostics.jl](diagnostics.jl) dumps per-block Q-values next to the true
state. On a colliding episode it showed the mover **visible and being measured
with 0.2 m noise** while the belief stayed ~2 m behind it:

```
  t     sm   vis  E[sm] |  Q fast  Q slow  Q stop
5.5  10.27   yes   8.32 |    3.87    0.89    0.91   fast
6.0  10.77   yes   8.77 |    6.20    2.21    3.12   fast
7.0  11.78   yes  10.28 |    6.01    5.52    5.51   fast  -> COLLISION
```

Mechanism: while the mover is occluded nothing constrains its position beyond
the prior dynamics, so the cloud drifts. When line of sight opens, a reading 10σ
from every particle scores the **`FP_DENS` floor uniformly** — so reweighting
cannot correct it, and resampling only duplicates particles already in the wrong
place. The belief stayed wrong for the rest of the episode and the planner never
priced the collision. `FP_DENS` was the previous handoff's fix for filter
*collapse*; it turned collapse into silent *divergence*.

Fix: `rejuvenate!` in [filter.jl](filter.jl). A visible lidar reading is
near-exact information about the mover's position, so particles further than
`REJUV_GATE = 3σ` from it are **redrawn from the reading** (with widened `vc`
jitter so subsequent readings can re-identify its speed). This is an
observation-conditioned proposal rather than a bootstrap one — the redrawn
weights are approximate, which is the standard regularized-PF trade. Collision
rate 13% → 3%.

Keep both mechanisms: `FP_DENS` stops collapse at the visibility boundary,
rejuvenation stops divergence. Removing either reintroduces its failure.

### 3. Planner search budget re-tuned (n_obs 3 → 6, n_leaf 6 → 24)

Under the *diverging* filter, more search made things strictly worse
(depth=3 → 20% collision), which is why these were originally set low. That
finding was an artifact of the broken belief. With the filter fixed the ordering
inverts — more observation branches remove the last collisions:

```
depth=2 n_leaf=6  n_obs=3    return 8.50  coll 2%   0.6 s/ep   (old default)
depth=2 n_leaf=24 n_obs=3    return 8.42  coll 2%   1.5 s/ep
depth=2 n_leaf=24 n_obs=6    return 9.72  coll 0%   2.9 s/ep   (new default)
depth=3 n_leaf=12 n_obs=3    return 9.70  coll 0%   7.5 s/ep
```

(40 episodes, placeholder physics.) `n_obs=6` buys what depth=3 buys at 2.6× less
cost, so it is the new default. The residual failure it fixes is a **one-block
dither**: the planner correctly picks `:stop` when the mover appears, flips back
to `:fast` the next block, and races it to the crossing — losing by 0.26 m.

### 4. Physics swapped to the Dyad model

`model.jl`'s `§ PLACEHOLDER PHYSICS` block is gone; the POMDP is built on
`mtkcompile(WareHouse.Floor())`. Two things are load-bearing:

- **`mtkcompile` reorders the unknowns.** The compiled order is
  `(mover.xi, mover.v_cmd, mover.v, mover.s, ego.xi, ego.v, ego.s, ego.m_payload)`
  — *not* the order SPEC.md lists. `IU` in `model.jl` maps short decision-layer
  names to compiled positions, and `state_from_u` is the only function that
  touches a raw `u`. `filter.jl` and `animate.jl` now go through those helpers
  and know nothing about the layout.
- **The prototype needs `build_initializeprob = false`** and an explicit
  operating point. Otherwise MTK attaches initialization that rederives `u0`
  from `Initial(x)` parameters inside `p`, and since the bridge remakes with a
  *copy of the prototype's* `p`, that silently overwrites every `u0` the filter
  passes in. DyadAgent documented this in the `Floor` docstring; it is the single
  easiest way to break the bridge silently.

**Performance trap worth knowing:** passing a symbolic pair to remake
(`p = [SYS.ego.v_ref => v]`) re-resolves the symbol every call — **346 µs per
block**, 12× the solve itself and 7× over SPEC §5's budget. `model.jl` instead
builds one `MTKParameters` object per action once (`P_BY_ACTION`), giving
**29.7 µs** — inside the budget.

Do *not* compare that 29.7 µs to the 44.8 µs the previous handoff recorded for
the placeholder: those were measured on different machines. The same-hardware
comparison is the episode time, 3.0 s → 11.0 s, i.e. MTK's generated RHS costs
roughly 3.7× more per block than the hand-written one did (~8 µs → ~30 µs on
this box). The Dyad physics is slower; it is fast enough.

Acceptance re-verified against SPEC §6 after the swap: braking 0.75 m empty →
1.88 m at 90 kg (targets 0.6–1.0 / 1.7–2.4), monotone in payload, speed tracking
within 5% at 1.20 s (target ≤1.5 s).

Worth knowing: **the placeholder was out of spec on exactly the quantity the demo
turns on.** It braked in 0.58 m empty and 1.46 m at 90 kg against targets of
0.6–1.0 and 1.7–2.4 — undershooting both bands by ~20%, so the ego could stop
shorter than the scenario was designed to allow. The Dyad model lands mid-band on
both, which is why the swap cost ~0.4 m of stopping margin and turned 0%
collisions into 3%. The scenario got harder, the planner did not get worse.
Neither model has been checked against data from a real AMR, so "more accurate"
here means conformance to SPEC §6 and structural fidelity (real armature
resistance, back-EMF, gear ratio and a traction limit that *emerges* rather than
being asserted), not demonstrated physical accuracy.

### 5. Library compat had to move

DecisionSystems declared `SciMLBase = "2.143.0"` / `ModelingToolkit = "10"`, but
WareHouse resolves SciMLBase 3.45 / MTK 11.38 — the two halves could not share a
session. [Project.toml](../../Project.toml) now allows `"2.143.0, 3"`,
`"10, 11"`, `"6.108.0, 7"`. **All 100 DecisionSystems tests pass** under the new
versions. One deprecation is now emitted on every block
(`u_modified!` → `derivative_discontinuity!`, from `src/actions.jl:24`,
`src/simulate_step.jl:20`, `src/pool.jl:60`); it is left alone because compat
still permits SciMLBase 2.x, where the replacement does not exist. Worth a
version-conditional shim if the 2.x support is dropped.

### 6. K > 1 movers: infrastructure done, planner not yet up to it

`K_MOVERS` (env var, default 1) now runs the whole demo with K parallel west→east
lanes, `LANE_DY = 1.6` m apart, the ego crossing each in turn. Separate lanes
rather than a convoy on one track because the physics has no robot-robot
interaction (SPEC §3) — movers sharing a track would drive through each other.
The rack still occludes the western approach to *every* lane, so the
value-of-information story is unchanged. Generalized: `IU`/`state_to_u0`/
`state_from_u` (per-mover index tuples), `collided`/`visible`/`cross_dist`
(per lane), `FloorObs` (one lidar channel per mover, product likelihood),
`Particle` (`NTuple{K}` mover fields), `roughen`/`rejuvenate!` (per-lane gating),
`SlowZoneStop` (per-lane memory, one ring per lane), `rollout_action`, and the
animation (lane tracks, per-lane belief clouds and sight lines).

**K = 1 is bit-identical after the refactor** — the 60-episode table above
reproduced exactly, which is the regression test that matters. `draw_mover`
consumes the RNG in the same order as the old inline draw, and every per-lane
formula reduces to the old one at `lane_y(1) = 0`.

Physics for K > 1 composes the *Dyad-authored* `Robot`/`ScriptedRobot` components
in Julia (16 unknowns at K=3, exactly as `Floor3`'s docstring predicts) rather
than using `WareHouse.Floor3`, which cannot be generated on this machine (see
below). Only the wiring is Julia's.

**The planner does not yet handle K=3** (5 episodes, so indicative only):

```
run-fast                      return -39.13  coll 100%              15.6 blocks
slow-zone+stop (R=3, θ=0)     return   8.21  coll   0%   4.6 stops  36.0 blocks
belief-planner                return  -8.82  coll  40%   2.6 stops  24.6 blocks
```

It is much faster than the incumbent (24.6 vs 36.0 blocks) and much less safe.
Three sequential crossings span `se ∈ [10, 13.2]`, but depth 2 is 1 s ≈ 1.6 m of
lookahead — the planner effectively sees only the next lane and leaves the rest
to `rollout_action`. Expect this to be a search-budget/horizon problem (the K=1
lesson was the same shape once the filter was honest), but it needs its own
sweep. Also note run-fast at 100% collision is far outside the 15–30% band the
K=1 scenario is calibrated to, so a K=3 demo would want its own geometry
calibration.

## Animation (the talk's visual criterion)

[animate.jl](animate.jl) renders a three-panel same-episode split screen into
`figures/`: no-caution / tuned incumbent / belief planner, one seed. Each panel
is a top-down floor with both tracks, the rack, **the wedge the rack hides from
the ego**, the ego's stopping distance drawn ahead of it as a bar, and a trail
with one dot per decision block (dot spacing reads as speed, so the incumbent's
slow zone shows up as a bunched stretch of track). The planner panel adds its
belief over the occluded mover as a particle cloud smeared along the hidden
track section, collapsing when line of sight opens.

Seed 20260811 (70 kg payload) puts all three outcomes on one screen:

```
No caution — always fast                    return -40.31  COLLISION  0 stops   7.5 s
Tuned incumbent — slow zone R=3 m           return   6.68  goal       7 stops  16.0 s
Belief-space planner                        return   9.93  goal       1 stops  11.0 s
```

This seed is one of the 58/60 the planner wins. Consider also showing one of the
two it loses — the talk is more honest with it, and the loss is interesting (it
races the mover rather than failing to see it).

## Environment (read before running anything)

- **Use `julia +1.12`, not the default `dyad-*` channel.** The Dyad channels'
  sysimage pins SciMLBase 3.24 / OrdinaryDiffEqCore 4.4 and *overrides* the
  project Manifest, failing to precompile with
  `expected UnionAll, got Type{OrdinaryDiffEqCore.OrdinaryDiffEqAdaptiveImplicitAlgorithm}`.
  `Pkg.update()` cannot fix it: the registry offers only the sysimage's
  SciMLBase, which the project's compat excludes.
- **WareHouse's Manifest was regenerated against the stock depot.** Its original
  Manifest pinned `NonlinearSolveBase 2.33.0`, which exists only inside the Dyad
  channels' separate depot (`~/.julia/juliaup-depots/juliahub.com`), so it could
  not be instantiated under stock Julia. Re-resolving produced a working set
  (SciMLBase 3.45, MTK 11.38). The Manifest is gitignored, so this is
  reproducible, not a commitment.
- **The demo owns its environment** (`env/`), dev-linking both packages. It is
  the only place DecisionSystems and WareHouse meet.
- The box is shared and heavily contended (a dozen-plus other users' Julia
  processes pinned near 100% CPU for months). Wall-clock timings are unreliable;
  return/collision statistics are not, being deterministic given seeds.

## The Dyad compiler on this machine is older than the model

`dyad/WarehouseRobot.dyad` now also declares a **`Floor3`** component (K = 3
scripted movers, SPEC §3's stretch goal). It is NOT in `generated/` — the CLI
available here (`DyadLangArtifacts`' bundled `dyad-cli.js`) parses an older
grammar and rejects `variable s::Real = initial 0.0`, which the kernel 3.3.0
compiler that produced `generated/` accepts.

Two consequences:

1. **Regenerate `generated/` with the 3.3.0 compiler** (DyadAgent's toolchain)
   to get `WareHouse.Floor3`. Until then `Floor3` is source-only.
2. **Do not run the bundled CLI against this project.** It partially rewrote
   `generated/` (the index files and the `hello.dyad` outputs) before failing,
   and a concurrent Julia precompile picked up the half-written state and cached
   a broken `WareHouse`. The physics survived — the SPEC §6 acceptance numbers
   above were re-measured afterwards and still hold — but it is an easy way to
   lose an afternoon.

## Calibration decisions that are load-bearing (do not revert)

1. **Arrival-time prior, not position prior** (`model.jl`, `INITIAL_STATE`). The
   mover's start is drawn through its *crossing arrival time*, concentrated
   around the ego's own unmitigated crossing time. A uniform-position prior put
   the mover in conflict too rarely (~a few %), so `run-fast` blasted through and
   nothing could beat it. **If you retune geometry/speeds, re-check that
   run-fast's collision rate stays in 15–30%** — currently 15%, at the bottom.
2. **Softened observation likelihood** (`model.jl`, `FloorObs`). `P_DETECT =
   0.95` and the `FP_DENS` likelihood floor. Hard zeros collapse the filter at
   the visibility boundary. But see §2 above — `FP_DENS` alone causes divergence;
   it only works paired with rejuvenation.
3. **The mover starts in cruise**, `xm = cruise_xi(vc)`, where `cruise_xi` reads
   `c0/c1/v_eps/KI` from the *compiled system's own parameters* so it cannot
   drift from the Dyad model's resistance law.

## What's next (priority order)

1. **Decide what a collision costs — this is a modelling decision, not tuning.**
   `C_COLL = 60` was picked to make the demo have a point, not from any argument
   about real warehouses, and it is what makes a 3% collision rate *rational*
   (see "Is 3% even wrong?" above). Make the domain argument first: how many
   seconds of delay is one collision worth? Everything downstream — whether the
   planner needs fixing at all, and what "safe enough" means — follows from that
   number. Needs no compute. If `C_COLL` changes, **re-tune the incumbent on the
   same reward**; it is grid-tuned per reward and a steelmanned incumbent is the
   whole point of the comparison.
2. **Then re-measure at 150+ episodes.** Collision rates are not resolvable at
   n=60 (1%–11% interval on 2/60), so no amount of tuning against that number is
   meaningful. Do this before concluding anything about safety, not after.
3. **Only then** ask whether the planner needs more horizon. The observed failure
   is a *race*, not a perception error (§2's filter fix holds), so more lookahead
   is the third thing to try, not the first.
4. **Re-pick the talk's seed.** 20260811 is one of the 58/60 the planner wins, so
   it flatters it. Consider showing one it loses too — the loss is interesting
   (it races the mover rather than failing to see it).
5. **Make the planner work at K=3** (`K_MOVERS=3`). The decision layer already
   generalizes (§6) and the incumbent handles it at 0% collision; the planner
   collides 40% (5 episodes, so indicative only — same caveat as above about
   small-sample collision rates). Start with depth/`n_obs`/`roll_h` — 1 s of
   lookahead cannot plan through three crossings 1.6 m apart — then recalibrate
   the geometry so run-fast lands back in the 15–30% band instead of 100%.
6. **Regenerate `generated/`** with DyadAgent's 3.3.0 compiler so
   `WareHouse.Floor3` exists. Blocks nothing (K>1 composes the same Dyad
   components in Julia) but puts the composition where SPEC §3 says it belongs.
7. **First-class hidden parameters in DecisionSystems.** `ego.m_payload` and
   `mover.v_cmd` are still smuggled as `der=0` states because the bridge freezes
   `p` every transition (SPEC §4.2), which costs two extra unknowns per robot and
   forced the `mdot_payload`/`vdot_cmd` parameter trick in the Dyad source.
   *2026-10-26:* DecisionSystems now has `hidden = [sys.ego.m_payload, …]`
   (parameters written per transition; `docs/decisions/0001-hidden-unknowns-api.md`).
   Migrating this demo is deliberately NOT done: the compiled system would go
   8 → 6 unknowns and every number above would need re-measuring. The pool now
   supports MTK models too (`pool=` on `build_pomdp()`: 28 → 11 µs per block,
   `paper/perf-pool-mtk.md`) — also not switched on here for the same reason.

## Gotchas

- Threaded ensemble propagation only engages at `nthreads()>1 && n≥16`
  (`filter.jl`). On this contended box `-t auto` made things slower, not faster.
  Planner leaf rollouts are serial (Amdahl, per the crack demo).
- `diagnostics.jl` had a Julia soft-scope bug (top-level `s = sp` in a `for`
  loop makes `s` local); it is wrapped in a function now. Worth remembering for
  any new top-level script here.
