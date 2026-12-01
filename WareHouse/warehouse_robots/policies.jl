# Non-oracle policies share odometry and visible-mover lidar readings.
# Diagnostic root substitutions below receive their explicitly named truth
# inputs; these do not condition the filter posterior on that information.
#
#   RunFast      — always :fast (simple throughput-focused baseline)
#   SlowZoneStop — the realistic incumbent: blanket slow zone of radius R
#                  around the crossing, plus a reactive stop when a VISIBLE
#                  mover is within θ of the crossing. (θ = 0 disables the
#                  reactive rule → pure slow-zone.) Grid-tuned in run.jl.
#   BeliefPlanner — particle filter + sparse belief-space lookahead; prices
#                  the occluded mover and the payload-dependent braking
#                  distance explicitly.
#
# BeliefPlanner `view`s — the SAME filter and the SAME lookahead; only the
# belief the planner is handed at the root differs (planner_belief):
#   :full           — the weighted particle set (the planner above).
#   :ce_mean        — certainty equivalence: collapsed to its weighted mean,
#                     an ensemble of one (THEME-PLAN T1.1, primary CE baseline).
#   :ce_map         — CE on the MAP particle (KDE mode; T1.1 robustness check).
#   :payload_prior  — every particle's payload replaced by the prior mean
#                     (root substitution; original state marginal and weights retained).
#   :payload_oracle — root payload replaced by truth; not a conditional information oracle.
# The payload ablation acts on the planner's input, not inside the filter: a
# filter whose particles all carry the wrong payload dead-reckons the ego's
# own position/speed off its odometry (12 seeds under the incumbent's actions:
# up to 0.68 m / 0.59 m/s error, vs ≤ 0.05 m / 0.04 m/s for the full filter,
# odometry noise 0.05 m / 0.02 m/s), which would charge the ablation for a
# broken ego estimate rather than for the missing payload knowledge.

abstract type Policy end

# Hook called once per episode with the true initial state, after it is drawn
# and before the first decision. Payload-informed policies use only s0.mp.
inform!(::Policy, s0) = nothing
fixed_payload(::Policy) = nothing

# --- Baselines ----------------------------------------------------------------
mutable struct RunFast <: Policy end
reset!(::RunFast, pomdp, rng) = nothing
decide(::RunFast, pomdp, rng) = :fast
observe!(::RunFast, pomdp, a, o, rng) = nothing

# Per-lane last-reading memory: with K lanes the incumbent slows inside R of any
# lane it has not yet cleared, and stops for any visible mover about to occupy a
# lane still ahead of it.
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

# --- Belief-space planner -------------------------------------------------------
# Sparse lookahead over the belief MDP (transplanted from crack_inspection):
#   * per-particle transitions are deterministic, so expected reward and the
#     collision/goal termination mass are computed EXACTLY over the whole
#     weighted particle set (sampled tail-risk estimates lose — crack demo
#     finding 4);
#   * every action's observation is informative here (odometry always,
#     lidar when visible), so all actions branch on observations — except at
#     the last level, where E_o[V(reweighted belief)] = V(belief) and the
#     branching is skipped exactly.
const PLANNER_VIEWS = (:full, :ce_mean, :ce_map, :payload_prior, :payload_oracle, :payload_recentred,
                       :payload_narrow, :mover_mean)
# :mover_mean — every particle's mover fields (sm, vm, xm, vc) at their weighted
# means; ego and payload untouched (value of the mover belief's spread).
# `branch_obs = false` (any view) — open-loop feedback: the search plans over the
# same belief but expects no observation within the lookahead (q_value). Leaf
# rollouts still act on each particle's true state, so planner − OLF measures
# probing within the lookahead only.
# :payload_narrow — recentred spread shrunk 30× (filter sd ~3 kg -> ~0.1 kg, about
# 1 mm of braking distance): physically a point, statistically still a spread.
const NARROW_SCALE = 1 / 30
const MP_PRIOR_MEAN = 45.0          # mean of the U(0, 90) kg payload prior (model.jl)

mutable struct BeliefPlanner <: Policy
  n_particles::Int
  depth::Int
  n_obs::Int
  n_leaf::Int
  roll_h::Int
  belief::Belief
  view::Symbol
  branch_obs::Bool                  # false: open-loop feedback (no observation branching)
  mp_true::Float64                  # revealed mass for payload-informed arms
  filter_log::Vector{Any}           # one entry per filter step (posterior-σ export)
  leaf::Symbol                      # :state (default) or :sensor (sensor-limited leaves)
  known_payload::Bool               # condition the filter on the revealed payload
end
# n_obs=6 / n_leaf=24 rather than 3/6: with the filter's observation-driven
# rejuvenation in place, the extra observation branches are what remove the last
# collisions (40 episodes: 2% -> 0%). Under the diverging filter more search made
# things *worse*, which is why these were originally set low — see STATUS.md.
function BeliefPlanner(; n_particles=60, depth=2, n_obs=6, n_leaf=24, roll_h=20, view=:full,
                       branch_obs=true, leaf=:state, known_payload=false)
  view in PLANNER_VIEWS || throw(ArgumentError("view must be one of $PLANNER_VIEWS, got $view"))
  leaf in (:state, :sensor) || throw(ArgumentError("leaf must be :state or :sensor, got $leaf"))
  BeliefPlanner(n_particles, depth, n_obs, n_leaf, roll_h, Belief(Particle[], Float64[]),
                view, branch_obs, NaN, Any[], leaf, known_payload)
end

function reset!(p::BeliefPlanner, pomdp, rng)
  p.belief = init_belief(pomdp, p.n_particles, rng)
  p.mp_true = NaN
  empty!(p.filter_log)
  return nothing
end

function inform!(p::BeliefPlanner, s0)
  if p.known_payload
    p.mp_true = s0.mp
    condition_prior_on_payload!(p.belief.particles, s0.mp)
  elseif p.view in (:payload_oracle, :payload_recentred, :payload_narrow)
    p.mp_true = s0.mp
  end
  return nothing
end

fixed_payload(p::BeliefPlanner) = p.known_payload ? p.mp_true : nothing

observe!(p::Policy,pomdp,a,o,rng,continuing::Bool) = continuing ? observe!(p,pomdp,a,o,rng) : nothing

function observe!(p::BeliefPlanner, pomdp, a, o, rng, continuing::Bool)
  continuing || return nothing
  st = update!(p.belief, pomdp, a, o, rng; continuing=continuing, known_mp=fixed_payload(p))
  push!(p.filter_log, (mp_mean = mean_mp(p.belief), mp_sd = sd_mp(p.belief), st...))
  return nothing
end

function planner_belief(p::BeliefPlanner)
  p.known_payload && @assert all(q -> q.mp == p.mp_true, p.belief.particles)
  v = p.view
  v === :full           && return p.belief
  v === :ce_mean        && return collapse_mean(p.belief)
  v === :ce_map         && return collapse_map(p.belief)
  v === :mover_mean     && return collapse_movers(p.belief)
  v === :payload_prior  && return with_payload(p.belief, MP_PRIOR_MEAN)
  isnan(p.mp_true) && error("payload view $v was not informed of the true state")
  v === :payload_recentred && return recentre_payload(p.belief, p.mp_true)
  v === :payload_narrow    && return recentre_payload(p.belief, p.mp_true; scale = NARROW_SCALE)
  return with_payload(p.belief, p.mp_true)
end

function sample_particle(b::Belief, rng)
  u = rand(rng); c = 0.0
  @inbounds for i in eachindex(b.particles)
    c += b.weights[i]
    b.weights[i] > 0 && c > u && return b.particles[i]
  end
  return b.particles[end]
end

# Fixed rollout policy on a fully-known particle state: stop for a mover about
# to occupy the crossing, slow near the crossing, else fast.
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

function leaf_value(p::BeliefPlanner, pomdp, b::Belief, rng)
  p.leaf === :state &&
    return sum(rollout_value(p, pomdp, sample_particle(b, rng), rng) for _ in 1:p.n_leaf) / p.n_leaf
  return sum(rollout_value_sensor(p, pomdp, sample_particle(b, rng), sample_particle(b, rng), rng)
             for _ in 1:p.n_leaf) / p.n_leaf
end

# Sensor-limited leaves (paper/t1t2/probing-v1/PLAN.md, test of rival (c)). The
# default leaves act on each particle's true state, which hands every view the
# occluded mover's position for free. Here the rollout policy acts on what the
# sensor would show: the ego's own state (odometry, always read), and each mover
# only while the rack leaves line of sight. An occluded mover is taken from a
# guess particle drawn independently from the same leaf belief and propagated
# alongside; movers are dynamically independent of the ego (SPEC.md §3), and
# the guess takes the true ego and in-sight mover fields every block, as a
# filter would. Readings are noise-free and always detected: this removes only
# the occluded-mover information. Two transitions per rollout block, not one.
# A guess whose own transition terminates keeps its previous mover fields.
sensed_view(s, g) = let vis = ntuple(k -> visible(s.se, s.sm[k], k), K_MOVERS)
  (se = s.se, ve = s.ve, xe = s.xe, mp = g.mp,
   sm = ntuple(k -> vis[k] ? s.sm[k] : g.sm[k], K_MOVERS),
   vm = ntuple(k -> vis[k] ? s.vm[k] : g.vm[k], K_MOVERS),
   xm = ntuple(k -> vis[k] ? s.xm[k] : g.xm[k], K_MOVERS),
   vc = ntuple(k -> vis[k] ? s.vc[k] : g.vc[k], K_MOVERS))
end

function rollout_value_sensor(p::BeliefPlanner, pomdp, s, g, rng)
  total = 0.0; disc = 1.0
  for _ in 1:p.roll_h
    g = sensed_view(s, g)
    a = rollout_action(g)
    sp = rand(rng, transition(pomdp, s, a))
    total += disc * reward(pomdp, s, a, sp); disc *= DISCOUNT
    isterminal(pomdp, sp) && break
    gp = rand(rng, transition(pomdp, g, a))
    isterminal(pomdp, gp) || (g = gp)
    s = sp
  end
  return total
end

# Propagate EVERY particle through `a` once (one ensemble solve): exact
# expected reward, exact termination mass (collision or goal), and the
# surviving renormalized belief. No roughening inside the planner.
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
  if depth - 1 <= 0 || !p.branch_obs
    # E_o[V(belief|o)] = V(belief) when no decision follows — skip branching.
    # With branch_obs = false (OLF) the remaining depth is searched on the
    # unobserved belief: no anticipated information.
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
  b = planner_belief(p)
  best_a = :slow; best_q = -Inf
  for a in actions(pomdp)
    q = q_value(p, pomdp, b, a, p.depth, rng)
    q > best_q && (best_q = q; best_a = a)
  end
  return best_a
end
