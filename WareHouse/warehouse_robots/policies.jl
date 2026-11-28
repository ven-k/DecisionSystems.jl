abstract type Policy end
mutable struct SlowZoneStop <: Policy
  R::Float64                          # slow-zone radius around a crossing [m]
  theta::Float64                      # reactive stop when a visible mover is within θ [m]
  se_hat::Float64
  sm_last::Vector{Float64}            # last reading per lane (NO_OBS if never/stale)
  age::Vector{Int}                    # blocks since that reading, per lane
end
SlowZoneStop(R, theta) =
  SlowZoneStop(R, theta, 0.0, fill(NO_OBS, K_MOVERS), zeros(Int, K_MOVERS))
function reset!(p::SlowZoneStop, pomdp, rng)
  p.se_hat = 0.0; fill!(p.sm_last, NO_OBS); fill!(p.age, 0)
end

function decide(p::SlowZoneStop, pomdp, rng)
  for k in 1:K_MOVERS
    cross_k = SE_CROSS + lane_y(k)
    p.se_hat >= cross_k - 0.6 && continue            # already through this lane
    threat = p.sm_last[k] != NO_OBS && p.age[k] <= 2 &&
             (SM_CROSS - p.theta < p.sm_last[k] < SM_CROSS + 0.6)
    threat && return :stop
  end
  for k in 1:K_MOVERS
    cross_k = SE_CROSS + lane_y(k)
    (cross_k - p.R < p.se_hat < cross_k + 0.5) && return :slow
  end
  return :fast
end

function observe!(p::SlowZoneStop, pomdp, a, o, rng)
  p.se_hat = o.se
  for k in 1:K_MOVERS
    if o.sm[k] != NO_OBS
      p.sm_last[k] = o.sm[k]; p.age[k] = 0
    else
      p.age[k] += 1
    end
  end
end

mutable struct BeliefPlanner <: Policy
  n_particles::Int
  depth::Int
  n_obs::Int
  n_leaf::Int
  roll_h::Int
  belief::Belief
  filter_log::Vector{Any}
end
BeliefPlanner() = BeliefPlanner(60, 2, 6, 24, 20, Belief(Particle[], Float64[]), Any[])
function reset!(p::BeliefPlanner, pomdp, rng)
  p.belief = init_belief(pomdp, p.n_particles, rng)
  empty!(p.filter_log)
end
observe!(p::Policy,pomdp,a,o,rng,continuing::Bool) = continuing ? observe!(p,pomdp,a,o,rng) : nothing

function observe!(p::BeliefPlanner, pomdp, a, o, rng, continuing::Bool)
  continuing || return nothing
  st = update!(p.belief, pomdp, a, o, rng; continuing=continuing)
  push!(p.filter_log, (mp_mean = mean_mp(p.belief), mp_sd = sd_mp(p.belief), st...))
  return nothing
end
function sample_particle(b::Belief, rng)
  u = rand(rng); c = 0.0
  @inbounds for i in eachindex(b.particles)
    c += b.weights[i]
    b.weights[i] > 0 && c > u && return b.particles[i]
  end
  return b.particles[end]
end

function rollout_action(s)
  for k in 1:K_MOVERS
    cross_k = SE_CROSS + lane_y(k)
    s.se < cross_k - 0.6 && (SM_CROSS - 2.5 < s.sm[k] < SM_CROSS + 0.6) && return :stop
  end
  for k in 1:K_MOVERS
    abs(s.se - (SE_CROSS + lane_y(k))) < 3.0 && return :slow
  end
  return :fast
end

function rollout_value(p::BeliefPlanner, pomdp, s, rng)
  total = 0.0; disc = 1.0
  for _ in 1:p.roll_h
    a = rollout_action(s)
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
  keep_p = Particle[]; keep_w = Float64[]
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
  rbar, pterm, surv = propagate(b, pomdp, a, rng)
  (pterm >= 1.0 || isempty(surv.particles)) && return rbar
  if depth - 1 <= 0
    v = belief_value(p, pomdp, surv, depth - 1, rng)
  else
    v = 0.0
    for _ in 1:p.n_obs
      truth = sample_particle(surv, rng)
      o = rand(rng, observe_fn(truth))
      w2 = [w * pdf(observe_fn(sp), o) for (sp, w) in zip(surv.particles, surv.weights)]
      tot = sum(w2)
      b2 = (tot > 0 && isfinite(tot)) ? Belief(copy(surv.particles), w2 ./ tot) : surv
      v += belief_value(p, pomdp, b2, depth - 1, rng)
    end
    v /= p.n_obs
  end
  return rbar + DISCOUNT * (1 - pterm) * v
end

function decide(p::BeliefPlanner, pomdp, rng)
  b = p.belief
  best_a = :slow; best_q = -Inf
  for a in actions(pomdp)
    q = q_value(p, pomdp, b, a, p.depth, rng)
    q > best_q && (best_q = q; best_a = a)
  end
  return best_a
end
