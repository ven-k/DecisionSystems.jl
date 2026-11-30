# Use one fresh process for each model and specialization:
#   bench_specialization.jl <warehouse|tank> <auto|full>
# `full` is the package default (SciMLBase.FullSpecialize); `auto` is SciMLBase.AutoSpecialize.
const MODEL = ARGS[1]
const SPEC = Symbol(ARGS[2])
MODEL in ("warehouse", "tank") || error("Expected warehouse or tank")
SPEC in (:auto, :full) || error("Expected auto or full")
const REPO = normpath(joinpath(@__DIR__, "..", ".."))
t_load0 = time_ns()
using DecisionSystems, OrdinaryDiffEq, POMDPs, POMDPTools, Random, Statistics
import SciMLBase
import ModelingToolkit as MTK
using ModelingToolkit: t_nounits as t, D_nounits as D
if MODEL == "warehouse"
  ENV["SPECIALIZATION"] = string(SPEC)    # read by model.jl when it builds PROTO
  include(joinpath(REPO, "WareHouse", "warehouse_robots", "model.jl"))
end
t_load = (time_ns() - t_load0) / 1e9

if MODEL == "warehouse"
  function build(; pool=nothing)
    pm = PhysicsModel(prob = PROTO, alg = Tsit5(), dt_decision = DT, state_to_u0 = state_to_u0,
      state_from_integrator = state_from_integrator, apply_action! = apply_action!,
      observe_fn = observe_fn, reward_fn = reward_fn, terminal_fn = terminal_fn,
      integrator_kwargs = (callback = COLLISION_CB,))
    DecisionPOMDP(model = pm, actions = ACTIONS, discount = DISCOUNT, initialstate = INITIAL_STATE, pool = pool)
  end
  const ACTS = ACTIONS
  const NCALLS = 3000
else
  # One-state tank with the outflow coefficient as a hidden parameter, built by the package's
  # System constructor; `auto` passes SciMLBase.AutoSpecialize, `full` keeps the default.
  MTK.@variables hh(t)=5.0
  MTK.@parameters inflow_h=1.0 k_h=0.5
  const HP = MTK.mtkcompile(MTK.System([D(hh) ~ inflow_h - k_h * sqrt(max(hh, 0))], t; name=:hp))
  const SPEC_KW = SPEC === :auto ? (; specialization = SciMLBase.AutoSpecialize) : (;)
  build(; pool=nothing) = DecisionMDP(HP; inputs = [HP.inflow_h], hidden = [HP.k_h],
    dt_decision = 1.0, alg = Tsit5(), reward_fn = (s, a, sp) -> 0.0, actions = [0.0, 1.0, 2.0],
    discount = 0.95, op = [HP.hh => 5.0], build_initializeprob = false, pool = pool,
    initialstate = ImplicitDistribution(rng -> (hh = 1.0 + 9.0 * rand(rng), k_h = 0.2 + 0.6 * rand(rng))),
    SPEC_KW...)
  const ACTS = [0.0, 1.0, 2.0]
  const NCALLS = 5000
end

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
m_plain = build()
s0 = rand(Xoshiro(7), POMDPs.initialstate(m_plain))
rand(Xoshiro(0), POMDPs.transition(m_plain, s0, ACTS[1]))
t_first = (time_ns() - t0) / 1e9
t0 = time_ns()
m_pool = build(; pool = 1)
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
println(join([MODEL, SPEC === :full ? "full (package default)" : "auto", string(pkgversion(SciMLBase)), nameof(typeof(m_plain.model.prob.f).parameters[2]),
  round(t_load, digits=1), round(t_first, digits=2), round(t_first_pool, digits=2),
  round(ru.tmin / 1000, digits=2), round(rp.tmin / 1000, digits=2), round(ru.tmin / rp.tmin, digits=1),
  ru.allocs, rp.allocs, string(fp[1], base=16), fp[2]], " | "))
