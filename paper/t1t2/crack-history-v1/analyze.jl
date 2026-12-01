using Statistics, Random, Printf
include(joinpath(@__DIR__,"../seed_statistics.jl"))
function read_outcomes()
    rows=Dict()
    for file in readdir(joinpath(@__DIR__,"runs");join=true)
        endswith(file,".csv") || continue
        for line in Iterators.drop(eachline(file),1)
            r=split(line,',')
            arm,i,s=String(r[1]),parse(Int,r[2]),parse(UInt64,r[3])
            key=(arm,i,s)
            @assert !haskey(rows,key)
            actions=r[10]
            ret,failed=parse(Float64,r[5]),parse(Int,r[6])
            blocks,ins,rep=parse.(Int,r[7:9])
            @assert count(==('i'),actions)==ins && count(==('p'),actions)==rep && length(actions)==blocks
            @assert failed in 0:1 && (failed==1 || blocks==80)
            reconstructed=sum(0.95^(t-1)*(1-0.3*(a=='i')-(a=='p')-30*(t==blocks && failed==1)) for (t,a) in enumerate(actions))
            @assert isapprox(reconstructed,ret;atol=1e-7)
            rows[key]=(;ret,failed,blocks,ins,rep,c=parse(Float64,r[4]),actions)
        end
    end
    return rows
end
function main()
    rows=read_outcomes()
    # Check the corrected pilot on all archived components, including both salts.
    for line in Iterators.drop(eachline(joinpath(@__DIR__,"../planner-audit-v1/closed-loop.csv")),1)
        r=split(line,',')
        r[1]=="history" || continue
        a=rows["planner",parse(Int,r[2]),parse(UInt64,r[3])]
        @assert a.actions==r[10] && a.ret==parse(Float64,r[5]) && a.c==parse(Float64,r[4])
    end
    primary=[("planner","periodic"),("planner","planner-olf-cm"),("planner","ce-mean")]
    pairs=vcat(primary,[("planner-olf-cm","ce-mean"),("known-c","planner"),("planner","ce-q100"),("ce-q100","ce-mean")])
    arms=sort(unique(k[1] for k in keys(rows)))
    "periodic-fixed" in arms && push!(pairs,("planner","periodic-fixed"))
    salts=(UInt64(0),UInt64(11400714819323198485))
    arm_rows(name,i)=[rows[name,i,s] for s in (name in ("known-c","periodic","periodic-fixed","run-to-failure") ? salts[1:1] : salts)]
    @assert Set(k[2] for k in keys(rows))==Set(201:600)
    expected=sum(length(arm_rows(arm,i)) for arm in arms for i in 201:600)
    @assert length(rows)==expected
    for i in 201:600
        @assert all(r.c==rows["periodic",i,first(salts)].c for arm in arms for r in arm_rows(arm,i))
    end
    for (cohort,seeds) in [("exploratory",201:400),("holdout",401:600)]
        outdir=joinpath(@__DIR__,cohort)
        mkpath(outdir)
        within(arm,field)=[mean(r->getproperty(r,field),arm_rows(arm,i)) for i in seeds]
        pvalues=holm_adjust([paired_pvalue(within(a,:ret).-within(b,:ret)) for (a,b) in primary])
        open(joinpath(outdir,"outcomes.csv"),"w") do f
            println(f,"arm,n,runs,ret,ruptures,inspections,repairs,blocks")
            for arm in arms
                rr=[r for i in seeds for r in arm_rows(arm,i)]
                println(f,join((arm,length(seeds),length(rr),mean(r->r.ret,rr),sum(r->r.failed,rr),
                    mean(r->r.ins,rr),mean(r->r.rep,rr),mean(r->r.blocks,rr)),','))
            end
        end
        open(joinpath(outdir,"seed_averaged_returns.csv"),"w") do f
            println(f,"a,b,n,mean,t_lo,t_hi,p,holm_p,risk_pp,risk_lo,risk_hi,delta_inspections,delta_repairs")
            for (j,(a,b)) in enumerate(pairs)
                diff(field)=within(a,field).-within(b,field)
                d=diff(:ret); m=mean(d)
                half=Distributions.quantile(Distributions.TDist(length(d)-1),0.975)*std(d)/sqrt(length(d))
                rd=100 .* diff(:failed); rng=Xoshiro(1)
                boot=[mean(rd[rand(rng,eachindex(rd),length(rd))]) for _ in 1:20000]
                lo,hi=quantile(boot,[0.025,0.975])
                adj=cohort=="holdout" && j<=length(primary) ? pvalues[j] : ""
                println(f,join((a,b,length(d),m,m-half,m+half,paired_pvalue(d),adj,mean(rd),lo,hi,
                    mean(diff(:ins)),mean(diff(:rep))),','))
            end
        end
    end
end
main()
