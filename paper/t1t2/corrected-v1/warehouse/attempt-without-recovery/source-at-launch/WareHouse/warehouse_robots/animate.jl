# Talk animation for the occluded-crossing demo.
#
# Split screen, SAME seeded episode on both sides: the tuned slow-zone
# incumbent (left) against the belief-space planner (right). Each panel is a
# top-down view of the floor — the two tracks, the storage rack, the wedge the
# rack hides from the ego, and the ego's own stopping distance drawn ahead of
# it. The planner panel additionally shows its belief over the occluded mover
# as a particle cloud smeared along the hidden track section; the cloud
# collapses the moment line of sight clears the rack.
#
# The visual argument: the incumbent brakes on a blanket geometric schedule
# (its slow zone is drawn as a dashed ring) whether or not anything is there;
# the planner slows only when its belief says the hidden mover is a genuine
# threat, and its braking-distance bar shows why that matters at high payload.
#
#   julia +1.12 --project=WareHouse/warehouse_robots/anim \
#         WareHouse/warehouse_robots/animate.jl
#
# Environment variables:
#   SEED=20260812   pick the episode explicitly (default: scan for a conflict)
#   SCAN=40         how many seeds to scan when SEED is unset
#   FPS=16          output frame rate (16 fps == real time at SUB=8)
#   OUT=path/prefix output prefix (default: WareHouse/warehouse_robots/figures/crossing)

include(joinpath(@__DIR__, "run.jl"))

ENV["GKSwstype"] = get(ENV, "GKSwstype", "100")   # headless GR
using Plots
using Printf, Statistics, Random

# --- Rendering constants ------------------------------------------------------
const SUB   = 8                     # physics sub-frames per 0.5 s decision block
const FPS   = parse(Int, get(ENV, "FPS", "16"))
const HOLD  = 24                    # frames to hold the terminal banner
const XLIM  = (-12.6, 6.6)
# top must clear the goal line, which moves north with each extra lane
const YLIM  = (-11.0, max(5.2, S_GOAL - SE_CROSS + 1.2))
const ROBOT = 0.55                  # drawn robot footprint [m]

const C_FAST = RGB(0.20, 0.60, 0.35)
const C_SLOW = RGB(0.85, 0.62, 0.12)
const C_STOP = RGB(0.76, 0.22, 0.18)
const C_MOVER = RGB(0.16, 0.40, 0.68)
const C_RACK = RGB(0.45, 0.47, 0.52)
const C_INK  = RGB(0.13, 0.14, 0.17)

action_color(a) = a === :fast ? C_FAST : a === :slow ? C_SLOW : C_STOP

# --- Physics helpers ----------------------------------------------------------
# All physics access goes through model.jl's helpers (`remake_block`,
# `state_from_u`), so nothing here knows the compiled unknown ordering.

# Dense sub-block trajectory: exactly the transition the episode took, sampled
# `n` times inside the block. Carries the collision callback, so a block that
# ends in contact stops at contact rather than running past it.
function block_states(s, a; n = SUB)
  prob = remake_block(state_to_u0(s), a)
  sol = OrdinaryDiffEq.solve(prob, Tsit5(); callback = COLLISION_CB,
                             saveat = range(0.0, DT; length = n + 1))
  return sol.u, sol.t
end

# How far the ego travels if it brakes NOW at the motor torque limit, at its
# current speed and (true) payload. This is the quantity the whole demo turns
# on, so it is drawn on the floor rather than reported as a number.
const BRAKE_CB = ContinuousCallback((u, t, integ) -> u[IU.ve] - 0.01, terminate!)

function stopping_distance(ve, xe, mp)
  ve <= 0.02 && return 0.0
  # ego braking from (ve, xe) at this payload; the mover is parked at rest so it
  # contributes nothing and cannot trip the collision test (not used here anyway)
  u0 = state_to_u0((se = 0.0, ve = ve, xe = xe, mp = mp,
                    sm = 0.0, vm = 0.0, xm = 0.0, vc = 0.0))
  prob = remake_block(u0, :stop; tspan = (0.0, 10.0))
  sol = OrdinaryDiffEq.solve(prob, Tsit5(); save_everystep = false, callback = BRAKE_CB)
  return state_from_u(sol.u[end]).se
end

# The region the rack hides from a viewer at E: the wedge behind the rack's two
# silhouette corners. Drawn under the rack, so the quad's closing edge (which
# cuts through the rack interior) is covered.
function shadow_polygon(E, (xlo, xhi), (ylo, yhi); L = 60.0)
  corners = [(xlo, ylo), (xhi, ylo), (xhi, yhi), (xlo, yhi)]
  ref = atan((ylo + yhi) / 2 - E[2], (xlo + xhi) / 2 - E[1])
  rel(c) = (d = atan(c[2] - E[2], c[1] - E[1]) - ref; atan(sin(d), cos(d)))
  angs = map(rel, corners)
  c1, c2 = corners[argmin(angs)], corners[argmax(angs)]
  far(c) = (θ = atan(c[2] - E[2], c[1] - E[1]); (c[1] + L * cos(θ), c[2] + L * sin(θ)))
  return [c1, far(c1), far(c2), c2]
end

rect(cx, cy, w, h) = Shape(cx .+ [-w/2, w/2, w/2, -w/2], cy .+ [-h/2, -h/2, h/2, h/2])
circle(cx, cy, r; n = 64) =
  (θ = range(0, 2pi; length = n); (cx .+ r .* cos.(θ), cy .+ r .* sin.(θ)))

# --- One panel ----------------------------------------------------------------
function panel(; title, u, a, ret, t, trail, belief = nothing, slowzone = nothing,
                 banner = nothing)
  st = state_from_u(u)
  se, ve, xe, mp = st.se, st.ve, st.xe, st.mp
  E = ego_xy(se)
  Ms = ntuple(k -> mover_xy(st.sm[k], k), K_MOVERS)
  viss = ntuple(k -> visible(se, st.sm[k], k), K_MOVERS)
  ac = action_color(a)

  p = plot(; aspect_ratio = :equal, xlims = XLIM, ylims = YLIM, legend = false,
           grid = false, framestyle = :none, title = title,
           titlefont = font(12), background_color = :white)

  # what the ego cannot see
  plot!(p, Shape(shadow_polygon(E, RACK_X, RACK_Y)),
        fillcolor = RGBA(0.15, 0.17, 0.22, 0.12), linecolor = :transparent)

  # tracks and goal line: ego track plus one lane per mover
  plot!(p, [0.0, 0.0], [-10.4, YLIM[2] - 0.6]; lc = RGBA(0, 0, 0, 0.18), ls = :dash, lw = 1)
  for k in 1:K_MOVERS
    plot!(p, [-12.2, 6.2], fill(lane_y(k), 2); lc = RGBA(0, 0, 0, 0.18), ls = :dash, lw = 1)
  end
  plot!(p, [-0.9, 0.9], fill(S_GOAL - SE_CROSS, 2); lc = C_FAST, lw = 2.5)
  annotate!(p, 1.3, S_GOAL - SE_CROSS, text("goal", :left, 8, C_FAST))

  # the incumbent's blanket rule, drawn as the geometric object it is: one ring
  # per lane, since that is literally what the rule tests
  if slowzone !== nothing && slowzone > 0
    for k in 1:K_MOVERS
      plot!(p, circle(0.0, lane_y(k), slowzone)...; lc = RGBA(0.85, 0.62, 0.12, 0.75),
            ls = :dot, lw = 1.6)
    end
    annotate!(p, -slowzone * 0.78, slowzone * 0.78,
              text(@sprintf("slow zone R=%.0f m", slowzone), :right, 7, C_SLOW))
  end

  # rack (the occluder) and the collision disc at the crossing
  plot!(p, rect(sum(RACK_X) / 2, sum(RACK_Y) / 2,
                RACK_X[2] - RACK_X[1], RACK_Y[2] - RACK_Y[1]);
        fillcolor = C_RACK, linecolor = RGB(0.30, 0.32, 0.36), lw = 1)
  annotate!(p, sum(RACK_X) / 2, sum(RACK_Y) / 2, text("rack", :center, 8, :white))
  for k in 1:K_MOVERS
    plot!(p, circle(0.0, lane_y(k), R_COLL)...;
          lc = RGBA(0.76, 0.22, 0.18, 0.55), ls = :dot, lw = 1.4)
  end

  # belief over each occluded mover: one marker per particle, area by weight
  if belief !== nothing && !isempty(belief.particles)
    n = length(belief.particles)
    jit = [0.42 * (2 * ((i * 0.6180339887498949) % 1) - 1) for i in 1:n]
    ms = [clamp(1.2 + 4.0 * sqrt(max(w, 0.0) * n), 1.0, 6.0) for w in belief.weights]
    for k in 1:K_MOVERS
      xs = [pp.sm[k] - SM_CROSS for pp in belief.particles]
      scatter!(p, xs, lane_y(k) .+ jit; ms = ms,
               mc = RGBA(0.35, 0.55, 0.78, 0.28), msw = 0)
      sm_hat = mean_sm(belief, k)
      plot!(p, fill(sm_hat - SM_CROSS, 2), lane_y(k) .+ [-0.8, 0.8];
            lc = RGBA(0.16, 0.40, 0.68, 0.8), lw = 1.6)
    end
  end

  # ego trail, one dot per 0.5 s decision block: the SPACING is the speed, so a
  # blanket slow zone shows up as a visibly bunched stretch of track.
  if !isempty(trail)
    scatter!(p, first.(trail), last.(trail); ms = 2.6, mc = RGBA(0, 0, 0, 0.30), msw = 0)
  end

  # braking distance the ego would need if it stopped now
  # (only while it still matters — past the crossing there is nothing to stop for,
  # and the bar would run off the top of the panel)
  d_stop = se < SE_CROSS + lane_y(K_MOVERS) + 0.5 ? stopping_distance(ve, xe, mp) : 0.0
  if d_stop > 0.05
    plot!(p, [E[1] - 0.32, E[1] - 0.32], [E[2], E[2] + d_stop];
          lc = RGBA(0.76, 0.22, 0.18, 0.75), lw = 4)
    annotate!(p, E[1] - 0.32, E[2] + d_stop + 0.4,
              text(@sprintf("%.1f m", d_stop), :center, 7, C_STOP))
  end

  # line of sight, one ray per mover
  for k in 1:K_MOVERS
    plot!(p, [E[1], Ms[k][1]], [E[2], Ms[k][2]];
          lc = viss[k] ? RGBA(0.20, 0.60, 0.35, 0.75) : RGBA(0.35, 0.35, 0.40, 0.30),
          ls = viss[k] ? :solid : :dot, lw = viss[k] ? 2.0 : 1.2)
  end

  # robots
  for k in 1:K_MOVERS
    plot!(p, rect(Ms[k][1], Ms[k][2], ROBOT, ROBOT);
          fillcolor = C_MOVER, linecolor = :white, lw = 1)
  end
  plot!(p, rect(E[1], E[2], ROBOT, ROBOT); fillcolor = ac, linecolor = :white, lw = 1)

  # HUD
  x0, y0, dy = XLIM[1] + 0.4, YLIM[2] - 0.6, 0.62
  nvis = count(viss)
  vis_txt = K_MOVERS == 1 ? (viss[1] ? "VISIBLE" : "OCCLUDED") :
            @sprintf("%d of %d VISIBLE", nvis, K_MOVERS)
  hud = ["t = " * @sprintf("%.1f s", t),
         "action: " * uppercase(String(a)) * @sprintf("   v = %.2f m/s", ve),
         (K_MOVERS == 1 ? "mover: " : "movers: ") * vis_txt,
         @sprintf("payload %.0f kg  |  return %.2f", mp, ret)]
  cols = [C_INK, ac, nvis > 0 ? C_FAST : C_INK, C_INK]
  for (i, (line, col)) in enumerate(zip(hud, cols))
    annotate!(p, x0, y0 - (i - 1) * dy, text(line, :left, 9, col))
  end
  if belief !== nothing && !isempty(belief.particles)
    mp_hat = mean_mp(belief)
    sd = sqrt(max(sum(w * (pp.mp - mp_hat)^2 for (pp, w) in
                      zip(belief.particles, belief.weights)), 0.0))
    annotate!(p, x0, y0 - 4dy,
              text(@sprintf("payload belief %.0f ± %.0f kg", mp_hat, sd), :left, 9, C_MOVER))
  end

  # glyph key — a talk audience meets these for the first time
  key = [("grey wedge = hidden by the rack", RGB(0.40, 0.42, 0.47)),
         ("red bar = braking distance if it stops now", C_STOP)]
  belief !== nothing && push!(key, ("blue dots = belief over the hidden mover", C_MOVER))
  for (i, (line, col)) in enumerate(key)
    annotate!(p, XLIM[2] - 0.3, -7.4 - (i - 1) * 0.58, text(line, :right, 7, col))
  end

  if banner !== nothing
    txt, col = banner
    annotate!(p, -3.0, -10.3, text(txt, :center, 15, col))
  end
  return p
end

# --- Frames -------------------------------------------------------------------
struct Frame
  u::Vector{Float64}
  a::Symbol
  ret::Float64
  t::Float64
  belief::Any
  banner::Any
end

function policy_frames(pomdp, policy, seed)
  trace = Any[]
  res = run_episode(pomdp, policy, seed; trace = trace)
  frames = Frame[]
  t = 0.0; ret = 0.0; disc = 1.0
  push!(frames, Frame(state_to_u0(trace[1].s), trace[1].a, 0.0, 0.0, trace[1].belief, nothing))
  for rec in trace
    us, ts = block_states(rec.s, rec.a)
    # drop the first sample: it is the previous block's end state
    for (j, u) in Iterators.drop(enumerate(us), 1)
      push!(frames, Frame(u, rec.a, ret, t + ts[j], rec.belief, nothing))
    end
    ret += disc * reward(pomdp, rec.s, rec.a, rec.sp); disc *= DISCOUNT
    t += isempty(ts) ? DT : ts[end]
  end
  banner = res.collided ? ("COLLISION", C_STOP) :
           res.reached  ? ("GOAL", C_FAST) : ("OUT OF TIME", C_INK)
  tail = frames[end]
  final = Frame(tail.u, tail.a, ret, tail.t, tail.belief, banner)
  frames[end] = final
  append!(frames, fill(final, HOLD))
  return frames, res
end

# --- Episode selection --------------------------------------------------------
# A good talk episode needs both halves of the dilemma to be real: run-fast
# must actually get close to (or hit) the mover, AND the ego must be carrying
# enough payload that its braking distance is visibly long. Score by closest
# run-fast approach (rounded, since a collision clamps it to exactly R_COLL),
# then break ties on the heavier payload.
function scan_seeds(pomdp, seeds)
  scored = Tuple{Float64,Float64,Int}[]
  for seed in seeds
    trace = Any[]
    run_episode(pomdp, RunFast(), seed; trace = trace)
    d = Inf
    for rec in trace
      us, _ = block_states(rec.s, rec.a)
      for u in us
        st = state_from_u(u)
        d = min(d, minimum(k -> cross_dist(st.se, st.sm[k], k), 1:K_MOVERS))
      end
    end
    push!(scored, (round(d; digits = 1), -trace[1].s.mp, seed))
  end
  sort!(scored)
  return scored
end

# --- Main ---------------------------------------------------------------------
function main_anim()
  pomdp = build_pomdp()
  out = get(ENV, "OUT", joinpath(@__DIR__, "figures", "crossing"))
  mkpath(dirname(out))

  seed = if haskey(ENV, "SEED")
    parse(Int, ENV["SEED"])
  else
    nscan = parse(Int, get(ENV, "SCAN", "40"))
    scored = scan_seeds(pomdp, SEED .+ (1:nscan))
    @printf("best talk episodes over %d seeds (closest run-fast approach, payload): %s\n",
            nscan, join((@sprintf("%d(%.1fm,%.0fkg)", s, d, -mp)
                         for (d, mp, s) in scored[1:min(5, end)]), " "))
    scored[1][3]
  end

  # Baseline params: the grid-tuned incumbent from run.jl's 60-episode sweep.
  szR = parse(Float64, get(ENV, "SZ_R", "3.0"))
  szT = parse(Float64, get(ENV, "SZ_THETA", "3.0"))

  # Three panels by default. run-fast is not a strawman here — it is what makes
  # the demo have a point: on a conflict seed it collides, so the audience sees
  # what the caution is buying before seeing the two ways of buying it.
  specs = Any[]
  parse(Int, get(ENV, "PANELS", "3")) >= 3 &&
    push!(specs, (title = "No caution — always fast",
                  make = () -> RunFast(), slowzone = nothing, belief = false))
  push!(specs, (title = @sprintf("Tuned incumbent — slow zone R=%.0f m + reactive stop", szR),
                make = () -> SlowZoneStop(szR, szT), slowzone = szR, belief = false))
  push!(specs, (title = "Belief-space planner",
                make = () -> BeliefPlanner(), slowzone = nothing, belief = true))

  runs = [policy_frames(pomdp, sp.make(), seed) for sp in specs]
  frames = [r[1] for r in runs]
  @printf("seed %d\n", seed)
  for (sp, (_, res)) in zip(specs, runs)
    @printf("  %-52s return %6.2f  %-9s %d stops  %.1f s\n", sp.title, res.ret,
            res.collided ? "COLLISION" : res.reached ? "goal" : "timeout",
            res.n_stop, res.blocks * DT)
  end

  n = maximum(length, frames)
  for f in frames
    append!(f, fill(f[end], n - length(f)))
  end
  trails = [Tuple{Float64,Float64}[] for _ in specs]

  # The frame where the rack stops hiding the mover from the planner's ego —
  # the moment the particle cloud collapses, i.e. the money still for a slide.
  i_los = something(findfirst(frames[end]) do f
    st = state_from_u(f.u)
    any(k -> visible(st.se, st.sm[k], k), 1:K_MOVERS)
  end, 1)

  anim = Animation()
  for i in 1:n
    # one trail dot per decision block: dot spacing reads directly as speed
    if (i - 1) % SUB == 0
      for (k, f) in enumerate(frames)
        push!(trails[k], ego_xy(state_from_u(f[i].u).se))
      end
    end
    ps = [panel(; title = specs[k].title, u = frames[k][i].u, a = frames[k][i].a,
                ret = frames[k][i].ret, t = frames[k][i].t, trail = trails[k],
                belief = specs[k].belief ? frames[k][i].belief : nothing,
                slowzone = specs[k].slowzone, banner = frames[k][i].banner)
          for k in eachindex(specs)]
    fig = plot(ps...; layout = (1, length(ps)), size = (700 * length(ps), 660),
               plot_title = @sprintf("Occluded crossing — same episode (seed %d)", seed),
               plot_titlefont = font(13), margin = 0 * Plots.mm)
    frame(anim, fig)
    i == 1     && savefig(fig, out * "_start.png")
    i == i_los && savefig(fig, out * "_sighted.png")
    i == n     && savefig(fig, out * "_end.png")
  end
  gif(anim, out * ".gif"; fps = FPS)
  try
    mp4(anim, out * ".mp4"; fps = FPS)
  catch err
    @warn "mp4 export failed (gif was written)" err
  end
  println("wrote $(out).gif, $(out).mp4, and stills _start/_sighted/_end.png")
end

abspath(PROGRAM_FILE) == (@__FILE__) && main_anim()
