# Bootstrap particle filter over the full floor state.
#
# The ego's own (se, ve, xe) are near-observed (tight odometry noise), so the
# belief's real spread is over the hidden components: payload mp (identified
# through the ego's acceleration response), and the mover's (sm, vm, vc)
# (identified only when line of sight clears the rack). Transitions are
# deterministic per particle; small roughening on the hidden constants
# prevents collapse (same regularized-PF recipe as examples/crack_inspection).

const Particle = @NamedTuple begin
  se::Float64; ve::Float64; xe::Float64; mp::Float64
  sm::NTuple{K_MOVERS,Float64}; vm::NTuple{K_MOVERS,Float64}
  xm::NTuple{K_MOVERS,Float64}; vc::NTuple{K_MOVERS,Float64}
end

mutable struct Belief
  particles::Vector{Particle}
  weights::Vector{Float64}
end

init_belief(pomdp, n::Int, rng) =
  Belief([rand(rng, initialstate(pomdp)) for _ in 1:n], fill(1 / n, n))

# INITIAL_STATE draws movers independently of payload. Fixing the mass of
# each independent prior draw therefore samples the exact conditional prior.
function condition_prior_on_payload!(particles, mp)
  for i in eachindex(particles)
    particles[i] = merge(particles[i], (mp = mp,))
  end
  return particles
end

# Roughening (predict-step jitter on hidden constants only — the ego odometry
# channels must stay coherent across particles).
const MP_ROUGHEN = 1.2      # additive on payload [kg]
const VC_ROUGHEN = 0.02     # multiplicative on the mover speed command
const SM_ROUGHEN = 0.03     # additive on mover position [m]

function roughen(sp::Particle, rng, known_mp=nothing)::Particle
  # Consume the same jitter draw in both arms so the mover draws stay aligned.
  jittered_mp = clamp(sp.mp + MP_ROUGHEN * randn(rng), 0.0, 120.0)
  (se = sp.se, ve = sp.ve, xe = sp.xe,
   mp = something(known_mp, jittered_mp),
   sm = ntuple(k -> sp.sm[k] + SM_ROUGHEN * randn(rng), K_MOVERS),
   vm = sp.vm,
   xm = sp.xm,
   vc = ntuple(k -> clamp(sp.vc[k] * exp(VC_ROUGHEN * randn(rng)), 0.3, 1.5), K_MOVERS))
end

# --- Ensemble propagation ------------------------------------------------------
# Push every particle through one duty block with the ego action applied. The
# action is a parameter write (ego v_ref), replicated here via remake(p=...)
# because the ensemble path never materializes a bridge integrator — same
# duplication note as crack_inspection/filter.jl (Phase 4 finding).
function propagate_particles(pomdp, particles::Vector{Particle}, act)
  pm = pomdp.model
  n = length(particles)
  u0s = [state_to_u0(particles[i]) for i in 1:n]
  onestep(u0) = remake_block(u0, act)
  us = if Threads.nthreads() > 1 && n >= 16
    eprob = EnsembleProblem(pm.prob; prob_func = (prob, i, repeat) -> onestep(u0s[i]))
    sols = OrdinaryDiffEq.solve(eprob, pm.alg, EnsembleThreads();
                                trajectories = n, save_everystep = false, pm.integrator_kwargs...)
    [sols[i].u[end] for i in 1:n]
  else
    [OrdinaryDiffEq.solve(onestep(u0s[i]), pm.alg;
                          save_everystep = false, pm.integrator_kwargs...).u[end] for i in 1:n]
  end
  sps = Vector{Particle}(undef, n)
  @inbounds for i in 1:n
    sps[i] = state_from_u(us[i])
  end
  return sps
end

# --- Observation-driven rejuvenation -------------------------------------------
# While the mover is occluded nothing constrains its position beyond the prior
# dynamics, so the cloud drifts off the truth — by ~2 m over a 5 s approach.
# When line of sight then opens, reweighting CANNOT recover: a reading 10σ from
# every particle scores the FP_DENS floor uniformly, the weights go flat, and
# the belief stays wrong for the rest of the episode. Resampling cannot help
# either — it only duplicates particles that are already in the wrong place.
# That divergence is what made the planner collide as often as a policy that
# ignores the mover entirely (STATUS.md).
#
# A visible lidar reading is near-exact information about the mover's position
# (SIG_SM = 0.2 m), so particles that cannot explain it are redrawn FROM it.
# This is an observation-conditioned proposal rather than a bootstrap one: the
# redrawn particles' importance weights are approximate, which is the standard
# trade in a regularized PF and is why the gate is generous (only particles
# well outside the reading's support are touched).
const REJUV_GATE = 3.0    # redraw particles further than this many σ from the reading
const REJUV_VC   = 0.15   # widened multiplicative jitter on vc for redrawn particles

# Redraws are per mover: a reading that refutes the belief about lane 2 says
# nothing about lane 1, so each channel is gated independently.
function rejuvenate!(b::Belief, o, rng; pomdp=nothing)
  all(==(NO_OBS), o.sm) && return 0
  n = 0
  @inbounds for i in eachindex(b.particles)
    p = b.particles[i]
    b.weights[i] > 0 || continue
    stale = ntuple(k -> o.sm[k] != NO_OBS &&
                        abs(p.sm[k] - o.sm[k]) > REJUV_GATE * SIG_SM, K_MOVERS)
    any(stale) || continue
    # keep the ego channels and the payload belief; the mover's controller
    # integrator xm is left alone so the filter stays independent of the
    # drivetrain's resistance law (it re-converges within a block or two).
    b.particles[i] = (se = p.se, ve = p.ve, xe = p.xe, mp = p.mp,
                      sm = ntuple(k -> stale[k] ? o.sm[k] + SIG_SM * randn(rng) : p.sm[k],
                                  K_MOVERS),
                      vm = p.vm, xm = p.xm,
                      vc = ntuple(K_MOVERS) do k
                        stale[k] ? clamp(p.vc[k] * exp(REJUV_VC * randn(rng)), 0.3, 1.5) :
                                   p.vc[k]
                      end)
    if pomdp !== nothing && isterminal(pomdp,b.particles[i])
      b.particles[i] = p
    else
      n += 1
    end
  end
  return n
end

struct FilterSupportFailure <: Exception
  surviving_count::Int
  removed_terminal_mass::Float64
end
Base.showerror(io::IO,e::FilterSupportFailure)=print(io,"observed survival has no particle support (survivors=",e.surviving_count,", removed_terminal_mass=",e.removed_terminal_mass,")")
terminal_mass(b::Belief,pomdp)=sum(w for (p,w) in zip(b.particles,b.weights) if isterminal(pomdp,p);init=0.0)

function observation_loglikelihood(sp,o)
  d=observe_fn(sp)
  lognormal(x,mu,sigma)=-.5*((x-mu)/sigma)^2-log(sigma)-.5log(2pi)
  w=lognormal(o.se,d.se,SIG_SE)+lognormal(o.ve,d.ve,SIG_VE)
  for k in 1:K_MOVERS
    w+= o.sm[k]==NO_OBS ? (d.vis[k] ? log1p(-P_DETECT) : 0.) :
      (d.vis[k] ? log(P_DETECT)+lognormal(o.sm[k],d.sm[k],SIG_SM) : log(FP_DENS))
  end
  w
end

# A trajectory that terminated during prediction remains excluded through both
# proposal stages. A proposal from a surviving trajectory is rejected if it
# creates a terminal state. Neither operation can revive a terminated path.
function update!(b::Belief, pomdp, a, o, rng; continuing::Bool, known_mp=nothing)
  continuing || return nothing
  @assert terminal_mass(b,pomdp)==0 "terminal trajectory at a live root"
  sps=propagate_particles(pomdp,b.particles,a)
  isnothing(known_mp) || @assert all(p -> p.mp == known_mp, sps)
  return condition_predictions!(b,pomdp,sps,o,rng; known_mp=known_mp)
end

function condition_predictions!(b::Belief,pomdp,sps,o,rng; known_mp=nothing)
  predicted_terminal=isterminal.(Ref(pomdp),sps)
  removed=sum(w for (w,t) in zip(b.weights,predicted_terminal) if t;init=0.0)
  support=count(i->!predicted_terminal[i] && b.weights[i]>0,eachindex(sps))
  support>0 || throw(FilterSupportFailure(0,removed))
  rejected=0
  for i in eachindex(sps)
    candidate=roughen(sps[i],rng,known_mp)
    if predicted_terminal[i]
      b.weights[i]=0.; b.particles[i]=sps[i]
    elseif isterminal(pomdp,candidate)
      b.particles[i]=sps[i]; rejected+=1
    else
      b.particles[i]=candidate
    end
  end
  n_rejuv=rejuvenate!(b,o,rng;pomdp=pomdp)
  @assert all(i->!predicted_terminal[i] || b.weights[i]==0,eachindex(sps))
  lw=[w>0 ? log(w)+observation_loglikelihood(p,o) : -Inf for (p,w) in zip(b.particles,b.weights)]
  any(isnan,lw) && error("nonfinite filter likelihood")
  z=maximum(lw); isfinite(z) || error("nonfinite observation likelihood for surviving support")
  b.weights .= exp.(lw .- z); b.weights ./=sum(b.weights)
  ess=1/sum(abs2,b.weights); resampled=ess<length(b.particles)/2
  resampled && resample!(b,rng)
  @assert terminal_mass(b,pomdp)==0
  isnothing(known_mp) || @assert all(p -> p.mp == known_mp, b.particles)
  return (n_rejuv=n_rejuv,resampled=resampled,ess=ess,underflow=false,
          removed_terminal_mass=removed,surviving_count=support,
          rejected_roughening_proposals=rejected,revived_trajectories=0,
          terminal_mass=terminal_mass(b,pomdp),support_failure=false)
end

function resample!(b::Belief, rng)
  n = length(b.particles)
  positions = (rand(rng) .+ (0:n-1)) ./ n     # systematic resampling
  cumw = cumsum(b.weights)
  newp = similar(b.particles)
  i = 1
  for j in 1:n
    while i < n && (positions[j] >= cumw[i] || b.weights[i]==0); i += 1; end
    newp[j] = b.particles[i]
  end
  b.particles = newp
  fill!(b.weights, 1 / n)
  return b
end

# Belief summaries (policies, reporting, and the talk animation).
wmean(b::Belief, f) = sum(f(p) * w for (p, w) in zip(b.particles, b.weights))
mean_sm(b::Belief, k = 1) = wmean(b, p -> p.sm[k])
mean_mp(b::Belief) = wmean(b, p -> p.mp)
mean_vc(b::Belief, k = 1) = wmean(b, p -> p.vc[k])
sd_mp(b::Belief) = (m = mean_mp(b); sqrt(max(wmean(b, p -> (p.mp - m)^2), 0.0)))

# --- Point-estimate collapses (certainty-equivalence baselines) ----------------
# CE reduction of the belief to ONE particle. The filter keeps running on the
# full set; only what a planner is handed collapses.

# Weighted mean of every field, the mover NTuples componentwise.
function collapse_mean(b::Belief)
  m(f) = wmean(b, f)
  p = (se = m(p -> p.se), ve = m(p -> p.ve), xe = m(p -> p.xe), mp = m(p -> p.mp),
       sm = ntuple(k -> m(p -> p.sm[k]), K_MOVERS), vm = ntuple(k -> m(p -> p.vm[k]), K_MOVERS),
       xm = ntuple(k -> m(p -> p.xm[k]), K_MOVERS), vc = ntuple(k -> m(p -> p.vc[k]), K_MOVERS))
  return Belief(Particle[p], [1.0])
end

# Mover-belief collapse: same particles and weights, every particle's mover
# fields (sm, vm, xm, vc) replaced by their weighted means, componentwise over
# the K_MOVERS lanes; ego (se, ve, xe) and payload (mp) untouched. Isolates the
# value of the mover belief's spread from the payload's.
function collapse_movers(b::Belief)
  m(f) = wmean(b, f)
  sm = ntuple(k -> m(p -> p.sm[k]), K_MOVERS); vm = ntuple(k -> m(p -> p.vm[k]), K_MOVERS)
  xm = ntuple(k -> m(p -> p.xm[k]), K_MOVERS); vc = ntuple(k -> m(p -> p.vc[k]), K_MOVERS)
  Belief(Particle[merge(p, (sm = sm, vm = vm, xm = xm, vc = vc)) for p in b.particles], copy(b.weights))
end

# MAP particle: the particle at the mode of the weighted Gaussian KDE over the
# hidden coordinates (payload, mover position/speed/command), each standardized
# by its weighted sd, Scott bandwidth n^(-1/(d+4)). A KDE rather than argmax(w)
# because right after systematic resampling the weights are uniform and the
# posterior mass is carried by particle duplicates. Unlike the mean, the result
# is always an actual particle, so it cannot sit between two modes.
function collapse_map(b::Belief)
  ps = b.particles; w = b.weights; n = length(ps)
  feats(p) = (p.mp, p.sm..., p.vm..., p.vc...)
  X = map(feats, ps)
  d = length(X[1])
  mu = ntuple(j -> sum(w[i] * X[i][j] for i in 1:n), d)
  sd = ntuple(j -> sqrt(max(sum(w[i] * (X[i][j] - mu[j])^2 for i in 1:n), 0.0)), d)
  h = n^(-1 / (d + 4))
  best = 1; best_dens = -Inf
  @inbounds for i in 1:n
    w[i] > 0 || continue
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
  return Belief(Particle[ps[best]], [1.0])
end

# Same particles and weights, every particle's payload replaced by `m` (payload
# root substitution; it does not condition the state posterior on payload).
with_payload(b::Belief, m) =
  Belief(Particle[merge(p, (mp = m,)) for p in b.particles], copy(b.weights))

# Same particles and weights, the payload marginal shifted so its weighted mean
# is `m` (spread kept; clamped to the filter's own [0, 120] kg bounds). Separates
# the payload belief's *spread* from its *location*: the recentred-spread view.
# `scale` shrinks the spread around `m` (scale = 1: the filter's own spread).
recentre_payload(b::Belief, m; scale = 1.0) = (c = mean_mp(b);
  Belief(Particle[merge(p, (mp = clamp(m + scale * (p.mp - c), 0.0, 120.0),)) for p in b.particles],
         copy(b.weights)))
