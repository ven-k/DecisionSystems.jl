# Reproducing the decision-system experiments

Run commands from the repository root using Julia 1.12.6 with its default startup file disabled. The episode files record simulated states and outcomes. The archived returns, action sequences and seed pairings support the comparisons below. Elapsed times depend on hardware and load.

## Results and inputs

| Paper result | Archived evidence | Reproduce |
|---|---|---|
| Package guarantees and API | Tests under `test/` | `julia --startup-file=no --project=. -e 'using Pkg; Pkg.test()'` |
| Tank example and agreement of the two carriers | Both posterior CSVs under `paper/figures/`, 200 particles, 12 blocks, seed 2026 | Run both hidden-tank examples below and compare the CSVs. |
| Transition cost and allocations | [Pool measurements](perf-pool-mtk.md), [hidden-parameter measurements](perf-hidden-api.md), [matched specialization comparison](scripts/specialization.tsv) | Run the three benchmarks below. |
| Warehouse physical checks and crack closed-form check | Single-mover braking sweep and [crack check output](scripts/crack_check.log) | Run the warehouse acceptance script and `crack_check.jl`. |
| Warehouse worked example | [Paired returns and safety](companion/RESULTS.md), corrected episode CSVs in `companion/warehouse/`; the archived `companion/crack/` CSVs predate the rupture-callback fix and are superseded (see the note in that file) | `julia --startup-file=no paper/companion/analyze.jl` |
| Stock planner and filter, 200 seeds | [Stock summary](stockpf/RESULTS.md), top-level `stockpf/runs/episodes_w*.csv`. The `_raw3` suffix identifies the final plain-filter run with recovery from refused updates. | `julia --startup-file=no --project=paper/env paper/stockpf/analyze_stockpf.jl` and the paired analysis above |
| Tolerance comparisons | [Tolerance summary](stockpf/TOLERANCE.md), `stockpf/runs{,-tight,-loose,-nudge}/` | `julia --startup-file=no --project=paper/env paper/stockpf/compare_tolerance.jl` and the one-block probes below |
| Weight carry alone, 200 seeds | [Weight-carry summary](stockpf/RAWFIX.md), `stockpf/runs-rawfix/` (normalized) and `stockpf/runs-rawfix-nonorm/` (unnormalized, superseded) | `julia --startup-file=no --project=paper/stockpf/env paper/stockpf/compare_rawfix.jl` |
| Specialization and whole-decision time, 200 seeds | [Specialization summary](stockpf/FULLSPEC.md), `stockpf/runs-fullspec/`, `stockpf/runs-autospec/` | `julia --startup-file=no paper/stockpf/compare_fullspec.jl` |
| Eight movers, 200 seeds | [Eight-mover notes](stockpf/eight_movers/README.md), `stockpf/eight_movers/episodes.csv` and `episodes-fullspec.csv` | `python3 paper/stockpf/eight_movers/analyze.py <csv>` |
| Six-component interoperability table | [Summary](interop/summary.csv), [per-seed returns](interop/returns.csv), [repeat run](interop/replicate.csv); with incoming weights carried: [summary](interop/summary-filterfix.csv), [per-seed returns](interop/returns-filterfix.csv) | `julia --startup-file=no --threads=1 --project=paper/interop/env paper/interop/run_interop.jl`, and the same with `FILTER_FIX=1` |

Check the archived data from the root with `sha256sum -c paper/SHA256SUMS`. The companion analysis checks the initial component or warehouse state across policies and averages planner replicates within each seed. Collision and rupture risk differences use a whole-seed bootstrap with 20,000 resamples. The tuned controls were selected on these development seeds.

## Julia environments

`paper/env` pins the Julia packages needed for the tank, crack and data analyses. It uses the repository root as the local DecisionSystems package. Install it with:

```sh
julia --startup-file=no --project=paper/env -e 'using Pkg; Pkg.instantiate()'
```

For the warehouse, open the included `WareHouse/` component library in Dyad Studio, sign in, and run **Dyad: Compile**. The study used Dyad kernel 3.3.0. The warehouse package loads `WareHouse/generated/module.jl`. The single-mover model is the supplied Dyad `Floor`; with `K_MOVERS` above 1 the model file composes the same Dyad `Robot` and `ScriptedRobot` components in Julia. Access to the Dyad packages is required for warehouse simulations. The archived statistical analyses above can run independently. [Dyad installation](https://help.juliahub.com/dyad/stable/installation.html) · [Component library setup](https://help.juliahub.com/dyad/stable/tutorials/getting-started.html)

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
for model in warehouse tank; do for spec in auto full; do
  julia --startup-file=no --threads=1 --project=paper/stockpf/env paper/scripts/bench_specialization.jl "$model" "$spec"
done; done
```

The specialization benchmark times a warmed-up transition from the same seeded state. Each configuration uses its own process. The package's `System` constructors and the warehouse and crack models build fully specialized problems; `SPECIALIZATION=auto` makes the warehouse model use SciMLBase's `AutoSpecialize` instead. The archived `stockpf/runs*` CSVs other than `runs-fullspec/` were run under `AutoSpecialize`; every episode that `runs-fullspec/` and `runs-autospec/` repeat is identical to them.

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

The main study used a 60-particle bootstrap filter, 1,000 POMCPOW queries per decision, depth 10 and a 60-block horizon. `pf-pomcpow` includes the warehouse postprocess. `pf-pomcpow-pool` uses one integrator for the filter and planner. Both use unpooled environment steps. `pf-pomcpow-raw` uses the stock filter and retains the previous belief on refused updates. `pf-pomcpow-rawfix` uses the stock filter with the incoming weights multiplied back in, normalized, and nothing else. Decision times are averages of episode means. The paper's decision times come from one launch of 24 single-threaded processes on 64 shared CPU cores that ran four arms with `SPECIALIZATION=full` and two with `SPECIALIZATION=auto` (`runs-fullspec/`, `runs-autospec/`); the original `runs/` timing used 48 processes under `AutoSpecialize`.

```sh
POLICIES=slow-zone,pf-pomcpow,pf-pomcpow-pool,pf-pomcpow-raw julia --startup-file=no --threads=1 --project=paper/stockpf/env paper/stockpf/run_stockpf.jl
POLICIES=pf-pomcpow-rawfix julia --startup-file=no --threads=1 --project=paper/stockpf/env paper/stockpf/run_stockpf.jl
SPECIALIZATION=auto POLICIES=pf-pomcpow,pf-pomcpow-pool julia --startup-file=no --threads=1 --project=paper/stockpf/env paper/stockpf/run_stockpf.jl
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
