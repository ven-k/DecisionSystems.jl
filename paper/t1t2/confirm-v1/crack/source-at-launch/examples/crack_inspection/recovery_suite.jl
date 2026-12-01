# Corrected suite with validated full-history survival recovery enabled for
# every belief policy, including the CE, OLF and oracle input variants.
include(joinpath(@__DIR__,"correction_suite.jl"))
include(joinpath(@__DIR__,"recovery.jl"))
for (name,make) in collect(POLICY_MAKERS)
  make() isa BeliefPlanner || continue
  POLICY_MAKERS[name]=let make=make
    ()->SurvivalRecoveryPolicy(make())
  end
end
abspath(PROGRAM_FILE)==(@__FILE__) && correction_main()
