# Two deterministic physical paths are used by the environment and tree.
# Compare them at the same state, then advance them separately until rupture.
const CONFIRM = normpath(joinpath(@__DIR__,"../confirm-v1/crack"))
include(joinpath(CONFIRM,"source-at-launch/examples/crack_inspection/run.jl"))
function check()
    model=build_pomdp()
    rng=Xoshiro(1)
    max_diff=0.
    max_reset=0.
    mismatch=0
    age_mismatch=0
    starts=0
    for idx in 201:400
        s=rand(Xoshiro(SEED+idx),initialstate(model))
        batch_state=s
        for _ in 1:MAXBLOCK
            direct=rand(rng,transition(model,s,:run))
            batch=only(propagate_particles(model,[s],:run))
            fresh=rand(rng,transition(model,(a=A0,C=s.C),:run))
            repaired=rand(rng,transition(model,s,:repair))
            max_reset=max(max_reset,abs(repaired.a-fresh.a))
            max_diff=max(max_diff,abs(direct.a-batch.a))
            starts+=1
            mismatch+=isterminal(model,direct)!=isterminal(model,batch)
            batch_state=only(propagate_particles(model,[batch_state],:run))
            if isterminal(model,direct)!=isterminal(model,batch_state)
                age_mismatch+=1
                break
            end
            isterminal(model,direct) && break
            s=direct
        end
    end
    println((components=200,common_starts=starts,common_start_max_abs_error_m=max_diff,
        common_start_terminal_disagreements=mismatch,independent_paths_terminal_disagreements=age_mismatch,
        reset_vs_fresh_max_abs_error_m=max_reset))
end
check()
