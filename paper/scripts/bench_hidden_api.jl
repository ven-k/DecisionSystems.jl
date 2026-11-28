using DecisionSystems, OrdinaryDiffEq, POMDPs, POMDPTools, Random, Statistics
import SciMLBase
import ModelingToolkit as MTK
using ModelingToolkit: t_nounits as t, D_nounits as D

const RNG = Xoshiro(1)

function bench_transition(m, s, a; n, batches=9)
  for _ in 1:50
    rand(RNG, POMDPs.transition(m, s, a))
  end
  per_call = Float64[]
  for _ in 1:batches
    t0 = time_ns()
    for _ in 1:n
      rand(RNG, POMDPs.transition(m, s, a))
    end
    push!(per_call, (time_ns() - t0) / n)
  end
  GC.gc()
  allocs = @allocated rand(RNG, POMDPs.transition(m, s, a))
  (; tmin=minimum(per_call), tmed=median(per_call), allocs)
end

fmt_us(ns) = string(round(ns / 1000, digits=2), " µs")
row(name, r) = println("| ", rpad(name, 52), " | ", rpad(fmt_us(r.tmin), 10), " | ",
                       rpad(fmt_us(r.tmed), 10), " | ", round(Int, r.allocs), " |")
header(title) = (println("\n### ", title); println("| variant | min | median | bytes/transition |");
                 println("|---|---|---|---|"))

println("Julia ", VERSION, ", threads = ", Threads.nthreads())
println("SciMLBase ", pkgversion(SciMLBase), ", ModelingToolkit ", pkgversion(MTK),
        ", OrdinaryDiffEq ", pkgversion(OrdinaryDiffEq))

MTK.@variables h(t)=5.0 k(t)=0.5
MTK.@parameters inflow=1.0 kdot=0.0
zr_sys = MTK.mtkcompile(MTK.System([D(h) ~ inflow - k * sqrt(max(h, 0)), D(k) ~ kdot], t; name=:zr))
zr_keys = Tuple(MTK.getname.(MTK.unknowns(zr_sys)))
zr_state(; h, k) = NamedTuple{zr_keys}((h=h, k=k))
zr_mdp(; kw...) = DecisionMDP(zr_sys;
  inputs=[zr_sys.inflow], dt_decision=1.0, alg=Tsit5(), reward_fn=(s, a, sp) -> 0.0,
  actions=[0.0, 1.0, 2.0], discount=0.95, initialstate=Deterministic(zr_state(h=5.0, k=0.5)),
  op=[zr_sys.h => 5.0, zr_sys.k => 0.5], kw...)

MTK.@variables hh(t)=5.0
MTK.@parameters inflow_h=1.0 k_h=0.5
hp_sys = MTK.mtkcompile(MTK.System([D(hh) ~ inflow_h - k_h * sqrt(max(hh, 0))], t; name=:hp))
hp_mdp(; kw...) = DecisionMDP(hp_sys;
  inputs=[hp_sys.inflow_h], hidden=[hp_sys.k_h], dt_decision=1.0, alg=Tsit5(), reward_fn=(s, a, sp) -> 0.0,
  actions=[0.0, 1.0, 2.0], discount=0.95, initialstate=Deterministic((hh=5.0, k_h=0.5)),
  op=[hp_sys.hh => 5.0], kw...)

println("unknowns: der = 0 form ", length(MTK.unknowns(zr_sys)), " (", join(string.(MTK.unknowns(zr_sys)), ", "),
        "); hidden= form ", length(MTK.unknowns(hp_sys)), " (", join(string.(MTK.unknowns(hp_sys)), ", "), ")")

s_zr = zr_state(h=5.0, k=0.3)
s_hp = (hh=5.0, k_h=0.3)
a = 1.0

let z = rand(RNG, POMDPs.transition(zr_mdp(build_initializeprob=false), s_zr, a)),
    p = rand(RNG, POMDPs.transition(hp_mdp(build_initializeprob=false), s_hp, a))
  println("h after one block, k = 0.3, a = 1.0: der = 0 ", z.h, ", hidden= ", p.hh,
          ", rel. diff ", abs(z.h - p.hh) / p.hh)
end

header("Tank, one transition (k = 0.3, a = 1.0), prototype with build_initializeprob = false")
row("der = 0 (2 unknowns), unpooled (remake + init)", bench_transition(zr_mdp(build_initializeprob=false), s_zr, a; n=5000))
row("der = 0 (2 unknowns), pool=1 (reinit!)", bench_transition(zr_mdp(build_initializeprob=false, pool=1), s_zr, a; n=5000))
row("hidden= (1 unknown), unpooled (remake + init)", bench_transition(hp_mdp(build_initializeprob=false), s_hp, a; n=5000))
row("hidden= (1 unknown), pool=1 (reinit! + apply_state!)", bench_transition(hp_mdp(build_initializeprob=false, pool=1), s_hp, a; n=5000))

header("Same, prototype with the initializeprob attached (default ODEProblem)")
row("der = 0 (2 unknowns), unpooled", bench_transition(zr_mdp(), s_zr, a; n=5000))
row("der = 0 (2 unknowns), pool=1", bench_transition(zr_mdp(pool=1), s_zr, a; n=5000))
row("hidden= (1 unknown), unpooled", bench_transition(hp_mdp(), s_hp, a; n=5000))
row("hidden= (1 unknown), pool=1", bench_transition(hp_mdp(pool=1), s_hp, a; n=5000))

let m = hp_mdp(build_initializeprob=false, pool=1), integ = take!(m.pool.channel)
  try
    w = m.model.apply_state!
    w(integ, s_hp)
    ns = minimum(begin
      t0 = time_ns()
      for _ in 1:100_000
        w(integ, s_hp)
      end
      (time_ns() - t0) / 100_000
    end for _ in 1:5)
    println("\napply_state! (compiled setp of one hidden parameter): ", round(ns, digits=1), " ns, ",
            @allocated(w(integ, s_hp)), " bytes")
  finally
    put!(m.pool.channel, integ)
  end
end
