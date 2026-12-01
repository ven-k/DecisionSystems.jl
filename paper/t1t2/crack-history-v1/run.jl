using Serialization
include(joinpath(@__DIR__, "../../../examples/crack_inspection/run.jl"))
include(joinpath(HERE,"history.jl"))

function history_arm(name,grid,setting)
    name=="periodic" && return PeriodicThreshold(setting...)
    name=="periodic-fixed" && return PeriodicThreshold(2,0.004)
    name=="run-to-failure" && return RunToFailure()
    name=="known-c" && return KnownC()
    return HistoryPlanner(POLICY_MAKERS[name](),grid)
end

function suite_main()
    model=build_pomdp()
    if ARGS[1]=="prepare"
        serialize(ARGS[2],build_history_grid(model))
        open(joinpath(@__DIR__,"periodic-grid.csv"),"w") do out
            println(out,"run_blocks,threshold_m,mean_return")
            for (k,theta) in PT_GRID
                results=(run_episode(model,PeriodicThreshold(k,theta),SEED+i) for i in 1:200)
                println(out,join((k,theta,mean(e.ret for e in results)),','))
            end
        end
        return
    end
    grid=deserialize(ARGS[2])
    table=split.(readlines(joinpath(@__DIR__,"periodic-grid.csv"))[2:end],',')
    selected=table[argmax(parse.(Float64,last.(table)))]
    setting=parse(Int,selected[1]),parse(Float64,selected[2])
    names=["planner-olf-cm","planner","ce-mean","ce-q100"]
    if iszero(POLICY_SALT)
        append!(names,["known-c","periodic","run-to-failure"])
        setting!=(2,0.004) && push!(names,"periodic-fixed")
    end
    open(ARGS[5],"w") do out
        println(out,"arm,seed_index,salt,C,ret,ruptured,blocks,inspections,repairs,actions")
        for i in parse(Int,ARGS[3]):parse(Int,ARGS[4]), name in names
            e=run_episode(model,history_arm(name,grid,setting),SEED+i)
            println(out,join((name,i,POLICY_SALT,e.C,e.ret,Int(e.ruptured),e.blocks,e.n_inspect,e.n_repair,e.actions),','))
            flush(out)
        end
    end
end
abspath(PROGRAM_FILE)==(@__FILE__) && suite_main()
