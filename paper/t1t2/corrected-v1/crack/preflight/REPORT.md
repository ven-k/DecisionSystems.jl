# Fixed OLF survival-support preflight — 2026-11-19

All **200/200** declared seeds completed. Support failures: **0/200**;
separate numerical errors: **0/200**. Actual environment ruptures: 6/200
(valid completed outcomes). Maximum terminal probability at any live root:
0.0. All terminal outcomes and rewards were retained.

Configuration: seed indices 1–200, base 20260806, policy salt 0,
plain `planner-olf`, 50 particles, depth 2, n_leaf 8, roll_h 20.
No recovery was needed. This pass did not tune policies and is excluded from
analysis inputs. Other policies and salts retain explicit support checks.

elapsed_s=182.41620898246765
completed=200
attempted=200

Every seed status is in `status_planner-olf_1-200.csv`; partial/complete
per-decision traces and removed mass, support counts, ESS, and budget counters
are in `diagnostics_planner-olf_1-200.csv`. Startup is excluded from the Julia
elapsed runtime above. The launch log records the process output.
