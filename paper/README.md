# Reproducing the decision-system experiments

Run commands from the repository root using Julia 1.12.6 with its default startup file disabled. The episode files record simulated states and outcomes. The archived returns, action sequences and seed pairings support the comparisons below. Elapsed times depend on hardware and load.

## Results and inputs

| Paper result | Archived evidence | Reproduce |
|---|---|---|
| Package guarantees and API | Tests under `test/` | `julia --startup-file=no --project=. -e 'using Pkg; Pkg.test()'` |
| Tank example and agreement of the two carriers | Both posterior CSVs under `paper/figures/`, 200 particles, 12 blocks, seed 2026 | Run both hidden-tank examples below and compare the CSVs. |
| Transition cost and allocations | [Pool measurements](perf-pool-mtk.md), [hidden-parameter measurements](perf-hidden-api.md), [matched specialization comparison](scripts/specialization.tsv) | Run the three benchmarks below. |
| Warehouse physical checks and crack closed-form check | Single-mover braking sweep and [crack check output](scripts/crack_check.log) | Run the warehouse acceptance script and `crack_check.jl`. |
| Warehouse and crack worked examples | [Paired returns and safety](companion/RESULTS.md), corrected episode CSVs in `companion/warehouse/` and `companion/crack/` | `julia --startup-file=no paper/companion/analyze.jl` |
| Stock planner and filter, 200 seeds | [Stock summary](stockpf/RESULTS.md), top-level `stockpf/runs/episodes_w*.csv`. The `_raw3` suffix identifies the final plain-filter run with recovery from refused updates. | `julia --startup-file=no --project=paper/env paper/stockpf/analyze_stockpf.jl` and the paired analysis above |
| Tolerance comparisons | [Tolerance summary](stockpf/TOLERANCE.md), `stockpf/runs{,-tight,-loose,-nudge}/` | `julia --startup-file=no --project=paper/env paper/stockpf/compare_tolerance.jl` and the one-block probes below |
| Six-component interoperability table | [Summary](interop/summary.csv), [per-seed returns](interop/returns.csv), [repeat run](interop/replicate.csv) | `julia --startup-file=no --threads=1 --project=paper/interop/env paper/interop/run_interop.jl` |

Check the archived data from the root with `sha256sum -c paper/SHA256SUMS`. The companion analysis checks the initial component or warehouse state across policies and averages planner replicates within each seed. Collision and rupture risk differences use a whole-seed bootstrap with 20,000 resamples. The tuned controls were selected on these development seeds.

## Julia environments

`paper/env` pins the Julia packages needed for the tank, crack and data analyses. It uses the repository root as the local DecisionSystems package. Install it with:

```sh
julia --startup-file=no --project=paper/env -e 'using Pkg; Pkg.instantiate()'
```

For the warehouse, open the included `WareHouse/` component library in Dyad Studio, sign in, and run **Dyad: Compile**. The study used Dyad kernel 3.3.0. The warehouse package loads `WareHouse/generated/module.jl`. Use the single-mover `Floor` from the supplied Dyad source. Access to the Dyad packages is required for warehouse simulations. The archived statistical analyses above can run independently. [Dyad installation](https://help.juliahub.com/dyad/stable/installation.html) · [Component library setup](https://help.juliahub.com/dyad/stable/tutorials/getting-started.html)

```sh
for env in WareHouse/warehouse_robots/env paper/stockpf/env paper/interop/env; do
  julia --startup-file=no --project="$env" -e 'using Pkg; Pkg.instantiate()'
done
```

The experiment manifests pin SciMLBase 3.45.0, ModelingToolkit 11.38.2 and OrdinaryDiffEq 7.3.0. The interop environment records the tested combination of ARDESPOT 0.3.8, BasicPOMCP 0.3.12 and ParticleFilters 0.6.1. ARDESPOT's declared ParticleFilters range excludes 0.6.1, so a fresh package resolution can reject this combination. Instantiate the supplied manifest to use the recorded versions.

## Examples and benchmarks

```sh
mkdir -p paper/output
julia --startup-file=no --project=paper/env examples/hidden_unknown_tank.jl paper/output/tank.csv
julia --startup-file=no --project=paper/env examples/hidden_unknown_tank_api.jl paper/output/tank-api.csv
cmp paper/output/tank.csv paper/output/tank-api.csv
cmp paper/output/tank.csv paper/figures/hidden_unknown_tank_posterior.csv
julia --startup-file=no --project=paper/env paper/scripts/crack_check.jl
julia --startup-file=no --project=paper/env paper/scripts/bench_hidden_api.jl
julia --startup-file=no --project=paper/stockpf/env WareHouse/scripts/acceptance.jl
julia --startup-file=no --threads=8 --project=WareHouse/warehouse_robots/env paper/scripts/bench_pool_mtk.jl
for spec in default fullspec; do
  julia --startup-file=no --threads=1 --project=paper/stockpf/env paper/scripts/bench_specialization.jl "$spec"
done
```

The specialization benchmark times a warmed-up transition from the same seeded state. Each configuration uses its own process. The reported 200-episode whole-decision comparison used default specialization.

Crack policies share environment seeds 20260807–20261006. Policy random streams are independent of the component draws. The periodic policy uses interval 2 and threshold 0.004 m, and always-inspect uses 0.010 m. The first warehouse seed is 20260810 and the last is 20261009. The warehouse slow-zone rule uses a 3 m zone and 4 m stop threshold. Single-threaded commands below accept `FIRST` and `LAST` as inclusive seed indices from 1 to 200.

```sh
for policy in periodic always-inspect run-to-failure planner planner-r2; do
  POLICY="$policy" julia --startup-file=no --threads=1 --project=paper/env examples/crack_inspection/run.jl
done
for policy in slow-zone pomcpow planner planner-r2 planner-r3; do
  POLICY="$policy" julia --startup-file=no --threads=1 --project=paper/stockpf/env WareHouse/warehouse_robots/run.jl
done
```

## Stock solver runs

The main study used a 60-particle bootstrap filter, 1,000 POMCPOW queries per decision, depth 10 and a 60-block horizon. `pf-pomcpow` includes the warehouse postprocess. `pf-pomcpow-pool` uses one integrator for the filter and planner. Both use unpooled environment steps. `pf-pomcpow-raw` uses the stock filter and retains the previous belief on refused updates. Decision times in the table are averages of episode means. The original timing run used 48 single-threaded processes sharing 64 CPU cores.

```sh
POLICIES=slow-zone,pf-pomcpow,pf-pomcpow-pool,pf-pomcpow-raw julia --startup-file=no --threads=1 --project=paper/stockpf/env paper/stockpf/run_stockpf.jl
for tol in tight loose nudge; do
  policies=pf-pomcpow
  if [ "$tol" = tight ]; then policies=slow-zone,pf-pomcpow; fi
  TOL="$tol" POLICIES="$policies" julia --startup-file=no --threads=1 --project=paper/stockpf/env paper/stockpf/run_stockpf.jl
done
julia --startup-file=no --project=paper/stockpf/env paper/scripts/tol_transition.jl
julia --startup-file=no --project=paper/stockpf/env paper/scripts/tol_sizes.jl
```

`WORKERS` and `WORKER` partition the ordered policy/seed jobs among processes, with worker indices starting at 1. Each worker writes a separate CSV. Use `OUT` to select a fresh output directory. The stock runner defaults to `paper/output/stockpf/<tolerance>/`. The archived CSVs under `stockpf/runs*` remain the analysis inputs. In the plain-filter run 21 updates were refused across three episodes.

The five-episode interop study used the unmodified bootstrap filter with 200 particles, seeds 20260810–20260814, horizon 60, 1,000 queries and depth 10. ARDESPOT used 50 scenarios and 100 trials. The archived CSVs preserve the original printed returns (two decimals for the warehouse and three for the tank). CommonRL shares the initial state draw and uses its own seeded environment interface for observations.
