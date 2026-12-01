using Test
include(joinpath(@__DIR__,"recovery_suite.jl"))
@testset "Recovery sensor likelihood versus prior quadrature" begin
  pomdp=build_pomdp();history=[(:run,NO_OBS),(:inspect,.0015)]
  zs=collect(range(-6.,6.;length=1201))
  ps=[(a=A0,C=C0*exp(C_SCATTER*z)) for z in zs]
  lw=-.5 .* zs.^2
  for (a,o) in history
    ps=propagate_particles(pomdp,ps,a)
    keep=findall(p->!isterminal(pomdp,p),ps);ps=ps[keep];lw=lw[keep]
    lw .+= [observation_loglikelihood(a,p,o) for p in ps]
  end
  w=exp.(lw .- maximum(lw));w ./=sum(w)
  reference=sum(wi*p.C for (wi,p) in zip(w,ps))
  b,st=recover_history(pomdp,history,10000,Xoshiro(444);candidates=10000)
  @test isapprox(mean_C(b),reference;rtol=.025)
  @test st.recovery_ess > 1000
  @test terminal_mass(b,pomdp)==0
  println("quadrature mean C=",reference,"; recovered mean C=",mean_C(b),"; ESS=",st.recovery_ess)
end
