# Stock POMDPs.jl components on the warehouse decision system: results

Inputs: archived stock runs and the corrected single-mover companion data. Decision time is the mean of episode means.

## Checks

- Pairing: slow-zone reruns here match the companion study's per-seed return (to 1e-7, the printed precision), action string and payload on 200 of 200 seeds.
- P5 end to end: pooled and unpooled pf-pomcpow episodes have identical returns and action strings on 200 of 200 seeds (9 of them end in a collision).

## Per policy

| policy | source | n | mean return [95% CI] | collisions (rate; exact 95% CI) | goal | stops/ep | blocks/ep | decision s, mean / max | decisions ≤ 0.5 s | fallbacks | depleted updates | refused filter updates (episodes) | final payload sd, kg (median) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| slow-zone | this run | 200 | 7.30 [7.21, 7.39] | 0/200 (0.0%; 0.0–1.8%) | 200/200 | 6.07 | 29.9 | 0.000 / 0.01 | 100.0% | 0 | 0 | 0 (0) | n/a |
| pf-pomcpow | this run | 200 | 7.32 [5.95, 8.70] | 9/200 (4.5%; 2.1–8.4%) | 191/200 | 1.93 | 22.5 | 0.238 / 2.32 | 98.7% | 0 | 0 | 0 (0) | 3.76 |
| pf-pomcpow-pool | this run | 200 | 7.32 [5.95, 8.70] | 9/200 (4.5%; 2.1–8.4%) | 191/200 | 1.93 | 22.5 | 0.063 / 2.43 | 99.4% | 0 | 0 | 0 (0) | 3.76 |
| pf-pomcpow-raw | this run | 200 | 1.99 [-0.40, 4.38] | 30/200 (15.0%; 10.4–20.7%) | 170/200 | 2.39 | 22.6 | 0.261 / 2.50 | 97.5% | 11 | 0 | 21 (3) | 0.00 |
| slow-zone | the companion study | 200 | 7.30 [7.21, 7.39] | 0/200 (0.0%; 0.0–1.8%) | 200/200 | 6.07 | 29.9 | n/a | n/a | n/a | n/a | n/a | n/a |
| planner | the companion study | 200 | 8.80 [7.84, 9.76] | 4/200 (2.0%; 0.5–5.0%) | 196/200 | 1.28 | 22.0 | n/a | n/a | n/a | n/a | n/a | n/a |
| pomcpow | the companion study | 200 | 8.25 [7.20, 9.30] | 5/200 (2.5%; 0.8–5.7%) | 195/200 | 1.85 | 22.5 | n/a | n/a | n/a | n/a | n/a | n/a |
