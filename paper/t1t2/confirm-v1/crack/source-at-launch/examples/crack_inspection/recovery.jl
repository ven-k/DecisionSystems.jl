# Recovery is a separate, explicitly enabled wrapper around the fixed planner.
# Draw C from its actual prior, replay the entire action history without process
# noise or roughening, and reject any trajectory that contradicts observed
# survival. The proposal is the prior conditional on survival; importance
# weights are the product of all observed sensor likelihoods. No true state is
# supplied. This targets the deterministic model's posterior, approximated by
# finite particles, instead of reviving a previously ruptured trajectory.
struct RecoveryExhausted <: Exception
  proposals::Int
  survivors::Int
  target::Int
end
Base.showerror(io::IO,e::RecoveryExhausted)=print(io,"survival recovery exhausted ",e.proposals," prior proposals; obtained ",e.survivors,"/",e.target," surviving trajectories")

function recover_history(pomdp,history,n,rng; candidates=512,max_proposals=100_000)
  particles=eltype(Belief([(a=A0,C=C0)],[1.]).particles)[]
  logweights=Float64[]; proposed=0
  while length(particles)<candidates && proposed<max_proposals
    batch=min(256,max_proposals-proposed)
    ps=[rand(rng,initialstate(pomdp)) for _ in 1:batch]
    lw=zeros(batch);proposed+=batch
    for (a,o) in history
      ps=propagate_particles(pomdp,ps,a)
      keep=findall(sp->!isterminal(pomdp,sp),ps)
      ps=ps[keep];lw=lw[keep]
      isempty(ps) && break
      lw .+= [observation_loglikelihood(a,sp,o) for sp in ps]
    end
    need=min(candidates-length(particles),length(ps))
    append!(particles,ps[1:need]);append!(logweights,lw[1:need])
  end
  length(particles)==candidates || throw(RecoveryExhausted(proposed,length(particles),candidates))
  z=maximum(logweights);isfinite(z) || error("survival recovery has no finite sensor likelihood")
  weights=exp.(logweights .- z);weights ./=sum(weights)
  ess=1/sum(abs2,weights)
  cumulative=cumsum(weights);positions=(rand(rng).+(0:n-1))./n
  idx=1; selected=similar(particles,n)
  for j in 1:n
    while idx<length(weights) && (positions[j]>=cumulative[idx] || weights[idx]==0);idx+=1;end
    selected[j]=particles[idx]
  end
  b=Belief(selected,fill(1/n,n))
  @assert terminal_mass(b,pomdp)==0
  return b,(recovered=true,recovery_proposals=proposed,recovery_candidates=candidates,recovery_ess=ess)
end

mutable struct SurvivalRecoveryPolicy <: Policy
  policy::BeliefPlanner
  history::Vector{Tuple{Symbol,Float64}}
end
SurvivalRecoveryPolicy(p::BeliefPlanner)=SurvivalRecoveryPolicy(p,Tuple{Symbol,Float64}[])
function reset!(p::SurvivalRecoveryPolicy,pomdp,rng)
  empty!(p.history);reset!(p.policy,pomdp,rng)
end
inform!(p::SurvivalRecoveryPolicy,s0)=inform!(p.policy,s0)
see_state!(p::SurvivalRecoveryPolicy,s)=see_state!(p.policy,s)
decide(p::SurvivalRecoveryPolicy,pomdp,rng)=decide(p.policy,pomdp,rng)
planner_of(p::SurvivalRecoveryPolicy)=p.policy
const NO_RECOVERY=(recovered=false,recovery_proposals=0,recovery_candidates=0,recovery_ess=NaN)
function observe!(p::SurvivalRecoveryPolicy,pomdp,a,o,rng,continuing::Bool)
  continuing || return merge((removed_terminal_mass=0.0,surviving_count=0,ess=NaN,
    resampled=false,terminal_mass=0.0,support_failure=false),NO_RECOVERY,(observation=o,))
  push!(p.history,(a,o))
  try
    return merge(observe!(p.policy,pomdp,a,o,rng,true),NO_RECOVERY,(observation=o,))
  catch ex
    ex isa FilterSupportFailure || rethrow()
    b,diag=try
      recover_history(pomdp,p.history,p.policy.n_particles,rng)
    catch recovery_error
      if recovery_error isa RecoveryExhausted
        println(stderr,sprint(showerror,recovery_error));throw(ex)
      end
      rethrow()
    end
    p.policy.belief=b
    return merge((removed_terminal_mass=ex.removed_terminal_mass,surviving_count=ex.surviving_count,
      ess=diag.recovery_ess,resampled=true,terminal_mass=0.0,support_failure=true),diag,(observation=o,))
  end
end
