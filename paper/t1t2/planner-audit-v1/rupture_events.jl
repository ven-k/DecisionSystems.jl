# Audit the solver callback independently of the endpoint threshold. The
# environment is deterministic conditional on (a,C) and the action.
const CONFIRM = normpath(joinpath(@__DIR__, "../confirm-v1/crack"))
include(joinpath(CONFIRM,"source-at-launch/examples/crack_inspection/run.jl"))
function main()
    model=build_pomdp()
    println("label,seed_index,reported_rupture,recorded_blocks,first_solver_event,first_missed_event,first_missed_length_m,first_missed_cycle,first_missed_retcode,next_action,events_missed,post_event_repairs,reported_return,truncated_return")
    suite=isempty(ARGS) ? CONFIRM : abspath(only(ARGS))
    for name in ("planner","planner-r2","periodic","ce-mean","ce-mean-r2","planner-olf-cm","planner-olf-cm-r2","known-c")
        for file in sort(readdir(joinpath(suite,name=="known-c" ? "known-c" : "runs");join=true))
            startswith(basename(file),"episodes_$(name)_") || continue
            for line in Iterators.drop(eachline(file),1)
                row=split(line,',')
                rng=Xoshiro(parse(Int,row[3]))
                s=rand(rng,initialstate(model))
                first_event=0; first_miss=0; miss=0; repairs=0
                length_m=NaN; cycles=NaN; next_act=""; retcode=""
                total=0.; truncated=0.
                for (k,c) in enumerate(row[end])
                    act=c=='p' ? :repair : c=='i' ? :inspect : :run
                    sp,integ=DecisionSystems._simulate_step_core(model.model,s,act,rng)
                    o=rand(rng,observation(model,s,act,sp))
                    terminal=isterminal(model,sp)
                    @assert terminal == (k==length(row[end]) && row[5]=="1")
                    r=reward(model,s,act,sp)
                    total+=DISCOUNT^(k-1)*r
                    fired=integ.sol.retcode==DecisionSystems.SciMLBase.ReturnCode.Terminated
                    @assert fired || integ.t >= DN_BLOCK - 1e-8
                    if first_event==0
                        truncated+=DISCOUNT^(k-1)*(r-(fired && !terminal ? C_FAIL : 0.))
                        (fired || terminal) && (first_event=k)
                    elseif act==:repair
                        repairs+=1
                    end
                    if fired && !terminal
                        miss+=1
                        if first_miss==0
                            first_miss=k; length_m=sp.a; cycles=integ.t
                            next_act=k<length(row[end]) ? string(row[end][k+1]) : ""
                            retcode=string(integ.sol.retcode)
                        end
                    end
                    s=sp
                end
                @assert isapprox(total,parse(Float64,row[4]);atol=1e-5)
                println(join((name,row[2],row[5],length(row[end]),first_event,first_miss,
                    length_m,cycles,retcode,next_act,miss,repairs,total,truncated),','))
            end
        end
    end
end
main()
