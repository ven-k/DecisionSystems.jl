# POMCPOW (Sunberg & Kochenderfer, ICAPS 2018) under the paired harness —
# THEME-PLAN T1.4, "your solver, our physics". Same Dyad physics, same seeded
# episodes, same particle filter (filter.jl, policy RNG stream) as BeliefPlanner;
# only the search differs. The filter's belief is handed to the stock solver
# as-is: the one method defined here is `rand(rng, ::Belief)` (root sampling),
# since the demo's Belief is its own type, not a ParticleFilters belief.
#
# POMCPOW is not in the demo env (its Pkg resolve fails against the pinned
# Manifest — paper/interop/RESULTS.md "Environment"); run with `env-pomcpow/`,
# a copy of `env/` with POMCPOW 0.3.11 grafted into Project and Manifest (do
# not `Pkg.instantiate`/`resolve` it):
#
#   MODE=paired POLICY=pomcpow FIRST=1 LAST=200 OUT=<dir> \
#     julia +1.12 --project=WareHouse/warehouse_robots/env-pomcpow WareHouse/warehouse_robots/pomcpow.jl
#
#   POLICY=pomcpow    — the interop-matrix configuration (1000 queries,
#                       max_depth 10, MaxUCB(10), random rollouts)
#   POLICY=pomcpow-h  — same budget, BeliefPlanner's rollout policy and
#                       horizon (max_depth 22 = depth 2 + 20-block rollouts)

include(joinpath(@__DIR__, "run.jl"))
using POMCPOW, BasicPOMCP
import POMDPs

Base.rand(rng::AbstractRNG, b::Belief) = sample_particle(b, rng)

# Every root sample terminal (all filter particles predict collision or goal
# while the true episode is still running): the stock solver has no tree to
# choose from and throws `AllSamplesTerminal`. Fall back to :slow and print one
# line per use — it lands in the chunk log just before the episode's own line,
# so fallbacks can be counted (`grep -c "pomcpow fallback"`). Any other
# exception is rethrown. Episodes that never throw are unaffected.
const N_FALLBACK = Ref(0)
function terminal_belief_fallback(b, ex)
  ex isa BasicPOMCP.AllSamplesTerminal || rethrow(ex)
  N_FALLBACK[] += 1
  println("pomcpow fallback #", N_FALLBACK[], ": all belief samples terminal -> :slow")
  flush(stdout)
  return :slow
end

function pomcpow_solver(config, rng)
  common = (tree_queries = 1000, criterion = MaxUCB(10.0), enable_action_pw = false,
            k_observation = 4.0, alpha_observation = 0.25, rng = rng,
            default_action = terminal_belief_fallback)
  config === :stock && return POMCPOWSolver(; max_depth = 10, common...)
  return POMCPOWSolver(; max_depth = 22, estimate_value = FORollout(FunctionPolicy(rollout_action)),
                       common...)
end

mutable struct POMCPOWPolicy <: Policy
  config::Symbol
  n_particles::Int
  planner::Any
  belief::Belief
  filter_log::Vector{Any}
end
POMCPOWPolicy(config; n_particles = 60) =
  POMCPOWPolicy(config, n_particles, nothing, Belief(Particle[], Float64[]), Any[])

function reset!(p::POMCPOWPolicy, pomdp, rng)
  p.belief = init_belief(pomdp, p.n_particles, rng)
  p.planner = POMDPs.solve(pomcpow_solver(p.config, rng), pomdp)
  empty!(p.filter_log)
  return nothing
end

decide(p::POMCPOWPolicy, pomdp, rng) = POMDPs.action(p.planner, p.belief)

function observe!(p::POMCPOWPolicy, pomdp, a, o, rng, continuing::Bool)
  continuing || return nothing
  st = update!(p.belief, pomdp, a, o, rng; continuing=continuing)
  push!(p.filter_log, (mp_mean = mean_mp(p.belief), mp_sd = sd_mp(p.belief), st...))
  return nothing
end

POLICY_MAKERS["pomcpow"]   = () -> POMCPOWPolicy(:stock)
POLICY_MAKERS["pomcpow-h"] = () -> POMCPOWPolicy(:heuristic)

abspath(PROGRAM_FILE) == (@__FILE__) && paired_main()
