# paper/stockpf/run_stockpf.jl: the warehouse decision system run entirely through stock POMDPs.jl
# components. POMCPOW plans on the DecisionPOMDP, ParticleFilters' BootstrapFilter tracks it, and
# every physics call in the loop (environment step, filter prediction, tree expansion) goes through
# DecisionSystems' `transition`. The only user code in the loop is a `postprocess` function handed
# to BootstrapFilter through its documented keyword: roughening of the hidden constants,
# observation-driven rejuvenation of the mover's position (the warehouse filter's two fixes,
# filter.jl), and zero weight for particles that terminated while the true episode continues.
#
# Paired with paper A's suite (~/.julia/dev/DecisionSystems-t1-t2.jl/paper/t1t2/runs): same model.jl,
# seeds SEED + 1 ... SEED + 200 (SEED = 20260809), environment stream Xoshiro(seed), policy stream
# Xoshiro(seed ⊻ 0x5deece66d), same episode loop. The `slow-zone` row reruns the incumbent here; its
# per-seed returns must equal paper A's, which is what licenses pairing against paper A's rows.
#
# Policies (POLICIES, comma-separated):
#   slow-zone        tuned incumbent, R = 3 m, θ = 4 m (paper A's in-sample tuning)
#   pf-pomcpow       POMCPOW (paper A's / the interop matrix's stock config) + BootstrapFilter
#                    (60 particles) + the postprocess above; unpooled DecisionPOMDP
#   pf-pomcpow-pool  the same on a DecisionPOMDP with `pool = 1`; must reproduce pf-pomcpow exactly (P5)
#   pf-pomcpow-raw   the same with the stock BootstrapFilter and no postprocess
#
# Usage, one process per worker; the job list (policy × seed) is split round-robin:
#   POLICIES=slow-zone,pf-pomcpow FIRST=1 LAST=200 WORKER=1 WORKERS=48 OUT=<dir> \
#     julia --startup-file=no --project=<env> paper/stockpf/run_stockpf.jl

const REPO = normpath(joinpath(@__DIR__, "..", ".."))
const WH = joinpath(REPO, "WareHouse", "warehouse_robots")
const T_LOAD = time()
include(joinpath(WH, "model.jl"))
include(joinpath(WH, "filter.jl"))
include(joinpath(WH, "policies.jl"))

using ParticleFilters, POMCPOW, BasicPOMCP
import POMDPs
using Statistics, Printf, Random

const SEED = 20260809
const MAXBLOCK = 60
const N_PARTICLES = 60
policy_seed(seed) = Xoshiro(seed ⊻ 0x5deece66d)

const POMDP_PLAIN = build_pomdp()
const POMDP_POOL = DecisionPOMDP(model = POMDP_PLAIN.model, actions = ACTIONS, discount = DISCOUNT,
                                 initialstate = INITIAL_STATE, pool = 1)

# --- the postprocess: user code through BootstrapFilter's `postprocess` keyword --------------------
mutable struct WarehousePostprocess{M} <: Function
  pomdp::M
  n_depleted::Int        # updates where no particle could explain the reading (belief left as is)
  n_rejuvenated::Int
end
WarehousePostprocess(m) = WarehousePostprocess(m, 0, 0)

function rejuvenate(p, o, rng)
  all(==(NO_OBS), o.sm) && return p
  stale = ntuple(k -> o.sm[k] != NO_OBS && abs(p.sm[k] - o.sm[k]) > REJUV_GATE * SIG_SM, K_MOVERS)
  any(stale) || return p
  (se = p.se, ve = p.ve, xe = p.xe, mp = p.mp,
   sm = ntuple(k -> stale[k] ? o.sm[k] + SIG_SM * randn(rng) : p.sm[k], K_MOVERS),
   vm = p.vm, xm = p.xm,
   vc = ntuple(k -> stale[k] ? clamp(p.vc[k] * exp(REJUV_VC * randn(rng)), 0.3, 1.5) : p.vc[k],
               K_MOVERS))
end

# bp holds the predicted particles weighted by the reading; bb is the (possibly resampled) belief
# they were predicted from, index for index. Jittered particles are reweighted from bb's weights.
function (pp::WarehousePostprocess)(bp, a, o, b, bb, rng)
  m = pp.pomdp
  ps = copy(particles(bp)); ws = Vector{Float64}(undef, length(ps))
  for i in eachindex(ps)
    p = ps[i]
    if isterminal(m, p)                  # the true episode continues, so this hypothesis is refuted
      ws[i] = 0.0; continue
    end
    r = roughen(p, rng)
    q = rejuvenate(r, o, rng)
    if isterminal(m, q)                  # never create a terminal state by jitter
      q = p
    elseif q !== r && q.sm != r.sm
      pp.n_rejuvenated += 1
    end
    ps[i] = q
    ws[i] = ParticleFilters.weight(bb, i) * POMDPs.pdf(observe_fn(q), o)
  end
  if !(sum(ws) > 0)
    pp.n_depleted += 1
    return bp
  end
  return WeightedParticleBelief(ps, ws)
end

# --- POMCPOW, configured as in paper A (pomcpow.jl, POLICY=pomcpow) and the interop matrix ----------
const N_FALLBACK = Ref(0)
function terminal_belief_fallback(b, ex)
  ex isa BasicPOMCP.AllSamplesTerminal || rethrow(ex)
  N_FALLBACK[] += 1
  return :slow
end
pomcpow_solver(rng) = POMCPOWSolver(; tree_queries = 1000, max_depth = 10, criterion = MaxUCB(10.0),
  enable_action_pw = false, k_observation = 4.0, alpha_observation = 0.25, rng = rng,
  default_action = terminal_belief_fallback)

mutable struct StockPolicy <: Policy
  pomdp::Any            # the DecisionPOMDP the planner and the filter use (pooled or not)
  postprocess::Bool
  planner::Any
  updater::Any
  belief::Any
  pp::Any
  n_filter_error::Int   # updates the stock filter refused (all weights zero / all particles terminal)
end
StockPolicy(m; postprocess = true) = StockPolicy(m, postprocess, nothing, nothing, nothing, nothing, 0)

function reset!(p::StockPolicy, pomdp, rng)
  p.pp = p.postprocess ? WarehousePostprocess(p.pomdp) : nothing
  p.updater = p.postprocess ? BootstrapFilter(p.pomdp, N_PARTICLES; postprocess = p.pp, rng = rng) :
                              BootstrapFilter(p.pomdp, N_PARTICLES; rng = rng)
  p.planner = POMDPs.solve(pomcpow_solver(rng), p.pomdp)
  p.belief = POMDPs.initialize_belief(p.updater, initialstate(p.pomdp))
  return nothing
end
decide(p::StockPolicy, pomdp, rng) = POMDPs.action(p.planner, p.belief)
# The stock filter throws when every weight is zero or every particle is terminal. Record it and keep
# the previous belief (skip the update), the smallest intervention that lets the episode finish.
# It also returns, with a warning, beliefs whose weights are all zero, which POMCPOW cannot sample.
# Both count as refused updates.
function observe!(p::StockPolicy, pomdp, a, o, rng)
  bp = try
    POMDPs.update(p.updater, p.belief, a, o)
  catch e
    msg = sprint(showerror, e)
    (occursin("all weights are zero", msg) || occursin("were terminal", msg)) || rethrow(e)
    nothing
  end
  if bp === nothing || !(weight_sum(bp) > 0)
    p.n_filter_error += 1
  else
    p.belief = bp
  end
  return nothing
end

const MAKERS = Dict(
  "slow-zone"       => () -> SlowZoneStop(3.0, 4.0),
  "pf-pomcpow"      => () -> StockPolicy(POMDP_PLAIN),
  "pf-pomcpow-pool" => () -> StockPolicy(POMDP_POOL),
  "pf-pomcpow-raw"  => () -> StockPolicy(POMDP_PLAIN; postprocess = false))

action_char(a) = a === :fast ? 'f' : a === :slow ? 's' : 'x'

function mp_stats(b)
  b === nothing && return (NaN, NaN, 0)
  ws = weights(b); ps = particles(b); W = sum(ws)
  W > 0 || return (NaN, NaN, 0)
  m = sum(w * p.mp for (p, w) in zip(ps, ws)) / W
  v = sum(w * (p.mp - m)^2 for (p, w) in zip(ps, ws)) / W
  d = length(unique(p.mp for (p, w) in zip(ps, ws) if w > 0))
  return (m, sqrt(max(v, 0.0)), d)
end

# Same loop as paper A's run_episode: environment on the unpooled model and `rng`, policy on `prng`.
function run_episode(name, seed_index)
  pomdp = POMDP_PLAIN
  policy = MAKERS[name]()
  seed = SEED + seed_index
  rng = Xoshiro(seed); prng = policy_seed(seed)
  N_FALLBACK[] = 0
  t_ep = time()
  reset!(policy, pomdp, prng)
  s = rand(rng, initialstate(pomdp)); s0 = s
  total = 0.0; disc = 1.0
  collided_ep = false; reached = false; n_stop = 0; blocks = 0
  acts = Char[]; t_plan = Float64[]; t_upd = Float64[0.0]
  for _ in 1:MAXBLOCK
    t0 = time(); a = decide(policy, pomdp, prng); push!(t_plan, time() - t0)
    sp = rand(rng, transition(pomdp, s, a))
    o  = rand(rng, observation(pomdp, s, a, sp))
    total += disc * reward(pomdp, s, a, sp); disc *= DISCOUNT
    a === :stop && (n_stop += 1)
    blocks += 1; push!(acts, action_char(a))
    if isterminal(pomdp, sp)
      collided_ep = collided(sp)
      reached = !collided_ep && sp.se >= S_GOAL
      s = sp
      break
    end
    t0 = time(); observe!(policy, pomdp, a, o, prng); push!(t_upd, time() - t0)
    s = sp
  end
  dec = t_plan .+ t_upd[1:length(t_plan)]     # decision k: update after reading k-1, then plan
  b = policy isa StockPolicy ? policy.belief : nothing
  mpm, mpsd, mpd = mp_stats(b)
  pp = policy isa StockPolicy ? policy.pp : nothing
  return (policy = name, seed_index = seed_index, seed = seed, ret = total,
          collided = Int(collided_ep), reached = Int(reached), n_stop = n_stop, blocks = blocks,
          time_s = blocks * DT, mp = s0.mp, sm0 = s0.sm[1], vc0 = s0.vc[1], wall_s = time() - t_ep,
          plan_mean_s = mean(t_plan), dec_mean_s = mean(dec), dec_max_s = maximum(dec),
          frac_dec_le_0p5 = count(<=(0.5), dec) / length(dec),
          n_fallback = N_FALLBACK[], n_depleted = pp === nothing ? 0 : pp.n_depleted,
          n_rejuvenated = pp === nothing ? 0 : pp.n_rejuvenated,
          n_filter_error = policy isa StockPolicy ? policy.n_filter_error : 0,
          mp_post_mean = mpm, mp_post_sd = mpsd, mp_post_distinct = mpd, actions = String(acts))
end

const COLS = (:policy, :seed_index, :seed, :ret, :collided, :reached, :n_stop, :blocks, :time_s, :mp,
              :sm0, :vc0, :wall_s, :plan_mean_s, :dec_mean_s, :dec_max_s, :frac_dec_le_0p5,
              :n_fallback, :n_depleted, :n_rejuvenated, :n_filter_error, :mp_post_mean, :mp_post_sd,
              :mp_post_distinct, :actions)
fmt(x::AbstractFloat) = @sprintf("%.8f", x)   # paper A's CSVs print returns with 8 decimals
fmt(x) = string(x)

function main()
  names = split(get(ENV, "POLICIES", "slow-zone,pf-pomcpow"), ",")
  first_i = parse(Int, get(ENV, "FIRST", "1")); last_i = parse(Int, get(ENV, "LAST", "200"))
  w = parse(Int, get(ENV, "WORKER", "1")); nw = parse(Int, get(ENV, "WORKERS", "1"))
  out = get(ENV, "OUT", joinpath(@__DIR__, "runs")); mkpath(out)
  idx = haskey(ENV, "SEEDS") ? parse.(Int, split(ENV["SEEDS"], ",")) : collect(first_i:last_i)
  jobs = [(String(n), i) for i in idx for n in names]
  mine = jobs[w:nw:end]
  path = joinpath(out, @sprintf("episodes_w%03d%s.csv", w, get(ENV, "TAG", "")))
  @printf("worker %d/%d: %d jobs; model loaded in %.1f s\n", w, nw, length(mine), time() - T_LOAD)
  flush(stdout)
  open(path, "w") do io
    println(io, join(COLS, ","))
    for (n, i) in mine
      r = run_episode(n, i)
      println(io, join((fmt(getfield(r, c)) for c in COLS), ",")); flush(io)
      @printf("%-16s seed %3d  ret %8.3f  coll %d  blocks %2d  wall %6.1f s\n",
              n, i, r.ret, r.collided, r.blocks, r.wall_s)
      flush(stdout)
    end
  end
end

abspath(PROGRAM_FILE) == (@__FILE__) && main()
