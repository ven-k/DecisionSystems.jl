const REPO = normpath(joinpath(@__DIR__, "..", ".."))
const T_LOAD = time()
include(joinpath(REPO, "WareHouse", "warehouse_robots", "model.jl"))   # `using ModelingToolkit` lives here

using ParticleFilters, BasicPOMCP, POMCPOW, MCTS, ARDESPOT
using Statistics, Printf, Random
import POMDPs                      # POMDPs.solve / POMDPs.transition: SciMLBase and MTK export the same names

println("load: ", round(time() - T_LOAD, digits = 1), " s")

const SEED      = 20260809
const N_EP      = parse(Int, get(ENV, "EPISODES", "5"))
const MAXBLOCK  = 60
const QUERIES   = parse(Int, get(ENV, "QUERIES", "1000"))
const DEPTH     = parse(Int, get(ENV, "DEPTH", "10"))
const NPART     = parse(Int, get(ENV, "PARTICLES", "200"))
const UCB_C     = parse(Float64, get(ENV, "UCB_C", "10"))
const RUN_DESPOT    = get(ENV, "DESPOT", "1") == "1"
const DESPOT_K      = parse(Int, get(ENV, "DESPOT_K", "50"))
const DESPOT_TRIALS = parse(Int, get(ENV, "DESPOT_TRIALS", "100"))
const DESPOT_UB     = 20.0   # constant upper bound: best case is 14 m progress + 4 goal bonus < 20
const SEEDS     = SEED .+ (1:N_EP)

policy_seed(seed) = Xoshiro(seed ⊻ 0x5deece66d)          # same split as run.jl
despot_seed(seed) = MersenneTwister(seed ⊻ 0x5deece66d)  # DESPOTSolver's rng field is typed MersenneTwister

const pomdp = build_pomdp()
const mdp   = UnderlyingMDP(pomdp)                        # full-state MDP for MCTS-DPW (POMDPTools wrapper)

const FAIL = (ret = NaN, reached = false, collided = false, n_stop = 0, blocks = 0, wall = NaN)

errmsg(e) = first(replace(sprint(showerror, e), '\n' => ' '), 200)

function pomdp_episode(seed, make_planner, make_updater)
  rng  = Xoshiro(seed)
  prng = policy_seed(seed)
  t0 = time()
  try
    up = make_updater(prng)
    planner = make_planner(prng)
    s = rand(rng, initialstate(pomdp))
    b = initialize_belief(up, initialstate(pomdp))
    total = 0.0; disc = 1.0; n_stop = 0; blocks = 0; coll = false; reached = false
    for _ in 1:MAXBLOCK
      a  = action(planner, b)
      sp = rand(rng, POMDPs.transition(pomdp, s, a))
      o  = rand(rng, POMDPs.observation(pomdp, s, a, sp))
      total += disc * reward(pomdp, s, a, sp); disc *= DISCOUNT
      a === :stop && (n_stop += 1); blocks += 1
      if isterminal(pomdp, sp)
        coll = collided(sp); reached = !coll && sp.se >= S_GOAL
        break
      end
      b = update(up, b, a, o)
      s = sp
    end
    return (ret = total, reached = reached, collided = coll, n_stop = n_stop, blocks = blocks,
            wall = time() - t0, err = nothing)
  catch e
    return (; FAIL..., wall = time() - t0, err = errmsg(e))
  end
end

function mdp_episode(seed, make_planner)
  rng  = Xoshiro(seed)
  prng = policy_seed(seed)
  t0 = time()
  try
    planner = make_planner(prng)
    s = rand(rng, initialstate(mdp))                     # same initial draw as the POMDP rows
    total = 0.0; disc = 1.0; n_stop = 0; blocks = 0; coll = false; reached = false
    for _ in 1:MAXBLOCK
      a  = action(planner, s)
      sp = rand(rng, POMDPs.transition(mdp, s, a))
      total += disc * reward(mdp, s, a, sp); disc *= DISCOUNT
      a === :stop && (n_stop += 1); blocks += 1
      if isterminal(mdp, sp)
        coll = collided(sp); reached = !coll && sp.se >= S_GOAL
        break
      end
      s = sp
    end
    return (ret = total, reached = reached, collided = coll, n_stop = n_stop, blocks = blocks,
            wall = time() - t0, err = nothing)
  catch e
    return (; FAIL..., wall = time() - t0, err = errmsg(e))
  end
end

function constant_episode(seed, a)
  rng = Xoshiro(seed)
  s = rand(rng, initialstate(pomdp))
  total = 0.0; disc = 1.0; blocks = 0; coll = false; reached = false
  for _ in 1:MAXBLOCK
    sp = rand(rng, POMDPs.transition(pomdp, s, a))
    rand(rng, POMDPs.observation(pomdp, s, a, sp))
    total += disc * reward(pomdp, s, a, sp); disc *= DISCOUNT; blocks += 1
    if isterminal(pomdp, sp)
      coll = collided(sp); reached = !coll && sp.se >= S_GOAL
      break
    end
    s = sp
  end
  (ret = total, reached = reached, collided = coll, n_stop = a === :stop ? blocks : 0,
   blocks = blocks, wall = 0.0, err = nothing)
end

# FILTER_FIX=1: multiply each likelihood by the incoming normalized weight, which ParticleFilters 0.6.1's
# reweighter drops when it skips resampling. Everything else is unchanged.
const FILTER_FIX = get(ENV, "FILTER_FIX", "0") == "1"
carry_weights(bp, a, o, b, bb, rng) = (W = ParticleFilters.weight_sum(bb);
  WeightedParticleBelief(particles(bp),
    [ParticleFilters.weight(bp, i) * (ParticleFilters.weight(bb, i) / W) for i in 1:ParticleFilters.n_particles(bp)]))
make_filter(prng) = FILTER_FIX ? BootstrapFilter(pomdp, NPART; postprocess = carry_weights, rng = prng) :
                                 BootstrapFilter(pomdp, NPART; rng = prng)
make_pomcp(prng)   = POMDPs.solve(POMCPSolver(tree_queries = QUERIES, max_depth = DEPTH, c = UCB_C,
                                              rng = prng), pomdp)
make_pomcpow(prng) = POMDPs.solve(POMCPOWSolver(tree_queries = QUERIES, max_depth = DEPTH,
                                                criterion = MaxUCB(UCB_C), enable_action_pw = false,
                                                k_observation = 4.0, alpha_observation = 0.25,
                                                rng = prng), pomdp)
make_dpw(prng)     = POMDPs.solve(DPWSolver(n_iterations = QUERIES, depth = DEPTH,
                                            exploration_constant = UCB_C, enable_action_pw = false,
                                            rng = prng), mdp)
make_despot(sd) = prng -> begin
  drng = despot_seed(sd)
  POMDPs.solve(DESPOTSolver(K = DESPOT_K, D = DEPTH, T_max = Inf, max_trials = DESPOT_TRIALS, lambda = 0.01,
                            rng = drng, random_source = MemorizingSource(DESPOT_K, DEPTH, drng; move_warning = false),
                            bounds = IndependentBounds(DefaultPolicyLB(RandomPolicy(pomdp; rng = prng)), DESPOT_UB,
                                                       check_terminal = true, consistency_fix_thresh = 1e-5)), pomdp)
end
function belief_mean(b)
  ws = weight_sum(b); se = 0.0; sm = 0.0; mp = 0.0; mp2 = 0.0
  for (p, w) in weighted_particles(b)
    se += w * p.se; sm += w * p.sm[1]; mp += w * p.mp; mp2 += w * p.mp^2
  end
  (se = se / ws, sm = sm / ws, mp = mp / ws, mp_sd = sqrt(max(mp2 / ws - (mp / ws)^2, 0.0)))
end

ce_action(m) = (m.se < SE_CROSS - 0.6 && SM_CROSS - 2.5 < m.sm < SM_CROSS + 0.6) ? :stop :
               abs(m.se - SE_CROSS) < 3.0 ? :slow : :fast

function filter_episode(seed)
  rng = Xoshiro(seed); prng = policy_seed(seed); t0 = time()
  try
    up = make_filter(prng)
    s = rand(rng, initialstate(pomdp))
    b = initialize_belief(up, initialstate(pomdp))
    total = 0.0; disc = 1.0; n_stop = 0; blocks = 0; coll = false; reached = false; zero_w = 0
    for _ in 1:MAXBLOCK
      a  = ce_action(belief_mean(b))
      sp = rand(rng, POMDPs.transition(pomdp, s, a))
      o  = rand(rng, POMDPs.observation(pomdp, s, a, sp))
      total += disc * reward(pomdp, s, a, sp); disc *= DISCOUNT
      a === :stop && (n_stop += 1); blocks += 1
      if isterminal(pomdp, sp)
        coll = collided(sp); reached = !coll && sp.se >= S_GOAL
        break
      end
      b = update(up, b, a, o)
      weight_sum(b) > 0 || (zero_w += 1)
      s = sp
    end
    m = belief_mean(b)              # b estimates s (the last filtered state)
    nuniq = length(unique(p.mp for p in particles(b)))   # distinct payload values left: 1 = collapsed
    return (ret = total, reached = reached, collided = coll, n_stop = n_stop, blocks = blocks,
            wall = time() - t0, err = nothing,
            mp_err = abs(m.mp - s.mp), mp_sd = m.mp_sd, sm_err = abs(m.sm - s.sm[1]), zero_w = zero_w, nuniq = nuniq)
  catch e
    return (; FAIL..., wall = time() - t0, err = errmsg(e), mp_err = NaN, mp_sd = NaN, sm_err = NaN, zero_w = -1, nuniq = 0)
  end
end

const RL = POMDPTools.CommonRLIntegration.RL

function reactive(o, se_hat)
  o.sm[1] != NO_OBS && se_hat < SE_CROSS - 0.6 && SM_CROSS - 3.0 < o.sm[1] < SM_CROSS + 0.6 && return :stop
  SE_CROSS - 3.0 < se_hat < SE_CROSS + 0.5 && return :slow
  return :fast
end

function commonrl_episode(seed)
  t0 = time()
  try
    Random.seed!(seed)
    s0  = rand(Xoshiro(seed), initialstate(pomdp))
    env = POMDPCommonRLEnv{Any,Any}(pomdp, s0)        # {Any,Any}: no convert_o/convert_s (see adapter row)
    o = RL.observe(env)
    total = 0.0; disc = 1.0; steps = 0; n_stop = 0
    while !RL.terminated(env) && steps < MAXBLOCK
      a = reactive(o, o.se)
      r = RL.act!(env, a)
      total += disc * r; disc *= DISCOUNT; steps += 1
      a === :stop && (n_stop += 1)
      o = RL.observe(env)
    end
    s = env.s
    coll = collided(s); reached = !coll && s.se >= S_GOAL
    return (ret = total, reached = reached, collided = coll, n_stop = n_stop, blocks = steps,
            wall = time() - t0, err = nothing)
  catch e
    return (; FAIL..., wall = time() - t0, err = errmsg(e))
  end
end

function commonrl_default_check()
  Random.seed!(SEED + 1)
  s0 = rand(Xoshiro(SEED + 1), initialstate(pomdp))
  r = Dict{String,String}()
  r["pomdp.observe"] = try string(RL.observe(POMDPCommonRLEnv(pomdp, s0))) catch e; "ERROR " * errmsg(e) end
  r["mdp.observe"]   = try string(RL.observe(MDPCommonRLEnv(mdp, s0)))     catch e; "ERROR " * errmsg(e) end
  r["pomdp.act!"]    = try string(RL.act!(POMDPCommonRLEnv{Any,Any}(pomdp, s0), :slow)) catch e; "ERROR " * errmsg(e) end
  return r
end

const MTK = ModelingToolkit
function build_tank_mdp(; prob_kwargs...)
  sys = let t = MTK.t_nounits, D = MTK.D_nounits
    MTK.@variables h(t) = 5.0
    MTK.@parameters inflow = 1.0 k = 0.5
    MTK.mtkcompile(MTK.System([D(h) ~ inflow - k * sqrt(max(h, 0))], t; name = :tank))
  end
  DecisionMDP(sys; inputs = [sys.inflow], dt_decision = 1.0, alg = Tsit5(),
              reward_fn = (s, a, sp) -> -abs(sp.h - 10.0), actions = [0.0, 1.0, 2.0],
              discount = 0.95, initialstate = Deterministic((h = 5.0,)), prob_kwargs...)
end

function tank_episode(tank, seed; steps = 10)
  prng = policy_seed(seed); t0 = time()
  try
    planner = POMDPs.solve(DPWSolver(n_iterations = 300, depth = 10, exploration_constant = 5.0,
                                     enable_action_pw = false, rng = prng), tank)
    s = (h = 5.0,); total = 0.0; disc = 1.0; acts = Float64[]
    for _ in 1:steps
      a = action(planner, s); push!(acts, a)
      sp = rand(prng, POMDPs.transition(tank, s, a))
      total += disc * reward(tank, s, a, sp); disc *= discount(tank); s = sp
    end
    return (ret = total, h_end = s.h, acts = acts, wall = time() - t0, err = nothing)
  catch e
    return (ret = NaN, h_end = NaN, acts = Float64[], wall = time() - t0, err = errmsg(e))
  end
end

function summarize(results)
  ok = filter(r -> r.err === nothing, results)
  n = length(results); nok = length(ok)
  rets = [r.ret for r in results]
  if nok == 0
    return (n = n, nok = 0, ret = NaN, sd = NaN, goals = 0, colls = 0, blocks = NaN, stops = NaN,
            wall = NaN, rets = rets, errs = unique(r.err for r in results if r.err !== nothing))
  end
  (n = n, nok = nok, ret = mean(r.ret for r in ok), sd = nok > 1 ? std(r.ret for r in ok) : 0.0,
   goals = count(r -> r.reached, ok), colls = count(r -> r.collided, ok),
   blocks = mean(r.blocks for r in ok), stops = mean(r.n_stop for r in ok),
   wall = mean(r.wall for r in ok), rets = rets,
   errs = unique(r.err for r in results if r.err !== nothing))
end

result_cell(sm) = sm.nok == 0 ? "does not run" :
  @sprintf("ret %6.2f (sd %4.2f)  goal %d/%d  coll %d/%d  blocks %4.1f  stops %4.1f",
           sm.ret, sm.sd, sm.goals, sm.nok, sm.colls, sm.nok, sm.blocks, sm.stops) *
  (sm.nok < sm.n ? @sprintf("  [%d/%d episodes errored]", sm.n - sm.nok, sm.n) : "")

fmt_rets(rets) = join((isnan(r) ? "   err" : @sprintf("%6.2f", r) for r in rets), " ")

println("\n== versions ==")
for m in (DecisionSystems, POMDPs, POMDPTools, BasicPOMCP, POMCPOW, ARDESPOT, MCTS, ParticleFilters,
          SciMLBase, ModelingToolkit, OrdinaryDiffEq, WareHouse)
  println(rpad(string(nameof(m)), 18), pkgversion(m))
end
println(rpad("julia", 18), VERSION, "  threads=", Threads.nthreads())
println("\n== protocol ==")
println("seeds: ", first(SEEDS), "..", last(SEEDS), " (SEED=", SEED, "+1..", N_EP, ")  horizon ", MAXBLOCK,
        " blocks x ", DT, " s  discount ", DISCOUNT, "  K_MOVERS=", K_MOVERS)
println("budget: tree_queries/n_iterations=", QUERIES, "  max_depth=", DEPTH, "  UCB c=", UCB_C,
        "  particles=", NPART, "  DESPOT K=", DESPOT_K, " trials=", DESPOT_TRIALS, " UB=", DESPOT_UB)
println("model: ", nameof(typeof(pomdp)), "  statetype=", statetype(pomdp), "  obstype=", obstype(pomdp),
        "  actions=", actions(pomdp))

rows = NamedTuple[]
perseed = Pair{String,Vector{Float64}}[]
function addrow!(name, unmodified, config, results, notes)
  sm = summarize(results)
  err = isempty(sm.errs) ? "" : "  error: " * first(sm.errs)
  push!(rows, (name = name, unmodified = unmodified, config = config, result = result_cell(sm),
               wall = sm.wall, notes = notes * err))
  push!(perseed, name => sm.rets)
  @printf("%-34s %s  wall %.1f s/ep\n", name, result_cell(sm), sm.wall); flush(stdout)
  return sm
end

println("\n== episodes ==")
addrow!("reference: always :fast", "n/a", "no planner", [constant_episode(sd, :fast) for sd in SEEDS], "open-loop context row")
addrow!("reference: always :slow", "n/a", "no planner", [constant_episode(sd, :slow) for sd in SEEDS], "open-loop context row")

sm_pomcp = addrow!("BasicPOMCP + BootstrapFilter, random rollouts", "yes",
  "POMCPSolver(tree_queries=$QUERIES, max_depth=$DEPTH, c=$UCB_C, rng); rollout RandomPolicy (default); BootstrapFilter(pomdp, $NPART)",
  [pomdp_episode(sd, make_pomcp, make_filter) for sd in SEEDS],
  "no methods defined; POMDPs.solve qualified (SciMLBase/MTK export solve)")
sm_pow = addrow!("POMCPOW + BootstrapFilter, random rollouts", "yes",
  "POMCPOWSolver(tree_queries=$QUERIES, max_depth=$DEPTH, MaxUCB($UCB_C), enable_action_pw=false, k_obs=4, alpha_obs=0.25, rng); rollout RandomPolicy (default)",
  [pomdp_episode(sd, make_pomcpow, make_filter) for sd in SEEDS],
  "obs widening uses POMDPs.observation pdf (model's FloorObs)")
if RUN_DESPOT
  sm_despot = addrow!("ARDESPOT + BootstrapFilter, random-policy LB", "yes*",
    "DESPOTSolver(K=$DESPOT_K, D=$DEPTH, T_max=Inf, max_trials=$DESPOT_TRIALS, lambda=0.01, bounds=IndependentBounds(DefaultPolicyLB(RandomPolicy), $DESPOT_UB, check_terminal=true), rng::MersenneTwister, MemorizingSource(move_warning=false))",
    [pomdp_episode(sd, make_despot(sd), make_filter) for sd in SEEDS],
    "*registry: ARDESPOT 0.3.8 compat is ParticleFilters 0.4-0.5; tested with 0.6.1 in the archived manifest")
end

sm_dpw = addrow!("MCTS-DPW on UnderlyingMDP, random rollouts", "yes",
  "DPWSolver(n_iterations=$QUERIES, depth=$DEPTH, exploration_constant=$UCB_C, enable_action_pw=false, rng); rollout RandomPolicy (default)",
  [mdp_episode(sd, make_dpw) for sd in SEEDS],
  "full-state MDP (sees payload + occluded mover): fully observed benchmark")
sm_filt = let res = [filter_episode(sd) for sd in SEEDS]
  sm = addrow!("ParticleFilters.BootstrapFilter (alone)", "yes",
    "BootstrapFilter(pomdp, $NPART; rng) + initialize_belief/update; action = CE rule on posterior mean",
    res, "no methods defined; uses POMDPs.transition + observation pdf")
  ok = filter(r -> r.err === nothing, res)
  if !isempty(ok)
    @printf("    posterior at episode end: |E[mp]-mp| %.2f kg (post. sd %.3f kg), |E[sm]-sm| %.2f m, zero-weight updates %d, distinct mp values among %d particles: %s (over %d episodes)\n",
            mean(r.mp_err for r in ok), mean(r.mp_sd for r in ok), mean(r.sm_err for r in ok),
            sum(r.zero_w for r in ok), NPART, join((r.nuniq for r in ok), "/"), length(ok))
    push!(rows, (name = "   (filter posterior, mean over episodes)", unmodified = "", config = "",
                 result = @sprintf("|E[mp]-mp| %.2f kg  post.sd %.3f kg  |E[sm]-sm| %.2f m  zero-weight updates %d  distinct mp per episode %s of %d",
                                   mean(r.mp_err for r in ok), mean(r.mp_sd for r in ok), mean(r.sm_err for r in ok),
                                   sum(r.zero_w for r in ok), join((r.nuniq for r in ok), "/"), NPART), wall = NaN,
                 notes = "stock filter has no roughening: 1 distinct value = collapsed on the hidden constant"))
  end
  sm
end

sm_rl = addrow!("POMDPTools CommonRL env {Any,Any}", "yes",
  "POMDPCommonRLEnv{Any,Any}(pomdp, s0); reset!/observe/act!/terminated; reactive rule on raw obs",
  [commonrl_episode(sd) for sd in SEEDS],
  "{Any,Any} disables convert_o/convert_s; seeded via Random.seed! (env has no rng arg)")

checks = commonrl_default_check()
for (name, result) in checks
  startswith(result, "ERROR") && error("$name: $result")
end
println("\n== MTK ext u0 round-trip check (an initializeprob re-derives u0 from Initial(x) params in p) ==")
println("  tank dh/dt = inflow - k*sqrt(h), inflow = 2, dt = 1: a transition from h = 8 must not equal one from h = 5")
for (label, kw) in (("ext default kwargs", (;)), ("build_initializeprob=false", (; build_initializeprob = false)))
  try
    tk = build_tank_mdp(; kw...)
    h5 = rand(POMDPs.transition(tk, (h = 5.0,), 2.0)).h
    h8 = rand(POMDPs.transition(tk, (h = 8.0,), 2.0)).h
    @printf("  %-28s  h=5 -> %.4f   h=8 -> %.4f   %s\n", label, h5, h8,
            abs(h8 - h5) < 1e-6 ? "u0 CLOBBERED: both transitions restart from the default h = 5" : "ok: u0 honoured")
  catch e
    println("  ", label, ": ERROR ", errmsg(e))
  end
end

println("\n== MCTS-DPW on the MTK tank MDP (ext constructor, explicit MTK API, build_initializeprob=false) ==")
tank_cell = try
  tank = build_tank_mdp(; build_initializeprob = false)
  res = [tank_episode(tank, sd) for sd in SEEDS]
  ok = filter(r -> r.err === nothing, res)
  for (sd, r) in zip(SEEDS, res)
    r.err === nothing ? @printf("  seed %d: return %.3f  h_end %.3f  actions %s  wall %.2f s\n", sd, r.ret, r.h_end, r.acts, r.wall) :
                        println("  seed ", sd, ": ERROR ", r.err)
  end
  isempty(ok) ? "does not run: " * first(res).err :
    @sprintf("10-step return %.3f (sd %.3f) over %d seeds, h_end %.2f, wall %.2f s/ep", mean(r.ret for r in ok),
             length(ok) > 1 ? std(r.ret for r in ok) : 0.0, length(ok), mean(r.h_end for r in ok), mean(r.wall for r in ok)) *
    (length(ok) < length(res) ? "  [$(length(res)-length(ok)) errored]" : "")
catch e
  println("  tank build FAILED: ", errmsg(e))
  "does not run: " * errmsg(e)
end
push!(rows, (name = "MCTS-DPW on MTK tank DecisionMDP", unmodified = startswith(tank_cell, "does not run") ? "no" : "yes",
             config = "DecisionMDP(sys; inputs=[inflow], dt=1, Tsit5, build_initializeprob=false) NamedTuple states; DPWSolver(n_iterations=300, depth=10, c=5, enable_action_pw=false)",
             result = tank_cell, wall = NaN, notes = "tank System built with MTK.@variables/@parameters/System/mtkcompile"))

println("\n", "="^150)
println("INTEROP MATRIX — DecisionSystems ", pkgversion(DecisionSystems), " — warehouse DecisionPOMDP, seeds ",
        first(SEEDS), "..", last(SEEDS), ", budget ", QUERIES, " queries, depth ", DEPTH, ", ", NPART, " particles")
println("="^150)
@printf("%-46s | %-6s | %s\n", "component", "unmod?", "seeded result (mean over episodes)")
@printf("%-46s | %-6s | %s\n", "", "", "solver/updater config")
@printf("%-46s | %-6s | %s\n", "", "", "wall/episode | adapters needed / notes")
println("-"^150)
for r in rows
  @printf("%-46s | %-6s | %s\n", r.name, r.unmodified, r.result)
  isempty(r.config) || @printf("%-46s | %-6s | %s\n", "", "", r.config)
  @printf("%-46s | %-6s | %s | %s\n", "", "", isnan(r.wall) ? "wall n/a" : @sprintf("wall %.1f s/ep", r.wall), r.notes)
  println("-"^150)
end
println("\nper-seed discounted returns (same seeded episodes in every row):")
@printf("%-46s %s\n", "seed", join((@sprintf("%8d", sd) for sd in SEEDS), ""))
for (name, rets) in perseed
  @printf("%-46s %s\n", name, join((isnan(r) ? "     err" : @sprintf("%8.2f", r) for r in rets), ""))
end
println("\ntotal script time: ", round(time() - T_LOAD, digits = 1), " s")
