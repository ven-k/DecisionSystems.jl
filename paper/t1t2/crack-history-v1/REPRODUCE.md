# Reproducing the crack comparison

From the repository root, use Julia 1.12.6 and the pinned project `WareHouse/warehouse_robots/env`. Set JULIA_BIN to the Julia executable and GRID to a writable filename. The grid is a derived input of about 5 MB. The model retains all inspection and survival evidence over 8,192 fixed growth-rate hypotheses. Each search receives 50 posterior representatives. The scheduler runs single-threaded Julia workers and honors the repository host guard.

```sh
suite=paper/t1t2/crack-history-v1
"$JULIA_BIN" --project=WareHouse/warehouse_robots/env "$suite/run.jl" prepare "$GRID"
"$JULIA_BIN" --project=WareHouse/warehouse_robots/env "$suite/validate.jl" "$GRID"
python3 "$suite/launch.py" "$GRID"
"$JULIA_BIN" --project=WareHouse/warehouse_robots/env "$suite/analyze.jl"
"$JULIA_BIN" --project=WareHouse/warehouse_robots/env paper/scripts/replay_crack_trace.jl "$GRID"
"$JULIA_BIN" --project=WareHouse/warehouse_robots/env "$suite/timing.jl" "$GRID"
python3 paper/scripts/plot_paper_a.py
```

Use a separate copy without the archived runs for a new launch. For reanalysis of existing runs only the analysis, replay, timing or figure steps are needed (replay and timing require the grid). For a single chunk, use `run.jl run GRID FIRST LAST OUTPUT.csv` with the required POLICY_SALT and trained periodic-grid.csv. The independent units and inferential rules are specified in PLAN.md. The analysis verifies all reported action counts and returns and checks the earlier exploratory full-planner replicate outcomes against the independent replay file. The 48 training schedules and both evaluation cohorts are separate. The launch hashes identify the data-generating code and environment.
