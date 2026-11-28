using POMCPOW, BasicPOMCP
Base.rand(rng::AbstractRNG, b::Belief) = sample_particle(b, rng)
const N_FALLBACK = Ref(0)
function terminal_belief_fallback(b, ex)
  ex isa BasicPOMCP.AllSamplesTerminal || rethrow(ex)
  N_FALLBACK[] += 1
  println("pomcpow fallback #", N_FALLBACK[], ": all belief samples terminal -> :slow")
  flush(stdout)
  return :slow
end

function companion_solver(rng)
  common = (tree_queries = 1000, criterion = MaxUCB(10.0), enable_action_pw = false,
            k_observation = 4.0, alpha_observation = 0.25, rng = rng,
            default_action = terminal_belief_fallback)
  return POMCPOWSolver(; max_depth = 10, common...)
end
mutable struct POMCPOWPolicy <: Policy
  n_particles::Int
  planner::Any
  belief::Belief
  filter_log::Vector{Any}
end
POMCPOWPolicy(; n_particles = 60) =
  POMCPOWPolicy(n_particles, nothing, Belief(Particle[], Float64[]), Any[])

function reset!(p::POMCPOWPolicy, pomdp, rng)
  p.belief = init_belief(pomdp, p.n_particles, rng)
  p.planner = POMDPs.solve(companion_solver(rng), pomdp)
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
