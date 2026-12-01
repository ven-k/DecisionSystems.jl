include(joinpath(@__DIR__,"run.jl"))
function main()
    grid=deserialize(only(ARGS))
    model=build_pomdp()
    variants=[("planner",BeliefPlanner()),("OLF",BeliefPlanner(branch_obs=false)),
              ("matched OLF",BeliefPlanner(branch_obs=false,n_leaf=72))]
    for (_,p) in variants
        h=HistoryPlanner(p,grid)
        reset!(h,model,Xoshiro(1))
        decide(p,model,Xoshiro(1))
    end
    println("policy,repeat,starts,evaluations,seconds")
    for rep in 1:10,(name,p) in variants
        decide(p,model,Xoshiro(rep))
        println(join((name,rep,p.rollout_starts,p.transition_evaluations,p.decision_s),','))
    end
end
main()
