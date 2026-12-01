# Compare completed closed-loop outcomes. All uncertainty calculations use
# physical components as independent units and preserve paired policy streams.
using Statistics, Random, Printf
import POMDPTools.POMDPDistributions: Distributions
function main()
    rows=Dict()
    for line in Iterators.drop(eachline(only(ARGS)),1)
        r=split(line,',')
        key=(String(r[1]),parse(Int,r[2]),parse(UInt64,r[3]))
        @assert !haskey(rows,key)
        rows[key]=(c=parse(Float64,r[4]),ret=parse(Float64,r[5]),risk=parse(Int,r[6]),
            inspections=parse(Int,r[8]),repairs=parse(Int,r[9]))
    end
    @assert length(rows)==1000
    seeds=201:400
    salts=(UInt64(0),UInt64(11400714819323198485))
    records(name,i)=[rows[name,i,s] for s in (name=="periodic" ? (first(salts),) : salts)]
    for i in seeds
        @assert all(r.c==rows["periodic",i,first(salts)].c for name in ("planner","history") for r in records(name,i))
    end
    for name in ("planner","history","periodic")
        group=[r for i in seeds for r in records(name,i)]
        @printf("%s: %d runs, %.4f return, %d ruptures, %.3f inspections, %.3f repairs\n",
            name,length(group),mean(x->x.ret,group),sum(x->x.risk,group),mean(x->x.inspections,group),mean(x->x.repairs,group))
    end
    for (a,b) in (("planner","periodic"),("history","planner"),("history","periodic"))
        diff(field)=[mean(r->getproperty(r,field),records(a,i))-mean(r->getproperty(r,field),records(b,i)) for i in seeds]
        d=diff(:ret); m=mean(d)
        h=Distributions.quantile(Distributions.TDist(length(d)-1),0.975)*std(d)/sqrt(length(d))
        rd=100 .* diff(:risk)
        rng=Xoshiro(1)
        boot=[mean(rd[rand(rng,eachindex(rd),length(rd))]) for _ in 1:20000]
        lo,hi=quantile(boot,[.025,.975])
        @printf("%s minus %s: return %.4f [%.4f, %.4f], risk pp %.3f [%.3f, %.3f]\n",
            a,b,m,m-h,m+h,mean(rd),lo,hi)
    end
end
main()
