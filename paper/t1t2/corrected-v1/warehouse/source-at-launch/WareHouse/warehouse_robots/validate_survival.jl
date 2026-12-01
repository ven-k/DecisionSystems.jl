using Test
include(joinpath(@__DIR__,"run.jl"))
const P=build_pomdp()
@testset "Warehouse survival and proposal provenance" begin
  s=rand(Xoshiro(1),initialstate(P));@test !isterminal(P,s)
  terminal=merge(s,(se=SE_CROSS,sm=ntuple(_->SM_CROSS+R_COLL,K_MOVERS)))
  @test isterminal(P,terminal)
  o=rand(Xoshiro(1),observation(P,s,:slow,s))
  for seed in 1:100
    b=Belief([s,s],[.4,.6])
    st=condition_predictions!(b,P,[s,terminal],o,Xoshiro(seed))
    @test st.removed_terminal_mass == .6
    @test st.surviving_count == 1
    @test terminal_mass(b,P) == 0
    @test st.revived_trajectories == 0
    @test all(i->b.weights[i]==0 || b.particles[i].se==s.se,eachindex(b.weights))
  end
  b=Belief([s],[1.])
  @test_throws FilterSupportFailure condition_predictions!(b,P,[terminal],o,Xoshiro(1))
  @test b.particles == [s] && b.weights == [1.]
  @test update!(b,P,:slow,o,Xoshiro(1);continuing=false) === nothing
  # Sensor log density agrees where ordinary products are representable.
  @test exp(observation_loglikelihood(s,o)) ≈ pdf(observe_fn(s),o)
  # A lidar proposal near contact must not create a live-root collision.
  near=merge(terminal,(sm=ntuple(_->SM_CROSS+R_COLL+.4,K_MOVERS),))
  @test !isterminal(P,near)
  obs=(se=near.se,ve=near.ve,sm=ntuple(_->SM_CROSS,K_MOVERS))
  for seed in 1:100
    b=Belief([near],[1.]);rejuvenate!(b,obs,Xoshiro(seed);pomdp=P)
    @test terminal_mass(b,P)==0
  end
end
@testset "Corrected warehouse replay" begin
  for i in 1:3
    t1=Any[];t2=Any[]
    e1=run_episode(P,BeliefPlanner(),SEED+i;trace=t1)
    e2=run_episode(P,BeliefPlanner(),SEED+i;trace=t2)
    @test e1.ret==e2.ret && e1.actions==e2.actions
    @test all(t->terminal_mass(t.belief,P)==0,t1)
    @test all(f->f.terminal_mass==0 && f.revived_trajectories==0,e1.flog)
  end
end
