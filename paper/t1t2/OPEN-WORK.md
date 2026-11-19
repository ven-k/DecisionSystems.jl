# T1/T2 open work — plans for parallel implementation

2026-11-18. Supersedes the "next steps" in [HANDOFF.md](HANDOFF.md) §8. Current
measured state: [RESULTS.md](RESULTS.md) (warehouse, n = 200, two policy
replicates) and [crack/RESULTS.md](crack/RESULTS.md) (crack inspection, n = 200,
two replicates). The headline (belief planning beats certainty equivalence, CE)
is settled in both domains. What is open is the **mechanism**: which part of
the belief carries the gain, and how much of it is probing versus caution.

**Outcome, 2026-11-19** (tracks W and K ran on demeter2; the decision rules
below were applied as written, with "≈" read as "CI includes 0"):

| track | rule row hit | numbers (averaged, 95% t-CI) |
|---|---|---|
| W1 | either CI includes 0 → payload is not part of the mechanism | recentred − narrow +0.78 [+0.15, +1.40]; planner − payload-prior +0.71 [−0.15, +1.58] ([RESULTS.md](RESULTS.md) L137, L131) |
| W2 | M excludes 0, overlaps G → mover uncertainty carries the CE gap | M +3.37 [+1.80, +4.95], G +3.91 [+2.27, +5.56] (L138, L124) |
| W3 | P ≈ 0, C ≈ G → warehouse gain is caution, not probing | P −0.11 [−0.74, +0.52] (compute-matched OLF, L142); +0.29 [−0.40, +0.99] (unmatched, L140) |
| K1 | P > 0 resolved → probing is part of the crack gain | P +1.26 [+0.93, +1.58], C +7.39 [+5.71, +9.06] ([crack/RESULTS.md](crack/RESULTS.md) L71–72); OLF ruptures 9/400 vs planner 20/400 (Fisher p = 0.057) |
| K2 | no rule | planner − ce-map +10.55 [+8.97, +12.13] (crack L73) |

Two changes from the plan text below: crack OLF excludes `:inspect` from its
action set (K1, Code), and W3 added a compute-matched `planner-olf-cm`.

Terms used below:
- **CE**: the planner given one particle at the belief mean.
- **Caution**: hedging over the spread of the current belief.
- **Probing**: valuing an action for the observations it will produce.
- **View**: what the planner is handed at the root; the filter always runs on
  the full particle set (HANDOFF §4.1, §4.3).

## 0. Before anyone starts

1. **Commit or not (owner's call).** Nothing is committed on `t1-t2-ce-voi`;
   `WareHouse/`, `examples/crack_inspection/` and `paper/t1t2/` are untracked.
   Git worktrees do not contain untracked files, so parallel worktrees are
   impossible until these three trees are committed. Do not commit the other
   untracked files (`.github/ docs/ LICENSE …`); another repo owns them
   (HANDOFF §1). If nothing is committed, run the tracks in one tree with the
   file ownership below.
2. **File ownership.** Track W edits only `WareHouse/warehouse_robots/*.jl`;
   track K edits only `examples/crack_inspection/*.jl`; track D edits only
   docs. W1–W3 touch the same four files, so one implementer owns all of
   track W (the code changes are ~60 lines in total) or does them in sequence.
   Run outputs never collide: each label writes its own files.
3. **Toolchain.** `julia +1.12 --startup-file=no --project=WareHouse/warehouse_robots/env`
   for both domains (the default `julia` cannot load this env). Startup plus
   model compile ≈ 80 s per process.
4. **Replicate salts** (`POLICY_SALT`; re-draws the policy stream only, same
   episodes):

   | replicate | label suffix | `POLICY_SALT` |
   |---|---|---|
   | 1 | none | `0` |
   | 2 | `-r2` | `11400714819323198485` (0x9e3779b97f4a7c15) |
   | 3 | `-r3` | `13787848793156543929` (0xbf58476d1ce4e5b9) |

5. **Launch template** (one process per 50-seed chunk; 1-50, 51-100,
   101-150, 151-200; run all chunks of all labels at once, ≤ 24 processes —
   the box is shared, load 40–60):

   ```
   MODE=paired POLICY=<policy> LABEL=<label> POLICY_SALT=<salt> FIRST=<a> LAST=<b> \
     OUT=<out> JULIA_NUM_THREADS=1 nice -n 19 \
     julia +1.12 --startup-file=no --project=WareHouse/warehouse_robots/env <run.jl> \
     > <out>/logs/<label>_<a>-<b>.log 2>&1 &
   ```

   Warehouse: `OUT=paper/t1t2/runs`, `run.jl` = `WareHouse/warehouse_robots/run.jl`
   (~11 s/episode, ~12 min wall for 20 chunks). Crack: `OUT=paper/t1t2/crack/runs`,
   `run.jl` = `examples/crack_inspection/run.jl` (~6 s/episode).
6. **Regression after every code change, before any run.** Rerun seeds 1–3 of
   `planner` (replicate 1) and compare `ret` and `actions` against the
   existing `episodes_planner_1-50.csv` rows; they must match exactly. Same
   for crack. A mismatch means the change perturbed an existing view's RNG
   consumption or search — stop and fix.
7. **Decision rules are fixed below, before the runs.** Read results against
   them; do not add comparisons after seeing the numbers.

---

## Track W — warehouse

### W1. Third replicate of the payload views

**Why.** The payload result (spread helps, value does not) is resolved only
when replicates 1 and 2 are averaged; replicate 2 alone does not resolve it
([RESULTS.md](RESULTS.md) rows "payload-recentred-r2 − payload-narrow-r2",
"payload-narrow − payload-narrow-r2").

**Code.** [analyze.jl](../../WareHouse/warehouse_robots/analyze.jl) handles
only `""` and `"-r2"`. Generalise to a constant `REPS = ("", "-r2", "-r3")`:
- `runs_of` (line ~192): iterate over `REPS`.
- `names` in `main`: iterate over `REPS`.
- Noise-floor pairs: add `p − p-r3` for every view that has an r3.
- Per-replicate pairs: emit the `PAIRS` rows for `-r3` as for `-r2`.
- The section heading test `any(endswith("-r2"))` → any replicate suffix.

No policy code changes.

**Runs.** Labels `<p>-r3`, salt from §0.4, for `planner`, `payload-prior`,
`payload-oracle`, `payload-recentred`, `payload-narrow`, `ce-mean`
(6 × 4 = 24 chunks; `ce-mean` makes the headline CE gap three-replicate too).

**Decision rule** (three-replicate averaged table):

| outcome | paper says |
|---|---|
| `payload-recentred − payload-narrow` and `planner − payload-prior` both have CI > 0 | Payload enters through caution: planning over its spread is worth ≈ +1 and cuts collisions; its value is worth nothing. |
| either CI includes 0 | Payload is not part of the mechanism. ±3–5 kg stays a capability claim only (THEME-PLAN §2). |

Not in scope: *why* a ±3 kg spread (≈ ±4 cm of braking distance from
CAPABILITIES' 0.75 → 1.88 m) matters at all. W1 says whether the effect is
real, not its cause. Optional follow-up if W1 holds: spread scales 0.3 and 3
(`recentre_payload(...; scale)`) to check that return rises with width.

### W2. Mover-belief collapse

**Why.** CE removes ≈ 4.1 points; the payload accounts for at most ≈ 1. The
rest is unattributed. Mover uncertainty is the plan's named fallback
(THEME-PLAN §2) and is untested.

**Code.**
- [filter.jl](../../WareHouse/warehouse_robots/filter.jl), next to
  `collapse_mean`: `collapse_movers(b)` — same particles and weights; every
  particle's mover fields `sm, vm, xm, vc` replaced by their weighted means
  (componentwise over the `NTuple{K_MOVERS}`); `se, ve, xe, mp` untouched.
- [policies.jl](../../WareHouse/warehouse_robots/policies.jl): add
  `:mover_mean` to `PLANNER_VIEWS`; in `planner_belief`,
  `v === :mover_mean && return collapse_movers(p.belief)`.
- [run.jl](../../WareHouse/warehouse_robots/run.jl): `VIEW_NAME` and
  `POLICY_MAKERS` entry `"mover-mean"`.
- [analyze.jl](../../WareHouse/warehouse_robots/analyze.jl): `"mover-mean"`
  in `ORDER` and `views`; `PAIRS` rows `("planner", "mover-mean", "value of
  the mover belief's spread")` and `("mover-mean", "ce-mean", "what remains
  after collapsing the movers")`.

**Runs.** `mover-mean` and `mover-mean-r2` (8 chunks; add `-r3` if W1 runs).

**Decision rule.** Let G = `planner − ce-mean` (averaged, ≈ +4.1) and
M = `planner − mover-mean` (averaged).

| outcome | paper says |
|---|---|
| M's CI excludes 0 and overlaps G's CI | Mover uncertainty carries the CE gap. |
| M's CI excludes 0 but lies below G's CI | Mover and payload both contribute; report M, the payload number from W1, and G side by side. Do not add them up: the effects need not be additive. |
| M's CI includes 0 | Neither marginal alone explains G. Treat as a harness question first (THEME-PLAN §6 paranoia), then consider the payload–mover interaction. |

**Optional W2b — mover oracle**, the analog of crack's `oracle-state`
(+1.94 there): every particle's mover fields set to the true mover state each
block. Needs a per-block truth hook in `run_episode` that draws no RNG (crack's
`see_state!` is the pattern). Gives the two domains the same table shape. Only
if W2 lands early.

### W3. Open-loop feedback (OLF): probing versus caution

**Why.** CE removes both caution and probing (Bar-Shalom & Tse). THEME-PLAN §1
frames the gap as the probing term; the measured gap is both.

**Code.**
- [policies.jl](../../WareHouse/warehouse_robots/policies.jl): add field
  `branch_obs::Bool` to `BeliefPlanner` (keyword default `true`; update the
  positional constructor call). In `q_value`, change
  `if depth - 1 <= 0` → `if depth - 1 <= 0 || !p.branch_obs` and make that
  branch call `belief_value(p, pomdp, surv, depth - 1, rng)` (identical to the
  current `…, 0, rng` when `depth - 1 == 0`). The planner then still plans
  over the full belief but expects no observation within the lookahead.
- [run.jl](../../WareHouse/warehouse_robots/run.jl): `POLICY_MAKERS` entry
  `"planner-olf" => () -> BeliefPlanner(branch_obs = false)`.
- [analyze.jl](../../WareHouse/warehouse_robots/analyze.jl): `"planner-olf"`
  in `ORDER` and `views`; `PAIRS` rows `("planner", "planner-olf", "probing:
  value of anticipated observations within the lookahead")` and
  `("planner-olf", "ce-mean", "caution: value of planning over the belief's
  spread")`.

**Runs.** `planner-olf` and `planner-olf-r2` (8 chunks; `-r3` if W1 runs).
Added 2026-11-19: `planner-olf-cm` (`n_leaf = 144`, r1–r3). Plain OLF spends
3 × 24 = 72 leaf rollouts per root action against the planner's 6 × 3 × 24 =
432; the compute-matched variant spends 3 × 144 = 432.

**Decision rule.** P = `planner − planner-olf`, C = `planner-olf − ce-mean`
(averaged).

| outcome | paper says |
|---|---|
| P > 0 resolved | Probing within the lookahead is part of the gain; report P and C. |
| P ≈ 0, C ≈ G | The warehouse gain is caution, not probing. The dual-control framing must then rest on crack inspection (K1). |

**Caveat that limits W3 and K1 (decision needed, see §Gaps 1).** Leaf
rollouts act on each particle's *true* state (`rollout_action(s)`), so every
view assumes perfect information beyond the 1 s tree. P therefore measures
probing *within the lookahead*, not all of it.

---

## Track K — crack inspection

### K1. OLF in the crack domain

**Why.** Crack CE never inspects and loses +8.64 [+7.05, +10.24]. If OLF also
never inspects, the crack gap separates cleanly into probing (inspection) and
caution (repairing on spread) — the strongest dual-control evidence Paper A can
have.

**Code.**
- [policies.jl](../../examples/crack_inspection/policies.jl): add field
  `branch_obs::Bool` to `BeliefPlanner` (keyword default `true`; update the
  positional constructor at lines ~87–88). ~~In `q_value`, change
  `if a === :inspect` → `if a === :inspect && p.branch_obs`~~ — superseded
  2026-11-19: that version still inspected ≈3.4×/episode (leaf-sample noise
  beat the 0.30 cost, and the resulting readings reached OLF's filter). As run:
  `planner_actions(p, pomdp)` drops `:inspect` when `!p.branch_obs`, used in
  `decide` and `belief_value` (policies.jl:206–212, 241). Inspect has run's
  transition plus −C_INSPECT (model.jl:112–116), so with no observation
  expected it is dominated and the policy is unchanged otherwise.
- [run.jl](../../examples/crack_inspection/run.jl): `POLICY_MAKERS` entry
  `"planner-olf"`.
- [analyze.jl](../../examples/crack_inspection/analyze.jl): add to `ORDER`,
  `VIEWS`, and `PAIRS` rows `planner − planner-olf` and
  `planner-olf − ce-mean`, labelled as in W3.

**Runs.** `planner-olf`, `planner-olf-r2` (8 chunks, salts from §0.4).

**Decision rule.** As W3, plus: report OLF's inspections/episode. Expected 0
(an inspection has no value in a search that expects no observations). If it
is not 0, find out why before reading P and C.

### K2 (optional). CE at the MAP particle

Reviewer robustness, as in the warehouse (`ce-map` there). The crack agent
deferred it. Port `collapse_map` from
[filter.jl](../../WareHouse/warehouse_robots/filter.jl) (KDE mode over the
standardized fields, here `a` and `log C`). Only if K1 lands early.

---

## Track D — documents and housekeeping (no runs)

All are owner's-call edits; none blocks W or K.

1. [THEME-PLAN.md](../THEME-PLAN.md) §0 crack row (line 32) quotes n = 3,
   "0% rupture", from unpaired runs (the crack harness shared the env and
   policy RNG streams until 2026-11-17). Replace with the n = 200 numbers:
   planner 5.0% ruptures (20/400) vs tuned periodic 1.5% (3/200).
2. THEME-PLAN §9 execution log: replicate-2 results, POMCPOW, payload views,
   crack results; pointer to this file.
3. [CAPABILITIES.md](../../juliacon-talk/CAPABILITIES.md): n = 60 warehouse
   numbers (§1.2-area, "4× fewer stops") → n = 200; no crack safety claim.
4. [HANDOFF.md](HANDOFF.md): one line at the top pointing here and to the two
   RESULTS files.
5. Copy `posterior-sigma.png` to `paper/figures/`; move
   `preview-rep1/drift_probe.jl` (cited in HANDOFF §4.3) next to the
   warehouse code, then delete `preview-rep1/`.
6. Check ICAPS's policy on generated text before an agent drafts prose
   ([WRITING-GUIDE.md](../style/WRITING-GUIDE.md) line 21). Until then:
   agents produce outlines, tables and figures only.

---

## Final integration (after W and K)

```
RUNS=paper/t1t2/runs OUT=paper/t1t2 GKSwstype=100 julia +1.12 --startup-file=no \
  --project=WareHouse/warehouse_robots/env WareHouse/warehouse_robots/analyze.jl
RUNS=paper/t1t2/crack/runs OUT=paper/t1t2/crack julia +1.12 --startup-file=no \
  --project=WareHouse/warehouse_robots/env examples/crack_inspection/analyze.jl
```

Check: the pairing assertions pass (identical seeds and true hidden values per
seed across every label); no chunk log contains `ERROR`; the replicate-1 and
replicate-2 rows of existing views are byte-identical to the current
RESULTS.md (`git diff` or a saved copy).

---

## Gaps and open decisions

1. **QMDP-style leaves** (affects W3, K1). Leaf rollouts use each particle's
   true state, i.e. they assume full information after the lookahead.
   - *Accept and state it* (recommended): P is "probing within the lookahead".
     Cheap; reviewers who know QMDP (planning as if the state becomes known
     after one step) will accept the qualifier.
   - *Belief-level rollouts* (one action per step chosen from the belief,
     applied to all sampled particles): removes the qualifier, but changes
     every view, so every existing run would be redone. Days, not hours.
2. **Which crack oracle is "the" oracle** for the paper: `oracle-c` (true
   material rate; the literal payload analog, −0.53) or `oracle-state` (true
   crack length and rate; +1.94). Writing decision, not implementation.
3. **Crack safety.** The crack planner ruptures more than the tuned schedule
   (5.0% vs 1.5%). No task here fixes that; re-tuning the planner after seeing
   this would be fishing. The crack section claims return and the CE gap, not
   safety.
4. **Crack physics is hand-written**, not a Dyad component model. Crack results
   support "hidden physical quantities matter", not "component models matter".
