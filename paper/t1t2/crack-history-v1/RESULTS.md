# Crack inspection with full-history inference

Paired components and both search salts were checked against the frozen plan. All 400 full-planner exploratory action sequences and returns reproduced the validation batch exactly. In training, the highest-return schedule used 2 run blocks and a 0.004 m repair threshold.

## Exploratory components 201–400

| Controller | Mean return | Ruptures / runs | Inspections/run | Repairs/run |
|---|---:|---:|---:|---:|
| Adaptive inspection | 17.183 | 11/400 | 4.020 | 5.518 |
| Periodic inspection | 15.977 | 6/200 | 23.820 | 5.655 |
| CE-mean | 1.609 | 398/400 | 0.000 | 0.000 |
| Matched OLF | 15.546 | 10/400 | 0.000 | 13.492 |
| Known growth rate | 18.885 | 0/200 | 0.000 | 4.435 |
| Longest representative | 15.960 | 4/400 | 0.000 | 14.850 |
| Run to failure | 1.609 | 199/200 | 0.000 | 0.000 |

| Contrast | Return difference [95% t interval] | Rupture difference, percentage points [95% seed bootstrap] | Holm p (primary holdout only) |
|---|---:|---:|---:|
| Adaptive inspection − Periodic inspection | +1.206 [+0.495, +1.917] | -0.250 [-3.250, +2.500] | — |
| Adaptive inspection − Matched OLF | +1.637 [+1.159, +2.115] | +0.250 [-2.000, +2.500] | — |
| Adaptive inspection − CE-mean | +15.574 [+14.437, +16.712] | -96.750 [-98.750, -94.250] | — |
| Matched OLF − CE-mean | +13.937 [+12.726, +15.149] | -97.000 [-99.000, -94.500] | — |
| Known growth rate − Adaptive inspection | +1.702 [+1.133, +2.271] | -2.750 [-5.000, -1.000] | — |
| Adaptive inspection − Longest representative | +1.223 [+0.736, +1.710] | +1.750 [+0.000, +3.750] | — |
| Longest representative − CE-mean | +14.351 [+13.096, +15.606] | -98.500 [-100.000, -96.500] | — |

## Previously unused components 401–600

| Controller | Mean return | Ruptures / runs | Inspections/run | Repairs/run |
|---|---:|---:|---:|---:|
| Adaptive inspection | 17.360 | 8/400 | 4.218 | 6.060 |
| Periodic inspection | 16.042 | 6/200 | 23.740 | 5.985 |
| CE-mean | 0.568 | 396/400 | 0.000 | 0.000 |
| Matched OLF | 16.221 | 2/400 | 0.000 | 13.648 |
| Known growth rate | 18.835 | 0/200 | 0.000 | 4.630 |
| Longest representative | 16.322 | 0/400 | 0.000 | 15.000 |
| Run to failure | 0.568 | 198/200 | 0.000 | 0.000 |

| Contrast | Return difference [95% t interval] | Rupture difference, percentage points [95% seed bootstrap] | Holm p (primary holdout only) |
|---|---:|---:|---:|
| Adaptive inspection − Periodic inspection | +1.317 [+0.703, +1.932] | -1.000 [-3.750, +1.750] | 3.616e-05 |
| Adaptive inspection − Matched OLF | +1.139 [+0.637, +1.641] | +1.500 [+0.000, +3.250] | 2.595e-05 |
| Adaptive inspection − CE-mean | +16.791 [+15.618, +17.965] | -97.000 [-99.000, -94.750] | 4.98e-71 |
| Matched OLF − CE-mean | +15.652 [+14.371, +16.934] | -98.500 [-100.000, -96.500] | — |
| Known growth rate − Adaptive inspection | +1.475 [+1.015, +1.936] | -2.000 [-3.750, -0.500] | — |
| Adaptive inspection − Longest representative | +1.037 [+0.534, +1.541] | +2.000 [+0.500, +3.750] | — |
| Longest representative − CE-mean | +15.754 [+14.465, +17.043] | -99.000 [-100.000, -97.500] | — |

On the holdout the adaptive planner saved 19.5225 inspections per component (82.2%) with 0.075 additional repairs. Relative to the schedule its mean return increased 8.21%. Decomposing the mean paired return difference by the four discounted reward terms gives +1.130 from inspection charges, −0.089 from repair charges, +0.105 from operating revenue, and +0.171 from rupture penalties.

The resampling unit is the component. Zero observed failures in an arm cannot bound its absolute risk through the seed bootstrap. The results concern the specified return, failure cost and simulated prior.

[Frozen evaluation plan](PLAN.md) · [Training grid](periodic-grid.csv) · [Launch hashes](launch-hashes.json) · [Raw runs](runs/) · [Validation](validation.log)
