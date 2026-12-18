using PhasePortraitApp
import WasmTarget as W
include("parser_probe.jl")
entries = [W.Entry(reserve_input, (Int32,)),
           W.Entry(equations, (Int32, Int32, Float64, Float64))]
@time bytes = W.compile(entries)
mkpath(joinpath(@__DIR__, "probes"))
write(joinpath(@__DIR__, "probes", "equations.wasm"), bytes)
println(length(bytes), " bytes")
