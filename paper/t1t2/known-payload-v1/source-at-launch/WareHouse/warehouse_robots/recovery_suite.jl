# Corrected warehouse suite, including POMCPOW's shared survival-aware filter.
if startswith(get(ENV,"POLICY","planner"),"pomcpow")
  include(joinpath(@__DIR__,"pomcpow.jl"))
else
  include(joinpath(@__DIR__,"run.jl"))
end
include(joinpath(@__DIR__,"recovery.jl"))
for (name,make) in collect(POLICY_MAKERS)
  hasproperty(make(),:belief) || continue
  POLICY_MAKERS[name]=let make=make
    ()->SurvivalRecoveryPolicy(make())
  end
end
function correction_main()
  out=ENV["OUT"];mkpath(out);name=ENV["POLICY"];label=get(ENV,"LABEL",name)
  idx=parse(Int,get(ENV,"FIRST","1")):parse(Int,get(ENV,"LAST","200"))
  make=POLICY_MAKERS[name];pomdp=build_pomdp();t0=time()
  stem="$(label)_$(first(idx))-$(last(idx))"
  eps=Any[];walls=Float64[];done=Int[]
  open(joinpath(out,"status_"*stem*".csv"),"w") do status
    println(status,"policy,seed_index,status,first_unsupported_block,surviving_count,removed_terminal_mass,numerical_error,wall_s")
    open(joinpath(out,"diagnostics_"*stem*".csv"),"w") do diag
      println(diag,"policy,seed_index,block,root_terminal_mass,removed_terminal_mass,surviving_count,ess,terminal_mass,revived_trajectories,rejected_roughening_proposals,support_failure,recovered,recovery_proposals,recovery_candidates,recovery_ess,recovery_rejected_trajectories")
      for i in idx
        policy=make();trace=Any[];started=time();state="complete";failure=nothing;err=""
        try
          e=run_episode(pomdp,policy,SEED+i;trace=trace)
          push!(eps,e);push!(walls,time()-started);push!(done,i)
        catch ex
          ex isa InterruptException && rethrow()
          state=ex isa FilterSupportFailure ? "support_failure" : "numerical_error"
          failure=ex isa FilterSupportFailure ? ex : nothing
          err=replace(sprint(showerror,ex),','=>';','\n'=>' ')
        end
        for (block,t) in enumerate(trace)
          f=hasproperty(policy,:filter_log) && block<=length(policy.filter_log) ? policy.filter_log[block] : nothing
          mass=t.belief===nothing ? 0. : terminal_mass(t.belief,pomdp)
          println(diag,join((label,i,block,mass,f===nothing ? "" : f.removed_terminal_mass,
            f===nothing ? "" : f.surviving_count,f===nothing ? "" : f.ess,
            f===nothing ? "" : f.terminal_mass,f===nothing ? "" : f.revived_trajectories,
            f===nothing ? "" : f.rejected_roughening_proposals,
            f===nothing ? false : f.support_failure,f===nothing ? false : f.recovered,
            f===nothing ? 0 : f.recovery_proposals,f===nothing ? 0 : f.recovery_candidates,
            f===nothing ? NaN : f.recovery_ess,f===nothing ? 0 : f.recovery_rejected_trajectories),','))
        end
        println(status,join((label,i,state,failure===nothing ? "" : length(trace),
          failure===nothing ? "" : failure.surviving_count,
          failure===nothing ? "" : failure.removed_terminal_mass,err,time()-started),','))
        flush(status);flush(diag)
        println(label," seed ",i,": ",state," (",round(time()-started;digits=2)," s)");flush(stdout)
      end
    end
  end
  # write_suite uses idx to name the chunk and pairs rows in order; keep the
  # declared filename even if some seeds fail, and list only completed outcomes.
  open(joinpath(out,"episodes_"*stem*".csv"),"w") do io
    println(io,EPISODE_HEADER)
    for (i,e,w) in zip(done,eps,walls)
      @printf(io,"%s,%d,%d,%.10g,%d,%d,%d,%d,%.2f,%.10g,%.10g,%.10g,%.3f,%s\n",label,i,e.seed,e.ret,e.collided,e.reached,e.n_stop,e.blocks,e.time_s,e.mp,e.sm0,e.vc0,w,e.actions)
    end
  end
  open(joinpath(out,"filter_"*stem*".csv"),"w") do io
    println(io,FILTER_HEADER)
    for (i,e) in zip(done,eps), (blk,f) in enumerate(e.flog)
      @printf(io,"%s,%d,%d,%.2f,%c,%.10g,%.10g,%.10g,%d,%d,%.6g,%d\n",label,i,blk,blk*DT,e.actions[blk],e.mp,f.mp_mean,f.mp_sd,f.n_rejuv,f.resampled,f.ess,f.underflow)
    end
  end
  write(joinpath(out,"runtime_"*stem*".txt"),"elapsed_s=$(time()-t0)\ncompleted=$(length(done))\nattempted=$(length(idx))\n")
end
abspath(PROGRAM_FILE)==(@__FILE__) && correction_main()
