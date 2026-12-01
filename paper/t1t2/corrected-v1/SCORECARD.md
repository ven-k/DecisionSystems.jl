# Corrected T1/T2 scorecard — 2026-11-19

Complete: **3,200 crack and 6,200 warehouse belief-policy episodes**, on the original 200 environment seeds and original salts. Another 200 known-C episodes are a correctness diagnostic. Incumbents retain their original in-sample settings. These are corrected development-benchmark results, not fresh confirmation.

| Claim | Corrected evidence | Interpretation |
|---|---|---|
| H1: belief planning versus CE | Crack +15.70 [+14.57, +16.83]; warehouse +4.08 [+2.41, +5.75] | Report separately in each domain. Crack uses the declared Holm rule; warehouse is exploratory (positive contrast). |
| H2: point-estimate robustness | Planner − CE-MAP: crack +15.67 [+14.53, +16.81]; warehouse +3.74 [+2.03, +5.45] | Report robustness to mean and KDE-mode point estimates; this does not rule out a role for multimodality. |
| H3: observation branching | Planner − nominal-leaf-count OLF-cm: crack +1.01 [+0.59, +1.44]; warehouse -0.11 [-0.74, +0.53] | Scope to depth 2 with fully observed leaf rollouts. Warehouse contrast is unresolved, not an equivalence result. Actions affect visibility through ego position. |
| H4: root payload substitution | Planner − prior +0.71 [-0.16, +1.58]; recentred − narrow +0.78 [+0.15, +1.40] | Exploratory input-substitution effects. Neither contrast measures a parameter-conditioned posterior or proves zero payload information value. |
| H4: mover collapse | Planner − mover-collapse +3.54 [+1.94, +5.14]; residual mover-collapse − CE +0.54 [-0.23, +1.31] | The collapse changes mover position, speed, controller state and command. No additive causal decomposition is inferred from overlapping intervals. |
| H5: payload estimation | Last-step n=200: SD median 3.26 kg; absolute-error median 1.67 kg; within 3 kg 154/200, within 5 kg 191/200 | Without a direct payload sensor. Spread, error and empirical tolerance coverage are separate; no calibrated credible intervals are claimed. |
| H6: incumbent comparison | Return: crack +0.62 [+0.11, +1.12]; warehouse +1.45 [+0.81, +2.09]. Risk difference: crack +3.50 [+1.25, +6.00] pp; warehouse +2.17 [+1.00, +3.50] pp | Exploratory return and safety comparisons under the specified rewards; incumbents were tuned in-sample. |
| H7: named solvers | Planner minus POMCPOW +0.50 [-0.65, +1.65]; planner minus POMCPOW-h +0.31 [-0.82, +1.45] | Respectively unresolved and unresolved exploratory contrasts at these configurations. No optimality or equivalence claim. |
| H8: second domain | Each domain has its own return and safety tables. | Do not rank CE failure severity by differences across reward scales, discounts and horizons. |

## Predeclared crack primary family

| Contrast | Ordinary 95% paired-t CI | Holm-adjusted two-sided p | Positive advantage resolved |
|---|---|---|---|
| planner − ce-mean | +15.70 [+14.57, +16.83] | 4.24077e-69 | yes |
| planner − planner-olf-cm | +1.01 [+0.59, +1.44] | 4.97e-06 | yes |

The rule requires **positive mean and Holm-adjusted two-sided p < 0.05** across these two comparisons. All other contrasts are exploratory. Return and binary safety outcomes are averaged within seed before differencing; the safety bootstrap resamples whole seeds, retaining all policies and replicates (20,000 resamples, Xoshiro(1)). Per-replicate exact rate intervals and McNemar tests are secondary. The bootstrap cannot bound unseen risk for an arm with zero observed events, and a null comparison does not establish equal safety.

Descriptive failure counts over 200 unique components per domain: crack planner 20/400 versus periodic 3/200; warehouse planner 13/600 versus slow-zone 0/200. Repeated components are not independent arms.

Known-C reproduces both state-oracle replicates exactly in all 400 comparisons. It uses only C at initialization, known A0 and its action history; action-value checks also cover operation and repair. The root C substitutions are different, deliberately limited input variants. An informed approximate planner is not an optimal-performance bound.

`G = P + C` is an arithmetic identity among the tested policies, not a unique decomposition of optimal value into caution and probing. Nominal leaf counts do not imply equal time or estimator variance. The historical “388 per arm” was an unpaired normal approximation, not a power guarantee for this repeated-seed design.

## Filter and provenance checks

- crack: 3200 completed belief episodes; 204659 live roots checked; zero remaining terminal probability; 9 explicitly recovered depletion events in 9 episodes; zero unrecovered support or numerical failures. Exact source snapshots, baseline b84f80a, environments and per-job hashes are in [crack/manifest.json](crack/manifest.json).
- warehouse: 6200 completed belief episodes; 133555 live roots checked; zero remaining terminal probability; 3 explicitly recovered depletion events in 3 episodes; zero unrecovered support or numerical failures. Exact source snapshots, baseline b84f80a, environments and per-job hashes are in [warehouse/manifest.json](warehouse/manifest.json).

History recovery replays prior proposals through all executed actions, rejects the first contradiction of observed survival and weights all sensor readings in log space. It does not receive hidden current state. Finite importance sampling can have ESS near one; every recovery records its ESS and proposal count. The incomplete attempts are preserved separately and contribute no selected outcomes to the final comparison.

Evidence: [crack results](crack/RESULTS.md), [warehouse results](warehouse/RESULTS.md), [crack safety](crack/seed_clustered_safety.csv), [warehouse safety](warehouse/seed_clustered_safety.csv), [warehouse accuracy](warehouse/payload_accuracy.csv), [crack budget check](crack/TIMING.md). Historical raw CSVs and generated results remain unchanged outside corrected-v1.
