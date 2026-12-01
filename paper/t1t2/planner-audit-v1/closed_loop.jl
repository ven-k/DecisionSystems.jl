# Julia 1.12.6 --project=WareHouse/warehouse_robots/env.
# Modes: prepare GRID_PATH  |  run GRID_PATH FIRST LAST OUT_CSV
using Serialization
import POMDPTools.POMDPDistributions: Distributions
const CONFIRM = normpath(joinpath(@__DIR__,"../confirm-v1/crack"))
include(joinpath(CONFIRM,"source-at-launch/examples/crack_inspection/recovery_suite.jl"))

function event_model()
    old=build_pomdp()
    pm=old.model
    function rupture!(integ)
        set_state!(integ,1,A_CRIT)
        terminate!(integ)
    end
    event=ContinuousCallback((u,t,integ)->u[1]-A_CRIT,rupture!)
    fixed=PhysicsModel(prob=pm.prob,alg=pm.alg,dt_decision=pm.dt_decision,
        state_from_integrator=pm.state_from_integrator,state_to_u0=pm.state_to_u0,
        apply_action! = pm.apply_action!,reward_fn=pm.reward_fn,observe_fn=pm.observe_fn,
        terminal_fn=pm.terminal_fn,integrator_kwargs=(callback=event,))
    return DecisionPOMDP(model=fixed,actions=actions(old),discount=DISCOUNT,initialstate=initialstate(old))
end

function prepare(model,n)
    a=fill(Inf,n,MAXBLOCK+1)
    a[:,1].=A0
    rates=[C0*exp(C_SCATTER*Distributions.quantile(Distributions.Normal(),(j-0.5)/n)) for j in 1:n]
    rng=Xoshiro(1)
    for (i,c) in enumerate(rates)
        s=(a=A0,C=c)
        for age in 1:MAXBLOCK
            sp,integ=DecisionSystems._simulate_step_core(model.model,s,:run,rng)
            fired=integ.sol.retcode==DecisionSystems.SciMLBase.ReturnCode.Terminated
            @assert isterminal(model,sp)==fired
            if fired
                @assert sp.a==A_CRIT && reward(model,s,:run,sp)==REVENUE-C_FAIL
                break
            end
            a[i,age+1]=sp.a
            s=sp
        end
    end
    return (;a,rates)
end

mutable struct HistoryPlanner{T} <: Policy
    planner::BeliefPlanner
    grid::T
    age::Int
    logw::Vector{Float64}
end
planner_of(p::HistoryPlanner)=p.planner
function set_belief!(p::HistoryPlanner)
    w=exp.(p.logw .- maximum(p.logw)); cdf=cumsum(w)
    @assert isfinite(cdf[end]) && cdf[end]>0
    n=p.planner.n_particles
    inds=[searchsortedfirst(cdf,(j-0.5)*cdf[end]/n) for j in 1:n]
    p.planner.belief=Belief([(a=p.grid.a[i,p.age+1],C=p.grid.rates[i]) for i in inds],fill(1/n,n))
end
function reset!(p::HistoryPlanner,model,rng)
    p.age=0; fill!(p.logw,0.); set_belief!(p)
end
decide(p::HistoryPlanner,model,rng)=decide(p.planner,model,rng)
function observe!(p::HistoryPlanner,model,act,o,rng,continuing::Bool)
    continuing || return nothing
    p.age=act===:repair ? 1 : p.age+1
    for i in eachindex(p.logw)
        a=p.grid.a[i,p.age+1]
        if !isfinite(a)
            p.logw[i]=-Inf
        elseif act===:inspect
            p.logw[i]+=observation_loglikelihood(act,(a=a,),o)
        end
    end
    set_belief!(p)
    return nothing
end

function main()
    model=event_model()
    if ARGS[1]=="prepare"
        serialize(ARGS[2],prepare(model,8192))
        return
    end
    @assert ARGS[1]=="run"
    grid=deserialize(ARGS[2])
    open(ARGS[5],"w") do out
        println(out,"arm,seed_index,salt,C,ret,ruptured,blocks,inspections,repairs,actions")
        for i in parse(Int,ARGS[3]):parse(Int,ARGS[4])
            arms=Pair{String,Policy}["planner"=>POLICY_MAKERS["planner"](),
                "history"=>HistoryPlanner(BeliefPlanner(),grid,0,zeros(length(grid.rates)))]
            iszero(POLICY_SALT) && push!(arms,"periodic"=>PeriodicThreshold(2,0.004))
            for (name,p) in arms
                e=run_episode(model,p,SEED+i)
                println(out,join((name,i,POLICY_SALT,e.C,e.ret,Int(e.ruptured),e.blocks,e.n_inspect,e.n_repair,e.actions),','))
                flush(out)
            end
        end
    end
end
main()
