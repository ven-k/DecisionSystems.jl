# The warehouse on stock POMDPs.jl components, paired with the corrected T1/T2 suite

Shared from Paper B (`~/.julia/dev/DecisionSystems.jl`, branch `code-pool-mtk-hidden-unknowns`) on
2026-11-25. Nothing outside this directory was changed. Tables: [RESULTS.md](RESULTS.md), generated
by [pair_stockpf.jl](pair_stockpf.jl). **Every contrast here is exploratory**: none was predeclared,
the seeds are the development seeds 1–200, and the incumbent was tuned in-sample.

## What was run

Paper B needed its warehouse result to come from the POMDPs.jl stack it claims to serve, not from
the demo's hand-written planner and filter. So the same 200 episodes were run with:

- **Planner:** stock POMCPOW 0.3.11 in the suite's `pomcpow` configuration (1000 queries,
  depth 10, `MaxUCB(10)`, random rollouts, `:slow` on `AllSamplesTerminal`).
- **Filter:** stock ParticleFilters 0.6.1 `BootstrapFilter`, 60 particles, plus a ~40-line user
  function passed through its `postprocess` keyword. The function roughens the hidden constants
  as `filter.jl` does (payload 1.2 kg, speed command 2 %, mover position 0.03 m), redraws the
  mover's position from a lidar reading more than 3σ away (`filter.jl`'s rejuvenation), and zeroes
  the weight of particles that are terminal while the real episode continues. Unlike the corrected
  filter, it does **no** full-history survival recovery.
- **Physics:** every call (environment step, filter prediction, tree expansion) goes through
  DecisionSystems' `transition`, from Paper B's checkout (with the integrator pool).

Labels in the stock run: `pf-pomcpow` (above), `pf-pomcpow-pool` (identical, with a pooled model;
it reproduces `pf-pomcpow` exactly on all 200 seeds), `pf-pomcpow-raw` (stock filter, no
postprocess), `slow-zone` (rerun). Protocol, environment and failure handling:
[source/README.md](source/README.md); runner and analysis: `source/`, with SHA-256 sums.

**Pairing holds.** The `slow-zone` rerun matches the suite's per-seed return (to 1e-7) and action
string on 200 of 200 seeds, and the initial payload, mover position and mover speed command are
identical per seed. `model.jl` is byte-identical between the two checkouts.

## What it adds to Paper A

### 1. The belief-versus-CE advantage survives a change of planner and filter (H1, H2)

| contrast (replicates averaged within seed) | return [95% t-CI] | collision risk difference, pp [bootstrap] |
|---|---|---|
| stock path − CE (belief mean) | +2.65 [+0.35, +4.95] | −6.50 [−11.17, −1.83] |
| stock path − CE (KDE mode) | +2.31 [+0.05, +4.58] | −5.75 [−10.25, −1.00] |
| suite's planner − CE (belief mean), for reference | +4.08 [+2.41, +5.75] | −8.83 [−12.33, −5.67] |

A belief planner built only from stock components beats the suite's certainty-equivalent views on
both return and collisions. The advantage is smaller than the suite planner's. Read it as
**generality**, not as a second test of H1: the stock path and the CE rows differ in planner
(POMCPOW vs depth-2 lookahead) *and* filter (stock + postprocess vs the corrected filter), so the
contrast does not isolate belief versus point estimate the way the suite's same-machinery views do.

### 2. Named solvers (H7)

| contrast | return [95% t-CI] | bootstrap | collisions, pp |
|---|---|---|---|
| suite's planner − stock path | +1.42 [−0.04, +2.89] | [+0.05, +2.96] | −2.33 [−5.67, +0.67] |
| stock path − suite's POMCPOW (filter swap only) | −0.93 [−2.50, +0.64] | [−2.52, +0.63] | +2.00 [−1.50, +5.50] |
| stock path − tuned incumbent | +0.03 [−1.35, +1.40] | [−1.46, +1.27] | +4.50 [+2.00, +7.50] |

The suite's planner over the stock path is borderline (t-CI includes 0, bootstrap does not);
report it as unresolved, as H7 does for planner − POMCPOW (+0.50 [−0.65, 1.65]). Swapping only the
filter is unresolved. Against the incumbent the stock path ties on return and has more collisions
(9/200 vs 0/200); the zero-event arm cannot be bounded by the bootstrap.

### 3. A belief planner with a dead belief loses to CE (estimator lesson, H4 context)

| contrast | return [95% t-CI] | collisions, pp |
|---|---|---|
| stock path − collapsed stock filter (postprocess on − off) | +5.34 [+2.82, +7.86] | −10.50 [−16.00, −5.50] |
| collapsed stock filter − CE (belief mean) | −2.68 [−5.30, −0.07] | +4.00 [−1.33, +9.50] |
| collapsed stock filter − mover-collapse view | −3.23 [−5.82, −0.63] | +5.17 [+0.00, +10.50] |

Without the postprocess the payload belief collapses in every episode (median 1 distinct value
among 60 particles, final sd 0.00 kg), the filter refuses 21 updates in 3 episodes, and the planner
does worse than certainty equivalence. **Confound:** roughening and mover rejuvenation were switched
off together. The payload point estimate is *not* what degrades (next section), which points at
mover tracking, consistent with H4's mover-collapse result, but this run cannot separate the two.

### 4. Payload estimation with a stock filter (H5 context)

Final belief, n = 200 (the suite's H5 is the last filter step; episodes end at different times):

| filter | sd median | |error| median | within 3 kg | within 5 kg |
|---|---|---|---|---|
| suite's corrected filter (H5) | 3.26 kg | 1.67 kg | 154/200 | 191/200 |
| stock filter + postprocess | 3.76 kg | 1.60 kg | 156/200 | 195/200 |
| stock filter, no postprocess | 0.00 kg | 1.58 kg | 149/200 | 191/200 |

The payload is inferred about as well by a stock filter with roughening. The collapsed filter's
point estimate is just as accurate, but its spread is zero: collapse costs calibration, not
accuracy. Same caveat as H5: separate measures, not calibrated credible coverage.

## What not to claim from this

- That the stock path is better or worse than the suite's planner (unresolved at n = 200).
- That payload collapse causes the extra collisions (confounded with mover rejuvenation).
- Any confirmatory status: no predeclaration, development seeds, in-sample incumbent.
- Anything about the stock filter's survival handling matching the corrected filter's: it only
  zeroes terminal weights, without history recovery; the suite's audit found revived terminal
  trajectories under the old filter, and this run did not audit for them.

## Reproduce

    # tables (any env with POMDPTools 1.1; reads runs/ and ../corrected-v1/warehouse/runs)
    julia --startup-file=no --project=<env> paper/t1t2/stockpf/pair_stockpf.jl \
      > paper/t1t2/stockpf/RESULTS.md

    # the episodes themselves: see source/README.md (Paper B's checkout; 48 workers, ~3 min)
