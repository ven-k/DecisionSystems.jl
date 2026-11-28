# Use one fresh process for each warehouse specialization.
const MODEL = "warehouse"
const SPEC = Symbol(only(ARGS))
SPEC in (:default, :fullspec) || error("Expected default or fullspec")
const REPO = normpath(joinpath(@__DIR__, "..", ".."))
t_load0 = time_ns()
using DecisionSystems, OrdinaryDiffEq, POMDPs, POMDPTools, Random, Statistics
import SciMLBase
include(joinpath(REPO, "WareHouse", "warehouse_robots", "model.jl"))
t_load = (time_ns() - t_load0) / 1e9

const WH_OP = vcat([EGO.s => 0.0, EGO.v => 0.0, EGO.xi => 0.0, EGO.m_payload => 0.0],
  [m.s => 0.0 for m in MOVERS], [m.v => 0.9 for m in MOVERS],
  [m.xi => 0.0 for m in MOVERS], [m.v_cmd => 0.9 for m in MOVERS])
function build(spec; pool=nothing)
  prob = spec === :default ? PROTO :
    ODEProblem{true, SciMLBase.FullSpecialize}(SYS, WH_OP, (0.0, DT); build_initializeprob = false)
  pm = PhysicsModel(prob = prob, alg = Tsit5(), dt_decision = DT, state_to_u0 = state_to_u0,
    state_from_integrator = state_from_integrator, apply_action! = apply_action!,
    observe_fn = observe_fn, reward_fn = reward_fn, terminal_fn = terminal_fn,
    integrator_kwargs = (callback = COLLISION_CB,))
  DecisionPOMDP(model = pm, actions = ACTIONS, discount = DISCOUNT, initialstate = INITIAL_STATE, pool = pool)
end
const ACTS = ACTIONS
const NCALLS = 3000

const RNG = Xoshiro(1)
function bench_transition(m, s, a; n, batches=9)
  for _ in 1:50; rand(RNG, POMDPs.transition(m, s, a)); end
  per_call = Float64[]
  for _ in 1:batches
    t0 = time_ns()
    for _ in 1:n; rand(RNG, POMDPs.transition(m, s, a)); end
    push!(per_call, (time_ns() - t0) / n)
  end
  GC.gc()
  (; tmin = minimum(per_call), allocs = @allocated(rand(RNG, POMDPs.transition(m, s, a))))
end

t0 = time_ns()
m_plain = build(SPEC)
s0 = rand(Xoshiro(7), POMDPs.initialstate(m_plain))
rand(Xoshiro(0), POMDPs.transition(m_plain, s0, ACTS[1]))
t_first = (time_ns() - t0) / 1e9
t0 = time_ns()
m_pool = build(SPEC; pool = 1)
rand(Xoshiro(0), POMDPs.transition(m_pool, s0, ACTS[1]))
t_first_pool = (time_ns() - t0) / 1e9

fp = let rng = Xoshiro(42), out = Any[], mism = 0
  for _ in 1:50
    s = rand(rng, POMDPs.initialstate(m_plain))
    for _ in 1:3
      a = rand(rng, ACTS)
      sp = rand(Xoshiro(0), POMDPs.transition(m_plain, s, a))
      sp == rand(Xoshiro(0), POMDPs.transition(m_pool, s, a)) || (mism += 1)
      push!(out, sp); s = sp
    end
  end
  (hash(out), mism)
end

ru = bench_transition(m_plain, s0, ACTS[1]; n = NCALLS)
rp = bench_transition(m_pool, s0, ACTS[1]; n = NCALLS)
println(join([MODEL, SPEC, string(pkgversion(SciMLBase)), nameof(typeof(m_plain.model.prob.f).parameters[2]),
  round(t_load, digits=1), round(t_first, digits=2), round(t_first_pool, digits=2),
  round(ru.tmin / 1000, digits=2), round(rp.tmin / 1000, digits=2), round(ru.tmin / rp.tmin, digits=1),
  ru.allocs, rp.allocs, string(fp[1], base=16), fp[2]], " | "))
