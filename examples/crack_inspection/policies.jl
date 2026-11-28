abstract type Policy end

mutable struct RunToFailure <: Policy end
reset!(::RunToFailure, pomdp, rng) = nothing
decide(::RunToFailure, pomdp, rng) = :run
observe!(::RunToFailure, pomdp, a, o, rng) = nothing

mutable struct PeriodicThreshold <: Policy
  k::Int
  theta::Float64
  since::Int
  last::Float64
end
PeriodicThreshold(k, theta) = PeriodicThreshold(k, theta, 0, A0)
reset!(p::PeriodicThreshold, pomdp, rng) = (p.since = 0; p.last = A0)
function decide(p::PeriodicThreshold, pomdp, rng)
  p.last >= p.theta && return :repair
  p.since >= p.k && return :inspect
  return :run
end
function observe!(p::PeriodicThreshold, pomdp, a, o, rng)
  if a === :repair;      p.last = A0; p.since = 0
  elseif a === :inspect; p.last = o;  p.since = 0
  else                   p.since += 1
  end
end

mutable struct AlwaysInspect <: Policy
  theta::Float64
  last::Float64
end
AlwaysInspect(theta) = AlwaysInspect(theta, A0)
reset!(p::AlwaysInspect, pomdp, rng) = (p.last = A0)
decide(p::AlwaysInspect, pomdp, rng) = p.last >= p.theta ? :repair : :inspect
observe!(p::AlwaysInspect, pomdp, a, o, rng) =
  (p.last = a === :repair ? A0 : o)
mutable struct BeliefPlanner <: Policy
  rollout_starts::Int
  transition_evaluations::Int
  decision_s::Float64
  n_particles::Int
  depth::Int
  n_obs::Int         # observation branches for :inspect nodes
  n_leaf::Int        # particles sampled for leaf rollouts
  roll_h::Int
  roll_theta::Float64
  belief::Belief
end
function BeliefPlanner(; n_particles=50, depth=2, n_obs=4, n_leaf=8, roll_h=20, roll_theta=0.015)
  BeliefPlanner(0, 0, 0.0, n_particles, depth, n_obs, n_leaf, roll_h, roll_theta,
                Belief([(a = A0, C = C0)], [1.0]))
end
reset!(p::BeliefPlanner, pomdp, rng) = (p.belief = init_belief(pomdp, p.n_particles, rng))
observe!(p::Policy, pomdp, a, o, rng, continuing::Bool) =
  continuing ? observe!(p, pomdp, a, o, rng) : nothing
observe!(p::BeliefPlanner, pomdp, a, o, rng, continuing::Bool) =
  update!(p.belief, pomdp, a, o, rng; continuing=continuing)
function sample_particle(b::Belief, rng)
  u = rand(rng); c = 0.0
  @inbounds for i in eachindex(b.particles)
    c += b.weights[i]
    c >= u && return b.particles[i]
  end
  return b.particles[end]
end

function rollout_value(p::BeliefPlanner, pomdp, s, rng)
  p.rollout_starts += 1
  total = 0.0; disc = 1.0
  for _ in 1:p.roll_h
    a = s.a >= p.roll_theta ? :repair : :run
    p.transition_evaluations += 1
    sp = rand(rng, transition(pomdp, s, a))
    total += disc * reward(pomdp, s, a, sp); disc *= DISCOUNT
    isterminal(pomdp, sp) && break
    s = sp
  end
  return total
end

leaf_value(p::BeliefPlanner, pomdp, b::Belief, rng) =
  sum(rollout_value(p, pomdp, sample_particle(b, rng), rng) for _ in 1:p.n_leaf) / p.n_leaf

function propagate(b::Belief, pomdp, a, rng)
  sps = propagate_particles(pomdp, b.particles, a)
  rbar = 0.0; pterm = 0.0
  keep_p = eltype(b.particles)[]; keep_w = Float64[]
  @inbounds for i in eachindex(sps)
    sp = sps[i]
    w = b.weights[i]
    rbar += w * reward(pomdp, b.particles[i], a, sp)
    if isterminal(pomdp, sp)
      pterm += w
    elseif w > 0
      push!(keep_p, sp); push!(keep_w, w)
    end
  end
  surv = Belief(keep_p, isempty(keep_w) ? keep_w : keep_w ./ sum(keep_w))
  return rbar, pterm, surv
end
function belief_value(p::BeliefPlanner, pomdp, b::Belief, depth, rng)
  isempty(b.particles) && return 0.0
  depth <= 0 && return leaf_value(p, pomdp, b, rng)
  return maximum(q_value(p, pomdp, b, a, depth, rng) for a in actions(pomdp))
end

function q_value(p::BeliefPlanner, pomdp, b::Belief, a, depth, rng)
  p.transition_evaluations += length(b.particles)
  rbar, pterm, surv = propagate(b, pomdp, a, rng)
  (pterm >= 1.0 || isempty(surv.particles)) && return rbar
  if a === :inspect
    v = 0.0
    for _ in 1:p.n_obs
      atrue = sample_particle(surv, rng).a
      o = rand(rng, NoisyReading(atrue, obs_sigma(atrue)))
      w2 = [w * pdf(NoisyReading(sp.a, obs_sigma(sp.a)), o) for (sp, w) in zip(surv.particles, surv.weights)]
      tot = sum(w2)
      b2 = tot > 0 ? Belief(copy(surv.particles), w2 ./ tot) : surv
      v += belief_value(p, pomdp, b2, depth - 1, rng)
    end
    v /= p.n_obs
  else
    v = belief_value(p, pomdp, surv, depth - 1, rng)
  end
  return rbar + DISCOUNT * (1 - pterm) * v
end

function decide(p::BeliefPlanner, pomdp, rng)
  started = time_ns()
  p.rollout_starts = 0; p.transition_evaluations = 0
  b = p.belief
  best_a = :run; best_q = -Inf
  for a in actions(pomdp)
    q = q_value(p, pomdp, b, a, p.depth, rng)
    q > best_q && (best_q = q; best_a = a)
  end
  p.decision_s = (time_ns() - started) / 1e9
  return best_a
end
