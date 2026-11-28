module WareHouse

const generated_module = joinpath(@__DIR__, "..", "generated", "module.jl")
isfile(generated_module) || error("Compile the WareHouse Dyad library before loading this package. See paper/README.md.")
include(generated_module)

end
