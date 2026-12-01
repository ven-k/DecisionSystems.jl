using Test
include(joinpath(@__DIR__,"run.jl"))
model=build_pomdp()
rng=Xoshiro(SEED+212)
s=rand(rng,initialstate(model))
@testset "Rupture is absorbing in both physical transition paths" begin
    state=s
    fired=false
    for _ in 1:MAXBLOCK
        before=state
        state,integ=DecisionSystems._simulate_step_core(model.model,before,:run,rng)
        particle=only(propagate_particles(model,[before],:run))
        @test particle==state
        fired=integ.sol.retcode==DecisionSystems.SciMLBase.ReturnCode.Terminated
        @test isterminal(model,state)==fired
        if fired
            @test state.a==A_CRIT
            @test reward(model,before,:run,state)==REVENUE-C_FAIL
            break
        end
    end
    @test fired
end
grid=deserialize(only(ARGS))
@testset "Repair resets crack age and preserves material evidence" begin
    policy=history_arm("planner",grid,(2,0.004))
    reset!(policy,model,rng)
    observe!(policy,model,:inspect,0.0018,rng,true)
    prior=copy(policy.logw)
    observe!(policy,model,:repair,NO_OBS,rng,true)
    @test policy.age==1
    @test prior==policy.logw
    @test length(policy.planner.belief.particles)==50
    @test all(p->!isterminal(model,p),policy.planner.belief.particles)
end
