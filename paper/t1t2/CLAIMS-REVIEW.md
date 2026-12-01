# Paper A (T1/T2): what we hoped, what held, what didn't — review brief

## Superseding correction — 2026-11-19

The original experiments and decision rules below are historical evidence from
baseline `b84f80a328cb2aea6d3905f492517ffde87dccb2`; they are now committed.
Their earlier interpretations are superseded by [CLAIMS-FIX-PLAN.md](CLAIMS-FIX-PLAN.md).
Corrected results are recorded separately in [corrected-v1](corrected-v1/).

**Corrected crack results (2026-11-19):** the complete 3,200-episode rerun
resolves planner − CE-mean at +15.70 [14.57, 16.83] (Holm p = 4.24e-69)
and planner − nominal-leaf-count OLF-cm at +1.01 [0.59, 1.44]
(Holm p = 4.97e-6). This supports anticipating inspection outcomes within
this lookahead/leaf approximation. The separate safety contrast against the
tuned periodic incumbent is +3.50 percentage points [1.25, 6.00], with more
observed ruptures. Known-C agrees with both state-oracle replicates in all
400 comparisons. Nine depleted updates were recovered; none remain unresolved.
These reuse development seeds. See [the corrected crack scorecard](corrected-v1/crack/SCORECARD.md).

**Corrected warehouse results (2026-11-19):** all 6,200 declared belief-policy
episodes completed. Exploratory planner − CE-mean is +4.08 [2.41, 5.75],
planner − CE-MAP +3.74 [2.03, 5.45], and planner − nominal-leaf-count OLF-cm
−0.11 [−0.74, 0.53]. Thus the observation-branching return benefit remains
unresolved at depth 2 with fully observed leaves. Planner minus POMCPOW is
+0.50 [−0.65, 1.65], also unresolved. Against the in-sample-tuned incumbent,
return is +1.45 [0.81, 2.09] with more observed collisions: 13/600 versus
0/200 across 200 unique seeds; the seed-clustered risk difference is
+2.17 pp [1.00, 3.50]. The bootstrap cannot bound the unseen risk of the
zero-event incumbent; its per-run exact rate interval is retained.

Last-step posterior SD median is 3.26 kg, absolute-error median 1.67 kg;
154/200 errors are within 3 kg and 191/200 within 5 kg, without a direct
payload sensor. These are separate measures, not calibrated credible coverage.
Three depleted updates were recovered, with zero unresolved failures. Recovery
ESS can approach one and remains a stated approximation limit. Root parameter
substitutions do not establish physical information value or equivalence.
See the [complete corrected scorecard](corrected-v1/SCORECARD.md) and its raw
results, source/environment hashes, and archived incomplete attempts.



| Claim | Current interpretation of the historical implementation |
|---|---|
| H1 | Positive CE gaps were measured separately: warehouse +3.91 [+2.27, +5.56], crack +8.64 [+7.05, +10.24]. A signed replicate difference is not a noise magnitude; the “10× noise floor” argument is withdrawn. |
| H2 | The gap persists with both mean and KDE-mode point estimates; this does not establish that multimodality plays no role. |
| H3 warehouse | No resolved return benefit from observation branching at depth 2 with fully observed leaf rollouts: −0.11 [−0.74, +0.52]. Actions affect visibility through ego position. Longer horizons were not tested. |
| H3 crack | The historical planner outperformed the implemented OLF baseline by +1.26 [+0.93, +1.58]; this historical contrast alone does not identify inspection information value; see the corrected tests above. |
| H4 | The root payload substitution did not yield a resolved return difference (+0.71 [−0.15, +1.58]). The +0.78 [+0.15, +1.40] spread contrast is exploratory. These substitutions retain state marginals and weights; they are not parameter-conditioned posteriors. |
| H4 mover | Planner − mover-collapse is +3.37 [+1.80, +4.95]; the residual mover-collapse − CE is +0.54 [−0.23, +1.31]. The collapse changes position, speed, controller state, and speed command. Overlapping intervals do not establish equal effects or an additive causal decomposition. |
| H5 | Report posterior SD, absolute estimation error, and empirical coverage separately. The sensing setup has no direct payload sensor. SD is not an accuracy guarantee or a calibrated credible interval. |
| H6 | Higher mean return under the specified reward, with more observed failures than the tuned incumbent. Safety is a separate comparison; incumbents were tuned in-sample. |
| H7 | No resolved return difference from POMCPOW at the tested configurations. The +0.50 [−0.65, +1.65] contrast is planner minus POMCPOW. |
| H8 | Positive CE gaps were measured in each domain separately. Their magnitudes cannot rank failure severity across different rewards, discounts, and horizons. |

Warehouse reward includes **+4 on reaching the goal**, in addition to +1/metre,
−0.25/block, and −60/collision. Input-substitution behavior does not establish
that state information matters while parameter information does not. Failure
to reject zero is not equivalence; no equivalence tolerance was predeclared.

The original warehouse `mover-mean − ce-mean` and crack `prior-c − prior-c-r2`
comparisons disagree between t and percentile-bootstrap intervals about excluding
zero; retain both methods. Pooled Fisher tests on repeated components are
withdrawn. Corrected safety analysis averages binary outcomes within seed and
bootstraps whole seeds (20,000 resamples, analysis RNG seed 1), with per-replicate
exact McNemar summaries. All-zero bootstrap samples provide no useful upper
risk bound. The historical “388 per arm” was an unpaired normal approximation,
not a power guarantee for the paired repeated-run design.

For corrected crack results, the primary family is `planner − ce-mean` and
`planner − planner-olf-cm`: positive mean **and Holm-adjusted two-sided p < 0.05**
are required. Other contrasts are exploratory. `G = P + C` is arithmetic between
these policies, not a unique decomposition of optimal control value.

## Historical record (superseded interpretations)

2026-11-19. Branch `t1-t2-ce-voi`; “nothing committed” described the pre-baseline state only. Written for a second
reviewer starting cold. Every number cites the file and line that holds it:

- **R:Lx** — [RESULTS.md](RESULTS.md) (warehouse, generated by
  `WareHouse/warehouse_robots/analyze.jl`).
- **C:Lx** — [crack/RESULTS.md](crack/RESULTS.md) (crack inspection, generated by
  `examples/crack_inspection/analyze.jl`).
- **TP:Lx** — [../THEME-PLAN.md](../THEME-PLAN.md) (the plan, written 2026-10-24,
  before any of these runs).
- **OW** — [OPEN-WORK.md](OPEN-WORK.md) (follow-up plan with decision rules,
  written 2026-11-18, before the runs it governs).

Numbers are mean paired Δreturn with a 95% Student-t CI unless stated.
"Averaged" means each policy's replicates are averaged per seed before
differencing (R:L120, C:L66).

---

## 1. Setup in one page

**Domains.**
- *Warehouse* (K = 1 crossing). A robot carrying a hidden payload (U(0, 90) kg)
  crosses a lane where a mover may be hidden behind a rack. Actions `fast`,
  `slow`, `stop` per 0.5 s block. Reward: +1 per metre, −0.25 per block,
  −60 per collision and +4 on reaching the goal (`WareHouse/warehouse_robots/model.jl:279-289`; reward description corrected 2026-11-19). Odometry
  every block; lidar reading of the mover only when line of sight clears.
  Dynamics are a Dyad/MTK-compiled component model.
- *Crack inspection*. A component with hidden crack length `a` and hidden growth
  constant `C`. Actions include `inspect` (noisy reading of `a`, cost 0.30, same
  transition as running: `examples/crack_inspection/model.jl:84, 112-116`) and
  repair. Physics are hand-written, not a Dyad model (OW §Gaps 4).

**Policies.** Every belief-planner variant uses the same particle filter on the
full particle set; only what the planner is handed at the root (its **view**)
or how it searches differs.

| name | what the planner is given / does |
|---|---|
| `planner` | full weighted particle set; sparse lookahead, depth 2 (warehouse: 60 particles, n_obs 6, n_leaf 24; crack: 50, 4, 8) |
| `ce-mean` | **certainty equivalence (CE)**: one particle at the belief's weighted mean (`filter.jl:167-173`) |
| `ce-map` | CE at the mode of a weighted KDE over the hidden fields (`filter.jl:192-213`) |
| `payload-prior` / `payload-oracle` | every particle's payload set to the prior mean 45 kg / to the true payload |
| `payload-recentred` / `payload-narrow` | the filter's payload spread shifted to centre on the truth / same, spread shrunk 30× (`filter.jl:224-226`) |
| `mover-mean` | every particle's mover fields set to their weighted means; payload and ego kept (`filter.jl:179-184`) |
| `planner-olf` | **open-loop feedback (OLF)**: full belief, but the search expects no observation within the lookahead (`policies.jl:226-230`); warehouse 72 leaf rollouts per root action vs the planner's 432 |
| `planner-olf-cm` | OLF with n_leaf 144, i.e. compute-matched at 432 (warehouse only) |
| `slow-zone` / `periodic` | tuned incumbents (warehouse / crack), tuned in-sample on the same 200 seeds |
| `pomcpow`, `pomcpow-h` | stock POMCPOW 0.3.11 on the same filter; `-h` uses the planner's rollout policy |
| crack `prior-c` / `oracle-c` / `oracle-state` | C frozen at prior / C at truth / true (a, C) |

**Terms.**
- **Caution**: hedging over the spread of the current belief.
- **Probing**: valuing an action for the observations it will produce (the "dual
  effect" that CE deletes; Bar-Shalom & Tse).
- Decomposition used: G = planner − CE, P = planner − OLF (probing),
  C = OLF − CE (caution). Per seed, P + C = G exactly.

**Design.** 200 seeds (`SEED + 1 … + 200`); every policy runs the identical
episodes (payload, mover phase/speed, true C checked equal per seed).
Environment and policy randomness come from separate RNG streams
(`policy_seed`, `run.jl:30-42`). Each belief policy was run under 2–3
independent policy-RNG **replicates** (salts in OW §0.4): warehouse 3 for most
views (2 for `ce-map`, 1 for POMCPOW and incumbents), crack 2. The **noise
floor** of a policy is policy − same policy with a different replicate.
Statistics: Student-t on paired per-seed differences; 20k bootstrap
(agrees everywhere); Clopper–Pearson for rates; exact McNemar for paired
collisions. No multiple-comparison correction is applied anywhere.

---

## 2. Scorecard

| # | Initial hope (source) | Verdict | Key evidence |
|---|---|---|---|
| H1 | Belief planning beats CE on identical episodes (TP:L72-77) | **Held**, both domains | warehouse +3.91 [+2.27, +5.56] (R:L124); crack +8.64 [+7.05, +10.24] (C:L70) |
| H2 | The CE gap is not a multimodality artifact: MAP check (TP:L89-95) | **Held** | CE-MAP +3.74 [+2.03, +5.45] (R:L125); crack +10.55 [+8.97, +12.13] (C:L73) |
| H3 | The gap is the dual-control probing term; slowing "buys both safety and observability" (TP:L60-70) | **Split**: not in the warehouse, yes in crack | warehouse P −0.11 [−0.74, +0.52] (R:L142); crack P +1.26 [+0.93, +1.58] (C:L71) |
| H4 | Payload inference is why belief planning wins: model as virtual sensor (TP:L148-156) | **Did not hold**; mover-position belief carries the gap | planner − payload-prior +0.71 [−0.15, +1.58] (R:L131); planner − mover-mean +3.37 [+1.80, +4.95] (R:L138) |
| H5 | Payload inferred to ±3–5 kg from motion alone (TP:L174-182) | **Held** as a capability claim | end-of-episode sd median 3.38 kg (R:L226) |
| H6 | Planner beats the tuned incumbent | **Warehouse: on return, not on safety. Crack: marginal on return, worse on safety** | +1.45 [+0.81, +2.09], collisions 13/600 vs 0/200 (R:L126); crack +0.60 [+0.10, +1.09], ruptures 20/400 vs 3/200 (C:L78) |
| H7 | Named-solver comparison (TP:L136-142) | **"Matches", not "beats"** | planner − POMCPOW +0.50 [−0.65, +1.65] (R:L128) |
| H8 | Crack as backup domain: information bought by an action, so CE should fail harder (TP:L341-342) | **Held** | gap +8.64 vs +3.91; probing resolved only there |

---

## 3. Hope by hope

### H1. Belief planning beats CE

**Hoped.** TP:L72-77: on a compiled component model, belief-space lookahead is
worth it over CE, measured on paired episodes. Outcome tree TP:L334-335: gap > 0
resolved → paper as planned.

**Ran.** `ce-mean` vs `planner`, same planner and budget, filter on the full
set (HANDOFF §4.1). Warehouse 3 replicates × 200 seeds; crack 2 × 200.

**Found.**
- Warehouse per replicate: +3.87 [+1.84, +5.91] (R:L51), +4.39 [+2.25, +6.53]
  (R:L90), +3.48 [+1.41, +5.55] (R:L105). Averaged +3.91 [+2.27, +5.56],
  collisions 13/600 vs 64/600 (R:L124).
- Noise floors are small against this: planner −0.25 and +0.42 (R:L71-72),
  ce-mean +0.26 and +0.02 (R:L73-74).
- The gap is carried by collisions. The planner has the *lower* return on
  149/200 seeds (R:L51, "43 / 149 / 8") because it slows and stops (1.28 vs
  0.17 stops/episode, R:L15, R:L18), but CE collides 10.5% vs 2.0% (R:L15,
  R:L18) at −60 each.
- POMCPOW, a different belief solver, also beats CE: +3.60 [+1.81, +5.40]
  (R:L130). The gap is not specific to our planner.
- Crack: +8.58 (C:L39) and +8.71 (C:L57); averaged +8.64, ruptures 20/400 vs
  177/400 (C:L70). CE never inspects (C:L24). The gap sits in fast-growing
  components: +22.55 in the fast-C tercile, −0.35 in the slow one (C:L88).

**Why we read it this way.** Three replicates agree in sign and all exclude 0;
the gap is ~10× the noise floor; a second solver reproduces it.

**What could make it wrong.** CE with one particle makes the n_obs and n_leaf
branches identical copies (HANDOFF §4.1): the comparison is "same planner, less
information", which is the CE definition but also less search diversity.

### H2. Robust to the choice of point estimate

**Ran.** `ce-map` (KDE mode, so it is always a real particle and cannot sit
between modes).

**Found.** Warehouse +4.17 (R:L52), +3.67 (R:L91), averaged +3.74 (R:L125; 2
replicates, not 3). Crack +10.55 (C:L73): MAP is worse than the mean there.

**Why.** MAP ≈ mean in the warehouse, so multimodality is not the driver.

### H3. The gain is probing (dual control)

**Hoped.** TP:L62-64: CE "deletes exactly that probing term"; TP:L70: slowing
near the gate "buys both safety and observability".

**Ran.** OLF: same belief, same depth, no anticipated observation inside the
search. Two warehouse variants: plain OLF (72 leaf rollouts per root action)
and compute-matched OLF-cm (432, decided before any OLF result was seen). Crack
OLF excludes `inspect` from its action set
(`examples/crack_inspection/policies.jl:206-212, 241`). Decision rules fixed
beforehand (OW §W3: "P > 0 resolved" vs "P ≈ 0, C ≈ G").

**Found.**
- Warehouse: P = +0.29 [−0.40, +0.99] plain (R:L140), −0.11 [−0.74, +0.52]
  compute-matched (R:L142). Every per-replicate CI includes 0 (R:L67, L69,
  L101, L103, L115, L117). Caution C = +3.62 and +4.02 (R:L141, R:L143) ≈ G.
- Crack: P = +0.94 [+0.46, +1.43] (C:L40), +1.57 [+1.13, +2.02] (C:L58);
  averaged +1.26 [+0.93, +1.58] (C:L71). C = +7.39 [+5.71, +9.06] (C:L72).
  OLF makes 0.00 inspections (C:L22-23) and instead repairs 15.2 vs 5.5
  times/episode (C:L20, C:L22).

**Why we read it this way.** In the warehouse no action exists mainly for
information: lidar readings arrive whenever line of sight clears, whatever the
robot does. In crack, `inspect` changes nothing physically; its only value is
information, and without it the policy pays for expensive blind repairs.
Probing appears exactly where an information-gathering action exists.

**What could make it wrong.**
1. **QMDP-style leaves** (OW §Gaps 1). Leaf rollouts act on each particle's true
   state, so every variant assumes perfect information beyond the 2-step tree.
   P measures probing *within the lookahead only*. A 1 s lookahead may be too
   short to value observability in the warehouse. Not tested.
2. **Crack OLF is not compute-matched** (0.93 vs 6.24 wall s/episode,
   C:L20, C:L22). In the warehouse, matching moved P by −0.40 (R:L140 vs R:L142).
3. **Crack OLF definition changed mid-stream.** The first version (inspect
   allowed but valued without its reading) still inspected ≈3.4×/episode
   through leaf-sample noise (C:L9). It was changed on that inspection count,
   before any OLF return was tabulated; those runs were deleted.
4. **Probing costs ruptures in crack**: planner 20/400 vs OLF 9/400 (C:L71);
   Fisher exact p = 0.057 (computed for this brief, not in the results file);
   McNemar 8/1, p = 0.039 in replicate 1 (C:L40), 6/2, p = 0.29 in replicate 2
   (C:L58).

### H4. Payload inference is the mechanism

**Hoped.** TP:L148-156: belief planning wins because the hidden quantity is
physical and the plant model doubles as the likelihood (virtual sensing). The
plan already stated the fallback (TP:L169-171): if full ≈ frozen payload, the
story retreats to mover intent and ±3–5 kg stays a capability claim.

**Ran.**
1. `payload-prior` and `payload-oracle` (T2.1). Applied to the planner's input,
   not inside the filter — a deviation from TP:L160-163, because a filter with a
   frozen payload mis-tracks the robot's own position by up to 0.68 m (HANDOFF
   §4.3).
2. **Added after seeing the null result** (rescue attempt, not pre-planned):
   `payload-recentred` and `payload-narrow`, to separate the payload belief's
   spread from its location.
3. Replicate 3 for all payload views, with a decision rule fixed beforehand
   (OW §W1: both `recentred − narrow` and `planner − payload-prior` must exclude
   0, else payload is not part of the mechanism).
4. `mover-mean` (OW §W2): collapse only the mover belief.

**Found.**
- Value of payload information: planner − payload-prior +1.19, +0.91, +0.03 per
  replicate (R:L58, L92, L106); averaged +0.71 [−0.15, +1.58] (R:L131).
- Knowing the payload exactly is worth nothing over the prior mean: oracle −
  prior −0.01 [−0.98, +0.97] (R:L133).
- Spread effect: recentred − narrow +1.89, −0.05, +0.49 per replicate (R:L64,
  L98, L112); averaged +0.78 [+0.15, +1.40] (R:L137). Rule outcome: "either CI
  includes 0" → payload is not part of the mechanism.
- Mover belief: planner − mover-mean +2.92, +3.93, +3.27 per replicate (R:L65,
  L99, L113); averaged +3.37 [+1.80, +4.95], collisions 13/600 vs 57/600
  (R:L138). What remains after collapsing the movers: +0.54 [−0.23, +1.31]
  (R:L139). The CE gap barely depends on the true payload: +3.25, +3.22, +5.00
  by payload tercile (R:L149, replicate 1).

**Why we read it this way.** The pre-set rule says retreat, and it coincides
with the plan's own fallback. Collapsing the mover belief alone reproduces a
gap whose CI overlaps G.

**Open signal the reviewer should judge.** Three payload comparisons lean the
same way by +0.7 to +0.9: oracle − planner −0.72 [−1.40, −0.04] (R:L132),
recentred − oracle +0.92 [+0.27, +1.58] (R:L135), recentred − narrow +0.78
(R:L137). Replicate 1 drives most of it, and in replicate 1 the point-payload
views drew unlucky policy-RNG runs: noise floors narrow −1.42 [−2.91, +0.07]
(R:L82), oracle −1.13 [−2.84, +0.58] (R:L78). Physically, ±3 kg is about
±4 cm of braking distance (OW §W1), so a physical effect is hard to explain. An
untested non-physical explanation: payload spread diversifies particle
trajectories in the lookahead and acts as a robustness margin. Not claimed. We
did not add replicates after replicate 3.

### H5. Payload estimated to ±3–5 kg (virtual sensing)

**Ran.** Per-step posterior export from the planner's filter (T2.2), all 200
episodes, replicate 1.

**Found.** Prior sd 26 kg (R:L212). Median sd 2.98 kg at 1 s (R:L217). At each
episode's end: sd median 3.38 kg (IQR 2.98–4.07); 66% in [3, 5] kg, 26% below
3 kg; |mean − true| median 1.61 kg (R:L226). Figure `posterior-sigma.png`.

**Caveat.** The sd *widens* during cruise, from ~2.1 kg at 2 s to ~3.3 kg
(R:L219-222), because the filter's roughening (`MP_ROUGHEN = 1.2` kg/block,
`filter.jl:26`) outpaces the information available at constant speed
(HANDOFF §6). The ±3–5 kg band partly reflects that tuning constant, not only
information.

### H6. Planner vs the tuned incumbent

**Found, warehouse.** +1.51 (R:L53), averaged +1.45 [+0.81, +2.09] (R:L126);
better on 196/200 seeds (R:L53); 1.28 vs 6.07 stops and 11.04 vs 14.94 s to
cross (R:L14-15). Collisions 13/600 (2.2%) vs 0/200 (R:L126); replicate-1
McNemar 4/0, p = 0.125 (R:L53). Detecting 2% vs 0% needs ~388 seeds per arm
(R:L161). The incumbent was tuned in-sample on the same seeds (favours it).

**Found, crack.** Replicate 1 alone: +0.28 [−0.30, +0.85] with ruptures 9/0,
McNemar p = 0.0039 (C:L47). Averaged +0.60 [+0.10, +1.09], ruptures 5.0% vs
1.5% (C:L78).

**Reading.** Warehouse: faster and higher return, safety unresolved (planned in
TP:L114-120). Crack: the planner is not safer than the schedule and may be
less safe. No safety claim in either domain.

### H7. Named solver

POMCPOW and POMCPOW-h vs planner: +0.50 [−0.65, +1.65], +0.31 [−0.82, +1.44]
(R:L128-129); one replicate each; one fallback decision when every root sample
was terminal (R:L170). Supports "a stock solver runs on our models and matches
the planner", not "our planner is better".

### H8. Crack as the domain where CE fails harder

TP:L341-342 predicted it. Gap +8.64 vs +3.91, and probing is resolved only
there. Same pattern as the warehouse payload for the hidden *parameter* C:
planner − prior-c +0.35 [−0.08, +0.78] (C:L76); oracle-c − planner −0.53
[−0.94, −0.13] (C:L75). The hidden *state* matters: perfect (a, C) is worth
+1.94 [+1.39, +2.49] (C:L74).

---

## 4. Cross-cutting pattern

In both domains, handing the planner the true hidden **parameter** as a point
does not help and slightly hurts (warehouse R:L132, crack C:L75), while
information about the hidden **state** carries the value (warehouse mover belief
R:L138; crack oracle-state C:L74). The paper can state the pattern; it has no
tested explanation.

---

## 5. Process: what could bias the record

- **Harness history.** An earlier warehouse headline (9.61 vs 7.38) came from an
  unpaired comparison: the planner consumed the environment RNG
  (`WareHouse/warehouse_robots/STATUS.md:52-70`). Crack had the same bug until
  2026-11-17 (TP:L32). Both fixed by the separate streams.
- **Determinism checks.**
  - Seeds 1–60 reproduce the old n = 60 table (R:L176-178).
  - Planner seeds 1–3 reproduced exactly before every new batch.
  - Replicate 2 matched 743 previously logged partial episodes.
  - Two hosts gave identical episodes.

  The last three were checked in-session and are not recorded in a file.
- **Decided before the data:** the T1 outcome tree (TP §6); the W1–W3 and K1
  rules (OW); the compute-matched OLF.
- **Decided after seeing data:**
  - Replicate 2, added when the oracle came out below the full planner (HANDOFF §4.6).
  - The recentred/narrow views, as a rescue attempt.
  - The crack OLF redefinition (H3, item 3).
  - `ce-map` has no replicate 3.
- **Incumbents tuned in-sample** on the evaluation seeds (R:L5, C:L5-7).
- **No multiple-comparison correction**; 125 paired-difference rows across the
  two files (R:L51-143, C:L39-80), including the noise floors.

## 6. Known limitations not addressed

- QMDP-style leaves (OW §Gaps 1).
- K = 1 only; K = 3 excluded (TP:L121-122).
- Crack physics hand-written, which weakens the "component model" thesis for
  domain 2 (OW §Gaps 4).
- No MPC comparison; T1.3 is a related-work argument only (TP:L124-134).
- Sensor sweep T2.3 not run (TP:L184-188).
- Collision rates under-powered (R:L157-163).

## 7. Questions for the reviewer

1. Does "warehouse gain is caution, not probing" survive the QMDP-leaf caveat,
   or is a 2-step lookahead simply too short to see probing?
2. Is dropping `inspect` from crack OLF the right OLF definition? Should crack
   P be re-measured with a compute-matched OLF before it is claimed?
3. Is the payload retreat right, or does the consistent +0.7 spread signal
   deserve a hedged sentence?
4. Can the warehouse paper say "beats the incumbent" with 13/600 vs 0/200
   collisions, given that the incumbent was tuned in-sample?
5. Does the parameter-oracle pattern (Section 4) point to a planner artifact
   that undermines any other row?

## 8. Reproduce

From the repo root, Julia 1.12, `--project=WareHouse/warehouse_robots/env`:

```
# one chunk (warehouse); crack: examples/crack_inspection/run.jl, OUT=paper/t1t2/crack/runs
MODE=paired POLICY=planner LABEL=planner-r2 POLICY_SALT=11400714819323198485 \
  FIRST=1 LAST=50 OUT=paper/t1t2/runs JULIA_NUM_THREADS=1 \
  julia +1.12 --startup-file=no --project=WareHouse/warehouse_robots/env \
  WareHouse/warehouse_robots/run.jl

# tables
RUNS=paper/t1t2/runs OUT=paper/t1t2 julia +1.12 --startup-file=no \
  --project=WareHouse/warehouse_robots/env WareHouse/warehouse_robots/analyze.jl
RUNS=paper/t1t2/crack/runs OUT=paper/t1t2/crack julia +1.12 --startup-file=no \
  --project=WareHouse/warehouse_robots/env examples/crack_inspection/analyze.jl
```

Policy names and labels: `POLICY_MAKERS` in each `run.jl`. Salts: replicate 1
`0`, r2 `11400714819323198485`, r3 `13787848793156543929`. Raw per-episode
CSVs: `paper/t1t2/runs/`, `paper/t1t2/crack/runs/`.
