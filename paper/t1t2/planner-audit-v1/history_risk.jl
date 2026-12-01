# Filter diagnostic on all 400 archived fresh planner histories. Integrate over
# a fixed grid of prior quantiles of the one unknown, without resampling/jitter.
const CONFIRM = normpath(joinpath(@__DIR__, "../confirm-v1/crack"))
include(joinpath(CONFIRM,"source-at-launch/examples/crack_inspection/run.jl"))
include("reference_search.jl")
import POMDPTools.POMDPDistributions: Distributions
function trajectories(model,n)
    lengths = fill(Inf,n,MAXBLOCK+1)
    lengths[:,1] .= A0
    rng = Xoshiro(1)
    rates = [C0 * exp(C_SCATTER * Distributions.quantile(Distributions.Normal(),(i-0.5)/n)) for i in 1:n]
    for (i,c) in enumerate(rates)
        s = (a=A0,C=c)
        for age in 1:MAXBLOCK
            s = rand(rng,transition(model,s,:run))
            isterminal(model,s) && break
            lengths[i,age+1]=s.a
        end
    end
    return lengths, rates
end
function score(logfile,out,table,rates,model)
    logw=zeros(size(table,1))
    age=0
    risk_total=0.0
    roots=0
    for line in Iterators.drop(eachline(logfile),1)
        r=split(line,',')
        block=parse(Int,r[3])
        if block==1
            fill!(logw,0.0)
            age=0
        end
        action=r[4]
        before=age
        age=action=="repair" ? 1 : age+1
        after=@view table[:,age+1]
        w=exp.(logw .- maximum(logw))
        risk=sum(w[i] for i in eachindex(w) if !isfinite(after[i]);init=0.) / sum(w)
        risk_total+=risk
        roots+=1
        survived=r[6]=="true"
        # Only report failure-action decisions; all earlier real data have updated the posterior.
        if !survived
            # Deterministically represent the history posterior by 50 equal-weight
            # midpoint quantiles, then use the same reference search as in replay.jl.
            cdf=cumsum(w)
            indices=[searchsortedfirst(cdf,(j-0.5)*cdf[end]/50) for j in 1:50]
            b=Belief([(a=table[j,before+1],C=rates[j]) for j in indices],fill(1/50,50))
            seed=SEED+parse(Int,r[2])
            qs,_=reference_q(BeliefPlanner(),model,b,Xoshiro(seed))
            println(out,join((r[1],r[2],block,risk,qs...,actions(model)[argmax(qs)]),','))
        end
        if survived
            reading=parse(Float64,r[end])
            for i in eachindex(logw)
                if !isfinite(after[i])
                    logw[i]=-Inf
                elseif action=="inspect"
                    sigma=obs_sigma(after[i])
                    logw[i]+=-0.5*((reading-after[i])/sigma)^2-log(sigma)
                end
            end
            @assert isfinite(maximum(logw))
        end
    end
    return roots,risk_total
end
function main()
    model=build_pomdp()
    table,rates=trajectories(model,parse(Int,ARGS[1]))
    println("arm,seed_index,block,history_rupture_prob,history_Qrun,history_Qinspect,history_Qrepair,history_action")
    roots=0
    risk_total=0.0
    for file in sort(readdir(joinpath(CONFIRM,"runs");join=true))
        occursin(r"^diagnostics_planner(?:-r2)?_\d+-\d+\.csv$",basename(file)) || continue
        count,expected=score(file,stdout,table,rates,model)
        roots+=count
        risk_total+=expected
    end
    println(stderr,(prior_grid=size(table,1),roots=roots,expected_rupture_sum=risk_total))
end
main()
