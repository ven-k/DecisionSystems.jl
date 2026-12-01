# Pre-launch controller check for paper/t1t2/ce-margin-v1/PLAN.md.
using Test
include(joinpath(@__DIR__, "run.jl"))

pick(b, q) = only(quantile_particle(b, q).particles)

@testset "quantile_particle" begin
  b = Belief([(a = 3.0, C = 1.0), (a = 1.0, C = 1.0), (a = 2.0, C = 1.0)], [0.8, 0.1, 0.1])
  @test pick(b, 1.0)  == (a = 3.0, C = 1.0)      # q = 1 is the max-a particle
  @test pick(b, 0.10) == (a = 1.0, C = 1.0)      # cumulative weight reaches q exactly
  @test pick(b, 0.15) == (a = 2.0, C = 1.0)
  @test pick(b, 0.21) == (a = 3.0, C = 1.0)      # weights, not counts, set the quantile
  # After a repair every a equals A0: C breaks the tie.
  r = Belief([(a = A0, C = 2.0), (a = A0, C = 5.0), (a = A0, C = 1.0)], fill(1 / 3, 3))
  @test pick(r, 1.0)  == (a = A0, C = 5.0)
  @test pick(r, 0.5)  == (a = A0, C = 2.0)
  @test pick(r, 1 / 3) == (a = A0, C = 1.0)      # float round-off at the boundary is tolerated
  @test length(quantile_particle(r, 0.9).weights) == 1 && only(quantile_particle(r, 0.9).weights) == 1.0
end

@testset "BeliefPlanner :ce_quantile view" begin
  @test_throws ArgumentError BeliefPlanner(view = :ce_quantile)          # q is required
  @test_throws ArgumentError BeliefPlanner(view = :ce_quantile, q = 0.0)
  @test_throws ArgumentError BeliefPlanner(view = :ce_quantile, q = 1.5)
  p = BeliefPlanner(view = :ce_quantile, q = 0.9)
  p.belief = Belief([(a = 1.0, C = 1.0), (a = 2.0, C = 1.0), (a = 4.0, C = 1.0)], [0.5, 0.3, 0.2])
  @test only(planner_belief(p).particles) == (a = 4.0, C = 1.0)
  p.q = 0.8
  @test only(planner_belief(p).particles) == (a = 2.0, C = 1.0)
  @test BeliefPlanner().q === NaN || isnan(BeliefPlanner().q)            # default views unaffected
  for name in ("ce-q50", "ce-q75", "ce-q90", "ce-q95", "ce-q100")
    @test POLICY_MAKERS[name]().view === :ce_quantile
  end
end
