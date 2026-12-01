using Test
include(joinpath(@__DIR__, "recovery_suite.jl"))

const P = build_pomdp()

@testset "Known payload at initialization, update and full-history recovery" begin
  @test K_MOVERS == 1
  seed = SEED + 1
  env_rng = Xoshiro(seed)
  s = rand(env_rng, initialstate(P))
  mp = s.mp
  rng = policy_seed(seed)
  policy = POLICY_MAKERS["known-payload"]()
  p = policy.policy
  @test (p.n_particles, p.depth, p.n_obs, p.n_leaf, p.roll_h) == (60, 2, 6, 24, 20)
  @test p.view == :full && p.branch_obs && p.leaf == :state
  reset!(policy, P, rng)
  prior = copy(p.belief.particles)
  # Providing this single field catches accidental use of any other truth field.
  inform!(policy, (mp=mp,))
  @test planner_belief(p) === p.belief
  @test p.belief.particles == [merge(q, (mp=mp,)) for q in prior]
  @test std(q.sm[1] for q in p.belief.particles) > 0
  @test std(q.vc[1] for q in p.belief.particles) > 0
  @test terminal_mass(p.belief, P) == 0
  println("Initial mover position SD = ", std(q.sm[1] for q in prior),
          " m, command SD = ", std(q.vc[1] for q in prior), " m/s")

  # Mover roughening uses the same draws, resampling and lidar proposals preserve mp.
  q = first(p.belief.particles)
  rq = roughen(q, Xoshiro(21), mp)
  @test rq == merge(roughen(q, Xoshiro(21)), (mp=mp,))
  @test rq.sm != q.sm && rq.vc != q.vc
  synthetic = deepcopy(p.belief)
  @test rejuvenate!(synthetic, (sm=(SM_CROSS,),), Xoshiro(2); pomdp=P) > 0
  resample!(synthetic, Xoshiro(3))
  @test all(q -> q.mp == mp, synthetic.particles)

  for (step, a) in enumerate((:fast, :slow))
    sp = rand(env_rng, transition(P, s, a))
    o = rand(env_rng, observation(P, s, a, sp))
    @test !isterminal(P, sp)
    if step == 2
      # Every input is live but reaches the goal on the next prediction.
      near_goal = merge(first(p.belief.particles), (se=S_GOAL-1e-4, ve=1.6))
      @test !isterminal(P, near_goal) && isterminal(P, only(propagate_particles(P, [near_goal], a)))
      fill!(p.belief.particles, near_goal)
    end
    observe!(policy, P, a, o, rng, true)
    @test all(q -> q.mp == mp, p.belief.particles)
    @test terminal_mass(planner_belief(p), P) == 0
    @test p.filter_log[end].recovered == (step == 2)
    s = sp
  end
  recovered = last(p.filter_log)
  @test length(policy.history) == 2 && recovered.recovery_candidates == 512
  @test std(q.sm[1] for q in p.belief.particles) > 0
  println("Forced recovery after two observations, proposals = ", recovered.recovery_proposals,
          ", candidates = ", recovered.recovery_candidates, ", ESS = ", recovered.recovery_ess)
end

@testset "Ordinary planner replays the archived seed at CSV precision" begin
  @test POLICY_SALT == 0
  archive = joinpath(@__DIR__, "../../paper/t1t2/corrected-v1/warehouse/runs/episodes_planner_1-50.csv")
  header, row = split.(readlines(archive)[1:2], ',')
  archived = Dict(zip(header, row))
  e = run_episode(P, POLICY_MAKERS["planner"](), SEED + 1)
  @test string(e.seed) == archived["seed"]
  for field in (:ret, :mp, :sm0, :vc0)
    @test @sprintf("%.10g", getproperty(e, field)) == archived[string(field)]
  end
  @test e.actions == archived["actions"]
  @test all(f -> f.terminal_mass == 0 && f.revived_trajectories == 0, e.flog)
  println("Ordinary planner replay matched at seed ", e.seed, ", salt ", POLICY_SALT,
          ", actions ", e.actions, ", return ", e.ret, ", initial (mp, sm, vc) ", (e.mp, e.sm0, e.vc0))
end
