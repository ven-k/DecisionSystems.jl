include(joinpath(@__DIR__, "run.jl"))
pomdp = build_pomdp()
expected = [16.6362686496, 17.0025356698, 16.1697398921]
open(joinpath(@__DIR__, "..", "crack", "validation", "baseline_replay.csv"), "w") do io
  println(io, "seed_index,ret,live_roots_with_terminal_mass,max_terminal_mass")
  for i in 1:3
    policy = BeliefPlanner(branch_obs=false)
    rng = Xoshiro(SEED+i); prng = policy_seed(SEED+i)
    reset!(policy,pomdp,prng); s=rand(rng,initialstate(pomdp)); inform!(policy,s)
    total=0.; disc=1.; bad=0; massmax=0.
    for block in 1:MAXBLOCK
      mass=sum(w*isterminal(pomdp,p) for (p,w) in zip(policy.belief.particles,policy.belief.weights))
      bad += mass>0; massmax=max(massmax,mass)
      a=decide(policy,pomdp,prng); sp=rand(rng,transition(pomdp,s,a)); o=rand(rng,observation(pomdp,s,a,sp))
      total+=disc*reward(pomdp,s,a,sp); disc*=DISCOUNT
      observe!(policy,pomdp,a,o,prng)
      isterminal(pomdp,sp) && break
      s=sp
    end
    @assert isapprox(total,expected[i];atol=1e-9)
    println(io,join((i,total,bad,massmax),',')); flush(io)
    println((i,total,bad,massmax))
  end
end
