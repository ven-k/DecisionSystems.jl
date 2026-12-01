using Test
include(joinpath(@__DIR__,"recovery_suite.jl"))
const P=build_pomdp()
@testset "Warehouse full-history recovery" begin
  b,st=recover_history(P,Tuple{Symbol,Any}[],5000,Xoshiro(3);candidates=10000)
  @test isapprox(mean_mp(b),45.;atol=1.)
  @test st.recovery_ess≈10000
  @test terminal_mass(b,P)==0
  s=rand(Xoshiro(123),initialstate(P));history=Tuple{Symbol,Any}[]
  for a in [:fast,:slow,:stop,:fast]
    sp=only(propagate_particles(P,[s],a));o=rand(Xoshiro(length(history)),observe_fn(sp))
    push!(history,(a,o));s=sp
  end
  b,st=recover_history(P,history,60,Xoshiro(1))
  b2,st2=recover_history(P,history,60,Xoshiro(1))
  @test b.particles==b2.particles && b.weights==b2.weights && st==st2
  @test terminal_mass(b,P)==0
  @test all(p->0<=p.mp<=90,b.particles)
  @test all(p->p.se>0,b.particles)
  @test_throws RecoveryExhausted recover_history(P,history,60,Xoshiro(1);max_proposals=1)
end
@testset "Unsupported payload-prior seed 30, replicate 3" begin
  @test POLICY_SALT==UInt64(13787848793156543929)
  out=joinpath(@__DIR__,"../../paper/t1t2/corrected-v1/warehouse/recovery-validation");mkpath(out)
  e1=run_episode(P,POLICY_MAKERS["payload-prior"](),SEED+30)
  e2=run_episode(P,POLICY_MAKERS["payload-prior"](),SEED+30)
  @test e1.ret==e2.ret && e1.actions==e2.actions
  @test any(f->f.recovered,e1.flog)
  @test all(f->f.terminal_mass==0 && f.revived_trajectories==0,e1.flog)
  open(joinpath(out,"replay.txt"),"w") do io
    println(io,"ret=",e1.ret," actions=",e1.actions)
    for (block,f) in enumerate(e1.flog)
      f.recovered && println(io,"block=",block," proposals=",f.recovery_proposals," candidates=",f.recovery_candidates," ess=",f.recovery_ess," rejected_trajectories=",f.recovery_rejected_trajectories)
    end
  end
end
