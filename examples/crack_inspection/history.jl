# Include after run.jl. The mission load repeats in each block, so rate and
# blocks since repair determine crack length. Retain all observations and
# survival evidence when resetting the crack age.
import POMDPTools.POMDPDistributions: Distributions

function build_history_grid(model,n=8192)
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

HistoryPlanner(planner::BeliefPlanner,grid) = HistoryPlanner(planner,grid,0,zeros(length(grid.rates)))
