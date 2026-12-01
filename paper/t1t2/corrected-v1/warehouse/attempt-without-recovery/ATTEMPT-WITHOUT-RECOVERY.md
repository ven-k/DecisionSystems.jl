# Incomplete warehouse attempt without recovery

Planned: 6,200 episodes. Recorded statuses before stopping: 1213 ({'complete': 1212, 'support_failure': 1}). The remaining declared episodes were not completed. This is a diagnostic attempt, not a final comparison or a failure-rate estimate over the whole 200-seed cohorts.

The run was stopped after unsupported survival in payload-prior-r3 seed 30,
block 21. A prior worker session had also ended with SIGTERM; its partial
chunks were archived and complete chunks were preserved. All attempted
statuses and partial traces are retained. No selected successful subset is
used for return or safety claims. The full fixed suite will restart after
recovery validation, with the same policies, seeds, salts, and search budgets.
