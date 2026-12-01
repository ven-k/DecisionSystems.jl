# One declared policy/salt/chunk; keeps status and partial traces for every seed.
# OUT must be separate from historical runs. No tuning occurs here.
include(joinpath(@__DIR__, "run.jl"))
function correction_main()
  out=ENV["OUT"]; mkpath(out)
  name=get(ENV,"POLICY","planner-olf"); label=get(ENV,"LABEL",name)
  idx=parse(Int,get(ENV,"FIRST","1")):parse(Int,get(ENV,"LAST","200"))
  make=name=="periodic" ? ()->PeriodicThreshold(2,.004) :
       name=="always-inspect" ? ()->AlwaysInspect(.010) : POLICY_MAKERS[name]
  stem="$(label)_$(first(idx))-$(last(idx))"
  pomdp=build_pomdp(); t0=time(); eps=Any[]; walls=Float64[]; done=Int[]
  statuses=joinpath(out,"status_"*stem*".csv")
  open(statuses,"w") do status
    println(status,"policy,seed_index,status,first_unsupported_block,surviving_count,removed_terminal_mass,numerical_error,wall_s")
    open(joinpath(out,"diagnostics_"*stem*".csv"),"w") do diag
      header=false
      for i in idx
        trace=NamedTuple[]; started=time(); state="complete"; failure=nothing; err=""
        try
          e=run_episode(pomdp,make(),SEED+i;trace=trace)
          push!(eps,e); push!(done,i); push!(walls,time()-started)
        catch ex
          ex isa InterruptException && rethrow()
          state=ex isa FilterSupportFailure ? "support_failure" : "numerical_error"
          failure=ex isa FilterSupportFailure ? ex : nothing
          err=replace(sprint(showerror,ex),','=>';','\n'=>' ')
        end
        for row in trace
          if !header; println(diag,"policy,seed_index,",join(keys(row),',')); header=true; end
          println(diag,label,',',i,',',join(values(row),','))
        end
        bad=findfirst(r->r.support_failure,trace)
        println(status,join((label,i,state,bad===nothing ? "" : trace[bad].block,
          failure===nothing ? "" : failure.surviving_count,
          failure===nothing ? "" : failure.removed_terminal_mass,err,time()-started),','))
        flush(status); flush(diag)
        println(label," seed ",i,": ",state," (",round(time()-started;digits=2)," s)"); flush(stdout)
      end
    end
  end
  # Successful outcomes alone are never accepted as a complete suite: analyzer
  # requires all status rows complete and the exact declared seed/replicate sets.
  open(joinpath(out,"episodes_"*stem*".csv"),"w") do io
    println(io,EPISODE_HEADER)
    for (i,e,w) in zip(done,eps,walls)
      println(io,join((label,i,e.seed,e.ret,Int(e.ruptured),e.n_inspect,e.n_repair,e.blocks,@sprintf("%.10g",e.C),w,e.actions),','))
    end
  end
  write(joinpath(out,"runtime_"*stem*".txt"),"elapsed_s=$(time()-t0)\ncompleted=$(length(done))\nattempted=$(length(idx))\n")
end
abspath(PROGRAM_FILE)==(@__FILE__) && correction_main()
