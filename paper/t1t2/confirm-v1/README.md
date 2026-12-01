# Fresh-seed confirmation, crack inspection — outcome, 2026-11-25

Plan fixed before launch, with Deviation 1 recorded and approved before any
analysis: [PLAN.md](PLAN.md). Seed indices 201–400, two salts, demeter1,
Julia 1.12.6. Generated results: [crack/RESULTS.md](crack/RESULTS.md),
[crack/primary_returns.csv](crack/primary_returns.csv); provenance:
[crack/manifest.json](crack/manifest.json),
[crack/analysis_manifest.json](crack/analysis_manifest.json).

**Complete:** 4,000/4,000 episodes, comprising 3,200 belief-policy, 200 known-C
and 600 incumbent episodes. 240,959 live decision roots, all with zero terminal
probability. 9 depletion events were recovered; no unrecovered support or
numerical failures. Known-C agrees with both state-oracle replicates in
400/400 comparisons.

## Primary family (predeclared; positive mean and Holm p < 0.05)

| Contrast | Fresh seeds 201–400 | Holm p | Resolved | Development seeds 1–200 |
|---|---|---|---|---|
| planner − ce-mean | +14.70 [+13.63, +15.77] | 2.2e-68 | yes | +15.70 [+14.57, +16.83] |
| planner − planner-olf-cm | +0.95 [+0.46, +1.43] | 1.6e-4 | yes | +1.01 [+0.59, +1.44] |

Per the plan's outcome table, both crack primaries replicate on fresh seeds,
so the development-seed qualifier can be dropped for these two contrasts.

## Exploratory (same seeds; not part of the decision rule)

| Contrast | Fresh | Development |
|---|---|---|
| planner − ce-map | +14.61 [+13.52, +15.70] | +15.67 [+14.53, +16.81] |
| planner − planner-olf (32 rollouts) | +1.12 [+0.62, +1.62] | +1.12 [+0.75, +1.49] |
| oracle-state (= known-C) − planner | +2.22 [+1.57, +2.88] | +1.92 [+1.37, +2.48] |
| **planner − periodic, return** | **+0.12 [−0.54, +0.79]** | +0.62 [+0.11, +1.12] |
| planner − periodic, rupture risk difference | +5.50 pp [+2.75, +8.50] (26/400 vs 2/200) | +3.50 pp [+1.25, +6.00] (20/400 vs 3/200) |
| planner − planner-olf-cm, rupture risk difference | +1.50 pp [−1.25, +4.25] | +0.75 pp [−2.00, +3.50] |

**The return advantage over the tuned periodic schedule does not replicate.**
On fresh seeds it is unresolved, while the planner's excess ruptures persist.
The incumbent's settings were tuned on seeds 1–200, so on these seeds it is
out of sample, as the planner is.

Mechanism counts repeat. CE-mean ruptures in 388/400 runs, makes 0 inspections
and 0.04 repairs per episode; run-to-failure ruptures in 199/200. OLF-cm makes 0
inspections and 12.6 repairs per episode, against the planner's 4.11
inspections and 5.39 repairs.
