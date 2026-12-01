# Corrected crack scorecard — 2026-11-19

Complete: 3,200 belief-policy episodes on 200 original environment seeds,
two original salts, plus 200 known-C diagnostic episodes. Nine depletion
events were explicitly recovered; no unrecovered support or numerical failures
remain. All 204,659 live decision roots had zero terminal probability.
The first incomplete attempt is preserved separately. These are corrected
benchmark results on development seeds, not fresh confirmation.

| Question | Corrected result | Allowed conclusion |
|---|---|---|
| Planner − CE-mean (primary) | +15.70 [14.57, 16.83]; Holm p = 4.24e-69 | Mean-return advantage resolved in this configuration. |
| Planner − OLF-cm (primary) | +1.01 [0.59, 1.44]; Holm p = 4.97e-6 | Evidence for anticipating inspection outcomes within this lookahead and fully observed leaf approximation, with nominal leaf counts matched. |
| CE-MAP robustness (exploratory) | +15.67 [14.53, 16.81] | The gap persists with mean and KDE-mode point estimates; no inference that multimodality plays no role. |
| Plain OLF (exploratory) | Planner − OLF +1.12 [0.75, 1.49] | Report alongside OLF-cm; the conclusion is not removed by this nominal-budget control. |
| Tuned incumbent (exploratory) | Planner − periodic +0.62 [0.11, 1.12] | Higher mean return under the specified reward, with more observed ruptures. Settings were tuned in-sample and not retuned. |
| Safety versus incumbent | +3.50 pp [1.25, 6.00]; 20/400 versus 3/200, across 200 unique components | Separate safety tradeoff; repeats are not independent components. |
| Safety versus OLF-cm | +0.75 pp [−2.00, 3.50]; 20/400 versus 17/400 | No resolved risk difference; no safety equivalence claim. |
| Known-C diagnostic | Identical actions and returns in all 400 comparisons with both state-oracle replicates | C plus A0 and action history supplies the same information as current state in this deterministic model. The root C substitutions are not informed conditional oracles. |

The correction substantially changes the implemented CE behavior: CE-mean
ruptures in 387/400 runs, makes no inspections and averages only about 0.03
repairs per episode. Its mean return is close to run-to-failure. The full
planner has 20/400 ruptures. These corrected estimates must not be combined
with the historical CE outcomes from the inconsistent filter. They describe
the tested point-estimate controller, not every possible CE controller.

Return intervals are ordinary 95% paired-t intervals after within-seed replicate
averaging. Only the first two rows form the predeclared Holm family; positive
mean and adjusted two-sided p < 0.05 are required. Safety intervals use whole-seed
percentile bootstrap, 20,000 resamples, Xoshiro(1). Other contrasts are exploratory.

`G = 15.701656 = P + C = 1.011771 + 14.689885` is an arithmetic identity
between these policies, not a unique decomposition of optimal control value.
The two domains' reward scales cannot be compared to rank CE failure severity.
An informed approximate planner is not an optimal-performance bound.

All 3,191 previously completed belief episodes reproduced exactly under the
recovery wrapper; only depleted episodes required its additional random draws.
The nine recovery events and their ESS/proposal counts are in `recoveries.csv`.

Evidence: [generated results](RESULTS.md), [primary tests](primary_returns.csv),
[seed-averaged returns](seed_averaged_returns.csv), [clustered safety](seed_clustered_safety.csv),
[oracle check](known-c/comparison.json), [budget measurements](TIMING.md),
[run manifest](manifest.json), [recovery validation](recovery-validation/METHOD.md).
