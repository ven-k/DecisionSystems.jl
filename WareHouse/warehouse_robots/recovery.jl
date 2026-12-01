# Full-history recovery from the original physical prior. Executed actions are
# treated as control inputs. Reject at the FIRST contradiction of observed
# survival, before any later action could move a terminated path away from
# contact. Replay has no roughening or observation-driven rejuvenation.
struct RecoveryExhausted <: Exception
  proposals::Int
  survivors::Int
  target::Int
end
Base.showerror(io::IO,e::RecoveryExhausted)=print(io,"warehouse survival recovery exhausted ",e.proposals," prior proposals; obtained ",e.survivors,"/",e.target," surviving trajectories")
function recover_history(pomdp,history,n,rng; candidates=512,max_proposals=100_000,known_mp=nothing)
  particles=Particle[];logweights=Float64[];proposed=0;rejected=0
  while length(particles)<candidates && proposed<max_proposals
    batch=min(256,max_proposals-proposed)
    ps=[rand(rng,initialstate(pomdp)) for _ in 1:batch]
    isnothing(known_mp) || condition_prior_on_payload!(ps,known_mp)
    lw=zeros(batch);proposed+=batch
    for (a,o) in history
      ps=propagate_particles(pomdp,ps,a)
      keep=findall(sp->!isterminal(pomdp,sp),ps)
      rejected+=length(ps)-length(keep);ps=ps[keep];lw=lw[keep]
      isempty(ps) && break
      lw .+= [observation_loglikelihood(sp,o) for sp in ps]
    end
    need=min(candidates-length(particles),length(ps))
    append!(particles,ps[1:need]);append!(logweights,lw[1:need])
  end
  length(particles)==candidates || throw(RecoveryExhausted(proposed,length(particles),candidates))
  z=maximum(logweights);isfinite(z) || error("warehouse recovery has no finite sensor likelihood")
  weights=exp.(logweights .- z);weights ./=sum(weights);ess=1/sum(abs2,weights)
  cumulative=cumsum(weights);positions=(rand(rng).+(0:n-1))./n
  idx=1;selected=similar(particles,n)
  for j in 1:n
    while idx<length(weights) && (positions[j]>=cumulative[idx] || weights[idx]==0);idx+=1;end
    selected[j]=particles[idx]
  end
  b=Belief(selected,fill(1/n,n));@assert terminal_mass(b,pomdp)==0
  isnothing(known_mp) || @assert all(p -> p.mp == known_mp, b.particles)
  return b,(recovered=true,recovery_proposals=proposed,recovery_candidates=candidates,
            recovery_ess=ess,recovery_rejected_trajectories=rejected)
end

mutable struct SurvivalRecoveryPolicy <: Policy
  policy::Policy
  history::Vector{Tuple{Symbol,Any}}
end
SurvivalRecoveryPolicy(p::Policy)=SurvivalRecoveryPolicy(p,Tuple{Symbol,Any}[])
Base.propertynames(::SurvivalRecoveryPolicy)=(:policy,:history,:belief,:filter_log)
Base.getproperty(p::SurvivalRecoveryPolicy,k::Symbol)=
  k in (:belief,:filter_log) ? getproperty(getfield(p,:policy),k) : getfield(p,k)
function reset!(p::SurvivalRecoveryPolicy,pomdp,rng)
  empty!(p.history);reset!(p.policy,pomdp,rng)
end
inform!(p::SurvivalRecoveryPolicy,s0)=inform!(p.policy,s0)
decide(p::SurvivalRecoveryPolicy,pomdp,rng)=decide(p.policy,pomdp,rng)
const NO_RECOVERY=(recovered=false,recovery_proposals=0,recovery_candidates=0,
                   recovery_ess=NaN,recovery_rejected_trajectories=0)
function observe!(p::SurvivalRecoveryPolicy,pomdp,a,o,rng,continuing::Bool)
  continuing || return nothing
  push!(p.history,(a,o))
  try
    observe!(p.policy,pomdp,a,o,rng,true)
    p.filter_log[end]=merge(p.filter_log[end],NO_RECOVERY)
  catch ex
    ex isa FilterSupportFailure || rethrow()
    b,diag=try
      recover_history(pomdp,p.history,p.policy.n_particles,rng; known_mp=fixed_payload(p.policy))
    catch recovery_error
      if recovery_error isa RecoveryExhausted
        println(stderr,sprint(showerror,recovery_error));throw(ex)
      end
      rethrow()
    end
    p.policy.belief=b
    st=(mp_mean=mean_mp(b),mp_sd=sd_mp(b),n_rejuv=0,resampled=true,ess=diag.recovery_ess,
        underflow=false,removed_terminal_mass=ex.removed_terminal_mass,
        surviving_count=ex.surviving_count,rejected_roughening_proposals=0,
        revived_trajectories=0,terminal_mass=0.0,support_failure=true)
    push!(p.filter_log,merge(st,diag))
  end
  nothing
end
