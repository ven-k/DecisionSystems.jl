# T1/T2 handoff — CE baseline, n=200 paired rerun, payload ablation, posterior σ

2026-11-18: open work and next steps are in [OPEN-WORK.md](OPEN-WORK.md) (supersedes §8); current numbers are in [RESULTS.md](RESULTS.md) (warehouse, n = 200, two replicates) and [crack/RESULTS.md](crack/RESULTS.md) (crack inspection, n = 200, two replicates).

State as of this handoff. Tasks are THEME-PLAN.md §1 (T1) and §2 (T2). Every number
below comes from the CSVs in `paper/t1t2/runs/` (replicate 1) unless marked pending.

## 1. Git / repo state

- Working branch: **`t1-t2-ce-voi`**, created from `main` (7c35706). Nothing committed on it.
- T3/T4 code is on `code-pool-mtk-hidden-unknowns` (64aa4b4) plus uncommitted working-tree
  files carried over unchanged (`M .gitignore, Manifest.toml, Project.toml, examples/tank.jl`;
  untracked `.github/ docs/ LICENSE CITATION.cff CONTRIBUTING.md AGENT-BRIEF.md` …). Owner:
  another repo commits those; they are here for reference only — do not commit them from here.
- Consequence of branching from `main`: `src/` is main's version (no pool×MTK, no `hidden=`).
  The warehouse env dev-links DecisionSystems at the repo root (`env/Manifest.toml`,
  `path = "../../.."`), so all runs used main's `src/`. The warehouse demo needs none of the
  T3/T4 features.
- All T1/T2 work is in untracked trees: `WareHouse/warehouse_robots/` and `paper/t1t2/`.

## 2. Environment

- Run with stock Julia: `julia +1.12 --startup-file=no --project=WareHouse/warehouse_robots/env`
  (1.12.6; SciMLBase 3.45, MTK 11.38.2). The agent's default `julia` (1.12.7-dyad) cannot load
  this env. Process startup + Floor `mtkcompile` ≈ 80 s.
- Box: 64 cores, ~500 GB RAM, shared (load ~20 from other users). Runs are single-threaded
  processes, chunked by seed range; results are deterministic per (policy, seed, salt).
- POMCPOW env (T1.4): the demo env cannot `Pkg.add` POMCPOW (resolver: OrdinaryDiffEqCore
  4.13 vs OrdinaryDiffEqDifferentiation 3.7 — same failure as `paper/interop/RESULTS.md`).
  Built by graft in a conversation-scratch dir that may not survive:
  `/tmp/dyad-agent-65843290/DecisionSystems-t1-t2.jl-c4da6639/conv_1794074303350_ivs9j3/scratch/pomcpow_env`.
  Recipe to rebuild: copy `env/Project.toml` + `env/Manifest.toml` to a new dir; rewrite the two
  dev paths to absolute (`path = "<repo>"` for DecisionSystems, `"<repo>/WareHouse"` for
  WareHouse); resolve a throwaway env with POMDPs 1.0.0, POMDPTools 1.1.0, BasicPOMCP 0.3.12,
  ParticleFilters 0.6.1, MCTS 0.5.7 + POMCPOW (gives POMCPOW 0.3.11, git-tree-sha1
  `c3f2a052403cf55a48248124b7772b6e21d0a167`, uuid `4c53ee00-974c-466f-8fa5-8dd73959bbab`);
  add `POMCPOW = "4c53ee00-…"` to the copied Project `[deps]` and its `[[deps.POMCPOW]]` entry to
  the copied Manifest. All of POMCPOW's deps already exist in the demo Manifest (Colors is 0.13.1
  there vs 0.12 in POMCPOW's compat; it loads and runs). Loading via `--project` works without
  fixing `project_hash` (do not call `Pkg.instantiate`/`resolve`).

## 3. Code changes (all in `WareHouse/warehouse_robots/`)

| file | change |
|---|---|
| `filter.jl` | `update!` now returns `(n_rejuv, resampled, ess, underflow)` (RNG draws unchanged); added `sd_mp`, `collapse_mean` (weighted mean of every field, NTuples componentwise), `collapse_map` (particle at the mode of a weighted Gaussian KDE over mp, sm, vm, vc; each standardized by weighted sd; Scott bandwidth), `with_payload(b, m)` |
| `policies.jl` | `BeliefPlanner(; view=:full)` with views `:full, :ce_mean, :ce_map, :payload_prior, :payload_oracle` — same filter, same lookahead, same budget; only the root belief handed to the search differs (`planner_belief`). `inform!(policy, s0)` hook (no-op except oracle, draws no RNG). `filter_log` per filter step. `MP_PRIOR_MEAN = 45.0` |
| `run.jl` | `run_episode` calls `inform!`, returns seed/time/mp/sm0/vc0/action string/filter log; `run_suite`/`summarize`/seed ranges; table mode gains `VIEWS=` rows. **Paired mode**: `MODE=paired POLICY=<name> FIRST= LAST= OUT= [LABEL=] [POLICY_SALT=]` writes `episodes_<label>_<a>-<b>.csv` and `filter_<label>_<a>-<b>.csv`; `POLICY=slow-zone` grid-tunes on FIRST:LAST and writes `slowzone_grid_*.csv`. `POLICY_SALT` (default 0 = all reported numbers) XORs the policy stream only |
| `analyze.jl` (new) | merges chunks, asserts identical seeds and identical (mp, sm0, vc0) per seed across policies, writes `RESULTS.md`, `paired_differences.csv`, `posterior_sigma_bands.csv`, `posterior-sigma.png`. Stats: Student-t paired CIs, 20k bootstrap, Clopper–Pearson, exact McNemar, two-proportion power. Handles `<policy>-r2` replicates (noise-floor pair, replicate-averaged pairs) |
| `pomcpow.jl` (new) | T1.4: `POMCPOWPolicy` = stock POMCPOW on the demo's own filter belief (one method: `rand(rng, ::Belief)`). `POLICY=pomcpow` = interop-matrix config (1000 queries, depth 10, MaxUCB(10), random rollouts); `POLICY=pomcpow-h` = same budget, `rollout_action` rollouts, max_depth 22 |

Regression: seeds 1–60 of the new runs reproduce STATUS.md's n=60 table exactly for run-fast
(2.66/15%/85%/0.0/19.2), slow-zone (7.38/0%/100%/5.8/29.6) and planner (8.10/3%/97%/1.5/22.1).

Smoke-checked: `collapse_mean` equals the weighted mean; `collapse_map` returns a member
particle; `with_payload` preserves the `Particle` type and all other fields; planner seed 2
(20260811) = 9.93 return, 22 blocks, as in STATUS.md's animation section.

## 4. Design decisions (with evidence)

1. **CE** = identical planner and budget (60 particles in the filter; depth 2, n_obs 6,
   n_leaf 24, roll_h 20), root belief collapsed to one particle; the filter keeps the full set
   (THEME-PLAN T1.1). With one particle the n_obs branches and n_leaf rollouts are identical
   copies — left as-is so the comparison is "same planner, less information".
2. **MAP** = KDE mode (after systematic resampling the weights are uniform, so argmax(w) is
   undefined; duplicates carry the mass).
3. **Payload ablation applied at the planner's input, not inside the filter** — deviation from
   THEME-PLAN T2.1's literal text. Probe (`WareHouse/warehouse_robots/drift_probe.jl`, 12 seeds, incumbent's
   actions): a filter with every particle at mp = 45 kg dead-reckons the ego's own state off
   odometry — max error 0.16–0.68 m in position and 0.09–0.59 m/s in speed, vs 0.015–0.051 m /
   0.012–0.038 m/s for the full filter (odometry noise 0.05 m / 0.02 m/s). A filter-level freeze
   would charge the ablation for a broken ego estimate. Planner-input freeze mirrors the CE
   construction (estimator fixed, only the planner's information changes).
4. **n = 200** (plan: ≥150), seeds `SEED+1…SEED+200`, `SEED = 20260809` — first 60 overlap
   the n=60 run (regression check above).
5. Incumbent re-tuned in-sample on all 200 seeds over the same 30-point grid → R = 3, θ = 4
   (same as at n=60).
6. **Replicate 2** (`POLICY_SALT = 0x9e3779b97f4a7c15`, labels `*-r2`) for all five views,
   added after the oracle came out *worse* than the full planner (§5): measures the planner's
   own search-noise floor (`planner − planner-r2`) and allows replicate-averaged pairs.

## 5. Results, replicate 1 (full table: `RESULTS.md`)

| policy | return [95% CI] | collisions (exact 95% CI) | stops/ep | blocks/ep |
|---|---|---|---|---|
| run-fast | 2.16 [−0.45, 4.76] | 32/200 (11.2–21.8%) | 0.00 | 19.1 |
| slow-zone (R=3, θ=4) | 7.30 [7.21, 7.39] | 0/200 (0–1.8%) | 6.07 | 29.9 |
| planner | 8.80 [7.84, 9.76] | 4/200 (0.5–5.0%) | 1.28 | 22.0 |
| ce-mean | 4.93 [2.79, 7.07] | 21/200 (6.6–15.6%) | 0.17 | 20.3 |
| ce-map | 4.63 [2.43, 6.83] | 22/200 (7.0–16.2%) | 0.17 | 20.3 |
| payload-prior | 7.62 [6.20, 9.04] | 9/200 (2.1–8.4%) | 1.02 | 21.6 |
| payload-oracle | 7.42 [5.94, 8.90] | 10/200 (2.4–9.0%) | 1.14 | 21.6 |

Paired (same seeds):

| A − B | Δreturn [95% t-CI] | A better/worse/tied | collisions A-only / B-only (McNemar p) |
|---|---|---|---|
| planner − ce-mean (T1 headline) | **+3.87 [+1.84, +5.91]** | 43/149/8 | 1/18 (p = 7.6e-5) |
| planner − ce-map | +4.17 [+1.96, +6.39] | 45/144/11 | 2/20 (p = 1.2e-4) |
| planner − slow-zone | +1.51 [+0.54, +2.47] | 196/4/0 | 4/0 (p = 0.125) |
| ce-mean − slow-zone | −2.37 [−4.51, −0.22] | 179/21/0 | 21/0 |
| planner − payload-prior (T2.1) | +1.19 [−0.23, +2.61] | 95/94/11 | 2/7 (p = 0.18) |
| payload-oracle − planner (T2.1) | −1.38 [−2.68, −0.08] | 102/75/23 | 7/1 (p = 0.07) |
| payload-oracle − payload-prior | −0.20 [−1.78, +1.38] | 95/77/28 | 6/5 |

Power (80%, α = 0.05, per arm): planner vs slow-zone collisions 0.020 vs 0.000 → n ≈ 388;
planner vs payload-prior 0.020 vs 0.045 → n ≈ 789.

T2.2 (planner's filter, after each update; prior sd 26 kg): posterior sd median 5.4 kg at
0.5 s, 3.0 at 1 s, 2.1 at 2 s, then widens to ≈3.1–3.3 kg during cruise. At each episode's last
step: sd median 3.38 kg (IQR 2.98–4.07, p90 4.85); |mean − true| median 1.61 kg (IQR 0.74–2.97,
p90 4.49); 66% of episodes end with sd in [3, 5] kg, 26% below 3, 8% above 5. Figure:
`posterior-sigma.png`.

## 6. Interpretation and caveats (for whoever writes Paper A)

- **CE gap is positive and resolved** (both CE variants; MAP ≈ mean, so multimodality is not
  the driver). It is carried by collisions: CE stops ~0.2×/episode and collides 10.5%; the planner
  has lower return than CE on 149/200 episodes (it slows/stops) but avoids 17 net collisions.
- **The gap is not yet attributable to probing.** CE removes both the *caution* (hedging over the
  belief) and the *probing* (anticipated information) components (Bar-Shalom & Tse). THEME-PLAN
  §1 says CE "deletes exactly that probing term"; the measured gap is caution + probing. Splitting
  them needs an open-loop-feedback control (next steps, item 4).
- **T2.1 is not resolved at n = 200 with one replicate.** Full vs prior-mean payload: +1.19, CI
  includes 0. The oracle scoring *below* the full planner is presumed noise/defect until the
  replicate says otherwise (THEME-PLAN §6 "gap < 0 ⇒ harness first"). Evidence so far points to
  search noise: the oracle's extra collisions are the known one-block dither in conflict
  episodes (action strings like `…ssssff`, `…xxxfxx`), including seeds whose payload is
  near zero (seed 5: 2.1 kg, seed 197: 4.8 kg) where the oracle and the filter agree to a few kg.
  Any perturbation of the planner's input changes its RNG consumption, so borderline episodes
  flip between variants. Mechanism table (by payload tercile) in RESULTS.md.
- If after the replicate full ≈ prior-mean, THEME-PLAN §2 applies: the VoI story retreats to
  mover intent; ±3–5 kg stays a capability claim.
- **T2.2 acceptance met**: the ±3–5 kg claim in CAPABILITIES §1.2/§1.5 matches the measured
  end-of-episode sd; no correction needed (optionally add the measurement pointer). The minimum
  (~2 kg at 2 s) widens during cruise because roughening (`MP_ROUGHEN = 1.2` kg/block) outpaces
  the information available at constant speed.
- Planner vs incumbent is now significant on return (+1.51 [+0.54, +2.47]); collisions 4 vs 0
  remain unresolved (McNemar p = 0.125), as THEME-PLAN T1.2 anticipated.

## 7. In-flight at handoff

Two background orchestrators from this session (may be killed when the session ends; the child
`julia` processes write their CSVs only when a chunk completes):

| what | expected files in `paper/t1t2/runs/` | status at handoff |
|---|---|---|
| replicate 2: planner, ce-mean, ce-map, payload-prior, payload-oracle × chunks 1-50, 51-100, 101-150, 151-200 (`LABEL=<p>-r2`, `POLICY_SALT=11400714819323198485`) | `episodes_<p>-r2_<a>-<b>.csv`, `filter_<p>-r2_…csv` (20 + 20) | ~20/50 (oracle/prior/planner) and ~25/50 (CE) episodes per chunk done |
| POMCPOW stock (`pomcpow`) | `episodes_pomcpow_*.csv` ×4 | **complete** (4/4 chunks exit 0, 200 episodes), not yet analyzed |
| POMCPOW heuristic (`pomcpow-h`) | `episodes_pomcpow-h_*.csv` ×4 | chunks 1-50, 101-150, 151-200 exit 0; **chunk 51-100 exit 1** (crashed on its first episode, see next steps 1). Until it is rerun, `analyze.jl` will fail its seed-set assertion for `pomcpow-h` (150 rows) — rerun the chunk or move the three files aside |

Check progress: `logs/<label>_<a>-<b>.log` (one line per episode). Rerun any missing chunk:

```
MODE=paired POLICY=<p> LABEL=<p>-r2 POLICY_SALT=11400714819323198485 FIRST=<a> LAST=<b> \
  OUT=paper/t1t2/runs JULIA_NUM_THREADS=1 \
  julia +1.12 --startup-file=no --project=WareHouse/warehouse_robots/env WareHouse/warehouse_robots/run.jl
```
(~11 s/episode for planner views; ~5–8 s for POMCPOW.) Each chunk overwrites its own files only.

## 8. Next steps (ordered)

1. **Fix `pomcpow.jl`**: chunk 51-100 of `pomcpow-h` died with POMCPOW's "all states sampled from
   the belief were terminal" (the demo filter's particles all predict a terminal state while the
   true state is not). Add to `pomcpow_solver`'s `common` kwargs a `default_action` function
   `(pomdp, b, ex) -> ex isa <AllSamplesTerminal> ? :slow : rethrow(ex)` that also logs each use
   (e.g. `@warn` → chunk log) so fallbacks can be counted and reported. `:slow` mirrors
   BeliefPlanner's default. Locate the exception type first (thrown in
   `POMCPOW/src/planner2.jl:89`; likely `BasicPOMCP.AllSamplesTerminal` — the check was in
   progress at handoff). The fallback does not alter episodes that never throw, so the completed
   chunks stay valid; rerun `pomcpow-h` 51-100 (and, for symmetry, check the stock `pomcpow` logs
   had no error — they completed 200/200). Then the T1.4 rows appear in `analyze.jl` automatically.
2. When all CSVs exist: `RUNS=paper/t1t2/runs OUT=paper/t1t2 julia +1.12 --startup-file=no
   --project=WareHouse/warehouse_robots/env WareHouse/warehouse_robots/analyze.jl` → final
   `paper/t1t2/RESULTS.md`, `posterior-sigma.png`, CSVs; copy the figure to `paper/figures/` if
   wanted; delete `paper/t1t2/preview-rep1/` afterwards (keep `drift_probe.jl` somewhere if the
   §4.3 numbers are cited). The replicate tables in `analyze.jl` (noise floor, `*-r2` pairs,
   replicate-averaged pairs, outer-bottom legend, title) were written after the preview and have
   not been run on r2 data — check the output.
3. Read the noise floor (`planner − planner-r2`) against the T2.1 differences; decide T2.1 framing
   per THEME-PLAN §2's consequence structure; confirm the T1 headline replicates
   (`planner-r2 − ce-mean-r2`).
4. **Proposed (not run): open-loop-feedback control** to split the CE gap into caution vs
   probing. `BeliefPlanner` flag (e.g. `branch_obs = false`): in `q_value`, replace the n_obs
   observation-branching loop with `v = belief_value(p, pomdp, surv, depth - 1, rng)` — plans on
   the full belief but assumes no future information. planner − OLF = value of anticipated
   information (probing); OLF − CE = caution. Cost: 4 chunks × ~11 min.
5. Docs (owner's call): a §9 execution-log row set in THEME-PLAN (pointer already added);
   STATUS.md "bottom line" pointer to the n=200 results; AGENT-BRIEF §Consumers numbers.
6. Optional per plan: T2.3 sensor sweep (first to cut; `SIG_SM`, `P_DETECT` are `const` in
   `model.jl` — would need ENV overrides). T1.3 is prose (user-owned; JuliaCon GenAI rule).
   Crack-inspection n ≥ 50 rerun is in the risk register, outside T1/T2.
