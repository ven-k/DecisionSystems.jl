include(joinpath(@__DIR__, "run.jl"))
using Statistics, Printf, Random

const MP_PRIOR_MEAN = 45.0

freeze_mp(p::Particle, m) = merge(p, (mp = m,))

function probe(pomdp, seed)
  rng = Xoshiro(seed); prng = policy_seed(seed)
  pol = SlowZoneStop(3.0, 4.0); reset!(pol, pomdp, prng)
  s = rand(rng, initialstate(pomdp))
  bfull = init_belief(pomdp, 60, Xoshiro(seed + 1))
  bfrz  = Belief([freeze_mp(p, MP_PRIOR_MEAN) for p in bfull.particles], copy(bfull.weights))
  rf = Xoshiro(seed + 2); rz = Xoshiro(seed + 3)
  rows = NamedTuple[]
  for blk in 1:MAXBLOCK
    a = decide(pol, pomdp, prng)
    sp = rand(rng, transition(pomdp, s, a))
    o  = rand(rng, observation(pomdp, s, a, sp))
    observe!(pol, pomdp, a, o, prng, !isterminal(pomdp,sp))
    update!(bfull, pomdp, a, o, rf;continuing=!isterminal(pomdp,sp))
    update!(bfrz, pomdp, a, o, rz;continuing=!isterminal(pomdp,sp))
    for i in eachindex(bfrz.particles)
      bfrz.particles[i] = freeze_mp(bfrz.particles[i], MP_PRIOR_MEAN)
    end
    push!(rows, (blk = blk, a = a, mp = sp.mp,
                 efull_se = wmean(bfull, p -> p.se) - sp.se,
                 efrz_se  = wmean(bfrz,  p -> p.se) - sp.se,
                 efull_ve = wmean(bfull, p -> p.ve) - sp.ve,
                 efrz_ve  = wmean(bfrz,  p -> p.ve) - sp.ve,
                 mfull = mean_mp(bfull),
                 sdfull = sqrt(max(wmean(bfull, p -> (p.mp - mean_mp(bfull))^2), 0.0))))
    isterminal(pomdp, sp) && break
    s = sp
  end
  return rows
end

pomdp = build_pomdp()
t0 = time()
allrows = []
for i in 1:12
  r = probe(pomdp, SEED + i)
  push!(allrows, r)
  last = r[end]
  @printf("seed %d mp=%5.1f blocks=%2d | max|se err| full %.3f frozen %.3f | max|ve err| full %.3f frozen %.3f | final mp est %.1f sd %.1f\n",
          SEED + i, last.mp, length(r),
          maximum(abs(x.efull_se) for x in r), maximum(abs(x.efrz_se) for x in r),
          maximum(abs(x.efull_ve) for x in r), maximum(abs(x.efrz_ve) for x in r),
          last.mfull, last.sdfull)
end
println("probe took ", round(time() - t0, digits = 1), " s")
