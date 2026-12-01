# Statistics for the crack-inspection paired suite written by
# `MODE=paired examples/crack_inspection/run.jl` (THEME-PLAN T1/T2, second domain).
# Reads every episodes_*.csv in RUNS, merges seed chunks, checks the pairing
# (same seeds, same true C per seed for every policy), and writes RESULTS.md +
# paired_differences.csv into OUT. No physics is loaded. Statistics functions are
# copied from WareHouse/warehouse_robots/analyze.jl.
#
#   RUNS=paper/t1t2/crack/runs OUT=paper/t1t2/crack julia --project=WareHouse/warehouse_robots/env \
#        examples/crack_inspection/analyze.jl

using Statistics, Printf, Random
include(joinpath(@__DIR__, "../../paper/t1t2/seed_statistics.jl"))

const RUNS = get(ENV, "RUNS", joinpath(@__DIR__, "results"))
const OUT  = get(ENV, "OUT", RUNS)

# --- CSV --------------------------------------------------------------------------
function read_csv(path)
  lines = readlines(path)
  hdr = Symbol.(split(lines[1], ','))
  [NamedTuple{Tuple(hdr)}(Tuple(split(l, ','))) for l in lines[2:end] if !isempty(l)]
end
pf(x) = parse(Float64, x)
pi_(x) = parse(Int, x)

function load_episodes(dir)
  rows = vcat([read_csv(joinpath(dir, f)) for f in readdir(dir)
               if startswith(f, "episodes_") && endswith(f, ".csv")]...)
  eps = Dict{String,Vector{NamedTuple}}()
  for r in rows
    e = (seed_index = pi_(r.seed_index), seed = pi_(r.seed), ret = pf(r.ret),
         ruptured = r.ruptured == "1", n_inspect = pi_(r.n_inspect), n_repair = pi_(r.n_repair),
         blocks = pi_(r.blocks), C = pf(r.C_true), wall_s = pf(r.wall_s), actions = String(r.actions))
    push!(get!(eps, String(r.policy), NamedTuple[]), e)
  end
  for v in values(eps); sort!(v, by = e -> e.seed_index); end
  return eps
end

# --- Statistics (copied from WareHouse/warehouse_robots/analyze.jl) -----------------
t975(nu) = Distributions.quantile(Distributions.TDist(nu), 0.975)
function mean_ci(x)
  n = length(x); m = mean(x); h = t975(n - 1) * std(x) / sqrt(n)
  return m, m - h, m + h
end
function boot_ci(x; B = 20_000, rng = Xoshiro(1))
  n = length(x)
  ms = [mean(x[rand(rng, 1:n)] for _ in 1:n) for _ in 1:B]
  return quantile(ms, 0.025), quantile(ms, 0.975)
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
  return (lo + hi) / 2
end
function cp_ci(k, n; alpha = 0.05)
  lo = k == 0 ? 0.0 : bisect(p -> 1 - binom_cdf(n, k - 1, p) >= alpha / 2, 0.0, 1.0)
  hi = k == n ? 1.0 : bisect(p -> binom_cdf(n, k, p) <= alpha / 2, 0.0, 1.0)
  return lo, hi
end
# Exact McNemar. Under p = 0.5 the two tails are equal, so 2 × the lower tail is
# exact; the warehouse copy's `1 - cdf` form cancels catastrophically (negative p)
# once the discordant count is large (here 83 vs 3).
function mcnemar_p(b, c)
  n = b + c
  n == 0 && return 1.0
  return min(1.0, 2 * binom_cdf(n, min(b, c), 0.5))
end

fmt_ci(m, lo, hi; d = 2) = @sprintf("%+.*f [%+.*f, %+.*f]", d, m, d, lo, d, hi)
fmt_pct(k, n) = (lo_hi = cp_ci(k, n); @sprintf("%d/%d (%.1f%%; %.1f–%.1f%%)", k, n, 100k / n, 100lo_hi[1], 100lo_hi[2]))
fmt_rate(k, n) = @sprintf("%d/%d (%.1f%%)", k, n, 100k / n)

# --- Tables -------------------------------------------------------------------------
const ORDER = ["run-to-failure", "periodic", "always-inspect", "planner", "planner-olf", "planner-olf-cm", "ce-mean",
               "ce-map", "prior-c", "oracle-c", "oracle-state"]
const VIEWS = Set(["planner", "planner-olf", "planner-olf-cm", "ce-mean", "ce-map", "prior-c", "oracle-c", "oracle-state"])
const PAIRS = [
  ("planner", "planner-olf-cm", "nominal-leaf-count-matched OLF contrast"),
  ("planner-olf-cm", "ce-mean", "OLF-cm − CE contrast"),
  ("planner", "ce-mean", "T1: belief planning vs CE (mean of (a, C))"),
  ("planner", "planner-olf", "observation-branching contrast within this lookahead and leaf approximation"),
  ("planner-olf", "ce-mean", "OLF − CE contrast"),
  ("planner", "ce-map", "T1 robustness: belief planning vs CE (MAP particle)"),
  ("oracle-state", "planner", "gap to perfect state information (true (a, C)) − full"),
  ("oracle-c", "planner", "root true-C substitution − full (state marginal retained)"),
  ("planner", "prior-c", "root C substitution: full − prior mean"),
  ("oracle-c", "prior-c", "root C substitution: true C − prior mean"),
  ("planner", "periodic", "planner vs tuned periodic incumbent"),
  ("ce-mean", "periodic", "CE (mean) vs tuned periodic incumbent"),
  ("planner", "always-inspect", "planner vs tuned always-inspect"),
]

function policy_table(io, eps, names)
  println(io, "| policy | n | mean return [95% CI] | sd | ruptures (rate; exact 95% CI) | inspections/ep | repairs/ep | blocks/ep | wall s/ep |")
  println(io, "|---|---|---|---|---|---|---|---|---|")
  for p in names
    v = eps[p]; n = length(v); r = [e.ret for e in v]
    m, lo, hi = mean_ci(r)
    @printf(io, "| %s | %d | %.2f [%.2f, %.2f] | %.2f | %s | %.2f | %.2f | %.1f | %.2f |\n",
            p, n, m, lo, hi, std(r), fmt_pct(count(e -> e.ruptured, v), n),
            mean(e.n_inspect for e in v), mean(e.n_repair for e in v), mean(e.blocks for e in v),
            mean(e.wall_s for e in v))
  end
end

function pair_table(io, eps, pairs)
  println(io, "| A − B | what | mean Δreturn [95% t-CI] | bootstrap 95% CI | A better / worse / tied | Δinspections [95% CI] | Δrepairs [95% CI] | ruptures A-only / B-only (exact McNemar p) |")
  println(io, "|---|---|---|---|---|---|---|---|")
  rows = NamedTuple[]
  for (a, b, what) in pairs
    (haskey(eps, a) && haskey(eps, b)) || continue
    A = eps[a]; B = eps[b]
    d = [x.ret - y.ret for (x, y) in zip(A, B)]
    m, lo, hi = mean_ci(d); blo, bhi = boot_ci(d)
    di = mean_ci([x.n_inspect - y.n_inspect for (x, y) in zip(A, B)] .* 1.0)
    dr = mean_ci([x.n_repair - y.n_repair for (x, y) in zip(A, B)] .* 1.0)
    ca = count(i -> A[i].ruptured && !B[i].ruptured, eachindex(A))
    cb = count(i -> !A[i].ruptured && B[i].ruptured, eachindex(A))
    nb = count(>(1e-9), d); nw = count(<(-1e-9), d); nt = length(d) - nb - nw
    @printf(io, "| %s − %s | %s | %s | [%+.2f, %+.2f] | %d / %d / %d | %s | %s | %d / %d (p = %.3g) |\n",
            a, b, what, fmt_ci(m, lo, hi), blo, bhi, nb, nw, nt, fmt_ci(di...), fmt_ci(dr...),
            ca, cb, mcnemar_p(ca, cb))
    push!(rows, (a = a, b = b, n = length(d), mean = m, lo = lo, hi = hi, blo = blo, bhi = bhi,
                 better = nb, worse = nw, tied = nt, rupt_a_only = ca, rupt_b_only = cb))
  end
  return rows
end

runs_of(eps, p) = [eps[q] for q in (p, p * "-r2") if haskey(eps, q)]

function avg_pair_table(io, eps, pairs)
  println(io, "| A − B | runs A, B | mean Δreturn [95% t-CI] | bootstrap 95% CI | ruptures A / B (of all runs) |")
  println(io, "|---|---|---|---|---|")
  for (a, b, what) in pairs
    RA = runs_of(eps, a); RB = runs_of(eps, b)
    (isempty(RA) || isempty(RB)) && continue
    (length(RA) > 1 || length(RB) > 1) || continue
    n = length(RA[1])
    d = [mean(r[i].ret for r in RA) - mean(r[i].ret for r in RB) for i in 1:n]
    m, lo, hi = mean_ci(d); blo, bhi = boot_ci(d)
    ka = sum(count(e -> e.ruptured, r) for r in RA); kb = sum(count(e -> e.ruptured, r) for r in RB)
    @printf(io, "| %s − %s (%s) | %d, %d | %s | [%+.2f, %+.2f] | %s / %s |\n", a, b, what,
            length(RA), length(RB), fmt_ci(m, lo, hi), blo, bhi,
            fmt_rate(ka, n * length(RA)), fmt_rate(kb, n * length(RB)))
  end
end

# Paired Δreturn by tercile of the component's true C (slow / median / fast growth).
function c_breakdown(io, eps, pairs)
  Cs = [e.C for e in eps[first(keys(eps))]]
  q1, q2 = quantile(Cs, 1 / 3), quantile(Cs, 2 / 3)
  bins = [(0.0, q1, "slow C"), (q1, q2, "middle C"), (q2, Inf, "fast C")]
  @printf(io, "Tercile edges of true C: %.3e, %.3e (prior median C0 = 1e-11).\n\n", q1, q2)
  println(io, "| A − B | ", join([b[3] for b in bins], " | "), " |")
  println(io, "|---|---|---|---|")
  for (a, b) in pairs
    (haskey(eps, a) && haskey(eps, b)) || continue
    A = eps[a]; B = eps[b]
    cells = String[]
    for (lo, hi, _) in bins
      idx = [i for i in eachindex(A) if lo <= A[i].C < hi]
      d = [A[i].ret - B[i].ret for i in idx]
      m, l, h = mean_ci(d)
      push!(cells, @sprintf("%+.2f [%+.2f, %+.2f], n=%d, rupt %d vs %d", m, l, h, length(idx),
                            count(i -> A[i].ruptured, idx), count(i -> B[i].ruptured, idx)))
    end
    println(io, "| $a − $b | ", join(cells, " | "), " |")
  end
end

# --- Main -------------------------------------------------------------------------------
function main()
  eps = load_episodes(RUNS)
  corrected = get(ENV,"CORRECTED","0") == "1"
  corrected && validate_correction_suite(eps,RUNS,VIEWS)
  names = [p for q in ORDER for p in (q, q * "-r2") if haskey(eps, p)]
  extra = setdiff(keys(eps), names)
  isempty(extra) || @warn "policies not in ORDER (ignored): $(collect(extra))"
  seeds = [e.seed_index for e in eps[names[1]]]
  for p in names
    @assert length(unique(e.seed_index for e in eps[p])) == length(eps[p]) "duplicate seed for $p"
    @assert [e.seed_index for e in eps[p]] == seeds "seed sets differ for $p"
    for (x, y) in zip(eps[p], eps[names[1]])
      @assert x.seed == y.seed && x.C == y.C "pairing broken: $p seed $(x.seed_index)"
    end
  end
  # Test (OPEN-WORK K1): OLF's action set excludes :inspect, so it never inspects.
  for p in names
    startswith(p, "planner-olf") &&
      @assert all(e -> e.n_inspect == 0, eps[p]) "$p inspected: its action set must exclude :inspect"
  end
  pairs = copy(PAIRS)
  for p in ORDER
    p in VIEWS && haskey(eps, p * "-r2") && push!(pairs, (p, p * "-r2", "replicate difference (signed, not a noise magnitude)"))
  end
  for (a, b, what) in PAIRS
    (a in VIEWS && b in VIEWS && haskey(eps, a * "-r2") && haskey(eps, b * "-r2")) &&
      push!(pairs, (a * "-r2", b * "-r2", what * " — replicate 2"))
  end
  tuned = String[]
  for f in sort(filter(f -> startswith(f, "grid_"), readdir(RUNS)))
    g = read_csv(joinpath(RUNS, f))
    best = g[argmax([pf(r.ret) for r in g])]
    push!(tuned, "$(split(f, '_')[2]) tuned in-sample on the same seeds over a $(length(g))-point grid: ($(best.params)) → mean return $(round(pf(best.ret), digits = 2)).")
  end

  mkpath(OUT)
  write_seed_returns(eps,PAIRS)
  io = IOBuffer()
  println(io, "# Crack inspection paired suite — measured results\n")
  corrected && println(io,"Corrected survival-aware implementation; recovery occurrences and finite-particle limitations are recorded in manifest.json, recoveries.csv and recovery-validation/METHOD.md. ",
    FRESH_SEEDS ? "Fresh confirmation batch on previously unused seed indices, with code and analysis frozen before launch (PLAN.md).\n" :
                  "The first incomplete attempt is preserved separately.\n")
  println(io, "Generated by `examples/crack_inspection/analyze.jl` from `$(relpath(RUNS, OUT))/`. ",
              "Seeds `SEED + $(seeds[1]) … SEED + $(seeds[end])`, `SEED = 20260806`; every policy ran the identical components ",
              "(true C checked equal per seed); environment and policy RNG streams separate (`policy_seed`). ",
              "γ = 0.95, horizon 80 blocks. Planner budget for every view: 50 particles, depth 2, n_obs 4, n_leaf 8 (OLF-cm: 72), roll_h 20, roll_θ 0.015. ",
              "CIs: means use Student-t on per-episode (paired) values; bootstrap = 20k percentile resamples (Xoshiro seed 1); rupture rates Clopper–Pearson exact; ",
              "pooled counts across replicates share components, so they get no exact interval.\n")
  for t in tuned; println(io, t, "\n"); end
  any(p -> startswith(p, "planner-olf"), names) &&
    println(io, "planner-olf (open-loop feedback): the full belief and search, but the search expects no observation ",
                "within the lookahead, and its action set excludes :inspect. With no observation expected, :inspect has ",
                ":run's transition minus the inspection cost, so it can never beat :run; left in, leaf-sample noise picked it ",
                "(≈3.4 inspections per episode in a 94-episode trial) and leaked real readings into OLF's filter. ",
                "Leaf rollouts are unchanged (each particle's true state), the contrast measures these approximate policies, not a unique decomposition of optimal value.\n")
  any(p -> startswith(p, "ce-map"), names) &&
    println(io, "ce-map: certainty equivalence on the MAP particle (mode of a weighted Gaussian KDE over standardized (a, log C), ",
                "ported from the warehouse `collapse_map`).\n")
  println(io, "Root parameter substitutions preserve state marginals and weights; they are not parameter-conditioned posteriors. Other than the two declared corrected primary contrasts, all comparisons are exploratory.\n")
  println(io, "Budgets: full planner 288 nominal leaf rollouts/decision; plain OLF 32; OLF-cm n_leaf=72 gives 288. Actual rollout starts, transition evaluations, and decision seconds are in diagnostics CSVs. Equal nominal counts do not imply equal time or variance.\n")
  corrected && println(io, FRESH_SEEDS ?
    "Incumbents rerun on these seeds with the settings tuned on development seeds 1–200: periodic k=2, theta=0.004; always-inspect theta=0.010. No retuning.\n" :
    "Incumbents reused with fixed in-sample settings: periodic k=2, theta=0.004; always-inspect theta=0.010. No retuning.\n")
  corrected && primary_returns(io,eps)
  clustered_safety(io,eps,PAIRS,:ruptured)
  println(io, "## Per-policy\n")
  policy_table(io, eps, names)
  println(io, "\n## Paired differences (same seeds)\n")
  prs = pair_table(io, eps, pairs)
  if any(p -> endswith(p, "-r2"), names)
    println(io, "\n## Replicate-averaged paired differences (per seed: mean over each policy's runs)\n")
    avg_pair_table(io, eps, PAIRS)
  end
  println(io, "\n## Paired Δreturn by the component's true C (mechanism check)\n")
  c_breakdown(io, eps, [("planner", "ce-mean"), ("oracle-state", "planner"), ("oracle-c", "planner"),
                        ("planner", "prior-c"), ("planner", "periodic")])
  md = String(take!(io))
  write(joinpath(OUT, "RESULTS.md"), md)
  print(md)
  open(joinpath(OUT, "paired_differences.csv"), "w") do f
    println(f, "a,b,n,mean,t_lo,t_hi,boot_lo,boot_hi,a_better,a_worse,tied,rupt_a_only,rupt_b_only")
    for r in prs; println(f, join(values(r), ',')); end
  end
end

abspath(PROGRAM_FILE) == (@__FILE__) && main()
