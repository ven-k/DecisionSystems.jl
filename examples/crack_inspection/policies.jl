# Non-oracle policies share a sensor interface: noisy readings on :inspect
# and observed survival on every continuing block. Oracle inputs are explicit below.
#
#   RunToFailure      — never inspect, never repair (simple baseline)
#   PeriodicThreshold — inspect every k-th block, repair when the last reading
#                       crosses θ. The realistic incumbent: a fixed schedule
#                       acting on the point estimate (certainty-equivalent).
#   AlwaysInspect     — inspect every block, repair on θ; pays for frequent
#                       measurements (not an optimal-performance bound)
#   BeliefPlanner     — particle filter + sparse-sampling forward search over
#                       action/observation branches; values information and
#                       tail risk explicitly.

abstract type Policy end

# --- Baselines ---------------------------------------------------------------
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

# --- Belief-space planner ----------------------------------------------------
# Sparse lookahead over the belief MDP, exploiting the problem's structure:
#   * transitions are deterministic per particle, so the expected immediate
#     reward and the rupture probability are computed EXACTLY over the whole
#     weighted particle set (a sampled estimate hides tail risk: 3 samples miss
#     a 10% rupture 73% of the time — that estimator loses the benchmark);
#   * :run and :repair emit a constant observation, so only :inspect branches
#     on observations.
#
# Planner-input views (paper/THEME-PLAN T1.1/T2.1, mirroring the warehouse
# BeliefPlanner): same filter (always on the full particle set), same search,
# same budget; only the root belief handed to the search differs.
#   :full          — the filter's belief (the planner as published)
#   :ce_mean       — certainty equivalence: one particle at the weighted mean of (a, C)
#   :ce_map        — CE on the MAP particle (KDE mode over standardized (a, log C); T1.1 robustness)
#   :prior_c       — every particle's C replaced by the prior mean E[C] (root substitution)
#   :oracle_c      — every particle's C replaced by the component's true C (a kept)
#   :oracle_state  — one particle at the true (a, C): perfect state information
#   :ce_quantile   — CE with a safety margin: the one particle at the weighted
#                    q-quantile of crack length a (paper/t1t2/ce-margin-v1)
#
# Open-loop feedback (OLF, `branch_obs = false`, OPEN-WORK K1/W3): the search
# expects no observation within the lookahead, so its action set excludes
# :inspect (see `planner_actions`). The filter still updates on every real
# observation, and leaf rollouts are unchanged (each particle's true state).
const PLANNER_VIEWS = (:full, :ce_mean, :ce_map, :prior_c, :oracle_c, :oracle_state, :ce_quantile)
const C_PRIOR_MEAN = C0 * exp(C_SCATTER^2 / 2)   # mean of the lognormal prior on C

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
  view::Symbol
  branch_obs::Bool   # false: open-loop feedback (no observation branching in the search)
  c_true::Float64                                   # set by inform! (:oracle_c only)
  s_true::@NamedTuple{a::Float64, C::Float64}       # set by see_state! (:oracle_state only)
  q::Float64                                        # safety-margin quantile (:ce_quantile only)
end
function BeliefPlanner(; n_particles=50, depth=2, n_obs=4, n_leaf=8, roll_h=20, roll_theta=0.015,
                       view=:full, branch_obs=true, q=NaN)
  view in PLANNER_VIEWS || throw(ArgumentError("view must be one of $PLANNER_VIEWS, got $view"))
  view === :ce_quantile && !(0 < q <= 1) && throw(ArgumentError(":ce_quantile needs 0 < q <= 1, got $q"))
  BeliefPlanner(0, 0, 0.0, n_particles, depth, n_obs, n_leaf, roll_h, roll_theta,
                Belief([(a = A0, C = C0)], [1.0]), view, branch_obs, NaN, (a = NaN, C = NaN), q)
end

reset!(p::BeliefPlanner, pomdp, rng) =
  (p.belief = init_belief(pomdp, p.n_particles, rng); p.c_true = NaN; p.s_true = (a = NaN, C = NaN); nothing)
observe!(p::Policy, pomdp, a, o, rng, continuing::Bool) =
  continuing ? observe!(p, pomdp, a, o, rng) : nothing
observe!(p::BeliefPlanner, pomdp, a, o, rng, continuing::Bool) =
  update!(p.belief, pomdp, a, o, rng; continuing=continuing)

# Truth hooks for the oracle views. Neither draws randomness, so every view
# consumes the policy RNG stream exactly as its search dictates.
inform!(::Policy, s0) = nothing                     # once, with the initial true state
see_state!(::Policy, s) = nothing                   # every block, before decide
inform!(p::BeliefPlanner, s0) = (p.view === :oracle_c && (p.c_true = s0.C); nothing)
see_state!(p::BeliefPlanner, s) = (p.view === :oracle_state && (p.s_true = (a = s.a, C = s.C)); nothing)

with_C(b::Belief, C) = Belief([(a = q.a, C = C) for q in b.particles], copy(b.weights))

# MAP particle, ported from `collapse_map` in WareHouse/warehouse_robots/filter.jl:
# the particle at the mode of the weighted Gaussian KDE over the hidden
# coordinates (here a and log C), each standardized by its weighted sd, Scott
# bandwidth n^(-1/(d+4)). A KDE rather than argmax(w) because right after
# systematic resampling the weights are uniform and the posterior mass is
# carried by particle duplicates. Unlike the mean, the result is always an
# actual particle, so it cannot sit between two modes. Draws no randomness.
function collapse_map(b::Belief)
  ps = b.particles; w = b.weights; n = length(ps)
  feats(p) = (p.a, log(p.C))
  X = map(feats, ps)
  d = length(X[1])
  mu = ntuple(j -> sum(w[i] * X[i][j] for i in 1:n), d)
  sd = ntuple(j -> sqrt(max(sum(w[i] * (X[i][j] - mu[j])^2 for i in 1:n), 0.0)), d)
  h = n^(-1 / (d + 4))
  best = 1; best_dens = -Inf
  @inbounds for i in 1:n
    dens = 0.0
    for j in 1:n
      q = 0.0
      for k in 1:d
        sd[k] > 1e-12 && (q += ((X[i][k] - X[j][k]) / (h * sd[k]))^2)
      end
      dens += w[j] * exp(-0.5 * q)
    end
    dens > best_dens && (best_dens = dens; best = i)
  end
  return Belief([ps[best]], [1.0])
end

# Safety-margin point: the particle at the weighted q-quantile of crack length,
# i.e. the first particle, in increasing (a, C), at which the cumulative weight
# reaches q. C breaks ties: right after a repair every particle has a = A0, and
# the margin must then come from the growth rate. An actual particle, so its
# (a, C) pair is consistent. q = 1 is the longest surviving crack. Draws no
# randomness.
function quantile_particle(b::Belief, q)
  order = sortperm(b.particles; by = p -> (p.a, p.C))
  c = 0.0
  for i in order
    c += b.weights[i]
    c >= q - 1e-12 && return Belief([b.particles[i]], [1.0])
  end
  return Belief([b.particles[order[end]]], [1.0])
end

function planner_belief(p::BeliefPlanner)
  v = p.view
  v === :full     && return p.belief
  v === :ce_mean  && return Belief([(a = mean_a(p.belief), C = mean_C(p.belief))], [1.0])
  v === :ce_map   && return collapse_map(p.belief)
  v === :ce_quantile && return quantile_particle(p.belief, p.q)
  v === :prior_c  && return with_C(p.belief, C_PRIOR_MEAN)
  if v === :oracle_c
    isnan(p.c_true) && error("oracle_c view was not informed of the true C")
    return with_C(p.belief, p.c_true)
  end
  isnan(p.s_true.a) && error("oracle_state view was not shown the true state")
  return Belief([p.s_true], [1.0])
end

function sample_particle(b::Belief, rng)
  u = rand(rng); c = 0.0
  @inbounds for i in eachindex(b.particles)
    c += b.weights[i]
    c >= u && return b.particles[i]
  end
  return b.particles[end]
end

# Fixed rollout policy: repair once the crack passes a threshold, else run.
# Deterministic per particle (no process noise), so one pass per particle.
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

# Propagate EVERY particle through `a` once (single ensemble solve): exact
# expected reward, exact rupture mass, and the surviving (renormalized)
# posterior-predictive belief.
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

# Actions the search considers. OLF drops :inspect: with no observation expected,
# :inspect has :run's transition minus C_INSPECT (model.jl reward_fn), so it can
# never beat :run; left in, leaf-sample noise picked it (≈3.4 per episode in a
# 94-episode trial) and leaked real readings into OLF's filter.
planner_actions(p::BeliefPlanner, pomdp) =
  p.branch_obs ? actions(pomdp) : filter(!=(:inspect), actions(pomdp))

function belief_value(p::BeliefPlanner, pomdp, b::Belief, depth, rng)
  isempty(b.particles) && return 0.0
  depth <= 0 && return leaf_value(p, pomdp, b, rng)
  return maximum(q_value(p, pomdp, b, a, depth, rng) for a in planner_actions(p, pomdp))
end

function q_value(p::BeliefPlanner, pomdp, b::Belief, a, depth, rng)
  p.transition_evaluations += length(b.particles)
  rbar, pterm, surv = propagate(b, pomdp, a, rng)
  (pterm >= 1.0 || isempty(surv.particles)) && return rbar
  if a === :inspect
    # Branch on inspection outcomes: sample readings from the belief's own
    # posterior predictive, reweight the survivors by each reading's likelihood.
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
    # :run / :repair observe the NO_OBS sentinel — belief passes through.
    v = belief_value(p, pomdp, surv, depth - 1, rng)
  end
  return rbar + DISCOUNT * (1 - pterm) * v
end

function decide(p::BeliefPlanner, pomdp, rng)
  started = time_ns()
  p.rollout_starts = 0; p.transition_evaluations = 0
  b = planner_belief(p)
  best_a = :run; best_q = -Inf
  for a in planner_actions(p, pomdp)
    q = q_value(p, pomdp, b, a, p.depth, rng)
    q > best_q && (best_q = q; best_a = a)
  end
  p.decision_s = (time_ns() - started) / 1e9
  return best_a
end

# Receives only C at initialization. The current crack length is reconstructed
# from known A0 and the action history; there is deliberately no see_state! hook.
mutable struct KnownC <: Policy
  planner::BeliefPlanner
end
KnownC() = KnownC(BeliefPlanner())
reset!(p::KnownC, pomdp, rng) = nothing
inform!(p::KnownC, s0) = (p.planner.belief = Belief([(a=A0, C=s0.C)], [1.0]); nothing)
decide(p::KnownC, pomdp, rng) = decide(p.planner, pomdp, rng)
function observe!(p::KnownC, pomdp, a, o, rng, continuing::Bool)
  continuing || return nothing
  s = only(p.planner.belief.particles)
  sp = rand(rng, transition(pomdp, s, a))
  isterminal(pomdp, sp) && throw(FilterSupportFailure(0, 1.0))
  p.planner.belief = Belief([sp], [1.0])
  return nothing
end
planner_of(p::BeliefPlanner) = p
planner_of(p::KnownC) = p.planner
planner_of(::Policy) = nothing
