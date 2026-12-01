# Diagnostic: on an episode the planner loses, is the collision ever priced?
# Print Q(:fast), Q(:slow), Q(:stop) each block next to the true state.
#
# This is the next diagnostic to run on the planner-loses-to-baseline problem
# (STATUS.md). It was written but has NOT been run to completion — the shared
# box was saturated by other users' long-running Julia processes and this got
# ~4% of a core. Run it on an idle machine, ideally without `-t auto`.
#
#   EPISODES=40 julia +1.12 --project=. WareHouse/warehouse_robots/diagnostics.jl
#
# What to look for: whether Q(:stop) ever exceeds Q(:fast) in the blocks before
# the collision. If the three Q-values stay within a fraction of the ~0.5–0.8
# per-block progress reward, the search is not seeing the risk at all, and the
# fix belongs in how the leaf value prices termination — not in more depth.
const HERE = @__DIR__
include(joinpath(HERE, "run.jl"))
using Printf, Statistics

pomdp = build_pomdp()
n = parse(Int, get(ENV, "EPISODES", "40"))

# find a seed where the planner collides
bad = Int[]
for i in 1:n
  r = run_episode(pomdp, BeliefPlanner(), SEED + i)
  r.collided && push!(bad, SEED + i)
end
println("planner collides on seeds: ", bad)
isempty(bad) && exit()

function dump_episode(pomdp, seed)
  policy = BeliefPlanner()
  rng  = Xoshiro(seed)
  prng = policy_seed(seed)
  reset!(policy, pomdp, prng)
  s = rand(rng, initialstate(pomdp))
  @printf("\nseed %d — true mp=%.0f kg, mover vc=%s m/s, sm0=%s\n\n",
          seed, s.mp, join((@sprintf("%.2f", v) for v in s.vc), ","),
          join((@sprintf("%.2f", v) for v in s.sm), ","))
  @printf("%5s %6s %6s %6s %5s %6s | %8s %8s %8s  %s\n",
          "t", "se", "ve", "sm", "vis", "E[sm]", "Q fast", "Q slow", "Q stop", "chose")
  for blk in 1:MAXBLOCK
    qs = [q_value(policy, pomdp, policy.belief, a, policy.depth, prng) for a in ACTIONS]
    a = ACTIONS[argmax(qs)]
    sp = rand(rng, transition(pomdp, s, a))
    o  = rand(rng, observation(pomdp, s, a, sp))
    # nearest lane still ahead of the ego is the one worth watching
    k = argmin([abs((SE_CROSS + lane_y(j)) - s.se) for j in 1:K_MOVERS])
    @printf("%5.1f %6.2f %6.2f %6.2f %5s %6.2f | %8.2f %8.2f %8.2f  %s\n",
            (blk - 1) * DT, s.se, s.ve, s.sm[k],
            visible(s.se, s.sm[k], k) ? "yes" : "no",
            mean_sm(policy.belief, k), qs[1], qs[2], qs[3], a)
    observe!(policy, pomdp, a, o, prng, !isterminal(pomdp,sp))
    if isterminal(pomdp, sp)
      println(collided(sp) ? ">>> COLLISION" : ">>> goal")
      return
    end
    s = sp
  end
end

dump_episode(pomdp, bad[1])
