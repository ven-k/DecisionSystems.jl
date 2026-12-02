# Paired comparisons

> **Superseded for the crack rows.** These crack episodes were recorded before the rupture callback wrote the critical length (`examples/crack_inspection/model.jl`): the event could stop a few rounding units below 50 mm, the reward and terminal test compare lengths exactly, and some ruptures went unrecorded. The crack rows below are kept as archived and are not cited. The corrected comparison is in "Value of caution and inspection in belief-space planning" (commit 1ad762a, branch `caution-and-inspection`). The warehouse rows are unaffected.

Each interval uses 200 environment seeds. The planners' replicates are averaged within each seed. Risk intervals resample whole seeds 20,000 times. The tuned controls used the same seeds.

| First policy minus second | Mean return difference [95% CI] | Collision or rupture difference in percentage points [95% CI] |
|---|---:|---:|
| Warehouse planner − tuned rule | +1.45 [+0.81, +2.09] | +2.17 [+1.00, +3.50] |
| Stock POMCPOW with postprocess − tuned rule | +0.03 [-1.35, +1.40] | +4.50 [+2.00, +7.50] |
| Stock POMCPOW with postprocess − POMCPOW with warehouse filter | -0.93 [-2.50, +0.64] | +2.00 [-1.50, +5.50] |
| Warehouse planner − stock POMCPOW with postprocess | +1.42 [-0.04, +2.89] | -2.33 [-5.67, +0.67] |
| Stock POMCPOW with postprocess − plain bootstrap filter | +5.34 [+2.82, +7.86] | -10.50 [-16.00, -5.50] |
| Crack planner − periodic inspection | +0.62 [+0.11, +1.12] | +3.50 [+1.25, +6.00] |

## Crack inspection by policy

| Policy | Mean return | Ruptures / 200 | Inspections per component | Repairs per component |
|---|---:|---:|---:|---:|
| run-to-failure | 1.24 | 197 | 0.000 | 0.000 |
| always-inspect | 13.12 | 0 | 74.935 | 5.065 |
| periodic | 16.36 | 3 | 24.065 | 6.050 |
| planner | 16.65 | 12 | 4.255 | 5.420 |
| planner-r2 | 17.30 | 8 | 4.505 | 5.675 |
