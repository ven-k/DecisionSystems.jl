# One-block state error of the warehouse at default tolerances, against reltol 1e-10 / abstol 1e-12,
# and the per-transition cost of each, from 200 initial states and all three actions.
ENV["TOL"] = "tight"
include(joinpath(@__DIR__, "..", "stockpf", "run_stockpf.jl"))
const DEF = build_pomdp()
const TGT = POMDP_PLAIN
flat(s) = Float64[s.se, s.ve, s.xe, s.mp, s.sm..., s.vm..., s.xm..., s.vc...]
errs = Float64[]; abserr_se = Float64[]; abserr_sm = Float64[]; term_flip = 0; n = 0
rng = Xoshiro(7)
for i in 1:200, a in ACTIONS
  s = rand(Xoshiro(SEED + i), initialstate(DEF))
  sd = rand(Xoshiro(1), transition(DEF, s, a)); st = rand(Xoshiro(1), transition(TGT, s, a))
  global n += 1
  isterminal(DEF, sd) != isterminal(TGT, st) && (global term_flip += 1)
  push!(errs, maximum(abs.(flat(sd) .- flat(st)) ./ max.(abs.(flat(st)), 1e-3)))
  push!(abserr_se, abs(sd.se - st.se)); push!(abserr_sm, maximum(abs.(sd.sm .- st.sm)))
end
@printf("one block, %d (state, action) pairs: max rel. diff over fields  median %.2e  max %.2e\n", n, median(errs), maximum(errs))
@printf("ego position |diff| [m]: median %.2e  max %.2e;  mover position |diff| [m]: median %.2e  max %.2e\n",
        median(abserr_se), maximum(abserr_se), median(abserr_sm), maximum(abserr_sm))
println("terminal status differs: $term_flip of $n")
function per_call(m, s, a; calls = 2000, batches = 7)
  r = Xoshiro(1); rand(r, transition(m, s, a)); best = Inf
  for _ in 1:batches
    t = @elapsed for _ in 1:calls; rand(r, transition(m, s, a)); end
    best = min(best, t / calls)
  end
  best
end
s = rand(Xoshiro(SEED + 1), initialstate(DEF))
td = per_call(DEF, s, :fast); tt = per_call(TGT, s, :fast)
@printf("per transition (:fast, seed 1 start): default %.1f µs, tight %.1f µs, ratio %.2f\n", 1e6td, 1e6tt, tt / td)
