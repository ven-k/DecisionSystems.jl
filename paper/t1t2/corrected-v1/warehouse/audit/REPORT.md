# Warehouse survival invariant audit — 2026-11-19

Historical source: baseline `b84f80a`, with diagnostic-only instrumentation
in `WareHouse/warehouse_robots/audit_survival.jl`. This audit records each
predicted trajectory's terminal flag before roughening and rejuvenation.

The three historical planner episodes reproduced returns and actions in
`audit.log`. Among their 61 continuing filter steps, 2 had
predicted/final terminal mass or a revived proposal (see `historical_audit.csv`).
This short replay alone does not certify the filter.

The controlled contact-state test found **48/100** seeded roughening proposals
moved an already-terminal particle to a nonterminal state. The original filter
neither masks terminal predictions nor protects that provenance during
rejuvenation. The invariant therefore fails, even when final terminal mass
happens to be zero. The synthetic diagnostic is in `synthetic.txt`.

A warehouse correction is required: mask trajectories before proposals,
reject terminal proposals from surviving trajectories, normalize in log space,
and signal unsupported survival explicitly. Shared POMCPOW filter callers must
receive the same observed continuation flag. All retained warehouse comparisons
require reruns; historical reanalysis is not a corrected-filter result.
