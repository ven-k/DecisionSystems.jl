# Bootstrap particle filter over the hidden state (a, C).
#
# Transitions are deterministic given a particle's (a, C), so the belief's
# spread comes entirely from the per-component prior over C. A small
# multiplicative roughening on C at each predict step prevents particle
# collapse once inspections start pinning C down (standard regularized PF).

mutable struct Belief
  particles::Vector{@NamedTuple{a::Float64, C::Float64}}
  weights::Vector{Float64}
end

init_belief(pomdp, n::Int, rng) =
  Belief([rand(rng, initialstate(pomdp)) for _ in 1:n], fill(1 / n, n))

const C_ROUGHEN = 0.02   # multiplicative jitter on C per predict step

# --- Ensemble propagation ----------------------------------------------------
# The filter's predict step and the planner's node expansion both push every
# particle through the same duty block — N independent ODE solves. Doing that
# through the bridge costs N × (remake + init + step!); an EnsembleProblem
# shares the solver setup and parallelizes across threads (start Julia with
# `-t auto`). This is the Phase 4 hot-path question in miniature (rnd/08).
#
# Honesty note: the action's effect on u0 is REPLICATED here (repair resets
# the crack, inspect sets the sensor flag) because apply_action! operates on
# an integrator the ensemble path never materializes. A package-owned batched
# transition would eliminate this duplication — recorded as a Phase 4 finding.
function propagate_particles(pomdp, particles::Vector, act)
  pm = pomdp.model
  n = length(particles)
  u0s = Vector{Vector{Float64}}(undef, n)
  @inbounds for i in 1:n
    p = particles[i]
    u0s[i] = [act === :repair ? A0 : p.a, p.C]
  end
  onestep(u0) = remake(pm.prob; u0 = u0, tspan = (0.0, pm.dt_decision))
  # Threading pays only when the batch amortizes task overhead (measured:
  # ~25 µs per solve → below ~16 trajectories the serial loop wins). Both
  # branches perform the identical remake+solve, so results are bitwise equal.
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

# One filter step: predict every particle through the action (one ensemble
# solve), then reweight by the observation likelihood and resample if the
# effective sample size drops.
function update!(b::Belief, pomdp, a, o, rng)
  sps = propagate_particles(pomdp, b.particles, a)
  @inbounds for i in eachindex(b.particles)
    s = b.particles[i]
    sp = sps[i]
    sp = (a = sp.a, C = sp.C * exp(C_ROUGHEN * randn(rng)))
    b.particles[i] = sp
    b.weights[i] *= pdf(observation(pomdp, s, a, sp), o)
  end
  w = sum(b.weights)
  if w <= 0 || !isfinite(w)              # likelihood underflow: reset to uniform
    fill!(b.weights, 1 / length(b.weights))
  else
    b.weights ./= w
    ess = 1 / sum(abs2, b.weights)
    ess < length(b.particles) / 2 && resample!(b, rng)
  end
  return b
end

function resample!(b::Belief, rng)
  n = length(b.particles)
  positions = (rand(rng) .+ (0:n-1)) ./ n     # systematic resampling
  cumw = cumsum(b.weights)
  newp = similar(b.particles)
  i = 1
  for j in 1:n
    while positions[j] > cumw[i]; i += 1; end
    newp[j] = b.particles[i]
  end
  b.particles = newp
  fill!(b.weights, 1 / n)
  return b
end

# Belief summaries used by policies and reporting.
mean_a(b::Belief) = sum(p.a * w for (p, w) in zip(b.particles, b.weights))
mean_C(b::Belief) = sum(p.C * w for (p, w) in zip(b.particles, b.weights))

# P(rupture within the next block if we run), estimated from the belief.
function prob_fail_next(b::Belief, pomdp, rng)
  pf = 0.0
  for (p, w) in zip(b.particles, b.weights)
    sp = rand(rng, transition(pomdp, p, :run))
    pf += w * (sp.a >= A_CRIT)
  end
  return pf
end
