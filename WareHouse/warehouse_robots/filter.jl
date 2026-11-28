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

const MP_ROUGHEN = 1.2      # additive on payload [kg]
const VC_ROUGHEN = 0.02     # multiplicative on the mover speed command
const SM_ROUGHEN = 0.03     # additive on mover position [m]

function roughen(sp::Particle, rng)::Particle
  (se = sp.se, ve = sp.ve, xe = sp.xe,
   mp = clamp(sp.mp + MP_ROUGHEN * randn(rng), 0.0, 120.0),
   sm = ntuple(k -> sp.sm[k] + SM_ROUGHEN * randn(rng), K_MOVERS),
   vm = sp.vm,
   xm = sp.xm,
   vc = ntuple(k -> clamp(sp.vc[k] * exp(VC_ROUGHEN * randn(rng)), 0.3, 1.5), K_MOVERS))
end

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

const REJUV_GATE = 3.0    # redraw particles further than this many σ from the reading
const REJUV_VC   = 0.15   # widened multiplicative jitter on vc for redrawn particles

function rejuvenate!(b::Belief, o, rng; pomdp=nothing)
  all(==(NO_OBS), o.sm) && return 0
  n = 0
  @inbounds for i in eachindex(b.particles)
    p = b.particles[i]
    b.weights[i] > 0 || continue
    stale = ntuple(k -> o.sm[k] != NO_OBS &&
                        abs(p.sm[k] - o.sm[k]) > REJUV_GATE * SIG_SM, K_MOVERS)
    any(stale) || continue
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

function update!(b::Belief, pomdp, a, o, rng; continuing::Bool)
  continuing || return nothing
  @assert terminal_mass(b,pomdp)==0 "terminal trajectory at a live root"
  sps=propagate_particles(pomdp,b.particles,a)
  return condition_predictions!(b,pomdp,sps,o,rng)
end

function condition_predictions!(b::Belief,pomdp,sps,o,rng)
  predicted_terminal=isterminal.(Ref(pomdp),sps)
  removed=sum(w for (w,t) in zip(b.weights,predicted_terminal) if t;init=0.0)
  support=count(i->!predicted_terminal[i] && b.weights[i]>0,eachindex(sps))
  support>0 || throw(FilterSupportFailure(0,removed))
  rejected=0
  for i in eachindex(sps)
    candidate=roughen(sps[i],rng)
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

wmean(b::Belief, f) = sum(f(p) * w for (p, w) in zip(b.particles, b.weights))
mean_sm(b::Belief, k = 1) = wmean(b, p -> p.sm[k])
mean_mp(b::Belief) = wmean(b, p -> p.mp)
mean_vc(b::Belief, k = 1) = wmean(b, p -> p.vc[k])
sd_mp(b::Belief) = (m = mean_mp(b); sqrt(max(wmean(b, p -> (p.mp - m)^2), 0.0)))
