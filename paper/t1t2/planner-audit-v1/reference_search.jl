# At the last tree level, a leaf rollout depends only on the particle's true
# state. Its finite-belief expectation is linear in the observation posterior.
# Thus inspect is strictly dominated by run here. Evaluate run and repair by
# summing deterministic per-particle returns, retaining the original leaf rule.
function last_stage_values(planner, model, belief, action, rng)
    next = propagate_particles(model, belief.particles, action)
    return map(belief.particles, next) do state, sp
        later = isterminal(model, sp) ? 0.0 : rollout_value(planner, model, sp, rng)
        reward(model, state, action, sp) + DISCOUNT * later
    end
end
function reference_q(planner, model, b, rng)
    function continuation(action)
        gain, risk, live = propagate(b, model, action, rng)
        isempty(live.weights) && return (;gain, risk, future=0., option=0.)
        run = last_stage_values(planner, model, live, :run, rng)
        repair = last_stage_values(planner, model, live, :repair, rng)
        future = max(sum(live.weights .* run), sum(live.weights .* repair))
        action === :repair && return (;gain, risk, future, option=0.)
        # Conditional on surviving the first block, integrate the next decision
        # over the predictive distribution of the noisy inspection reading.
        # Estimate the improvement relative to the best fixed second action.
        improve = 0.0
        for _ in 1:8192
            s = sample_particle(live, rng)
            o = rand(rng, NoisyReading(s.a, obs_sigma(s.a)))
            w = [v * pdf(NoisyReading(p.a, obs_sigma(p.a)), o) for (v,p) in zip(live.weights, live.particles)]
            better = sum(w .* (repair .- run)) / sum(w)
            improve += sum(live.weights .* repair) > sum(live.weights .* run) ? max(-better,0.) : max(better,0.)
        end
        return (;gain, risk, future, option=improve/8192)
    end
    r, p = continuation(:run), continuation(:repair)
    run = r.gain + DISCOUNT * (1-r.risk) * r.future
    inspect = run - C_INSPECT + DISCOUNT * (1-r.risk) * r.option
    repair = p.gain + DISCOUNT * (1-p.risk) * p.future
    return (run,inspect,repair),r.risk
end
