# T1/T2 claims: proposed fixes and validation plan

2026-11-19. Follow-up to [CLAIMS-REVIEW.md](CLAIMS-REVIEW.md) and the code/data
review. The plan below was fixed before corrected experiments. Execution is
complete and recorded in [corrected-v1/README.md](corrected-v1/README.md) and
[the corrected scorecard](corrected-v1/SCORECARD.md); existing results
remain the historical record.

**Recommendation:** correct the crack filter, rerun the affected comparisons,
and narrow the information-value claims. Keep the measured warehouse CE gap
as evidence about the tested implementation. Treat the crack probing result
as provisional until the filter and computational-budget controls pass.
Retaining the original dual-control narrative is not an acceptance criterion.

## 1. Preserve the evidence and fix the wording first

Keep the existing CSVs and generated results intact. Put corrected runs in
`paper/t1t2/corrected-v1/crack/runs/`, with their analysis in its parent
directory. If warehouse behavior changes, give it a separate
`paper/t1t2/corrected-v1/warehouse/` tree. Never merge old and corrected runs
under the same policy label in one analysis directory.

The T1/T2 source, results, and this plan are now committed at baseline
`b84f80a328cb2aea6d3905f492517ffde87dccb2` (`b84f80a`). Record that baseline
and the actual corrected-code revision in the run manifest, together with
any relevant working-tree changes, Julia version, seed ranges, policy salts,
parameters, and intended comparisons. Record SHA-256 hashes of the exact
Project.toml and Manifest.toml used for each run; a commit does not capture
uncommitted environment changes.

Verified baseline Manifest.toml hashes on 2026-11-19:

| Environment | SHA-256 |
|---|---|
| `WareHouse/warehouse_robots/env/Manifest.toml` | `a54c8df76172257b603027f9a62df83bf7e2af3c24f6e7cea9ff97757c565e7c` |
| `WareHouse/warehouse_robots/env-pomcpow/Manifest.toml` | `68de558bbc8c603a46147c58f6a937dd5236a52249897cdc00ab13e70fac74f4` |

Recompute hashes when launching experiments rather than assuming these
baseline values still apply. Preserve the original decision rules in
OPEN-WORK.md; append a dated correction explaining why their interpretation
changed. Mark older “nothing committed” statements as historical where they
would otherwise describe the current repository state.

Apply these editorial changes to CLAIMS-REVIEW.md, the active conclusions
in OPEN-WORK.md, [THEME-PLAN.md §9](../THEME-PLAN.md#9-execution-log--t1t2-work-package-in-progress),
and [CAPABILITIES.md §§1.2–1.3 and 1.5](../../juliacon-talk/CAPABILITIES.md).
Keep dated historical entries recognizable and add an explicit superseding
correction. Update analyzer-generated labels in the analyzer source when
producing corrected tables.

| Location | Proposed replacement or qualification |
|---|---|
| H1 | Keep the measured positive CE gaps, identifying the implementation version. Mark corrected crack estimates as pending. Remove the “10× noise floor” argument: a signed difference between replicates is not a measure of noise magnitude. |
| H2 | “The gap persists with both mean and KDE-mode point estimates.” This robustness check does not establish that multimodality plays no role. |
| H3, warehouse | “No resolved return benefit from observation branching at depth 2 with fully observed leaf rollouts: −0.11 [−0.74, +0.52].” Actions affect visibility through ego position; remove “whatever the robot does.” |
| H3, crack | “The current planner outperformed the implemented OLF baseline by +1.26 [+0.93, +1.58]; attribution to anticipated inspection information awaits the filter and budget checks.” |
| H4 | “The root payload substitution did not yield a resolved return difference.” Retain the +0.78 spread comparison as exploratory. Remove “worth nothing” and “payload is not part of the mechanism.” |
| H4, mover attribution | Report the mover-collapse contrast and its residual against CE directly. Overlap between two confidence intervals does not establish equal effects or an additive causal decomposition. The collapse affects mover position, speed, controller state, and speed command, not position alone. |
| H5 | Report posterior SD, estimation error, and empirical coverage separately; use “without a direct payload sensor” for the sensing setup. |
| H6 | “Higher mean return under the specified reward, with more observed failures than the tuned incumbent.” Report the safety comparison separately and retain the in-sample tuning disclosure. |
| H7 | “No resolved return difference from POMCPOW at the tested configurations.” Write the positive differences as **planner minus POMCPOW**. |
| H8 | Report a positive CE gap in each domain separately. Remove the inference that +8.64 versus +3.91 establishes a stronger failure across different reward scales, discounts, and horizons. |
| Cross-cutting pattern | Describe the behavior of the input-substitution variants. Withdraw the conclusion that state information matters while parameter information does not. |

Also add the warehouse's **+4 goal bonus** to the reward description. Replace
“bootstrap agrees everywhere” with a qualified statement: the original
warehouse `mover-mean − ce-mean` and crack `prior-c − prior-c-r2` comparisons
disagree between the t and percentile-bootstrap intervals about excluding
zero. Preserve both estimates rather than choosing the favorable method.

An equivalence claim would require a scientifically justified tolerance and
an appropriate equivalence analysis. Do not select a tolerance from these
observed intervals merely to recover “matches” or “worth nothing.”

## 2. Correct survival conditioning before rerunning crack claims

**Files:** [crack run.jl](../../examples/crack_inspection/run.jl),
[filter.jl](../../examples/crack_inspection/filter.jl), and
[policies.jl](../../examples/crack_inspection/policies.jl).

The environment reveals survival by continuing the episode. The search
already conditions its predicted belief on survival in `propagate`; the
online filter does not. Under `run` and `repair`, the constant observation
does not downweight ruptured particles. A later repair can consequently
restore particles representing components that should already be impossible.

The review reproduced the original OLF episodes below. Each had positive
weight on ruptured particles at a subsequent live decision:

| Seed index, replicate 1 | Return | Live decision roots with ruptured particles | Maximum ruptured probability mass |
|---|---|---|---|
| 1 | 16.6362686496 | 4 | 0.02 |
| 2 | 17.0025356698 | 1 | 0.02 |
| 3 | 16.1697398921 | 2 | 0.02 |

This establishes a filter inconsistency. It does **not** establish how much
of the measured probing gap it explains; the corrected rerun must answer that.

Implement the update for a continuing episode as

```text
w_i' ∝ w_i × likelihood(o | action, predicted_particle_i)
             × indicator(predicted_particle_i is nonterminal)
```

Pass only the observed continuation/termination flag to the filter, never
the hidden true state. Record terminal outcomes and rewards normally; a
terminal episode needs no subsequent decision belief. Apply the survival
update to every belief-policy variant, including CE and OLF.

Normalize stably, using log weights where necessary. Resampling and any
fallback must preserve zero probability for terminal particles in a live
episode. If no particle supports the observed survival, report a filter
support failure explicitly. Do not reset uniformly over impossible states,
silently omit the episode, or publish a selectively completed suite. First
count affected episodes in the preflight below. Its driver should record a
support failure, stop that episode, and continue to the next seed. A recovery
method, if needed, requires its own documented implementation and validation
before the full comparison suite launches.

Log removed terminal mass, effective sample size, support failures, and the
terminal mass remaining before each decision. These diagnostics should draw
no randomness.

**Required checks:** a mixed live/ruptured synthetic belief updates to the
correct normalized live weights; impossible support is reported; terminal
episodes remain counted; and all corrected live roots have zero terminal
probability mass. Verify the original seeds 1–3 before changing behavior,
then verify deterministic replay of the corrected implementation. Corrected
returns are not required to match the historical returns.

**Preflight before the full suite:** after those checks, run plain
`planner-olf` with the corrected survival filter on seed indices 1–200,
`POLICY_SALT=0`, and the existing `n_leaf=8` budget. Write diagnostics to
`paper/t1t2/corrected-v1/crack/preflight/`, outside the analysis input directory.
The historical cost of roughly one second per episode suggests a few minutes
plus startup; record actual runtime rather than making that a requirement.

Record a status for every seed, its first unsupported-survival block if any,
positive-weight surviving-particle count, removed terminal mass, and any
separate numerical error. Report affected episodes out of all 200, not a
failure rate over only completed episodes. Stopping an affected episode means
this counts its first failure, not every failure that might occur under an
unimplemented recovery. Preserve partial traces for diagnosis without treating
partial returns as complete outcomes. An actual environment rupture remains
a valid completed episode, not a filter support failure.

If any support failures occur, use those traces to implement and validate
recovery, then rerun this fixed preflight before launching the full suite.
If none occur, proceed with support checks still enabled for every policy and
salt; zero failures in this pass do not certify the other configurations.
The preflight is a diagnostic pass, not a source for policy tuning or a
replacement for the declared comparison suite.

Audit the same invariant in the warehouse filter, including after roughening
and rejuvenation. A zero final terminal mass alone must not hide a proposal
that revived an already-terminal trajectory. The review established the
problem in crack only; it did not certify the warehouse filter. If this audit
finds a violation, apply a domain-appropriate correction and rerun every
warehouse comparison retained in the claims, including POMCPOW's shared filter.

## 3. Separate parameter substitutions from informed oracles

Keep the historical labels for traceability, but describe `prior-c`,
`oracle-c`, `payload-prior`, and `payload-oracle` as **root parameter
substitutions**. They preserve the old state marginal and particle weights;
they do not construct a posterior conditioned on the substituted parameter.
Likewise, substituting a prior mean is not a policy that retains full prior
uncertainty while learning nothing about the parameter.

For crack, add a diagnostic `known-c` controller that receives the true `C`
once at initialization. Start at the known `A0` and propagate crack length
through the model using only its own actions. Repair resets `a` to `A0` and
leaves `C` unchanged. Do not roughen a known constant, and do not supply the
true current crack length through `see_state!`. Feed the reconstructed
singleton state to the same planner.

Under this deterministic model, `known-c` and `oracle-state` have the same
information. Check reconstructed states against the environment along
histories containing both operation and repair. Check planner action values
and decisions against `oracle-state`, accounting for numerical tolerance
and ties. Any substantive difference is an implementation problem to resolve,
not evidence that state information is intrinsically more valuable than `C`.

This is a correctness diagnostic, not another independent supporting
experiment. An informed approximate planner is also not automatically an
optimal-performance upper bound.

For warehouse, the minimum fix is relabeling and narrowing the conclusion.
If a physical value-of-payload-information claim remains essential, add a
separate `known-payload` filter initialized conditional on the true payload,
keep that payload fixed throughout propagation, and disable its roughening.
Other uncertain fields continue to be estimated. Do not substitute the truth
into an already-correlated posterior and call that conditioning. This extra
experiment is optional if the paper drops the information-value claim.

## 4. Re-evaluate crack OLF with an explicit budget control

Keep `inspect` excluded from OLF: when its reading is ignored, it has the
same physical transition as `run` and an additional cost. Both policies must
still condition on survival. The exclusion does not justify leaving OLF with
an uncontrolled difference in planning accuracy.

Keep the corrected full planner's existing depth, particle count, observation
sampling, and rollout heuristic. Add `planner-olf-cm` as a distinct variant.
For the **current crack search code**, before terminal pruning:

| Variant | Scheduled leaf rollouts per decision |
|---|---|
| Full planner, `n_obs=4`, `n_leaf=8` | `(6 + 6 + 24) × 8 = 288` |
| Plain OLF, `n_leaf=8` | `2 × 2 × 8 = 32` |
| Proposed OLF control, `n_leaf=72` | `2 × 2 × 72 = 288` |

The full planner branches on inspection outcomes even at the final tree
level. The two non-inspection root actions each schedule six leaf calls;
the inspection root schedules 24. That is why the warehouse's `n_leaf=144`
should not be copied into crack.

Instrument actual rollout starts, transition evaluations, and decision time.
Call this control **matched on nominal leaf-rollout count**, since tree
expansion work and terminal pruning still differ. Measure timing separately
on the same host. Do not equate this count with identical runtime or identical
estimator variance.

Use `G = planner − CE`, `P = planner − OLF-cm`, and `C = OLF-cm − CE`
with the same seed sets and replicate averaging. `G = P + C` is an arithmetic
identity between these policies; it does not establish a unique decomposition
of optimal control value into caution and probing.

If the result remains sensitive to leaf sampling, an optional diagnostic is
the weighted sum of deterministic rollout values over every particle at a
leaf, for both planners. That removes leaf-sampling noise conditional on the
particle belief, but retains observation-sampling error, finite-particle
error, and the fully observed rollout assumption. Label it separately and
report its cost; it is not an exact POMDP solution.

Do not lengthen the warehouse horizon or replace its leaves as part of this
minimum repair. Those changes are a new experiment. The scoped warehouse
statement in section 1 is sufficient; the existing data cannot establish
that probing is absent at longer horizons.

## 5. Use analysis that respects seeds and repeated runs

**Files:** [warehouse analyze.jl](../../WareHouse/warehouse_robots/analyze.jl)
and [crack analyze.jl](../../examples/crack_inspection/analyze.jl).

Keep the independent statistical unit as the environment seed. For return,
average each policy's replicates within a seed, then difference policies.
For safety, do the same with the binary collision/rupture outcomes:

```text
d_i = mean_r(failure_A[i, r]) − mean_r(failure_B[i, r])
estimated risk difference = mean_i(d_i)
```

Report risk differences in percentage points. Bootstrap whole seed records,
keeping every policy and replicate for a selected seed together. Use 20,000
resamples and record the analysis RNG seed. Retain per-replicate exact
McNemar tests as secondary paired summaries. Remove the pooled Fisher test;
do not replace it with McNemar over pooled replicate pairs, which still
treats repeated components as independent. Pooled event counts can remain
descriptive, with the number of unique components shown alongside them.

Rare events and boundary cases need explicit treatment. A bootstrap of an
all-zero event sample gives no useful upper risk bound. Preserve single-run
exact rate intervals where applicable and avoid claiming equal safety from
a null comparison. The historical “388 per arm” calculation is an unpaired
normal approximation, not a power guarantee for this paired repeated-run
design. Any future safety-powered study should use a design-specific power
calculation fixed before its outcomes are examined.

For the corrected crack rerun, predeclare two primary return comparisons:
`planner − ce-mean` and `planner − planner-olf-cm`. Report their ordinary 95%
intervals and Holm-adjusted two-sided p-values across this two-comparison
family. A primary advantage is resolved only when its mean paired difference
is positive **and its Holm-adjusted two-sided p-value is < 0.05**. A positive
point estimate alone, or exclusion of zero by an unadjusted interval alone,
does not pass this rule. Report other contrasts as exploratory, with their
intervals and complete results. This prospective rule does not retroactively
make the historical 125 comparisons confirmatory.

For posterior accuracy, extend the warehouse analyzer to report, separately,
posterior SD, absolute error quantiles, and the shares within 3 kg and 5 kg.
At the last filter step in the original 200 planner episodes, the review
computed 152/200 within 3 kg and 188/200 within 5 kg; median absolute error
was 1.61 kg. Add these calculations to the reproducible analysis before
citing them as generated results. Show sample counts at fixed times as
episodes terminate. If calibrated credible intervals are claimed, export
weighted particle quantiles and measure their empirical coverage; a
mean-plus/minus-SD interval is not automatically a credible interval.

## 6. Run a bounded correction suite, then decide what the paper can say

Use original seed indices 1–200 and the original two crack policy salts for
the correction suite: `0` and `11400714819323198485`. This measures the effect
of the corrections on the recorded benchmark; it is not fresh confirmation.

Rerun all seven existing crack belief variants whose results are retained:
`planner`, `planner-olf`, `ce-mean`, `ce-map`, `prior-c`, `oracle-c`, and
`oracle-state`. Add the new `planner-olf-cm`, also with two replicates. This
is 3,200 episodes. Run `known-c` as the oracle correctness diagnostic; one
200-seed pass suffices if its decisions are deterministic and it agrees with
`oracle-state` as expected.

Preserve the incumbent settings: periodic `(k=2, theta=0.004)` and
always-inspect `theta=0.010`. Do not tune again. Their existing episode rows
may be reused after checking that the environment, reward, observations,
termination, and baseline code are unchanged. If that condition fails,
rerun them with these fixed settings. Record all reused inputs in the manifest.

Before the full suite, run the semantic filter tests, replay seeds 1–3, and
complete the 200-seed OLF support preflight in section 2. Then complete all
declared runs, including unfavorable outcomes. Report
support failures and incomplete runs explicitly. Do not extend the run budget
in response to whether an interval excludes zero, and do not read a partially
completed suite as a final result.

| Result after corrections | Allowed conclusion / next action |
|---|---|
| `planner − ce-mean` has positive mean and Holm-adjusted two-sided p < 0.05 | Belief planning improves mean return over CE-mean in the tested configuration. Report CE-MAP separately as a robustness comparison. |
| `planner − planner-olf-cm` has positive mean and Holm-adjusted two-sided p < 0.05, with valid filters and documented budgets | Evidence that anticipating inspection outcomes improves return within this lookahead and leaf approximation. Report the safety tradeoff separately. |
| Crack probing contrast has nonpositive mean, Holm-adjusted p ≥ 0.05, or material sensitivity to the budget control | The original probing attribution is unsupported or unresolved. Retain the measured comparisons and explain the sensitivity. |
| Payload substitution remains unresolved | Report uncertainty; do not claim zero information value. |
| Properly informed crack oracle disagrees materially with state oracle | Stop oracle interpretation and diagnose the implementation. |
| A support failure or pairing failure remains | The corrected suite is incomplete; do not substitute selected successful episodes for it. |

If a stronger confirmatory claim is needed, freeze the corrected code and
analysis before running a separate batch of 200 previously unused seed
indices with two salts. Use 201–400 only after checking those seeds have not
already been inspected or used for tuning. Evaluate the same fixed policies
and incumbents, and report this batch separately. Its size is a proposed
fixed replication budget, not a guarantee of safety power or significance.
Further development after seeing that batch makes it development data too.

## 7. Deliverables and completion criteria

- Dated corrections to CLAIMS-REVIEW.md, OPEN-WORK.md, THEME-PLAN.md §9,
  and juliacon-talk/CAPABILITIES.md, with a clear historical/corrected
  distinction and consistent claims across all four documents.
- A survival-aware crack filter with semantic tests, diagnostic logs, and
  deterministic corrected replay; a complete 200-seed OLF support-preflight
  report and validated recovery if needed; a recorded warehouse invariant audit.
- A documented nominal-budget OLF variant and a `known-c` oracle diagnostic.
- Analyzer-generated paired return and seed-clustered safety summaries,
  plus reproducible payload accuracy statistics.
- A complete correction-suite manifest recording baseline `b84f80a`, the
  corrected-code revision and relevant changes, and environment hashes;
  raw CSVs, results, and a refreshed scorecard applying the explicit
  Holm-adjusted p < 0.05 rule and including null and unfavorable outcomes.

The minimum publishable repair does not require a new MPC baseline, a sensor
sweep, longer-horizon warehouse planning, or a new uncertainty mechanism.
It requires accurate descriptions of the experiments, a coherent filter,
valid comparisons, and claims limited to what those comparisons establish.

Method references: [NIST's McNemar assumptions](https://itl.nist.gov/div898/software/dataplot/refman1/auxillar/mcnemar.htm)
require independence between pairs, which pooled repeated components lack.
[Ross et al., Online Planning Algorithms for POMDPs](https://www.cs.cmu.edu/~sross1/publications/Ross-OnlinePOMDP-JAIR.pdf)
discuss the information-gathering limitations of fully observed future-value
approximations. The implementation findings and diagnostic numbers above
come from this repository and the preceding review.
