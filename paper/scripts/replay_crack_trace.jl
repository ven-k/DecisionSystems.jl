# Run with Julia 1.12.6 --project=WareHouse/warehouse_robots/env and the prepared grid path.
const SUITE = normpath(joinpath(@__DIR__, "../t1t2/crack-history-v1"))
include(joinpath(SUITE,"run.jl"))
const TRACE_INDEX = 202

struct TracedPolicy{T<:HistoryPlanner} <: Policy
    inner::T
    rows::Vector{NamedTuple}
end
planner_of(p::TracedPolicy) = planner_of(p.inner)
reset!(p::TracedPolicy, model, rng) = reset!(p.inner, model, rng)
inform!(p::TracedPolicy, state) = inform!(p.inner, state)
see_state!(p::TracedPolicy, state) = see_state!(p.inner, state)
function decide(p::TracedPolicy, model, rng)
    b = planner_of(p).belief
    lengths = [s.a * 1000 for s in b.particles]
    rates = [log(s.C / C0) for s in b.particles]
    moments(x) = let m = sum(b.weights .* x)
        (m, sqrt(sum(b.weights .* (x .- m).^2)))
    end
    a, sd_a = moments(lengths)
    logc, sd_logc = moments(rates)
    action = decide(p.inner, model, rng)
    push!(p.rows, (; a, sd_a, logc, sd_logc, mean_c=mean_C(b), action))
    return action
end
function observe!(p::TracedPolicy, model, action, obs, rng, continuing::Bool)
    p.rows[end] = merge(p.rows[end], (; obs))
    return observe!(p.inner, model, action, obs, rng, continuing)
end

function replay(name,model,grid)
    rows=NamedTuple[]
    policy=TracedPolicy(history_arm(name,grid,(2,0.004)),rows)
    ep=run_episode(model,policy,SEED+TRACE_INDEX)
    archived=only(split(line,',') for line in eachline(joinpath(SUITE,"runs","0_201-217.csv"))
                  if startswith(line,"$name,$TRACE_INDEX,"))
    @assert ep.actions==archived[end] && ep.ret==parse(Float64,archived[5])
    @assert ep.ruptured==(archived[6]=="1")
    return rows
end

@assert POLICY_SALT==0
model=build_pomdp()
grid=deserialize(only(ARGS))
full=replay("planner",model,grid)
ce=replay("ce-mean",model,grid)
println("block,planner_a_mm,sd_a_mm,mean_ln_C_over_C0,sd_ln_C,action,reading_mm,ce_a_mm,ce_C_over_C0,ce_action")
for k in 5:10
    p, c = full[k], ce[k]
    reading = p.action == :inspect ? string(1000 * p.obs) : ""
    println(join((k, p.a, p.sd_a, p.logc, p.sd_logc, p.action, reading,
        c.a, c.mean_c / C0, c.action), ','))
end
