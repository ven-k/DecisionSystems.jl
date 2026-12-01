using Test
include(joinpath(@__DIR__,"recovery_suite.jl"))
const P=build_pomdp()
@testset "History-based recovery" begin
  history=[(:run,NO_OBS),(:run,NO_OBS),(:repair,NO_OBS),(:run,NO_OBS)]
  b,st=recover_history(P,history,50,Xoshiro(1))
  b2,st2=recover_history(P,history,50,Xoshiro(1))
  @test b.particles==b2.particles && b.weights==b2.weights && st==st2
  @test length(b.particles)==50 && sum(b.weights)≈1
  @test terminal_mass(b,P)==0
  @test st.recovery_candidates==512
  for p in b.particles
    s=(a=A0,C=p.C)
    for (a,o) in history
      s=only(propagate_particles(P,[s],a));@test !isterminal(P,s)
    end
    @test s==p
  end
  @test_throws RecoveryExhausted recover_history(P,history,50,Xoshiro(1);max_proposals=1)
  # When history has no data, the proposal is exactly the physical prior.
  b,_=recover_history(P,Tuple{Symbol,Float64}[],5000,Xoshiro(2);candidates=10000)
  @test isapprox(mean_C(b),C_PRIOR_MEAN;rtol=.03)
  @test all(p->p.a==A0,b.particles)
end
@testset "Previously unsupported episodes are replayable" begin
  out=joinpath(@__DIR__,"../../paper/t1t2/corrected-v1/crack/recovery-validation");mkpath(out)
  open(joinpath(out,"replays.csv"),"w") do io
    println(io,"policy,seed_index,return,recoveries,max_terminal_mass")
    for (name,i) in [("oracle-c",167),("oracle-state",104),("oracle-state",105)]
      t=NamedTuple[];e=run_episode(P,POLICY_MAKERS[name](),SEED+i;trace=t)
      t2=NamedTuple[];e2=run_episode(P,POLICY_MAKERS[name](),SEED+i;trace=t2)
      @test e==e2
      @test any(r->r.recovered,t)
      @test all(r->r.root_terminal_mass==0 && r.terminal_mass==0,t)
      println(io,join((name,i,e.ret,count(r->r.recovered,t),maximum(r.root_terminal_mass for r in t)),','));flush(io)
    end
  end
end
