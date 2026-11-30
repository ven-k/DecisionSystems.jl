## `episodes.csv` (AutoSpecialize, 32 workers)

| Policy | Episodes | Goals | Collisions | Horizon expirations | Mean return | Decisions | Mean seconds/decision | Decisions within 0.5 s |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| pf-pomcpow-pool | 200 | 147 | 53 | 0 | 0.19 | 7275 | 0.140727 | 7207/7275 (99.07%) |
| slow-zone | 200 | 0 | 0 | 200 | 0.85 | 12000 | <0.001 | 12000/12000 (100.00%) |

Paired discounted return difference, planner minus rule: -0.65 (95% paired t interval -3.37 to +2.06).
n_fallback: 64 across 2 planner episodes.
n_filter_error: 62 across 2 planner episodes.
n_depleted: 2 across 2 planner episodes.

## `episodes-fullspec.csv` (full specialization, 24 workers)

| Policy | Episodes | Goals | Collisions | Horizon expirations | Mean return | Decisions | Mean seconds/decision | Decisions within 0.5 s |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| pf-pomcpow-pool | 200 | 147 | 53 | 0 | 0.19 | 7275 | 0.131902 | 7207/7275 (99.07%) |
| slow-zone | 200 | 0 | 0 | 200 | 0.85 | 12000 | <0.001 | 12000/12000 (100.00%) |

Paired discounted return difference, planner minus rule: -0.65 (95% paired t interval -3.37 to +2.06).
n_fallback: 64 across 2 planner episodes.
n_filter_error: 62 across 2 planner episodes.
n_depleted: 2 across 2 planner episodes.
