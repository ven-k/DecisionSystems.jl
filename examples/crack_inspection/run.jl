# Flagship demo runner: evaluate every policy on the SAME seeded components and
# report mean discounted return, rupture rate, and maintenance actions.
#
#   julia --project=. examples/crack_inspection/run.jl            # full run
#   PLANNER=0 julia --project=. examples/crack_inspection/run.jl  # baselines only
#   EPISODES=40 julia --project=. examples/crack_inspection/run.jl
#
# Paired-suite mode (one policy per process, one CSV per seed chunk):
#   MODE=paired POLICY=<name> FIRST=1 LAST=200 OUT=<dir> [LABEL=] [POLICY_SALT=] \
#     julia --project=... examples/crack_inspection/run.jl
# POLICY ∈ run-to-failure, periodic (grid-tuned on FIRST:LAST), always-inspect
# (grid-tuned), planner, ce-mean, prior-c, oracle-c, oracle-state, planner-olf, ce-map.

const HERE = @__DIR__
include(joinpath(HERE, "model.jl"))
include(joinpath(HERE, "filter.jl"))
include(joinpath(HERE, "policies.jl"))

using Statistics, Printf, Random

const SEED     = 20260806
const MAXBLOCK = 80

# Two RNG streams per seed (as in WareHouse/warehouse_robots/run.jl). `rng`
# drives the ENVIRONMENT (the component's C, inspection noise); `prng` drives
# the POLICY (filter init/roughening/resampling, planner sampling). Before
# 2026-11-17 one stream served both: BeliefPlanner's `reset!` drew its 50 prior
# particles first, so the planner's component (C) differed from the baselines'
# at the same seed and the "paired" comparison was not paired. The baselines
# draw no policy randomness, so their results are unchanged by the split.
# POLICY_SALT (default 0) re-draws the policy stream only, on the same components.
const POLICY_SALT = parse(UInt64, get(ENV, "POLICY_SALT", "0"))
policy_seed(seed) = Xoshiro(seed ⊻ 0x5deece66d ⊻ POLICY_SALT)

action_char(a) = a === :run ? 'r' : a === :inspect ? 'i' : 'p'

function run_episode(pomdp, policy, seed; max_blocks=MAXBLOCK, trace=nothing)
  rng  = Xoshiro(seed)
  prng = policy_seed(seed)
  reset!(policy, pomdp, prng)
  s = rand(rng, initialstate(pomdp))       # identical across policies at fixed seed
  s0 = s
  inform!(policy, s0)                      # no-op except oracle views; draws nothing
  total = 0.0; disc = 1.0
  n_ins = 0; n_rep = 0; ruptured = false; blocks = 0
  acts = Char[]
  for _ in 1:max_blocks
    bp = planner_of(policy)
    mass = bp === nothing ? 0.0 : terminal_mass(bp.belief, pomdp)
    @assert mass == 0 "terminal mass at a live decision root"
    see_state!(policy, s)                  # no-op except :oracle_state; draws nothing
    a = decide(policy, pomdp, prng)
    sp = rand(rng, transition(pomdp, s, a))
    o  = rand(rng, observation(pomdp, s, a, sp))
    total += disc * reward(pomdp, s, a, sp); disc *= DISCOUNT
    a === :inspect && (n_ins += 1)
    a === :repair  && (n_rep += 1)
    blocks += 1
    push!(acts, action_char(a))
    continuing = !isterminal(pomdp, sp)
    row = (block=blocks, action=String(a), root_terminal_mass=mass, continuing=continuing,
           rollout_starts=bp === nothing ? 0 : bp.rollout_starts,
           transition_evaluations=bp === nothing ? 0 : bp.transition_evaluations,
           decision_s=bp === nothing ? 0.0 : bp.decision_s,
           removed_terminal_mass=0.0, surviving_count=0, ess=NaN, resampled=false,
           terminal_mass=0.0, support_failure=false, partial_return=total)
    st = try
      observe!(policy, pomdp, a, o, prng, continuing)
    catch ex
      if ex isa FilterSupportFailure
        trace !== nothing && push!(trace, merge(row, (support_failure=true,
          surviving_count=ex.surviving_count, removed_terminal_mass=ex.removed_terminal_mass)))
      end
      rethrow()
    end
    trace !== nothing && push!(trace, st isa NamedTuple ? merge(row, st) : row)
    if !continuing; ruptured = true; break; end
    s = sp
  end
  return (ret = total, ruptured = ruptured, n_inspect = n_ins, n_repair = n_rep, blocks = blocks,
          seed = seed, C = s0.C, actions = String(acts))
end

function evaluate(pomdp, make_policy, idx)
  idx isa Integer && (idx = 1:idx)
  eps = [run_episode(pomdp, make_policy(), SEED + i) for i in idx]
  rets = [e.ret for e in eps]
  return (ret = mean(rets), ret_sd = std(rets), rupture = count(e -> e.ruptured, eps) / length(eps),
          inspect = mean(e.n_inspect for e in eps), repair = mean(e.n_repair for e in eps),
          blocks = mean(e.blocks for e in eps), rets = rets, eps = eps)
end

const PT_GRID = [(k, θ) for k in 1:6 for θ in (0.004, 0.006, 0.008, 0.010, 0.012, 0.015, 0.020, 0.025)]
const AI_GRID = [(θ,) for θ in (0.006, 0.008, 0.010, 0.012, 0.015, 0.020, 0.025)]

# Grid-tune a baseline family to its best mean return — steelman the incumbent.
function tune(pomdp, family, grid, n; log = nothing)
  best = nothing; best_ret = -Inf; best_p = nothing
  for params in grid
    m = evaluate(pomdp, () -> family(params...), n)
    log !== nothing && push!(log, (params = params, ret = m.ret, rupture = m.rupture, inspect = m.inspect))
    if m.ret > best_ret; best_ret = m.ret; best = m; best_p = params; end
  end
  return best_p, best
end

function main()
  pomdp = build_pomdp()
  n = parse(Int, get(ENV, "EPISODES", "60"))
  include_planner = get(ENV, "PLANNER", "1") == "1"
  @printf("Fatigue-crack inspection demo — %d seeded components, γ=%.2f, horizon=%d blocks\n\n",
          n, DISCOUNT, MAXBLOCK)

  rows = Tuple{String,NamedTuple}[]

  push!(rows, ("run-to-failure", evaluate(pomdp, () -> RunToFailure(), n)))

  ptp, ptm = tune(pomdp, PeriodicThreshold, PT_GRID, n)
  push!(rows, ("periodic-threshold (k=$(ptp[1]), θ=$(ptp[2]))", ptm))

  aip, aim = tune(pomdp, AlwaysInspect, AI_GRID, n)
  push!(rows, ("always-inspect (θ=$(aip[1]))", aim))

  if include_planner
    t = @elapsed pm = evaluate(pomdp, () -> BeliefPlanner(), n)
    push!(rows, ("belief-planner", pm))
    @printf("(planner: %.1f s for %d episodes, %.2f s/episode)\n\n", t, n, t / n)
  end

  @printf("%-34s %8s %7s %8s %8s %8s\n", "policy", "return", "rupt%", "insp", "repair", "blocks")
  println(repeat("-", 78))
  for (name, m) in rows
    @printf("%-34s %8.2f %6.0f%% %8.1f %8.1f %8.1f\n",
            name, m.ret, 100m.rupture, m.inspect, m.repair, m.blocks)
  end

  # Paired comparison on identical seeds: planner vs the tuned incumbent.
  if include_planner
    d = rows[end][2].rets .- ptm.rets
    md = mean(d); ci = 1.96 * std(d) / sqrt(length(d))
    @printf("\npaired planner - periodic (same %d seeds): %+.2f ± %.2f (95%% CI), planner wins %d/%d episodes\n",
            length(d), md, ci, count(>(0), d), length(d))
    md - ci > 0 && println("=> difference is significant at the 5% level")
  end
end

# --- Paired-suite mode -----------------------------------------------------------
const POLICY_MAKERS = Dict(
  "run-to-failure" => () -> RunToFailure(),
  "planner"        => () -> BeliefPlanner(),
  "ce-mean"        => () -> BeliefPlanner(view = :ce_mean),
  "prior-c"        => () -> BeliefPlanner(view = :prior_c),
  "oracle-c"       => () -> BeliefPlanner(view = :oracle_c),
  "oracle-state"   => () -> BeliefPlanner(view = :oracle_state),
  "planner-olf"    => () -> BeliefPlanner(branch_obs = false),
  "planner-olf-cm" => () -> BeliefPlanner(branch_obs=false, n_leaf=72),
  "known-c" => () -> KnownC(),
  "ce-map"         => () -> BeliefPlanner(view = :ce_map),
  # CE with a safety margin (paper/t1t2/ce-margin-v1/PLAN.md): grid for tuning on seeds 1-200.
  "ce-q50"         => () -> BeliefPlanner(view = :ce_quantile, q = 0.50),
  "ce-q75"         => () -> BeliefPlanner(view = :ce_quantile, q = 0.75),
  "ce-q90"         => () -> BeliefPlanner(view = :ce_quantile, q = 0.90),
  "ce-q95"         => () -> BeliefPlanner(view = :ce_quantile, q = 0.95),
  "ce-q100"        => () -> BeliefPlanner(view = :ce_quantile, q = 1.00),
)

const EPISODE_HEADER = "policy,seed_index,seed,ret,ruptured,n_inspect,n_repair,blocks,C_true,wall_s,actions"

function write_suite(out, label, idx, eps, walls)
  open(joinpath(out, "episodes_$(label)_$(first(idx))-$(last(idx)).csv"), "w") do io
    println(io, EPISODE_HEADER)
    for (i, e, w) in zip(idx, eps, walls)
      @printf(io, "%s,%d,%d,%.10g,%d,%d,%d,%d,%.10g,%.3f,%s\n", label, i, e.seed, e.ret,
              e.ruptured, e.n_inspect, e.n_repair, e.blocks, e.C, w, e.actions)
    end
  end
end

function write_grid(out, name, idx, grid)
  open(joinpath(out, "grid_$(name)_$(first(idx))-$(last(idx)).csv"), "w") do io
    println(io, "params,ret,rupture,inspect")
    for g in grid
      @printf(io, "%s,%.10g,%.6g,%.6g\n", join(g.params, ' '), g.ret, g.rupture, g.inspect)
    end
  end
end

function paired_main()
  pomdp = build_pomdp()
  name = ENV["POLICY"]
  idx = parse(Int, get(ENV, "FIRST", "1")):parse(Int, get(ENV, "LAST", "200"))
  out = get(ENV, "OUT", joinpath(HERE, "results"))
  mkpath(out)
  t0 = time()
  label = get(ENV, "LABEL", name)
  if name == "periodic"
    grid = Any[]
    (k, θ), _ = tune(pomdp, PeriodicThreshold, PT_GRID, idx; log = grid)
    write_grid(out, name, idx, grid)
    make = () -> PeriodicThreshold(k, θ)
    @printf("periodic tuned on seeds %d:%d -> k=%d θ=%g\n", first(idx), last(idx), k, θ)
  elseif name == "always-inspect"
    grid = Any[]
    (θ,), _ = tune(pomdp, AlwaysInspect, AI_GRID, idx; log = grid)
    write_grid(out, name, idx, grid)
    make = () -> AlwaysInspect(θ)
    @printf("always-inspect tuned on seeds %d:%d -> θ=%g\n", first(idx), last(idx), θ)
  else
    make = POLICY_MAKERS[name]
  end
  eps = Any[]; walls = Float64[]
  for i in idx
    w = @elapsed e = run_episode(pomdp, make(), SEED + i)
    push!(eps, e); push!(walls, w)
    @printf("%s seed %d: ret %7.2f rupt %d insp %d rep %d blocks %d C %.3e (%.1f s)\n",
            label, i, e.ret, e.ruptured, e.n_inspect, e.n_repair, e.blocks, e.C, w)
    flush(stdout)
  end
  write_suite(out, label, idx, eps, walls)
  @printf("%s: %d episodes in %.1f s\n", label, length(idx), time() - t0)
end

if abspath(PROGRAM_FILE) == (@__FILE__)
  get(ENV, "MODE", "table") == "paired" ? paired_main() : main()
end
