# Warehouse robots at an occluded crossing — POMDP layer.
#
# An ego robot drives south→north through a crossing; a scripted robot drives
# west→east on the perpendicular track. A storage rack southwest of the
# crossing occludes the ego's line of sight, so the mover's position is hidden
# until late in the approach. Every 0.5 s block the ego picks a speed setpoint:
#
#   :fast — 1.6 m/s. Full throughput, longest stopping distance.
#   :slow — 0.8 m/s. Buys reaction margin at half the progress rate.
#   :stop — 0.0 m/s (brake at the motor torque limit; stopping distance is
#           physics, and depends on the hidden payload mass).
#
# Hidden state: the mover's position/speed while occluded, its constant speed
# command, and the ego's payload mass (inferred from the ego's own
# acceleration response). Collision within the crossing is catastrophic and
# terminal, caught mid-block by a ContinuousCallback (same safety-callback
# pattern as examples/crack_inspection).
#
# ── Dyad swap point ───────────────────────────────────────────────────────────
# The physics block below (§ PLACEHOLDER PHYSICS) is a hand-written stand-in
# for the Dyad model specified in SPEC.md, with the identical interface:
# unknowns (se, ve, xe, mp | sm, vm, xm, vc), one tunable parameter (ego speed
# setpoint), payload and mover command smuggled as der=0 states. When the Dyad
# library lands, delete that block and build the POMDP from the compiled
# System via the MTK extension:
#
#   DecisionPOMDP(sys; inputs = [sys.ego.v_ref], dt_decision = DT, alg = Tsit5(),
#                 reward_fn, observe_fn, terminal_fn, actions = ACTIONS, ...)
#
# Everything else in this file (geometry, sensor, reward, priors) stays.
# ──────────────────────────────────────────────────────────────────────────────

using DecisionSystems
using POMDPs, POMDPTools
using OrdinaryDiffEq
using Random

# --- Decision constants -------------------------------------------------------
const DT       = 0.5                       # s per decision block
const ACTIONS  = [:fast, :slow, :stop]
setpoint(a) = a === :fast ? 1.6 : a === :slow ? 0.8 : 0.0

# --- How many scripted movers -------------------------------------------------
# K = 1 is the validated configuration the STATUS.md numbers refer to. K > 1
# adds parallel west→east lanes (SPEC.md §3's stretch goal): the ego must clear
# each lane in turn, and the rack occludes the western approach to all of them.
# Movers get separate lanes rather than sharing one track because the physics has
# no robot-robot interaction (SPEC.md §3) — a convoy on one track would drive
# through itself.
const K_MOVERS = parse(Int, get(ENV, "K_MOVERS", "1"))
const LANE_DY  = 1.6                       # lane spacing [m]
lane_y(k) = (k - 1) * LANE_DY

# --- Floor geometry (Julia-owned; the physics is 1-D per track) ---------------
# Ego track:   (0,-10) → north, position (0, se-10). Lane k crossed at
#              se = SE_CROSS + lane_y(k).
# Mover lane k: (-12,lane_y(k)) → (+12,lane_y(k)), position (sm-12, lane_y(k)).
const SE_CROSS = 10.0
const SM_CROSS = 12.0
const R_COLL   = 0.5                       # collision radius [m]
# goal sits 4 m past the LAST lane the ego has to cross
const S_GOAL   = SE_CROSS + lane_y(K_MOVERS) + 4.0
# Storage rack (axis-aligned) southwest of the crossing — the occluder.
const RACK_X   = (-5.0, -1.2)
const RACK_Y   = (-5.0, -1.2)

ego_xy(s)      = (0.0, s - SE_CROSS)
mover_xy(s, k) = (s - SM_CROSS, lane_y(k))
mover_xy(s)    = mover_xy(s, 1)

# Segment p→q vs axis-aligned rectangle (slab test).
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

# Line of sight from the ego to mover k, past the rack.
visible(se, sm, k) = !seg_hits_rect(ego_xy(se), mover_xy(sm, k), RACK_X, RACK_Y)
visible(se, sm) = visible(se, sm, 1)

# True Euclidean ego↔mover distance. For lane 1 this reduces to the K=1 form
# hypot(se - SE_CROSS, sm - SM_CROSS), since the ego is on x = 0 and the mover on
# y = 0: the two arc lengths happen to be the two Cartesian offsets.
cross_dist(se, sm, k) = hypot(sm - SM_CROSS, (se - SE_CROSS) - lane_y(k))
cross_dist(se, sm) = cross_dist(se, sm, 1)

collided(s) = any(k -> cross_dist(s.se, s.sm[k], k) <= R_COLL + 1e-9, 1:K_MOVERS)

# =============================================================================
# § PHYSICS — the Dyad-compiled Floor system (../dyad/WarehouseRobot.dyad)
# =============================================================================
# Drivetrain, speed controller and track kinematics are all Dyad's now; this
# file keeps only decision-layer concerns (geometry, occlusion, economics).
#
# Two properties of the bridge are load-bearing and easy to break:
#
# 1. `mtkcompile` REORDERS the unknowns. The compiled order is
#    (mover.xi, mover.v_cmd, mover.v, mover.s, ego.xi, ego.v, ego.s,
#    ego.m_payload) — NOT the order SPEC.md lists. Everything below goes
#    through `IU`, a symbolic→position map, so the decision layer keeps its
#    short names (se, ve, xe, mp, sm, vm, xm, vc) and no file depends on the
#    compiled order. `state_from_u` is the only place that reads a raw `u`.
#
# 2. The prototype MUST be built with an explicit operating point and
#    `build_initializeprob = false`. Otherwise MTK attaches an initialization
#    problem that rederives u0 from `Initial(x)` parameters living in `p`; the
#    bridge remakes with a *copy of the prototype's* `p`, so that initialization
#    silently overwrites every u0 the filter passes in. Documented in the Dyad
#    source (component Floor) and verified by its acceptance tests 3 and 5.

using WareHouse
using ModelingToolkit
using SymbolicIndexingInterface: variable_index, setp, getp, parameter_values
using SciMLBase: u_modified!

# For K = 1 this is Dyad's own `Floor`. For K > 1 the same Dyad-authored
# components are composed in Julia with K `ScriptedRobot` instances — SPEC.md §3
# says the pattern scales by adding instances, and this is that, without needing
# a `Floor3` in `generated/` (see STATUS.md: the compiler available here is older
# than the model). The physics is Dyad's either way; only the wiring is Julia's.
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

# short decision-layer name -> position(s) in the compiled unknown vector.
# `mtkcompile` chooses the order, so nothing outside this map may assume one.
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

const PROTO = ODEProblem(SYS,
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

# The ensemble path (filter.jl) and the animation never materialize a bridge
# integrator, so the action's parameter write is replicated here. Under MTK `p`
# is an MTKParameters object, not a Vector, so the write goes through SII.
#
# One parameter object per action, built ONCE. Passing a symbolic pair to remake
# instead (`p = [SYS.ego.v_ref => v]`) re-resolves the symbol on every call and
# costs 346 µs per block — 12× the solve itself, and 7× over SPEC.md §5's 50 µs
# budget. Precomputing brings a block to 29.7 µs. Every parameter other than
# v_ref stays at its prototype default forever, as the bridge requires (§4.3).
#
# These objects are shared read-only across ensemble threads: an event-free ODE
# never writes to `p` during a solve, and the bridge's own integrator path takes
# its own copy (DecisionSystems `_copy_params`).
const P_BY_ACTION = let base = parameter_values(PROTO)
  mk(v) = (p = copy(base); SET_VREF(p, v); p)
  (fast = mk(setpoint(:fast)), slow = mk(setpoint(:slow)), stop = mk(setpoint(:stop)))
end

remake_block(u0, act; tspan = (0.0, DT)) =
  remake(PROTO; u0 = u0, tspan = tspan, p = getfield(P_BY_ACTION, act))

# Steady-state controller integrator at cruise, read from the compiled system's
# own parameters so it cannot drift from the Dyad model's resistance law.
const MOVER_C0, MOVER_C1, MOVER_VEPS, MOVER_KI = let m = MOVERS[1]
  getp(SYS, [m.c0, m.c1, m.v_eps, m.KI])(PROTO)
end

cruise_xi(v) = (MOVER_C0 * tanh(v / MOVER_VEPS) + MOVER_C1 * v) / MOVER_KI

# Stop integration exactly at contact — collision must not be stepped over
# inside a block (rnd/14 F1b safety-callback pattern, as in crack_inspection).
# With K movers the condition is the closest approach over all of them; the root
# the solver finds is the first lane the ego gets too close to.
const COLLISION_CB = ContinuousCallback(terminate!) do u, t, integ
  se = u[IU.se]
  minimum(k -> cross_dist(se, u[IU.sm[k]], k), 1:K_MOVERS) - R_COLL
end

# --- Sensor -------------------------------------------------------------------
# The ego always reads its own odometry (position + speed, tight noise — this
# is what lets the filter infer the hidden payload from acceleration response).
# The mover is read by lidar IF line of sight clears the rack, else a sentinel.
const SIG_SE   = 0.05    # ego position noise [m]
const SIG_VE   = 0.02    # ego speed noise [m/s]
const SIG_SM   = 0.20    # mover position noise when visible [m]
const NO_OBS   = -100.0  # sentinel for "mover not visible"
const P_DETECT = 0.95    # detection probability given line of sight
const FP_DENS  = 0.02    # likelihood floor for a reading an occluded-mover
                         # particle "can't explain" [1/m] — keeps particles
                         # near the visibility boundary alive instead of
                         # zeroing them (hard 0s collapse the filter)

gpdf(x, mu, sig) = exp(-0.5 * ((x - mu) / sig)^2) / (sig * sqrt(2pi))

# One lidar channel per mover; each is independently visible-or-sentinel, so the
# likelihood is the odometry term times a product over movers.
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

# --- Economics ----------------------------------------------------------------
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

# --- Per-episode priors over the hidden quantities ------------------------------
# Payload mass, mover start phase, mover speed command. The mover's start
# phase is drawn through its ARRIVAL TIME at the crossing, concentrated
# around the ego's own unmitigated crossing time (~7 s), so a blind :fast
# policy meets real conflicts (~25% of episodes) — otherwise caution has
# nothing to buy. Mover starts in cruise (controller integrator at steady
# state) so there is no bogus transient.
const VC_LO, VC_HI = 0.5, 1.2

# One draw per mover. Each lane's arrival window is shifted by the extra time the
# ego needs to reach that lane (lane_y(k) metres further at the fast setpoint), so
# every lane is a live conflict rather than only the first one.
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
