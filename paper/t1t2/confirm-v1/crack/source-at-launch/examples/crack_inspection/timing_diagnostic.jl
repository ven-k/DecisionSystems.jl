# Separate same-host decision timing on one fixed prior belief. Warm each variant
# first. This diagnostic never selects a policy setting or contributes returns.
include(joinpath(@__DIR__,"run.jl"))
function timing_main()
  out=get(ENV,"OUT",joinpath(@__DIR__,"../../paper/t1t2/corrected-v1/crack"));mkpath(out)
  pomdp=build_pomdp();b=init_belief(pomdp,50,policy_seed(SEED+1))
  variants=[("planner",BeliefPlanner()),("planner-olf",BeliefPlanner(branch_obs=false)),
            ("planner-olf-cm",BeliefPlanner(branch_obs=false,n_leaf=72))]
  for (_,p) in variants;p.belief=deepcopy(b);decide(p,pomdp,Xoshiro(1));end
  open(joinpath(out,"separate_timing.csv"),"w") do io
    println(io,"policy,repeat,rollout_starts,transition_evaluations,decision_s")
    for rep in 1:10, (name,p) in variants
      decide(p,pomdp,Xoshiro(rep))
      println(io,join((name,rep,p.rollout_starts,p.transition_evaluations,p.decision_s),','));flush(io)
    end
  end
end
abspath(PROGRAM_FILE)==(@__FILE__) && timing_main()
