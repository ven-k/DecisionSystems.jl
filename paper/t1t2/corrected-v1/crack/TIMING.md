# Separate decision-budget timing diagnostic

One fixed 50-particle prior belief from seed index 1; one warm-up per variant,
then 10 interleaved decisions per variant with Xoshiro seeds 1–10. Same host
and single Julia thread; the host was shared with experiment workers.
These timings do not assert uncontended latency or equal estimator variance.

| policy | median ms/decision | actual rollout starts | mean transition evaluations |
|---|---:|---:|---:|
| planner | 85.559 | 288–288 | 6810.0 |
| planner-olf | 10.929 | 32–32 | 940.0 |
| planner-olf-cm | 73.870 | 288–288 | 6060.0 |
