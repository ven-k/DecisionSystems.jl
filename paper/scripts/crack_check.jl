include(joinpath(@__DIR__, "..", "..", "examples", "crack_inspection", "model.jl"))
using Printf, Statistics

G(a) = pi^(-1.5) * (-2a^(-0.5) - 2a^1.5 / W_SECT^2 + (6 / 7) * a^3.5 / W_SECT^4 - (2 / 11) * a^5.5 / W_SECT^6)
function closed_form(a0, C; N = DN_BLOCK)
  @assert isapprox(N / N_MISSION, round(N / N_MISSION))    # whole load periods only
  rhs = C * DSIGMA_0^3 * N * (1 + 1.5 * LOAD_AMP^2)
  lo, hi = a0, A_CRIT
  G(hi) - G(a0) < rhs && return Inf                         # ruptures within the block
  for _ in 1:200
    mid = (lo + hi) / 2
    G(mid) - G(a0) < rhs ? (lo = mid) : (hi = mid)
  end
  (lo + hi) / 2
end

pomdp = build_pomdp()
println("== closed form vs one transition (:run, one block of $(Int(DN_BLOCK)) cycles)")
@printf("%10s %10s %16s %16s %10s\n", "a0 [m]", "C", "package a1", "closed form a1", "rel. diff")
for (a0, C) in [(1e-3, 1e-11), (1e-3, 3e-11), (5e-3, 1e-11), (1e-2, 1e-11), (2e-2, 5e-12)]
  sp = rand(Xoshiro(1), transition(pomdp, (a = a0, C = C), :run))
  cf = closed_form(a0, C)
  @printf("%10.4g %10.3g %16.10g %16.10g %10.2e\n", a0, C, sp.a, cf, abs(sp.a - cf) / cf)
end

pm = pomdp.model
tight = DecisionPOMDP(model = PhysicsModel(prob = pm.prob, alg = pm.alg, dt_decision = pm.dt_decision,
    state_to_u0 = pm.state_to_u0, state_from_integrator = pm.state_from_integrator,
    apply_action! = pm.apply_action!, observe_fn = pm.observe_fn, reward_fn = pm.reward_fn,
    terminal_fn = pm.terminal_fn,
    integrator_kwargs = (callback = RUPTURE_CB, reltol = 1e-10, abstol = 1e-14)),
  actions = [:run, :inspect, :repair], discount = DISCOUNT, initialstate = INITIAL_STATE)
println("\n== the same at reltol 1e-10, abstol 1e-14")
@printf("%10s %10s %16s %16s %10s\n", "a0 [m]", "C", "package a1", "closed form a1", "rel. diff")
for (a0, C) in [(1e-3, 1e-11), (1e-3, 3e-11), (5e-3, 1e-11), (1e-2, 1e-11), (2e-2, 5e-12)]
  sp = rand(Xoshiro(1), transition(tight, (a = a0, C = C), :run))
  cf = closed_form(a0, C)
  @printf("%10.4g %10.3g %16.10g %16.10g %10.2e\n", a0, C, sp.a, cf, abs(sp.a - cf) / cf)
end

function per_call(m, s, a; calls = 5000, batches = 9)
  rng = Xoshiro(1)
  rand(rng, transition(m, s, a))                            # warm up
  best = Inf
  for _ in 1:batches
    t = @elapsed for _ in 1:calls
      rand(rng, transition(m, s, a))
    end
    best = min(best, t / calls)
  end
  bytes = @allocated rand(rng, transition(m, s, a))
  best, bytes
end

pooled = DecisionPOMDP(model = pomdp.model, actions = [:run, :inspect, :repair], discount = DISCOUNT,
                       initialstate = INITIAL_STATE, pool = 1)
s = (a = 5e-3, C = 1e-11)
@assert rand(Xoshiro(1), transition(pomdp, s, :run)) == rand(Xoshiro(1), transition(pooled, s, :run))
tu, bu = per_call(pomdp, s, :run)
tp, bp = per_call(pooled, s, :run)
println("\n== pool ratio, crack model, one :run transition from a = 5 mm (min over 9 batches of 5000 calls)")
@printf("unpooled %.2f µs (%d B)   pooled %.2f µs (%d B)   ratio %.2f   pooled == unpooled: true\n",
        1e6tu, bu, 1e6tp, bp, tu / tp)
println("versions: DecisionSystems ", pkgversion(DecisionSystems), ", OrdinaryDiffEq ", pkgversion(OrdinaryDiffEq),
        ", Julia ", VERSION, ", threads ", Threads.nthreads())
