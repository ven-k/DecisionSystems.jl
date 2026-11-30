using LinearAlgebra
BLAS.set_num_threads(1)
include(joinpath(@__DIR__, "..", "run_stockpf.jl"))
@assert VERSION == v"1.12.6" && K_MOVERS == 8 && N_UNKNOWNS == length(PROTO.u0) == 36
@assert Threads.nthreads() == 1 && N_PARTICLES == 60 && TOL == "default"
# Exclude first-use Julia compilation from measured decisions in both policies.
for policy in ("slow-zone", "pf-pomcpow-pool")
    run_episode(policy, 0)
end
target = ARGS[1]
ispath(target) && error("Output already exists: $target")
open(target, "w") do io
    println(io, join(COLS, ","))
    for seed_index in parse.(Int, ARGS[2:end])
        for policy in ("slow-zone", "pf-pomcpow-pool")
            row = run_episode(policy, seed_index)
            println(io, join((fmt(getfield(row, c)) for c in COLS), ","))
            flush(io)
        end
    end
end
