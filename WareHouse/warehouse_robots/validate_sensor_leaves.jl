# Pre-launch check for the sensor-limited leaves of paper/t1t2/probing-v1/PLAN.md.
using Test
include(joinpath(@__DIR__, "run.jl"))

# Ego at (0, se-10), mover k=1 at (sm-12, 0), rack [-5,-1.2]². se=2, sm=4 puts the
# rack between them; se=10 puts the ego on the mover's lane, in clear sight.
s_occ = (se = 2.0, ve = 1.0, xe = 0.3, mp = 40.0, sm = (4.0,), vm = (1.5,), xm = (0.1,), vc = (1.2,))
s_vis = merge(s_occ, (se = 10.0,))
g     = (se = 9.0, ve = 0.2, xe = 0.0, mp = 60.0, sm = (7.0,), vm = (0.9,), xm = (0.5,), vc = (0.8,))

@testset "sensed_view" begin
  @test K_MOVERS == 1
  @test !visible(s_occ.se, s_occ.sm[1], 1) && visible(s_vis.se, s_vis.sm[1], 1)
  # Occluded: ego fields true, mover fields and payload from the guess.
  @test sensed_view(s_occ, g) == (se = 2.0, ve = 1.0, xe = 0.3, mp = 60.0, sm = (7.0,), vm = (0.9,), xm = (0.5,), vc = (0.8,))
  # Visible: ego and mover fields true, payload (never sensed directly) from the guess.
  @test sensed_view(s_vis, g) == (se = 10.0, ve = 1.0, xe = 0.3, mp = 60.0, sm = (4.0,), vm = (1.5,), xm = (0.1,), vc = (1.2,))
  @test sensed_view(s_occ, g) isa Particle
end

@testset "BeliefPlanner leaf option" begin
  @test BeliefPlanner().leaf === :state
  @test_throws ArgumentError BeliefPlanner(leaf = :bogus)
  sl, cm = POLICY_MAKERS["planner-sl"](), POLICY_MAKERS["planner-olf-cm-sl"]()
  @test sl.leaf === :sensor && sl.branch_obs && sl.depth == 2 && sl.n_leaf == 24
  @test cm.leaf === :sensor && !cm.branch_obs && cm.depth == 2 && cm.n_leaf == 144
  d3, cm3 = POLICY_MAKERS["planner-d3"](), POLICY_MAKERS["planner-olf-cm-d3"]()
  @test d3.leaf === :state && d3.branch_obs && d3.depth == 3 && d3.n_leaf == 24
  @test cm3.leaf === :state && !cm3.branch_obs && cm3.depth == 3 && cm3.n_leaf == 864
  # Nominal leaf-rollout counts match within each pair.
  @test 3 * 6 * 3 * 6 * 3 * d3.n_leaf == 3 * 3 * 3 * cm3.n_leaf
  @test 3 * 6 * 3 * sl.n_leaf == 3 * 3 * cm.n_leaf
  # Same rng → same sensor-limited rollout value.
  P = build_pomdp(); s0 = rand(Xoshiro(1), initialstate(P)); g0 = rand(Xoshiro(2), initialstate(P))
  @test rollout_value_sensor(sl, P, s0, g0, Xoshiro(5)) == rollout_value_sensor(sl, P, s0, g0, Xoshiro(5))
  # With the guess equal to the truth, sensing is exact: the rollout matches the state rollout's value.
  @test rollout_value_sensor(sl, P, s0, s0, Xoshiro(5)) ≈ rollout_value(sl, P, s0, Xoshiro(5))
end
