# Occluded-crossing demo runner: every policy on the SAME seeded episodes
# (identical payload, mover phase, mover speed), reporting mean discounted
# return, collision rate, goal rate, and time spent stopped.
#
#   julia --project=. WareHouse/warehouse_robots/run.jl            # full run (from repo root)
#   PLANNER=0 julia --project=. WareHouse/warehouse_robots/run.jl  # baselines only
#   EPISODES=20 julia --project=. WareHouse/warehouse_robots/run.jl
#   VIEWS=ce_mean,ce_map julia --project=. WareHouse/warehouse_robots/run.jl
#       # adds BeliefPlanner variants (policies.jl) as rows, paired against the planner
#
# Paired-suite mode (THEME-PLAN T1.2/T2.1): one policy over a seed range,
# per-episode and per-filter-step CSVs, so long suites can be split across
# processes and merged by analyze.jl. Seed i is SEED + i, as in the table mode.
#
#   MODE=paired POLICY=planner FIRST=1 LAST=200 OUT=<dir> julia --project=... run.jl
#   POLICY ∈ run-fast, slow-zone (grid-tuned on FIRST:LAST), planner, ce-mean,
#            ce-map, payload-prior, payload-oracle, known-payload, payload-recentred,
#            payload-narrow, mover-mean, planner-olf, planner-olf-cm

const HERE = @__DIR__
include(joinpath(HERE, "model.jl"))
include(joinpath(HERE, "filter.jl"))
include(joinpath(HERE, "policies.jl"))

using Statistics, Printf, Random

const SEED     = 20260809
const MAXBLOCK = 60

# Two independent RNG streams per episode. `rng` drives the ENVIRONMENT only
# (initial state, transitions, observation noise); `prng` drives POLICY
# internals (planner rollouts, filter resampling/roughening). They must stay
# separate for the comparison to be paired: a policy that consumes randomness
# — BeliefPlanner draws n_particles states in `reset!`, then thousands more per
# `decide` — would otherwise shift the environment stream and get a *different*
# episode than the baselines at the same seed.
#
# POLICY_SALT (default 0 = the stream every reported number used) re-draws the
# policy stream only, on the same environment episodes: a planner run against
# itself with a different salt measures how much of a paired difference is the
# planner's own sampling noise.
const POLICY_SALT = parse(UInt64, get(ENV, "POLICY_SALT", "0"))
policy_seed(seed) = Xoshiro(seed ⊻ 0x5deece66d ⊻ POLICY_SALT)

action_char(a) = a === :fast ? 'f' : a === :slow ? 's' : 'x'

function run_episode(pomdp, policy, seed; max_blocks=MAXBLOCK, trace=nothing)
  rng  = Xoshiro(seed)
  prng = policy_seed(seed)
  reset!(policy, pomdp, prng)
  s = rand(rng, initialstate(pomdp))       # identical across policies at fixed seed
  s0 = s
  inform!(policy, s0)                      # payload-informed arms read only s0.mp
  total = 0.0; disc = 1.0
  collided_ep = false; reached = false; n_stop = 0; blocks = 0
  acts = Char[]
  for _ in 1:max_blocks
    hasproperty(policy,:belief) && (@assert terminal_mass(policy.belief,pomdp)==0)
    a = decide(policy, pomdp, prng)
    sp = rand(rng, transition(pomdp, s, a))
    o  = rand(rng, observation(pomdp, s, a, sp))
    total += disc * reward(pomdp, s, a, sp); disc *= DISCOUNT
    a === :stop && (n_stop += 1)
    blocks += 1
    push!(acts, action_char(a))
    trace !== nothing && push!(trace, (s = s, a = a, sp = sp, o = o,
      belief = hasproperty(policy,:belief) ? deepcopy(policy.belief) : nothing))
    observe!(policy, pomdp, a, o, prng, !isterminal(pomdp,sp))
    if isterminal(pomdp, sp)
      collided_ep = collided(sp)
      reached = !collided_ep && sp.se >= S_GOAL
      s = sp
      break
    end
    s = sp
  end
  return (ret = total, collided = collided_ep, reached = reached,
          n_stop = n_stop, blocks = blocks, seed = seed, time_s = blocks * DT,
          mp = s0.mp, sm0 = s0.sm[1], vc0 = s0.vc[1], actions = String(acts),
          flog = hasproperty(policy, :filter_log) ? copy(policy.filter_log) : nothing)
end

seed_range(n::Integer) = 1:n
seed_range(r::AbstractUnitRange) = r

run_suite(pomdp, make_policy, idx) =
  [run_episode(pomdp, make_policy(), SEED + i) for i in seed_range(idx)]

function summarize(eps)
  n = length(eps)
  rets = [e.ret for e in eps]
  return (ret = mean(rets), ret_sd = std(rets), coll = count(e -> e.collided, eps) / n,
          goal = count(e -> e.reached, eps) / n, stop = mean(e.n_stop for e in eps),
          blocks = mean(e.blocks for e in eps), rets = rets, eps = eps)
end

evaluate(pomdp, make_policy, n_episodes) = summarize(run_suite(pomdp, make_policy, n_episodes))

const SZ_GRID = [(R, θ) for R in (0.0, 1.0, 2.0, 3.0, 4.0, 6.0) for θ in (0.0, 1.0, 2.0, 3.0, 4.0)]

# Grid-tune a baseline family to its best mean return — steelman the incumbent.
function tune(pomdp, family, grid, n; log = nothing)
  best = nothing; best_ret = -Inf; best_p = nothing
  for params in grid
    m = evaluate(pomdp, () -> family(params...), n)
    log !== nothing && push!(log, (params = params, ret = m.ret, coll = m.coll, goal = m.goal))
    if m.ret > best_ret; best_ret = m.ret; best = m; best_p = params; end
  end
  return best_p, best
end

const VIEW_NAME = Dict(:full => "planner", :ce_mean => "ce-mean", :ce_map => "ce-map",
                       :payload_prior => "payload-prior", :payload_oracle => "payload-oracle",
                       :payload_recentred => "payload-recentred", :payload_narrow => "payload-narrow",
                       :mover_mean => "mover-mean")

function main()
  pomdp = build_pomdp()
  n = parse(Int, get(ENV, "EPISODES", "60"))
  include_planner = get(ENV, "PLANNER", "1") == "1"
  views = [Symbol(v) for v in split(get(ENV, "VIEWS", ""), ',', keepempty = false)]
  @printf("Occluded-crossing demo — %d seeded episodes, γ=%.2f, horizon=%d blocks (%.1f s)\n\n",
          n, DISCOUNT, MAXBLOCK, MAXBLOCK * DT)

  rows = Tuple{String,NamedTuple}[]

  push!(rows, ("run-fast", evaluate(pomdp, () -> RunFast(), n)))

  szp, szm = tune(pomdp, SlowZoneStop, SZ_GRID, n)
  push!(rows, ("slow-zone+stop (R=$(szp[1]), θ=$(szp[2]))", szm))

  pm = nothing
  if include_planner
    t = @elapsed pm = evaluate(pomdp, () -> BeliefPlanner(), n)
    push!(rows, ("belief-planner", pm))
    @printf("(planner: %.1f s for %d episodes, %.2f s/episode)\n\n", t, n, t / n)
  end
  vrows = Tuple{String,NamedTuple}[]
  for v in views
    t = @elapsed vm = evaluate(pomdp, () -> BeliefPlanner(view = v), n)
    push!(vrows, ("planner view=$(v)", vm))
    @printf("(view %s: %.1f s for %d episodes, %.2f s/episode)\n", v, t, n, t / n)
  end
  append!(rows, vrows)
  isempty(vrows) || println()

  @printf("%-32s %8s %7s %7s %8s %8s\n", "policy", "return", "coll%", "goal%", "stops", "blocks")
  println(repeat("-", 76))
  for (name, m) in rows
    @printf("%-32s %8.2f %6.0f%% %6.0f%% %8.1f %8.1f\n",
            name, m.ret, 100m.coll, 100m.goal, m.stop, m.blocks)
  end

  # Paired comparison on identical seeds: planner vs the tuned incumbent.
  if include_planner
    d = pm.rets .- szm.rets
    md = mean(d); ci = 1.96 * std(d) / sqrt(length(d))
    @printf("\npaired planner - slow-zone (same %d seeds): %+.2f ± %.2f (95%% CI), planner wins %d/%d episodes\n",
            length(d), md, ci, count(>(0), d), length(d))
    md - ci > 0 && println("=> difference is significant at the 5% level")
    for (name, vm) in vrows
      d = pm.rets .- vm.rets
      md = mean(d); ci = 1.96 * std(d) / sqrt(length(d))
      @printf("paired planner - %s: %+.2f ± %.2f (95%% CI), planner better %d / worse %d / tied %d\n",
              name, md, ci, count(>(1e-9), d), count(<(-1e-9), d), count(x -> abs(x) <= 1e-9, d))
    end
  end
end

# --- Paired-suite mode -----------------------------------------------------------
const POLICY_MAKERS = Dict(
  "run-fast"       => () -> RunFast(),
  "planner"        => () -> BeliefPlanner(),
  "known-payload"  => () -> BeliefPlanner(known_payload = true),
  "ce-mean"        => () -> BeliefPlanner(view = :ce_mean),
  "ce-map"         => () -> BeliefPlanner(view = :ce_map),
  "payload-prior"  => () -> BeliefPlanner(view = :payload_prior),
  "payload-oracle" => () -> BeliefPlanner(view = :payload_oracle),
  "payload-recentred" => () -> BeliefPlanner(view = :payload_recentred),
  "payload-narrow"    => () -> BeliefPlanner(view = :payload_narrow),
  "mover-mean"        => () -> BeliefPlanner(view = :mover_mean),
  "planner-olf"       => () -> BeliefPlanner(branch_obs = false),
  # OLF matched on nominal leaf-rollout count: 3 actions × 144 leaf rollouts = the planner's 6 obs × 3 × 24 = 432
  # leaf rollouts per root action
  "planner-olf-cm"    => () -> BeliefPlanner(branch_obs = false, n_leaf = 144),
  # paper/t1t2/probing-v1/PLAN.md. Depth 3: 3·6·3·6·3 = 972 leaves × 24 = 23,328
  # nominal rollouts; OLF-cm-d3: 3·3·3 = 27 leaves × 864 = 23,328.
  "planner-d3"        => () -> BeliefPlanner(depth = 3),
  "planner-olf-cm-d3" => () -> BeliefPlanner(depth = 3, branch_obs = false, n_leaf = 864),
  # Sensor-limited leaves at depth 2: 1,296 nominal rollouts each, as planner / planner-olf-cm.
  "planner-sl"        => () -> BeliefPlanner(leaf = :sensor),
  "planner-olf-cm-sl" => () -> BeliefPlanner(branch_obs = false, n_leaf = 144, leaf = :sensor),
)

const EPISODE_HEADER = "policy,seed_index,seed,ret,collided,reached,n_stop,blocks,time_s,mp,sm0,vc0,wall_s,actions"
const FILTER_HEADER  = "policy,seed_index,block,t,action,mp_true,mp_mean,mp_sd,n_rejuv,resampled,ess,underflow"

function write_suite(out, label, idx, eps, walls)
  tag = "$(label)_$(first(idx))-$(last(idx))"
  open(joinpath(out, "episodes_$tag.csv"), "w") do io
    println(io, EPISODE_HEADER)
    for (i, e, w) in zip(idx, eps, walls)
      @printf(io, "%s,%d,%d,%.10g,%d,%d,%d,%d,%.2f,%.10g,%.10g,%.10g,%.3f,%s\n",
              label, i, e.seed, e.ret, e.collided, e.reached, e.n_stop, e.blocks, e.time_s,
              e.mp, e.sm0, e.vc0, w, e.actions)
    end
  end
  any(e -> e.flog !== nothing, eps) || return
  open(joinpath(out, "filter_$tag.csv"), "w") do io
    println(io, FILTER_HEADER)
    for (i, e) in zip(idx, eps), (blk, f) in enumerate(e.flog)
      @printf(io, "%s,%d,%d,%.2f,%c,%.10g,%.10g,%.10g,%d,%d,%.6g,%d\n",
              label, i, blk, blk * DT, e.actions[blk], e.mp, f.mp_mean, f.mp_sd,
              f.n_rejuv, f.resampled, f.ess, f.underflow)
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
  if name == "slow-zone"
    grid = Any[]
    (R, θ), _ = tune(pomdp, SlowZoneStop, SZ_GRID, idx; log = grid)
    open(joinpath(out, "slowzone_grid_$(first(idx))-$(last(idx)).csv"), "w") do io
      println(io, "R,theta,ret,coll,goal")
      for g in grid
        @printf(io, "%g,%g,%.10g,%.6g,%.6g\n", g.params..., g.ret, g.coll, g.goal)
      end
    end
    make = () -> SlowZoneStop(R, θ)
    label = "slow-zone"
    @printf("slow-zone tuned on seeds %d:%d -> R=%g θ=%g\n", first(idx), last(idx), R, θ)
  else
    make = POLICY_MAKERS[name]
    label = get(ENV, "LABEL", name)
  end
  eps = Any[]; walls = Float64[]
  for i in idx
    w = @elapsed e = run_episode(pomdp, make(), SEED + i)
    push!(eps, e); push!(walls, w)
    @printf("%s seed %d: ret %7.2f coll %d goal %d stops %d blocks %d (%.1f s)\n",
            label, i, e.ret, e.collided, e.reached, e.n_stop, e.blocks, w)
    flush(stdout)
  end
  write_suite(out, label, idx, eps, walls)
  @printf("%s: %d episodes in %.1f s\n", label, length(idx), time() - t0)
end

if abspath(PROGRAM_FILE) == (@__FILE__)
  get(ENV, "MODE", "table") == "paired" ? paired_main() : main()
end
