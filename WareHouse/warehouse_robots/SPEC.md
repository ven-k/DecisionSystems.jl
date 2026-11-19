# Warehouse robots at an occluded crossing — Dyad model specification

Spec for DyadAgent. Deliverable: Dyad components in this project's `dyad/`
directory (the enclosing `WareHouse` Dyad Studio project — models compile
into `generated/` and load as the `WareHouse` Julia package) modeling
warehouse robots (differential-drive AMRs reduced to their longitudinal
dynamics) moving on fixed floor tracks. The compiled model is consumed by
DecisionSystems.jl (the repo one level up) as the transition dynamics of a
POMDP: an ego robot must cross an intersection where a blocker occludes its
view of cross-traffic, and decide each 0.5 s block whether to go fast, go
slow, or brake. A belief-space planner is compared against fixed-speed-limit
baselines for a conference talk.

Division of labor — **everything physical is Dyad; everything decisional is
Julia** (`WareHouse/warehouse_robots/`, next to this file):

| Dyad (this spec) | Julia decision layer (not your problem) |
|---|---|
| Robot drivetrain: motor, drivetrain, longitudinal dynamics, speed controller | Track→(x,y) geometry, blocker rectangles, line-of-sight test |
| Track-position kinematics (`der(s) = v`) | Observation model (noisy reading when visible, sentinel when occluded) |
| Floor system composing N robot instances | Particle filter, belief-space planner, baselines, reward |
| Braking physics (motor-limited, payload-dependent) | Collision detection (`ContinuousCallback` on the compiled problem) |

The talk's claim is "the physics model is real, componentized, and
load-bearing" — so prefer honest components (electrical motor + mechanical
drivetrain from the Dyad standard library) over a fitted first-order lag,
wherever that does not violate the numerical requirements in §5.

## 1. Scenario the model must support (context, not deliverable)

A flat floor, units SI throughout. Robots move along fixed 1-D tracks
(arc-length coordinate `s`, meters); the decision layer maps `s` to floor
coordinates. v1 has two straight perpendicular tracks crossing once: the ego
robot travels south→north, one scripted robot travels west→east, and a
blocker (storage rack) in the southwest quadrant hides the scripted robot
from the ego's sensor until late in the approach. The ego's speed setpoint is
changed every `dt = 0.5 s` by the planner; the scripted robot drives at a
constant setpoint drawn once per episode. Collision = the two robots
simultaneously within ~0.5 m of the crossing; this ends the episode
catastrophically.

The physics must create the dilemma: **at the fast setpoint with a heavy
payload, the ego cannot stop between the point where the cross-traffic
becomes visible and the crossing.** Slowing down buys visibility distance —
that trade-off is the whole demo.

## 2. Deliverable A — `Robot` component

One robot's longitudinal dynamics along its track. Required behavior, from
input to motion:

1. **Input**: speed setpoint `v_ref` [m/s]. For the ego this is a *tunable
   parameter* (the decision layer writes it between integrations, see §4.3);
   for scripted robots it is a hidden constant state (§4.2). Suggest a causal
   `RealInput` connector so both wirings are possible.
2. **Speed controller**: PI, output saturated at the motor's voltage/torque
   limit. `v_ref = 0` therefore commands *braking through the motor at the
   torque limit* — there is no separate brake; stopping distance emerges from
   the physics. Use smooth saturation (e.g. `tanh`-shaped) rather than a hard
   clamp if the hard clamp causes adaptive-step chatter.
3. **Motor + drivetrain**: DC motor (armature resistance + EMF; inductance
   only if it keeps the system non-stiff — omitting it is acceptable and
   preferred, see §5), gear ratio, wheel radius, converting motor torque to a
   traction force. Standard-library electrical/rotational components
   preferred over hand-written equations where they fit.
4. **Longitudinal dynamics**: `(m_chassis + m_payload) * der(v) = F_traction
   − F_resist`, with rolling/drag resistance **smooth in `v`** (e.g.
   `c0*tanh(v/0.05) + c1*v`; no Coulomb discontinuity, no ideal-friction
   events).
5. **Position**: `der(s) = v`.
6. **Payload mass `m_payload` must be a variable with `der(m_payload) = 0`,
   not a structural parameter** (§4.2 explains why). It must therefore enter
   the momentum equation as a variable — the stdlib translational `Mass`
   (parameter mass) cannot be used for this term as-is.

Suggested nominal parameters (adjust freely for internal consistency; the
acceptance tests in §6 are the actual contract):

| quantity | value |
|---|---|
| chassis mass `m_chassis` | 60 kg |
| payload `m_payload` | 0–90 kg (default 0; set per episode from Julia) |
| top speed | ≥ 1.8 m/s |
| wheel radius | 0.08 m |
| gear ratio | 15:1 |
| traction force limit (from motor torque limit) | ≈ 100 N at the wheel |
| supply voltage | 48 V |

With these numbers, braking from 1.6 m/s gives ≈ 0.8 m (empty) to ≈ 2.0 m
(90 kg) stopping distance — that ~2.5× payload-driven spread is the design
target, and the geometry will be tuned around it.

## 3. Deliverable B — `Floor` system

A system composing robot instances; v1 needs:

- `ego :: Robot` — `v_ref` exposed as a tunable parameter.
- `mover :: Robot` (scripted) — `v_ref` driven by a hidden constant state
  (call it `mover.v_cmd`, `der(mover.v_cmd) = 0`, default 0.9).

The composition pattern must scale to K scripted robots by adding instances
(a K=3 variant is a stretch goal, not required for v1). No interaction
physics between robots — they are dynamically independent; collision is a
*detection* problem handled by the decision layer via a callback on their
positions. No blocker/occlusion in the Dyad model — that is sensor geometry,
owned by Julia.

## 4. Hard interface requirements (the bridge contract)

DecisionSystems.jl drives the compiled model like this, once per decision
block (see `src/simulate_step.jl` in this repo):

```julia
prob = remake(prototype_prob; u0, tspan = (0.0, 0.5), p = copy(prototype_prob.p))
integ = init(prob, Tsit5(); save_everystep = false, callback = collision_cb)
apply_action!(integ, a)     # writes ego v_ref via a parameter setter
step!(integ, 0.5, true)
```

Consequences:

### 4.1 The decision state is exactly `u`

Everything that differs between two Monte-Carlo particles or two episodes
**must live in the unknowns vector `u`**, because only `u0` varies across
`remake` calls. The full unknown set (positions, speeds, controller
integrator states, and the hidden constants below) round-trips through the
decision layer every block; DecisionSystems verifies the round-trip law
`state_to_u0(state_from_integrator(integ)) == integ.u` at construction.

### 4.2 Hidden per-episode quantities are `der = 0` states

Parameters are frozen at prototype values by the `remake(...; p = copy(prob.p))`
above. Therefore these must be **states with zero derivative**, settable
through `u0`:

- `ego.m_payload` — hidden payload; the planner infers it from the ego's own
  acceleration response.
- `mover.v_cmd` — the scripted robot's constant speed command; hidden while
  the mover is occluded.

(This is the same smuggling pattern as the hidden material rate in
`examples/crack_inspection/model.jl`, u[2]. First-class hidden parameters are
on the DecisionSystems roadmap; until then this is a hard requirement.)

### 4.3 The ego setpoint is one tunable parameter

`ego.v_ref` is the only quantity written between `init` and `step!`, via
SymbolicIndexingInterface (`setp`/`setu`) — it must be a scalar tunable
parameter with a stable, documented name. Everything else in `p` stays at
defaults forever.

### 4.4 Naming, defaults, types

- Document the exact post-`structural_simplify` unknown names for: ego `s`,
  `v`, controller state(s), `m_payload`; mover `s`, `v`, controller state(s),
  `v_cmd`. The decision layer accesses them only symbolically (`getu`/`setu`),
  so ordering may be whatever the compiler chooses — but names must be stable.
- Every unknown and parameter has a numeric default; `ODEProblem(sys, [],
  (0.0, 0.5))` must build with no extra arguments.
- Plain `Float64` end to end; no unitful types in the generated code; time
  starts at 0 every block (dynamics must be time-invariant).

## 5. Numerical requirements

The planner solves ~10⁴–10⁵ half-second blocks per decision and pushes
50-particle ensembles through `EnsembleProblem`, so:

- **Non-stiff**: target `Tsit5()` at `reltol = 1e-6`. If motor inductance or
  controller gains make it stiff, drop the inductance / retune — an explicit
  solver is worth more to this demo than electrical fidelity.
- **Event-free and smooth**: no events in the Dyad model in v1 (the only
  callback is the Julia-side collision `ContinuousCallback`); all
  nonlinearities C¹-smooth where feasible.
- **Small**: aim ≤ 4 unknowns per robot after `structural_simplify` (s, v,
  controller integrator, hidden constant).
- **Budget**: one 0.5 s block solve ≲ 50 µs after warmup on one core.

## 6. Acceptance tests (the actual contract)

Deliver these as runnable analyses/scripts with the library:

1. **Speed tracking**: from rest with `v_ref = 1.6`, empty: reach and hold
   1.6 m/s within 5% in ≤ 1.5 s, no visible limit cycle.
2. **Braking distance sweep** (this doubles as a talk slide): from steady
   1.6 m/s, command `v_ref = 0`; stopping distance monotone in payload,
   ≈ 0.6–1.0 m empty and ≈ 1.7–2.4 m at 90 kg.
3. **Hidden-state contract**: build the `ODEProblem`, `remake` it with a
   modified `u0` entry for `m_payload` and `mover.v_cmd`, and show both take
   effect (different braking distance / different mover speed) with `p`
   untouched.
4. **Performance**: a 0.5 s block with `Tsit5()`, `reltol = 1e-6`,
   `save_everystep = false` solves in ≲ 50 µs after warmup, and integrator
   stats show no step rejections from saturation/friction chatter at any
   `v_ref ∈ {0.0, 0.8, 1.6}` × payload ∈ {0, 90}.
5. **Round-trip readiness**: for the Floor system, read the full unknown
   vector at `t = 0.5`, rebuild a `u0` from it symbolically, and confirm it
   reproduces `integ.u` exactly (this is what DecisionSystems' construction
   probe will assert).

## 7. Out of scope for the Dyad model

Occlusion/line-of-sight, observation noise, rewards, collision handling,
particle filter, planner, baselines, plotting/animation — all live in
`WareHouse/warehouse_robots/` on the Julia side and consume the compiled
system read-only.
