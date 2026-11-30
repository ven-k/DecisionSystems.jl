# Warehouse crossing, with state fields indexed from the compiled single-mover floor.
using DecisionSystems
using POMDPs, POMDPTools
using OrdinaryDiffEq
using Random

const DT       = 0.5                       # s per decision block
const ACTIONS  = [:fast, :slow, :stop]
setpoint(a) = a === :fast ? 1.6 : a === :slow ? 0.8 : 0.0

const K_MOVERS = parse(Int, get(ENV, "K_MOVERS", "1"))
const LANE_DY  = 1.6
lane_y(k) = (k - 1) * LANE_DY

const SE_CROSS = 10.0
const SM_CROSS = 12.0
const R_COLL   = 0.5                       # collision radius [m]
const S_GOAL   = SE_CROSS + lane_y(K_MOVERS) + 4.0
const RACK_X   = (-5.0, -1.2)
const RACK_Y   = (-5.0, -1.2)

ego_xy(s)      = (0.0, s - SE_CROSS)
mover_xy(s, k) = (s - SM_CROSS, lane_y(k))
mover_xy(s)    = mover_xy(s, 1)

function seg_hits_rect(p, q, (xlo, xhi), (ylo, yhi))
  tmin, tmax = 0.0, 1.0
  @inbounds for i in 1:2
    lo = i == 1 ? xlo : ylo
    hi = i == 1 ? xhi : yhi
    d = q[i] - p[i]
    if abs(d) < 1e-12
      (p[i] < lo || p[i] > hi) && return false
    else
      t1, t2 = (lo - p[i]) / d, (hi - p[i]) / d
      t1 > t2 && ((t1, t2) = (t2, t1))
      tmin, tmax = max(tmin, t1), min(tmax, t2)
      tmin > tmax && return false
    end
  end
  return true
end

visible(se, sm, k) = !seg_hits_rect(ego_xy(se), mover_xy(sm, k), RACK_X, RACK_Y)
visible(se, sm) = visible(se, sm, 1)

cross_dist(se, sm, k) = hypot(sm - SM_CROSS, (se - SE_CROSS) - lane_y(k))
cross_dist(se, sm) = cross_dist(se, sm, 1)

collided(s) = any(k -> cross_dist(s.se, s.sm[k], k) <= R_COLL + 1e-9, 1:K_MOVERS)

using WareHouse
using ModelingToolkit
using SymbolicIndexingInterface: variable_index, setp, getp, parameter_values
using SciMLBase: SciMLBase, u_modified!

# K_MOVERS = 1 is Dyad's own Floor. For K > 1 the same Dyad components are composed in Julia
# with K ScriptedRobot instances; the physics is Dyad's either way, only the wiring is Julia's.
const SYS, EGO, MOVERS = let
  if K_MOVERS == 1
    @named floor_model = WareHouse.Floor()
    sys = mtkcompile(floor_model)
    sys, sys.ego, [sys.mover]
  else
    @named ego = WareHouse.Robot()
    ms = [WareHouse.ScriptedRobot(name = Symbol("mover", k)) for k in 1:K_MOVERS]
    sys = mtkcompile(System(Equation[], ModelingToolkit.t_nounits;
                            systems = [ego, ms...], name = :floorK))
    sys, sys.ego, [getproperty(sys, Symbol("mover", k)) for k in 1:K_MOVERS]
  end
end

const IU = (
  se = variable_index(SYS, EGO.s),
  ve = variable_index(SYS, EGO.v),
  xe = variable_index(SYS, EGO.xi),
  mp = variable_index(SYS, EGO.m_payload),
  sm = ntuple(k -> variable_index(SYS, MOVERS[k].s),     K_MOVERS),
  vm = ntuple(k -> variable_index(SYS, MOVERS[k].v),     K_MOVERS),
  xm = ntuple(k -> variable_index(SYS, MOVERS[k].xi),    K_MOVERS),
  vc = ntuple(k -> variable_index(SYS, MOVERS[k].v_cmd), K_MOVERS),
)

# SPECIALIZATION=auto rebuilds the prototype with SciMLBase's default; the package default is full.
const SPECIALIZATION = let v = get(ENV, "SPECIALIZATION", "full")
  v == "full" ? SciMLBase.FullSpecialize : v == "auto" ? SciMLBase.AutoSpecialize :
    error("SPECIALIZATION must be full or auto")
end
const PROTO = ODEProblem{true, SPECIALIZATION}(SYS,
  vcat([EGO.s => 0.0, EGO.v => 0.0, EGO.xi => 0.0, EGO.m_payload => 0.0],
       [m.s => 0.0 for m in MOVERS], [m.v => 0.9 for m in MOVERS],
       [m.xi => 0.0 for m in MOVERS], [m.v_cmd => 0.9 for m in MOVERS]),
  (0.0, DT); build_initializeprob = false)

prototype_prob() = PROTO

const SET_VREF = setp(PROTO, EGO.v_ref)
const N_UNKNOWNS = 4 + 4 * K_MOVERS

function state_to_u0(s)
  u = Vector{Float64}(undef, N_UNKNOWNS)
  u[IU.se] = s.se; u[IU.ve] = s.ve; u[IU.xe] = s.xe; u[IU.mp] = s.mp
  @inbounds for k in 1:K_MOVERS
    u[IU.sm[k]] = s.sm[k]; u[IU.vm[k]] = s.vm[k]
    u[IU.xm[k]] = s.xm[k]; u[IU.vc[k]] = s.vc[k]
  end
  return u
end

state_from_u(u) =
  (se = u[IU.se], ve = u[IU.ve], xe = u[IU.xe], mp = u[IU.mp],
   sm = ntuple(k -> u[IU.sm[k]], K_MOVERS), vm = ntuple(k -> u[IU.vm[k]], K_MOVERS),
   xm = ntuple(k -> u[IU.xm[k]], K_MOVERS), vc = ntuple(k -> u[IU.vc[k]], K_MOVERS))

state_from_integrator(integ) = state_from_u(integ.u)

apply_action!(integ, a) = (SET_VREF(integ, setpoint(a)); u_modified!(integ, true); nothing)

# These objects are shared read-only across ensemble threads: an event-free ODE
# Each ensemble solve reads the parameter template for its selected action.
const P_BY_ACTION = let base = parameter_values(PROTO)
  mk(v) = (p = copy(base); SET_VREF(p, v); p)
  (fast = mk(setpoint(:fast)), slow = mk(setpoint(:slow)), stop = mk(setpoint(:stop)))
end
remake_block(u0, act; tspan = (0.0, DT)) =
  remake(PROTO; u0 = u0, tspan = tspan, p = getfield(P_BY_ACTION, act))

const MOVER_C0, MOVER_C1, MOVER_VEPS, MOVER_KI = let m = MOVERS[1]
  getp(SYS, [m.c0, m.c1, m.v_eps, m.KI])(PROTO)
end

cruise_xi(v) = (MOVER_C0 * tanh(v / MOVER_VEPS) + MOVER_C1 * v) / MOVER_KI

const COLLISION_CB = ContinuousCallback(terminate!) do u, t, integ
  se = u[IU.se]
  minimum(k -> cross_dist(se, u[IU.sm[k]], k), 1:K_MOVERS) - R_COLL
end

const SIG_SE   = 0.05    # ego position noise [m]
const SIG_VE   = 0.02    # ego speed noise [m/s]
const SIG_SM   = 0.20    # mover position noise when visible [m]
const NO_OBS   = -100.0  # sentinel for "mover not visible"
const P_DETECT = 0.95    # detection probability given line of sight
const FP_DENS  = 0.02    # likelihood floor for a reading an occluded-mover

gpdf(x, mu, sig) = exp(-0.5 * ((x - mu) / sig)^2) / (sig * sqrt(2pi))

struct FloorObs
  se::Float64
  ve::Float64
  sm::NTuple{K_MOVERS,Float64}
  vis::NTuple{K_MOVERS,Bool}
end

function Base.rand(rng::AbstractRNG, d::FloorObs)
  (se = d.se + SIG_SE * randn(rng),
   ve = d.ve + SIG_VE * randn(rng),
   sm = ntuple(K_MOVERS) do k
     (d.vis[k] && rand(rng) < P_DETECT) ? d.sm[k] + SIG_SM * randn(rng) : NO_OBS
   end)
end
Base.rand(d::FloorObs) = rand(Random.default_rng(), d)

function POMDPs.pdf(d::FloorObs, o)
  w = gpdf(o.se, d.se, SIG_SE) * gpdf(o.ve, d.ve, SIG_VE)
  @inbounds for k in 1:K_MOVERS
    w *= if o.sm[k] == NO_OBS
      d.vis[k] ? 1 - P_DETECT : 1.0
    else
      d.vis[k] ? P_DETECT * gpdf(o.sm[k], d.sm[k], SIG_SM) : FP_DENS
    end
  end
  return w
end

observe_fn(sp) = FloorObs(sp.se, sp.ve, sp.sm,
                          ntuple(k -> visible(sp.se, sp.sm[k], k), K_MOVERS))

const R_PROG   = 1.0     # reward per meter of ego progress
const R_TIME   = 0.25    # cost per block (makes stopping expensive)
const C_COLL   = 60.0    # collision penalty
const B_GOAL   = 4.0     # bonus on reaching the goal
const DISCOUNT = 0.98

function reward_fn(s, a, sp)
  r = R_PROG * (sp.se - s.se) - R_TIME
  collided(sp) && (r -= C_COLL)
  !collided(sp) && sp.se >= S_GOAL && s.se < S_GOAL && (r += B_GOAL)
  return r
end

terminal_fn(s) = collided(s) || s.se >= S_GOAL

const VC_LO, VC_HI = 0.5, 1.2

function draw_mover(rng, k)
  vc = VC_LO + (VC_HI - VC_LO) * rand(rng)   # constant speed command [m/s]
  t_arrive = 2.5 + 8.5 * rand(rng) + lane_y(k) / setpoint(:fast)
  sm = clamp(SM_CROSS - vc * t_arrive, 1.5, 10.5)
  (sm = sm, vm = vc, xm = cruise_xi(vc), vc = vc)
end

const INITIAL_STATE = ImplicitDistribution() do rng
  mp = 90.0 * rand(rng)
  ms = ntuple(k -> draw_mover(rng, k), K_MOVERS)
  (se = 0.0, ve = 0.0, xe = 0.0, mp = mp,
   sm = ntuple(k -> ms[k].sm, K_MOVERS), vm = ntuple(k -> ms[k].vm, K_MOVERS),
   xm = ntuple(k -> ms[k].xm, K_MOVERS), vc = ntuple(k -> ms[k].vc, K_MOVERS))
end

function build_pomdp()
  pm = PhysicsModel(
    prob = prototype_prob(),
    alg = Tsit5(),
    dt_decision = DT,
    state_to_u0 = state_to_u0,
    state_from_integrator = state_from_integrator,
    apply_action! = apply_action!,
    observe_fn = observe_fn,
    reward_fn = reward_fn,
    terminal_fn = terminal_fn,
    integrator_kwargs = (callback = COLLISION_CB,),
  )
  DecisionPOMDP(
    model = pm,
    actions = ACTIONS,
    discount = DISCOUNT,
    initialstate = INITIAL_STATE,
  )
end
