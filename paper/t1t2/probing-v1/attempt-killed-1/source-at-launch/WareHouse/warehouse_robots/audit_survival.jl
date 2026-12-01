# Audit the historical filter before any correction. Proposal diagnostics do not
# draw randomness and retain the pre-proposal terminal flags.
include(joinpath(@__DIR__, "../../paper/t1t2/corrected-v1/warehouse/audit/source-baseline/run.jl"))
const AUDIT = NamedTuple[]
const original = read(joinpath(@__DIR__, "../../paper/t1t2/corrected-v1/warehouse/audit/filter-baseline.jl"),String)
a=first(findfirst("function update!",original)); b=first(findnext("function resample!",original,a))
code=original[a:prevind(original,b)]
code=replace(code,"  n_rejuv = rejuvenate!"=>"  predicted_terminal = isterminal.(Ref(pomdp), sps)\n  rough_revived = count(i -> predicted_terminal[i] && !isterminal(pomdp,b.particles[i]) && b.weights[i]>0, eachindex(sps))\n  n_rejuv = rejuvenate!")
code=replace(code,"  w = sum(b.weights)"=>"  revived = count(i -> predicted_terminal[i] && !isterminal(pomdp,b.particles[i]) && b.weights[i]>0, eachindex(sps))\n  w = sum(b.weights)")
code=replace(code,"  return (n_rejuv"=>"  push!(AUDIT,(predicted_terminal_mass=sum(w for (w,t) in zip(b.weights,predicted_terminal) if t;init=0.0),rough_revived=rough_revived,proposal_revived=revived,final_terminal_mass=sum(w for (p,w) in zip(b.particles,b.weights) if isterminal(pomdp,p);init=0.0)))\n  return (n_rejuv")
# Record the original incoming weights, before reweighting/resampling.
code=replace(code,"  sps = propagate_particles"=>"  old_weights=copy(b.weights)\n  sps = propagate_particles")
code=replace(code,"zip(b.weights,predicted_terminal)"=>"zip(old_weights,predicted_terminal)")
include_string(@__MODULE__,code,"historical_filter_with_diagnostics.jl")
function main_audit()
  out=joinpath(@__DIR__,"../../paper/t1t2/corrected-v1/warehouse/audit")
  pomdp=build_pomdp()
  open(joinpath(out,"historical_audit.csv"),"w") do io
    println(io,"seed_index,block,continuing,predicted_terminal_mass,rough_revived,proposal_revived,final_terminal_mass")
    for i in 1:3
      empty!(AUDIT); trace=Any[]
      e=run_episode(pomdp,BeliefPlanner(),SEED+i;trace=trace)
      for (block,(r,t)) in enumerate(zip(AUDIT,trace))
        println(io,join((i,block,!isterminal(pomdp,t.sp),values(r)...),','))
      end
      flush(io); println((i,e.ret,e.actions)); flush(stdout)
    end
  end
  s=rand(Xoshiro(1),initialstate(pomdp))
  terminal=merge(s,(se=SE_CROSS,sm=ntuple(_->SM_CROSS+R_COLL,K_MOVERS)))
  @assert isterminal(pomdp,terminal)
  revived=count(i->!isterminal(pomdp,roughen(terminal,Xoshiro(i))),1:100)
  @assert revived>0
  write(joinpath(out,"synthetic.txt"),"terminal particle at contact; roughening revives $revived/100 seeded proposals\n")
end
main_audit()
