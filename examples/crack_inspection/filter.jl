mutable struct Belief
  particles::Vector{@NamedTuple{a::Float64, C::Float64}}
  weights::Vector{Float64}
end

init_belief(pomdp, n::Int, rng) =
  Belief([rand(rng, initialstate(pomdp)) for _ in 1:n], fill(1 / n, n))

const C_ROUGHEN = 0.02   # multiplicative jitter on C per predict step

function propagate_particles(pomdp, particles::Vector, act)
  pm = pomdp.model
  n = length(particles)
  u0s = Vector{Vector{Float64}}(undef, n)
  @inbounds for i in 1:n
    p = particles[i]
    u0s[i] = [act === :repair ? A0 : p.a, p.C]
  end
  onestep(u0) = remake(pm.prob; u0 = u0, tspan = (0.0, pm.dt_decision))
  us = if Threads.nthreads() > 1 && n >= 16
    eprob = EnsembleProblem(pm.prob; prob_func = (prob, i, repeat) -> onestep(u0s[i]))
    sols = OrdinaryDiffEq.solve(eprob, pm.alg, EnsembleThreads();
                                trajectories = n, save_everystep = false, pm.integrator_kwargs...)
    [sols[i].u[end] for i in 1:n]
  else
    [OrdinaryDiffEq.solve(onestep(u0s[i]), pm.alg;
                          save_everystep = false, pm.integrator_kwargs...).u[end] for i in 1:n]
  end
  sps = similar(particles)
  @inbounds for i in 1:n
    u = us[i]
    sps[i] = (a = u[1], C = u[2])
  end
  return sps
end

struct FilterSupportFailure <: Exception
  surviving_count::Int
  removed_terminal_mass::Float64
end
Base.showerror(io::IO, e::FilterSupportFailure) =
  print(io, "observed survival has no particle support (survivors=", e.surviving_count,
        ", removed_terminal_mass=", e.removed_terminal_mass, ")")

terminal_mass(b::Belief, pomdp) =
  sum(w for (p, w) in zip(b.particles, b.weights) if isterminal(pomdp, p); init=0.0)

function observation_loglikelihood(a, sp, o)
  a === :inspect || return o == NO_OBS ? 0.0 : -Inf
  sigma = obs_sigma(sp.a)
  return -0.5 * ((o - sp.a) / sigma)^2 - log(sigma) - 0.5log(2pi)
end

function condition_live!(b::Belief, pomdp, a, o; resample_rng=nothing)
  removed = terminal_mass(b, pomdp)
  support = count(i -> b.weights[i] > 0 && !isterminal(pomdp, b.particles[i]), eachindex(b.weights))
  lw = [w > 0 && !isterminal(pomdp, sp) ? log(w) + observation_loglikelihood(a, sp, o) : -Inf
        for (sp, w) in zip(b.particles, b.weights)]
  any(isnan, lw) && error("nonfinite filter likelihood")
  z = maximum(lw)
  isfinite(z) || throw(FilterSupportFailure(support, removed))
  b.weights .= exp.(lw .- z)
  b.weights ./= sum(b.weights)
  ess = 1 / sum(abs2, b.weights)
  resampled = resample_rng !== nothing && ess < length(b.particles) / 2
  resampled && resample!(b, resample_rng)
  @assert terminal_mass(b, pomdp) == 0
  return (removed_terminal_mass=removed, surviving_count=support, ess=ess,
          resampled=resampled, terminal_mass=terminal_mass(b, pomdp), support_failure=false)
end

function update!(b::Belief, pomdp, a, o, rng; continuing::Bool)
  continuing || return nothing  # terminal reward/outcome is recorded by the runner
  @assert terminal_mass(b, pomdp) == 0 "terminal trajectory at a live decision root"
  sps = propagate_particles(pomdp, b.particles, a)
  @inbounds for i in eachindex(b.particles)
    sp = sps[i]
    b.particles[i] = (a=sp.a, C=sp.C * exp(C_ROUGHEN * randn(rng)))
  end
  return condition_live!(b, pomdp, a, o; resample_rng=rng)
end

function resample!(b::Belief, rng)
  n = length(b.particles)
  positions = (rand(rng) .+ (0:n-1)) ./ n     # systematic resampling
  cumw = cumsum(b.weights)
  newp = similar(b.particles)
  i = 1
  for j in 1:n
    while i < n && (positions[j] >= cumw[i] || b.weights[i] == 0); i += 1; end
    newp[j] = b.particles[i]
  end
  b.particles = newp
  fill!(b.weights, 1 / n)
  return b
end
