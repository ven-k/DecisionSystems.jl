# Eight-mover warehouse evaluation

The warehouse contains one ego robot and eight scripted movers on parallel crossing lanes, for 36 compiled state variables. The ego goal is 25.2 m along its track (14 m with one mover). The 60-block horizon is 30 s in both cases. Moving through more crossings changes the decision problem as well as the model size.

The two policies use environment seeds 20260810–20261009 (indices 1–200). The environment uses the original unpooled transition. The planner uses POMCPOW, a one-integrator pool, the warehouse postprocess on a 60-particle bootstrap filter, 1,000 queries, depth 10 and default tolerances. The slow-zone rule retains its 3 m slowdown radius and 4 m stopping threshold. Both policies keep their one-mover settings.

Two runs are archived. `episodes.csv` was measured with SciMLBase's default specialization (`AutoSpecialize`) on 32 single-threaded Julia 1.12.6 processes on separate physical cores of a shared dual-socket AMD EPYC 9354 host. `episodes-fullspec.csv` repeats it with the package's default full specialization (`SPECIALIZATION=full`) on 24 single-threaded processes; every episode of both policies has the same return, actions and recorded state as in `episodes.csv`, and only the timing columns differ. Each worker ran both policies at seed index 0 to warm up compilation, then ran the rule and planner for each assigned seed (worker k handles indices k, k + N, ...). Decision time combines the preceding filter update and the current search. The reported mean weights each decision equally. Deadline counts are recovered from each episode's fraction at or below 0.5 s and its number of blocks.

To rerun, use the stock-filter environment in this checkout (`paper/stockpf/env`; Julia 1.12.6, SciMLBase 3.45.0, ModelingToolkit 11.38.2, POMCPOW 0.3.11, ParticleFilters 0.6.1) after compiling the WareHouse Dyad library as `paper/README.md` describes. One worker can run all seeds with:

```sh
K_MOVERS=8 TOL=default SPECIALIZATION=full OPENBLAS_NUM_THREADS=1 julia --startup-file=no --threads=1 --project=paper/stockpf/env paper/stockpf/eight_movers/worker.jl eight-mover-rerun.csv $(seq 1 200)
```

`SPECIALIZATION=auto` reproduces the conditions of `episodes.csv`. Each CSV contains one row per policy per seed. The runner records the payload and the first mover's initial position and commanded speed; all eight mover states are drawn from the common seeded environment stream. Recompute a summary with `python3 paper/stockpf/eight_movers/analyze.py <csv>`; `RESULTS.md` holds both summaries.
