using Test
include(joinpath(@__DIR__, "run.jl"))
const P = build_pomdp()
@testset "Survival conditioning" begin
  b = Belief([(a=.002,C=C0),(a=.003,C=C0),(a=A_CRIT,C=C0)], [.2,.3,.5])
  st = condition_live!(b,P,:run,NO_OBS)
  @test b.weights ≈ [.4,.6,0.]
  @test st.removed_terminal_mass == .5
  @test st.surviving_count == 2
  @test st.ess ≈ 1/(.4^2+.6^2)
  b = Belief([(a=.002,C=C0),(a=.003,C=C0),(a=A_CRIT,C=C0)], [.2,.3,.5])
  expected = [.2pdf(NoisyReading(.002,obs_sigma(.002)),.0025), .3pdf(NoisyReading(.003,obs_sigma(.003)),.0025),0.]
  expected ./= sum(expected)
  condition_live!(b,P,:inspect,.0025)
  @test b.weights ≈ expected
  # Every ordinary likelihood underflows here, but log normalization remains valid.
  condition_live!(b,P,:inspect,1.)
  @test sum(b.weights) ≈ 1
  @test terminal_mass(b,P) == 0
  for seed in 1:20
    resample!(b,Xoshiro(seed)); @test terminal_mass(b,P) == 0
  end
  impossible = Belief([(a=A_CRIT,C=C0)], [1.])
  @test_throws FilterSupportFailure condition_live!(impossible,P,:run,NO_OBS)
  @test_throws AssertionError update!(impossible,P,:repair,NO_OBS,Xoshiro(1);continuing=true)
  @test update!(impossible,P,:run,NO_OBS,Xoshiro(1);continuing=false) === nothing
  e = run_episode(P,RunToFailure(),SEED+1)
  @test e.ruptured && e.blocks > 0 && isfinite(e.ret)
end
@testset "Nominal leaf budgets" begin
  for (branch,nleaf,expected) in [(true,8,288),(false,8,32),(false,72,288)]
    p=BeliefPlanner(branch_obs=branch,n_leaf=nleaf)
    p.belief=Belief([(a=A0,C=1e-15)],[1.])
    decide(p,P,Xoshiro(1))
    @test p.rollout_starts == expected
    @test p.transition_evaluations > expected
  end
end
@testset "Known C reconstructs operation and repair" begin
  p=KnownC(); inform!(p,(a=A0,C=C0)); s=(a=A0,C=C0)
  oracle=BeliefPlanner(view=:oracle_state)
  for (block,a) in enumerate([:run,:run,:repair,:run,:inspect,:repair,:run])
    see_state!(p,(a=.049,C=999.)) # generic no-op: current truth must not leak
    @test only(p.planner.belief.particles) == s
    see_state!(oracle,s)
    qk=[q_value(p.planner,P,planner_belief(p.planner),a,2,Xoshiro(11)) for a in actions(P)]
    qo=[q_value(oracle,P,planner_belief(oracle),a,2,Xoshiro(11)) for a in actions(P)]
    @test qk ≈ qo atol=1e-10
    @test decide(p,P,Xoshiro(11)) == decide(oracle,P,Xoshiro(11))
    sp=rand(Xoshiro(block),transition(P,s,a))
    observe!(p,P,a,NO_OBS,Xoshiro(block),true)
    @test only(p.planner.belief.particles) == sp
    @test only(p.planner.belief.particles).C == C0
    s=sp
  end
end
@testset "Corrected deterministic replay" begin
  out=get(ENV,"VALIDATION_OUT",joinpath(@__DIR__,"../../paper/t1t2/corrected-v1/crack/validation"))
  mkpath(out)
  open(joinpath(out,"corrected_replay.csv"),"w") do io
    println(io,"seed_index,ret,actions,max_root_terminal_mass")
    for i in 1:3
      t1=NamedTuple[]; t2=NamedTuple[]
      e1=run_episode(P,BeliefPlanner(branch_obs=false),SEED+i;trace=t1)
      e2=run_episode(P,BeliefPlanner(branch_obs=false),SEED+i;trace=t2)
      @test e1 == e2
      @test all(r->r.root_terminal_mass==0 && r.terminal_mass==0,t1)
      @test [r.rollout_starts for r in t1] == [r.rollout_starts for r in t2]
      println(io,join((i,e1.ret,e1.actions,maximum(r.root_terminal_mass for r in t1)),','))
    end
  end
end
