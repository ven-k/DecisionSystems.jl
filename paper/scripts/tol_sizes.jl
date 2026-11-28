# One-block state difference against the default tolerances, for several perturbations.
ENV["TOL"] = "default"
include(joinpath(@__DIR__, "..", "stockpf", "run_stockpf.jl"))
const DEF = POMDP_PLAIN
flat(s) = Float64[s.se, s.ve, s.xe, s.mp, s.sm..., s.vm..., s.xm..., s.vc...]
for (label, rt, at) in (("nudge 1.001e-3", 1.001e-3, 1e-6), ("reltol 2e-3", 2e-3, 1e-6),
                        ("tight 1e-10", 1e-10, 1e-12))
  M = with_tolerance(DEF; reltol = rt, abstol = at)
  dse = Float64[]; dall = Float64[]
  for i in 1:200, a in ACTIONS
    s = rand(Xoshiro(SEED + i), initialstate(DEF))
    x = flat(rand(Xoshiro(1), transition(DEF, s, a))); y = flat(rand(Xoshiro(1), transition(M, s, a)))
    push!(dse, abs(x[1] - y[1])); push!(dall, maximum(abs.(x .- y)))
  end
  @printf("%-16s ego position |diff| median %.2e max %.2e;  max over fields median %.2e max %.2e;  identical %d/600\n",
          label, median(dse), maximum(dse), median(dall), maximum(dall), count(==(0), dall))
end
