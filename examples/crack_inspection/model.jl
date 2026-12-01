# Fatigue-crack inspection — the flagship POMDP demo.
#
# A safety-critical component develops a fatigue crack whose length `a` grows by
# Paris' law, da/dN = C·(Δσ·Y·√(πa))^m. The crack length is HIDDEN. Every duty
# block the operator chooses one of:
#
#   :run     — operate the block; earn revenue; learn nothing
#   :inspect — operate the block AND pay for a noisy crack measurement
#   :repair  — replace the component (crack resets to a0), pay a repair cost
#
# If the crack reaches a_crit mid-block the component ruptures (catastrophic,
# terminal). The material rate `C` is drawn per component from a prior and is
# itself unknown, so the crack trajectory is genuinely uncertain — a certainty-
# equivalent controller that plans the mean trajectory cannot price the tail
# rupture risk, and a fixed inspection schedule cannot value information
# adaptively. That gap is the demo's structural win (see rnd/13, rnd/14).
#
# One in-API *workaround* remains, flagged because it is a package design
# finding, not idiomatic usage:
#
#   1. [RESOLVED 2026-08-08] observe_fn now supports the 2-arg form
#      (a, sp) -> dist, so ":inspect is informative, :run is not" is expressed
#      directly — the former inspected-flag state component is gone.
#
#   2. The hidden material rate C is a *parameter*, but the bridge fixes
#      parameters from the prototype problem and only lets the state drive u0.
#      So C is smuggled through the state vector as a du=0 component (u[2]).
#      A hidden physical parameter should be first-class (see rnd/11 §5).
#
# The mid-block rupture is caught by a ContinuousCallback + terminate! (the
# rnd/14 F1b safety-callback pattern), which also stops the ODE from running
# away past a_crit where Paris' law blows up in finite time.

using DecisionSystems
using POMDPs, POMDPTools
using OrdinaryDiffEq
using Random

# --- Physics constants -------------------------------------------------------
const A0        = 1.0e-3     # initial (post-repair) crack length [m]
const A_CRIT    = 5.0e-2     # critical length → rupture [m]
const W_SECT    = 8.0e-2     # section width scale for net-section stress [m]
const M_EXP     = 3.0        # Paris exponent
const DSIGMA_0  = 160.0      # baseline Δσ·Y stress-intensity coefficient
const LOAD_AMP  = 0.35       # mission-profile load swing (±35% around baseline)
const N_MISSION = 2.5e3      # cycles per mission (4 missions per duty block)
const C0        = 1.0e-11    # median material rate
const C_SCATTER = 0.55       # lognormal scatter of C across components
const DN_BLOCK  = 1.0e4      # load cycles per duty block

# Within-block mission load profile. Every duty block repeats the same
# startup→cruise→shutdown history, so the dynamics are block-periodic and the
# decision state does not need to carry absolute time. (A *seasonal* load —
# varying across blocks — would break that and require the t-in-state pattern
# of rnd/07 Example 5.)
load(t) = DSIGMA_0 * (1 + LOAD_AMP * sin(2pi * t / N_MISSION))

# u = [a, C]; only `a` evolves, the hidden material rate C is carried.
#
# Two features make this a genuine ODE (no closed form, unlike constant-
# amplitude Paris which integrates to a(N) = (a0^-½ − CKN/2)^-2):
#   * the time-varying mission load `load(t)`, and
#   * net-section stress amplification 1/(1 − (a/W)²): the growing crack
#     reduces the load-bearing section, raising the effective stress — state
#     feeds back into forcing, breaking separability.
function crack!(du, u, p, t)
  a = max(u[1], 0.0)
  C = u[2]
  # Absorbing past rupture: growth blows up in finite time, and belief updates
  # legitimately propagate already-ruptured particles. Without this guard the
  # solver integrates the blow-up until dt underflows.
  if a >= A_CRIT
    du[1] = 0.0
  else
    dsig_eff = load(t) / (1 - (a / W_SECT)^2)
    du[1] = C * (dsig_eff * sqrt(pi * a))^M_EXP
  end
  du[2] = 0.0
  return nothing
end

# --- Economics ---------------------------------------------------------------
const REVENUE   = 1.0        # earned per operated block
const C_INSPECT = 0.30       # cost of one inspection (requires downtime)
const C_REPAIR  = 1.00       # cost of one replacement
const C_FAIL    = 30.0       # rupture penalty
const DISCOUNT  = 0.95

# --- Sensor: hand-rolled Gaussian (Distributions.jl isn't in this env) -------
# Implements just enough of the distribution interface for POMDPs: rand + pdf.
struct NoisyReading
  mu::Float64
  sigma::Float64
end
Base.rand(rng::AbstractRNG, d::NoisyReading) = d.mu + d.sigma * randn(rng)
Base.rand(d::NoisyReading) = rand(Random.default_rng(), d)
POMDPs.pdf(d::NoisyReading, x::Real) = exp(-0.5 * ((x - d.mu) / d.sigma)^2) / (d.sigma * sqrt(2pi))

const NO_OBS = -1.0          # sentinel emitted when not inspecting
obs_sigma(a) = max(0.10 * a, 5.0e-4)   # heteroscedastic: ~10% + a floor

# --- State <-> integrator mappings -------------------------------------------
state_to_u0(s) = [s.a, s.C]
state_from_integrator(integ) = (a = integ.u[1], C = integ.u[2])

function apply_action!(integ, act)
  act === :repair && set_state!(integ, 1, A0)    # replace: crack resets, same material C
  return nothing
end

# 2-arg observe_fn: the sensor model depends on the action taken.
observe_fn(act, sp) = act === :inspect ? NoisyReading(sp.a, obs_sigma(sp.a)) : Deterministic(NO_OBS)

function reward_fn(s, a, sp)
  r = REVENUE
  a === :inspect && (r -= C_INSPECT)
  a === :repair  && (r -= C_REPAIR)
  sp.a >= A_CRIT && (r -= C_FAIL)
  return r
end

terminal_fn(s) = s.a >= A_CRIT

# Stop integration exactly at rupture (rnd/14 F1b), also prevents Paris-law
# finite-time blow-up from producing Inf within a long block.
function rupture!(integ)
  # The event solver may locate the crossing just below A_CRIT. Carry the
  # absorbing state into reward, terminal checks, and particle propagation.
  set_state!(integ, 1, A_CRIT)
  terminate!(integ)
end
const RUPTURE_CB = ContinuousCallback((u, t, integ) -> u[1] - A_CRIT, rupture!)

# Per-component prior over the hidden material rate C.
const INITIAL_STATE = ImplicitDistribution() do rng
  C = C0 * exp(C_SCATTER * randn(rng))
  (a = A0, C = C)
end

function build_pomdp()
  pm = PhysicsModel(
    prob = ODEProblem(crack!, [A0, C0], (0.0, DN_BLOCK), [0.0]),
    alg = Tsit5(),
    dt_decision = DN_BLOCK,
    state_to_u0 = state_to_u0,
    state_from_integrator = state_from_integrator,
    apply_action! = apply_action!,
    observe_fn = observe_fn,
    reward_fn = reward_fn,
    terminal_fn = terminal_fn,
    integrator_kwargs = (callback = RUPTURE_CB,),
  )
  DecisionPOMDP(
    model = pm,
    actions = [:run, :inspect, :repair],
    discount = DISCOUNT,
    initialstate = INITIAL_STATE,
  )
end
