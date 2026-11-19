# SPEC.md §6 acceptance tests for the WareHouse Dyad model.
#
# Run:  julia +1.12 scripts/acceptance.jl        (from WareHouse/)
# or    include("scripts/acceptance.jl")          (any session)
#
# ── Bridge contract summary (SPEC.md §4, verified by tests 3 & 5) ────────────
# Post-mtkcompile unknowns of Floor (8, names stable; compiler order may vary —
# access symbolically only):
#
#     ego.s   ego.v   ego.xi   ego.m_payload      (se, ve, xe, mp)
#     mover.s mover.v mover.xi mover.v_cmd        (sm, vm, xm, vc)
#
# Tunable parameter: ego.v_ref — the ONLY value written between blocks.
# Hidden per-episode quantities (ego.m_payload, mover.v_cmd) are der=0 states,
# set through u0 (SPEC §4.2). Their zero-default rate parameters
# (ego.mdot_payload, mover.vdot_cmd) exist only to keep them in u — leave at 0.
#
# ── Prototype-problem rule (load-bearing) ────────────────────────────────────
# Build the prototype WITHOUT an initialization problem:
#
#     prob = ODEProblem(sys, op, (0.0, 0.5); build_initializeprob = false)
#
# `ODEProblem(sys, [], tspan)` builds too (§4.4), but attaches MTK
# initialization that rederives u0 from Initial(x) parameters stored in `p` —
# so the bridge's `remake(prob; u0, p = copy(prob.p))` would silently reset u0
# to the prototype's initial values. With build_initializeprob = false, u0
# flows through remake and init() verbatim.
# ──────────────────────────────────────────────────────────────────────────────

import Pkg
Pkg.activate(joinpath(@__DIR__, ".."))

using WareHouse
using ModelingToolkit
using OrdinaryDiffEqTsit5
import SciMLBase
using SciMLBase: remake, solve, init, step!
using SymbolicIndexingInterface: setp, getu, setu
using DyadInterface: symbolic_container

const RESULTS = Pair{String, Bool}[]
check(name, ok) = (push!(RESULTS, name => ok); println(ok ? "  PASS " : "  FAIL ", name); flush(stdout))

# ═════ Systems and bridge-compatible prototypes ═══════════════════════════════
@named floor = WareHouse.Floor()
fsys = mtkcompile(floor)

fop = [fsys.ego.s => 0.0, fsys.ego.v => 0.0, fsys.ego.xi => 0.0, fsys.ego.m_payload => 0.0,
       fsys.mover.s => 0.0, fsys.mover.v => 0.0, fsys.mover.xi => 0.0, fsys.mover.v_cmd => 0.9]
fprob = ODEProblem(fsys, fop, (0.0, 0.5); build_initializeprob = false)

set_ego_vref! = setp(fsys, fsys.ego.v_ref)
set_hidden    = setu(fprob, [fsys.ego.m_payload, fsys.mover.v_cmd])
get_ego       = getu(fprob, [fsys.ego.s, fsys.ego.v])

"remake the Floor prototype the way the DecisionSystems bridge does."
function bridge_remake(; u0 = copy(fprob.u0), tspan = (0.0, 0.5), vref = 0.0)
    pr = remake(fprob; u0, p = copy(fprob.p), tspan)
    set_ego_vref!(pr, vref)
    pr
end

solve6(pr; kw...) = solve(pr, Tsit5(); reltol = 1e-6, abstol = 1e-6, kw...)

# ═════ 1. Speed tracking (§6.1) ═══════════════════════════════════════════════
println("\n[1/5] Speed tracking: rest → v_ref = 1.6, empty")
let r = WareHouse.EgoSpeedTracking(), sol = r.sol, m = symbolic_container(r)
    ts = 0.0:0.005:3.0
    vs = [sol(t, idxs = m.v) for t in ts]
    inband = [all(abs.(vs[j:end] .- 1.6) .<= 0.08) for j in eachindex(vs)]
    t_settle = ts[findfirst(inband)]
    vlate = vs[ts .>= 2.0]
    ripple = maximum(vlate) - minimum(vlate)
    vterm_max = maximum(abs, [sol(t, idxs = m.v_term) for t in ts])
    println("  settle(5%) = $(t_settle) s, ripple[2,3]s = $(round(ripple, sigdigits=2)), max|v_term| = $(round(vterm_max, digits=1)) V")
    check("settle ≤ 1.5 s", t_settle <= 1.5)
    check("holds 1.6 within 5%", all(abs.(vlate .- 1.6) .<= 0.08))
    check("no limit cycle (ripple < 0.01 m/s)", ripple < 0.01)
    check("terminal voltage within 48 V bus", vterm_max <= 48.0)
end

# ═════ 2. Braking distance sweep (§6.2) ═══════════════════════════════════════
println("\n[2/5] Braking sweep: cruise at 1.6 → v_ref = 0")
let i_mp = findfirst(isequal(fsys.ego.m_payload), unknowns(fsys)),
    get_vs = getu(fprob, [fsys.ego.v, fsys.ego.s])

    function stop_distance(mp)
        pa = bridge_remake(tspan = (0.0, 10.0), vref = 1.6)
        pa.u0[i_mp] = mp
        sa = solve6(pa)
        pb = bridge_remake(u0 = copy(sa.u[end]), tspan = (0.0, 8.0), vref = 0.0)
        sb = solve6(pb; saveat = 0.0005)
        vs = sb[fsys.ego.v]; ss = sb[fsys.ego.s]
        k = findfirst(<(0.01), vs)
        ss[k] - ss[1]
    end

    ds = [stop_distance(mp) for mp in (0.0, 30.0, 45.0, 60.0, 90.0)]
    println("  payloads 0/30/45/60/90 kg → ", join(round.(ds, digits = 3), " / "), " m")
    check("monotone in payload", issorted(ds))
    check("empty in 0.6–1.0 m", 0.6 <= ds[1] <= 1.0)
    check("90 kg in 1.7–2.4 m", 1.7 <= ds[end] <= 2.4)

    # cross-check the Dyad analysis used for the talk slide
    r_e = WareHouse.EgoBrakingEmpty()
    d_e = maximum(r_e.sol[symbolic_container(r_e).s])
    check("EgoBrakingEmpty analysis agrees (±0.05 m)", abs(d_e - ds[1]) < 0.05)
end

# ═════ 3. Hidden-state contract (§6.3) ════════════════════════════════════════
println("\n[3/5] Hidden states via u0, p untouched")
let
    function accel_probe(mp, vc)
        pr = bridge_remake(tspan = (0.0, 1.0), vref = 1.6)
        set_hidden(pr, [mp, vc])
        s = solve6(pr; save_everystep = false)
        (ego_v = s[fsys.ego.v][end], mover_s = s[fsys.mover.s][end])
    end
    a = accel_probe(0.0, 0.9)
    b = accel_probe(90.0, 0.9)
    c = accel_probe(0.0, 1.2)
    println("  t=1 s: ego.v $(round(a.ego_v, digits=3)) (0 kg) vs $(round(b.ego_v, digits=3)) (90 kg); ",
            "mover.s $(round(a.mover_s, digits=3)) (0.9) vs $(round(c.mover_s, digits=3)) (1.2)")
    check("m_payload changes acceleration response", abs(a.ego_v - b.ego_v) > 0.3)
    check("v_cmd changes mover trajectory", abs(c.mover_s - a.mover_s) > 0.05)
    check("prototype p untouched (ego.v_ref default)", fprob.ps[fsys.ego.v_ref] == 0.0)
end

# ═════ 4. Performance (§6.4) ══════════════════════════════════════════════════
println("\n[4/5] Performance: 0.5 s block, Tsit5, reltol 1e-6")
let set_ego = setu(fprob, [fsys.ego.v, fsys.ego.xi])
    # Blocks start either from rest or mid-cruise. Cruise states carry the
    # controller integrator at its matching steady state — as any state produced
    # by a previous integration does (fabricated v>0 with xi=0 is a state the
    # bridge never emits and can cost one initial-dt rejection).
    resist(v) = 4.0 * tanh(v / 0.05) + 8.0 * v
    rejects = Int[]
    for vref in (0.0, 0.8, 1.6), mp in (0.0, 90.0), v0 in (0.0, 1.6)
        pr = bridge_remake(vref = vref)
        set_hidden(pr, [mp, 0.9])
        set_ego(pr, [v0, resist(v0) / 200.0])
        s = solve6(pr; save_everystep = false)
        push!(rejects, s.stats.nreject)
        s.retcode == SciMLBase.ReturnCode.Success || push!(rejects, 999)
    end
    check("no step rejections across v_ref × payload envelope", all(==(0), rejects))

    pr = bridge_remake(vref = 1.6)
    solve6(pr; save_everystep = false)                      # warmup
    tmin = minimum((@elapsed solve6(pr; save_everystep = false)) for _ in 1:1000)
    tfull = minimum((@elapsed solve6(bridge_remake(vref = 1.6); save_everystep = false)) for _ in 1:1000)
    println("  solve $(round(tmin*1e6, digits=1)) µs, remake+solve $(round(tfull*1e6, digits=1)) µs")
    flush(stdout)
    check("block solve ≲ 50 µs", tmin <= 50e-6)
end

# ═════ 5. Round-trip readiness (§6.5) ═════════════════════════════════════════
println("\n[5/5] u ↔ symbolic state round-trip")
let syms = [fsys.ego.s, fsys.ego.v, fsys.ego.xi, fsys.ego.m_payload,
            fsys.mover.s, fsys.mover.v, fsys.mover.xi, fsys.mover.v_cmd],
    get_state = getu(fprob, syms), set_state = setu(fprob, syms)

    pr = bridge_remake(vref = 1.6)
    set_hidden(pr, [37.5, 1.05])
    integ = init(pr, Tsit5(); reltol = 1e-6, abstol = 1e-6, save_everystep = false)
    step!(integ, 0.5, true)
    u0_rebuilt = copy(fprob.u0)
    set_state(u0_rebuilt, get_state(integ))
    check("u0 rebuilt symbolically == integ.u (exact)", u0_rebuilt == integ.u)
    check("hidden states survive init+step (37.5, 1.05)",
          get_state(integ)[4] == 37.5 && get_state(integ)[8] == 1.05)
end

# ═════ Summary ════════════════════════════════════════════════════════════════
npass = count(last, RESULTS)
println("\n", npass, "/", length(RESULTS), " checks passed",
        npass == length(RESULTS) ? " — all SPEC.md §6 acceptance tests PASS" : " — FAILURES above")
npass == length(RESULTS) || exit(1)
