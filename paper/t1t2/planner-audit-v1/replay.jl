# Run with Julia 1.12.6 and --project=WareHouse/warehouse_robots/env.
# POLICY_SALT must be 0 or 11400714819323198485. Output goes to stdout.
const CONFIRM = normpath(joinpath(@__DIR__, "../confirm-v1/crack"))
include(joinpath(CONFIRM, "source-at-launch/examples/crack_inspection/recovery_suite.jl"))

include("reference_search.jl")

function audit(model, row, label)
    seed = parse(Int,row[3])
    rng = Xoshiro(seed)
    prng = policy_seed(seed)
    policy = POLICY_MAKERS["planner"]()
    reset!(policy,model,prng)
    state = rand(rng,initialstate(model))
    inform!(policy,state)
    planner = planner_of(policy)
    total = 0.
    for (block,archived_action) in enumerate(row[end])
        see_state!(policy,state)
        # Consume exactly the normal policy RNG sequence, including decide.
        last = block == length(row[end])
        b = planner.belief
        if last
            check = copy(prng)
            qs = [q_value(planner,model,b,a,planner.depth,check) for a in actions(model)]
        end
        action = decide(policy,model,prng)
        @assert action_char(action) == archived_action
        sp = rand(rng,transition(model,state,action))
        o = rand(rng,observation(model,state,action,sp))
        total += DISCOUNT^(block-1)*reward(model,state,action,sp)
        if last
            @assert isterminal(model,sp) && isapprox(total,parse(Float64,row[4]);atol=1e-7)
            @assert actions(model)[argmax(qs)] === action
            reference, risk = reference_q(planner,model,b,Xoshiro(seed))
            repaired = rand(Xoshiro(1),transition(model,state,:repair))
            operate_next = rand(Xoshiro(1),transition(model,state,:run))
            batch = only(propagate_particles(model,[state],:run))
            support = findall(>(0.),b.weights)
            true_faster = state.C > maximum(b.particles[i].C for i in support)
            true_longer = state.a > maximum(b.particles[i].a for i in support)
            println(join((label,row[2],block,action,state.a,state.C,mean_a(b),mean_C(b),risk,
                true_faster,true_longer,isterminal(model,repaired),isterminal(model,operate_next),
                isterminal(model,batch),qs...,reference...,actions(model)[argmax(reference)]),','))
            flush(stdout)
        end
        observe!(policy,model,action,o,prng,!isterminal(model,sp))
        state=sp
    end
end

function main()
    labels = Dict(UInt64(0)=>"planner",UInt64(11400714819323198485)=>"planner-r2")
    label = labels[POLICY_SALT]
    model = build_pomdp()
    println("arm,seed_index,block,action,true_a,true_C,mean_a,mean_C,believed_rupture_prob,true_C_above_support,true_a_above_support,repair_would_rupture,run_would_rupture,ensemble_run_would_rupture,Qrun,Qinspect,Qrepair,ref_run,ref_inspect,ref_repair,ref_action")
    for file in sort(readdir(joinpath(CONFIRM,"runs");join=true))
        startswith(basename(file),"episodes_$(label)_") || continue
        for line in eachline(file)
            row=split(line,',')
            row[5]=="1" && audit(model,row,label)
        end
    end
end
main()
