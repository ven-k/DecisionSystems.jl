# Recovery fixed after unsupported-survival diagnostics — 2026-11-19

The first 200-seed OLF preflight passed, but the first full-suite attempt
found unsupported survival in other configurations. That attempt is retained
as a separate incomplete diagnostic dataset; it cannot be selectively analyzed
as a corrected comparison.

The recovery wrapper is explicitly enabled by `recovery_suite.jl`. It receives
only the observed action, sensor reading and continuation flag. When the online
filter reports no support, it draws C from the model's original prior and
replays **the entire action history** from known A0, without roughening C.
A proposal that terminates at any observed continuing block is rejected
immediately, including before a later repair. This constructs trajectories
conditional on all observed survival events. Log importance weights multiply
all observed sensor likelihoods. The prior and survival-proposal normalizers
cancel in normalized importance weights.

The fixed recovery budget is 512 surviving proposals, drawn in batches of 256,
with a maximum of 100,000 prior proposals. A single systematic resample returns
50 particles. Proposal count, pre-resampling ESS, recovery occurrences and
remaining terminal mass are logged. Exhausting the cap is an explicit error;
there is no uniform reset or selective omission. Numerical likelihood problems
remain separate errors. All terminal environment outcomes remain valid outcomes.

This is a finite-particle approximation to the deterministic constant-C
model's history-conditioned posterior. It replaces a depleted regularized
filter at that step; it does not claim exact posterior sampling, and a small
recovery ESS remains visible. The particle count, tree depth, observation
sampling, leaf sampling, heuristic and incumbent settings are unchanged.

Validation covers deterministic replay; reconstruction through operation and
repair; support at every historical continuing step; prior moments with no
data; explicit proposal-budget exhaustion; and the originally unsupported
oracle-C seed 167 and oracle-state seeds 104 and 105. The failed histories
complete under recovery, with deterministic actions/returns and zero live-root
terminal probability. No returns or confidence intervals were used to select
this recovery budget. The original OLF preflight must pass again before the
complete comparison suite is rerun under the wrapper.
