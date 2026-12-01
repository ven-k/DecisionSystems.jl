# Statistics and the posterior-σ figure for the paired suite written by
# `MODE=paired run.jl` (THEME-PLAN T1.2, T2.1, T2.2). Reads every
# episodes_*.csv / filter_*.csv in RUNS, merges seed chunks, checks the pairing,
# and writes RESULTS.md + summary CSVs + the figure into OUT. No physics is
# loaded; this only reads the logs.
#
#   RUNS=paper/t1t2/runs OUT=paper/t1t2 julia --project=WareHouse/warehouse_robots/env \
#        WareHouse/warehouse_robots/analyze.jl

using Statistics, Printf, Random
include(joinpath(@__DIR__, "../../paper/t1t2/seed_statistics.jl"))
get(ENV,"PLOT","1") == "1" && (@eval using Plots)

const RUNS = get(ENV, "RUNS", joinpath(@__DIR__, "results"))
const OUT  = get(ENV, "OUT", RUNS)
const FIG  = get(ENV, "FIG", joinpath(OUT, "posterior-sigma.png"))
const DT   = 0.5
const MP_PRIOR_SD = 90 / sqrt(12)          # U(0, 90) kg prior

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
         collided = r.collided == "1", reached = r.reached == "1", n_stop = pi_(r.n_stop),
         blocks = pi_(r.blocks), time_s = pf(r.time_s), mp = pf(r.mp), sm0 = pf(r.sm0),
         vc0 = pf(r.vc0), wall_s = pf(r.wall_s), actions = String(r.actions))
    push!(get!(eps, String(r.policy), NamedTuple[]), e)
  end
  for v in values(eps); sort!(v, by = e -> e.seed_index); end
  return eps
end

function load_filter(dir, policy)
  rows = vcat([read_csv(joinpath(dir, f)) for f in readdir(dir)
               if startswith(f, "filter_$(policy)_") && endswith(f, ".csv")]...)
  [(seed_index = pi_(r.seed_index), block = pi_(r.block), t = pf(r.t), action = r.action[1],
    mp_true = pf(r.mp_true), mp_mean = pf(r.mp_mean), mp_sd = pf(r.mp_sd),
    n_rejuv = pi_(r.n_rejuv), resampled = r.resampled == "1", underflow = r.underflow == "1")
   for r in rows]
end

# --- Small exact/approximate statistics (no extra dependencies) --------------------
# Student-t quantile from the pinned Distributions dependency.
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

# Clopper–Pearson exact 95% interval.
function cp_ci(k, n; alpha = 0.05)
  lo = k == 0 ? 0.0 : bisect(p -> 1 - binom_cdf(n, k - 1, p) >= alpha / 2, 0.0, 1.0)
  hi = k == n ? 1.0 : bisect(p -> binom_cdf(n, k, p) <= alpha / 2, 0.0, 1.0)
  return lo, hi
end

# Exact McNemar: two-sided binomial test on the discordant pairs.
function mcnemar_p(b, c)
  n = b + c
  n == 0 && return 1.0
  # Binomial(n, 1/2) is symmetric, so the upper tail equals the lower one; the
  # `1 - cdf` form cancels catastrophically (went negative at ~80 discordant pairs).
  return min(1.0, 2 * binom_cdf(n, min(b, c), 0.5))
end

# Per-arm n for 80% power, two-sided α = 0.05, two-proportion normal approximation.
function n_power(p1, p2; za = 1.959963984540054, zb = 0.8416212335729143)
  p1 == p2 && return Inf
  pb = (p1 + p2) / 2
  ceil(Int, (za * sqrt(2pb * (1 - pb)) + zb * sqrt(p1 * (1 - p1) + p2 * (1 - p2)))^2 / (p1 - p2)^2)
end

# --- Tables -------------------------------------------------------------------------
const ORDER = ["run-fast", "slow-zone", "planner", "ce-mean", "ce-map", "payload-prior", "payload-oracle",
               "payload-recentred", "payload-narrow", "mover-mean", "planner-olf", "planner-olf-cm",
               "pomcpow", "pomcpow-h"]
const PAIRS = [("planner", "ce-mean", "T1 headline: belief planning vs CE (mean)"),
               ("planner", "ce-map", "T1 robustness: belief planning vs CE (MAP particle)"),
               ("planner", "slow-zone", "planner vs tuned incumbent"),
               ("ce-mean", "slow-zone", "CE (mean) vs tuned incumbent"),
               ("planner", "pomcpow", "T1.4: BeliefPlanner vs stock POMCPOW (same filter)"),
               ("planner", "pomcpow-h", "T1.4: BeliefPlanner vs POMCPOW with the planner's rollout policy"),
               ("pomcpow-h", "ce-mean", "T1.4: POMCPOW (heuristic rollouts) vs CE (mean)"),
               ("planner", "payload-prior", "root payload substitution: full − prior mean"),
               ("payload-oracle", "planner", "root true-payload substitution − full"),
               ("payload-oracle", "payload-prior", "root true-payload substitution − prior mean"),
               ("payload-recentred", "planner", "root payload substitution: filter's payload spread centred on the truth − full"),
               ("payload-recentred", "payload-oracle", "root payload substitution: recentred spread − point at the truth"),
               ("payload-narrow", "payload-oracle", "root payload spread substitution: 30×-narrowed spread − point at the truth"),
               ("payload-recentred", "payload-narrow", "root payload spread substitution: full-width − 30×-narrowed spread"),
               ("planner", "mover-mean", "collapse of mover position; speed; controller state; command"),
               ("mover-mean", "ce-mean", "what remains after collapsing the movers"),
               ("planner", "planner-olf", "observation-branching contrast within this lookahead and leaf approximation"),
               ("planner-olf", "ce-mean", "OLF − CE contrast"),
               ("planner", "planner-olf-cm", "observation-branching contrast (nominal leaf count matched; OLF n_leaf 144)"),
               ("planner-olf-cm", "ce-mean", "OLF-cm − CE contrast (n_leaf 144)")]

fmt_ci(m, lo, hi; d = 2) = @sprintf("%+.*f [%+.*f, %+.*f]", d, m, d, lo, d, hi)
fmt_pct(k, n) = (lo_hi = cp_ci(k, n); @sprintf("%d/%d (%.1f%%; %.1f–%.1f%%)", k, n, 100k / n, 100lo_hi[1], 100lo_hi[2]))
# Replicates share their environment episodes, so pooled counts get no exact interval.
fmt_rate(k, n) = @sprintf("%d/%d (%.1f%%)", k, n, 100k / n)

function policy_table(io, eps, names)
  println(io, "| policy | n | mean return [95% CI] | sd | collisions (rate; exact 95% CI) | goal | stops/ep | blocks/ep (s) | crossing time, goal eps [s] | wall s/ep |")
  println(io, "|---|---|---|---|---|---|---|---|---|---|")
  for p in names
    v = eps[p]; n = length(v); r = [e.ret for e in v]
    m, lo, hi = mean_ci(r)
    kc = count(e -> e.collided, v); kg = count(e -> e.reached, v)
    tg = [e.time_s for e in v if e.reached]
    @printf(io, "| %s | %d | %.2f [%.2f, %.2f] | %.2f | %s | %d/%d | %.2f | %.1f (%.2f) | %.2f | %.1f |\n",
            p, n, m, lo, hi, std(r), fmt_pct(kc, n), kg, n, mean(e.n_stop for e in v),
            mean(e.blocks for e in v), mean(e.time_s for e in v), isempty(tg) ? NaN : mean(tg),
            mean(e.wall_s for e in v))
  end
end

function pair_table(io, eps, pairs)
  println(io, "| A − B | what | mean Δreturn [95% t-CI] | bootstrap 95% CI | A better / worse / tied | Δstops [95% CI] | Δblocks [95% CI] | collisions A-only / B-only (exact McNemar p) |")
  println(io, "|---|---|---|---|---|---|---|---|")
  rows = NamedTuple[]
  for (a, b, what) in pairs
    (haskey(eps, a) && haskey(eps, b)) || continue
    A = eps[a]; B = eps[b]
    d = [x.ret - y.ret for (x, y) in zip(A, B)]
    m, lo, hi = mean_ci(d); blo, bhi = boot_ci(d)
    ds = mean_ci([x.n_stop - y.n_stop for (x, y) in zip(A, B)] .* 1.0)
    db = mean_ci([x.blocks - y.blocks for (x, y) in zip(A, B)] .* 1.0)
    ca = count(i -> A[i].collided && !B[i].collided, eachindex(A))
    cb = count(i -> !A[i].collided && B[i].collided, eachindex(A))
    nb = count(>(1e-9), d); nw = count(<(-1e-9), d); nt = length(d) - nb - nw
    @printf(io, "| %s − %s | %s | %s | [%+.2f, %+.2f] | %d / %d / %d | %s | %s | %d / %d (p = %.3g) |\n",
            a, b, what, fmt_ci(m, lo, hi), blo, bhi, nb, nw, nt,
            fmt_ci(ds...), fmt_ci(db...), ca, cb, mcnemar_p(ca, cb))
    push!(rows, (a = a, b = b, n = length(d), mean = m, lo = lo, hi = hi, blo = blo, bhi = bhi,
                 better = nb, worse = nw, tied = nt, coll_a_only = ca, coll_b_only = cb))
  end
  return rows
end

function payload_breakdown(io, eps, pairs)
  bins = [(0.0, 30.0), (30.0, 60.0), (60.0, 90.0)]
  println(io, "| A − B | payload 0–30 kg | 30–60 kg | 60–90 kg |")
  println(io, "|---|---|---|---|")
  for (a, b) in pairs
    (haskey(eps, a) && haskey(eps, b)) || continue
    A = eps[a]; B = eps[b]
    cells = String[]
    for (lo, hi) in bins
      idx = [i for i in eachindex(A) if lo <= A[i].mp < hi]
      d = [A[i].ret - B[i].ret for i in idx]
      m, l, h = mean_ci(d)
      ca = count(i -> A[i].collided, idx); cb = count(i -> B[i].collided, idx)
      push!(cells, @sprintf("%+.2f [%+.2f, %+.2f], n=%d, coll %d vs %d", m, l, h, length(idx), ca, cb))
    end
    println(io, "| $a − $b | ", join(cells, " | "), " |")
  end
end

# --- Policy-RNG replicates (`<policy>-r2`, `<policy>-r3`, run.jl POLICY_SALT) -----------
# Same environment episodes, re-drawn planner/filter randomness. Per seed, a policy's
# replicate-averaged return is the mean over its runs; deterministic policies (the
# baselines) have one run. Averaging removes part of the planner's own sampling noise
# from every paired difference.
const REPS = ("", "-r2", "-r3")             # label suffix per replicate (replicate 1 = none)
runs_of(eps, p) = [eps[p * s] for s in REPS if haskey(eps, p * s)]

function avg_pair_table(io, eps, pairs)
  println(io, "| A − B | runs A, B | mean Δreturn [95% t-CI] | bootstrap 95% CI | collisions A / B (of all runs) |")
  println(io, "|---|---|---|---|---|")
  for (a, b, what) in pairs
    RA = runs_of(eps, a); RB = runs_of(eps, b)
    (isempty(RA) || isempty(RB)) && continue
    (length(RA) > 1 || length(RB) > 1) || continue
    n = length(RA[1])
    d = [mean(r[i].ret for r in RA) - mean(r[i].ret for r in RB) for i in 1:n]
    m, lo, hi = mean_ci(d); blo, bhi = boot_ci(d)
    ka = sum(count(e -> e.collided, r) for r in RA); kb = sum(count(e -> e.collided, r) for r in RB)
    @printf(io, "| %s − %s (%s) | %d, %d | %s | [%+.2f, %+.2f] | %s / %s |\n", a, b, what,
            length(RA), length(RB), fmt_ci(m, lo, hi), blo, bhi,
            fmt_rate(ka, n * length(RA)), fmt_rate(kb, n * length(RB)))
  end
end

# --- Posterior-σ export (T2.2) --------------------------------------------------------
const MIN_LIVE = 20
function sigma_bands(frows; min_live = MIN_LIVE)
  maxb = maximum(r.block for r in frows)
  out = NamedTuple[]
  for b in 1:maxb
    rs = [r for r in frows if r.block == b]
    length(rs) < min_live && break
    sd = [r.mp_sd for r in rs]; err = [abs(r.mp_mean - r.mp_true) for r in rs]
    push!(out, (block = b, t = b * DT, n = length(rs),
                sd_q25 = quantile(sd, 0.25), sd_med = median(sd), sd_q75 = quantile(sd, 0.75),
                err_q25 = quantile(err, 0.25), err_med = median(err), err_q75 = quantile(err, 0.75),
                within3 = count(<=(3.0),err), within5 = count(<=(5.0),err),
                frac_rejuv = count(r -> r.n_rejuv > 0, rs) / length(rs),
                frac_resample = count(r -> r.resampled, rs) / length(rs)))
  end
  return out
end

function write_bands(path, bands)
  open(path, "w") do io
    println(io, join(keys(bands[1]), ','))
    for b in bands; println(io, join(values(b), ',')); end
  end
end

function plot_bands(path, bands, nep)
  t = [b.t for b in bands]
  plt = plot(; size = (760, 520), dpi = 150, legend = :outerbottom, legendcolumns = 2,
    legendfontsize = 7, left_margin = 4 * Plots.mm,
    xlabel = "time in episode [s]", ylabel = "payload posterior [kg]", yscale = :log10,
    ylims = (0.5, 40), yticks = ([1, 2, 3, 5, 10, 20, 30], ["1", "2", "3", "5", "10", "20", "30"]),
    title = "Payload posterior (without a direct payload sensor) — belief planner's filter, $nep paired episodes",
    titlefontsize = 9)
  hspan!(plt, [3, 5]; color = :gray, alpha = 0.15, label = "reference SD band 3–5 kg")
  hline!(plt, [MP_PRIOR_SD]; color = :black, ls = :dot, label = "prior sd (U(0,90)) = 26 kg")
  plot!(plt, t, [b.sd_med for b in bands];
    ribbon = ([b.sd_med - b.sd_q25 for b in bands], [b.sd_q75 - b.sd_med for b in bands]),
    fillalpha = 0.25, lw = 2, color = :steelblue, label = "posterior sd: median, IQR")
  plot!(plt, t, [b.err_med for b in bands];
    ribbon = ([b.err_med - b.err_q25 for b in bands], [b.err_q75 - b.err_med for b in bands]),
    fillalpha = 0.15, lw = 1.5, ls = :dash, color = :darkorange, label = "|posterior mean − true|: median, IQR")
  rj = [b for b in bands if b.frac_rejuv > 0]
  scatter!(plt, [b.t for b in rj], fill(0.6, length(rj));
    markershape = :vline, markersize = [2 + 18b.frac_rejuv for b in rj], color = :firebrick,
    label = "rejuvenation fired (tick size ∝ share of episodes)")
  savefig(plt, path)
end

# --- Main -------------------------------------------------------------------------------
function main()
  eps = load_episodes(RUNS)
  names = [q * s for q in ORDER for s in REPS if haskey(eps, q * s)]
  views = Set(["planner", "ce-mean", "ce-map", "payload-prior", "payload-oracle", "payload-recentred",
               "payload-narrow", "mover-mean", "planner-olf", "planner-olf-cm"])
  if get(ENV,"CORRECTED","0")=="1"
    labels=[p*s for p in views for s in REPS if !(p=="ce-map" && s=="-r3")]
    append!(labels,["pomcpow","pomcpow-h"])
    validate_status_labels(eps,RUNS,labels)
  end
  pairs = copy(PAIRS)
  for p in ("planner", "ce-mean", "ce-map", "payload-prior", "payload-oracle", "payload-recentred",
            "payload-narrow", "mover-mean", "planner-olf", "planner-olf-cm"), s in REPS[2:end]
    push!(pairs, (p, p * s, "replicate difference (signed, not a noise magnitude)"))
  end
  for (k, s) in enumerate(REPS), (a, b, what) in PAIRS
    k == 1 && continue
    (a in views && b in views) && push!(pairs, (a * s, b * s, what * " — replicate $k"))
  end
  n = length(eps[names[1]])
  seeds = [e.seed_index for e in eps[names[1]]]
  for p in names
    @assert length(unique(e.seed_index for e in eps[p])) == length(eps[p]) "duplicate seed for $p"
    @assert [e.seed_index for e in eps[p]] == seeds "seed sets differ for $p"
    for (x, y) in zip(eps[p], eps[names[1]])
      @assert (x.mp, x.sm0, x.vc0) == (y.mp, y.sm0, y.vc0) "pairing broken: $p seed $(x.seed_index)"
    end
  end
  szgrid = filter(f -> startswith(f, "slowzone_grid_"), readdir(RUNS))
  szline = ""
  if !isempty(szgrid)
    g = read_csv(joinpath(RUNS, szgrid[1]))
    best = g[argmax([pf(r.ret) for r in g])]
    szline = "slow-zone tuned on the same $(n) seeds over the $(length(g))-point (R, θ) grid: R = $(best.R) m, θ = $(best.theta) m (in-sample — favours the incumbent)."
  end

  mkpath(OUT)
  frows = haskey(eps, "planner") ? load_filter(RUNS, "planner") : NamedTuple[]
  bands = isempty(frows) ? NamedTuple[] : sigma_bands(frows)

  write_seed_returns(eps,PAIRS)
  io = IOBuffer()
  println(io, "# T1/T2 paired suite — measured results (K = 1)\n")
  if abspath(RUNS)==normpath(joinpath(@__DIR__,"../../paper/t1t2/runs"))
    println(io,"Historical baseline b84f80a data, reanalyzed with seed-clustered statistics. These outcomes retain the audited filter defects; this is not a corrected-filter experiment.\n")
  elseif get(ENV,"CORRECTED","0")=="1"
    println(io,"Corrected survival-aware suite. Exact implementation, recovery settings and diagnostics are recorded in manifest.json and the per-decision CSVs. Incomplete declared status sets are rejected. All warehouse contrasts remain exploratory.\n")
  end
  println(io, "Generated by `WareHouse/warehouse_robots/analyze.jl` from `$(relpath(RUNS, OUT))/` (raw per-episode and per-filter-step CSVs). ",
              "Seeds `SEED + 1 … SEED + $(seeds[end])`, `SEED = 20260809`; every policy ran the identical episodes ",
              "(payload, mover phase and speed checked equal per seed); environment and policy RNG streams separate (`policy_seed`). ",
              "γ = 0.98, horizon 60 blocks × 0.5 s. Planner budget for every BeliefPlanner view: 60 particles, depth 2, n_obs 6, n_leaf 24, roll_h 20 (except `planner-olf-cm`: n_leaf 144, see below). ",
              "Reward: +1/metre, −0.25/block, −60/collision, +4 on reaching the goal. ",
              "CIs: means use Student-t on per-episode (paired) values; bootstrap = 20k percentile resamples (Xoshiro seed 1); collision rates Clopper–Pearson exact.\n")
  isempty(szline) || println(io, szline, "\n")
  any(p -> startswith(p, "planner-olf"), names) &&
    println(io, "Open-loop feedback views (same filter, belief and depth; no observation branching inside the lookahead; ",
                "leaf rollouts act on each particle's true state, the contrast concerns only these approximate policies): ",
                "`planner-olf` keeps n_leaf 24 (72 leaf rollouts per root action vs the planner's 432); ",
                "`planner-olf-cm` uses n_leaf 144 (432, nominal-leaf-count-matched).\n")
  clustered_safety(io,eps,PAIRS,:collided)
  println(io, "Root payload substitutions retain the state marginal and weights. They are not conditional information oracles. All historical comparisons are exploratory.\n")
  println(io, "## Per-policy\n")
  policy_table(io, eps, names)
  println(io, "\n## Paired differences (same seeds)\n")
  prs = pair_table(io, eps, pairs)
  if any(p -> any(s -> !isempty(s) && endswith(p, s), REPS), names)
    println(io, "\n## Replicate-averaged paired differences (per seed: mean over each policy's runs)\n")
    avg_pair_table(io, eps, [x for x in PAIRS if x[1] in views || x[2] in views])
  end
  println(io, "\n## Paired Δreturn by true payload (mechanism check)\n")
  payload_breakdown(io, eps, [("planner", "ce-mean"), ("planner", "ce-map"), ("planner", "payload-prior"),
                              ("payload-oracle", "planner"), ("payload-recentred", "planner"),
                              ("payload-recentred", "payload-oracle"), ("planner", "slow-zone")])
  println(io, "\n## Historical unpaired normal approximation (not a paired-design power guarantee)\n")
  println(io, "A future safety-powered study needs a design-specific calculation fixed before seeing outcomes. These historical approximations do not describe the repeated-seed design.\n")
  println(io, "| comparison | observed rates | historical unpaired approximation |")
  println(io, "|---|---|---|")
  for (a, b) in [("planner", "slow-zone"), ("planner", "ce-mean"), ("planner", "payload-prior")]
    (haskey(eps, a) && haskey(eps, b)) || continue
    pa = count(e -> e.collided, eps[a]) / n; pb = count(e -> e.collided, eps[b]) / n
    @printf(io, "| %s vs %s | %.3f vs %.3f | %s |\n", a, b, pa, pb, string(n_power(pa, pb)))
  end
  logdir = joinpath(RUNS, "logs")
  if isdir(logdir) && any(p -> startswith(p, "pomcpow"), names)
    println(io, "\n## POMCPOW default-action fallbacks (`pomcpow.jl`: every root sample terminal → `:slow`)\n")
    println(io, "| policy | chunk logs | decisions that used the fallback | episodes affected |")
    println(io, "|---|---|---|---|")
    for p in names
      startswith(p, "pomcpow") || continue
      logs = filter(f -> startswith(f, p * "_") && endswith(f, ".log"), readdir(logdir))
      nfall = 0; neps = 0
      for f in logs
        pending = false
        for l in eachline(joinpath(logdir, f))
          if startswith(l, "pomcpow fallback")
            nfall += 1; pending = true
          elseif startswith(l, p * " seed ")
            neps += pending; pending = false
          end
        end
      end
      println(io, "| $p | $(length(logs)) | $nfall | $neps |")
    end
  end
  first60 = [e for e in get(eps, "planner", NamedTuple[]) if e.seed_index <= 60]
  if length(first60) == 60
    println(io, "\n## Harness regression: seeds 1–60 (the n = 60 run in STATUS.md)\n")
    println(io, "| policy | return | coll | goal | stops | blocks | STATUS.md n=60 |")
    println(io, "|---|---|---|---|---|---|---|")
    ref = Dict("run-fast" => "2.66, 15%, 85%, 0.0, 19.2", "planner" => "8.10, 3%, 97%, 1.5, 22.1",
               "slow-zone" => "7.38, 0%, 100%, 5.8, 29.6 (tuned on those 60: R=3, θ=4)")
    for p in names
      v = [e for e in eps[p] if e.seed_index <= 60]
      @printf(io, "| %s | %.2f | %.0f%% | %.0f%% | %.1f | %.1f | %s |\n", p, mean(e.ret for e in v),
              100count(e -> e.collided, v) / 60, 100count(e -> e.reached, v) / 60,
              mean(e.n_stop for e in v), mean(e.blocks for e in v), get(ref, p, "—"))
    end
  end
  if !isempty(bands)
    println(io, "\n## Payload posterior (T2.2) — belief planner's filter, after each update\n")
    println(io, "Prior sd $(round(MP_PRIOR_SD, digits = 1)) kg. Episodes drop out of the band as they terminate; rows with < $(MIN_LIVE) live episodes are cut.\n")
    println(io, "| t [s] | live eps | posterior sd median [IQR] kg | \\|mean − true\\| median [IQR] kg | share with rejuvenation | share resampled |")
    println(io, "|---|---|---|---|---|---|")
    for b in bands
      (b.block <= 4 || b.block % 4 == 0) || continue
      @printf(io, "| %.1f | %d | %.2f [%.2f, %.2f] | %.2f [%.2f, %.2f] | %.2f | %.2f |\n", b.t, b.n,
              b.sd_med, b.sd_q25, b.sd_q75, b.err_med, b.err_q25, b.err_q75, b.frac_rejuv, b.frac_resample)
    end
    lastsd = Float64[]; lasterr = Float64[]
    for i in unique(r.seed_index for r in frows)
      rs = [r for r in frows if r.seed_index == i]
      r = rs[argmax([x.block for x in rs])]
      push!(lastsd, r.mp_sd); push!(lasterr, abs(r.mp_mean - r.mp_true))
    end
    @printf(io, "\nAt each episode's last filter step (n = %d): posterior sd median %.2f kg (IQR %.2f–%.2f, 90th pct %.2f); |mean − true| median %.2f kg (IQR %.2f–%.2f, 90th pct %.2f). Share of episodes ending with sd in [3, 5] kg: %.0f%%, below 3 kg: %.0f%%, above 5 kg: %.0f%%.\n",
            length(lastsd), median(lastsd), quantile(lastsd, 0.25), quantile(lastsd, 0.75), quantile(lastsd, 0.9),
            median(lasterr), quantile(lasterr, 0.25), quantile(lasterr, 0.75), quantile(lasterr, 0.9),
            100count(x -> 3 <= x <= 5, lastsd) / length(lastsd), 100count(<(3), lastsd) / length(lastsd),
            100count(>(5), lastsd) / length(lastsd))
    @printf(io, "\nLast-step absolute-error coverage: within 3 kg %d/%d (%.1f%%); within 5 kg %d/%d (%.1f%%). These are error tolerances, not credible-interval coverage. No calibrated credible intervals are claimed.\n",count(<=(3.0),lasterr),length(lasterr),100mean(lasterr .<= 3),count(<=(5.0),lasterr),length(lasterr),100mean(lasterr .<= 5))
    open(joinpath(OUT,"payload_accuracy.csv"),"w") do f
      println(f,"time_s,n,sd_median,error_q25,error_median,error_q75,within3,within5")
      for b in bands; println(f,join((b.t,b.n,b.sd_med,b.err_q25,b.err_med,b.err_q75,b.within3,b.within5),',')); end
      println(f,join(("last",length(lasterr),median(lastsd),quantile(lasterr,.25),median(lasterr),quantile(lasterr,.75),count(<=(3.0),lasterr),count(<=(5.0),lasterr)),','))
    end
    println(io, "\nFigure: `$(relpath(FIG, OUT))`; per-block band data: `posterior_sigma_bands.csv`.")
  end
  md = String(take!(io))
  write(joinpath(OUT, "RESULTS.md"), md)
  print(md)

  open(joinpath(OUT, "paired_differences.csv"), "w") do f
    println(f, "a,b,n,mean,t_lo,t_hi,boot_lo,boot_hi,a_better,a_worse,tied,coll_a_only,coll_b_only")
    for r in prs; println(f, join(values(r), ',')); end
  end
  if !isempty(bands)
    write_bands(joinpath(OUT, "posterior_sigma_bands.csv"), bands)
    get(ENV,"PLOT","1") == "1" && plot_bands(FIG, bands, length(unique(r.seed_index for r in frows)))
  end
end

abspath(PROGRAM_FILE) == (@__FILE__) && main()
