# Warehouse history-based recovery — fixed before the restarted suite

The survival-aware filter depleted its support in `payload-prior-r3`, seed 30,
block 21. The incomplete attempt was stopped and archived in
`../attempt-without-recovery/`; it is excluded from comparative analysis.
All 6,200 belief-policy outcomes are being rerun with the same seeds, salts,
search budgets, and baseline settings. No successful belief-policy subset
was carried forward. Baseline outcomes are reused only after source/hash checks.

The recovery wrapper draws complete initial states from the original physical
prior and replays the executed actions as control inputs. A proposed trajectory
is rejected at its first terminal prediction during an observed continuing
block, before any later action or proposal could move it away from contact.
Replay performs neither roughening nor observation-driven rejuvenation.
All odometry and lidar likelihoods from the entire history enter log importance
weights. Thus the proposal is the prior conditional on observed survival and
the remaining importance factor is the sensor likelihood. The recovery receives
no hidden true state or payload; parameter-substitution truth hooks still go
only to the underlying planner input, as before.

The fixed budget is 512 surviving proposals, batches of 256, at most 100,000
prior proposals, followed by systematic resampling to 60 particles. An
exhausted proposal cap remains an explicit support failure. Other numerical
errors remain separate. Terminal environment outcomes are counted normally.
The same wrapper applies to every BeliefPlanner view and both POMCPOW policies.

This is a finite importance approximation, not exact posterior sampling.
**ESS can be very small:** the validation case used 7,168 proposals, rejected
6,646 terminal trajectories, and had pre-resampling ESS 1.094. That limitation
is retained in every recovery log; no calibrated credible-interval claim is
made. The method enforces survival and complete-history likelihood weighting;
it does not remove finite-particle error or make an informed approximate
planner an optimal-performance bound.

Validation: 616 checks for survival masking, proposal provenance and deterministic
replay; 12 additional recovery checks for the physical prior, stable weights,
deterministic replay, explicit budget exhaustion, and the failed seed-30 history.
That history recovers at block 21, completes identically on replay, and leaves
zero terminal probability at live roots. The historical POMCPOW problem case
(seed 51, heuristic configuration) also completes with the corrected shared
filter. The full suite retains support checks for every remaining configuration.
