# Use the same CSV reader, t quantile, and whole-seed bootstrap as the warehouse suite.
ENV["PLOT"] = "0"
include(joinpath(@__DIR__, "../../../WareHouse/warehouse_robots/analyze.jl"))
const RESULT_DIR = get(ENV, "D5A_OUT", @__DIR__)
const ARCH_DIR = joinpath(@__DIR__, "../corrected-v1/warehouse/runs")
const REPLICATES = [("", "0"), ("-r2", "11400714819323198485"), ("-r3", "13787848793156543929")]

function chunk_rows(dir, kind, label)
  rows = NamedTuple[]
  for first in 1:50:200
    last = first + 49
    part = read_csv(joinpath(dir, "$(kind)_$(label)_$(first)-$(last).csv"))
    @assert all(r -> r.policy == label && first <= pi_(r.seed_index) <= last, part)
    append!(rows, part)
  end
  return rows
end

function audit_arm(dir, label)
  eps = chunk_rows(dir, "episodes", label)
  statuses = chunk_rows(dir, "status", label)
  for rows in (eps, statuses)
    @assert pi_.(getproperty.(rows, :seed_index)) == 1:200
  end
  failures = filter(r -> r.status != "complete", statuses)
  isempty(failures) || error("Incomplete $label statuses: $failures")
  @assert all(r -> isfinite(pf(r.ret)) && pi_(r.blocks) == length(r.actions) &&
              r.collided in ("0", "1") && pi_(r.seed) == 20260809 + pi_(r.seed_index), eps)
  diag = chunk_rows(dir, "diagnostics", label)
  key(r) = (pi_(r.seed_index), pi_(r.block))
  @assert key.(diag) == [(pi_(e.seed_index), b) for e in eps for b in 1:pi_(e.blocks)]
  @assert all(r -> pf(r.root_terminal_mass) == 0, diag)
  updates = filter(r -> !isempty(r.terminal_mass), diag)
  @assert all(r -> pf(r.terminal_mass) == 0 && pi_(r.revived_trajectories) == 0, updates)
  @assert all(r -> r.support_failure == r.recovered, diag)
  rec = filter(r -> r.recovered == "true", diag)
  summary = (label=label, complete=length(eps), collisions=count(r -> r.collided=="1", eps),
             goals=count(r -> r.reached=="1", eps), decisions=length(diag), updates=length(updates),
             recoveries=length(rec), recovered_episodes=length(unique(r.seed_index for r in rec)))
  sdmax = NaN
  if startswith(label, "known-payload")
    f = chunk_rows(dir, "filter", label)
    @assert key.(f) == key.(updates)
    @assert all(r -> r.mp_true == eps[pi_(r.seed_index)].mp &&
                isapprox(pf(r.mp_true), pf(r.mp_mean); rtol=1e-9, atol=1e-12), f)
    sdmax = maximum(r -> pf(r.mp_sd), f)
    @assert sdmax < 1e-10
  end
  return eps, summary, sdmax
end

function analyze_known_payload()
  repinfo = NamedTuple[]
  pairs = NamedTuple[]
  maxsd = 0.0
  for (suffix, salt) in REPLICATES
    kd, kinfo, sdmax = audit_arm(joinpath(RESULT_DIR, "runs"), "known-payload" * suffix)
    pd, pinfo, _ = audit_arm(ARCH_DIR, "planner" * suffix)
    maxsd = max(maxsd, sdmax)
    append!(repinfo, (kinfo, pinfo))
    for (k, p) in zip(kd, pd)
      for field in (:seed_index, :seed, :mp, :sm0, :vc0)
        @assert getproperty(k, field) == getproperty(p, field)
      end
      push!(pairs, (seed_index=pi_(k.seed_index), seed=pi_(k.seed), salt=salt,
                    known_return=pf(k.ret), planner_return=pf(p.ret),
                    known_collision=pi_(k.collided), planner_collision=pi_(p.collided)))
    end
  end
  seeds = map(1:200) do i
    runs = filter(r -> r.seed_index == i, pairs)
    @assert getproperty.(runs, :salt) == last.(REPLICATES)
    (seed_index=i, seed=runs[1].seed, return_difference=mean(r.known_return-r.planner_return for r in runs),
     collision_difference_pp=100mean(r.known_collision-r.planner_collision for r in runs))
  end
  rets = mean_ci(getproperty.(seeds, :return_difference))
  risks = getproperty.(seeds, :collision_difference_pp)
  risk = (mean(risks), boot_ci(risks; B=BOOTSTRAP_B, rng=Xoshiro(ANALYSIS_SEED))...)
  for (file, rows) in (("paired_episodes.csv",pairs), ("paired_seeds.csv",seeds),
                       ("replicate_counts.csv",repinfo),
                       ("estimates.csv",[(measure=measure, mean=m, lo=lo, hi=hi) for
                                      (measure,(m,lo,hi)) in (("return",rets),("collision_pp",risk))]))
    open(joinpath(RESULT_DIR, file), "w") do io
      println(io, join(keys(first(rows)), ','))
      for r in rows
        println(io, join(values(r), ','))
      end
    end
  end
  known = repinfo[1:2:end]
  planner = repinfo[2:2:end]
  open(joinpath(RESULT_DIR, "RESULTS.md"), "w") do io
    println(io, "# Warehouse D5a · known payload\n")
    @printf(io, "Across 200 development seeds with three matched policy streams per seed, revealing the payload changed the planner’s achieved discounted return by **%+.3f** (95%% paired Student-t interval **[%+.3f, %+.3f]**). ", rets...)
    @printf(io, "The collision-risk difference was **%+.3f percentage points** (95%% whole-seed percentile bootstrap interval **[%+.3f, %+.3f]**). ", risk...)
    rets[2] <= 0 <= rets[3] && print(io, "The return interval includes zero, leaving the sign unresolved at this budget. ")
    risk[2] <= 0 <= risk[3] && print(io, "The collision interval includes zero, leaving the direction of the risk change unresolved. ")
    println(io, "\n\nThe comparison is known payload minus ordinary planner with the same depth-2 search and full-belief root. The approximate planner’s achieved returns give an empirical comparison for this configuration. Both intervals use the 200 within-seed averages of the three paired differences. The return interval has 199 degrees of freedom. The collision interval resamples 200 whole seeds with replacement 20,000 times, using Julia Xoshiro(1).\n")
    println(io, "| Replicate | Arm | Complete | Collisions | Goals | Live roots | Updates | Recovery events | Episodes recovered |")
    println(io, "|---|---|---:|---:|---:|---:|---:|---:|---:|")
    for (j, r) in enumerate(repinfo)
      println(io, "| ", cld(j, 2), " | ", join(values(r), " | "), " |")
    end
    if all(r -> r.collisions == 0, known)
      println(io, "\nThe known-payload arm observed zero collisions. Its collision count therefore stays zero in every bootstrap sample. The interval describes the paired difference on these seeds and cannot give an upper bound on this arm’s unseen collision risk.")
    end
    println(io, "\nEach arm completed all 600 unique seed–salt combinations. All matched pairs shared environment seed, initial payload, mover position and mover speed command at the stored precision. No numerical errors or unrecovered filter failures occurred.\n")
    @printf(io, "The known-payload arm checked exact particle-level equality to the supplied mass at every live root, prediction and completed update, including any replay recovery. Weighted posterior SD was at most %.3g kg across %d logged updates (floating-point summation). All %d known-payload and %d ordinary planner live roots had zero terminal mass. Every recorded update also had zero terminal mass and zero revived trajectories.\n\n", maxsd, sum(r.updates for r in known), sum(r.decisions for r in known), sum(r.decisions for r in planner))
    println(io, "The preflight verified mover spread, ordinary filtering, lidar rejuvenation, resampling, forced two-observation recovery and an ordinary-planner replay against the archive. [Validation log](validation/tests.log) · [Archive source comparison](validation/pre-implementation.diff)\n")
    println(io, "[Experiment plan](PLAN.md) · [Launch manifest and hashes](manifest.json) · [Point estimates and intervals](estimates.csv) · [Per-replicate counts](replicate_counts.csv) · [Seed averages](paired_seeds.csv) · [All matched episodes](paired_episodes.csv) · [New raw runs](runs/) · [Archived planner runs](../corrected-v1/warehouse/runs/)")
  end
  print(read(joinpath(RESULT_DIR, "RESULTS.md"), String))
end

analyze_known_payload()
