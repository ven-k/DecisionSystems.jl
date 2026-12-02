# Paris-law crack growth with periodic mission load and net-section feedback.
using DecisionSystems
using POMDPs, POMDPTools
using OrdinaryDiffEq
import SciMLBase
using Random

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

load(t) = DSIGMA_0 * (1 + LOAD_AMP * sin(2pi * t / N_MISSION))

function crack!(du, u, p, t)
  a = max(u[1], 0.0)
  C = u[2]
  if a >= A_CRIT
    du[1] = 0.0
  else
    dsig_eff = load(t) / (1 - (a / W_SECT)^2)
    du[1] = C * (dsig_eff * sqrt(pi * a))^M_EXP
  end
  du[2] = 0.0
  return nothing
end

const REVENUE   = 1.0        # earned per operated block
const C_INSPECT = 0.30       # cost of one inspection (requires downtime)
const C_REPAIR  = 1.00       # cost of one replacement
const C_FAIL    = 30.0       # rupture penalty
const DISCOUNT  = 0.95

struct NoisyReading
  mu::Float64
  sigma::Float64
end
Base.rand(rng::AbstractRNG, d::NoisyReading) = d.mu + d.sigma * randn(rng)
Base.rand(d::NoisyReading) = rand(Random.default_rng(), d)
POMDPs.pdf(d::NoisyReading, x::Real) = exp(-0.5 * ((x - d.mu) / d.sigma)^2) / (d.sigma * sqrt(2pi))

const NO_OBS = -1.0          # sentinel emitted when not inspecting
obs_sigma(a) = max(0.10 * a, 5.0e-4)   # heteroscedastic: ~10% + a floor

state_to_u0(s) = [s.a, s.C]
state_from_integrator(integ) = (a = integ.u[1], C = integ.u[2])

function apply_action!(integ, act)
  act === :repair && set_state!(integ, 1, A0)    # replace: crack resets, same material C
  return nothing
end

observe_fn(act, sp) = act === :inspect ? NoisyReading(sp.a, obs_sigma(sp.a)) : Deterministic(NO_OBS)

function reward_fn(s, a, sp)
  r = REVENUE
  a === :inspect && (r -= C_INSPECT)
  a === :repair  && (r -= C_REPAIR)
  sp.a >= A_CRIT && (r -= C_FAIL)
  return r
end

terminal_fn(s) = s.a >= A_CRIT

# The event solver may locate the crossing a few rounding units below A_CRIT; write the absorbing
# length so that the reward and the terminal test, which compare lengths exactly, see the rupture.
function rupture!(integ)
  set_state!(integ, 1, A_CRIT)
  terminate!(integ)
end
const RUPTURE_CB = ContinuousCallback((u, t, integ) -> u[1] - A_CRIT, rupture!)

const INITIAL_STATE = ImplicitDistribution() do rng
  C = C0 * exp(C_SCATTER * randn(rng))
  (a = A0, C = C)
end

function build_pomdp()
  pm = PhysicsModel(
    prob = ODEProblem{true, SciMLBase.FullSpecialize}(crack!, [A0, C0], (0.0, DN_BLOCK), [0.0]),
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
