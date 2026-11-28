# Pair repeated policy runs within each of the 200 environment seeds.
using Printf, Random, Statistics

function load_episodes(dir)
    policies = Dict{String,Dict{Int,NamedTuple}}()
    for name in sort(readdir(dir))
        startswith(name, "episodes_") && endswith(name, ".csv") || continue
        open(joinpath(dir, name)) do io
            header = Tuple(Symbol.(split(readline(io), ',')))
            for line in eachline(io)
                isempty(line) && continue
                row = NamedTuple{header}(Tuple(split(line, ',')))
                seed = parse(Int, row.seed_index)
                policy = get!(policies, row.policy, Dict{Int,NamedTuple}())
                haskey(policy, seed) && error("Duplicate seed $seed for $(row.policy)")
                policy[seed] = row
            end
        end
    end
    for (name, rows) in policies
        Set(keys(rows)) == Set(1:200) || error("Incomplete seed set for $name")
    end
    return policies
end

function paired(label, first, second, event)
    function difference(field)
        [mean(parse(Float64, arm[i][field]) for arm in first) -
         mean(parse(Float64, arm[i][field]) for arm in second) for i in 1:200]
    end
    returns = difference(:ret)
    risk = 100 .* difference(event)
    # Two-sided Student-t 95% interval, 199 degrees of freedom.
    halfwidth = 1.971956544249 * std(returns) / sqrt(200)
    rng = Xoshiro(1)
    samples = [mean(risk[rand(rng, 1:200, 200)]) for _ in 1:20_000]
    lo, hi = quantile(samples, [0.025, 0.975])
    @printf("| %s | %+.2f [%+.2f, %+.2f] | %+.2f [%+.2f, %+.2f] |\n",
        label, mean(returns), mean(returns)-halfwidth, mean(returns)+halfwidth, mean(risk), lo, hi)
end

stock = load_episodes(joinpath(@__DIR__, "..", "stockpf", "runs"))
warehouse = load_episodes(joinpath(@__DIR__, "warehouse"))
crack = load_episodes(joinpath(@__DIR__, "crack"))
warehouse_planners = [warehouse[name] for name in ("planner", "planner-r2", "planner-r3")]
crack_planners = [crack[name] for name in ("planner", "planner-r2")]
for i in 1:200
    reference = warehouse["slow-zone"][i]
    for arm in (values(stock)..., values(warehouse)...)
        r = arm[i]
        @assert r.seed == reference.seed
        @assert all(abs(parse(Float64, r[field]) - parse(Float64, reference[field])) < 1e-7 for field in (:mp,:sm0,:vc0))
    end
    @assert stock["slow-zone"][i].actions == reference.actions
    @assert abs(parse(Float64, stock["slow-zone"][i].ret) - parse(Float64, reference.ret)) < 1e-7
    @assert all(arm[i].seed == crack["periodic"][i].seed &&
                parse(Float64,arm[i].C_true) == parse(Float64,crack["periodic"][i].C_true) for arm in values(crack))
end

println("# Paired comparisons\n")
println("Each interval uses 200 environment seeds. The planners' replicates are averaged within each seed. Risk intervals resample whole seeds 20,000 times. The tuned controls used the same seeds.\n")
println("| First policy minus second | Mean return difference [95% CI] | Collision or rupture difference in percentage points [95% CI] |")
println("|---|---:|---:|")
paired("Warehouse planner − tuned rule", warehouse_planners, [warehouse["slow-zone"]], :collided)
paired("Stock POMCPOW with postprocess − tuned rule", [stock["pf-pomcpow"]], [warehouse["slow-zone"]], :collided)
paired("Stock POMCPOW with postprocess − POMCPOW with warehouse filter", [stock["pf-pomcpow"]], [warehouse["pomcpow"]], :collided)
paired("Warehouse planner − stock POMCPOW with postprocess", warehouse_planners, [stock["pf-pomcpow"]], :collided)
paired("Stock POMCPOW with postprocess − plain bootstrap filter", [stock["pf-pomcpow"]], [stock["pf-pomcpow-raw"]], :collided)
paired("Crack planner − periodic inspection", crack_planners, [crack["periodic"]], :ruptured)
println("\n## Crack inspection by policy\n")
println("| Policy | Mean return | Ruptures / 200 | Inspections per component | Repairs per component |\n|---|---:|---:|---:|---:|")
for name in ("run-to-failure", "always-inspect", "periodic", "planner", "planner-r2")
    rows = values(crack[name])
    av(field) = mean(parse(Float64,r[field]) for r in rows)
    @printf("| %s | %.2f | %d | %.3f | %.3f |\n", name, av(:ret), sum(parse(Int,r.ruptured) for r in rows), av(:n_inspect), av(:n_repair))
end
