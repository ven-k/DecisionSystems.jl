# Warehouse D5a · known payload

Across 200 development seeds with three matched policy streams per seed, revealing the payload changed the planner’s achieved discounted return by **+1.041** (95% paired Student-t interval **[+0.429, +1.654]**). The collision-risk difference was **-2.167 percentage points** (95% whole-seed percentile bootstrap interval **[-3.500, -1.000]**). 

The comparison is known payload minus ordinary planner with the same depth-2 search and full-belief root. The approximate planner’s achieved returns give an empirical comparison for this configuration. Both intervals use the 200 within-seed averages of the three paired differences. The return interval has 199 degrees of freedom. The collision interval resamples 200 whole seeds with replacement 20,000 times, using Julia Xoshiro(1).

| Replicate | Arm | Complete | Collisions | Goals | Live roots | Updates | Recovery events | Episodes recovered |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| 1 | known-payload | 200 | 0 | 200 | 4435 | 4235 | 0 | 0 |
| 1 | planner | 200 | 4 | 196 | 4395 | 4195 | 0 | 0 |
| 2 | known-payload-r2 | 200 | 0 | 200 | 4453 | 4253 | 0 | 0 |
| 2 | planner-r2 | 200 | 3 | 197 | 4381 | 4181 | 0 | 0 |
| 3 | known-payload-r3 | 200 | 0 | 200 | 4431 | 4231 | 0 | 0 |
| 3 | planner-r3 | 200 | 6 | 194 | 4338 | 4138 | 0 | 0 |

The known-payload arm observed zero collisions. Its collision count therefore stays zero in every bootstrap sample. The interval describes the paired difference on these seeds and cannot give an upper bound on this arm’s unseen collision risk.

Each arm completed all 600 unique seed–salt combinations. All matched pairs shared environment seed, initial payload, mover position and mover speed command at the stored precision. No numerical errors or unrecovered filter failures occurred.

The known-payload arm checked exact particle-level equality to the supplied mass at every live root, prediction and completed update, including any replay recovery. Weighted posterior SD was at most 1.14e-13 kg across 12719 logged updates (floating-point summation). All 13319 known-payload and 13114 ordinary planner live roots had zero terminal mass. Every recorded update also had zero terminal mass and zero revived trajectories.

The preflight verified mover spread, ordinary filtering, lidar rejuvenation, resampling, forced two-observation recovery and an ordinary-planner replay against the archive. [Validation log](validation/tests.log) · [Archive source comparison](validation/pre-implementation.diff)

[Experiment plan](PLAN.md) · [Launch manifest and hashes](manifest.json) · [Point estimates and intervals](estimates.csv) · [Per-replicate counts](replicate_counts.csv) · [Seed averages](paired_seeds.csv) · [All matched episodes](paired_episodes.csv) · [New raw runs](runs/) · [Archived planner runs](../corrected-v1/warehouse/runs/)
