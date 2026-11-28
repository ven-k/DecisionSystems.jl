using Statistics, Printf
import POMDPTools.POMDPDistributions: Distributions

const RUNS = get(ENV, "RUNS", joinpath(@__DIR__, "runs"))
const COMPANION = get(ENV, "COMPANION", joinpath(@__DIR__, "..", "companion", "warehouse"))

function read_csv(path)
  lines = readlines(path)
  hdr = Symbol.(split(lines[1], ','))
  [NamedTuple{Tuple(hdr)}(Tuple(split(l, ','))) for l in lines[2:end] if !isempty(l)]
end

function load(dir, prefix)
  rows = vcat([read_csv(joinpath(dir, f)) for f in readdir(dir)
               if startswith(f, prefix) && endswith(f, ".csv")]...)
  eps = Dict{String,Dict{Int,Any}}()
  for r in rows
    arm = get!(eps, String(r.policy), Dict{Int,Any}())
    i = parse(Int, r.seed_index)
    haskey(arm, i) && error("Duplicate policy/seed in $dir")
    arm[i] = r
  end
  eps
end

pf(x) = parse(Float64, x)
t975(nu) = Distributions.quantile(Distributions.TDist(nu), 0.975)
function mean_ci(x)
  n = length(x); m = mean(x); h = t975(n - 1) * std(x) / sqrt(n)
  m, m - h, m + h
end
logbinom(n, k) = sum(log, (n-k+1):n; init = 0.0) - sum(log, 1:k; init = 0.0)
binom_pmf(n, k, p) = p == 0 ? float(k == 0) : p == 1 ? float(k == n) :
  exp(logbinom(n, k) + k * log(p) + (n - k) * log1p(-p))
binom_cdf(n, k, p) = k < 0 ? 0.0 : sum(binom_pmf(n, j, p) for j in 0:min(k, n))
function bisect(f, lo, hi; iters = 200)
  for _ in 1:iters
    mid = (lo + hi) / 2
    f(mid) ? (hi = mid) : (lo = mid)
  end
  (lo + hi) / 2
end
function cp_ci(k, n; alpha = 0.05)
  lo = k == 0 ? 0.0 : bisect(p -> 1 - binom_cdf(n, k - 1, p) >= alpha / 2, 0.0, 1.0)
  hi = k == n ? 1.0 : bisect(p -> binom_cdf(n, k, p) <= alpha / 2, 0.0, 1.0)
  lo, hi
end
mcnemar_p(b, c) = (n = b + c; n == 0 ? 1.0 : min(1.0, 2 * binom_cdf(n, min(b, c), 0.5)))

mine = load(RUNS, "episodes_w")
theirs = load(COMPANION, "episodes_")
seeds(d) = sort(collect(keys(d)))

println("# Stock POMDPs.jl components on the warehouse decision system: results\n")
println("Inputs: archived stock runs and the corrected single-mover companion data. Decision time is the mean of episode means.\n")
println("## Checks\n")
if haskey(mine, "slow-zone") && haskey(theirs, "slow-zone")
  ss = seeds(mine["slow-zone"])
  close_(x, y) = abs(pf(x) - pf(y)) < 1e-7
  same = count(i -> haskey(theirs["slow-zone"], i) && close_(mine["slow-zone"][i].ret, theirs["slow-zone"][i].ret) &&
                    mine["slow-zone"][i].actions == theirs["slow-zone"][i].actions &&
                    close_(mine["slow-zone"][i].mp, theirs["slow-zone"][i].mp), ss)
  same == 200 || error("Paired baseline mismatch")
  println("- Pairing: slow-zone reruns here match the companion study's per-seed return (to 1e-7, the printed ",
          "precision), action string and payload on $(same) of $(length(ss)) seeds.")
end
if haskey(mine, "pf-pomcpow") && haskey(mine, "pf-pomcpow-pool")
  a, b = mine["pf-pomcpow"], mine["pf-pomcpow-pool"]
  ss = intersect(seeds(a), seeds(b))
  same = count(i -> a[i].ret == b[i].ret && a[i].actions == b[i].actions, ss)
  ncoll = count(i -> a[i].collided == "1", ss)
  same == 200 || error("Pool equivalence check failed")
  println("- P5 end to end: pooled and unpooled pf-pomcpow episodes have identical returns and action ",
          "strings on $(same) of $(length(ss)) seeds ($(ncoll) of them end in a collision).")
end
println()

println("## Per policy\n")
println("| policy | source | n | mean return [95% CI] | collisions (rate; exact 95% CI) | goal | stops/ep | blocks/ep | decision s, mean / max | decisions ≤ 0.5 s | fallbacks | depleted updates | refused filter updates (episodes) | final payload sd, kg (median) |")
println("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
function row(name, src, d)
  ss = seeds(d); n = length(ss)
  r = [pf(d[i].ret) for i in ss]
  m, lo, hi = mean_ci(r)
  k = count(i -> d[i].collided == "1", ss); clo, chi = cp_ci(k, n)
  g = count(i -> d[i].reached == "1", ss)
  st = mean(pf(d[i].n_stop) for i in ss); bl = mean(pf(d[i].blocks) for i in ss)
  if hasproperty(d[ss[1]], :dec_mean_s)
    dm = mean(pf(d[i].dec_mean_s) for i in ss); dx = maximum(pf(d[i].dec_max_s) for i in ss)
    fr = sum(pf(d[i].frac_dec_le_0p5) * pf(d[i].blocks) for i in ss) / sum(pf(d[i].blocks) for i in ss)
    fb = sum(parse(Int, d[i].n_fallback) for i in ss); dp = sum(parse(Int, d[i].n_depleted) for i in ss)
    fe = count(i -> hasproperty(d[i], :n_filter_error) && parse(Int, d[i].n_filter_error) > 0, ss)
    fes = sum((hasproperty(d[i], :n_filter_error) ? parse(Int, d[i].n_filter_error) : 0) for i in ss)
    fet = "$(fes) ($(fe))"
    sds = filter(!isnan, [pf(d[i].mp_post_sd) for i in ss])
    sdm = isempty(sds) ? "n/a" : @sprintf("%.2f", median(sds))
    lat = @sprintf("%.3f / %.2f", dm, dx); frs = @sprintf("%.1f%%", 100fr)
  else
    lat = "n/a"; frs = "n/a"; fb = "n/a"; dp = "n/a"; sdm = "n/a"; fet = "n/a"
  end
  @printf("| %s | %s | %d | %.2f [%.2f, %.2f] | %d/%d (%.1f%%; %.1f–%.1f%%) | %d/%d | %.2f | %.1f | %s | %s | %s | %s | %s | %s |\n",
          name, src, n, m, lo, hi, k, n, 100k / n, 100clo, 100chi, g, n, st, bl, lat, frs, fb, dp, fet, sdm)
end
for name in ["slow-zone", "pf-pomcpow", "pf-pomcpow-pool", "pf-pomcpow-raw"]
  seeds(mine[name]) == collect(1:200) || error("Incomplete stock run: $name")
  row(name, "this run", mine[name])
end
for name in ["slow-zone", "planner", "pomcpow"]
  seeds(theirs[name]) == collect(1:200) || error("Incomplete companion run: $name")
  row(name, "the companion study", theirs[name])
end
