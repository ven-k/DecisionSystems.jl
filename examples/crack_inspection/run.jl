# Compare the reported policies using independent environment and policy random streams.
include("model.jl")
include("filter.jl")
include("policies.jl")
include("recovery.jl")
using Printf

const SEED = 20260806
const MAXBLOCK = 80
policies = Dict("periodic" => () -> PeriodicThreshold(2, 0.004),
                "always-inspect" => () -> AlwaysInspect(0.010),
                "run-to-failure" => () -> RunToFailure(),
                "planner" => () -> SurvivalRecoveryPolicy(BeliefPlanner()),
                "planner-r2" => () -> SurvivalRecoveryPolicy(BeliefPlanner()))

function run_episode(pomdp, policy, seed, salt)
  rng = Xoshiro(seed)
  prng = Xoshiro(seed ⊻ 0x5deece66d ⊻ salt)
  reset!(policy, pomdp, prng)
  s = rand(rng, initialstate(pomdp))
  component = s.C
  total = 0.0
  discount_factor = 1.0
  actions_taken = Char[]
  ruptured = false
  for _ in 1:MAXBLOCK
    a = decide(policy, pomdp, prng)
    sp = rand(rng, transition(pomdp, s, a))
    o = rand(rng, observation(pomdp, s, a, sp))
    total += discount_factor * reward(pomdp, s, a, sp)
    discount_factor *= DISCOUNT
    push!(actions_taken, a === :run ? 'r' : a === :inspect ? 'i' : 'p')
    ruptured = isterminal(pomdp, sp)
    observe!(policy, pomdp, a, o, prng, !ruptured)
    ruptured && break
    s = sp
  end
  return (; total, ruptured, component, actions_taken)
end

function main()
  name = get(ENV, "POLICY", "planner")
  first_seed = parse(Int, get(ENV, "FIRST", "1"))
  last_seed = parse(Int, get(ENV, "LAST", "200"))
  out = get(ENV, "OUT", joinpath(@__DIR__, "output"))
  mkpath(out)
  path = joinpath(out, "episodes_$(name)_$(first_seed)-$(last_seed).csv")
  ispath(path) && error("Output already exists: $path")
  make = policies[name]
  salt = name == "planner-r2" ? UInt64(11400714819323198485) : UInt64(0)
  pomdp = build_pomdp()
  open(path, "w") do io
    println(io, "policy,seed_index,seed,ret,ruptured,n_inspect,n_repair,blocks,C_true,wall_s,actions")
    for i in first_seed:last_seed
      wall = @elapsed r = run_episode(pomdp, make(), SEED+i, salt)
      actions = r.actions_taken
      @printf(io, "%s,%d,%d,%.10g,%d,%d,%d,%d,%.10g,%.3f,%s\n",
              name, i, SEED+i, r.total, r.ruptured, count(==('i'), actions),
              count(==('p'), actions), length(actions), r.component, wall, String(actions))
      flush(io)
    end
  end
  println(path)
end
abspath(PROGRAM_FILE) == (@__FILE__) && main()
