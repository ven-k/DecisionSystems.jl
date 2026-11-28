using DecisionSystems, OrdinaryDiffEq, POMDPs, POMDPTools, Random, Statistics
import SciMLBase
import ModelingToolkit as MTK
using ModelingToolkit: t_nounits as t, D_nounits as D

include(joinpath(@__DIR__, "..", "..", "WareHouse", "warehouse_robots", "model.jl"))

const RNG = Xoshiro(1)

function bench_transition(m, s, a; n, batches=9)
  for _ in 1:50
    rand(RNG, POMDPs.transition(m, s, a))             # warmup / compile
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

function bench_propagate(m, states, a; n, batches=9)
  for _ in 1:20
    propagate(m, states, a; rng=Xoshiro(0))
  end
  per_particle = Float64[]
  for _ in 1:batches
    t0 = time_ns()
    for _ in 1:n
      propagate(m, states, a; rng=Xoshiro(0))
    end
    push!(per_particle, (time_ns() - t0) / (n * length(states)))
  end
  GC.gc()
  allocs = @allocated propagate(m, states, a; rng=Xoshiro(0))
  (; tmin=minimum(per_particle), tmed=median(per_particle), allocs=allocs / length(states))
end

fmt_us(ns) = string(round(ns / 1000, digits=2), " µs")
row(name, r) = println("| ", rpad(name, 44), " | ", rpad(fmt_us(r.tmin), 10), " | ",
                       rpad(fmt_us(r.tmed), 10), " | ", round(Int, r.allocs), " |")
header(title) = (println("\n### ", title); println("| variant | min | median | bytes/transition |");
                 println("|---|---|---|---|"))

println("Julia ", VERSION, ", threads = ", Threads.nthreads(), ", K_MOVERS = ", K_MOVERS)
println("SciMLBase ", pkgversion(SciMLBase), ", ModelingToolkit ", pkgversion(MTK),
        ", OrdinaryDiffEq ", pkgversion(OrdinaryDiffEq))

const PLAIN = build_pomdp()
mk_pooled(n) = DecisionPOMDP(model=PLAIN.model, actions=ACTIONS, discount=DISCOUNT,
                             initialstate=INITIAL_STATE, pool=n)
const POOL1 = mk_pooled(1)
const POOLN = mk_pooled(Threads.nthreads())

s_wh = rand(Xoshiro(7), POMDPs.initialstate(PLAIN))
header("Warehouse, one transition (a = :fast) from a seeded initial state")
row("unpooled (remake + init)", bench_transition(PLAIN, s_wh, :fast; n=3000))
row("pool=1 (reinit! + MTKParameters restore)", bench_transition(POOL1, s_wh, :fast; n=3000))

particles = [rand(Xoshiro(i), POMDPs.initialstate(PLAIN)) for i in 1:60]
header("Warehouse, propagate over 60 particles (per particle, a = :fast)")
row("unpooled, $(Threads.nthreads()) threads", bench_propagate(PLAIN, particles, :fast; n=100))
row("pool=$(Threads.nthreads()), $(Threads.nthreads()) threads",
    bench_propagate(POOLN, particles, :fast; n=100))

let integ = take!(POOL1.pool.channel)
  try
    p0 = PLAIN.model.prob.p
    SET_VREF(integ, 1.6)
    DecisionSystems._restore_params!(integ, p0)
    integ.p == p0 || error("restore did not reproduce the template")
    ns = minimum(begin
      t0 = time_ns()
      for _ in 1:100_000
        DecisionSystems._restore_params!(integ, p0)
      end
      (time_ns() - t0) / 100_000
    end for _ in 1:5)
    println("\nMTKParameters restore on the warehouse object: ", round(ns, digits=1),
            " ns, ", @allocated(DecisionSystems._restore_params!(integ, p0)), " bytes; ",
            "tunable = ", length(p0.tunable), ", initials = ", length(p0.initials),
            ", discrete/constant/nonnumeric buffers = ",
            (length(p0.discrete), length(p0.constant), length(p0.nonnumeric)))
    ns_setp = minimum(begin
      t0 = time_ns()
      for _ in 1:100_000
        SET_VREF(integ, 0.0)
      end
      (time_ns() - t0) / 100_000
    end for _ in 1:5)
    println("one compiled setp write (the inputs-only alternative): ", round(ns_setp, digits=1), " ns")
    DecisionSystems._restore_params!(integ, p0)
  finally
    put!(POOL1.pool.channel, integ)
  end
end

let rng = Xoshiro(42), mism = 0, total = 0, terminal = 0
  for _ in 1:50
    s = rand(rng, POMDPs.initialstate(PLAIN))
    for _ in 1:3
      a = rand(rng, ACTIONS)
      sp_plain = rand(Xoshiro(0), POMDPs.transition(PLAIN, s, a))
      sp_pool1 = rand(Xoshiro(0), POMDPs.transition(POOL1, s, a))
      sp_pooln = rand(Xoshiro(0), POMDPs.transition(POOLN, s, a))
      total += 1
      (sp_pool1 == sp_plain && sp_pooln == sp_plain) || (mism += 1)
      POMDPs.isterminal(PLAIN, sp_plain) && (terminal += 1)
      s = sp_plain
    end
  end
  out_plain = propagate(PLAIN, particles, :slow; rng=Xoshiro(3))
  out_pool = propagate(POOLN, particles, :slow; rng=Xoshiro(3))
  println("\nbitwise check: ", total - mism, "/", total,
          " pooled transitions identical to unpooled (", terminal, " reached a terminal state); ",
          "propagate pooled == unpooled: ", out_plain == out_pool)
  mism == 0 || error("pooled trajectories differ from unpooled ones")
end

MTK.@variables h(t)=5.0 sensor(t)
MTK.@parameters inflow=1.0 k=0.5
mtk_sys = MTK.mtkcompile(MTK.System(
  [D(h) ~ inflow - k * sqrt(max(h, 0)), sensor ~ h + 0.1], t; name=:mtk_tank))
mtk_tank(; kw...) = DecisionMDP(mtk_sys;
  inputs=[mtk_sys.inflow], dt_decision=1.0, alg=Tsit5(),
  reward_fn=(s, a, sp) -> -abs(sp.h - 10.0), observed=[mtk_sys.sensor],
  actions=[0.0, 1.0, 2.0], discount=0.95,
  initialstate=Deterministic((h=5.0, sensor=5.1)), kw...)

s_tank = (h=5.0, sensor=5.1)
header("MTK tank fixture, one transition (a = 1.0)")
row("unpooled (remake + init)", bench_transition(mtk_tank(), s_tank, 1.0; n=5000))
row("pool=1 (reinit! + MTKParameters restore)", bench_transition(mtk_tank(pool=1), s_tank, 1.0; n=5000))
