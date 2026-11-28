include("model.jl")
include("filter.jl")
include("policies.jl")
include("pomcpow.jl")
include("recovery.jl")
using Printf
const SEED = 20260809
const MAXBLOCK = 60
const SALTS = Dict("planner-r2" => UInt64(11400714819323198485),
                   "planner-r3" => UInt64(13787848793156543929))
const POLICY = get(ENV, "POLICY", "slow-zone")
policy_seed(seed) = Xoshiro(seed ⊻ 0x5deece66d ⊻ get(SALTS, POLICY, UInt64(0)))
action_char(a) = a === :fast ? 'f' : a === :slow ? 's' : 'x'

function run_episode(pomdp, policy, seed; max_blocks=MAXBLOCK, trace=nothing)
  rng  = Xoshiro(seed)
  prng = policy_seed(seed)
  reset!(policy, pomdp, prng)
  s = rand(rng, initialstate(pomdp))       # identical across policies at fixed seed
  s0 = s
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
function main()
  makers = Dict("slow-zone" => () -> SlowZoneStop(3.0, 4.0),
                "pomcpow" => () -> SurvivalRecoveryPolicy(POMCPOWPolicy()),
                (k => () -> SurvivalRecoveryPolicy(BeliefPlanner()) for k in ("planner","planner-r2","planner-r3"))...)
  make = makers[POLICY]
  pomdp = build_pomdp()
  first_i = parse(Int, get(ENV, "FIRST", "1"))
  last_i = parse(Int, get(ENV, "LAST", "200"))
  out = get(ENV, "OUT", joinpath(@__DIR__, "..", "..", "paper", "output", "warehouse"))
  mkpath(out)
  path = joinpath(out, "episodes_$(POLICY)_$(first_i)-$(last_i).csv")
  ispath(path) && error("Output already exists: $path")
  open(path, "w") do io
    println(io, "policy,seed_index,seed,ret,collided,reached,n_stop,blocks,time_s,mp,sm0,vc0,wall_s,actions")
    for i in first_i:last_i
      wall = @elapsed r = run_episode(pomdp, make(), SEED+i)
      println(io, join((POLICY, i, r.seed, r.ret, Int(r.collided), Int(r.reached), r.n_stop,
                        r.blocks, r.time_s, r.mp, r.sm0, r.vc0, wall, r.actions), ','))
      flush(io)
    end
  end
  println(path)
end
abspath(PROGRAM_FILE) == (@__FILE__) && main()
