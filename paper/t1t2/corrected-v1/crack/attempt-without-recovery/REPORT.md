# Complete diagnostic attempt without recovery

All 3,200 declared episode attempts were recorded: 3191 complete outcomes, 9 unsupported-survival failures, 0 numerical errors. The suite is **incomplete for comparative inference**. No partial return is included as a completed outcome; no successful subset is used for final claims.

The fixed 200-seed plain-OLF preflight did not predict depletion in the other
policy/salt configurations. Recovery was developed using the failure traces,
then validated and subjected to the same OLF preflight before a full rerun.
The policy settings and primary comparison family remained fixed.

| policy / replicate | attempted seeds | support failures | numerical errors | first failure blocks (seed:block) |
|---|---:|---:|---:|---|
| ce-map | 200 | 0 | 0 |  |
| ce-map-r2 | 200 | 0 | 0 |  |
| ce-mean | 200 | 0 | 0 |  |
| ce-mean-r2 | 200 | 0 | 0 |  |
| oracle-c | 200 | 1 | 0 | 167:13 |
| oracle-c-r2 | 200 | 0 | 0 |  |
| oracle-state | 200 | 3 | 0 | 91:48; 104:65; 105:54 |
| oracle-state-r2 | 200 | 5 | 0 | 1:47; 14:60; 58:68; 91:50; 104:76 |
| planner | 200 | 0 | 0 |  |
| planner-olf | 200 | 0 | 0 |  |
| planner-olf-cm | 200 | 0 | 0 |  |
| planner-olf-cm-r2 | 200 | 0 | 0 |  |
| planner-olf-r2 | 200 | 0 | 0 |  |
| planner-r2 | 200 | 0 | 0 |  |
| prior-c | 200 | 0 | 0 |  |
| prior-c-r2 | 200 | 0 | 0 |  |

Total driver wall time, including chunk startup: 1338.22 seconds. Exact source snapshots, environment hashes and per-job runtimes are in `manifest.json` and `source-at-launch/`.
