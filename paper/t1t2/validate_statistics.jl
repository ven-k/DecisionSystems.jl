using Test, Statistics, Random, Printf
module CrackAnalysis
include(joinpath(@__DIR__,"../../examples/crack_inspection/analyze.jl"))
end
const A=CrackAnalysis
@testset "Paired seed statistics" begin
  @test A.holm_adjust([.01,.04]) ≈ [.02,.04]
  @test A.holm_adjust([.04,.01]) ≈ [.04,.02]
  @test A.holm_adjust([.04,.049]) ≈ [.08,.08]
  @test A.paired_pvalue(zeros(20)) == 1
  @test A.paired_pvalue(ones(20)) == 0
  @test A.paired_pvalue([-1.,0.,1.]) == 1
  @test A.paired_pvalue([1.,2.,3.]) ≈ .07417990022744853 atol=1e-12
  RA=[[(ret=1.,failed=true),(ret=2.,failed=false)],[(ret=3.,failed=false),(ret=4.,failed=true)]]
  RB=[[(ret=0.,failed=false),(ret=1.,failed=false)]]
  @test A.seed_contrast(RA,RB,:ret) == [2.,2.]
  @test A.seed_contrast(RA,RB,:failed) == [.5,.5]
  @test A.seed_contrast(vcat(RA,RA),RB,:failed) == A.seed_contrast(RA,RB,:failed)
  @test A.cp_ci(0,200)[2] > 0
  @test A.boot_ci(zeros(200)) == (0.,0.)
  io=IOBuffer();tmp=mktempdir()
  eps=Dict("planner"=>[(ruptured=true,),(ruptured=false,),(ruptured=false,)],
           "ce-mean"=>[(ruptured=false,),(ruptured=false,),(ruptured=false,)])
  A.clustered_safety(io,eps,[("planner","ce-mean","")],:ruptured;out=tmp)
  @test occursin("B has zero events; bootstrap cannot bound its unseen risk",String(take!(io)))
  @test_throws ErrorException A.validate_correction_suite(Dict(),mktempdir(),["planner"])
end
